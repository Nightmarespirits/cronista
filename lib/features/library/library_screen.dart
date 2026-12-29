import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/documents/document_importer.dart';
import '../../core/models/book.dart';
import '../../core/theme/cronista_theme.dart';
import '../../state/cronista_providers.dart';
import '../reader/reader_screen.dart';
import 'book_cover_widget.dart';

/// Next-generation editorial bookshelf focused on instant listening & reading.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  String _selectedFilter = 'all'; // all, epub, pdf, es, en

  Future<void> _handleImportFile() async {
    try {
      final picked = await FilePicker.pickFile(
        type: FileType.custom,
        allowedExtensions: DocumentImporter.supportedExtensions,
      );
      if (picked == null) return;

      final bytes = await picked.readAsBytes();
      if (bytes.isEmpty) {
        if (mounted) {
          _showSnack('El archivo seleccionado está vacío.');
        }
        return;
      }

      final book = await ref
          .read(cronistaProvider.notifier)
          .importDocumentBytes(bytes: bytes, fileName: picked.name);

      if (!mounted) return;
      _showSnack(
        'Importado "${book.title}" (${book.chapters.length} cap., ${book.format.badge})',
      );
      await _openReader(book, autoPlay: false);
    } catch (e) {
      if (mounted) {
        _showSnack('Error al importar: $e', isError: true);
      }
    }
  }

  Future<void> _openReader(Book book, {required bool autoPlay}) async {
    final notifier = ref.read(cronistaProvider.notifier);
    await notifier.openBook(book.id);
    if (autoPlay) {
      await notifier.engine.playFromSentence(book.currentSentenceIndex);
    }
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReaderScreen(bookId: book.id),
      ),
    );
  }

  void _cycleTheme() {
    final current = ref.read(cronistaProvider).readerPrefs;
    final modes = CronistaThemeMode.values;
    final next = modes[(modes.indexOf(current.themeMode) + 1) % modes.length];
    ref
        .read(cronistaProvider.notifier)
        .updateReaderPreferences(current.copyWith(themeMode: next));
  }

  void _showSnack(String message, {bool isError = false}) {
    final palette = context.palette;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message),
        behavior: SnackBarBehavior.floating,
        backgroundColor: isError ? Colors.red.shade800 : palette.ink,
      ),
    );
  }

  List<Book> _filteredBooks(List<Book> books) {
    return switch (_selectedFilter) {
      'epub' => books.where((b) => b.format == BookFormat.epub).toList(),
      'pdf' => books.where((b) => b.format == BookFormat.pdf).toList(),
      'es' => books.where((b) => b.language.startsWith('es')).toList(),
      'en' => books.where((b) => b.language.startsWith('en')).toList(),
      _ => books,
    };
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cronistaProvider);
    final palette = context.palette;
    final heroBook = state.activeBook;
    final books = _filteredBooks(state.books);

    return Scaffold(
      backgroundColor: palette.canvas,
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          physics: const BouncingScrollPhysics(),
          slivers: [
            // Editorial Masthead
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 18, 18, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Cronista',
                            style: GoogleFonts.newsreader(
                              fontSize: 32,
                              fontWeight: FontWeight.w600,
                              letterSpacing: -0.6,
                              color: palette.ink,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            'Lectura viva y narración audiolibro',
                            style: TextStyle(
                              fontSize: 13,
                              color: palette.inkMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Cambiar tema (${state.readerPrefs.themeMode.labelEs})',
                      onPressed: _cycleTheme,
                      style: IconButton.styleFrom(
                        backgroundColor: palette.surface,
                        foregroundColor: palette.ink,
                      ),
                      icon: Icon(
                        palette.brightness == Brightness.dark
                            ? Icons.light_mode_outlined
                            : Icons.dark_mode_outlined,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilledButton.icon(
                      onPressed: state.isImporting ? null : _handleImportFile,
                      style: FilledButton.styleFrom(
                        backgroundColor: palette.accent,
                        foregroundColor: palette.brightness == Brightness.dark
                            ? const Color(0xFF14110E)
                            : Colors.white,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                        ),
                      ),
                      icon: state.isImporting
                          ? const SizedBox(
                              width: 16,
                              height: 16,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.add_rounded, size: 19),
                      label: const Text(
                        'Importar',
                        style: TextStyle(fontWeight: FontWeight.w600),
                      ),
                    ),
                  ],
                ),
              ),
            ),

            if (state.importStatus != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: palette.accentSoft,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: palette.accent,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            state.importStatus!,
                            style: TextStyle(
                              fontSize: 13,
                              fontWeight: FontWeight.w500,
                              color: palette.ink,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),

            // Hero "Continúa escuchando" Card
            if (heroBook != null)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 14, 20, 10),
                  child: _ContinueListeningHero(
                    book: heroBook,
                    isPlayingThisBook: state.playback.isPlaying &&
                        state.playback.bookId == heroBook.id,
                    providerLabel: state.playback.activeProviderLabel,
                    onRead: () => _openReader(heroBook, autoPlay: false),
                    onListen: () => _openReader(heroBook, autoPlay: true),
                  ),
                ),
              ),

            // Filter Pills & Shelf Header
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Text(
                          'Tu Estantería',
                          style: GoogleFonts.newsreader(
                            fontSize: 21,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${books.length} ${books.length == 1 ? 'obra' : 'obras'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: palette.inkSubtle,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _FilterChip(
                            label: 'Todos',
                            selected: _selectedFilter == 'all',
                            onTap: () => setState(() => _selectedFilter = 'all'),
                          ),
                          _FilterChip(
                            label: 'EPUB',
                            selected: _selectedFilter == 'epub',
                            onTap: () => setState(() => _selectedFilter = 'epub'),
                          ),
                          _FilterChip(
                            label: 'PDF',
                            selected: _selectedFilter == 'pdf',
                            onTap: () => setState(() => _selectedFilter = 'pdf'),
                          ),
                          _FilterChip(
                            label: 'Español',
                            selected: _selectedFilter == 'es',
                            onTap: () => setState(() => _selectedFilter = 'es'),
                          ),
                          _FilterChip(
                            label: 'English',
                            selected: _selectedFilter == 'en',
                            onTap: () => setState(() => _selectedFilter = 'en'),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            // Book Shelf Grid
            if (books.isEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(36),
                  child: Center(
                    child: Column(
                      children: [
                        Icon(
                          Icons.auto_stories_outlined,
                          size: 46,
                          color: palette.inkSubtle,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Sin libros en este filtro',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w600,
                            color: palette.ink,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Importa archivos EPUB, PDF, DOCX, Markdown o TXT para narrarlos al instante.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 13,
                            color: palette.inkMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              )
            else
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 6, 20, 140),
                sliver: SliverLayoutBuilder(
                  builder: (context, constraints) {
                    final crossAxisCount =
                        constraints.crossAxisExtent >= 760
                            ? 4
                            : (constraints.crossAxisExtent >= 500 ? 3 : 2);
                    return SliverGrid(
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: crossAxisCount,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: 16,
                        childAspectRatio: 0.56,
                      ),
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final book = books[index];
                          return _BookGridTile(
                            book: book,
                            onTap: () => _openReader(book, autoPlay: false),
                            onPlay: () => _openReader(book, autoPlay: true),
                            onDelete: () => _confirmDelete(book),
                          );
                        },
                        childCount: books.length,
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmDelete(Book book) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Quitar de la estantería'),
        content: Text('¿Deseas eliminar "${book.title}" de tu biblioteca local?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await ref.read(cronistaProvider.notifier).deleteBook(book.id);
    }
  }
}

class _ContinueListeningHero extends StatelessWidget {
  const _ContinueListeningHero({
    required this.book,
    required this.isPlayingThisBook,
    required this.providerLabel,
    required this.onRead,
    required this.onListen,
  });

  final Book book;
  final bool isPlayingThisBook;
  final String providerLabel;
  final VoidCallback onRead;
  final VoidCallback onListen;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final chapterTitle = book.chapters.isNotEmpty
        ? book.chapters[book.currentChapterIndex.clamp(0, book.chapters.length - 1)]
            .title
        : '';
    final minsLeft = book.remainingDuration.inMinutes.clamp(1, 9999);
    final pct = (book.progress * 100).round();

    return InkWell(
      onTap: onRead,
      borderRadius: BorderRadius.circular(24),
      child: Ink(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(
          color: palette.surfaceElevated,
          borderRadius: BorderRadius.circular(24),
          border: Border.all(color: palette.hairline),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.05),
              blurRadius: 20,
              offset: const Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            BookCoverWidget(
              book: book,
              width: 96,
              height: 142,
              borderRadius: 14,
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.headphones_rounded,
                        size: 14,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 5),
                      Expanded(
                        child: Text(
                          isPlayingThisBook
                              ? 'NARRANDO AHORA'
                              : 'CONTINÚA ESCUCHANDO',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: palette.accent,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    book.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.newsreader(
                      fontSize: 19,
                      height: 1.18,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    chapterTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: palette.inkMuted,
                    ),
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: book.progress.clamp(0.02, 1.0),
                      minHeight: 4,
                      backgroundColor: palette.surface,
                      color: palette.accent,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Text(
                        '$pct% · ~$minsLeft min restantes',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10.5,
                          color: palette.inkSubtle,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      FilledButton.icon(
                        onPressed: onListen,
                        style: FilledButton.styleFrom(
                          backgroundColor: palette.ink,
                          foregroundColor: palette.canvas,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 8,
                          ),
                          visualDensity: VisualDensity.compact,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        icon: Icon(
                          isPlayingThisBook
                              ? Icons.graphic_eq_rounded
                              : Icons.play_arrow_rounded,
                          size: 18,
                        ),
                        label: Text(
                          isPlayingThisBook ? 'Abrir' : 'Escuchar',
                          style: const TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          providerLabel,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            color: palette.inkSubtle,
                          ),
                        ),
                      ),
                    ],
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

class _BookGridTile extends StatelessWidget {
  const _BookGridTile({
    required this.book,
    required this.onTap,
    required this.onPlay,
    required this.onDelete,
  });

  final Book book;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final pct = (book.progress * 100).round();

    return InkWell(
      onTap: onTap,
      onLongPress: onDelete,
      borderRadius: BorderRadius.circular(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              children: [
                LayoutBuilder(
                  builder: (_, constraints) => BookCoverWidget(
                    book: book,
                    width: constraints.maxWidth,
                    height: constraints.maxHeight,
                    borderRadius: 16,
                  ),
                ),
                Positioned(
                  top: 8,
                  left: 8,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 7,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.66),
                      borderRadius: BorderRadius.circular(7),
                    ),
                    child: Text(
                      '${book.format.badge} · ${book.language.toUpperCase()}',
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w600,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
                Positioned(
                  right: 8,
                  bottom: 8,
                  child: Material(
                    color: palette.surfaceElevated.withValues(alpha: 0.94),
                    shape: const CircleBorder(),
                    elevation: 2,
                    child: InkWell(
                      customBorder: const CircleBorder(),
                      onTap: onPlay,
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Icon(
                          Icons.play_arrow_rounded,
                          size: 18,
                          color: palette.accent,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            book.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.newsreader(
              fontSize: 15.5,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: palette.ink,
            ),
          ),
          const SizedBox(height: 3),
          Row(
            children: [
              Expanded(
                child: Text(
                  book.author,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    color: palette.inkMuted,
                  ),
                ),
              ),
              Text(
                '$pct%',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10.5,
                  color: palette.inkSubtle,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(20),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? palette.ink : palette.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? palette.ink : palette.hairline,
            ),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? palette.canvas : palette.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}
