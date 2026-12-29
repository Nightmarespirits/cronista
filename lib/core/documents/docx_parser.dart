import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:xml/xml.dart';

import '../models/book.dart';
import 'sentence_splitter.dart';

/// Pure-Dart DOCX parser extracting structured headings and paragraphs from
/// `word/document.xml` without platform dependencies.
class DocxParser {
  static Book parse({
    required String id,
    required Uint8List bytes,
    required String fallbackTitle,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    ArchiveFile? docFile;
    for (final f in archive) {
      if (f.name.replaceAll('\\', '/').toLowerCase() == 'word/document.xml') {
        docFile = f;
        break;
      }
    }

    if (docFile == null) {
      throw const FormatException(
        'Archivo DOCX inválido: no se encontró word/document.xml',
      );
    }

    final xmlString =
        utf8.decode(docFile.content as List<int>, allowMalformed: true);
    final xml = XmlDocument.parse(xmlString);

    final rawChapters = <RawChapterInput>[];
    var currentTitle = fallbackTitle;
    var currentParagraphs = <RawParagraphInput>[];

    for (final pElem in xml.descendants.whereType<XmlElement>()) {
      if (pElem.name.local != 'p') continue;

      final textBuffer = StringBuffer();
      for (final node in pElem.descendants.whereType<XmlElement>()) {
        if (node.name.local == 't') {
          textBuffer.write(node.innerText);
        } else if (node.name.local == 'tab') {
          textBuffer.write(' ');
        } else if (node.name.local == 'br') {
          textBuffer.write(' ');
        }
      }

      final text = textBuffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
      if (text.isEmpty) continue;

      // Check Word paragraph style for Headings (e.g., Heading1, Titulo1).
      var isHeading = false;
      for (final pStyle in pElem.descendants.whereType<XmlElement>()) {
        if (pStyle.name.local == 'pStyle') {
          final val = pStyle.attributes
                  .where((a) => a.name.local == 'val')
                  .firstOrNull
                  ?.value
                  .toLowerCase() ??
              '';
          if (val.contains('heading') ||
              val.contains('titulo') ||
              val.contains('title')) {
            isHeading = true;
          }
        }
      }

      if (isHeading && text.length <= 100) {
        if (currentParagraphs.isNotEmpty) {
          rawChapters.add(
            RawChapterInput(title: currentTitle, paragraphs: currentParagraphs),
          );
          currentParagraphs = <RawParagraphInput>[];
        }
        currentTitle = text;
        currentParagraphs.add(RawParagraphInput(text: text, isHeading: true));
      } else {
        currentParagraphs.add(RawParagraphInput(text: text));
      }
    }

    if (currentParagraphs.isNotEmpty) {
      rawChapters.add(
        RawChapterInput(title: currentTitle, paragraphs: currentParagraphs),
      );
    }

    final chapters = SentenceSplitter.buildCanonicalChapters(rawChapters);
    if (chapters.isEmpty) {
      throw const FormatException(
        'No se encontró texto narrable en este documento DOCX.',
      );
    }

    final sampleText =
        chapters.first.paragraphs.take(8).map((p) => p.text).join(' ');

    return Book(
      id: id,
      title: fallbackTitle,
      author: 'Documento Word',
      format: BookFormat.docx,
      language: SentenceSplitter.detectLanguage(sampleText),
      chapters: chapters,
      addedAt: DateTime.now(),
    );
  }
}
