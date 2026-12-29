import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';

import '../../models/tts_models.dart';
import '../tts_provider.dart';

/// Instant zero-download OS TTS provider wrapping `flutter_tts`.
///
/// Works immediately offline on Android, iOS, and Web using device voices
/// and emits real-time word-boundary progress events for karaoke highlighting.
class SystemTtsProvider implements TtsProvider {
  SystemTtsProvider() : _tts = FlutterTts();

  final FlutterTts _tts;
  bool _initialized = false;
  Completer<void>? _activeSpeakCompleter;

  @override
  TtsProviderKind get kind => TtsProviderKind.systemNative;

  @override
  String get displayName => 'Voz del Sistema (Offline)';

  @override
  TtsProviderCapabilities get capabilities => const TtsProviderCapabilities(
        offline: true,
        freeOpenSource: true,
        nativeWordTimestamps: true,
        supportsProsodyContext: false,
        supportsAudioCache: false,
        supportsExport: false,
      );

  @override
  String cacheNamespace(SynthesisRequest request) =>
      'system_tts::${request.language}::${request.voiceId}';

  Future<void> _ensureInit() async {
    if (_initialized) return;
    _initialized = true;
    try {
      await _tts.awaitSpeakCompletion(true);
      if (!kIsWeb) {
        await _tts.setVolume(1.0);
        await _tts.setPitch(1.0);
      }
    } catch (_) {}
  }

  @override
  Future<List<VoiceProfile>> listVoices({String? language}) async {
    await _ensureInit();
    try {
      final raw = await _tts.getVoices;
      if (raw is! List) return _fallbackVoices();
      final result = <VoiceProfile>[];

      for (final item in raw) {
        if (item is! Map) continue;
        final name = item['name']?.toString() ?? '';
        final locale = item['locale']?.toString() ?? '';
        if (name.isEmpty || locale.isEmpty) continue;

        final lowerLoc = locale.toLowerCase();
        if (!lowerLoc.startsWith('es') && !lowerLoc.startsWith('en')) continue;
        if (language != null &&
            !lowerLoc.startsWith(language.toLowerCase().substring(0, 2))) {
          continue;
        }

        result.add(
          VoiceProfile(
            id: '$name|$locale',
            name: name,
            language: locale,
            providerKind: TtsProviderKind.systemNative,
            accent: locale,
          ),
        );
      }

      return result.isEmpty ? _fallbackVoices() : result;
    } catch (_) {
      return _fallbackVoices();
    }
  }

  List<VoiceProfile> _fallbackVoices() => const [
        VoiceProfile(
          id: 'default|es-ES',
          name: 'Voz predeterminada (Español)',
          language: 'es-ES',
          providerKind: TtsProviderKind.systemNative,
          accent: 'Español',
        ),
        VoiceProfile(
          id: 'default|en-US',
          name: 'Default Voice (English)',
          language: 'en-US',
          providerKind: TtsProviderKind.systemNative,
          accent: 'English',
        ),
      ];

  /// Direct streaming playback through the OS TTS engine with word progress callbacks.
  Future<void> speakDirect({
    required String text,
    required String language,
    required String voiceId,
    required double speed,
    void Function(int charStart, int charEnd, String word)? onWordProgress,
  }) async {
    await _ensureInit();
    await stop();

    final locale = language.toLowerCase().startsWith('en') ? 'en-US' : 'es-ES';
    try {
      if (voiceId.contains('|') && !voiceId.startsWith('default|')) {
        final parts = voiceId.split('|');
        await _tts.setVoice({'name': parts[0], 'locale': parts[1]});
      } else {
        await _tts.setLanguage(locale);
      }

      // Normalize FlutterTts speechRate scale: 0.5 is natural 1.0x on Android/iOS,
      // while Web uses 1.0 as natural speed.
      final normalizedRate = kIsWeb
          ? speed.clamp(0.5, 2.5)
          : (speed * 0.5).clamp(0.25, 1.25);
      await _tts.setSpeechRate(normalizedRate);
    } catch (_) {}

    final completer = Completer<void>();
    _activeSpeakCompleter = completer;

    _tts.setProgressHandler((String _, int start, int end, String word) {
      onWordProgress?.call(start, end, word);
    });
    _tts.setCompletionHandler(() {
      if (!completer.isCompleted) completer.complete();
    });
    _tts.setCancelHandler(() {
      if (!completer.isCompleted) completer.complete();
    });
    _tts.setErrorHandler((dynamic msg) {
      if (!completer.isCompleted) {
        completer.completeError(
          TtsProviderException('Error en Voz del Sistema: $msg'),
        );
      }
    });

    await _tts.speak(text);
    await completer.future;
  }

  Future<void> stop() async {
    try {
      await _tts.stop();
    } catch (_) {}
    if (_activeSpeakCompleter != null && !_activeSpeakCompleter!.isCompleted) {
      _activeSpeakCompleter!.complete();
    }
    _activeSpeakCompleter = null;
  }

  @override
  Future<SynthesisResult> synthesize(SynthesisRequest request) {
    throw UnsupportedError(
      'SystemTtsProvider speaks directly through OS audio via speakDirect().',
    );
  }

  @override
  Future<void> dispose() async {
    await stop();
  }
}
