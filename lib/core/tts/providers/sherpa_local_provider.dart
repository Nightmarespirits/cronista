import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import '../../models/tts_models.dart';
import '../tts_provider.dart';
import '../wav_encoder.dart';
import '../word_aligner.dart';

/// Manages downloading, extracting, verifying, and removing open-source
/// ONNX voice packs (Kokoro-82M & Piper VITS Spanish/English) on device.
class LocalVoicePackManager {
  Future<Directory?> _modelsRoot() async {
    if (kIsWeb) return null;
    final supportDir = await getApplicationSupportDirectory();
    final root = Directory(p.join(supportDir.path, 'cronista_tts_models'));
    if (!await root.exists()) {
      await root.create(recursive: true);
    }
    return root;
  }

  Future<Directory?> packDirectory(LocalVoicePack pack) async {
    final root = await _modelsRoot();
    if (root == null) return null;
    return Directory(p.join(root.path, pack.extractedFolderName));
  }

  Future<bool> isInstalled(LocalVoicePack pack) async {
    final dir = await packDirectory(pack);
    if (dir == null || !await dir.exists()) return false;
    final modelFile = File(p.join(dir.path, pack.modelFile));
    final tokensFile = File(p.join(dir.path, pack.tokensFile));
    return await modelFile.exists() && await tokensFile.exists();
  }

  Future<Set<String>> installedPackIds() async {
    if (kIsWeb) return const {};
    final installed = <String>{};
    for (final pack in LocalVoicePack.catalog) {
      if (await isInstalled(pack)) {
        installed.add(pack.id);
      }
    }
    return installed;
  }

  /// Downloads and extracts a `.tar.bz2` voice pack from official sherpa-onnx releases.
  Future<void> downloadPack(
    LocalVoicePack pack, {
    required void Function(double progress, String statusLabel) onProgress,
  }) async {
    if (kIsWeb) {
      throw const TtsProviderException(
        'Los paquetes ONNX nativos se descargan en la app Android/iOS. En navegador usa Voz del Sistema o API Genérica.',
      );
    }

    final root = await _modelsRoot();
    if (root == null) {
      throw const TtsProviderException(
        'No se pudo acceder al almacenamiento local de modelos.',
      );
    }

    onProgress(0.02, 'Conectando con el repositorio open source...');
    final request = http.Request('GET', Uri.parse(pack.archiveUrl));
    final client = http.Client();
    final archiveFile = File(p.join(root.path, '${pack.id}.tar.bz2'));

    try {
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw TtsProviderException(
          'No se pudo descargar el paquete de voz (HTTP ${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }

      final totalBytes = response.contentLength ?? (pack.sizeMb * 1024 * 1024);
      var receivedBytes = 0;
      final sink = archiveFile.openWrite();

      await for (final chunk in response.stream) {
        sink.add(chunk);
        receivedBytes += chunk.length;
        final ratio = (receivedBytes / totalBytes).clamp(0.0, 0.85);
        final mbDone = (receivedBytes / (1024 * 1024)).toStringAsFixed(1);
        onProgress(ratio, 'Descargando ${pack.name} ($mbDone MB)...');
      }
      await sink.close();

      onProgress(0.88, 'Descomprimiendo modelo neuronal ONNX...');
      final compressedBytes = await archiveFile.readAsBytes();
      final tarBytes = BZip2Decoder().decodeBytes(compressedBytes);
      final tarArchive = TarDecoder().decodeBytes(tarBytes);

      for (final file in tarArchive) {
        final targetPath = p.join(root.path, file.name);
        if (file.isFile) {
          final outFile = File(targetPath);
          await outFile.parent.create(recursive: true);
          await outFile.writeAsBytes(file.content as List<int>, flush: true);
        } else {
          await Directory(targetPath).create(recursive: true);
        }
      }

      onProgress(1.0, 'Modelo instalado y listo 100% offline.');
    } finally {
      client.close();
      if (await archiveFile.exists()) {
        try {
          await archiveFile.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> deletePack(LocalVoicePack pack) async {
    final dir = await packDirectory(pack);
    if (dir != null && await dir.exists()) {
      await dir.delete(recursive: true);
    }
  }
}

/// 100% Open-Source Offline Neural TTS provider powered by `sherpa_onnx`.
///
/// Runs Kokoro-82M (Apache 2.0) and Piper VITS Spanish/English ONNX models
/// directly on the user's Android/iOS CPU with zero API cost and full privacy.
class SherpaLocalProvider implements TtsProvider {
  SherpaLocalProvider({
    required this.pack,
    required this.packManager,
    this.numThreads = 2,
  });

  final LocalVoicePack pack;
  final LocalVoicePackManager packManager;
  final int numThreads;

  static bool _bindingsInitialized = false;
  sherpa.OfflineTts? _engine;

  @override
  TtsProviderKind get kind => TtsProviderKind.sherpaLocal;

  @override
  String get displayName => '${pack.name} (Offline)';

  @override
  TtsProviderCapabilities get capabilities => const TtsProviderCapabilities(
        offline: true,
        freeOpenSource: true,
        nativeWordTimestamps: false,
        supportsProsodyContext: false,
        supportsAudioCache: true,
        supportsExport: true,
      );

  @override
  String cacheNamespace(SynthesisRequest request) =>
      'sherpa_local::${pack.id}::sid_${request.speakerId}';

  @override
  Future<List<VoiceProfile>> listVoices({String? language}) async {
    final installed = await packManager.installedPackIds();
    final profiles = <VoiceProfile>[];

    for (final pItem in LocalVoicePack.catalog) {
      final isReady = installed.contains(pItem.id);
      if (pItem.speakers.isNotEmpty) {
        for (final speaker in pItem.speakers) {
          profiles.add(
            VoiceProfile(
              id: '${pItem.id}:${speaker.sid}',
              name: '${speaker.name} · Kokoro-82M',
              language: speaker.language,
              providerKind: TtsProviderKind.sherpaLocal,
              accent: pItem.accent,
              speakerId: speaker.sid,
              isInstalled: isReady,
              modelPackId: pItem.id,
              sizeMb: pItem.sizeMb,
            ),
          );
        }
      } else {
        profiles.add(
          VoiceProfile(
            id: pItem.id,
            name: pItem.name,
            language: pItem.language,
            providerKind: TtsProviderKind.sherpaLocal,
            accent: pItem.accent,
            gender: pItem.gender,
            speakerId: 0,
            isInstalled: isReady,
            modelPackId: pItem.id,
            sizeMb: pItem.sizeMb,
          ),
        );
      }
    }

    return profiles;
  }

  Future<sherpa.OfflineTts> _ensureEngine() async {
    if (kIsWeb) {
      throw const TtsProviderException(
        'El motor ONNX local (sherpa_onnx) requiere la app móvil Android/iOS. En web puedes usar Voz del Sistema o API Genérica.',
      );
    }
    if (_engine != null) return _engine!;

    final installed = await packManager.isInstalled(pack);
    if (!installed) {
      throw TtsProviderException(
        'El paquete de voz "${pack.name}" aún no está descargado. Descárgalo gratis en Estudio de Voz.',
      );
    }

    if (!_bindingsInitialized) {
      await sherpa.initBindingsAsync();
      _bindingsInitialized = true;
    }

    final dir = await packManager.packDirectory(pack);
    if (dir == null) {
      throw const TtsProviderException('Directorio de modelo no disponible.');
    }

    final modelPath = p.join(dir.path, pack.modelFile);
    final tokensPath = p.join(dir.path, pack.tokensFile);
    final dataDirPath =
        pack.dataDir != null ? p.join(dir.path, pack.dataDir!) : '';
    final lexiconPath =
        pack.lexiconFile != null ? p.join(dir.path, pack.lexiconFile!) : '';

    final sherpa.OfflineTtsModelConfig modelConfig;
    if (pack.isKokoro) {
      final voicesPath = p.join(dir.path, pack.voicesFile ?? 'voices.bin');
      modelConfig = sherpa.OfflineTtsModelConfig(
        kokoro: sherpa.OfflineTtsKokoroModelConfig(
          model: modelPath,
          voices: voicesPath,
          tokens: tokensPath,
          // ignore: deprecated_member_use
          dataDir: dataDirPath,
          lexicon: lexiconPath,
          lang: pack.language.startsWith('es') ? 'es' : 'en',
        ),
        numThreads: numThreads,
        provider: 'cpu',
      );
    } else {
      modelConfig = sherpa.OfflineTtsModelConfig(
        vits: sherpa.OfflineTtsVitsModelConfig(
          model: modelPath,
          tokens: tokensPath,
          // ignore: deprecated_member_use
          dataDir: dataDirPath,
          lexicon: lexiconPath,
        ),
        numThreads: numThreads,
        provider: 'cpu',
      );
    }

    _engine = sherpa.OfflineTts(sherpa.OfflineTtsConfig(model: modelConfig));
    return _engine!;
  }

  @override
  Future<SynthesisResult> synthesize(SynthesisRequest request) async {
    final tts = await _ensureEngine();
    final generated = tts.generate(
      text: request.text,
      sid: request.speakerId,
      speed: request.speed.clamp(0.5, 2.5),
    );

    if (generated.samples.isEmpty || generated.sampleRate <= 0) {
      throw const TtsProviderException(
        'El motor neuronal local no pudo sintetizar esta oración.',
      );
    }

    final wavBytes = WavEncoder.encodeFloat32Mono(
      samples: generated.samples,
      sampleRate: generated.sampleRate,
    );
    final durationMs =
        ((generated.samples.length / generated.sampleRate) * 1000).round();

    final boundaries = WordAligner.estimateBoundaries(
      text: request.text,
      totalDurationMs: durationMs,
    );

    return SynthesisResult(
      audioBytes: wavBytes,
      mimeType: 'audio/wav',
      durationMs: durationMs,
      wordBoundaries: boundaries,
      fromCache: false,
      hasNativeAlignment: false,
    );
  }

  @override
  Future<void> dispose() async {
    _engine?.free();
    _engine = null;
  }
}
