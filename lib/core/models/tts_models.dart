import 'dart:typed_data';

/// Supported TTS provider engines inside Cronista's pluggable architecture.
enum TtsProviderKind {
  sherpaLocal(
    'sherpa_local',
    'Motor Neuronal Local (Open Source)',
    'Kokoro-82M y Piper VITS offline en tu dispositivo · Costo \$0',
  ),
  systemNative(
    'system_native',
    'Voz del Sistema (Instantánea)',
    'Motor integrado de Android/iOS sin descargas · Costo \$0',
  ),
  elevenLabs(
    'elevenlabs',
    'ElevenLabs (Calidad Estudio)',
    'Voces hiperrealistas con sincronización exacta y continuidad prosódica',
  ),
  openaiCompatible(
    'openai_compatible',
    'API Genérica OpenAI-Compatible',
    'Conecta Kokoro-FastAPI, Qwen3-TTS, OpenAI, Fish Audio o cualquier servidor',
  );

  const TtsProviderKind(this.id, this.title, this.subtitle);
  final String id;
  final String title;
  final String subtitle;

  static TtsProviderKind fromId(String? id) {
    return TtsProviderKind.values.firstWhere(
      (k) => k.id == id,
      orElse: () => TtsProviderKind.sherpaLocal,
    );
  }
}

/// Capabilities advertised by each TTS provider adapter.
class TtsProviderCapabilities {
  const TtsProviderCapabilities({
    required this.offline,
    required this.freeOpenSource,
    required this.nativeWordTimestamps,
    required this.supportsProsodyContext,
    required this.supportsAudioCache,
    required this.supportsExport,
  });

  final bool offline;
  final bool freeOpenSource;
  final bool nativeWordTimestamps;
  final bool supportsProsodyContext;
  final bool supportsAudioCache;
  final bool supportsExport;
}

/// Voice metadata across all providers.
class VoiceProfile {
  const VoiceProfile({
    required this.id,
    required this.name,
    required this.language,
    required this.providerKind,
    this.accent,
    this.gender,
    this.description,
    this.speakerId = 0,
    this.isInstalled = true,
    this.modelPackId,
    this.sizeMb,
  });

  final String id;
  final String name;
  final String language; // e.g. 'es', 'es-ES', 'es-MX', 'en-US', 'en-GB'
  final TtsProviderKind providerKind;
  final String? accent;
  final String? gender;
  final String? description;
  final int speakerId;
  final bool isInstalled;
  final String? modelPackId;
  final int? sizeMb;

  String get languageGroup => language.toLowerCase().startsWith('es')
      ? 'es'
      : language.toLowerCase().startsWith('en')
          ? 'en'
          : language.toLowerCase();
}

/// Word-level timing boundary for synchronized karaoke read-along.
class WordBoundary {
  const WordBoundary({
    required this.word,
    required this.charStart,
    required this.charEnd,
    required this.startMs,
    required this.endMs,
  });

  final String word;
  final int charStart;
  final int charEnd;
  final int startMs;
  final int endMs;

  Map<String, dynamic> toJson() => {
        'word': word,
        'charStart': charStart,
        'charEnd': charEnd,
        'startMs': startMs,
        'endMs': endMs,
      };

  factory WordBoundary.fromJson(Map<String, dynamic> json) => WordBoundary(
        word: json['word'] as String,
        charStart: json['charStart'] as int,
        charEnd: json['charEnd'] as int,
        startMs: json['startMs'] as int,
        endMs: json['endMs'] as int,
      );
}

/// Request sent to any [TtsProvider].
class SynthesisRequest {
  const SynthesisRequest({
    required this.text,
    required this.language,
    required this.voiceId,
    this.speed = 1.0,
    this.previousText,
    this.nextText,
    this.speakerId = 0,
  });

  final String text;
  final String language;
  final String voiceId;
  final double speed;
  final String? previousText;
  final String? nextText;
  final int speakerId;
}

/// Synthesized audio buffer with timing alignment for playback & caching.
class SynthesisResult {
  const SynthesisResult({
    required this.audioBytes,
    required this.mimeType,
    required this.durationMs,
    required this.wordBoundaries,
    required this.fromCache,
    this.hasNativeAlignment = false,
  });

  final Uint8List audioBytes;
  final String mimeType; // 'audio/wav', 'audio/mpeg', 'audio/ogg'
  final int durationMs;
  final List<WordBoundary> wordBoundaries;
  final bool fromCache;
  final bool hasNativeAlignment;
}

/// Preset definition for the Generic OpenAI-Compatible TTS connector.
class GenericApiPreset {
  const GenericApiPreset({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.model,
    required this.defaultVoiceEs,
    required this.defaultVoiceEn,
    required this.requiresKey,
    required this.badge,
  });

  final String id;
  final String name;
  final String baseUrl;
  final String model;
  final String defaultVoiceEs;
  final String defaultVoiceEn;
  final bool requiresKey;
  final String badge;

  static const presets = <GenericApiPreset>[
    GenericApiPreset(
      id: 'kokoro_fastapi',
      name: 'Kokoro-FastAPI (Self-Hosted)',
      baseUrl: 'http://192.168.1.100:8880/v1',
      model: 'kokoro',
      defaultVoiceEs: 'ef_dora',
      defaultVoiceEn: 'af_heart',
      requiresKey: false,
      badge: 'Open Source',
    ),
    GenericApiPreset(
      id: 'qwen3_tts',
      name: 'Qwen3-TTS / Speaches Local',
      baseUrl: 'http://192.168.1.100:8000/v1',
      model: 'qwen3-tts-1.7b',
      defaultVoiceEs: 'spanish_narrator',
      defaultVoiceEn: 'english_narrator',
      requiresKey: false,
      badge: 'Open Source',
    ),
    GenericApiPreset(
      id: 'openai_tts',
      name: 'OpenAI Audio Speech',
      baseUrl: 'https://api.openai.com/v1',
      model: 'gpt-4o-mini-tts',
      defaultVoiceEs: 'sage',
      defaultVoiceEn: 'nova',
      requiresKey: true,
      badge: 'Cloud API',
    ),
    GenericApiPreset(
      id: 'deepinfra_kokoro',
      name: 'DeepInfra (Kokoro / Qwen)',
      baseUrl: 'https://api.deepinfra.com/v1/openai',
      model: 'hexgrad/Kokoro-82M',
      defaultVoiceEs: 'ef_dora',
      defaultVoiceEn: 'af_bella',
      requiresKey: true,
      badge: 'Cloud API',
    ),
  ];
}

/// Downloadable open-source ONNX voice model pack for `sherpa_onnx`.
class LocalVoicePack {
  const LocalVoicePack({
    required this.id,
    required this.name,
    required this.engineLabel,
    required this.language,
    required this.accent,
    required this.gender,
    required this.sizeMb,
    required this.archiveUrl,
    required this.extractedFolderName,
    required this.modelFile,
    required this.tokensFile,
    required this.license,
    this.voicesFile,
    this.lexiconFile,
    this.dataDir,
    this.isKokoro = false,
    this.speakers = const [],
  });

  final String id;
  final String name;
  final String engineLabel;
  final String language;
  final String accent;
  final String gender;
  final int sizeMb;
  final String archiveUrl;
  final String extractedFolderName;
  final String modelFile;
  final String tokensFile;
  final String license;
  final String? voicesFile;
  final String? lexiconFile;
  final String? dataDir;
  final bool isKokoro;
  final List<LocalSpeakerPreset> speakers;

  /// Curated catalog of official open-source sherpa-onnx Spanish & English voice packs.
  static const catalog = <LocalVoicePack>[
    LocalVoicePack(
      id: 'piper_es_mx_ald',
      name: 'Aldo · Español Latino (Piper VITS)',
      engineLabel: 'Piper VITS · ONNX',
      language: 'es-MX',
      accent: 'Latinoamérica (MX)',
      gender: 'Masculina',
      sizeMb: 64,
      archiveUrl:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-es_MX-ald-medium.tar.bz2',
      extractedFolderName: 'vits-piper-es_MX-ald-medium',
      modelFile: 'es_MX-ald-medium.onnx',
      tokensFile: 'tokens.txt',
      dataDir: 'espeak-ng-data',
      license: 'MIT / Open Weights',
    ),
    LocalVoicePack(
      id: 'piper_es_es_davefx',
      name: 'David · Español España (Piper VITS)',
      engineLabel: 'Piper VITS · ONNX',
      language: 'es-ES',
      accent: 'España',
      gender: 'Masculina',
      sizeMb: 64,
      archiveUrl:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-es_ES-davefx-medium.tar.bz2',
      extractedFolderName: 'vits-piper-es_ES-davefx-medium',
      modelFile: 'es_ES-davefx-medium.onnx',
      tokensFile: 'tokens.txt',
      dataDir: 'espeak-ng-data',
      license: 'MIT / Open Weights',
    ),
    LocalVoicePack(
      id: 'piper_es_mx_claude',
      name: 'Claudia · Español Latino Alta Calidad (Piper)',
      engineLabel: 'Piper VITS High · ONNX',
      language: 'es-MX',
      accent: 'Latinoamérica (MX)',
      gender: 'Femenina',
      sizeMb: 75,
      archiveUrl:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-es_MX-claude-high.tar.bz2',
      extractedFolderName: 'vits-piper-es_MX-claude-high',
      modelFile: 'es_MX-claude-high.onnx',
      tokensFile: 'tokens.txt',
      dataDir: 'espeak-ng-data',
      license: 'MIT / Open Weights',
    ),
    LocalVoicePack(
      id: 'kokoro_multi_v1',
      name: 'Kokoro-82M v1.0 · Estudio Multilingüe (ES/EN)',
      engineLabel: 'Kokoro-82M · Apache 2.0',
      language: 'es',
      accent: 'Español + Inglés US/UK (53 voces)',
      gender: 'Multivoz',
      sizeMb: 120,
      archiveUrl:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/kokoro-int8-multi-lang-v1_0.tar.bz2',
      extractedFolderName: 'kokoro-int8-multi-lang-v1_0',
      modelFile: 'model.int8.onnx',
      voicesFile: 'voices.bin',
      tokensFile: 'tokens.txt',
      dataDir: 'espeak-ng-data',
      license: 'Apache 2.0',
      isKokoro: true,
      speakers: [
        LocalSpeakerPreset(sid: 28, name: 'Dora (Español)', language: 'es'),
        LocalSpeakerPreset(sid: 29, name: 'Alex (Español)', language: 'es'),
        LocalSpeakerPreset(sid: 0, name: 'Heart (English US)', language: 'en-US'),
        LocalSpeakerPreset(sid: 3, name: 'Bella (English US)', language: 'en-US'),
        LocalSpeakerPreset(sid: 11, name: 'Adam (English US)', language: 'en-US'),
        LocalSpeakerPreset(sid: 21, name: 'George (English UK)', language: 'en-GB'),
      ],
    ),
    LocalVoicePack(
      id: 'piper_en_us_lessac',
      name: 'Lessac · English US High (Piper VITS)',
      engineLabel: 'Piper VITS High · ONNX',
      language: 'en-US',
      accent: 'United States',
      gender: 'Female',
      sizeMb: 75,
      archiveUrl:
          'https://github.com/k2-fsa/sherpa-onnx/releases/download/tts-models/vits-piper-en_US-lessac-high.tar.bz2',
      extractedFolderName: 'vits-piper-en_US-lessac-high',
      modelFile: 'en_US-lessac-high.onnx',
      tokensFile: 'tokens.txt',
      dataDir: 'espeak-ng-data',
      license: 'MIT / Open Weights',
    ),
  ];
}

class LocalSpeakerPreset {
  const LocalSpeakerPreset({
    required this.sid,
    required this.name,
    required this.language,
  });

  final int sid;
  final String name;
  final String language;
}

/// Persisted configuration for all pluggable TTS providers.
class TtsConfiguration {
  const TtsConfiguration({
    this.activeProvider = TtsProviderKind.systemNative,
    this.sherpaPackId = 'kokoro_multi_v1',
    this.sherpaSpeakerId = 28,
    this.systemVoiceEs = '',
    this.systemVoiceEn = '',
    this.elevenLabsApiKey = '',
    this.elevenLabsModelId = 'eleven_multilingual_v2',
    this.elevenLabsVoiceId = 'EXAVITQu4vr4xnSDxMaL',
    this.elevenLabsVoiceName = 'Sarah (Multilingual)',
    this.elevenLabsStability = 0.50,
    this.elevenLabsSimilarityBoost = 0.75,
    this.elevenLabsStyle = 0.15,
    this.genericBaseUrl = 'http://192.168.1.100:8880/v1',
    this.genericApiKey = '',
    this.genericModel = 'kokoro',
    this.genericVoiceEs = 'ef_dora',
    this.genericVoiceEn = 'af_heart',
    this.genericResponseFormat = 'mp3',
    this.speechRate = 1.0,
    this.enableAudioCache = true,
    this.lookAheadCount = 3,
  });

  final TtsProviderKind activeProvider;
  final String sherpaPackId;
  final int sherpaSpeakerId;
  final String systemVoiceEs;
  final String systemVoiceEn;

  // ElevenLabs native settings
  final String elevenLabsApiKey;
  final String elevenLabsModelId;
  final String elevenLabsVoiceId;
  final String elevenLabsVoiceName;
  final double elevenLabsStability;
  final double elevenLabsSimilarityBoost;
  final double elevenLabsStyle;

  // Generic OpenAI-compatible provider settings
  final String genericBaseUrl;
  final String genericApiKey;
  final String genericModel;
  final String genericVoiceEs;
  final String genericVoiceEn;
  final String genericResponseFormat;

  // Global audiobook engine settings
  final double speechRate;
  final bool enableAudioCache;
  final int lookAheadCount;

  TtsConfiguration copyWith({
    TtsProviderKind? activeProvider,
    String? sherpaPackId,
    int? sherpaSpeakerId,
    String? systemVoiceEs,
    String? systemVoiceEn,
    String? elevenLabsApiKey,
    String? elevenLabsModelId,
    String? elevenLabsVoiceId,
    String? elevenLabsVoiceName,
    double? elevenLabsStability,
    double? elevenLabsSimilarityBoost,
    double? elevenLabsStyle,
    String? genericBaseUrl,
    String? genericApiKey,
    String? genericModel,
    String? genericVoiceEs,
    String? genericVoiceEn,
    String? genericResponseFormat,
    double? speechRate,
    bool? enableAudioCache,
    int? lookAheadCount,
  }) {
    return TtsConfiguration(
      activeProvider: activeProvider ?? this.activeProvider,
      sherpaPackId: sherpaPackId ?? this.sherpaPackId,
      sherpaSpeakerId: sherpaSpeakerId ?? this.sherpaSpeakerId,
      systemVoiceEs: systemVoiceEs ?? this.systemVoiceEs,
      systemVoiceEn: systemVoiceEn ?? this.systemVoiceEn,
      elevenLabsApiKey: elevenLabsApiKey ?? this.elevenLabsApiKey,
      elevenLabsModelId: elevenLabsModelId ?? this.elevenLabsModelId,
      elevenLabsVoiceId: elevenLabsVoiceId ?? this.elevenLabsVoiceId,
      elevenLabsVoiceName: elevenLabsVoiceName ?? this.elevenLabsVoiceName,
      elevenLabsStability: elevenLabsStability ?? this.elevenLabsStability,
      elevenLabsSimilarityBoost:
          elevenLabsSimilarityBoost ?? this.elevenLabsSimilarityBoost,
      elevenLabsStyle: elevenLabsStyle ?? this.elevenLabsStyle,
      genericBaseUrl: genericBaseUrl ?? this.genericBaseUrl,
      genericApiKey: genericApiKey ?? this.genericApiKey,
      genericModel: genericModel ?? this.genericModel,
      genericVoiceEs: genericVoiceEs ?? this.genericVoiceEs,
      genericVoiceEn: genericVoiceEn ?? this.genericVoiceEn,
      genericResponseFormat:
          genericResponseFormat ?? this.genericResponseFormat,
      speechRate: speechRate ?? this.speechRate,
      enableAudioCache: enableAudioCache ?? this.enableAudioCache,
      lookAheadCount: lookAheadCount ?? this.lookAheadCount,
    );
  }

  Map<String, dynamic> toJson() => {
        'activeProvider': activeProvider.id,
        'sherpaPackId': sherpaPackId,
        'sherpaSpeakerId': sherpaSpeakerId,
        'systemVoiceEs': systemVoiceEs,
        'systemVoiceEn': systemVoiceEn,
        'elevenLabsApiKey': elevenLabsApiKey,
        'elevenLabsModelId': elevenLabsModelId,
        'elevenLabsVoiceId': elevenLabsVoiceId,
        'elevenLabsVoiceName': elevenLabsVoiceName,
        'elevenLabsStability': elevenLabsStability,
        'elevenLabsSimilarityBoost': elevenLabsSimilarityBoost,
        'elevenLabsStyle': elevenLabsStyle,
        'genericBaseUrl': genericBaseUrl,
        'genericApiKey': genericApiKey,
        'genericModel': genericModel,
        'genericVoiceEs': genericVoiceEs,
        'genericVoiceEn': genericVoiceEn,
        'genericResponseFormat': genericResponseFormat,
        'speechRate': speechRate,
        'enableAudioCache': enableAudioCache,
        'lookAheadCount': lookAheadCount,
      };

  factory TtsConfiguration.fromJson(Map<String, dynamic> json) =>
      TtsConfiguration(
        activeProvider:
            TtsProviderKind.fromId(json['activeProvider'] as String?),
        sherpaPackId: json['sherpaPackId'] as String? ?? 'kokoro_multi_v1',
        sherpaSpeakerId: json['sherpaSpeakerId'] as int? ?? 28,
        systemVoiceEs: json['systemVoiceEs'] as String? ?? '',
        systemVoiceEn: json['systemVoiceEn'] as String? ?? '',
        elevenLabsApiKey: json['elevenLabsApiKey'] as String? ?? '',
        elevenLabsModelId:
            json['elevenLabsModelId'] as String? ?? 'eleven_multilingual_v2',
        elevenLabsVoiceId:
            json['elevenLabsVoiceId'] as String? ?? 'EXAVITQu4vr4xnSDxMaL',
        elevenLabsVoiceName:
            json['elevenLabsVoiceName'] as String? ?? 'Sarah (Multilingual)',
        elevenLabsStability:
            (json['elevenLabsStability'] as num?)?.toDouble() ?? 0.50,
        elevenLabsSimilarityBoost:
            (json['elevenLabsSimilarityBoost'] as num?)?.toDouble() ?? 0.75,
        elevenLabsStyle:
            (json['elevenLabsStyle'] as num?)?.toDouble() ?? 0.15,
        genericBaseUrl: json['genericBaseUrl'] as String? ??
            'http://192.168.1.100:8880/v1',
        genericApiKey: json['genericApiKey'] as String? ?? '',
        genericModel: json['genericModel'] as String? ?? 'kokoro',
        genericVoiceEs: json['genericVoiceEs'] as String? ?? 'ef_dora',
        genericVoiceEn: json['genericVoiceEn'] as String? ?? 'af_heart',
        genericResponseFormat:
            json['genericResponseFormat'] as String? ?? 'mp3',
        speechRate: (json['speechRate'] as num?)?.toDouble() ?? 1.0,
        enableAudioCache: json['enableAudioCache'] as bool? ?? true,
        lookAheadCount: json['lookAheadCount'] as int? ?? 3,
      );
}
