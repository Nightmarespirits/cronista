import 'dart:convert';
import 'dart:typed_data';

import 'package:path/path.dart' as p;
import 'package:uuid/uuid.dart';

import '../models/book.dart';
import 'docx_parser.dart';
import 'epub_parser.dart';
import 'pdf_parser.dart';
import 'plain_text_parser.dart';

/// Unified multi-format importer converting EPUB, PDF, DOCX, Markdown, and TXT
/// into Cronista's canonical [Book] model.
class DocumentImporter {
  static const supportedExtensions = ['epub', 'pdf', 'docx', 'md', 'txt'];
  static const _uuid = Uuid();

  static Future<Book> importBytes({
    required Uint8List bytes,
    required String fileName,
    void Function(int currentPage, int totalPages)? onPdfProgress,
  }) async {
    final ext = p.extension(fileName).toLowerCase().replaceFirst('.', '');
    final baseName = p.basenameWithoutExtension(fileName).replaceAll('_', ' ');
    final id = _uuid.v4();

    switch (ext) {
      case 'epub':
        return EpubParser.parse(
          id: id,
          bytes: bytes,
          fallbackTitle: baseName,
        );
      case 'pdf':
        return PdfParser.parse(
          id: id,
          bytes: bytes,
          fallbackTitle: baseName,
          onProgress: onPdfProgress,
        );
      case 'docx':
        return DocxParser.parse(
          id: id,
          bytes: bytes,
          fallbackTitle: baseName,
        );
      case 'md':
      case 'markdown':
        return PlainTextParser.parse(
          id: id,
          content: utf8.decode(bytes, allowMalformed: true),
          fallbackTitle: baseName,
          format: BookFormat.markdown,
        );
      case 'txt':
      default:
        return PlainTextParser.parse(
          id: id,
          content: utf8.decode(bytes, allowMalformed: true),
          fallbackTitle: baseName,
          format: BookFormat.txt,
        );
    }
  }
}
