import type {
  AmbientSoundConfig,
  AudiobookPlaybackState,
  Book,
  BookSentence,
  NarrationRules,
  SleepTimerMode,
  SynthesisPayload,
  TtsConfiguration,
} from '../types/cronista';
import { DEFAULT_AMBIENT_CONFIG } from '../types/cronista';
import { AmbientSoundscapeEngine } from './ambientEngine';
import { cronistaBridge } from './bridge';
import { getAllSentences } from './sampleBooks';

type StateListener = (state: AudiobookPlaybackState) => void;
type ProgressCallback = (bookId: string, chapterIndex: number, sentenceIndex: number) => void;

interface CronistaAndroidAudioBridge {
  isAvailable(): boolean;
  hasNativeTts?(): boolean;
  getNativeTtsVoices?(): string;
  speakNativeTts?(
    text: string,
    language: string,
    voiceName: string,
    rate: number,
    utteranceId: string,
  ): boolean;
  stopNativeTts?(): void;
  setSystemBarsTheme?(bgHex: string, isDark: boolean): void;
  setVolumeKeyPaging?(enabled: boolean): void;
  updateSession(
    title: string,
    chapter: string,
    author: string,
    isPlaying: boolean,
    speed: number,
    positionMs: number,
    durationMs: number,
  ): void;
  stopSession(): void;
}

declare global {
  interface Window {
    CronistaAndroidAudio?: CronistaAndroidAudioBridge;
  }
}

/**
 * Look-ahead audiobook orchestrator powering Cronista's playback:
 * - Drives native Rust ONNX Runtime (Kokoro-82M & Piper VITS) + ElevenLabs + OpenAI-compatible servers
 * - Drives native Android TextToSpeech (with word karaoke) or Web Speech API on desktop
 * - Mixes psychoacoustic Web Audio background soundscapes with automatic narrator ducking
 * - Syncs with Android `CronistaMediaService` (MediaSession + WakeLock) and OS Media Session API
 */
export class AudiobookEngine {
  private listeners = new Set<StateListener>();
  private ambient = new AmbientSoundscapeEngine();
  private ambientConfig: AmbientSoundConfig = { ...DEFAULT_AMBIENT_CONFIG };
  private lastMoodChapterKey = '';
  private state: AudiobookPlaybackState = {
    bookId: null,
    isPlaying: false,
    isBuffering: false,
    currentSentenceIndex: 0,
    currentChapterIndex: 0,
    activeCharStart: -1,
    activeCharEnd: -1,
    positionMs: 0,
    durationMs: 0,
    speed: 1.0,
    prefetchedCount: 0,
    usedCache: false,
    hasNativeAlignment: false,
    activeProviderLabel: 'ONNX Local · Kokoro-82M',
    activeVoiceRole: 'narrator',
    activeAmbientPreset: 'off',
    sleepTimerMode: 'off',
    sleepSecondsRemaining: null,
    errorMessage: null,
  };

  private currentBook: Book | null = null;
  private sentences: BookSentence[] = [];
  private config: TtsConfiguration;
  private rules: NarrationRules;
  private onProgress: ProgressCallback;

  private playbackToken = 0;
  private prefetchQueue = new Map<number, Promise<SynthesisPayload>>();
  private activeAudio: HTMLAudioElement | null = null;
  private activeObjectUrl: string | null = null;
  private sleepInterval: ReturnType<typeof setInterval> | null = null;
  private lastNativeSyncKey = '';
  private hasStartedNativeSession = false;

  constructor(
    config: TtsConfiguration,
    rules: NarrationRules,
    onProgress: ProgressCallback,
  ) {
    this.config = config;
    this.rules = rules;
    this.onProgress = onProgress;
    this.state.speed = config.speechRate;
    this.state.activeProviderLabel = this.describeProvider();
    this.registerMediaControls();
  }

  private registerMediaControls() {
    if (typeof window === 'undefined') return;

    window.addEventListener('cronista-media-action', (event) => {
      const action = (event as CustomEvent<{ action?: string }>).detail?.action;
      switch (action) {
        case 'play':
          if (!this.state.isPlaying) {
            void this.playFromSentence(this.state.currentSentenceIndex);
          }
          break;
        case 'pause':
          this.pause();
          break;
        case 'next':
          this.nextSentence();
          break;
        case 'previous':
          this.previousSentence();
          break;
        case 'stop':
          this.stop();
          break;
      }
    });

    if ('mediaSession' in navigator) {
      try {
        navigator.mediaSession.setActionHandler('play', () => {
          if (!this.state.isPlaying) {
            void this.playFromSentence(this.state.currentSentenceIndex);
          }
        });
        navigator.mediaSession.setActionHandler('pause', () => this.pause());
        navigator.mediaSession.setActionHandler('nexttrack', () => this.nextSentence());
        navigator.mediaSession.setActionHandler('previoustrack', () => this.previousSentence());
        navigator.mediaSession.setActionHandler('seekforward', () => this.skipBySeconds(15));
        navigator.mediaSession.setActionHandler('seekbackward', () => this.skipBySeconds(-15));
        navigator.mediaSession.setActionHandler('stop', () => this.stop());
      } catch {
        // Some WebViews restrict certain mediaSession action names
      }
    }
  }

  private syncNativeMediaSession(forceStop = false) {
    if (typeof window === 'undefined') return;

    if (forceStop) {
      this.lastNativeSyncKey = '';
      if (this.hasStartedNativeSession) {
        this.hasStartedNativeSession = false;
        try {
          window.CronistaAndroidAudio?.stopSession();
        } catch {
          // Ignore bridge errors outside Android
        }
      }
      if ('mediaSession' in navigator) {
        navigator.mediaSession.playbackState = 'none';
      }
      return;
    }

    if (!this.currentBook) return;
    // Never start Android Foreground Service before the user actually starts playing
    if (!this.state.isPlaying && !this.hasStartedNativeSession) {
      return;
    }

    const chapter =
      this.currentBook.chapters[this.state.currentChapterIndex]?.title ?? 'Audiolibro';
    const syncKey = `${this.currentBook.id}|${this.state.currentChapterIndex}|${this.state.isPlaying}|${this.state.speed}`;
    if (syncKey === this.lastNativeSyncKey) return;
    this.lastNativeSyncKey = syncKey;

    if (this.state.isPlaying) {
      this.hasStartedNativeSession = true;
    }

    try {
      window.CronistaAndroidAudio?.updateSession(
        this.currentBook.title,
        chapter,
        this.currentBook.author,
        this.state.isPlaying,
        this.state.speed,
        this.state.positionMs,
        this.state.durationMs,
      );
    } catch {
      // Ignore bridge errors outside Android
    }

    if ('mediaSession' in navigator) {
      if (typeof MediaMetadata !== 'undefined') {
        navigator.mediaSession.metadata = new MediaMetadata({
          title: this.currentBook.title,
          artist: this.currentBook.author,
          album: chapter,
        });
      }
      navigator.mediaSession.playbackState = this.state.isPlaying ? 'playing' : 'paused';
    }
  }

  subscribe(listener: StateListener): () => void {
    this.listeners.add(listener);
    listener(this.state);
    return () => this.listeners.delete(listener);
  }

  getState(): AudiobookPlaybackState {
    return this.state;
  }

  private emit(patch: Partial<AudiobookPlaybackState>) {
    this.state = { ...this.state, ...patch };
    for (const listener of this.listeners) {
      listener(this.state);
    }
    if (
      'isPlaying' in patch ||
      'currentChapterIndex' in patch ||
      'speed' in patch
    ) {
      this.syncNativeMediaSession(false);
    }
  }

  updateConfig(config: TtsConfiguration, rules: NarrationRules) {
    const providerChanged =
      config.activeProvider !== this.config.activeProvider ||
      config.localOnnxPackId !== this.config.localOnnxPackId ||
      config.elevenLabsVoiceId !== this.config.elevenLabsVoiceId ||
      config.genericVoiceEs !== this.config.genericVoiceEs ||
      config.genericVoiceEn !== this.config.genericVoiceEn ||
      config.genericBaseUrl !== this.config.genericBaseUrl ||
      config.theaterDialogueEnabled !== this.config.theaterDialogueEnabled ||
      config.dialogueOnnxPackId !== this.config.dialogueOnnxPackId ||
      config.kokoroBlendPackId !== this.config.kokoroBlendPackId ||
      config.kokoroBlendRatio !== this.config.kokoroBlendRatio ||
      config.adaptiveProsodyPacing !== this.config.adaptiveProsodyPacing;

    this.config = config;
    this.rules = rules;
    if (providerChanged) {
      this.prefetchQueue.clear();
    }
    if (this.activeAudio) {
      this.activeAudio.playbackRate = Math.min(2.5, Math.max(0.5, config.speechRate));
    }
    this.emit({
      speed: config.speechRate,
      activeProviderLabel: this.describeProvider(),
    });
  }

  updateAmbientConfig(ambientConfig: AmbientSoundConfig) {
    this.ambientConfig = { ...ambientConfig };
    this.ambient.updateConfig(this.ambientConfig);
    if (this.ambientConfig.adaptiveChapterMood && this.currentBook) {
      void this.refreshChapterMood(this.state.currentChapterIndex);
    }
    this.emit({
      activeAmbientPreset: this.ambient.getEffectivePreset(),
    });
  }

  private async refreshChapterMood(chapterIndex: number) {
    if (!this.currentBook) return;
    const key = `${this.currentBook.id}:${chapterIndex}`;
    if (key === this.lastMoodChapterKey) return;
    this.lastMoodChapterKey = key;
    const chapter = this.currentBook.chapters[chapterIndex];
    if (!chapter) return;
    const sampleText = chapter.paragraphs
      .slice(0, 12)
      .map((p) => p.text)
      .join(' ');
    try {
      const mood = await cronistaBridge.detectChapterMood(sampleText);
      this.ambient.setChapterSuggestedMood(mood);
      this.emit({
        activeAmbientPreset: this.ambient.getEffectivePreset(),
      });
    } catch {
      // Ignore mood detection errors
    }
  }

  loadBook(book: Book) {
    if (this.currentBook?.id === book.id) {
      this.currentBook = book;
      return;
    }
    this.stop();
    this.currentBook = book;
    this.lastMoodChapterKey = '';
    this.sentences = getAllSentences(book);
    const idx = Math.min(
      Math.max(0, book.currentSentenceIndex),
      Math.max(0, this.sentences.length - 1),
    );
    const chIdx = this.sentences[idx]?.chapterIndex ?? 0;
    void this.refreshChapterMood(chIdx);
    this.emit({
      bookId: book.id,
      isPlaying: false,
      isBuffering: false,
      currentSentenceIndex: idx,
      currentChapterIndex: chIdx,
      activeCharStart: -1,
      activeCharEnd: -1,
      activeProviderLabel: this.describeProvider(),
      activeAmbientPreset: this.ambient.getEffectivePreset(),
      errorMessage: null,
    });
  }

  async playFromSentence(sentenceIndex: number) {
    if (!this.currentBook || this.sentences.length === 0) return;
    const target = Math.min(Math.max(0, sentenceIndex), this.sentences.length - 1);
    const token = ++this.playbackToken;
    this.stopActiveOutput();
    this.ambient.setNarratorState(true, false);

    this.emit({
      isPlaying: true,
      isBuffering: this.config.activeProvider !== 'system_native',
      currentSentenceIndex: target,
      currentChapterIndex: this.sentences[target].chapterIndex,
      activeCharStart: -1,
      activeCharEnd: -1,
      activeProviderLabel: this.describeProvider(),
      activeAmbientPreset: this.ambient.getEffectivePreset(),
      errorMessage: null,
    });

    void this.runLoop(target, token);
  }

  togglePlayPause() {
    if (this.state.isPlaying) {
      this.pause();
    } else {
      void this.playFromSentence(this.state.currentSentenceIndex);
    }
  }

  pause() {
    this.playbackToken++;
    this.stopActiveOutput();
    this.ambient.setNarratorState(false, false);
    this.emit({ isPlaying: false, isBuffering: false });
  }

  stop() {
    this.playbackToken++;
    this.prefetchQueue.clear();
    this.stopActiveOutput();
    this.ambient.setNarratorState(false, false);
    this.emit({
      isPlaying: false,
      isBuffering: false,
      activeCharStart: -1,
      activeCharEnd: -1,
      prefetchedCount: 0,
    });
    this.syncNativeMediaSession(true);
  }

  nextSentence() {
    if (this.sentences.length === 0) return;
    void this.playFromSentence(
      Math.min(this.sentences.length - 1, this.state.currentSentenceIndex + 1),
    );
  }

  previousSentence() {
    if (this.sentences.length === 0) return;
    void this.playFromSentence(Math.max(0, this.state.currentSentenceIndex - 1));
  }

  skipBySeconds(deltaSeconds: number) {
    if (this.sentences.length === 0) return;
    if (this.activeAudio && Number.isFinite(this.activeAudio.duration)) {
      const targetSec = this.activeAudio.currentTime + deltaSeconds;
      if (targetSec >= 0 && targetSec < this.activeAudio.duration) {
        this.activeAudio.currentTime = targetSec;
        return;
      }
    }
    const deltaSentences =
      deltaSeconds > 0
        ? Math.ceil(deltaSeconds / 5)
        : Math.floor(deltaSeconds / 5);
    void this.playFromSentence(this.state.currentSentenceIndex + deltaSentences);
  }

  jumpToChapter(chapterIndex: number) {
    const idx = this.sentences.findIndex((s) => s.chapterIndex === chapterIndex);
    if (idx === -1 || !this.currentBook) return;
    if (this.state.isPlaying) {
      void this.playFromSentence(idx);
    } else {
      this.emit({
        currentSentenceIndex: idx,
        currentChapterIndex: chapterIndex,
        activeCharStart: -1,
        activeCharEnd: -1,
      });
      this.onProgress(this.currentBook.id, chapterIndex, idx);
    }
  }

  setSpeed(speed: number) {
    const clamped = Math.min(2.5, Math.max(0.75, speed));
    this.config = { ...this.config, speechRate: clamped };
    if (this.activeAudio) {
      this.activeAudio.playbackRate = clamped;
    }
    this.emit({ speed: clamped });
  }

  setSleepTimer(mode: SleepTimerMode) {
    if (this.sleepInterval) {
      clearInterval(this.sleepInterval);
      this.sleepInterval = null;
    }
    if (mode === 'off' || mode === 'end_of_chapter') {
      this.emit({ sleepTimerMode: mode, sleepSecondsRemaining: null });
      return;
    }

    let remaining =
      mode === 'min15' ? 15 * 60 : mode === 'min30' ? 30 * 60 : 45 * 60;
    this.emit({ sleepTimerMode: mode, sleepSecondsRemaining: remaining });

    this.sleepInterval = setInterval(() => {
      remaining--;
      if (remaining <= 0) {
        if (this.sleepInterval) clearInterval(this.sleepInterval);
        this.sleepInterval = null;
        void this.fadeOutAndPause();
        this.emit({ sleepTimerMode: 'off', sleepSecondsRemaining: null });
      } else {
        this.emit({ sleepSecondsRemaining: remaining });
      }
    }, 1000);
  }

  async testActiveVoice(language: 'es' | 'en') {
    const sample =
      language === 'en'
        ? 'Welcome to Cronista. Built with Rust and Tauri, every book becomes an effortless audiobook.'
        : 'Bienvenido a Cronista. Construido con Rust y Tauri, cada libro se transforma en un audiolibro envolvente.';

    this.pause();
    const token = ++this.playbackToken;

    if (this.config.activeProvider === 'system_native') {
      await this.speakWithWebSpeech(sample, language, token, () => {});
      return;
    }

    const voiceId = this.resolveVoiceId(language);
    const payload = await cronistaBridge.synthesizeSentence(this.config, {
      text: sample,
      language,
      voiceId,
      speed: 1.0,
    });
    if (token !== this.playbackToken) return;
    await this.playAudioPayload(payload, token);
  }

  /**
   * Renders an entire chapter into a single downloadable audiobook file:
   * - WAV PCM16 with natural 260ms inter-sentence pauses for ONNX (Kokoro-82M / Piper) and WAV APIs
   * - Concatenated MP3 for ElevenLabs / OpenAI MP3 streams
   * Automatically reuses the SHA-256 disk cache so already-listened chapters export fast.
   */
  async exportChapterAudiobook(
    chapterIndex: number,
    onProgress: (completed: number, total: number) => void,
  ): Promise<{ fileName: string; mimeType: string; byteLength: number }> {
    if (!this.currentBook) {
      throw new Error('Abre un libro antes de exportar un capítulo.');
    }
    if (this.config.activeProvider === 'system_native') {
      throw new Error(
        'La Voz del Sistema no permite exportar archivo de audio. Elige Motor ONNX Local (Kokoro-82M / Piper), ElevenLabs o API Genérica en Estudio de Voz.',
      );
    }

    const chapter = this.currentBook.chapters[chapterIndex];
    if (!chapter) {
      throw new Error('Capítulo no encontrado.');
    }
    const chapterSentences = chapter.paragraphs.flatMap((p) => p.sentences);
    if (chapterSentences.length === 0) {
      throw new Error('Este capítulo no contiene oraciones para narrar.');
    }

    const payloads: SynthesisPayload[] = [];
    for (let i = 0; i < chapterSentences.length; i++) {
      const sentence = chapterSentences[i];
      const payload = await this.synthesizeSentenceIndex(sentence.globalIndex);
      payloads.push(payload);
      onProgress(i + 1, chapterSentences.length);
    }

    const isWav = payloads.every((p) => p.mimeType.includes('wav'));
    let finalBytes: Uint8Array;
    let mimeType: string;
    let ext: string;

    if (isWav) {
      const mergedB64 = await cronistaBridge.exportChapterWav(
        payloads.map((p) => p.audioBase64),
        260,
      );
      const bin = atob(mergedB64);
      finalBytes = new Uint8Array(bin.length);
      for (let i = 0; i < bin.length; i++) finalBytes[i] = bin.charCodeAt(i);
      mimeType = 'audio/wav';
      ext = 'wav';
    } else {
      const chunks = payloads.map((p) => {
        const bin = atob(p.audioBase64);
        const arr = new Uint8Array(bin.length);
        for (let i = 0; i < bin.length; i++) arr[i] = bin.charCodeAt(i);
        return arr;
      });
      const totalLen = chunks.reduce((acc, c) => acc + c.length, 0);
      finalBytes = new Uint8Array(totalLen);
      let offset = 0;
      for (const c of chunks) {
        finalBytes.set(c, offset);
        offset += c.length;
      }
      mimeType = 'audio/mpeg';
      ext = 'mp3';
    }

    const slug = (s: string) =>
      s
        .toLowerCase()
        .normalize('NFD')
        .replace(/[\u0300-\u036f]/g, '')
        .replace(/[^a-z0-9]+/g, '-')
        .replace(/^-|-$/g, '')
        .slice(0, 42);
    const fileName = `${slug(this.currentBook.title) || 'cronista'}-cap-${chapter.index + 1}.${ext}`;

    const blob = new Blob([finalBytes.buffer as ArrayBuffer], { type: mimeType });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = fileName;
    document.body.appendChild(link);
    link.click();
    document.body.removeChild(link);
    window.setTimeout(() => URL.revokeObjectURL(url), 4000);

    return { fileName, mimeType, byteLength: finalBytes.length };
  }

  private async runLoop(startIndex: number, token: number) {
    let idx = startIndex;
    const initialChapter = this.sentences[startIndex].chapterIndex;
    let currentChapter = initialChapter;
    void this.refreshChapterMood(currentChapter);

    while (idx < this.sentences.length && token === this.playbackToken) {
      const sentence = this.sentences[idx];
      if (!this.currentBook) return;

      if (
        this.state.sleepTimerMode === 'end_of_chapter' &&
        sentence.chapterIndex !== initialChapter
      ) {
        await this.fadeOutAndPause();
        this.emit({ sleepTimerMode: 'off', sleepSecondsRemaining: null });
        return;
      }

      if (sentence.chapterIndex !== currentChapter) {
        currentChapter = sentence.chapterIndex;
        void this.refreshChapterMood(currentChapter);
      }

      this.ambient.setNarratorState(true, false);
      this.onProgress(this.currentBook.id, sentence.chapterIndex, sentence.globalIndex);
      const speakable = await cronistaBridge.normalizeSentence(
        sentence.text,
        this.rules,
        this.currentBook.language,
      );
      if (token !== this.playbackToken) return;
      if (!speakable) {
        idx++;
        continue;
      }

      const activeVoiceRole =
        sentence.isDialogue && this.config.theaterDialogueEnabled
          ? 'dialogue'
          : 'narrator';

      this.emit({
        isPlaying: true,
        isBuffering: this.config.activeProvider !== 'system_native',
        currentSentenceIndex: idx,
        currentChapterIndex: sentence.chapterIndex,
        activeCharStart: -1,
        activeCharEnd: -1,
        activeVoiceRole,
        activeAmbientPreset: this.ambient.getEffectivePreset(),
        errorMessage: null,
      });

      try {
        if (this.config.activeProvider === 'system_native') {
          await this.speakWithWebSpeech(
            speakable,
            this.currentBook.language,
            token,
            (charStart, charEnd) => {
              this.emit({
                isBuffering: false,
                activeCharStart: charStart,
                activeCharEnd: charEnd,
                hasNativeAlignment: true,
              });
            },
          );
        } else {
          // Always synthesize the active sentence FIRST so future prefetches never block it
          const payload = await this.getOrSynthesize(idx);
          if (token !== this.playbackToken) return;

          this.emit({
            isBuffering: false,
            durationMs: payload.durationMs,
            usedCache: payload.fromCache,
            hasNativeAlignment: payload.hasNativeAlignment,
            prefetchedCount: this.prefetchQueue.size,
          });
          await this.playAudioPayload(payload, token, () => {
            // Start next-sentence prefetch only AFTER audio playback has smoothly begun
            this.schedulePrefetch(idx + 1, token);
          });
        }
      } catch (err) {
        if (token !== this.playbackToken) return;
        this.ambient.setNarratorState(false, false);
        this.emit({
          isPlaying: false,
          isBuffering: false,
          errorMessage: err instanceof Error ? err.message : String(err),
        });
        return;
      }

      if (token !== this.playbackToken) return;

      const next = this.sentences[idx + 1];
      if (sentence.isHeading && this.rules.headingPauseMs > 0) {
        this.ambient.setNarratorState(true, true);
        await delay(this.rules.headingPauseMs);
      } else if (
        next &&
        next.paragraphIndex !== sentence.paragraphIndex &&
        this.rules.paragraphPauseMs > 0
      ) {
        await delay(this.rules.paragraphPauseMs);
      }

      idx++;
    }

    if (token === this.playbackToken) {
      this.ambient.setNarratorState(false, false);
      this.emit({
        isPlaying: false,
        isBuffering: false,
        activeCharStart: -1,
        activeCharEnd: -1,
      });
    }
  }

  private schedulePrefetch(fromIdx: number, token: number) {
    // Keep local ONNX single-flight (1 sentence ahead) so mobile CPU stays cool and glitch-free
    const count =
      this.config.activeProvider === 'local_onnx'
        ? 1
        : Math.min(5, Math.max(1, this.config.lookAheadCount));
    for (const k of this.prefetchQueue.keys()) {
      if (k < fromIdx - 1) this.prefetchQueue.delete(k);
    }

    for (let offset = 0; offset < count; offset++) {
      const idx = fromIdx + offset;
      if (idx >= this.sentences.length || this.prefetchQueue.has(idx)) continue;
      const promise = this.synthesizeSentenceIndex(idx).catch((err) => {
        this.prefetchQueue.delete(idx);
        throw err;
      });
      this.prefetchQueue.set(idx, promise);
      promise.then(
        () => {
          if (token === this.playbackToken) {
            this.emit({ prefetchedCount: this.prefetchQueue.size });
          }
        },
        () => {},
      );
    }
  }

  private getOrSynthesize(idx: number): Promise<SynthesisPayload> {
    const existing = this.prefetchQueue.get(idx);
    if (existing) {
      this.prefetchQueue.delete(idx);
      return existing;
    }
    return this.synthesizeSentenceIndex(idx);
  }

  private computeProsodicSpeed(sentence: BookSentence): number {
    if (!this.config.adaptiveProsodyPacing) return 1.0;
    if (sentence.isHeading) return 0.93;
    if (sentence.isDialogue) {
      return /[!?¡¿]/.test(sentence.text) ? 1.02 : 0.98;
    }
    if (sentence.text.length > 180) return 0.97;
    return 1.0;
  }

  private async synthesizeSentenceIndex(idx: number): Promise<SynthesisPayload> {
    const sentence = this.sentences[idx];
    const lang = this.currentBook?.language ?? 'es';
    const cleanText = await cronistaBridge.normalizeSentence(
      sentence.text,
      this.rules,
      lang,
    );
    return cronistaBridge.synthesizeSentence(this.config, {
      text: cleanText,
      language: lang,
      voiceId: this.resolveVoiceId(lang),
      speed: this.computeProsodicSpeed(sentence),
      previousText: idx > 0 ? this.sentences[idx - 1].text : undefined,
      nextText: idx + 1 < this.sentences.length ? this.sentences[idx + 1].text : undefined,
      isDialogue: sentence.isDialogue,
      blendVoiceId: this.config.kokoroBlendPackId || undefined,
      blendRatio:
        this.config.kokoroBlendRatio > 0 ? this.config.kokoroBlendRatio : undefined,
    });
  }

  private speakWithWebSpeech(
    text: string,
    language: string,
    token: number,
    onWord: (start: number, end: number) => void,
  ): Promise<void> {
    const rate = Math.min(2.5, Math.max(0.75, this.config.speechRate));
    const targetVoiceName = language.toLowerCase().startsWith('en')
      ? this.config.systemVoiceEn
      : this.config.systemVoiceEs;

    // 1. Native Android TextToSpeech (Android WebView does not expose window.speechSynthesis)
    if (
      typeof window !== 'undefined' &&
      window.CronistaAndroidAudio?.hasNativeTts?.() &&
      window.CronistaAndroidAudio?.speakNativeTts
    ) {
      return new Promise((resolve, reject) => {
        const utteranceId = `utt_${token}_${Date.now()}`;
        let settled = false;

        const finish = (err?: Error) => {
          if (settled) return;
          settled = true;
          window.removeEventListener('cronista-tts-event', onEvent);
          if (err) reject(err);
          else resolve();
        };

        const onEvent = (ev: Event) => {
          const detail = (
            ev as CustomEvent<{
              type?: string;
              id?: string;
              start?: number;
              end?: number;
              message?: string;
            }>
          ).detail;
          if (!detail || detail.id !== utteranceId) return;
          if (token !== this.playbackToken) {
            finish();
            return;
          }
          if (detail.type === 'boundary' && detail.start != null && detail.end != null) {
            onWord(detail.start, detail.end);
          } else if (detail.type === 'done') {
            finish();
          } else if (detail.type === 'error') {
            finish(new Error(detail.message || 'Error en la Voz del Sistema Android.'));
          }
        };

        window.addEventListener('cronista-tts-event', onEvent);
        const started = window.CronistaAndroidAudio!.speakNativeTts!(
          text,
          language,
          targetVoiceName || '',
          rate,
          utteranceId,
        );
        if (!started && !settled) {
          // Error event may arrive async from Kotlin; safety timeout fallback
          window.setTimeout(() => {
            finish(new Error('No se pudo iniciar la Voz del Sistema Android.'));
          }, 1500);
        }
      });
    }

    // 2. Desktop / Web Speech API fallback
    return new Promise((resolve, reject) => {
      if (typeof window === 'undefined' || !('speechSynthesis' in window)) {
        reject(
          new Error(
            'Tu navegador no soporta Voz del Sistema. Usa el Motor ONNX Local (gratis y offline), ElevenLabs o API Genérica.',
          ),
        );
        return;
      }

      window.speechSynthesis.cancel();
      const utter = new SpeechSynthesisUtterance(text);
      utter.lang = language.toLowerCase().startsWith('en') ? 'en-US' : 'es-ES';
      utter.rate = rate;

      if (targetVoiceName) {
        const match = window.speechSynthesis
          .getVoices()
          .find((v) => v.name === targetVoiceName);
        if (match) utter.voice = match;
      }

      utter.onboundary = (event) => {
        if (token !== this.playbackToken) return;
        const start = event.charIndex;
        const len =
          event.charLength && event.charLength > 0
            ? event.charLength
            : (text.slice(start).match(/^\S+/)?.[0].length ?? 1);
        onWord(start, start + len);
      };
      utter.onend = () => resolve();
      utter.onerror = (e) => {
        if (e.error === 'canceled' || e.error === 'interrupted') {
          resolve();
        } else {
          reject(new Error(`Error en Voz del Sistema: ${e.error}`));
        }
      };
      window.speechSynthesis.speak(utter);
    });
  }

  private playAudioPayload(
    payload: SynthesisPayload,
    token: number,
    onStarted?: () => void,
  ): Promise<void> {
    return new Promise((resolve, reject) => {
      const binary = atob(payload.audioBase64);
      const bytes = new Uint8Array(binary.length);
      for (let i = 0; i < binary.length; i++) {
        bytes[i] = binary.charCodeAt(i);
      }
      const blob = new Blob([bytes], { type: payload.mimeType });
      const url = URL.createObjectURL(blob);
      const audio = new Audio(url);
      audio.playbackRate = Math.min(2.5, Math.max(0.5, this.config.speechRate));
      this.activeAudio = audio;
      this.activeObjectUrl = url;

      let rafId = 0;
      let startedNotified = false;
      const tick = () => {
        if (token !== this.playbackToken || audio.paused || audio.ended) return;
        const posMs = Math.round(audio.currentTime * 1000);
        const match = payload.wordBoundaries.find(
          (b) => posMs >= b.startMs && posMs <= b.endMs,
        );
        if (match) {
          this.emit({
            positionMs: posMs,
            activeCharStart: match.charStart,
            activeCharEnd: match.charEnd,
          });
        } else {
          this.emit({ positionMs: posMs });
        }
        rafId = requestAnimationFrame(tick);
      };

      audio.onplay = () => {
        rafId = requestAnimationFrame(tick);
        if (!startedNotified && onStarted) {
          startedNotified = true;
          const prefetchDelay = this.config.activeProvider === 'local_onnx' ? 160 : 0;
          window.setTimeout(() => {
            if (token === this.playbackToken) onStarted();
          }, prefetchDelay);
        }
      };
      audio.onpause = () => {
        // If paused externally by OS (e.g., incoming phone call) while still the active audio
        if (
          token === this.playbackToken &&
          this.activeAudio === audio &&
          !audio.ended
        ) {
          cancelAnimationFrame(rafId);
          this.pause();
          resolve();
        }
      };
      audio.onended = () => {
        cancelAnimationFrame(rafId);
        this.cleanupAudio();
        resolve();
      };
      audio.onerror = () => {
        cancelAnimationFrame(rafId);
        this.cleanupAudio();
        reject(new Error('No se pudo reproducir el fragmento de audio sintetizado.'));
      };
      audio.play().catch((err) => {
        cancelAnimationFrame(rafId);
        this.cleanupAudio();
        reject(err);
      });
    });
  }

  private async fadeOutAndPause() {
    const ambientFade = this.ambient.fadeOut(900);
    if (this.activeAudio) {
      for (let v = 0.8; v >= 0; v -= 0.2) {
        this.activeAudio.volume = Math.max(0, v);
        await delay(180);
      }
    }
    await ambientFade;
    this.pause();
  }

  private stopActiveOutput() {
    if (typeof window !== 'undefined') {
      try {
        window.CronistaAndroidAudio?.stopNativeTts?.();
      } catch {
        // Ignore bridge errors outside Android
      }
      if ('speechSynthesis' in window) {
        window.speechSynthesis.cancel();
      }
    }
    this.cleanupAudio();
  }

  private cleanupAudio() {
    if (this.activeAudio) {
      const el = this.activeAudio;
      this.activeAudio = null;
      el.onpause = null;
      el.onended = null;
      el.onerror = null;
      el.pause();
      el.src = '';
    }
    if (this.activeObjectUrl) {
      URL.revokeObjectURL(this.activeObjectUrl);
      this.activeObjectUrl = null;
    }
  }

  private resolveVoiceId(language: string): string {
    const isEn = language.toLowerCase().startsWith('en');
    switch (this.config.activeProvider) {
      case 'eleven_labs':
        return this.config.elevenLabsVoiceId;
      case 'local_onnx':
        return this.config.localOnnxPackId || 'kokoro_es_ef_dora';
      case 'openai_compatible':
        return isEn ? this.config.genericVoiceEn : this.config.genericVoiceEs;
      case 'system_native':
        return isEn ? this.config.systemVoiceEn : this.config.systemVoiceEs;
    }
  }

  private describeProvider(): string {
    switch (this.config.activeProvider) {
      case 'local_onnx': {
        const packId = this.config.localOnnxPackId || 'kokoro_es_ef_dora';
        if (packId.startsWith('kokoro_')) {
          const short = packId.replace('kokoro_', '').replace(/_/g, ' ');
          return `Kokoro-82M ONNX · ${short}`;
        }
        return `Piper VITS ONNX · ${packId.replace('piper_', '').replace(/_/g, ' ')}`;
      }
      case 'system_native':
        return 'Voz del Sistema (Gratis · Offline)';
      case 'eleven_labs':
        return `ElevenLabs · ${this.config.elevenLabsVoiceName}`;
      case 'openai_compatible':
        return `API Genérica · ${this.config.genericModel}`;
    }
  }
}

function delay(ms: number): Promise<void> {
  return new Promise((resolve) => setTimeout(resolve, ms));
}
