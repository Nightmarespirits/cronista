import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../models/tts_models.dart';

/// Statistics about Cronista's local synthesized audio cache.
class AudioCacheStats {
  const AudioCacheStats({
    required this.entryCount,
    required this.totalBytes,
  });

  final int entryCount;
  final int totalBytes;

  String get formattedSize {
    if (totalBytes < 1024) return '$totalBytes B';
    if (totalBytes < 1024 * 1024) {
      return '${(totalBytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(totalBytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
}

/// Content-addressed audio & alignment cache (`SHA-256(namespace + text)`).
///
/// - On Android/iOS/Desktop: persists audio segments and alignment JSON to
///   app cache storage so rewinding or re-listening is instantaneous and
///   never re-bills cloud providers like ElevenLabs.
/// - On Web/Tests: falls back transparently to an in-memory LRU cache.
class AudioCache {
  AudioCache({this.maxMemoryEntries = 48});

  final int maxMemoryEntries;
  final LinkedHashMap<String, SynthesisResult> _memoryCache =
      LinkedHashMap<String, SynthesisResult>();

  Directory? _cacheDir;

  static String computeKey(String namespace, String text) {
    final digest = sha256.convert(utf8.encode('$namespace::$text'));
    return digest.toString();
  }

  Future<Directory?> _resolveCacheDir() async {
    if (kIsWeb) return null;
    if (_cacheDir != null) return _cacheDir;
    try {
      final base = await getApplicationCacheDirectory();
      final dir = Directory(p.join(base.path, 'cronista_audio_cache'));
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      return dir;
    } catch (_) {
      return null;
    }
  }

  Future<SynthesisResult?> get(String key) async {
    final memHit = _memoryCache.remove(key);
    if (memHit != null) {
      _memoryCache[key] = memHit; // refresh LRU
      return SynthesisResult(
        audioBytes: memHit.audioBytes,
        mimeType: memHit.mimeType,
        durationMs: memHit.durationMs,
        wordBoundaries: memHit.wordBoundaries,
        fromCache: true,
        hasNativeAlignment: memHit.hasNativeAlignment,
      );
    }

    final dir = await _resolveCacheDir();
    if (dir == null) return null;

    final metaFile = File(p.join(dir.path, '$key.json'));
    if (!await metaFile.exists()) return null;

    try {
      final meta =
          jsonDecode(await metaFile.readAsString()) as Map<String, dynamic>;
      final ext = meta['ext'] as String? ?? 'audio';
      final audioFile = File(p.join(dir.path, '$key.$ext'));
      if (!await audioFile.exists()) return null;

      final bytes = await audioFile.readAsBytes();
      final boundaries = (meta['wordBoundaries'] as List<dynamic>? ?? const [])
          .map((e) => WordBoundary.fromJson(e as Map<String, dynamic>))
          .toList();

      final result = SynthesisResult(
        audioBytes: bytes,
        mimeType: meta['mimeType'] as String? ?? 'audio/mpeg',
        durationMs: meta['durationMs'] as int? ?? 0,
        wordBoundaries: boundaries,
        fromCache: true,
        hasNativeAlignment: meta['hasNativeAlignment'] as bool? ?? false,
      );
      _putMemory(key, result);
      return result;
    } catch (_) {
      return null;
    }
  }

  Future<void> put(String key, SynthesisResult result) async {
    _putMemory(key, result);

    final dir = await _resolveCacheDir();
    if (dir == null) return;

    try {
      final ext = _extensionForMime(result.mimeType);
      final audioFile = File(p.join(dir.path, '$key.$ext'));
      final metaFile = File(p.join(dir.path, '$key.json'));

      await audioFile.writeAsBytes(result.audioBytes, flush: true);
      await metaFile.writeAsString(
        jsonEncode({
          'ext': ext,
          'mimeType': result.mimeType,
          'durationMs': result.durationMs,
          'hasNativeAlignment': result.hasNativeAlignment,
          'wordBoundaries':
              result.wordBoundaries.map((w) => w.toJson()).toList(),
        }),
        flush: true,
      );
    } catch (_) {
      // Cache persistence errors must never break playback.
    }
  }

  Future<AudioCacheStats> getStats() async {
    final dir = await _resolveCacheDir();
    if (dir == null) {
      var bytes = 0;
      for (final v in _memoryCache.values) {
        bytes += v.audioBytes.length;
      }
      return AudioCacheStats(
        entryCount: _memoryCache.length,
        totalBytes: bytes,
      );
    }

    var count = 0;
    var totalBytes = 0;
    await for (final entity in dir.list()) {
      if (entity is File) {
        final stat = await entity.stat();
        totalBytes += stat.size;
        if (entity.path.endsWith('.json')) count++;
      }
    }
    return AudioCacheStats(entryCount: count, totalBytes: totalBytes);
  }

  Future<void> clear() async {
    _memoryCache.clear();
    final dir = await _resolveCacheDir();
    if (dir != null && await dir.exists()) {
      await for (final entity in dir.list()) {
        try {
          await entity.delete(recursive: true);
        } catch (_) {}
      }
    }
  }

  void _putMemory(String key, SynthesisResult result) {
    _memoryCache.remove(key);
    _memoryCache[key] = result;
    while (_memoryCache.length > maxMemoryEntries) {
      _memoryCache.remove(_memoryCache.keys.first);
    }
  }

  String _extensionForMime(String mime) {
    if (mime.contains('wav')) return 'wav';
    if (mime.contains('ogg') || mime.contains('opus')) return 'ogg';
    return 'mp3';
  }
}
