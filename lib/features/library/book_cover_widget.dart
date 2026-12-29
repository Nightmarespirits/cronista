import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/book.dart';
import '../../core/theme/cronista_theme.dart';

/// Displays a tactile book cover from asset artwork, embedded EPUB base64 cover,
/// or a crafted typographic editorial fallback cover.
class BookCoverWidget extends StatelessWidget {
  const BookCoverWidget({
    super.key,
    required this.book,
    this.width = 110,
    this.height = 162,
    this.borderRadius = 14,
  });

  final Book book;
  final double width;
  final double height;
  final double borderRadius;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;

    Widget content;
    if (book.coverAssetPath != null && book.coverAssetPath!.isNotEmpty) {
      content = Image.asset(
        book.coverAssetPath!,
        fit: BoxFit.cover,
        width: width,
        height: height,
        errorBuilder: (_, _, _) => _TypographicCover(book: book),
      );
    } else if (book.coverBase64 != null && book.coverBase64!.isNotEmpty) {
      try {
        final bytes = base64Decode(book.coverBase64!);
        content = Image.memory(
          bytes,
          fit: BoxFit.cover,
          width: width,
          height: height,
          errorBuilder: (_, _, _) => _TypographicCover(book: book),
        );
      } catch (_) {
        content = _TypographicCover(book: book);
      }
    } else {
      content = _TypographicCover(book: book);
    }

    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(borderRadius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.14),
            blurRadius: 14,
            offset: const Offset(0, 6),
          ),
        ],
        border: Border.all(color: palette.hairline, width: 0.8),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(borderRadius),
        child: Stack(
          fit: StackFit.expand,
          children: [
            content,
            // Subtle book spine crease along the left edge
            Positioned(
              left: 0,
              top: 0,
              bottom: 0,
              width: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    colors: [
                      Colors.black.withValues(alpha: 0.18),
                      Colors.white.withValues(alpha: 0.10),
                      Colors.transparent,
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TypographicCover extends StatelessWidget {
  const _TypographicCover({required this.book});

  final Book book;

  static const _editorialSwatches = <(Color, Color)>[
    (Color(0xFF1F3A52), Color(0xFFF3E7D3)),
    (Color(0xFF3E2C23), Color(0xFFF2E2C9)),
    (Color(0xFF233D36), Color(0xFFEBE4D3)),
    (Color(0xFF4A2525), Color(0xFFF5E6D3)),
    (Color(0xFF2C333B), Color(0xFFEAE3D5)),
  ];

  @override
  Widget build(BuildContext context) {
    final hash = book.title.codeUnits.fold<int>(0, (a, b) => a + b);
    final (bg, fg) = _editorialSwatches[hash % _editorialSwatches.length];

    return Container(
      color: bg,
      padding: const EdgeInsets.fromLTRB(14, 14, 12, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              border: Border.all(color: fg.withValues(alpha: 0.45), width: 0.8),
              borderRadius: BorderRadius.circular(4),
            ),
            child: Text(
              '${book.format.badge} · ${book.language.toUpperCase()}',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 9,
                fontWeight: FontWeight.w600,
                color: fg.withValues(alpha: 0.9),
              ),
            ),
          ),
          const Spacer(),
          Text(
            book.title,
            maxLines: 4,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.newsreader(
              fontSize: 15,
              height: 1.2,
              fontWeight: FontWeight.w600,
              color: fg,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            book.author,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.plusJakartaSans(
              fontSize: 10,
              color: fg.withValues(alpha: 0.72),
            ),
          ),
        ],
      ),
    );
  }
}
