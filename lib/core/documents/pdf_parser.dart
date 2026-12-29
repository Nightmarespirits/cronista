import 'dart:typed_data';

import 'package:pdfrx/pdfrx.dart';

import '../models/book.dart';
import 'pdf_cleaner.dart';
import 'sentence_splitter.dart';

/// Extracts clean, audiobook-ready chapters from PDF files using open-source
/// PDFium (`pdfrx`) piped through [PdfAudiobookCleaner].
class PdfParser {
  static bool _initialized = false;

  static Future<Book> parse({
    required String id,
    required Uint8List bytes,
    required String fallbackTitle,
    void Function(int currentPage, int totalPages)? onProgress,
  }) async {
    if (!_initialized) {
      await pdfrxFlutterInitialize();
      _initialized = true;
    }

    final document = await PdfDocument.openData(
      bytes,
      sourceName: '$id.pdf',
    );

    try {
      final totalPages = document.pages.length;
      final extractedPages = <PdfExtractedPage>[];

      for (var i = 0; i < totalPages; i++) {
        final page = document.pages[i];
        final pageText = await page.loadText();
        final fullText = pageText?.fullText ?? '';
        if (fullText.trim().isNotEmpty) {
          extractedPages.add(
            PdfExtractedPage(
              pageNumber: page.pageNumber,
              rawText: fullText,
            ),
          );
        }
        onProgress?.call(i + 1, totalPages);
      }

      if (extractedPages.isEmpty) {
        throw const FormatException(
          'Este PDF no contiene capa de texto seleccionable (parece escaneado). '
          'En una próxima fase se integrará OCR offline para PDFs de imagen.',
        );
      }

      final rawChapters = PdfAudiobookCleaner.cleanToChapters(
        extractedPages,
        fallbackTitle: fallbackTitle,
      );
      final chapters = SentenceSplitter.buildCanonicalChapters(rawChapters);
      if (chapters.isEmpty) {
        throw const FormatException(
          'No se encontró texto narrable tras limpiar el documento PDF.',
        );
      }

      final sampleText =
          chapters.first.paragraphs.take(8).map((p) => p.text).join(' ');

      return Book(
        id: id,
        title: fallbackTitle,
        author: 'Documento PDF ($totalPages págs.)',
        format: BookFormat.pdf,
        language: SentenceSplitter.detectLanguage(sampleText),
        chapters: chapters,
        addedAt: DateTime.now(),
      );
    } finally {
      await document.dispose();
    }
  }
}
