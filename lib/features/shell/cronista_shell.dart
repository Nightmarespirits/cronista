import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/cronista_theme.dart';
import '../../state/cronista_providers.dart';
import '../library/book_cover_widget.dart';
import '../library/library_screen.dart';
import '../reader/reader_screen.dart';
import '../voice_studio/voice_studio_screen.dart';

/// Adaptive root shell featuring minimalist navigation + a persistent
/// floating Mini Audiobook Capsule whenever a book is active.
class CronistaShell extends ConsumerStatefulWidget {
  const CronistaShell({super.key});

  @override
  ConsumerState<CronistaShell> createState() => _CronistaShellState();
}

class _CronistaShellState extends ConsumerState<CronistaShell> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cronistaProvider);
    final palette = context.palette;
    final activeBook = state.activeBook;

    return Scaffold(
      backgroundColor: palette.canvas,
      body: Stack(
        children: [
          IndexedStack(
            index: _tabIndex,
            children: const [
              LibraryScreen(),
              VoiceStudioScreen(),
            ],
          ),

          // Persistent floating Mini Audiobook Bar above navigation bar
          if (activeBook != null && state.playback.isPlaying)
            Positioned(
              left: 14,
              right: 14,
              bottom: 12,
              child: SafeArea(
                top: false,
                child: Material(
                  color: palette.surfaceElevated,
                  elevation: 8,
                  shadowColor: Colors.black.withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(20),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(20),
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => ReaderScreen(bookId: activeBook.id),
                        ),
                      );
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        border: Border.all(color: palette.hairline),
                      ),
                      child: Row(
                        children: [
                          BookCoverWidget(
                            book: activeBook,
                            width: 36,
                            height: 48,
                            borderRadius: 8,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  activeBook.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 13.5,
                                    fontWeight: FontWeight.w600,
                                    color: palette.ink,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  state.playback.isBuffering
                                      ? 'Sintetizando voz...'
                                      : state.playback.activeProviderLabel,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 11.5,
                                    color: palette.accent,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            onPressed: () => ref
                                .read(cronistaProvider.notifier)
                                .engine
                                .togglePlayPause(),
                            icon: Icon(
                              state.playback.isPlaying
                                  ? Icons.pause_circle_filled_rounded
                                  : Icons.play_circle_filled_rounded,
                              size: 34,
                              color: palette.accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: Container(
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          border: Border(top: BorderSide(color: palette.hairline)),
        ),
        child: NavigationBar(
          height: 68,
          backgroundColor: palette.surfaceElevated,
          indicatorColor: palette.accentSoft,
          selectedIndex: _tabIndex,
          onDestinationSelected: (idx) => setState(() => _tabIndex = idx),
          destinations: [
            NavigationDestination(
              icon: Icon(Icons.auto_stories_outlined, color: palette.inkMuted),
              selectedIcon: Icon(Icons.auto_stories_rounded, color: palette.accent),
              label: 'Estantería',
            ),
            NavigationDestination(
              icon: Icon(Icons.graphic_eq_outlined, color: palette.inkMuted),
              selectedIcon: Icon(Icons.graphic_eq_rounded, color: palette.accent),
              label: 'Estudio de Voz',
            ),
          ],
        ),
      ),
    );
  }
}
