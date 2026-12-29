import 'dart:async';
import 'dart:io';

import 'package:audio_session/audio_session.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../documents/text_normalizer.dart';
import '../models/book.dart';
import '../models/narration_rules.dart';
import '../models/tts_models.dart';
import 'audio_cache.dart';
import 'providers/elevenlabs_provider.dart';
import 'providers/openai_compatible_provider.dart';
import 'providers/sherpa_local_provider.dart';
import 'providers/system_tts_provider.dart';
import 'tts_provider.dart';
import 'wav_encoder.dart';
import 'word_aligner.dart';

/// Sleep timer modes for audiobook listening at night.
enum SleepTimerMode {
  off('Apagado'),
  min15('15 min'),
  min30('30 min'),
  min45('45 min'),
  endOfChapter('Fin de capítulo');

  const SleepTimerMode(this.label);
  final String label;
}

/// Live reactive snapshot emitted by [AudiobookEngine].
class AudiobookPlaybackState {
  const AudiobookPlaybackState({
    this.bookId,
    this.isPlaying = false,
    this.isBuffering = false,
    this.currentSentenceIndex = 0,
    this.currentChapterIndex = 0,
    this.activeCharStart = -1,
    this.activeCharEnd = -1,
    this.positionMs = 0,
    this.durationMs = 0,
    this.speed = 1.0,
    this.prefetchedCount = 0,
    this.usedCache = false,
    this.hasNativeAlignment = false,
    this.activeProviderLabel = 'Voz del Sistema',
    this.sleepTimerMode = SleepTimerMode.off,
    this.sleepSecondsRemaining,
    this.errorMessage,
  });

  final String? bookId;
  final bool isPlaying;
  final bool isBuffering;
  final int currentSentenceIndex;
  final int currentChapterIndex;
  final int activeCharStart;
  final int activeCharEnd;
  final int positionMs;
  final int durationMs;
  final double speed;
  final int prefetchedCount;
  final bool usedCache;
  final bool hasNativeAlignment;
  final String activeProviderLabel;
  final SleepTimerMode sleepTimerMode;
  final int? sleepSecondsRemaining;
  final String? errorMessage;

  AudiobookPlaybackState copyWith({
    String? bookId,
    bool? isPlaying,
    bool? isBuffering,
    int? currentSentenceIndex,
    int? currentChapterIndex,
    int? activeCharStart,
    int? activeCharEnd,
    int? positionMs,
    int? durationMs,
    double? speed,
    int? prefetchedCount,
    bool? usedCache,
    bool? hasNativeAlignment,
    String? activeProviderLabel,
    SleepTimerMode? sleepTimerMode,
    int? sleepSecondsRemaining,
    bool clearSleepSeconds = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return AudiobookPlaybackState(
      bookId: bookId ?? this.bookId,
      isPlaying: isPlaying ?? this.isPlaying,
      isBuffering: isBuffering ?? this.isBuffering,
      currentSentenceIndex: currentSentenceIndex ?? this.currentSentenceIndex,
      currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
      activeCharStart: activeCharStart ?? this.activeCharStart,
      activeCharEnd: activeCharEnd ?? this.activeCharEnd,
      positionMs: positionMs ?? this.positionMs,
      durationMs: durationMs ?? this.durationMs,
      speed: speed ?? this.speed,
      prefetchedCount: prefetchedCount ?? this.prefetchedCount,
      usedCache: usedCache ?? this.usedCache,
      hasNativeAlignment: hasNativeAlignment ?? this.hasNativeAlignment,
      activeProviderLabel: activeProviderLabel ?? this.activeProviderLabel,
      sleepTimerMode: sleepTimerMode ?? this.sleepTimerMode,
      sleepSecondsRemaining: clearSleepSeconds
          ? null
          : (sleepSecondsRemaining ?? this.sleepSecondsRemaining),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

/// Custom [StreamAudioSource] feeding in-memory bytes to `just_audio`
/// cleanly across Android, iOS, and Web without temp file race conditions.
// ignore: experimental_member_use
class _BytesAudioSource extends StreamAudioSource {
  _BytesAudioSource(this._bytes, this._mimeType);

  final Uint8List _bytes;
  final String _mimeType;

  @override
  // ignore: experimental_member_use
  Future<StreamAudioResponse> request([int? start, int? end]) async {
    final s = start ?? 0;
    final e = end ?? _bytes.length;
    // ignore: experimental_member_use
    return StreamAudioResponse(
      sourceLength: _bytes.length,
      contentLength: e - s,
      offset: s,
      stream: Stream.value(_bytes.sublist(s, e)),
      contentType: _mimeType,
    );
  }
}

/// Core audiobook narration orchestrator with:
/// - Pluggable TTS routing (Sherpa Local ONNX, System OS, ElevenLabs, Generic API)
/// - Look-ahead background prefetcher (zero robotic silence between sentences)
/// - SHA-256 disk/memory cache (saves API credits & enables instant rewind)
/// - Real-time word-by-word karaoke highlighting
/// - Sleep timer with end-of-chapter support & soft fade-out
class AudiobookEngine {
  AudiobookEngine({
    required this.audioCache,
    required this.packManager,
    this.onProgressPersist,
  }) : _systemProvider = SystemTtsProvider();

  final AudioCache audioCache;
  final LocalVoicePackManager packManager;
  final void Function(String bookId, int chapterIndex, int sentenceIndex)?
      onProgressPersist;

  final AudioPlayer _player = AudioPlayer();
  final SystemTtsProvider _systemProvider;
  SherpaLocalProvider? _cachedSherpaProvider;
  String? _cachedSherpaPackId;

  final _stateController =
      StreamController<AudiobookPlaybackState>.broadcast();
  AudiobookPlaybackState _state = const AudiobookPlaybackState();

  Book? _currentBook;
  List<BookSentence> _sentences = const [];
  TtsConfiguration _config = const TtsConfiguration();
  NarrationRules _rules = const NarrationRules();

  int _playbackToken = 0;
  final Map<int, Future<SynthesisResult>> _prefetchQueue = {};
  StreamSubscription<Duration>? _positionSub;
  Timer? _sleepTimer;
  bool _audioSessionConfigured = false;

  Stream<AudiobookPlaybackState> get stateStream => _stateController.stream;
  AudiobookPlaybackState get state => _state;

  void _emit(AudiobookPlaybackState next) {
    _state = next;
    if (!_stateController.isClosed) {
      _stateController.add(next);
    }
  }

  Future<void> _ensureAudioSession() async {
    if (_audioSessionConfigured || kIsWeb) return;
    try {
      final session = await AudioSession.instance;
      await session.configure(const AudioSessionConfiguration.speech());
      _audioSessionConfigured = true;
    } catch (_) {}
  }

  void updateConfig(TtsConfiguration config, NarrationRules rules) {
    final providerChanged =
        config.activeProvider != _config.activeProvider ||
            config.sherpaPackId != _config.sherpaPackId ||
            config.sherpaSpeakerId != _config.sherpaSpeakerId ||
            config.elevenLabsVoiceId != _config.elevenLabsVoiceId ||
            config.genericVoiceEs != _config.genericVoiceEs ||
            config.genericVoiceEn != _config.genericVoiceEn;

    _config = config;
    _rules = rules;

    if (providerChanged) {
      _prefetchQueue.clear();
    }

    _player.setSpeed(config.speechRate.clamp(0.5, 2.5)).catchError((_) {});
    _emit(
      _state.copyWith(
        speed: config.speechRate,
        activeProviderLabel: _describeActiveProvider(),
      ),
    );
  }

  void loadBook(Book book) {
    if (_currentBook?.id == book.id) return;
    stop();
    _currentBook = book;
    _sentences = book.allSentences;
    final clampedIdx = _sentences.isEmpty
        ? 0
        : book.currentSentenceIndex.clamp(0, _sentences.length - 1);
    final chapterIdx =
        _sentences.isEmpty ? 0 : _sentences[clampedIdx].chapterIndex;

    _emit(
      _state.copyWith(
        bookId: book.id,
        isPlaying: false,
        isBuffering: false,
        currentSentenceIndex: clampedIdx,
        currentChapterIndex: chapterIdx,
        activeCharStart: -1,
        activeCharEnd: -1,
        activeProviderLabel: _describeActiveProvider(),
        clearError: true,
      ),
    );
  }

  Future<void> playFromSentence(int sentenceIndex) async {
    if (_currentBook == null || _sentences.isEmpty) return;
    await _ensureAudioSession();

    final targetIdx = sentenceIndex.clamp(0, _sentences.length - 1);
    final token = ++_playbackToken;
    await _stopActiveOutputOnly();

    _emit(
      _state.copyWith(
        isPlaying: true,
        isBuffering: true,
        currentSentenceIndex: targetIdx,
        currentChapterIndex: _sentences[targetIdx].chapterIndex,
        activeCharStart: -1,
        activeCharEnd: -1,
        activeProviderLabel: _describeActiveProvider(),
        clearError: true,
      ),
    );

    unawaited(_runPlaybackLoop(targetIdx, token));
  }

  Future<void> togglePlayPause() async {
    if (_state.isPlaying) {
      await pause();
    } else {
      await playFromSentence(_state.currentSentenceIndex);
    }
  }

  Future<void> pause() async {
    _playbackToken++;
    await _stopActiveOutputOnly();
    _emit(
      _state.copyWith(
        isPlaying: false,
        isBuffering: false,
      ),
    );
  }

  Future<void> stop() async {
    _playbackToken++;
    _prefetchQueue.clear();
    await _stopActiveOutputOnly();
    _emit(
      _state.copyWith(
        isPlaying: false,
        isBuffering: false,
        activeCharStart: -1,
        activeCharEnd: -1,
        prefetchedCount: 0,
      ),
    );
  }

  Future<void> nextSentence() async {
    if (_sentences.isEmpty) return;
    final next = (_state.currentSentenceIndex + 1).clamp(0, _sentences.length - 1);
    await playFromSentence(next);
  }

  Future<void> previousSentence() async {
    if (_sentences.isEmpty) return;
    final prev = (_state.currentSentenceIndex - 1).clamp(0, _sentences.length - 1);
    await playFromSentence(prev);
  }

  Future<void> skipBySeconds(int deltaSeconds) async {
    if (_sentences.isEmpty) return;
    // If playing buffered audio and seek stays inside current sentence, seek directly.
    if (_config.activeProvider != TtsProviderKind.systemNative &&
        _state.durationMs > 0) {
      final targetMs = _state.positionMs + (deltaSeconds * 1000);
      if (targetMs >= 0 && targetMs < _state.durationMs) {
        await _player.seek(Duration(milliseconds: targetMs));
        return;
      }
    }
    // Otherwise jump by approximate sentences (~5s per sentence).
    final sentenceDelta = deltaSeconds > 0
        ? (deltaSeconds / 5).ceil()
        : (deltaSeconds / 5).floor();
    final target =
        (_state.currentSentenceIndex + sentenceDelta).clamp(0, _sentences.length - 1);
    await playFromSentence(target);
  }

  Future<void> jumpToChapter(int chapterIndex) async {
    if (_currentBook == null) return;
    final idx = _sentences.indexWhere((s) => s.chapterIndex == chapterIndex);
    if (idx == -1) return;
    if (_state.isPlaying) {
      await playFromSentence(idx);
    } else {
      _emit(
        _state.copyWith(
          currentSentenceIndex: idx,
          currentChapterIndex: chapterIndex,
          activeCharStart: -1,
          activeCharEnd: -1,
        ),
      );
      onProgressPersist?.call(_currentBook!.id, chapterIndex, idx);
    }
  }

  Future<void> setSpeed(double newSpeed) async {
    final clamped = newSpeed.clamp(0.75, 2.5);
    _config = _config.copyWith(speechRate: clamped);
    try {
      await _player.setSpeed(clamped);
    } catch (_) {}
    _emit(_state.copyWith(speed: clamped));
  }

  void setSleepTimer(SleepTimerMode mode) {
    _sleepTimer?.cancel();
    _sleepTimer = null;

    if (mode == SleepTimerMode.off) {
      _emit(
        _state.copyWith(
          sleepTimerMode: SleepTimerMode.off,
          clearSleepSeconds: true,
        ),
      );
      return;
    }

    if (mode == SleepTimerMode.endOfChapter) {
      _emit(
        _state.copyWith(
          sleepTimerMode: SleepTimerMode.endOfChapter,
          clearSleepSeconds: true,
        ),
      );
      return;
    }

    final totalSeconds = switch (mode) {
      SleepTimerMode.min15 => 15 * 60,
      SleepTimerMode.min30 => 30 * 60,
      SleepTimerMode.min45 => 45 * 60,
      _ => 0,
    };

    var remaining = totalSeconds;
    _emit(
      _state.copyWith(
        sleepTimerMode: mode,
        sleepSecondsRemaining: remaining,
      ),
    );

    _sleepTimer = Timer.periodic(const Duration(seconds: 1), (timer) async {
      remaining--;
      if (remaining <= 0) {
        timer.cancel();
        _sleepTimer = null;
        await _fadeOutAndPause();
        _emit(
          _state.copyWith(
            sleepTimerMode: SleepTimerMode.off,
            clearSleepSeconds: true,
          ),
        );
      } else {
        _emit(_state.copyWith(sleepSecondsRemaining: remaining));
      }
    });
  }

  /// Synthesizes and plays a short preview sample using the currently configured provider.
  Future<void> testActiveVoice({required String language}) async {
    await _ensureAudioSession();
    final sampleText = language.startsWith('en')
        ? 'Welcome to Cronista. Every book becomes an immersive audiobook in your voice.'
        : 'Bienvenido a Cronista. Cada libro se transforma en un audiolibro envolvente con tu voz favorita.';

    await pause();
    final token = ++_playbackToken;

    if (_config.activeProvider == TtsProviderKind.systemNative) {
      final voiceId = language.startsWith('en')
          ? _config.systemVoiceEn
          : _config.systemVoiceEs;
      await _systemProvider.speakDirect(
        text: sampleText,
        language: language,
        voiceId: voiceId,
        speed: _config.speechRate,
      );
      return;
    }

    final provider = _resolveSynthesizingProvider();
    final request = _buildRequestForText(
      text: sampleText,
      language: language,
    );
    final result = await provider.synthesize(request);
    if (token != _playbackToken) return;
    await _playSynthesisResult(result, token);
  }

  /// Exports all cached/synthesized WAV sentences of [chapterIndex] into one
  /// seamless chapter `.wav` file inside the app's documents directory.
  Future<String> exportChapterToWav(int chapterIndex) async {
    if (kIsWeb) {
      throw const TtsProviderException(
        'La exportación directa de audiolibro a disco está disponible en Android/iOS.',
      );
    }
    if (_currentBook == null) {
      throw const TtsProviderException('Abre un libro antes de exportar.');
    }
    if (_config.activeProvider == TtsProviderKind.systemNative) {
      throw const TtsProviderException(
        'Para exportar audio usa el Motor Neuronal Local (Open Source), ElevenLabs o API Genérica (formato WAV).',
      );
    }

    final chapterSentences =
        _sentences.where((s) => s.chapterIndex == chapterIndex).toList();
    if (chapterSentences.isEmpty) {
      throw const TtsProviderException('El capítulo no contiene texto.');
    }

    final wavChunks = <Uint8List>[];
    for (final s in chapterSentences) {
      final res = await _synthesizeOrFetchCache(s.globalIndex);
      if (res.mimeType.contains('wav')) {
        wavChunks.add(res.audioBytes);
      }
    }

    final merged = WavEncoder.concatenateWavChunks(wavChunks);
    if (merged == null) {
      throw const TtsProviderException(
        'El proveedor activo generó MP3 en lugar de WAV. Selecciona el Motor Local (Kokoro/Piper) o formato WAV en API Genérica para exportar.',
      );
    }

    final docsDir = await getApplicationDocumentsDirectory();
    final exportDir = Directory(p.join(docsDir.path, 'cronista_audiobooks'));
    if (!await exportDir.exists()) {
      await exportDir.create(recursive: true);
    }

    final safeBook = _currentBook!.title
        .replaceAll(RegExp(r'[^a-zA-Z0-9áéíóúÁÉÍÓÚñÑ_-]+'), '_');
    final outPath =
        p.join(exportDir.path, '${safeBook}_cap_${chapterIndex + 1}.wav');
    await File(outPath).writeAsBytes(merged, flush: true);
    return outPath;
  }

  Future<void> _runPlaybackLoop(int startIndex, int token) async {
    var index = startIndex;
    final initialChapter = _sentences[startIndex].chapterIndex;

    while (index < _sentences.length && token == _playbackToken) {
      final sentence = _sentences[index];

      // Sleep timer: stop cleanly when entering the next chapter.
      if (_state.sleepTimerMode == SleepTimerMode.endOfChapter &&
          sentence.chapterIndex != initialChapter) {
        await _fadeOutAndPause();
        _emit(
          _state.copyWith(
            sleepTimerMode: SleepTimerMode.off,
            clearSleepSeconds: true,
          ),
        );
        return;
      }

      onProgressPersist?.call(
        _currentBook!.id,
        sentence.chapterIndex,
        sentence.globalIndex,
      );

      final speakable = AudiobookTextNormalizer.normalizeForSpeech(
        sentence.text,
        rules: _rules,
        language: _currentBook!.language,
      );

      if (speakable.isEmpty) {
        index++;
        continue;
      }

      _emit(
        _state.copyWith(
          isPlaying: true,
          isBuffering: _config.activeProvider != TtsProviderKind.systemNative,
          currentSentenceIndex: index,
          currentChapterIndex: sentence.chapterIndex,
          activeCharStart: -1,
          activeCharEnd: -1,
          clearError: true,
        ),
      );

      try {
        if (_config.activeProvider == TtsProviderKind.systemNative) {
          final voiceId = _currentBook!.language.startsWith('en')
              ? _config.systemVoiceEn
              : _config.systemVoiceEs;

          await _systemProvider.speakDirect(
            text: speakable,
            language: _currentBook!.language,
            voiceId: voiceId,
            speed: _config.speechRate,
            onWordProgress: (start, end, _) {
              if (token != _playbackToken) return;
              _emit(
                _state.copyWith(
                  isBuffering: false,
                  activeCharStart: start,
                  activeCharEnd: end,
                  hasNativeAlignment: true,
                ),
              );
            },
          );
        } else {
          // Trigger look-ahead prefetching for the next N sentences!
          _schedulePrefetch(index + 1, token);

          final result = await _getOrSynthesizeWithPrefetch(index);
          if (token != _playbackToken) return;

          _emit(
            _state.copyWith(
              isBuffering: false,
              durationMs: result.durationMs,
              usedCache: result.fromCache,
              hasNativeAlignment: result.hasNativeAlignment,
              prefetchedCount: _prefetchQueue.length,
            ),
          );

          await _playSynthesisResult(result, token);
        }
      } catch (err) {
        if (token != _playbackToken) return;
        _emit(
          _state.copyWith(
            isPlaying: false,
            isBuffering: false,
            errorMessage: err.toString(),
          ),
        );
        return;
      }

      if (token != _playbackToken) return;

      // Natural audiobook breathing pause after headings or paragraph endings.
      final nextSentence =
          (index + 1 < _sentences.length) ? _sentences[index + 1] : null;
      if (sentence.isHeading && _rules.headingPauseMs > 0) {
        await Future<void>.delayed(
          Duration(milliseconds: _rules.headingPauseMs),
        );
      } else if (nextSentence != null &&
          nextSentence.paragraphIndex != sentence.paragraphIndex &&
          _rules.paragraphPauseMs > 0) {
        await Future<void>.delayed(
          Duration(milliseconds: _rules.paragraphPauseMs),
        );
      }

      index++;
    }

    if (token == _playbackToken) {
      _emit(
        _state.copyWith(
          isPlaying: false,
          isBuffering: false,
          activeCharStart: -1,
          activeCharEnd: -1,
        ),
      );
    }
  }

  void _schedulePrefetch(int fromIndex, int token) {
    final lookAhead = _config.lookAheadCount.clamp(1, 5);
    // Clean old entries behind current playback.
    _prefetchQueue.removeWhere((k, _) => k < fromIndex - 1);

    for (var offset = 0; offset < lookAhead; offset++) {
      final idx = fromIndex + offset;
      if (idx >= _sentences.length) break;
      if (_prefetchQueue.containsKey(idx)) continue;

      final future = _synthesizeOrFetchCache(idx).catchError((Object e) {
        _prefetchQueue.remove(idx);
        throw e;
      });
      _prefetchQueue[idx] = future;
      // Swallow unhandled errors on speculative prefetch; foreground awaits catch it.
      unawaited(future.then((_) {
        if (token == _playbackToken) {
          _emit(_state.copyWith(prefetchedCount: _prefetchQueue.length));
        }
      }, onError: (_) {}));
    }
  }

  Future<SynthesisResult> _getOrSynthesizeWithPrefetch(int index) {
    final existing = _prefetchQueue.remove(index);
    if (existing != null) return existing;
    return _synthesizeOrFetchCache(index);
  }

  Future<SynthesisResult> _synthesizeOrFetchCache(int sentenceIndex) async {
    final sentence = _sentences[sentenceIndex];
    final lang = _currentBook?.language ?? 'es';
    final cleanText = AudiobookTextNormalizer.normalizeForSpeech(
      sentence.text,
      rules: _rules,
      language: lang,
    );

    final prevText = sentenceIndex > 0 ? _sentences[sentenceIndex - 1].text : null;
    final nextText = sentenceIndex + 1 < _sentences.length
        ? _sentences[sentenceIndex + 1].text
        : null;

    final provider = _resolveSynthesizingProvider();
    final request = _buildRequestForText(
      text: cleanText,
      language: lang,
      previousText: prevText,
      nextText: nextText,
    );

    final cacheKey = AudioCache.computeKey(
      provider.cacheNamespace(request),
      cleanText,
    );

    if (_config.enableAudioCache) {
      final cached = await audioCache.get(cacheKey);
      if (cached != null) return cached;
    }

    final synthesized = await provider.synthesize(request);
    if (_config.enableAudioCache) {
      unawaited(audioCache.put(cacheKey, synthesized));
    }
    return synthesized;
  }

  Future<void> _playSynthesisResult(SynthesisResult result, int token) async {
    await _positionSub?.cancel();
    await _player.stop();
    await _player.setVolume(1.0);
    await _player.setSpeed(_config.speechRate.clamp(0.5, 2.5));

    await _player.setAudioSource(
      _BytesAudioSource(result.audioBytes, result.mimeType),
    );

    final completer = Completer<void>();
    late final StreamSubscription<PlayerState> stateSub;

    stateSub = _player.playerStateStream.listen((playerState) {
      if (playerState.processingState == ProcessingState.completed) {
        if (!completer.isCompleted) completer.complete();
      }
    });

    _positionSub = _player.positionStream.listen((position) {
      if (token != _playbackToken) return;
      final ms = position.inMilliseconds;
      final wordIdx =
          WordAligner.findActiveWordIndex(result.wordBoundaries, ms);
      if (wordIdx >= 0 && wordIdx < result.wordBoundaries.length) {
        final boundary = result.wordBoundaries[wordIdx];
        _emit(
          _state.copyWith(
            positionMs: ms,
            activeCharStart: boundary.charStart,
            activeCharEnd: boundary.charEnd,
          ),
        );
      } else {
        _emit(_state.copyWith(positionMs: ms));
      }
    });

    unawaited(_player.play());
    try {
      await completer.future;
    } finally {
      await stateSub.cancel();
      await _positionSub?.cancel();
      _positionSub = null;
    }
  }

  TtsProvider _resolveSynthesizingProvider() {
    switch (_config.activeProvider) {
      case TtsProviderKind.sherpaLocal:
        final pack = LocalVoicePack.catalog.firstWhere(
          (p) => p.id == _config.sherpaPackId,
          orElse: () => LocalVoicePack.catalog.first,
        );
        if (_cachedSherpaProvider == null || _cachedSherpaPackId != pack.id) {
          _cachedSherpaProvider?.dispose();
          _cachedSherpaPackId = pack.id;
          _cachedSherpaProvider = SherpaLocalProvider(
            pack: pack,
            packManager: packManager,
          );
        }
        return _cachedSherpaProvider!;

      case TtsProviderKind.elevenLabs:
        return ElevenLabsProvider(
          apiKey: _config.elevenLabsApiKey,
          modelId: _config.elevenLabsModelId,
          stability: _config.elevenLabsStability,
          similarityBoost: _config.elevenLabsSimilarityBoost,
          style: _config.elevenLabsStyle,
        );

      case TtsProviderKind.openaiCompatible:
        return OpenAiCompatibleProvider(
          baseUrl: _config.genericBaseUrl,
          model: _config.genericModel,
          apiKey: _config.genericApiKey,
          responseFormat: _config.genericResponseFormat,
        );

      case TtsProviderKind.systemNative:
        return _systemProvider;
    }
  }

  SynthesisRequest _buildRequestForText({
    required String text,
    required String language,
    String? previousText,
    String? nextText,
  }) {
    final isEn = language.toLowerCase().startsWith('en');
    final voiceId = switch (_config.activeProvider) {
      TtsProviderKind.sherpaLocal => _config.sherpaPackId,
      TtsProviderKind.elevenLabs => _config.elevenLabsVoiceId,
      TtsProviderKind.openaiCompatible =>
        isEn ? _config.genericVoiceEn : _config.genericVoiceEs,
      TtsProviderKind.systemNative =>
        isEn ? _config.systemVoiceEn : _config.systemVoiceEs,
    };

    return SynthesisRequest(
      text: text,
      language: language,
      voiceId: voiceId,
      speed: _config.activeProvider == TtsProviderKind.sherpaLocal
          ? 1.0 // Speed applied smoothly in just_audio so cache is reused!
          : 1.0,
      previousText: previousText,
      nextText: nextText,
      speakerId: _config.sherpaSpeakerId,
    );
  }

  String _describeActiveProvider() {
    return switch (_config.activeProvider) {
      TtsProviderKind.sherpaLocal => 'Kokoro / Piper Local (Offline)',
      TtsProviderKind.systemNative => 'Voz del Sistema (Gratis)',
      TtsProviderKind.elevenLabs => 'ElevenLabs · ${_config.elevenLabsVoiceName}',
      TtsProviderKind.openaiCompatible => 'API Genérica · ${_config.genericModel}',
    };
  }

  Future<void> _fadeOutAndPause() async {
    try {
      for (var vol = 0.8; vol >= 0.0; vol -= 0.2) {
        await _player.setVolume(vol.clamp(0.0, 1.0));
        await Future<void>.delayed(const Duration(milliseconds: 220));
      }
    } catch (_) {}
    await pause();
  }

  Future<void> _stopActiveOutputOnly() async {
    await _positionSub?.cancel();
    _positionSub = null;
    try {
      await _player.stop();
    } catch (_) {}
    try {
      await _systemProvider.stop();
    } catch (_) {}
  }

  Future<void> dispose() async {
    _sleepTimer?.cancel();
    await stop();
    await _player.dispose();
    await _systemProvider.dispose();
    await _cachedSherpaProvider?.dispose();
    await _stateController.close();
  }
}
