import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/book.dart';
import '../../core/models/narration_rules.dart';
import '../../core/theme/cronista_theme.dart';
import '../../core/tts/audiobook_engine.dart';
import '../../state/cronista_providers.dart';
import 'audiobook_sheet.dart';
import 'toc_bookmarks_sheet.dart';
import 'typography_sheet.dart';

/// Next-generation distraction-free reader with synchronized word-by-word
/// audiobook highlighting, tap-to-narrate sentences, and free-browse support.
class ReaderScreen extends ConsumerStatefulWidget {
  const ReaderScreen({super.key, required this.bookId});

  final String bookId;

  @override
  ConsumerState<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends ConsumerState<ReaderScreen> {
  final ScrollController _scrollController = ScrollController();
  final Map<int, GlobalKey> _paragraphKeys = {};

  bool _chromeVisible = true;
  bool _followVoice = true;
  int _lastAutoScrolledSentence = -1;
  int _viewingChapterIndex = 0;
  bool _initializedChapter = false;

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  void _scrollToSentence(int sentenceGlobalIndex, BookChapter chapter) {
    final targetPara = chapter.paragraphs.where(
      (p) => p.sentences.any((s) => s.globalIndex == sentenceGlobalIndex),
    ).firstOrNull;
    if (targetPara == null) return;

    final key = _paragraphKeys[targetPara.index];
    final ctx = key?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(
        ctx,
        duration: const Duration(milliseconds: 420),
        curve: Curves.easeOutCubic,
        alignment: 0.32,
      );
    }
  }

  void _jumpToChapter(int chapterIndex) {
    setState(() {
      _viewingChapterIndex = chapterIndex;
      _paragraphKeys.clear();
    });
    if (_scrollController.hasClients) {
      _scrollController.jumpTo(0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cronistaProvider);
    final palette = context.palette;

    final book = state.books.where((b) => b.id == widget.bookId).firstOrNull;
    if (book == null || book.chapters.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Lector')),
        body: const Center(child: Text('Libro no disponible.')),
      );
    }

    final playback = state.playback;
    final isThisBookLoaded = playback.bookId == book.id;
    final activeSentenceIdx = isThisBookLoaded
        ? playback.currentSentenceIndex
        : book.currentSentenceIndex;

    if (!_initializedChapter) {
      _viewingChapterIndex =
          book.currentChapterIndex.clamp(0, book.chapters.length - 1);
      _initializedChapter = true;
    }

    // Auto-advance displayed chapter & scroll when following the narrator.
    if (isThisBookLoaded && playback.isPlaying && _followVoice) {
      if (playback.currentChapterIndex != _viewingChapterIndex &&
          playback.currentChapterIndex < book.chapters.length) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _jumpToChapter(playback.currentChapterIndex);
        });
      } else if (_lastAutoScrolledSentence != activeSentenceIdx) {
        _lastAutoScrolledSentence = activeSentenceIdx;
        final chapter = book.chapters[_viewingChapterIndex];
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _followVoice) {
            _scrollToSentence(activeSentenceIdx, chapter);
          }
        });
      }
    }

    final chapter =
        book.chapters[_viewingChapterIndex.clamp(0, book.chapters.length - 1)];
    final prefs = state.readerPrefs;

    final currentSentenceObj = book.allSentences
        .where((s) => s.globalIndex == activeSentenceIdx)
        .firstOrNull;
    final isBookmarked = currentSentenceObj != null &&
        book.bookmarks.any(
          (b) => b.sentenceGlobalIndex == currentSentenceObj.globalIndex,
        );

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        children: [
          // Main Editorial Reading Canvas
          NotificationListener<UserScrollNotification>(
            onNotification: (notification) {
              if (playback.isPlaying && _followVoice) {
                setState(() => _followVoice = false);
              }
              return false;
            },
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onTap: () => setState(() => _chromeVisible = !_chromeVisible),
              child: SafeArea(
                bottom: false,
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 740),
                    child: ListView.builder(
                      controller: _scrollController,
                      physics: const BouncingScrollPhysics(),
                      padding: EdgeInsets.fromLTRB(
                        prefs.horizontalPadding,
                        _chromeVisible ? 74 : 28,
                        prefs.horizontalPadding,
                        170,
                      ),
                      itemCount: chapter.paragraphs.length + 2,
                      itemBuilder: (context, idx) {
                        if (idx == 0) {
                          return _ChapterHeader(
                            book: book,
                            chapter: chapter,
                            totalChapters: book.chapters.length,
                          );
                        }
                        if (idx == chapter.paragraphs.length + 1) {
                          return _ChapterFooterNav(
                            hasPrev: _viewingChapterIndex > 0,
                            hasNext:
                                _viewingChapterIndex + 1 < book.chapters.length,
                            onPrev: () =>
                                _jumpToChapter(_viewingChapterIndex - 1),
                            onNext: () =>
                                _jumpToChapter(_viewingChapterIndex + 1),
                          );
                        }

                        final paragraph = chapter.paragraphs[idx - 1];
                        final key = _paragraphKeys.putIfAbsent(
                          paragraph.index,
                          GlobalKey.new,
                        );

                        return KeyedSubtree(
                          key: key,
                          child: _NarratableParagraphView(
                            paragraph: paragraph,
                            prefs: prefs,
                            activeSentenceIdx: activeSentenceIdx,
                            isPlaying: isThisBookLoaded && playback.isPlaying,
                            activeCharStart:
                                isThisBookLoaded ? playback.activeCharStart : -1,
                            activeCharEnd:
                                isThisBookLoaded ? playback.activeCharEnd : -1,
                            onSentenceTap: (sentence) {
                              setState(() => _followVoice = true);
                              ref
                                  .read(cronistaProvider.notifier)
                                  .engine
                                  .playFromSentence(sentence.globalIndex);
                            },
                          ),
                        );
                      },
                    ),
                  ),
                ),
              ),
            ),
          ),

          // Minimal Floating Top Bar
          AnimatedPositioned(
            duration: const Duration(milliseconds: 220),
            curve: Curves.easeOutCubic,
            top: _chromeVisible ? 0 : -110,
            left: 0,
            right: 0,
            child: Container(
              decoration: BoxDecoration(
                color: palette.canvas.withValues(alpha: 0.94),
                border: Border(bottom: BorderSide(color: palette.hairline)),
              ),
              child: SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  child: Row(
                    children: [
                      IconButton(
                        tooltip: 'Volver a la estantería',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(
                          Icons.arrow_back_rounded,
                          color: palette.ink,
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              book.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.newsreader(
                                fontSize: 16,
                                fontWeight: FontWeight.w600,
                                color: palette.ink,
                              ),
                            ),
                            Text(
                              '${chapter.title} · ${(book.progress * 100).round()}%',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: palette.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Guardar marcador',
                        onPressed: currentSentenceObj == null
                            ? null
                            : () => ref
                                .read(cronistaProvider.notifier)
                                .addBookmark(
                                  bookId: book.id,
                                  sentence: currentSentenceObj,
                                ),
                        icon: Icon(
                          isBookmarked
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_border_rounded,
                          color: isBookmarked ? palette.accent : palette.ink,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Índice y marcadores',
                        onPressed: () => _openTocSheet(book),
                        icon: Icon(
                          Icons.format_list_bulleted_rounded,
                          color: palette.ink,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Tipografía y tema',
                        onPressed: _openTypographySheet,
                        icon: Icon(
                          Icons.text_fields_rounded,
                          color: palette.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),

          // Error Banner if cloud/local provider needs attention
          if (isThisBookLoaded && playback.errorMessage != null)
            Positioned(
              left: 16,
              right: 16,
              top: _chromeVisible ? 98 : 44,
              child: SafeArea(
                child: Material(
                  color: Colors.red.shade900,
                  borderRadius: BorderRadius.circular(14),
                  elevation: 4,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline_rounded,
                          color: Colors.white,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            playback.errorMessage!,
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

          // "Volver al narrador" Pill when user browses freely during playback
          if (isThisBookLoaded && playback.isPlaying && !_followVoice)
            Positioned(
              bottom: 108,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton.icon(
                  onPressed: () {
                    setState(() => _followVoice = true);
                    if (playback.currentChapterIndex != _viewingChapterIndex) {
                      _jumpToChapter(playback.currentChapterIndex);
                    }
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) {
                        _scrollToSentence(
                          activeSentenceIdx,
                          book.chapters[_viewingChapterIndex],
                        );
                      }
                    });
                  },
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.ink,
                    foregroundColor: palette.canvas,
                    elevation: 6,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 10,
                    ),
                    shape: const StadiumBorder(),
                  ),
                  icon: const Icon(Icons.my_location_rounded, size: 17),
                  label: const Text(
                    'Volver al narrador',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
            ),

          // Floating Audiobook Capsule at Bottom
          AnimatedPositioned(
            duration: const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            left: 14,
            right: 14,
            bottom: (_chromeVisible || playback.isPlaying) ? 14 : -120,
            child: SafeArea(
              top: false,
              child: _AudiobookFloatingCapsule(
                book: book,
                playback: playback,
                onTogglePlay: () {
                  setState(() => _followVoice = true);
                  ref.read(cronistaProvider.notifier).engine.togglePlayPause();
                },
                onSkipBack: () => ref
                    .read(cronistaProvider.notifier)
                    .engine
                    .skipBySeconds(-15),
                onSkipForward: () => ref
                    .read(cronistaProvider.notifier)
                    .engine
                    .skipBySeconds(15),
                onExpand: () => _openAudiobookTheater(book),
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _openAudiobookTheater(Book book) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => AudiobookTheaterSheet(bookId: book.id),
    );
  }

  void _openTypographySheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const TypographySheet(),
    );
  }

  void _openTocSheet(Book book) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => TocBookmarksSheet(
        book: book,
        currentChapterIndex: _viewingChapterIndex,
        onSelectChapter: (chapterIdx) {
          Navigator.of(context).pop();
          _jumpToChapter(chapterIdx);
          ref.read(cronistaProvider.notifier).engine.jumpToChapter(chapterIdx);
        },
        onSelectBookmark: (bookmark) {
          Navigator.of(context).pop();
          _jumpToChapter(bookmark.chapterIndex);
          setState(() => _followVoice = true);
          ref
              .read(cronistaProvider.notifier)
              .engine
              .playFromSentence(bookmark.sentenceGlobalIndex);
        },
      ),
    );
  }
}

class _ChapterHeader extends StatelessWidget {
  const _ChapterHeader({
    required this.book,
    required this.chapter,
    required this.totalChapters,
  });

  final Book book;
  final BookChapter chapter;
  final int totalChapters;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final mins = chapter.estimatedDuration.inMinutes.clamp(1, 999);

    return Padding(
      padding: const EdgeInsets.only(bottom: 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(
                'SECCIÓN ${chapter.index + 1} DE $totalChapters',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 1.0,
                  color: palette.accent,
                ),
              ),
              const SizedBox(width: 10),
              Text(
                '·  ~$mins min en audio',
                style: TextStyle(fontSize: 11.5, color: palette.inkSubtle),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            chapter.title,
            style: GoogleFonts.newsreader(
              fontSize: 27,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 14),
          Container(
            width: 48,
            height: 2,
            decoration: BoxDecoration(
              color: palette.accent.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ],
      ),
    );
  }
}

class _NarratableParagraphView extends StatefulWidget {
  const _NarratableParagraphView({
    required this.paragraph,
    required this.prefs,
    required this.activeSentenceIdx,
    required this.isPlaying,
    required this.activeCharStart,
    required this.activeCharEnd,
    required this.onSentenceTap,
  });

  final BookParagraph paragraph;
  final ReaderPreferences prefs;
  final int activeSentenceIdx;
  final bool isPlaying;
  final int activeCharStart;
  final int activeCharEnd;
  final void Function(BookSentence sentence) onSentenceTap;

  @override
  State<_NarratableParagraphView> createState() =>
      _NarratableParagraphViewState();
}

class _NarratableParagraphViewState extends State<_NarratableParagraphView> {
  final List<TapGestureRecognizer> _recognizers = [];

  @override
  void dispose() {
    for (final r in _recognizers) {
      r.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    for (final r in _recognizers) {
      r.dispose();
    }
    _recognizers.clear();

    final palette = context.palette;
    final p = widget.paragraph;
    final prefs = widget.prefs;

    final baseStyle = CronistaTheme.readerProseStyle(
      family: prefs.fontFamily,
      fontSize: p.isHeading ? prefs.fontSize + 3.5 : prefs.fontSize,
      lineHeight: p.isHeading ? 1.32 : prefs.lineHeight,
      color: palette.ink,
      fontWeight: p.isHeading ? FontWeight.w600 : FontWeight.w400,
      fontStyle: p.isQuote ? FontStyle.italic : FontStyle.normal,
    );

    final spans = <InlineSpan>[];

    for (var i = 0; i < p.sentences.length; i++) {
      final sentence = p.sentences[i];
      final isActive = sentence.globalIndex == widget.activeSentenceIdx;
      final recognizer = TapGestureRecognizer()
        ..onTap = () => widget.onSentenceTap(sentence);
      _recognizers.add(recognizer);

      if (isActive &&
          prefs.highlightWordLevel &&
          widget.activeCharStart >= 0 &&
          widget.activeCharEnd > widget.activeCharStart &&
          widget.activeCharEnd <= sentence.text.length) {
        final sStart = widget.activeCharStart.clamp(0, sentence.text.length);
        final sEnd = widget.activeCharEnd.clamp(sStart, sentence.text.length);

        final before = sentence.text.substring(0, sStart);
        final activeWord = sentence.text.substring(sStart, sEnd);
        final after = sentence.text.substring(sEnd);

        if (before.isNotEmpty) {
          spans.add(
            TextSpan(
              text: before,
              style: baseStyle.copyWith(
                backgroundColor: palette.sentenceHighlight,
              ),
              recognizer: recognizer,
            ),
          );
        }
        spans.add(
          TextSpan(
            text: activeWord,
            style: baseStyle.copyWith(
              backgroundColor: palette.wordHighlight,
              color: palette.wordHighlightText,
              fontWeight: FontWeight.w600,
            ),
            recognizer: recognizer,
          ),
        );
        if (after.isNotEmpty) {
          spans.add(
            TextSpan(
              text: after,
              style: baseStyle.copyWith(
                backgroundColor: palette.sentenceHighlight,
              ),
              recognizer: recognizer,
            ),
          );
        }
      } else {
        spans.add(
          TextSpan(
            text: sentence.text,
            style: isActive
                ? baseStyle.copyWith(
                    backgroundColor: palette.sentenceHighlight,
                  )
                : baseStyle,
            recognizer: recognizer,
          ),
        );
      }

      if (i + 1 < p.sentences.length) {
        spans.add(const TextSpan(text: ' '));
      }
    }

    Widget textWidget = RichText(
      textAlign: prefs.justifyText && !p.isHeading
          ? TextAlign.justify
          : TextAlign.start,
      text: TextSpan(children: spans),
    );

    if (p.isQuote) {
      textWidget = Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.fromLTRB(16, 8, 12, 8),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(color: palette.accent, width: 3),
          ),
          color: palette.surface.withValues(alpha: 0.45),
          borderRadius: const BorderRadius.horizontal(
            right: Radius.circular(10),
          ),
        ),
        child: textWidget,
      );
    }

    return Padding(
      padding: EdgeInsets.only(bottom: p.isHeading ? 14 : 18),
      child: textWidget,
    );
  }
}

class _ChapterFooterNav extends StatelessWidget {
  const _ChapterFooterNav({
    required this.hasPrev,
    required this.hasNext,
    required this.onPrev,
    required this.onNext,
  });

  final bool hasPrev;
  final bool hasNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(top: 16, bottom: 28),
      child: Row(
        children: [
          if (hasPrev)
            OutlinedButton.icon(
              onPressed: onPrev,
              style: OutlinedButton.styleFrom(
                foregroundColor: palette.ink,
                side: BorderSide(color: palette.hairline),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.chevron_left_rounded),
              label: const Text('Anterior'),
            ),
          const Spacer(),
          if (hasNext)
            FilledButton.icon(
              onPressed: onNext,
              style: FilledButton.styleFrom(
                backgroundColor: palette.ink,
                foregroundColor: palette.canvas,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              icon: const Icon(Icons.chevron_right_rounded),
              label: const Text('Siguiente capítulo'),
            ),
        ],
      ),
    );
  }
}

class _AudiobookFloatingCapsule extends StatelessWidget {
  const _AudiobookFloatingCapsule({
    required this.book,
    required this.playback,
    required this.onTogglePlay,
    required this.onSkipBack,
    required this.onSkipForward,
    required this.onExpand,
  });

  final Book book;
  final AudiobookPlaybackState playback;
  final VoidCallback onTogglePlay;
  final VoidCallback onSkipBack;
  final VoidCallback onSkipForward;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final isPlaying = playback.bookId == book.id && playback.isPlaying;
    final isBuffering = playback.bookId == book.id && playback.isBuffering;

    return Material(
      color: palette.surfaceElevated,
      elevation: 10,
      shadowColor: Colors.black.withValues(alpha: 0.22),
      borderRadius: BorderRadius.circular(24),
      child: InkWell(
        onTap: onExpand,
        borderRadius: BorderRadius.circular(24),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(24),
            border: Border.all(color: palette.hairline),
          ),
          child: Row(
            children: [
              // Play/Pause primary pill button
              InkWell(
                onTap: onTogglePlay,
                borderRadius: BorderRadius.circular(18),
                child: Container(
                  width: 46,
                  height: 46,
                  decoration: BoxDecoration(
                    color: palette.accent,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Center(
                    child: isBuffering
                        ? const SizedBox(
                            width: 20,
                            height: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.4,
                              color: Colors.white,
                            ),
                          )
                        : Icon(
                            isPlaying
                                ? Icons.pause_rounded
                                : Icons.play_arrow_rounded,
                            size: 28,
                            color: palette.brightness == Brightness.dark
                                ? const Color(0xFF14110E)
                                : Colors.white,
                          ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.graphic_eq_rounded,
                          size: 14,
                          color: isPlaying ? palette.accent : palette.inkSubtle,
                        ),
                        const SizedBox(width: 5),
                        Expanded(
                          child: Text(
                            isBuffering
                                ? 'Generando narración...'
                                : playback.activeProviderLabel,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      playback.sleepTimerMode != SleepTimerMode.off
                          ? 'Temporizador: ${playback.sleepTimerMode.label}'
                          : 'Toca cualquier frase para narrar · ${playback.speed.toStringAsFixed(2)}x',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: palette.inkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Retroceder 15s',
                onPressed: onSkipBack,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.replay_10_rounded, color: palette.ink, size: 22),
              ),
              IconButton(
                tooltip: 'Avanzar 15s',
                onPressed: onSkipForward,
                visualDensity: VisualDensity.compact,
                icon: Icon(Icons.forward_10_rounded, color: palette.ink, size: 22),
              ),
              IconButton(
                tooltip: 'Abrir reproductor completo',
                onPressed: onExpand,
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.keyboard_arrow_up_rounded,
                  color: palette.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
