import '../models/book.dart';
import 'sentence_splitter.dart';

/// Parses TXT and Markdown files into structured chapters and sentences.
class PlainTextParser {
  static final RegExp _mdHeading = RegExp(r'^(#{1,3})\s+(.+)$');
  static final RegExp _chapterLine = RegExp(
    r'^(?:cap[íi]tulo|chapter|parte|part|pr[óo]logo|prologue|ep[íi]logo|epilogue)\b.{0,80}$',
    caseSensitive: false,
  );

  static Book parse({
    required String id,
    required String content,
    required String fallbackTitle,
    required BookFormat format,
    String author = 'Autor desconocido',
    String? coverAssetPath,
  }) {
    final lines =
        content.replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n');

    final rawChapters = <RawChapterInput>[];
    var currentTitle = fallbackTitle;
    var currentParagraphs = <RawParagraphInput>[];
    final paragraphBuffer = StringBuffer();
    String? detectedTitle;

    void flushParagraph() {
      final raw = paragraphBuffer.toString().trim();
      paragraphBuffer.clear();
      if (raw.isEmpty) return;

      final isQuote = raw.startsWith('>');
      final clean = format == BookFormat.markdown
          ? _stripMarkdownInline(raw.replaceFirst(RegExp(r'^>\s*'), ''))
          : raw;
      if (clean.isNotEmpty) {
        currentParagraphs.add(
          RawParagraphInput(text: clean, isQuote: isQuote),
        );
      }
    }

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) {
        flushParagraph();
        continue;
      }

      if (format == BookFormat.markdown) {
        final mdMatch = _mdHeading.firstMatch(line);
        if (mdMatch != null) {
          flushParagraph();
          final level = mdMatch.group(1)!.length;
          final heading = _stripMarkdownInline(mdMatch.group(2)!);
          if (level == 1 && detectedTitle == null && rawChapters.isEmpty && currentParagraphs.isEmpty) {
            detectedTitle = heading;
            currentTitle = heading;
            continue;
          }
          if (currentParagraphs.isNotEmpty) {
            rawChapters.add(
              RawChapterInput(title: currentTitle, paragraphs: currentParagraphs),
            );
            currentParagraphs = <RawParagraphInput>[];
          }
          currentTitle = heading;
          currentParagraphs.add(RawParagraphInput(text: heading, isHeading: true));
          continue;
        }
      }

      if (_chapterLine.hasMatch(line)) {
        flushParagraph();
        if (currentParagraphs.isNotEmpty) {
          rawChapters.add(
            RawChapterInput(title: currentTitle, paragraphs: currentParagraphs),
          );
          currentParagraphs = <RawParagraphInput>[];
        }
        currentTitle = line;
        currentParagraphs.add(RawParagraphInput(text: line, isHeading: true));
        continue;
      }

      if (paragraphBuffer.isNotEmpty) {
        paragraphBuffer.write(' ');
      }
      paragraphBuffer.write(line);
    }

    flushParagraph();
    if (currentParagraphs.isNotEmpty) {
      rawChapters.add(
        RawChapterInput(title: currentTitle, paragraphs: currentParagraphs),
      );
    }

    final chapters = SentenceSplitter.buildCanonicalChapters(rawChapters);
    final sampleText = content.length > 1500 ? content.substring(0, 1500) : content;

    return Book(
      id: id,
      title: detectedTitle ?? fallbackTitle,
      author: author,
      format: format,
      language: SentenceSplitter.detectLanguage(sampleText),
      chapters: chapters,
      addedAt: DateTime.now(),
      coverAssetPath: coverAssetPath,
    );
  }

  static String _stripMarkdownInline(String text) {
    return text
        .replaceAll(RegExp(r'!\[([^\]]*)\]\([^)]+\)'), '')
        .replaceAllMapped(RegExp(r'\[([^\]]+)\]\([^)]+\)'), (m) => m.group(1)!)
        .replaceAll(RegExp(r'[*_`~]+'), '')
        .replaceAll(RegExp(r'^[-*+]\s+'), '')
        .trim();
  }
}
