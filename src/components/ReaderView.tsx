import { useEffect, useRef, useState } from 'react';
import {
  ArrowLeft,
  Bookmark,
  ChevronLeft,
  ChevronRight,
  ChevronUp,
  Download,
  List,
  LocateFixed,
  Pause,
  Play,
  RotateCcw,
  RotateCw,
  SlidersHorizontal,
  Timer,
  Type,
  X,
} from 'lucide-react';

import { getAllSentences } from '../core/sampleBooks';
import type {
  AudiobookPlaybackState,
  Book,
  BookBookmark,
  BookSentence,
  CronistaThemeMode,
  ReaderFontFamily,
  ReaderPreferences,
  SleepTimerMode,
} from '../types/cronista';

interface ReaderViewProps {
  book: Book;
  playback: AudiobookPlaybackState;
  prefs: ReaderPreferences;
  onBack: () => void;
  onOpenVoiceStudio: () => void;
  onTogglePlay: () => void;
  onPlaySentence: (globalIndex: number) => void;
  onSkipSeconds: (delta: number) => void;
  onNextSentence: () => void;
  onPrevSentence: () => void;
  onJumpChapter: (chapterIndex: number) => void;
  onSetSpeed: (speed: number) => void;
  onSetSleepTimer: (mode: SleepTimerMode) => void;
  onToggleBookmark: (sentence: BookSentence) => void;
  onUpdatePrefs: (prefs: ReaderPreferences) => void;
  onExportChapter: (
    chapterIndex: number,
    onProgress: (done: number, total: number) => void,
  ) => Promise<{ fileName: string; mimeType: string; byteLength: number }>;
}

const FONT_STACK: Record<ReaderFontFamily, string> = {
  newsreader: "'Newsreader', Georgia, serif",
  literata: "'Literata', Georgia, serif",
  jakarta: "'Plus Jakarta Sans', sans-serif",
  mono: "'JetBrains Mono', monospace",
};

const THEME_SWATCHES: Array<{ mode: CronistaThemeMode; label: string; bg: string; fg: string }> = [
  { mode: 'marfil', label: 'Marfil', bg: '#F8F5EE', fg: '#1C1917' },
  { mode: 'sepia', label: 'Pergamino', bg: '#F0E6D2', fg: '#2B2118' },
  { mode: 'nocturna', label: 'Nocturna', bg: '#121519', fg: '#E8E4DC' },
  { mode: 'oled', label: 'OLED', bg: '#000000', fg: '#E1DED6' },
];

export function ReaderView({
  book,
  playback,
  prefs,
  onBack,
  onOpenVoiceStudio,
  onTogglePlay,
  onPlaySentence,
  onSkipSeconds,
  onNextSentence,
  onPrevSentence,
  onJumpChapter,
  onSetSpeed,
  onSetSleepTimer,
  onToggleBookmark,
  onUpdatePrefs,
  onExportChapter,
}: ReaderViewProps) {
  const [viewingChapter, setViewingChapter] = useState(
    Math.min(book.currentChapterIndex, Math.max(0, book.chapters.length - 1)),
  );
  const [followVoice, setFollowVoice] = useState(true);
  const [openSheet, setOpenSheet] = useState<'none' | 'theater' | 'typography' | 'toc'>('none');
  const [exportProgress, setExportProgress] = useState<{ done: number; total: number } | null>(null);
  const [exportStatus, setExportStatus] = useState<string | null>(null);

  const handleExportCurrentChapter = async () => {
    setExportStatus(null);
    setExportProgress({ done: 0, total: 1 });
    try {
      const res = await onExportChapter(viewingChapter, (done, total) => {
        setExportProgress({ done, total });
      });
      const sizeKb = Math.max(1, Math.round(res.byteLength / 1024));
      setExportStatus(`Guardado: ${res.fileName} (${sizeKb} KB)`);
    } catch (e) {
      setExportStatus(e instanceof Error ? e.message : String(e));
    } finally {
      setExportProgress(null);
    }
  };

  const sentenceRefs = useRef<Map<number, HTMLSpanElement>>(new Map());
  const isProgrammaticScroll = useRef(false);

  const isThisBook = playback.bookId === book.id;
  const activeSentenceIdx = isThisBook
    ? playback.currentSentenceIndex
    : book.currentSentenceIndex;

  // Auto-follow chapter & active sentence smoothly while listening
  useEffect(() => {
    if (!isThisBook || !playback.isPlaying || !followVoice) return;
    if (
      playback.currentChapterIndex !== viewingChapter &&
      playback.currentChapterIndex < book.chapters.length
    ) {
      setViewingChapter(playback.currentChapterIndex);
      return;
    }
    const el = sentenceRefs.current.get(activeSentenceIdx);
    if (el) {
      isProgrammaticScroll.current = true;
      el.scrollIntoView({ behavior: 'smooth', block: 'center' });
      window.setTimeout(() => {
        isProgrammaticScroll.current = false;
      }, 500);
    }
  }, [
    isThisBook,
    playback.isPlaying,
    playback.currentChapterIndex,
    activeSentenceIdx,
    followVoice,
    viewingChapter,
    book.chapters.length,
  ]);

  // Detect manual scrolling so user can browse ahead freely without stopping audio
  useEffect(() => {
    const onWheelOrTouch = () => {
      if (!isProgrammaticScroll.current && playback.isPlaying && followVoice) {
        setFollowVoice(false);
      }
    };
    window.addEventListener('wheel', onWheelOrTouch, { passive: true });
    window.addEventListener('touchmove', onWheelOrTouch, { passive: true });
    return () => {
      window.removeEventListener('wheel', onWheelOrTouch);
      window.removeEventListener('touchmove', onWheelOrTouch);
    };
  }, [playback.isPlaying, followVoice]);

  const chapter =
    book.chapters[Math.min(viewingChapter, Math.max(0, book.chapters.length - 1))];
  const allSentences = getAllSentences(book);
  const currentSentenceObj = allSentences[activeSentenceIdx];
  const isBookmarked =
    currentSentenceObj != null &&
    book.bookmarks.some((b) => b.sentenceGlobalIndex === currentSentenceObj.globalIndex);
  const progressPct =
    allSentences.length <= 1
      ? 0
      : Math.round((activeSentenceIdx / (allSentences.length - 1)) * 100);

  const renderSentenceText = (sentence: BookSentence, isActive: boolean) => {
    if (
      isActive &&
      prefs.highlightWordLevel &&
      isThisBook &&
      playback.activeCharStart >= 0 &&
      playback.activeCharEnd > playback.activeCharStart &&
      playback.activeCharEnd <= sentence.text.length
    ) {
      const before = sentence.text.slice(0, playback.activeCharStart);
      const word = sentence.text.slice(playback.activeCharStart, playback.activeCharEnd);
      const after = sentence.text.slice(playback.activeCharEnd);
      return (
        <>
          {before}
          <span className="reader-word-active">{word}</span>
          {after}
        </>
      );
    }
    return sentence.text;
  };

  return (
    <div className="reader-page">
      {/* Sticky Minimal Editorial Topbar */}
      <header className="reader-topbar">
        <button className="btn-icon" title="Volver a la estantería" onClick={onBack}>
          <ArrowLeft size={18} />
        </button>

        <div className="reader-topbar-title">
          <h1>{book.title}</h1>
          <p>
            {chapter?.title} · {progressPct}%
          </p>
        </div>

        <div style={{ display: 'flex', gap: 8 }}>
          <button
            className="btn-icon"
            title="Guardar marcador"
            style={{ color: isBookmarked ? 'var(--accent)' : undefined }}
            onClick={() => currentSentenceObj && onToggleBookmark(currentSentenceObj)}
          >
            <Bookmark size={18} fill={isBookmarked ? 'currentColor' : 'none'} />
          </button>
          <button
            id="reader-toc-btn"
            className="btn-icon"
            title="Índice y marcadores"
            onClick={() => setOpenSheet('toc')}
          >
            <List size={18} />
          </button>
          <button
            id="reader-typography-btn"
            className="btn-icon"
            title="Tipografía y tema"
            onClick={() => setOpenSheet('typography')}
          >
            <Type size={18} />
          </button>
        </div>
      </header>

      {/* Main Book Canvas */}
      <main
        className="reader-canvas"
        style={{
          maxWidth: prefs.maxWidth,
          fontFamily: FONT_STACK[prefs.fontFamily],
          fontSize: `${prefs.fontSize}px`,
          lineHeight: prefs.lineHeight,
          textAlign: prefs.justifyText ? 'justify' : 'left',
        }}
      >
        {isThisBook && playback.errorMessage && (
          <div className="error-toast">{playback.errorMessage}</div>
        )}

        {chapter && (
          <>
            <div className="chapter-masthead">
              <div className="chapter-eyebrow">
                Sección {chapter.index + 1} de {book.chapters.length}
              </div>
              <h2>{chapter.title}</h2>
              <div className="chapter-rule" />
            </div>

            {chapter.paragraphs
              .filter(
                (p, idx) =>
                  !(idx === 0 && p.isHeading && p.text.trim() === chapter.title.trim()),
              )
              .map((paragraph) => (
                <p
                  key={paragraph.index}
                  className={`reader-paragraph ${paragraph.isHeading ? 'is-heading' : ''} ${
                    paragraph.isQuote ? 'is-quote' : ''
                  }`}
                >
                  {paragraph.sentences.map((sentence, sIdx) => {
                    const isActive = sentence.globalIndex === activeSentenceIdx;
                    return (
                      <span key={sentence.globalIndex}>
                        <span
                          ref={(node) => {
                            if (node) sentenceRefs.current.set(sentence.globalIndex, node);
                            else sentenceRefs.current.delete(sentence.globalIndex);
                          }}
                          className={`reader-sentence ${isActive ? 'active' : ''}`}
                          onClick={() => {
                            setFollowVoice(true);
                            onPlaySentence(sentence.globalIndex);
                          }}
                        >
                          {renderSentenceText(sentence, isActive)}
                        </span>
                        {sIdx + 1 < paragraph.sentences.length ? ' ' : ''}
                      </span>
                    );
                  })}
                </p>
              ))}

            <div className="chapter-nav-footer">
              <button
                className="btn btn-secondary"
                disabled={viewingChapter <= 0}
                onClick={() => {
                  const next = viewingChapter - 1;
                  setViewingChapter(next);
                  window.scrollTo({ top: 0, behavior: 'smooth' });
                }}
              >
                <ChevronLeft size={17} />
                Anterior
              </button>

              <button
                className="btn btn-ink"
                disabled={viewingChapter + 1 >= book.chapters.length}
                onClick={() => {
                  const next = viewingChapter + 1;
                  setViewingChapter(next);
                  window.scrollTo({ top: 0, behavior: 'smooth' });
                }}
              >
                Siguiente capítulo
                <ChevronRight size={17} />
              </button>
            </div>
          </>
        )}
      </main>

      {/* Floating Audiobook Capsule */}
      <div className="audiobook-capsule-wrap">
        {isThisBook && playback.isPlaying && !followVoice && (
          <button
            className="return-narrator-pill"
            onClick={() => {
              setFollowVoice(true);
              setViewingChapter(playback.currentChapterIndex);
              const el = sentenceRefs.current.get(activeSentenceIdx);
              el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
            }}
          >
            <LocateFixed size={15} />
            Volver al narrador
          </button>
        )}

        <div className="audiobook-capsule">
          <button
            id="reader-play-pause-btn"
            className="capsule-play-btn"
            title={playback.isPlaying ? 'Pausar narración' : 'Iniciar narración'}
            onClick={() => {
              setFollowVoice(true);
              onTogglePlay();
            }}
          >
            {isThisBook && playback.isPlaying ? (
              <Pause size={22} fill="currentColor" />
            ) : (
              <Play size={22} fill="currentColor" />
            )}
          </button>

          <div className="capsule-info" onClick={() => setOpenSheet('theater')}>
            <div className="capsule-provider">
              {playback.isBuffering
                ? 'Sintetizando voz...'
                : playback.activeProviderLabel}
            </div>
            <div className="capsule-sub">
              Toca cualquier frase para narrar · {playback.speed.toFixed(2)}x
              {playback.usedCache ? ' · Caché' : ''}
            </div>
          </div>

          <button
            className="btn-icon"
            title="Retroceder 15s"
            onClick={() => onSkipSeconds(-15)}
          >
            <RotateCcw size={17} />
          </button>
          <button
            className="btn-icon"
            title="Avanzar 15s"
            onClick={() => onSkipSeconds(15)}
          >
            <RotateCw size={17} />
          </button>
          <button
            id="reader-expand-theater-btn"
            className="btn-icon"
            title="Abrir reproductor completo"
            onClick={() => setOpenSheet('theater')}
          >
            <ChevronUp size={19} />
          </button>
        </div>
      </div>

      {/* Expandable Audiobook Theater Sheet */}
      {openSheet === 'theater' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Reproductor Audiolibro</h3>
              <button
                className="btn-icon"
                aria-label="Cerrar reproductor"
                onClick={() => setOpenSheet('none')}
              >
                <X size={18} />
              </button>
            </div>

            <div style={{ marginBottom: 18 }}>
              <input
                type="range"
                aria-label="Progreso de narración"
                min={0}
                max={Math.max(1, allSentences.length - 1)}
                value={activeSentenceIdx}
                onChange={(e) => onPlaySentence(Number(e.target.value))}
                style={{ width: '100%', accentColor: 'var(--accent)' }}
              />
              <div className="hero-meta" style={{ marginBottom: 0 }}>
                <span>
                  Oración {activeSentenceIdx + 1} / {allSentences.length}
                </span>
                <span>{progressPct}%</span>
              </div>
            </div>

            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'center',
                gap: 14,
                marginBottom: 22,
              }}
            >
              <button className="btn-icon" aria-label="Frase anterior" title="Frase anterior" onClick={onPrevSentence}>
                <ChevronLeft size={20} />
              </button>
              <button className="btn-icon" aria-label="Retroceder 15 segundos" title="-15s" onClick={() => onSkipSeconds(-15)}>
                <RotateCcw size={18} />
              </button>
              <button
                className="capsule-play-btn"
                aria-label={playback.isPlaying ? 'Pausar audiolibro' : 'Reproducir audiolibro'}
                style={{ width: 58, height: 58, borderRadius: 999 }}
                onClick={onTogglePlay}
              >
                {playback.isPlaying ? (
                  <Pause size={26} fill="currentColor" />
                ) : (
                  <Play size={26} fill="currentColor" />
                )}
              </button>
              <button className="btn-icon" title="+15s" onClick={() => onSkipSeconds(15)}>
                <RotateCw size={18} />
              </button>
              <button className="btn-icon" title="Frase siguiente" onClick={onNextSentence}>
                <ChevronRight size={20} />
              </button>
            </div>

            <div style={{ marginBottom: 18 }}>
              <div className="hero-meta" style={{ marginBottom: 6 }}>
                <span style={{ color: 'var(--ink)', fontWeight: 600 }}>Velocidad</span>
                <span style={{ color: 'var(--accent)', fontWeight: 700 }}>
                  {playback.speed.toFixed(2)}x
                </span>
              </div>
              <input
                type="range"
                min={0.75}
                max={2.5}
                step={0.05}
                value={playback.speed}
                onChange={(e) => onSetSpeed(Number(e.target.value))}
                style={{ width: '100%', accentColor: 'var(--accent)' }}
              />
            </div>

            <div style={{ marginBottom: 20 }}>
              <div className="hero-meta" style={{ marginBottom: 8 }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, color: 'var(--ink)', fontWeight: 600 }}>
                  <Timer size={15} /> Temporizador de sueño
                </span>
                {playback.sleepSecondsRemaining != null && (
                  <span style={{ color: 'var(--accent)' }}>
                    {Math.floor(playback.sleepSecondsRemaining / 60)}:
                    {String(playback.sleepSecondsRemaining % 60).padStart(2, '0')}
                  </span>
                )}
              </div>
              <div className="filter-row">
                {(
                  [
                    ['off', 'Apagado'],
                    ['min15', '15 min'],
                    ['min30', '30 min'],
                    ['min45', '45 min'],
                    ['end_of_chapter', 'Fin de capítulo'],
                  ] as const
                ).map(([mode, label]) => (
                  <button
                    key={mode}
                    className={`chip ${playback.sleepTimerMode === mode ? 'active' : ''}`}
                    onClick={() => onSetSleepTimer(mode)}
                  >
                    {label}
                  </button>
                ))}
              </div>
            </div>

            <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
              <button
                id="export-chapter-audio-btn"
                className="btn btn-primary"
                style={{ width: '100%' }}
                disabled={exportProgress !== null}
                onClick={() => void handleExportCurrentChapter()}
              >
                <Download size={16} />
                {exportProgress
                  ? `Exportando capítulo (${exportProgress.done}/${exportProgress.total})...`
                  : `Exportar capítulo ${viewingChapter + 1} como audiolibro (.wav/.mp3)`}
              </button>

              {exportStatus && (
                <div
                  className="font-mono"
                  style={{
                    fontSize: '0.76rem',
                    padding: '8px 12px',
                    borderRadius: 10,
                    background: 'var(--canvas)',
                    border: '1px solid var(--hairline)',
                    color: 'var(--ink-muted)',
                  }}
                >
                  {exportStatus}
                </div>
              )}

              <button
                className="btn btn-secondary"
                style={{ width: '100%' }}
                onClick={() => {
                  setOpenSheet('none');
                  onOpenVoiceStudio();
                }}
              >
                <SlidersHorizontal size={16} />
                Cambiar motor de voz (Open Source / ElevenLabs / API Genérica)
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Typography & Theme Sheet */}
      {openSheet === 'typography' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Apariencia y Tipografía</h3>
              <button className="btn-icon" onClick={() => setOpenSheet('none')}>
                <X size={18} />
              </button>
            </div>

            <div className="theme-swatch-row">
              {THEME_SWATCHES.map((sw) => (
                <button
                  key={sw.mode}
                  className="theme-swatch"
                  style={{
                    background: sw.bg,
                    color: sw.fg,
                    borderColor:
                      prefs.themeMode === sw.mode ? 'var(--accent)' : 'var(--hairline)',
                  }}
                  onClick={() => onUpdatePrefs({ ...prefs, themeMode: sw.mode })}
                >
                  <span style={{ fontSize: '1.1rem', fontWeight: 700 }}>Aa</span>
                  <span>{sw.label}</span>
                </button>
              ))}
            </div>

            <div className="filter-row" style={{ marginBottom: 18 }}>
              {(
                [
                  ['newsreader', 'Editorial Serif'],
                  ['literata', 'Literata Clásica'],
                  ['jakarta', 'Sans Moderna'],
                  ['mono', 'Mono'],
                ] as const
              ).map(([fam, label]) => (
                <button
                  key={fam}
                  className={`chip ${prefs.fontFamily === fam ? 'active' : ''}`}
                  onClick={() => onUpdatePrefs({ ...prefs, fontFamily: fam })}
                >
                  {label}
                </button>
              ))}
            </div>

            <label className="field-label" style={{ marginBottom: 14 }}>
              <span>Tamaño de letra ({prefs.fontSize}px)</span>
              <input
                type="range"
                min={15}
                max={30}
                value={prefs.fontSize}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, fontSize: Number(e.target.value) })
                }
                style={{ accentColor: 'var(--accent)' }}
              />
            </label>

            <label className="field-label" style={{ marginBottom: 14 }}>
              <span>Interlineado ({prefs.lineHeight.toFixed(2)})</span>
              <input
                type="range"
                min={1.35}
                max={2.2}
                step={0.05}
                value={prefs.lineHeight}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, lineHeight: Number(e.target.value) })
                }
                style={{ accentColor: 'var(--accent)' }}
              />
            </label>

            <div className="toggle-row">
              <span>Resaltado karaoke palabra por palabra</span>
              <input
                type="checkbox"
                checked={prefs.highlightWordLevel}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, highlightWordLevel: e.target.checked })
                }
              />
            </div>
            <div className="toggle-row">
              <span>Texto justificado</span>
              <input
                type="checkbox"
                checked={prefs.justifyText}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, justifyText: e.target.checked })
                }
              />
            </div>
          </div>
        </div>
      )}

      {/* Chapters TOC & Bookmarks Sheet */}
      {openSheet === 'toc' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Capítulos y Marcadores</h3>
              <button className="btn-icon" onClick={() => setOpenSheet('none')}>
                <X size={18} />
              </button>
            </div>

            <div style={{ marginBottom: 18 }}>
              <div className="chapter-eyebrow">Capítulos ({book.chapters.length})</div>
              {book.chapters.map((ch) => (
                <button
                  key={ch.index}
                  className="btn btn-secondary"
                  style={{
                    width: '100%',
                    justifyContent: 'flex-start',
                    marginBottom: 8,
                    borderColor:
                      ch.index === viewingChapter ? 'var(--accent)' : undefined,
                  }}
                  onClick={() => {
                    setViewingChapter(ch.index);
                    onJumpChapter(ch.index);
                    setOpenSheet('none');
                  }}
                >
                  <span className="font-mono" style={{ opacity: 0.7 }}>
                    {ch.index + 1}.
                  </span>
                  <span>{ch.title}</span>
                </button>
              ))}
            </div>

            {book.bookmarks.length > 0 && (
              <div>
                <div className="chapter-eyebrow">
                  Marcadores ({book.bookmarks.length})
                </div>
                {book.bookmarks.map((bm: BookBookmark) => (
                  <button
                    key={bm.id}
                    className="btn btn-secondary"
                    style={{
                      width: '100%',
                      justifyContent: 'flex-start',
                      textAlign: 'left',
                      marginBottom: 8,
                    }}
                    onClick={() => {
                      setViewingChapter(bm.chapterIndex);
                      setFollowVoice(true);
                      onPlaySentence(bm.sentenceGlobalIndex);
                      setOpenSheet('none');
                    }}
                  >
                    <Bookmark size={14} color="var(--accent)" />
                    <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                      {bm.excerpt}
                    </span>
                  </button>
                ))}
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
