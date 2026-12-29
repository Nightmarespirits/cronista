export type BookFormat = 'epub' | 'pdf' | 'docx' | 'markdown' | 'txt';
export type CronistaThemeMode = 'marfil' | 'sepia' | 'nocturna' | 'oled';
export type ReaderFontFamily = 'newsreader' | 'literata' | 'jakarta' | 'mono';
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

export interface TtsConfiguration {
  activeProvider: TtsProviderKind;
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
}

export interface ReaderPreferences {
  themeMode: CronistaThemeMode;
  fontFamily: ReaderFontFamily;
  fontSize: number;
  lineHeight: number;
  maxWidth: number;
  justifyText: boolean;
  highlightWordLevel: boolean;
}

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
  activeProvider: 'system_native',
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
};
