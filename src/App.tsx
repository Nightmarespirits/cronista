import { useEffect, useRef, useState } from 'react';
import { BookOpen, SlidersHorizontal } from 'lucide-react';

import { LibraryView } from './components/LibraryView';
import { ReaderView } from './components/ReaderView';
import { VoiceStudioView } from './components/VoiceStudioView';
import { AudiobookEngine } from './core/audiobookEngine';
import { cronistaBridge } from './core/bridge';
import { createSampleBooks } from './core/sampleBooks';
import { cronistaStorage } from './core/storage';
import type {
  AmbientSoundConfig,
  AudioCacheStats,
  AudiobookPlaybackState,
  Book,
  BookSentence,
  CronistaThemeMode,
  HighlightColor,
  NarrationRules,
  OnnxVoicePack,
  ReaderPreferences,
  TtsConfiguration,
  VoiceProfile,
} from './types/cronista';
import {
  BUILTIN_ONNX_PACKS,
  DEFAULT_AMBIENT_CONFIG,
  DEFAULT_ELEVENLABS_VOICES,
  DEFAULT_NARRATION_RULES,
  DEFAULT_READER_PREFS,
  DEFAULT_TTS_CONFIG,
} from './types/cronista';

const THEME_ORDER: CronistaThemeMode[] = ['marfil', 'sepia', 'nocturna', 'oled'];

export default function App() {
  const [books, setBooks] = useState<Book[]>(() => createSampleBooks());
  const [activeBookId, setActiveBookId] = useState<string | null>(
    'sample_biblioteca_del_aire',
  );
  const [view, setView] = useState<'library' | 'studio' | 'reader'>('library');
  const [ttsConfig, setTtsConfig] = useState<TtsConfiguration>(DEFAULT_TTS_CONFIG);
  const [rules, setRules] = useState<NarrationRules>(DEFAULT_NARRATION_RULES);
  const [prefs, setPrefs] = useState<ReaderPreferences>(DEFAULT_READER_PREFS);
  const [ambientConfig, setAmbientConfig] =
    useState<AmbientSoundConfig>(DEFAULT_AMBIENT_CONFIG);
  const [onnxPacks, setOnnxPacks] = useState<OnnxVoicePack[]>(BUILTIN_ONNX_PACKS);
  const [elevenVoices, setElevenVoices] = useState<VoiceProfile[]>(
    DEFAULT_ELEVENLABS_VOICES,
  );
  const [cacheStats, setCacheStats] = useState<AudioCacheStats>({
    entryCount: 0,
    totalBytes: 0,
  });
  const [isImporting, setIsImporting] = useState(false);
  const [toast, setToast] = useState<string | null>(null);

  const engineRef = useRef<AudiobookEngine | null>(null);
  if (!engineRef.current) {
    engineRef.current = new AudiobookEngine(
      DEFAULT_TTS_CONFIG,
      DEFAULT_NARRATION_RULES,
      (bookId, chapterIndex, sentenceIndex) => {
        setBooks((prev) =>
          prev.map((b) => {
            if (b.id !== bookId) return b;
            const updated: Book = {
              ...b,
              currentChapterIndex: chapterIndex,
              currentSentenceIndex: sentenceIndex,
              lastOpenedAt: new Date().toISOString(),
            };
            void cronistaStorage.saveBook(updated);
            return updated;
          }),
        );
        void cronistaBridge.getCacheStats().then(setCacheStats);
      },
    );
  }

  const [playback, setPlayback] = useState<AudiobookPlaybackState>(() =>
    engineRef.current!.getState(),
  );

  // Sync theme to document root and Android status/navigation bars
  useEffect(() => {
    document.documentElement.setAttribute('data-theme', prefs.themeMode);
    const barTheme: Record<CronistaThemeMode, { bg: string; dark: boolean }> = {
      marfil: { bg: '#F8F5EE', dark: false },
      sepia: { bg: '#F0E6D2', dark: false },
      nocturna: { bg: '#121519', dark: true },
      oled: { bg: '#000000', dark: true },
    };
    const cfg = barTheme[prefs.themeMode];
    try {
      window.CronistaAndroidAudio?.setSystemBarsTheme?.(cfg.bg, cfg.dark);
    } catch {
      // Ignore outside Android
    }
  }, [prefs.themeMode]);

  // Bootstrap storage & subscribe to engine
  useEffect(() => {
    const unsub = engineRef.current!.subscribe(setPlayback);

    void (async () => {
      const [
        loadedBooks,
        loadedTts,
        loadedRules,
        loadedPrefs,
        loadedAmbient,
        stats,
        packs,
      ] = await Promise.all([
        cronistaStorage.loadBooks(),
        cronistaStorage.loadTtsConfig(),
        cronistaStorage.loadNarrationRules(),
        cronistaStorage.loadReaderPrefs(),
        cronistaStorage.loadAmbientConfig(),
        cronistaBridge.getCacheStats(),
        cronistaBridge.listOnnxVoicePacks(),
      ]);

      setBooks(loadedBooks);
      setTtsConfig(loadedTts);
      setRules(loadedRules);
      setPrefs(loadedPrefs);
      setAmbientConfig(loadedAmbient);
      setCacheStats(stats);
      setOnnxPacks(packs);
      engineRef.current!.updateConfig(loadedTts, loadedRules);
      engineRef.current!.updateAmbientConfig(loadedAmbient);

      if (loadedBooks.length > 0) {
        setActiveBookId(loadedBooks[0].id);
        engineRef.current!.loadBook(loadedBooks[0]);
      }
    })();

    return unsub;
  }, []);

  const showToast = (msg: string) => {
    setToast(msg);
    window.setTimeout(() => setToast(null), 3600);
  };

  const activeBook =
    books.find((b) => b.id === activeBookId) ?? books[0] ?? null;

  const handleImportFile = async (file: File) => {
    setIsImporting(true);
    try {
      const bytes = new Uint8Array(await file.arrayBuffer());
      const book = await cronistaBridge.importDocument(file.name, bytes);
      await cronistaStorage.saveBook(book);
      setBooks((prev) => [book, ...prev]);
      setActiveBookId(book.id);
      engineRef.current!.loadBook(book);
      setView('reader');
      showToast(`Importado "${book.title}" (${book.chapters.length} cap.)`);
    } catch (e) {
      showToast(e instanceof Error ? e.message : String(e));
    } finally {
      setIsImporting(false);
    }
  };

  const handleOpenBook = (book: Book, autoPlay: boolean) => {
    const updated: Book = { ...book, lastOpenedAt: new Date().toISOString() };
    setBooks((prev) => prev.map((b) => (b.id === book.id ? updated : b)));
    setActiveBookId(book.id);
    void cronistaStorage.saveBook(updated);
    engineRef.current!.loadBook(updated);
    setView('reader');
    if (autoPlay) {
      void engineRef.current!.playFromSentence(updated.currentSentenceIndex);
    }
  };

  const handleDeleteBook = (bookId: string) => {
    if (activeBookId === bookId) engineRef.current!.stop();
    void cronistaStorage.deleteBook(bookId);
    setBooks((prev) => prev.filter((b) => b.id !== bookId));
  };

  const handleUpdateConfig = (next: TtsConfiguration) => {
    setTtsConfig(next);
    engineRef.current!.updateConfig(next, rules);
    void cronistaStorage.saveTtsConfig(next);
  };

  const handleUpdateRules = (next: NarrationRules) => {
    setRules(next);
    engineRef.current!.updateConfig(ttsConfig, next);
    void cronistaStorage.saveNarrationRules(next);
  };

  const handleUpdatePrefs = (next: ReaderPreferences) => {
    setPrefs(next);
    void cronistaStorage.saveReaderPrefs(next);
  };

  const handleUpdateAmbientConfig = (next: AmbientSoundConfig) => {
    setAmbientConfig(next);
    engineRef.current!.updateAmbientConfig(next);
    void cronistaStorage.saveAmbientConfig(next);
  };

  const handleToggleBookmark = (sentence: BookSentence) => {
    if (!activeBook) return;
    const exists = activeBook.bookmarks.some(
      (b) => b.sentenceGlobalIndex === sentence.globalIndex,
    );
    const nextBookmarks = exists
      ? activeBook.bookmarks.filter(
          (b) => b.sentenceGlobalIndex !== sentence.globalIndex,
        )
      : [
          {
            id: `bm_${Date.now()}`,
            chapterIndex: sentence.chapterIndex,
            sentenceGlobalIndex: sentence.globalIndex,
            excerpt: sentence.text.slice(0, 110),
            createdAt: new Date().toISOString(),
          },
          ...activeBook.bookmarks,
        ];
    const updated: Book = { ...activeBook, bookmarks: nextBookmarks };
    setBooks((prev) => prev.map((b) => (b.id === updated.id ? updated : b)));
    void cronistaStorage.saveBook(updated);
  };

  const handleSetHighlight = (
    sentence: BookSentence,
    color: HighlightColor | null,
  ) => {
    if (!activeBook) return;
    const existing = (activeBook.highlights ?? []).filter(
      (h) => h.sentenceGlobalIndex !== sentence.globalIndex,
    );
    const nextHighlights = color
      ? [
          {
            id: `hl_${Date.now()}`,
            chapterIndex: sentence.chapterIndex,
            sentenceGlobalIndex: sentence.globalIndex,
            text: sentence.text,
            color,
            createdAt: new Date().toISOString(),
          },
          ...existing,
        ]
      : existing;
    const updated: Book = { ...activeBook, highlights: nextHighlights };
    setBooks((prev) => prev.map((b) => (b.id === updated.id ? updated : b)));
    void cronistaStorage.saveBook(updated);
  };

  if (view === 'reader' && activeBook) {
    return (
      <ReaderView
        book={activeBook}
        playback={playback}
        prefs={prefs}
        ambientConfig={ambientConfig}
        onBack={() => setView('library')}
        onOpenVoiceStudio={() => setView('studio')}
        onTogglePlay={() => engineRef.current!.togglePlayPause()}
        onPlaySentence={(idx) => void engineRef.current!.playFromSentence(idx)}
        onSkipSeconds={(sec) => engineRef.current!.skipBySeconds(sec)}
        onNextSentence={() => engineRef.current!.nextSentence()}
        onPrevSentence={() => engineRef.current!.previousSentence()}
        onJumpChapter={(chIdx) => engineRef.current!.jumpToChapter(chIdx)}
        onSetSpeed={(speed) => {
          engineRef.current!.setSpeed(speed);
          handleUpdateConfig({ ...ttsConfig, speechRate: speed });
        }}
        onSetSleepTimer={(mode) => engineRef.current!.setSleepTimer(mode)}
        onToggleBookmark={handleToggleBookmark}
        onSetHighlight={handleSetHighlight}
        onUpdatePrefs={handleUpdatePrefs}
        onUpdateAmbientConfig={handleUpdateAmbientConfig}
        onExportChapter={(chapterIndex, onProgress) =>
          engineRef.current!.exportChapterAudiobook(chapterIndex, onProgress)
        }
      />
    );
  }

  return (
    <div className="cronista-shell">
      <div className="shell-main">
        {toast && (
          <div
            style={{
              padding: '10px 16px',
              borderRadius: 12,
              background: 'var(--ink)',
              color: 'var(--canvas)',
              fontSize: '0.84rem',
              marginBottom: 16,
            }}
          >
            {toast}
          </div>
        )}

        {view === 'library' ? (
          <LibraryView
            books={books}
            activeBook={activeBook}
            playback={playback}
            themeMode={prefs.themeMode}
            isImporting={isImporting}
            onImportFile={handleImportFile}
            onOpenBook={handleOpenBook}
            onDeleteBook={handleDeleteBook}
            onCycleTheme={() => {
              const nextMode =
                THEME_ORDER[(THEME_ORDER.indexOf(prefs.themeMode) + 1) % THEME_ORDER.length];
              handleUpdatePrefs({ ...prefs, themeMode: nextMode });
            }}
          />
        ) : (
          <VoiceStudioView
            config={ttsConfig}
            rules={rules}
            onnxPacks={onnxPacks}
            elevenVoices={elevenVoices}
            cacheStats={cacheStats}
            onUpdateConfig={handleUpdateConfig}
            onUpdateRules={handleUpdateRules}
            onDownloadOnnxPack={async (packId) => {
              const installed = await cronistaBridge.downloadOnnxVoicePack(packId);
              const refreshed = await cronistaBridge.listOnnxVoicePacks();
              setOnnxPacks(refreshed);
              handleUpdateConfig({
                ...ttsConfig,
                activeProvider: 'local_onnx',
                localOnnxPackId: installed.id,
              });
              showToast(`Modelo "${installed.name}" descargado y listo 100% offline.`);
            }}
            onDeleteOnnxPack={async (packId) => {
              await cronistaBridge.deleteOnnxVoicePack(packId);
              setOnnxPacks(await cronistaBridge.listOnnxVoicePacks());
              showToast('Modelo ONNX eliminado del almacenamiento local.');
            }}
            onTestVoice={(lang) => engineRef.current!.testActiveVoice(lang)}
            onSyncElevenVoices={async () => {
              const voices = await cronistaBridge.fetchElevenLabsVoices(
                ttsConfig.elevenLabsApiKey,
              );
              setElevenVoices(voices);
              showToast(`${voices.length} voces sincronizadas desde ElevenLabs.`);
            }}
            onClearCache={async () => {
              await cronistaBridge.clearAudioCache();
              setCacheStats(await cronistaBridge.getCacheStats());
              showToast('Caché de audio vaciado.');
            }}
          />
        )}
      </div>

      {/* Floating Minimalist Bottom Navigation */}
      <nav className="bottom-nav-dock" aria-label="Navegación principal">
        <button
          id="nav-library-btn"
          className={`nav-tab ${view === 'library' ? 'active' : ''}`}
          onClick={() => setView('library')}
        >
          <BookOpen size={17} />
          Estantería
        </button>
        <button
          id="nav-studio-btn"
          className={`nav-tab ${view === 'studio' ? 'active' : ''}`}
          onClick={() => setView('studio')}
        >
          <SlidersHorizontal size={17} />
          Estudio de Voz
        </button>
      </nav>
    </div>
  );
}
