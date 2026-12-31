export type BookFormat = 'epub' | 'pdf' | 'docx' | 'markdown' | 'txt';
export type CronistaThemeMode = 'marfil' | 'sepia' | 'nocturna' | 'oled';
export type ReaderFontFamily = 'newsreader' | 'literata' | 'jakarta' | 'mono';
export type ReaderPageTurnMode = 'curl' | 'slide' | 'fade' | 'scroll';
export type AmbientPresetId =
  | 'off'
  | 'mystery'
  | 'rain_library'
  | 'fireplace'
  | 'cosmos'
  | 'fantasy'
  | 'piano_nocturne'
  | 'custom';
export type HighlightColor = 'amber' | 'sage' | 'indigo' | 'crimson';
export type TtsProviderKind =
  | 'local_onnx'
  | 'system_native'
  | 'eleven_labs'
  | 'openai_compatible';
export type SleepTimerMode = 'off' | 'min15' | 'min30' | 'min45' | 'end_of_chapter';

export interface BookSentence {
  globalIndex: number;
  chapterIndex: number;
  paragraphIndex: number;
  sentenceIndexInParagraph: number;
  text: string;
  isHeading: boolean;
  isDialogue: boolean;
  sourcePage?: number | null;
}

export interface BookParagraph {
  index: number;
  text: string;
  sentences: BookSentence[];
  isHeading: boolean;
  isQuote: boolean;
  sourcePage?: number | null;
}

export interface BookChapter {
  index: number;
  title: string;
  paragraphs: BookParagraph[];
  startPage?: number | null;
}

export interface BookBookmark {
  id: string;
  chapterIndex: number;
  sentenceGlobalIndex: number;
  excerpt: string;
  createdAt: string;
  note?: string;
}

export interface BookHighlight {
  id: string;
  chapterIndex: number;
  sentenceGlobalIndex: number;
  text: string;
  color: HighlightColor;
  note?: string | null;
  createdAt: string;
}

export interface ReaderMemoryHit {
  chapterIndex: number;
  chapterTitle: string;
  sentenceGlobalIndex: number;
  excerpt: string;
}

export interface ReaderMemoryResult {
  query: string;
  totalMentionsSoFar: number;
  firstMention?: ReaderMemoryHit | null;
  recentMentions: ReaderMemoryHit[];
}

export interface Book {
  id: string;
  title: string;
  author: string;
  format: BookFormat;
  language: 'es' | 'en' | string;
  chapters: BookChapter[];
  addedAt: string;
  coverAssetPath?: string | null;
  coverBase64?: string | null;
  description?: string | null;
  lastOpenedAt?: string | null;
  currentChapterIndex: number;
  currentSentenceIndex: number;
  bookmarks: BookBookmark[];
  highlights?: BookHighlight[];
  isSample: boolean;
}

export interface WordBoundary {
  word: string;
  charStart: number;
  charEnd: number;
  startMs: number;
  endMs: number;
}

export interface SynthesisRequest {
  text: string;
  language: string;
  voiceId: string;
  speed: number;
  previousText?: string;
  nextText?: string;
  isDialogue?: boolean;
  blendVoiceId?: string;
  blendRatio?: number;
}

export interface SynthesisPayload {
  audioBase64: string;
  mimeType: string;
  durationMs: number;
  wordBoundaries: WordBoundary[];
  fromCache: boolean;
  hasNativeAlignment: boolean;
}

export interface VoiceProfile {
  id: string;
  name: string;
  language: string;
  providerKind: TtsProviderKind;
  accent?: string;
  gender?: string;
  description?: string;
}

export interface PronunciationRule {
  id: string;
  pattern: string;
  replacement: string;
  isRegex: boolean;
  caseSensitive: boolean;
  enabled: boolean;
}

export interface NarrationRules {
  skipBracketCitations: boolean;
  skipUrls: boolean;
  skipLongParentheticals: boolean;
  smartPdfCleaning: boolean;
  headingPauseMs: number;
  paragraphPauseMs: number;
  expandCommonAbbreviations: boolean;
  autoFollowScroll: boolean;
  customRules: PronunciationRule[];
}

export type OnnxArchitecture = 'kokoro_82m' | 'piper_vits';

export interface OnnxVoicePack {
  id: string;
  architecture: OnnxArchitecture;
  name: string;
  engineLabel: string;
  language: string;
  accent: string;
  gender: string;
  quality: string;
  sizeMb: number;
  license: string;
  modelUrl: string;
  configUrl: string;
  voiceUrl?: string;
  sharedModelKey?: string;
  installed: boolean;
}

export interface TtsConfiguration {
  activeProvider: TtsProviderKind;
  localOnnxPackId: string;
  systemVoiceEs: string;
  systemVoiceEn: string;
  elevenLabsApiKey: string;
  elevenLabsModelId: string;
  elevenLabsVoiceId: string;
  elevenLabsVoiceName: string;
  elevenLabsStability: number;
  elevenLabsSimilarityBoost: number;
  elevenLabsStyle: number;
  genericBaseUrl: string;
  genericApiKey: string;
  genericModel: string;
  genericVoiceEs: string;
  genericVoiceEn: string;
  genericResponseFormat: 'mp3' | 'wav';
  speechRate: number;
  enableAudioCache: boolean;
  lookAheadCount: number;
  theaterDialogueEnabled: boolean;
  dialogueOnnxPackId: string;
  kokoroBlendPackId: string;
  kokoroBlendRatio: number;
  adaptiveProsodyPacing: boolean;
}

const KOKORO_MODEL_URL =
  'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/onnx/model_quantized.onnx';
const KOKORO_TOKENIZER_URL =
  'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/tokenizer.json';

export const BUILTIN_ONNX_PACKS: OnnxVoicePack[] = [
  {
    id: 'kokoro_es_ef_dora',
    architecture: 'kokoro_82m',
    name: 'Dora · Kokoro-82M Español HD',
    engineLabel: 'Kokoro-82M Q8 · 24 kHz ONNX',
    language: 'es-ES',
    accent: 'Español Neutro',
    gender: 'Femenina',
    quality: 'Estudio · Ultra Natural',
    sizeMb: 92,
    license: 'Apache-2.0',
    modelUrl: KOKORO_MODEL_URL,
    configUrl: KOKORO_TOKENIZER_URL,
    voiceUrl:
      'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/ef_dora.bin',
    sharedModelKey: 'kokoro_v1_0_q8',
    installed: false,
  },
  {
    id: 'kokoro_es_em_alex',
    architecture: 'kokoro_82m',
    name: 'Alex · Kokoro-82M Español HD',
    engineLabel: 'Kokoro-82M Q8 · 24 kHz ONNX',
    language: 'es-ES',
    accent: 'Español Neutro',
    gender: 'Masculina',
    quality: 'Estudio · Profunda',
    sizeMb: 92,
    license: 'Apache-2.0',
    modelUrl: KOKORO_MODEL_URL,
    configUrl: KOKORO_TOKENIZER_URL,
    voiceUrl:
      'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/em_alex.bin',
    sharedModelKey: 'kokoro_v1_0_q8',
    installed: false,
  },
  {
    id: 'kokoro_en_af_heart',
    architecture: 'kokoro_82m',
    name: 'Heart · Kokoro-82M English Studio',
    engineLabel: 'Kokoro-82M Q8 · 24 kHz ONNX',
    language: 'en-US',
    accent: 'United States',
    gender: 'Female',
    quality: 'Frontier · Audiobook',
    sizeMb: 92,
    license: 'Apache-2.0',
    modelUrl: KOKORO_MODEL_URL,
    configUrl: KOKORO_TOKENIZER_URL,
    voiceUrl:
      'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/af_heart.bin',
    sharedModelKey: 'kokoro_v1_0_q8',
    installed: false,
  },
  {
    id: 'kokoro_en_af_bella',
    architecture: 'kokoro_82m',
    name: 'Bella · Kokoro-82M Warm',
    engineLabel: 'Kokoro-82M Q8 · 24 kHz ONNX',
    language: 'en-US',
    accent: 'United States',
    gender: 'Female',
    quality: 'Studio · Expressive',
    sizeMb: 92,
    license: 'Apache-2.0',
    modelUrl: KOKORO_MODEL_URL,
    configUrl: KOKORO_TOKENIZER_URL,
    voiceUrl:
      'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/af_bella.bin',
    sharedModelKey: 'kokoro_v1_0_q8',
    installed: false,
  },
  {
    id: 'kokoro_en_bm_george',
    architecture: 'kokoro_82m',
    name: 'George · Kokoro-82M British',
    engineLabel: 'Kokoro-82M Q8 · 24 kHz ONNX',
    language: 'en-GB',
    accent: 'United Kingdom',
    gender: 'Male',
    quality: 'Studio · Literary',
    sizeMb: 92,
    license: 'Apache-2.0',
    modelUrl: KOKORO_MODEL_URL,
    configUrl: KOKORO_TOKENIZER_URL,
    voiceUrl:
      'https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/bm_george.bin',
    sharedModelKey: 'kokoro_v1_0_q8',
    installed: false,
  },
  {
    id: 'piper_es_mx_claude',
    architecture: 'piper_vits',
    name: 'Claudia · Español Latino HD',
    engineLabel: 'Piper VITS High · ONNX Runtime',
    language: 'es-MX',
    accent: 'Latinoamérica (MX)',
    gender: 'Femenina',
    quality: 'Alta · Audiolibro',
    sizeMb: 75,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/claude/high/es_MX-claude-high.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/claude/high/es_MX-claude-high.onnx.json',
    installed: false,
  },
  {
    id: 'piper_es_mx_ald',
    architecture: 'piper_vits',
    name: 'Aldo · Español Latino',
    engineLabel: 'Piper VITS · ONNX Runtime',
    language: 'es-MX',
    accent: 'Latinoamérica (MX)',
    gender: 'Masculina',
    quality: 'Media · Rápida',
    sizeMb: 63,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/ald/medium/es_MX-ald-medium.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/ald/medium/es_MX-ald-medium.onnx.json',
    installed: false,
  },
  {
    id: 'piper_es_es_davefx',
    architecture: 'piper_vits',
    name: 'David · Español España',
    engineLabel: 'Piper VITS · ONNX Runtime',
    language: 'es-ES',
    accent: 'España',
    gender: 'Masculina',
    quality: 'Media · Clara',
    sizeMb: 63,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_ES/davefx/medium/es_ES-davefx-medium.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_ES/davefx/medium/es_ES-davefx-medium.onnx.json',
    installed: false,
  },
  {
    id: 'piper_es_ar_daniela',
    architecture: 'piper_vits',
    name: 'Daniela · Español Río de la Plata',
    engineLabel: 'Piper VITS High · ONNX Runtime',
    language: 'es-AR',
    accent: 'Argentina / Cono Sur',
    gender: 'Femenina',
    quality: 'Alta · Natural',
    sizeMb: 75,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_AR/daniela/high/es_AR-daniela-high.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_AR/daniela/high/es_AR-daniela-high.onnx.json',
    installed: false,
  },
  {
    id: 'piper_en_us_lessac',
    architecture: 'piper_vits',
    name: 'Lessac · English US Studio',
    engineLabel: 'Piper VITS High · ONNX Runtime',
    language: 'en-US',
    accent: 'United States',
    gender: 'Female',
    quality: 'High · Audiobook',
    sizeMb: 75,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/high/en_US-lessac-high.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/high/en_US-lessac-high.onnx.json',
    installed: false,
  },
  {
    id: 'piper_en_gb_cori',
    architecture: 'piper_vits',
    name: 'Cori · English UK Classic',
    engineLabel: 'Piper VITS High · ONNX Runtime',
    language: 'en-GB',
    accent: 'United Kingdom',
    gender: 'Female',
    quality: 'High · Literary',
    sizeMb: 75,
    license: 'MIT / Open Weights',
    modelUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/cori/high/en_GB-cori-high.onnx',
    configUrl: 'https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/cori/high/en_GB-cori-high.onnx.json',
    installed: false,
  },
];

export interface ReaderPreferences {
  themeMode: CronistaThemeMode;
  fontFamily: ReaderFontFamily;
  fontSize: number;
  lineHeight: number;
  maxWidth: number;
  justifyText: boolean;
  highlightWordLevel: boolean;
  pageTurnMode: ReaderPageTurnMode;
  extraDimLevel: number;
  immersiveTapToHide: boolean;
  volumeKeysTurnPages: boolean;
}

export interface AmbientSoundConfig {
  preset: AmbientPresetId;
  volume: number;
  autoDuck: boolean;
  playOnlyWhileNarrating: boolean;
  adaptiveChapterMood: boolean;
  customTrackName: string | null;
  customTrackDataUrl: string | null;
}

export interface AmbientPresetMeta {
  id: AmbientPresetId;
  name: string;
  subtitle: string;
  badge: string;
}

export const AMBIENT_PRESETS: AmbientPresetMeta[] = [
  {
    id: 'off',
    name: 'Sin fondo',
    subtitle: 'Solo la voz pura del narrador',
    badge: 'Silencio',
  },
  {
    id: 'mystery',
    name: 'Misterio Nocturno',
    subtitle: 'Cuerdas graves lentas y bruma sutil',
    badge: 'Thriller',
  },
  {
    id: 'rain_library',
    name: 'Biblioteca Lluviosa',
    subtitle: 'Lluvia suave contra el cristal antiguo',
    badge: 'Lectura',
  },
  {
    id: 'fireplace',
    name: 'Chimenea Cálida',
    subtitle: 'Brasas lentas de refugio invernal',
    badge: 'Clásico',
  },
  {
    id: 'piano_nocturne',
    name: 'Piano Nocturno',
    subtitle: 'Notas de fieltro lentas y minimalistas',
    badge: 'Melódico',
  },
  {
    id: 'fantasy',
    name: 'Bosque Etéreo',
    subtitle: 'Armónicos modales y brisa lejana',
    badge: 'Fantasía',
  },
  {
    id: 'cosmos',
    name: 'Órbita Profunda',
    subtitle: ' Textura espacial cálida sin estridencia',
    badge: 'Sci-Fi',
  },
  {
    id: 'custom',
    name: 'Tu Audio (MP3/WAV)',
    subtitle: 'Bucle propio con filtro Vocal Pocket',
    badge: 'Personal',
  },
];

export interface AudioCacheStats {
  entryCount: number;
  totalBytes: number;
}

export interface AudiobookPlaybackState {
  bookId: string | null;
  isPlaying: boolean;
  isBuffering: boolean;
  currentSentenceIndex: number;
  currentChapterIndex: number;
  activeCharStart: number;
  activeCharEnd: number;
  positionMs: number;
  durationMs: number;
  speed: number;
  prefetchedCount: number;
  usedCache: boolean;
  hasNativeAlignment: boolean;
  activeProviderLabel: string;
  activeVoiceRole?: 'narrator' | 'dialogue';
  activeAmbientPreset?: AmbientPresetId;
  sleepTimerMode: SleepTimerMode;
  sleepSecondsRemaining: number | null;
  errorMessage: string | null;
}

export interface GenericApiPreset {
  id: string;
  name: string;
  baseUrl: string;
  model: string;
  defaultVoiceEs: string;
  defaultVoiceEn: string;
  requiresKey: boolean;
  badge: string;
}

export const GENERIC_API_PRESETS: GenericApiPreset[] = [
  {
    id: 'kokoro_fastapi',
    name: 'Kokoro-FastAPI (Open Source)',
    baseUrl: 'http://localhost:8880/v1',
    model: 'kokoro',
    defaultVoiceEs: 'ef_dora',
    defaultVoiceEn: 'af_heart',
    requiresKey: false,
    badge: 'Open Source · $0',
  },
  {
    id: 'qwen3_tts',
    name: 'Qwen3-TTS / Speaches Local',
    baseUrl: 'http://localhost:8000/v1',
    model: 'qwen3-tts-1.7b',
    defaultVoiceEs: 'spanish_narrator',
    defaultVoiceEn: 'english_narrator',
    requiresKey: false,
    badge: 'Open Source · $0',
  },
  {
    id: 'openai_tts',
    name: 'OpenAI Audio Speech',
    baseUrl: 'https://api.openai.com/v1',
    model: 'gpt-4o-mini-tts',
    defaultVoiceEs: 'sage',
    defaultVoiceEn: 'nova',
    requiresKey: true,
    badge: 'Cloud API',
  },
  {
    id: 'deepinfra_kokoro',
    name: 'DeepInfra (Kokoro / Qwen)',
    baseUrl: 'https://api.deepinfra.com/v1/openai',
    model: 'hexgrad/Kokoro-82M',
    defaultVoiceEs: 'ef_dora',
    defaultVoiceEn: 'af_bella',
    requiresKey: true,
    badge: 'Cloud API',
  },
];

export const DEFAULT_ELEVENLABS_VOICES: VoiceProfile[] = [
  {
    id: 'EXAVITQu4vr4xnSDxMaL',
    name: 'Sarah · Narradora Cálida',
    language: 'es',
    providerKind: 'eleven_labs',
    accent: 'Multilingüe (ES/EN)',
    gender: 'Femenina',
  },
  {
    id: 'JBFqnCBsd6RMkjVDRZzb',
    name: 'George · Narrador Clásico',
    language: 'es',
    providerKind: 'eleven_labs',
    accent: 'Multilingüe (ES/EN)',
    gender: 'Masculina',
  },
  {
    id: 'pNInz6obpgDQGcFmaJgB',
    name: 'Adam · Documental',
    language: 'en',
    providerKind: 'eleven_labs',
    accent: 'Multilingüe (EN/ES)',
    gender: 'Masculina',
  },
  {
    id: '21m00Tcm4TlvDq8ikWAM',
    name: 'Rachel · Relato Íntimo',
    language: 'en',
    providerKind: 'eleven_labs',
    accent: 'Multilingüe (EN/ES)',
    gender: 'Femenina',
  },
];

export const DEFAULT_TTS_CONFIG: TtsConfiguration = {
  activeProvider: 'local_onnx',
  localOnnxPackId: 'kokoro_es_ef_dora',
  systemVoiceEs: '',
  systemVoiceEn: '',
  elevenLabsApiKey: '',
  elevenLabsModelId: 'eleven_multilingual_v2',
  elevenLabsVoiceId: 'EXAVITQu4vr4xnSDxMaL',
  elevenLabsVoiceName: 'Sarah · Narradora Cálida',
  elevenLabsStability: 0.5,
  elevenLabsSimilarityBoost: 0.75,
  elevenLabsStyle: 0.15,
  genericBaseUrl: 'http://localhost:8880/v1',
  genericApiKey: '',
  genericModel: 'kokoro',
  genericVoiceEs: 'ef_dora',
  genericVoiceEn: 'af_heart',
  genericResponseFormat: 'mp3',
  speechRate: 1.0,
  enableAudioCache: true,
  lookAheadCount: 3,
  theaterDialogueEnabled: false,
  dialogueOnnxPackId: 'kokoro_es_em_alex',
  kokoroBlendPackId: '',
  kokoroBlendRatio: 0,
  adaptiveProsodyPacing: true,
};

export const DEFAULT_NARRATION_RULES: NarrationRules = {
  skipBracketCitations: true,
  skipUrls: true,
  skipLongParentheticals: false,
  smartPdfCleaning: true,
  headingPauseMs: 750,
  paragraphPauseMs: 320,
  expandCommonAbbreviations: true,
  autoFollowScroll: true,
  customRules: [
    {
      id: 'rule_cap',
      pattern: '\\bCap\\.\\s*(\\d+)',
      replacement: 'Capítulo $1',
      isRegex: true,
      caseSensitive: false,
      enabled: true,
    },
    {
      id: 'rule_pag',
      pattern: '\\b(?:pág|pags?|pp)\\.\\s*(\\d+)',
      replacement: 'página $1',
      isRegex: true,
      caseSensitive: false,
      enabled: true,
    },
    {
      id: 'rule_etc',
      pattern: '\\betc\\.',
      replacement: 'etcétera',
      isRegex: true,
      caseSensitive: false,
      enabled: true,
    },
  ],
};

export const DEFAULT_READER_PREFS: ReaderPreferences = {
  themeMode: 'marfil',
  fontFamily: 'newsreader',
  fontSize: 20,
  lineHeight: 1.74,
  maxWidth: 720,
  justifyText: false,
  highlightWordLevel: true,
  pageTurnMode: 'curl',
  extraDimLevel: 0,
  immersiveTapToHide: true,
  volumeKeysTurnPages: true,
};

export const DEFAULT_AMBIENT_CONFIG: AmbientSoundConfig = {
  preset: 'off',
  volume: 0.28,
  autoDuck: true,
  playOnlyWhileNarrating: true,
  adaptiveChapterMood: false,
  customTrackName: null,
  customTrackDataUrl: null,
};
