import { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import {
  ArrowLeft,
  Bookmark,
  BookOpenCheck,
  ChevronLeft,
  ChevronRight,
  ChevronUp,
  Download,
  Highlighter,
  List,
  LocateFixed,
  Maximize2,
  Minimize2,
  Music,
  Pause,
  Play,
  RotateCcw,
  RotateCw,
  Search,
  ShieldCheck,
  SlidersHorizontal,
  Sparkles,
  Timer,
  Type,
  Upload,
  X,
} from 'lucide-react';

import { cronistaBridge } from '../core/bridge';
import { getAllSentences } from '../core/sampleBooks';
import type {
  AmbientPresetId,
  AmbientSoundConfig,
  AudiobookPlaybackState,
  Book,
  BookBookmark,
  BookHighlight,
  BookSentence,
  CronistaThemeMode,
  HighlightColor,
  ReaderFontFamily,
  ReaderMemoryResult,
  ReaderPageTurnMode,
  ReaderPreferences,
  SleepTimerMode,
} from '../types/cronista';
import { AMBIENT_PRESETS } from '../types/cronista';
import { PageCurlOverlay } from './PageCurlOverlay';

interface ReaderViewProps {
  book: Book;
  playback: AudiobookPlaybackState;
  prefs: ReaderPreferences;
  ambientConfig: AmbientSoundConfig;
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
  onSetHighlight: (sentence: BookSentence, color: HighlightColor | null) => void;
  onUpdatePrefs: (prefs: ReaderPreferences) => void;
  onUpdateAmbientConfig: (config: AmbientSoundConfig) => void;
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

const PAGE_TURN_MODES: Array<{
  id: ReaderPageTurnMode;
  title: string;
  badge: string;
  subtitle: string;
}> = [
  {
    id: 'curl',
    title: 'Hoja 3D Realista',
    badge: 'Apple / Moon+',
    subtitle: 'Curvatura física de papel con sombra cilíndrica',
  },
  {
    id: 'slide',
    title: 'Deslizar Suave',
    badge: 'Google Play',
    subtitle: 'Desplazamiento horizontal táctil a 60 fps',
  },
  {
    id: 'fade',
    title: 'Fundido Editorial',
    badge: 'OLED / E-Ink',
    subtitle: 'Transición limpia sin movimiento lateral',
  },
  {
    id: 'scroll',
    title: 'Pergamino Continuo',
    badge: 'Clásico',
    subtitle: 'Lectura vertical fluida por capítulos',
  },
];

const HIGHLIGHT_SWATCHES: Array<{ color: HighlightColor; label: string; hex: string }> = [
  { color: 'amber', label: 'Ámbar', hex: '#D97706' },
  { color: 'sage', label: 'Salvia', hex: '#16A34A' },
  { color: 'indigo', label: 'Índigo', hex: '#4F46E5' },
  { color: 'crimson', label: 'Carmesí', hex: '#E11D48' },
];

const COLUMN_GAP = 48;

function extractCandidateTerms(text: string): string[] {
  const matches = text.match(/\b[A-ZÁÉÍÓÚÑ][\p{L}]{2,}\b/gu) ?? [];
  const stop = new Set([
    'Capítulo', 'Chapter', 'Sobre', 'Cuando', 'Durante', 'Entonces',
    'Pero', 'Para', 'Como', 'Desde', 'Entre', 'Mientras', 'Built', 'While', 'Tap',
  ]);
  const uniq: string[] = [];
  for (const word of matches) {
    if (!stop.has(word) && !uniq.includes(word)) {
      uniq.push(word);
    }
  }
  return uniq.slice(0, 5);
}

export function ReaderView({
  book,
  playback,
  prefs,
  ambientConfig,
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
  onSetHighlight,
  onUpdatePrefs,
  onUpdateAmbientConfig,
  onExportChapter,
}: ReaderViewProps) {
  const [viewingChapter, setViewingChapter] = useState(
    Math.min(book.currentChapterIndex, Math.max(0, book.chapters.length - 1)),
  );
  const [followVoice, setFollowVoice] = useState(true);
  const [isImmersive, setIsImmersive] = useState(false);
  const [openSheet, setOpenSheet] = useState<
    'none' | 'theater' | 'typography' | 'toc' | 'ambient' | 'xray'
  >('none');

  // Pagination & 3D Curl / Slide state
  const isPaginated = prefs.pageTurnMode !== 'scroll';
  const [viewportWidth, setViewportWidth] = useState(640);
  const [currentPage, setCurrentPage] = useState(0);
  const [totalPages, setTotalPages] = useState(1);
  const [dragDx, setDragDx] = useState(0);
  const [fadeOpacity, setFadeOpacity] = useState(1);
  const [curlOverlay, setCurlOverlay] = useState<{
    progress: number;
    yRatio: number;
  } | null>(null);
  const [gestureHud, setGestureHud] = useState<string | null>(null);
  const pendingLastPageOnChapterLoad = useRef(false);

  // Reader Memory X-Ray & Editorial Highlights state
  const [inspectedSentence, setInspectedSentence] = useState<BookSentence | null>(null);
  const [memoryQuery, setMemoryQuery] = useState('');
  const [memoryResult, setMemoryResult] = useState<ReaderMemoryResult | null>(null);

  // Chapter audiobook export state
  const [exportProgress, setExportProgress] = useState<{ done: number; total: number } | null>(null);
  const [exportStatus, setExportStatus] = useState<string | null>(null);

  const sentenceRefs = useRef<Map<number, HTMLSpanElement>>(new Map());
  const viewportRef = useRef<HTMLDivElement | null>(null);
  const trackRef = useRef<HTMLDivElement | null>(null);
  const frameRef = useRef<HTMLDivElement | null>(null);
  const customAudioInputRef = useRef<HTMLInputElement | null>(null);
  const isProgrammaticScroll = useRef(false);
  const curlRafRef = useRef<number>(0);
  const hudTimerRef = useRef<number>(0);
  const longPressTimerRef = useRef<number>(0);
  const didDragOrLongPressRef = useRef(false);
  const pointerGestureRef = useRef<{
    pointerId: number;
    startX: number;
    startY: number;
    startDim: number;
    mode: 'undecided' | 'page' | 'dimmer';
  } | null>(null);

  const isThisBook = playback.bookId === book.id;
  const activeSentenceIdx = isThisBook
    ? playback.currentSentenceIndex
    : book.currentSentenceIndex;

  const highlightsBySentence = useMemo(() => {
    const map = new Map<number, BookHighlight>();
    for (const h of book.highlights ?? []) {
      map.set(h.sentenceGlobalIndex, h);
    }
    return map;
  }, [book.highlights]);

  const showHud = useCallback((text: string) => {
    setGestureHud(text);
    window.clearTimeout(hudTimerRef.current);
    hudTimerRef.current = window.setTimeout(() => setGestureHud(null), 1300);
  }, []);

  const recomputePages = useCallback(() => {
    if (!isPaginated) return;
    const viewportEl = viewportRef.current;
    const trackEl = trackRef.current;
    if (!viewportEl || !trackEl) return;
    const w = Math.max(220, Math.floor(viewportEl.clientWidth));
    if (w !== viewportWidth) {
      setViewportWidth(w);
    }
    const stride = w + COLUMN_GAP;
    const computed = Math.max(1, Math.round((trackEl.scrollWidth + COLUMN_GAP) / stride));
    setTotalPages(computed);
    setCurrentPage((prev) => {
      if (pendingLastPageOnChapterLoad.current) {
        pendingLastPageOnChapterLoad.current = false;
        return computed - 1;
      }
      return Math.min(prev, computed - 1);
    });
  }, [isPaginated, viewportWidth]);

  useEffect(() => {
    if (!isPaginated || !viewportRef.current) return;
    const el = viewportRef.current;
    const ro = new ResizeObserver(() => {
      recomputePages();
    });
    ro.observe(el);
    const raf = requestAnimationFrame(recomputePages);
    return () => {
      ro.disconnect();
      cancelAnimationFrame(raf);
    };
  }, [
    isPaginated,
    recomputePages,
    viewingChapter,
    prefs.fontSize,
    prefs.lineHeight,
    prefs.fontFamily,
    prefs.maxWidth,
    prefs.justifyText,
    isImmersive,
  ]);

  const findSentencePage = useCallback(
    (globalIndex: number): number => {
      const sentEl = sentenceRefs.current.get(globalIndex);
      const trackEl = trackRef.current;
      if (!sentEl || !trackEl || viewportWidth <= 0) return 0;
      const relLeft =
        sentEl.getBoundingClientRect().left - trackEl.getBoundingClientRect().left;
      const stride = viewportWidth + COLUMN_GAP;
      return Math.max(0, Math.min(totalPages - 1, Math.floor((relLeft + 12) / stride)));
    },
    [viewportWidth, totalPages],
  );

  const runCurlAnimation = useCallback(
    (fromProgress: number, toProgress: number, yRatio: number, onMidpoint?: () => void) => {
      cancelAnimationFrame(curlRafRef.current);
      const start = performance.now();
      const duration = 370;
      let midpointFired = false;

      const step = (now: number) => {
        const rawT = Math.min(1, (now - start) / duration);
        // Smooth cubic ease-in-out
        const eased =
          rawT < 0.5 ? 4 * rawT * rawT * rawT : 1 - Math.pow(-2 * rawT + 2, 3) / 2;
        const p = fromProgress + (toProgress - fromProgress) * eased;

        if (!midpointFired && rawT >= 0.48) {
          midpointFired = true;
          onMidpoint?.();
        }

        if (rawT < 1) {
          setCurlOverlay({ progress: p, yRatio });
          curlRafRef.current = requestAnimationFrame(step);
        } else {
          if (!midpointFired) onMidpoint?.();
          setCurlOverlay(null);
        }
      };

      curlRafRef.current = requestAnimationFrame(step);
    },
    [],
  );

  const turnToPage = useCallback(
    (targetPage: number, yRatio = 0.54, startCurlProgress?: number) => {
      if (!isPaginated) return;

      // Cross-chapter book boundary handling
      if (targetPage >= totalPages) {
        if (viewingChapter + 1 < book.chapters.length) {
          const advance = () => {
            setViewingChapter((c) => c + 1);
            setCurrentPage(0);
          };
          if (prefs.pageTurnMode === 'curl') {
            runCurlAnimation(startCurlProgress ?? 0.04, 0.99, yRatio, advance);
          } else {
            advance();
          }
        } else if (startCurlProgress != null) {
          runCurlAnimation(startCurlProgress, 0.01, yRatio);
        }
        return;
      }

      if (targetPage < 0) {
        if (viewingChapter > 0) {
          const goBack = () => {
            pendingLastPageOnChapterLoad.current = true;
            setViewingChapter((c) => c - 1);
          };
          if (prefs.pageTurnMode === 'curl') {
            goBack();
            runCurlAnimation(0.95, 0.02, yRatio);
          } else {
            goBack();
          }
        }
        return;
      }

      if (targetPage === currentPage) {
        if (startCurlProgress != null) {
          runCurlAnimation(startCurlProgress, 0.01, yRatio);
        }
        return;
      }

      const isForward = targetPage > currentPage;

      if (prefs.pageTurnMode === 'curl') {
        if (isForward) {
          runCurlAnimation(startCurlProgress ?? 0.03, 0.99, yRatio, () => {
            setCurrentPage(targetPage);
          });
        } else {
          setCurrentPage(targetPage);
          runCurlAnimation(startCurlProgress ?? 0.96, 0.02, yRatio);
        }
      } else if (prefs.pageTurnMode === 'fade') {
        setFadeOpacity(0.14);
        window.setTimeout(() => {
          setCurrentPage(targetPage);
          setFadeOpacity(1);
        }, 115);
      } else {
        setCurrentPage(targetPage);
      }
    },
    [
      isPaginated,
      totalPages,
      viewingChapter,
      book.chapters.length,
      currentPage,
      prefs.pageTurnMode,
      runCurlAnimation,
    ],
  );

  // Sync Android hardware volume-key page turning safely (disabled whenever audio is playing)
  useEffect(() => {
    const enableVolumeKeys =
      isPaginated && prefs.volumeKeysTurnPages && !(isThisBook && playback.isPlaying);
    try {
      window.CronistaAndroidAudio?.setVolumeKeyPaging?.(enableVolumeKeys);
    } catch {
      // Ignore outside Android
    }
    return () => {
      try {
        window.CronistaAndroidAudio?.setVolumeKeyPaging?.(false);
      } catch {
        // Ignore
      }
    };
  }, [isPaginated, prefs.volumeKeysTurnPages, isThisBook, playback.isPlaying]);

  // Listen for Android volume keys & desktop keyboard Left/Right arrows
  useEffect(() => {
    if (!isPaginated || openSheet !== 'none') return;

    const onVolumePage = (ev: Event) => {
      const dir = (ev as CustomEvent<{ direction?: string }>).detail?.direction;
      setFollowVoice(false);
      if (dir === 'prev') turnToPage(currentPage - 1, 0.5);
      else if (dir === 'next') turnToPage(currentPage + 1, 0.5);
    };

    const onKeyDown = (ev: KeyboardEvent) => {
      if (ev.target instanceof HTMLInputElement || ev.target instanceof HTMLTextAreaElement) {
        return;
      }
      if (ev.key === 'ArrowRight' || ev.key === 'PageDown') {
        ev.preventDefault();
        if (playback.isPlaying) setFollowVoice(false);
        turnToPage(currentPage + 1, 0.55);
      } else if (ev.key === 'ArrowLeft' || ev.key === 'PageUp') {
        ev.preventDefault();
        if (playback.isPlaying) setFollowVoice(false);
        turnToPage(currentPage - 1, 0.55);
      }
    };

    window.addEventListener('cronista-volume-page', onVolumePage);
    window.addEventListener('keydown', onKeyDown);
    return () => {
      window.removeEventListener('cronista-volume-page', onVolumePage);
      window.removeEventListener('keydown', onKeyDown);
    };
  }, [isPaginated, openSheet, currentPage, turnToPage, playback.isPlaying]);

  // Sync initial page to saved sentence position once when opening a book or entering paginated mode
  useEffect(() => {
    if (!isPaginated) return;
    const raf = requestAnimationFrame(() => {
      setCurrentPage(findSentencePage(activeSentenceIdx));
    });
    return () => cancelAnimationFrame(raf);
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [book.id, isPaginated]);

  // Auto-follow chapter & active sentence smoothly ONLY while narration is actively playing
  useEffect(() => {
    if (!isThisBook || !playback.isPlaying || !followVoice) return;

    if (
      playback.currentChapterIndex !== viewingChapter &&
      playback.currentChapterIndex < book.chapters.length
    ) {
      setViewingChapter(playback.currentChapterIndex);
      setCurrentPage(0);
      return;
    }

    if (isPaginated) {
      const raf = requestAnimationFrame(() => {
        const targetPage = findSentencePage(activeSentenceIdx);
        if (targetPage !== currentPage) {
          turnToPage(targetPage, 0.62);
        }
      });
      return () => cancelAnimationFrame(raf);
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
    isPaginated,
    findSentencePage,
    currentPage,
    turnToPage,
  ]);

  // Detect manual scrolling in continuous scroll mode so user can browse ahead freely
  useEffect(() => {
    if (isPaginated) return;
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
  }, [isPaginated, playback.isPlaying, followVoice]);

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

  const openReaderMemoryForSentence = useCallback(
    async (sentence: BookSentence, initialQuery?: string) => {
      setInspectedSentence(sentence);
      const candidates = extractCandidateTerms(sentence.text);
      const q = initialQuery ?? candidates[0] ?? '';
      setMemoryQuery(q);
      setOpenSheet('xray');
      if (q.trim().length >= 2) {
        const res = await cronistaBridge.searchReaderMemory(
          book,
          q,
          Math.max(activeSentenceIdx, sentence.globalIndex),
        );
        setMemoryResult(res);
      } else {
        setMemoryResult(null);
      }
    },
    [book, activeSentenceIdx],
  );

  const runMemoryQuery = async (q: string) => {
    setMemoryQuery(q);
    if (q.trim().length < 2) {
      setMemoryResult(null);
      return;
    }
    const cutoff = Math.max(
      activeSentenceIdx,
      inspectedSentence?.globalIndex ?? activeSentenceIdx,
    );
    const res = await cronistaBridge.searchReaderMemory(book, q, cutoff);
    setMemoryResult(res);
  };

  const handleCustomAmbientUpload = (file: File) => {
    if (file.size <= 6 * 1024 * 1024) {
      const reader = new FileReader();
      reader.onload = () => {
        if (typeof reader.result === 'string') {
          onUpdateAmbientConfig({
            ...ambientConfig,
            preset: 'custom',
            customTrackName: file.name,
            customTrackDataUrl: reader.result,
          });
          showHud(`Ambiente cargado: ${file.name}`);
        }
      };
      reader.readAsDataURL(file);
    } else {
      const blobUrl = URL.createObjectURL(file);
      onUpdateAmbientConfig({
        ...ambientConfig,
        preset: 'custom',
        customTrackName: file.name,
        customTrackDataUrl: blobUrl,
      });
      showHud(`Ambiente cargado: ${file.name}`);
    }
  };

  // Pointer gestures on paginated frame (3D Curl drag, Google Slide drag, Moon+ Left-Edge Dimmer)
  const handleStagePointerDown = (e: React.PointerEvent<HTMLDivElement>) => {
    if (e.button !== 0 && e.pointerType === 'mouse') return;
    didDragOrLongPressRef.current = false;
    pointerGestureRef.current = {
      pointerId: e.pointerId,
      startX: e.clientX,
      startY: e.clientY,
      startDim: prefs.extraDimLevel,
      mode: 'undecided',
    };
  };

  const handleStagePointerMove = (e: React.PointerEvent<HTMLDivElement>) => {
    const g = pointerGestureRef.current;
    if (!g || g.pointerId !== e.pointerId) return;

    const dx = e.clientX - g.startX;
    const dy = e.clientY - g.startY;

    if (g.mode === 'undecided') {
      // Moon+ Reader Pro left-edge vertical dimmer swipe (within leftmost 28px)
      if (g.startX <= 28 && Math.abs(dy) > 14 && Math.abs(dy) > Math.abs(dx) * 1.2) {
        g.mode = 'dimmer';
        didDragOrLongPressRef.current = true;
        window.clearTimeout(longPressTimerRef.current);
      } else if (
        isPaginated &&
        Math.abs(dx) > 18 &&
        Math.abs(dx) > Math.abs(dy) * 1.15
      ) {
        g.mode = 'page';
        didDragOrLongPressRef.current = true;
        window.clearTimeout(longPressTimerRef.current);
      } else {
        return;
      }
    }

    if (g.mode === 'dimmer') {
      const delta = dy / 320;
      const nextDim = Math.min(0.68, Math.max(0, Number((g.startDim + delta).toFixed(2))));
      onUpdatePrefs({ ...prefs, extraDimLevel: nextDim });
      showHud(`Filtro nocturno extra · -${Math.round(nextDim * 100)}%`);
      return;
    }

    if (g.mode === 'page') {
      const rect = frameRef.current?.getBoundingClientRect();
      const width = Math.max(260, rect?.width ?? viewportWidth);
      const yRatio = rect
        ? Math.min(0.88, Math.max(0.12, (e.clientY - rect.top) / rect.height))
        : 0.52;

      if (prefs.pageTurnMode === 'curl') {
        if (dx < 0) {
          const p = Math.min(0.95, Math.max(0.02, -dx / width));
          setCurlOverlay({ progress: p, yRatio });
        } else if (currentPage > 0 || viewingChapter > 0) {
          const p = Math.min(0.95, Math.max(0.05, 1 - dx / width));
          setCurlOverlay({ progress: p, yRatio });
        }
      } else if (prefs.pageTurnMode === 'slide') {
        setDragDx(dx * 0.9);
      }
    }
  };

  const handleStagePointerUp = (e: React.PointerEvent<HTMLDivElement>) => {
    const g = pointerGestureRef.current;
    pointerGestureRef.current = null;
    if (!g || g.pointerId !== e.pointerId) return;

    const dx = e.clientX - g.startX;
    const rect = frameRef.current?.getBoundingClientRect();
    const width = Math.max(260, rect?.width ?? viewportWidth);
    const yRatio = rect
      ? Math.min(0.88, Math.max(0.12, (e.clientY - rect.top) / rect.height))
      : 0.52;

    if (g.mode === 'page') {
      setDragDx(0);
      if (playback.isPlaying) setFollowVoice(false);

      if (dx < -48) {
        const startP =
          prefs.pageTurnMode === 'curl'
            ? Math.min(0.92, Math.max(0.04, -dx / width))
            : undefined;
        turnToPage(currentPage + 1, yRatio, startP);
      } else if (dx > 48) {
        setCurlOverlay(null);
        turnToPage(currentPage - 1, yRatio);
      } else {
        setCurlOverlay(null);
      }
      return;
    }

    // Margin tap zones / blank space immersive toggle when tapping outside sentences & buttons
    if (g.mode === 'undecided' && !didDragOrLongPressRef.current && rect) {
      const target = e.target as HTMLElement;
      const hitInteractive = target.closest('.reader-sentence, button, a, input');
      if (!hitInteractive) {
        const relX = (e.clientX - rect.left) / rect.width;
        if (isPaginated && relX <= 0.16) {
          if (playback.isPlaying) setFollowVoice(false);
          turnToPage(currentPage - 1, yRatio);
        } else if (isPaginated && relX >= 0.84) {
          if (playback.isPlaying) setFollowVoice(false);
          turnToPage(currentPage + 1, yRatio);
        } else if (prefs.immersiveTapToHide) {
          setIsImmersive((v) => !v);
        }
      }
    }
  };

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

  const activeAmbientId: AmbientPresetId =
    playback.activeAmbientPreset ?? ambientConfig.preset;
  const activeAmbientMeta = AMBIENT_PRESETS.find((p) => p.id === activeAmbientId);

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

  const renderChapterContent = () => {
    if (!chapter) return null;
    return (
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
                const hl = highlightsBySentence.get(sentence.globalIndex);
                return (
                  <span key={sentence.globalIndex}>
                    <span
                      ref={(node) => {
                        if (node) sentenceRefs.current.set(sentence.globalIndex, node);
                        else sentenceRefs.current.delete(sentence.globalIndex);
                      }}
                      className={`reader-sentence ${isActive ? 'active' : ''} ${
                        hl ? `hl-${hl.color}` : ''
                      }`}
                      onPointerDown={() => {
                        window.clearTimeout(longPressTimerRef.current);
                        longPressTimerRef.current = window.setTimeout(() => {
                          didDragOrLongPressRef.current = true;
                          void openReaderMemoryForSentence(sentence);
                        }, 480);
                      }}
                      onPointerUp={() => window.clearTimeout(longPressTimerRef.current)}
                      onPointerCancel={() => window.clearTimeout(longPressTimerRef.current)}
                      onContextMenu={(ev) => {
                        ev.preventDefault();
                        didDragOrLongPressRef.current = true;
                        void openReaderMemoryForSentence(sentence);
                      }}
                      onClick={() => {
                        if (didDragOrLongPressRef.current) {
                          didDragOrLongPressRef.current = false;
                          return;
                        }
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
      </>
    );
  };

  const stride = viewportWidth + COLUMN_GAP;
  const trackTransformX = -currentPage * stride + dragDx;

  return (
    <div
      className={`reader-page ${isPaginated ? 'is-paginated' : ''} ${
        isImmersive ? 'is-immersive' : ''
      }`}
    >
      {/* Moon+ Extra Night Dimmer Filter */}
      {prefs.extraDimLevel > 0.01 && (
        <div
          className="extra-night-dimmer"
          style={{ opacity: prefs.extraDimLevel }}
          aria-hidden="true"
        />
      )}

      {gestureHud && <div className="gesture-hud-pill">{gestureHud}</div>}

      {isImmersive && (
        <button
          className="btn-icon immersive-restore-btn"
          title="Salir de pantalla completa"
          aria-label="Salir de pantalla completa"
          onClick={() => setIsImmersive(false)}
        >
          <Minimize2 size={16} />
        </button>
      )}

      {/* Hidden Custom Audio File Input */}
      <input
        ref={customAudioInputRef}
        type="file"
        accept="audio/*"
        style={{ display: 'none' }}
        onChange={(e) => {
          const f = e.target.files?.[0];
          if (f) handleCustomAmbientUpload(f);
          e.target.value = '';
        }}
      />

      {/* Sticky Minimal Editorial Topbar */}
      <header className="reader-topbar">
        <button className="btn-icon" title="Volver a la estantería" onClick={onBack}>
          <ArrowLeft size={18} />
        </button>

        <div className="reader-topbar-title">
          <h1>{book.title}</h1>
          <p>
            {chapter?.title} · {progressPct}%
            {isPaginated ? ` · Pág. ${currentPage + 1}/${totalPages}` : ''}
          </p>
        </div>

        <div style={{ display: 'flex', gap: 6 }}>
          <button
            id="reader-ambient-btn"
            className="btn-icon"
            title="Música de fondo y ambiente"
            style={{
              color: ambientConfig.preset !== 'off' ? 'var(--accent)' : undefined,
              borderColor: ambientConfig.preset !== 'off' ? 'var(--accent)' : undefined,
            }}
            onClick={() => setOpenSheet('ambient')}
          >
            <Music size={17} />
          </button>
          <button
            id="reader-xray-btn"
            className="btn-icon"
            title="Memoria del Lector (Sin Spoilers) y Subrayado"
            onClick={() => {
              if (currentSentenceObj) {
                void openReaderMemoryForSentence(currentSentenceObj);
              }
            }}
          >
            <Search size={17} />
          </button>
          <button
            className="btn-icon"
            title="Guardar marcador"
            style={{ color: isBookmarked ? 'var(--accent)' : undefined }}
            onClick={() => currentSentenceObj && onToggleBookmark(currentSentenceObj)}
          >
            <Bookmark size={17} fill={isBookmarked ? 'currentColor' : 'none'} />
          </button>
          <button
            id="reader-toc-btn"
            className="btn-icon"
            title="Índice, marcadores y subrayados"
            onClick={() => setOpenSheet('toc')}
          >
            <List size={17} />
          </button>
          <button
            id="reader-typography-btn"
            className="btn-icon"
            title="Apariencia, paso de página y tipografía"
            onClick={() => setOpenSheet('typography')}
          >
            <Type size={17} />
          </button>
          <button
            className="btn-icon"
            title="Modo lectura inmersiva"
            onClick={() => setIsImmersive(true)}
          >
            <Maximize2 size={16} />
          </button>
        </div>
      </header>

      {/* Main Book Canvas: Paginated (Apple 3D Curl / Google Slide / OLED Fade) vs Scroll */}
      {isPaginated ? (
        <div
          className="reader-paged-stage"
          onPointerDown={handleStagePointerDown}
          onPointerMove={handleStagePointerMove}
          onPointerUp={handleStagePointerUp}
          onPointerCancel={() => {
            pointerGestureRef.current = null;
            setDragDx(0);
            setCurlOverlay(null);
          }}
        >
          <div
            ref={frameRef}
            className="reader-paged-frame"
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

            <div ref={viewportRef} className="reader-paged-viewport">
              <div
                ref={trackRef}
                className={`reader-paged-track mode-${prefs.pageTurnMode} ${
                  dragDx !== 0 ? 'is-dragging' : ''
                }`}
                style={{
                  columnWidth: `${viewportWidth}px`,
                  columnGap: `${COLUMN_GAP}px`,
                  transform: `translate3d(${trackTransformX}px, 0, 0)`,
                  opacity: prefs.pageTurnMode === 'fade' ? fadeOpacity : 1,
                }}
              >
                {renderChapterContent()}
              </div>
            </div>

            {prefs.pageTurnMode === 'curl' && curlOverlay && (
              <PageCurlOverlay
                progress={curlOverlay.progress}
                touchYRatio={curlOverlay.yRatio}
                themeMode={prefs.themeMode}
              />
            )}

            <footer className="reader-paged-footer">
              <button
                id="paged-prev-btn"
                className="paged-nav-btn"
                disabled={currentPage <= 0 && viewingChapter <= 0}
                onClick={() => {
                  if (playback.isPlaying) setFollowVoice(false);
                  turnToPage(currentPage - 1, 0.55);
                }}
              >
                <ChevronLeft size={13} />
                Ant.
              </button>

              <span>
                Página {currentPage + 1} de {totalPages} · Cap. {viewingChapter + 1}/
                {book.chapters.length}
                {ambientConfig.preset !== 'off' && activeAmbientMeta
                  ? ` · ♪ ${activeAmbientMeta.name}`
                  : ''}
              </span>

              <button
                id="paged-next-btn"
                className="paged-nav-btn"
                disabled={
                  currentPage + 1 >= totalPages &&
                  viewingChapter + 1 >= book.chapters.length
                }
                onClick={() => {
                  if (playback.isPlaying) setFollowVoice(false);
                  turnToPage(currentPage + 1, 0.55);
                }}
              >
                Sig.
                <ChevronRight size={13} />
              </button>
            </footer>
          </div>
        </div>
      ) : (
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

          {renderChapterContent()}

          {chapter && (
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
          )}
        </main>
      )}

      {/* Floating Audiobook Capsule */}
      <div className="audiobook-capsule-wrap">
        {isThisBook && playback.isPlaying && !followVoice && (
          <button
            className="return-narrator-pill"
            onClick={() => {
              setFollowVoice(true);
              setViewingChapter(playback.currentChapterIndex);
              if (isPaginated) {
                turnToPage(findSentencePage(activeSentenceIdx), 0.55);
              } else {
                const el = sentenceRefs.current.get(activeSentenceIdx);
                el?.scrollIntoView({ behavior: 'smooth', block: 'center' });
              }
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
            <div className="capsule-provider" style={{ display: 'flex', alignItems: 'center', gap: 6 }}>
              <span>
                {playback.isBuffering
                  ? 'Sintetizando voz...'
                  : playback.activeProviderLabel}
              </span>
              {playback.activeVoiceRole === 'dialogue' && (
                <span className="voice-role-pill">Diálogo</span>
              )}
            </div>
            <div className="capsule-sub">
              {isPaginated ? 'Desliza para pasar hoja · ' : 'Toca cualquier frase · '}
              {playback.speed.toFixed(2)}x
              {ambientConfig.preset !== 'off' && activeAmbientMeta
                ? ` · ♪ ${activeAmbientMeta.name}`
                : ''}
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
                marginBottom: 20,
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

            <div style={{ marginBottom: 16 }}>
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

            {/* Quick Ambient Soundscape Bar inside Player */}
            <div
              style={{
                padding: 12,
                borderRadius: 15,
                background: 'var(--canvas)',
                border: '1px solid var(--hairline)',
                marginBottom: 16,
              }}
            >
              <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', marginBottom: 8 }}>
                <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6, fontSize: '0.82rem', fontWeight: 700 }}>
                  <Music size={15} color="var(--accent)" />
                  Música de fondo susurrada
                </span>
                <button
                  className="chip"
                  style={{ fontSize: '0.72rem', padding: '3px 10px' }}
                  onClick={() => setOpenSheet('ambient')}
                >
                  Mezclador completo
                </button>
              </div>
              <div className="filter-row">
                {AMBIENT_PRESETS.slice(0, 6).map((preset) => (
                  <button
                    key={preset.id}
                    className={`chip ${ambientConfig.preset === preset.id ? 'active' : ''}`}
                    style={{ fontSize: '0.74rem', padding: '5px 11px' }}
                    onClick={() =>
                      onUpdateAmbientConfig({ ...ambientConfig, preset: preset.id })
                    }
                  >
                    {preset.name}
                  </button>
                ))}
              </div>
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
                Estudio de Voz (Modo Teatro Multivoz / ONNX / ElevenLabs)
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Ambient Soundscapes & Psychoacoustic Mixer Sheet */}
      {openSheet === 'ambient' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Música de Fondo y Atmósferas</h3>
              <button className="btn-icon" onClick={() => setOpenSheet('none')}>
                <X size={18} />
              </button>
            </div>

            <p style={{ margin: '0 0 14px', fontSize: '0.8rem', color: 'var(--ink-muted)' }}>
              Mezcla psicoacústica con filtro <strong>Vocal Pocket (-8.5 dB @ 2.1 kHz)</strong> para que el fondo suene bajísimo y jamás tape las consonantes del narrador.
            </p>

            <div className="ambient-grid">
              {AMBIENT_PRESETS.map((preset) => {
                const isSelected = ambientConfig.preset === preset.id;
                return (
                  <button
                    key={preset.id}
                    id={`ambient-preset-${preset.id}`}
                    className={`mode-card ${isSelected ? 'active' : ''}`}
                    onClick={() => {
                      if (preset.id === 'custom' && !ambientConfig.customTrackDataUrl) {
                        customAudioInputRef.current?.click();
                        return;
                      }
                      onUpdateAmbientConfig({ ...ambientConfig, preset: preset.id });
                    }}
                  >
                    <div className="mode-card-title">
                      <span>{preset.name}</span>
                      <span className="provider-badge">{preset.badge}</span>
                    </div>
                    <span className="mode-card-sub">
                      {preset.id === 'custom' && ambientConfig.customTrackName
                        ? ambientConfig.customTrackName
                        : preset.subtitle}
                    </span>
                  </button>
                );
              })}
            </div>

            <button
              className="btn btn-secondary"
              style={{ width: '100%', marginBottom: 16 }}
              onClick={() => customAudioInputRef.current?.click()}
            >
              <Upload size={15} />
              {ambientConfig.customTrackName
                ? `Cambiar pista propia (${ambientConfig.customTrackName})`
                : 'Importar pista propia (.mp3, .ogg, .wav)'}
            </button>

            <label className="field-label" style={{ marginBottom: 14 }}>
              <span>
                Volumen susurro de fondo ({Math.round(ambientConfig.volume * 100)}%)
              </span>
              <input
                type="range"
                min={0.05}
                max={1}
                step={0.03}
                value={ambientConfig.volume}
                onChange={(e) =>
                  onUpdateAmbientConfig({
                    ...ambientConfig,
                    volume: Number(e.target.value),
                  })
                }
                style={{ accentColor: 'var(--accent)' }}
              />
            </label>

            <div className="toggle-row">
              <span>Auto-ducking inteligente al hablar el narrador (-3.5 dB)</span>
              <input
                type="checkbox"
                checked={ambientConfig.autoDuck}
                onChange={(e) =>
                  onUpdateAmbientConfig({ ...ambientConfig, autoDuck: e.target.checked })
                }
              />
            </div>

            <div className="toggle-row">
              <span>Sonar únicamente mientras la narración está activa</span>
              <input
                type="checkbox"
                checked={ambientConfig.playOnlyWhileNarrating}
                onChange={(e) =>
                  onUpdateAmbientConfig({
                    ...ambientConfig,
                    playOnlyWhileNarrating: e.target.checked,
                  })
                }
              />
            </div>

            <div className="toggle-row">
              <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                <Sparkles size={14} color="var(--accent)" />
                Adaptar atmósfera automáticamente al humor del capítulo
              </span>
              <input
                type="checkbox"
                checked={ambientConfig.adaptiveChapterMood}
                onChange={(e) =>
                  onUpdateAmbientConfig({
                    ...ambientConfig,
                    adaptiveChapterMood: e.target.checked,
                  })
                }
              />
            </div>
          </div>
        </div>
      )}

      {/* Typography, Page Turn Modes & Moon+ Ergonomics Sheet */}
      {openSheet === 'typography' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Apariencia y Paso de Página</h3>
              <button className="btn-icon" onClick={() => setOpenSheet('none')}>
                <X size={18} />
              </button>
            </div>

            <div className="chapter-eyebrow">Efecto de Paso de Página</div>
            <div className="mode-card-grid">
              {PAGE_TURN_MODES.map((m) => (
                <button
                  key={m.id}
                  id={`page-mode-${m.id}`}
                  className={`mode-card ${prefs.pageTurnMode === m.id ? 'active' : ''}`}
                  onClick={() => onUpdatePrefs({ ...prefs, pageTurnMode: m.id })}
                >
                  <div className="mode-card-title">
                    <span>{m.title}</span>
                    <span className="provider-badge">{m.badge}</span>
                  </div>
                  <span className="mode-card-sub">{m.subtitle}</span>
                </button>
              ))}
            </div>

            <div className="chapter-eyebrow">Paleta de Papel</div>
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

            <div className="filter-row" style={{ marginBottom: 16 }}>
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

            <label className="field-label" style={{ marginBottom: 12 }}>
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

            <label className="field-label" style={{ marginBottom: 12 }}>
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

            <label className="field-label" style={{ marginBottom: 14 }}>
              <span>
                Filtro nocturno extra tipo Moon+ (-{Math.round(prefs.extraDimLevel * 100)}% · o desliza borde izquierdo)
              </span>
              <input
                type="range"
                min={0}
                max={0.68}
                step={0.02}
                value={prefs.extraDimLevel}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, extraDimLevel: Number(e.target.value) })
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
            <div className="toggle-row">
              <span>Pasar página con botones de volumen (en silencio)</span>
              <input
                type="checkbox"
                checked={prefs.volumeKeysTurnPages}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, volumeKeysTurnPages: e.target.checked })
                }
              />
            </div>
            <div className="toggle-row">
              <span>Toque en margen vacío para pantalla completa</span>
              <input
                type="checkbox"
                checked={prefs.immersiveTapToHide}
                onChange={(e) =>
                  onUpdatePrefs({ ...prefs, immersiveTapToHide: e.target.checked })
                }
              />
            </div>
          </div>
        </div>
      )}

      {/* Anti-Spoiler Reader Memory (X-Ray) & 4-Color Editorial Highlight Sheet */}
      {openSheet === 'xray' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Memoria del Lector y Subrayado</h3>
              <button className="btn-icon" onClick={() => setOpenSheet('none')}>
                <X size={18} />
              </button>
            </div>

            {inspectedSentence && (
              <div
                style={{
                  padding: 13,
                  borderRadius: 14,
                  background: 'var(--canvas)',
                  border: '1px solid var(--hairline)',
                  marginBottom: 16,
                }}
              >
                <div
                  style={{
                    fontSize: '0.84rem',
                    fontStyle: 'italic',
                    marginBottom: 10,
                    color: 'var(--ink)',
                  }}
                >
                  “{inspectedSentence.text}”
                </div>

                <div
                  style={{
                    display: 'flex',
                    alignItems: 'center',
                    justifyContent: 'space-between',
                    gap: 10,
                    flexWrap: 'wrap',
                  }}
                >
                  <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    <Highlighter size={15} color="var(--ink-muted)" />
                    {HIGHLIGHT_SWATCHES.map((sw) => {
                      const currentHl = highlightsBySentence.get(
                        inspectedSentence.globalIndex,
                      );
                      const isSel = currentHl?.color === sw.color;
                      return (
                        <button
                          key={sw.color}
                          title={`Subrayar en ${sw.label}`}
                          className={`hl-dot ${isSel ? 'active' : ''}`}
                          style={{ background: sw.hex }}
                          onClick={() =>
                            onSetHighlight(
                              inspectedSentence,
                              isSel ? null : sw.color,
                            )
                          }
                        />
                      );
                    })}
                  </div>

                  <button
                    className="btn btn-primary"
                    style={{ padding: '6px 12px', fontSize: '0.78rem' }}
                    onClick={() => {
                      setFollowVoice(true);
                      onPlaySentence(inspectedSentence.globalIndex);
                      setOpenSheet('none');
                    }}
                  >
                    <Play size={13} /> Narrar desde aquí
                  </button>
                </div>
              </div>
            )}

            <div
              style={{
                display: 'flex',
                alignItems: 'center',
                gap: 6,
                marginBottom: 10,
                fontSize: '0.77rem',
                color: 'var(--accent)',
                fontWeight: 700,
              }}
            >
              <ShieldCheck size={16} />
              Escudo Anti-Spoilers activo · Busca solo hasta la oración #{activeSentenceIdx + 1}
            </div>

            {inspectedSentence && extractCandidateTerms(inspectedSentence.text).length > 0 && (
              <div className="filter-row" style={{ marginBottom: 10 }}>
                {extractCandidateTerms(inspectedSentence.text).map((term) => (
                  <button
                    key={term}
                    className={`chip ${memoryQuery === term ? 'active' : ''}`}
                    onClick={() => void runMemoryQuery(term)}
                  >
                    {term}
                  </button>
                ))}
              </div>
            )}

            <input
              className="field-input"
              placeholder="Escribe el nombre de un personaje, lugar o concepto..."
              value={memoryQuery}
              onChange={(e) => void runMemoryQuery(e.target.value)}
              style={{ marginBottom: 14 }}
            />

            {memoryResult && (
              <div style={{ display: 'flex', flexDirection: 'column', gap: 10 }}>
                <div className="font-mono" style={{ fontSize: '0.73rem', color: 'var(--ink-muted)' }}>
                  {memoryResult.totalMentionsSoFar === 0
                    ? `Sin menciones previas de "${memoryResult.query}" hasta tu punto actual de lectura.`
                    : `${memoryResult.totalMentionsSoFar} menciones encontradas sin spoilers:`}
                </div>

                {memoryResult.firstMention && (
                  <div
                    style={{
                      padding: 12,
                      borderRadius: 13,
                      background: 'var(--accent-soft)',
                      border: '1px solid var(--accent)',
                    }}
                  >
                    <div className="chapter-eyebrow" style={{ marginBottom: 4 }}>
                      <BookOpenCheck size={12} style={{ verticalAlign: 'middle', marginRight: 5 }} />
                      Primera aparición · {memoryResult.firstMention.chapterTitle}
                    </div>
                    <div style={{ fontSize: '0.83rem' }}>
                      {memoryResult.firstMention.excerpt}
                    </div>
                  </div>
                )}

                {memoryResult.recentMentions
                  .filter(
                    (m) =>
                      m.sentenceGlobalIndex !==
                      memoryResult.firstMention?.sentenceGlobalIndex,
                  )
                  .map((hit) => (
                    <button
                      key={hit.sentenceGlobalIndex}
                      className="mode-card"
                      onClick={() => {
                        setViewingChapter(hit.chapterIndex);
                        setFollowVoice(true);
                        onPlaySentence(hit.sentenceGlobalIndex);
                        setOpenSheet('none');
                      }}
                    >
                      <span className="font-mono" style={{ fontSize: '0.68rem', color: 'var(--accent)' }}>
                        {hit.chapterTitle} · Oración #{hit.sentenceGlobalIndex + 1}
                      </span>
                      <span style={{ fontSize: '0.81rem' }}>{hit.excerpt}</span>
                    </button>
                  ))}
              </div>
            )}
          </div>
        </div>
      )}

      {/* Chapters TOC, Bookmarks & Editorial Highlights Sheet */}
      {openSheet === 'toc' && (
        <div className="sheet-backdrop" onClick={() => setOpenSheet('none')}>
          <div className="sheet-panel" onClick={(e) => e.stopPropagation()}>
            <div className="sheet-header">
              <h3>Capítulos, Marcadores y Subrayados</h3>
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
                    setCurrentPage(0);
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
              <div style={{ marginBottom: 18 }}>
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

            {(book.highlights ?? []).length > 0 && (
              <div>
                <div className="chapter-eyebrow">
                  Subrayados Editoriales ({(book.highlights ?? []).length})
                </div>
                {(book.highlights ?? []).map((hl) => {
                  const sw = HIGHLIGHT_SWATCHES.find((s) => s.color === hl.color);
                  return (
                    <button
                      key={hl.id}
                      className="btn btn-secondary"
                      style={{
                        width: '100%',
                        justifyContent: 'flex-start',
                        textAlign: 'left',
                        marginBottom: 8,
                        borderLeft: `4px solid ${sw?.hex ?? 'var(--accent)'}`,
                      }}
                      onClick={() => {
                        setViewingChapter(hl.chapterIndex);
                        setFollowVoice(true);
                        onPlaySentence(hl.sentenceGlobalIndex);
                        setOpenSheet('none');
                      }}
                    >
                      <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                        {hl.text}
                      </span>
                    </button>
                  );
                })}
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
