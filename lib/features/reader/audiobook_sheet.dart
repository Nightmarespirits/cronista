import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/cronista_theme.dart';
import '../../core/tts/audiobook_engine.dart';
import '../../state/cronista_providers.dart';
import '../library/book_cover_widget.dart';
import '../voice_studio/voice_studio_screen.dart';

/// Expandable Audiobook Theater Sheet with cover art, scrubber, fine speed
/// control, Sleep Timer (incl. End of Chapter), and offline WAV export.
class AudiobookTheaterSheet extends ConsumerStatefulWidget {
  const AudiobookTheaterSheet({super.key, required this.bookId});

  final String bookId;

  @override
  ConsumerState<AudiobookTheaterSheet> createState() =>
      _AudiobookTheaterSheetState();
}

class _AudiobookTheaterSheetState extends ConsumerState<AudiobookTheaterSheet> {
  bool _isExporting = false;

  Future<void> _exportChapter(int chapterIndex) async {
    setState(() => _isExporting = true);
    try {
      final path = await ref
          .read(cronistaProvider.notifier)
          .engine
          .exportChapterToWav(chapterIndex);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('Audiolibro exportado en: $path'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(e.toString()),
          behavior: SnackBarBehavior.floating,
          backgroundColor: Colors.red.shade800,
        ),
      );
    } finally {
      if (mounted) setState(() => _isExporting = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cronistaProvider);
    final palette = context.palette;
    final book = state.books.where((b) => b.id == widget.bookId).firstOrNull;
    if (book == null) return const SizedBox.shrink();

    final playback = state.playback;
    final engine = ref.read(cronistaProvider.notifier).engine;
    final totalSentences = book.totalSentences.clamp(1, 999999);
    final currentIdx = playback.currentSentenceIndex.clamp(0, totalSentences - 1);
    final chapter = book.chapters[
        playback.currentChapterIndex.clamp(0, book.chapters.length - 1)];

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              // Drag handle
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              const SizedBox(height: 20),

              // Cover + Book Title
              Row(
                children: [
                  BookCoverWidget(
                    book: book,
                    width: 68,
                    height: 98,
                    borderRadius: 12,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          book.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.newsreader(
                            fontSize: 20,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          chapter.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.inkMuted,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            _InfoPill(
                              icon: Icons.graphic_eq_rounded,
                              label: playback.activeProviderLabel,
                            ),
                            if (playback.usedCache)
                              const _InfoPill(
                                icon: Icons.bolt_rounded,
                                label: 'Desde caché',
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // Sentence Progress Scrubber
              Slider(
                value: currentIdx.toDouble(),
                min: 0,
                max: (totalSentences - 1).toDouble().clamp(1, 999999),
                onChanged: (val) => engine.playFromSentence(val.round()),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Oración ${currentIdx + 1} / $totalSentences',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        color: palette.inkSubtle,
                      ),
                    ),
                    Text(
                      '${((currentIdx / totalSentences) * 100).round()}%',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 11,
                        color: palette.inkSubtle,
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),

              // Primary Audiobook Transport Controls
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  IconButton(
                    tooltip: 'Oración anterior',
                    onPressed: engine.previousSentence,
                    icon: Icon(
                      Icons.skip_previous_rounded,
                      size: 30,
                      color: palette.ink,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Retroceder 15s',
                    onPressed: () => engine.skipBySeconds(-15),
                    icon: Icon(
                      Icons.replay_10_rounded,
                      size: 30,
                      color: palette.ink,
                    ),
                  ),
                  FilledButton(
                    onPressed: engine.togglePlayPause,
                    style: FilledButton.styleFrom(
                      backgroundColor: palette.accent,
                      foregroundColor: palette.brightness == Brightness.dark
                          ? const Color(0xFF14110E)
                          : Colors.white,
                      shape: const CircleBorder(),
                      padding: const EdgeInsets.all(18),
                    ),
                    child: Icon(
                      playback.isPlaying
                          ? Icons.pause_rounded
                          : Icons.play_arrow_rounded,
                      size: 34,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Avanzar 15s',
                    onPressed: () => engine.skipBySeconds(15),
                    icon: Icon(
                      Icons.forward_10_rounded,
                      size: 30,
                      color: palette.ink,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Oración siguiente',
                    onPressed: engine.nextSentence,
                    icon: Icon(
                      Icons.skip_next_rounded,
                      size: 30,
                      color: palette.ink,
                    ),
                  ),
                ],
              ),

              const SizedBox(height: 22),

              // Fine Speed Slider
              Row(
                children: [
                  Text(
                    'Velocidad',
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      '${playback.speed.toStringAsFixed(2)}x',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: palette.accent,
                      ),
                    ),
                  ),
                ],
              ),
              Slider(
                value: playback.speed.clamp(0.75, 2.5),
                min: 0.75,
                max: 2.5,
                divisions: 35,
                onChanged: (val) async {
                  await engine.setSpeed(val);
                  await ref.read(cronistaProvider.notifier).updateTtsConfig(
                        state.ttsConfig.copyWith(speechRate: val),
                      );
                },
              ),

              const SizedBox(height: 12),

              // Sleep Timer Selector
              Align(
                alignment: Alignment.centerLeft,
                child: Row(
                  children: [
                    Icon(
                      Icons.bedtime_outlined,
                      size: 16,
                      color: palette.inkMuted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      'Temporizador de sueño',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w600,
                        color: palette.ink,
                      ),
                    ),
                    const Spacer(),
                    if (playback.sleepSecondsRemaining != null)
                      Text(
                        _formatTimer(playback.sleepSecondsRemaining!),
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12,
                          color: palette.accent,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: SleepTimerMode.values.map((mode) {
                  final active = playback.sleepTimerMode == mode;
                  return ChoiceChip(
                    label: Text(mode.label),
                    selected: active,
                    selectedColor: palette.accentSoft,
                    onSelected: (_) => engine.setSleepTimer(mode),
                  );
                }).toList(),
              ),

              const SizedBox(height: 20),

              // Quick Actions: Switch Voice Engine / Export WAV Chapter
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.of(context).pop();
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const VoiceStudioScreen(
                              showBackButton: true,
                            ),
                          ),
                        );
                      },
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.ink,
                        side: BorderSide(color: palette.hairline),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: const Icon(Icons.tune_rounded, size: 18),
                      label: const Text('Cambiar voz / API'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _isExporting
                          ? null
                          : () => _exportChapter(chapter.index),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: palette.accent,
                        side: BorderSide(color: palette.accent.withValues(alpha: 0.4)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: _isExporting
                          ? const SizedBox(
                              width: 15,
                              height: 15,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Exportar .WAV'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _formatTimer(int seconds) {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }
}

class _InfoPill extends StatelessWidget {
  const _InfoPill({required this.icon, required this.label});

  final IconData icon;
  final String label;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: palette.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 13, color: palette.accent),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: palette.inkMuted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
