import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/book.dart';
import '../../core/theme/cronista_theme.dart';

/// Chapters Table of Contents & Bookmarks navigation sheet.
class TocBookmarksSheet extends StatefulWidget {
  const TocBookmarksSheet({
    super.key,
    required this.book,
    required this.currentChapterIndex,
    required this.onSelectChapter,
    required this.onSelectBookmark,
  });

  final Book book;
  final int currentChapterIndex;
  final void Function(int chapterIndex) onSelectChapter;
  final void Function(BookBookmark bookmark) onSelectBookmark;

  @override
  State<TocBookmarksSheet> createState() => _TocBookmarksSheetState();
}

class _TocBookmarksSheetState extends State<TocBookmarksSheet>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 2, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    return SafeArea(
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.68,
        child: Column(
          children: [
            const SizedBox(height: 12),
            Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: palette.hairline,
                borderRadius: BorderRadius.circular(2),
              ),
            ),
            const SizedBox(height: 12),
            TabBar(
              controller: _tabController,
              labelColor: palette.accent,
              unselectedLabelColor: palette.inkMuted,
              indicatorColor: palette.accent,
              tabs: [
                Tab(text: 'Capítulos (${widget.book.chapters.length})'),
                Tab(text: 'Marcadores (${widget.book.bookmarks.length})'),
              ],
            ),
            Expanded(
              child: TabBarView(
                controller: _tabController,
                children: [
                  // Chapters List
                  ListView.separated(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 12,
                    ),
                    itemCount: widget.book.chapters.length,
                    separatorBuilder: (_, _) =>
                        Divider(color: palette.hairline, height: 1),
                    itemBuilder: (_, idx) {
                      final ch = widget.book.chapters[idx];
                      final isCurrent = idx == widget.currentChapterIndex;
                      final mins = ch.estimatedDuration.inMinutes.clamp(1, 999);

                      return ListTile(
                        onTap: () => widget.onSelectChapter(idx),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        leading: CircleAvatar(
                          radius: 16,
                          backgroundColor: isCurrent
                              ? palette.accent
                              : palette.surface,
                          child: Text(
                            '${idx + 1}',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: isCurrent
                                  ? Colors.white
                                  : palette.inkMuted,
                            ),
                          ),
                        ),
                        title: Text(
                          ch.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 14.5,
                            fontWeight:
                                isCurrent ? FontWeight.w700 : FontWeight.w500,
                            color: isCurrent ? palette.accent : palette.ink,
                          ),
                        ),
                        trailing: Text(
                          '~$mins min',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            color: palette.inkSubtle,
                          ),
                        ),
                      );
                    },
                  ),

                  // Bookmarks List
                  widget.book.bookmarks.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(28),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.bookmark_border_rounded,
                                  size: 40,
                                  color: palette.inkSubtle,
                                ),
                                const SizedBox(height: 10),
                                Text(
                                  'Aún no tienes marcadores en este libro.',
                                  style: TextStyle(color: palette.inkMuted),
                                ),
                              ],
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 12,
                          ),
                          itemCount: widget.book.bookmarks.length,
                          separatorBuilder: (_, _) =>
                              Divider(color: palette.hairline, height: 1),
                          itemBuilder: (_, idx) {
                            final bm = widget.book.bookmarks[idx];
                            return ListTile(
                              onTap: () => widget.onSelectBookmark(bm),
                              leading: Icon(
                                Icons.bookmark_rounded,
                                color: palette.accent,
                              ),
                              title: Text(
                                bm.excerpt,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  color: palette.ink,
                                ),
                              ),
                              subtitle: Text(
                                'Capítulo ${bm.chapterIndex + 1}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: palette.inkSubtle,
                                ),
                              ),
                            );
                          },
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
