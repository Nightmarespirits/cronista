import 'sentence_splitter.dart';

/// Raw page text extracted from a PDF document.
class PdfExtractedPage {
  const PdfExtractedPage({
    required this.pageNumber,
    required this.rawText,
  });

  final int pageNumber;
  final String rawText;
}

/// Intelligent PDF-to-Audiobook cleaner that transforms raw PDF pages into
/// seamless, human-narratable prose:
/// 1. Detects & removes recurring headers and footers across pages.
/// 2. Strips standalone page numbers (`42`, `- 42 -`, `Página 42`, `Page 42`).
/// 3. De-hyphenates words broken across line wraps (`narra-\nción` -> `narración`).
/// 4. Reconstructs true paragraphs and stitches sentences cut across page breaks.
class PdfAudiobookCleaner {
  static final RegExp _standalonePageNumber = RegExp(
    r'^\s*(?:[-–—•·]\s*)?(?:(?:página|pagina|pág\.?|page|p\.)\s*)?\d{1,5}(?:\s*(?:de|of|/)\s*\d{1,5})?(?:\s*[-–—•·])?\s*$',
    caseSensitive: false,
  );

  static final RegExp _chapterHeadingRegex = RegExp(
    r'^(?:cap[íi]tulo|chapter|parte|part|pr[óo]logo|prologue|ep[íi]logo|epilogue|secci[óo]n|section)\b.{0,80}$',
    caseSensitive: false,
  );

  /// Cleans raw PDF pages and groups them into structured [RawChapterInput]s.
  static List<RawChapterInput> cleanToChapters(
    List<PdfExtractedPage> pages, {
    String fallbackTitle = 'Documento PDF',
  }) {
    if (pages.isEmpty) return const [];

    // Step 1: Split each page into trimmed lines and find recurring top/bottom lines.
    final pageLines = pages
        .map(
          (p) => p.rawText
              .replaceAll('\r\n', '\n')
              .replaceAll('\r', '\n')
              .split('\n')
              .map((l) => l.trim())
              .toList(),
        )
        .toList();

    final recurringEdgeLines = _detectRecurringHeadersAndFooters(pageLines);

    // Step 2: Clean each page's lines and reconstruct per-page paragraphs.
    final cleanedParagraphs = <_PagedParagraph>[];

    for (var i = 0; i < pages.length; i++) {
      final pageNum = pages[i].pageNumber;
      final lines = pageLines[i];
      final kept = <String>[];

      for (var lineIdx = 0; lineIdx < lines.length; lineIdx++) {
        final line = lines[lineIdx];
        if (line.isEmpty) {
          kept.add('');
          continue;
        }

        // Remove standalone page numbers.
        if (_standalonePageNumber.hasMatch(line)) {
          continue;
        }

        // Remove recurring headers/footers near the top or bottom of the page.
        final isNearEdge = lineIdx <= 2 || lineIdx >= lines.length - 3;
        if (isNearEdge && recurringEdgeLines.contains(_normalizeEdgeKey(line))) {
          continue;
        }

        kept.add(line);
      }

      final pageParas = _reconstructParagraphsFromLines(kept, pageNum);

      // Step 3: Cross-page sentence stitching!
      // If the previous page ended mid-sentence (no terminal punctuation) and
      // this page starts with a non-heading lowercase/continuation fragment, stitch them.
      for (final para in pageParas) {
        if (cleanedParagraphs.isNotEmpty &&
            !para.isHeading &&
            !cleanedParagraphs.last.isHeading &&
            _shouldStitchAcrossPages(cleanedParagraphs.last.text, para.text)) {
          final prev = cleanedParagraphs.removeLast();
          cleanedParagraphs.add(
            _PagedParagraph(
              text: _joinDeHyphenated(prev.text, para.text),
              isHeading: false,
              sourcePage: prev.sourcePage,
            ),
          );
        } else {
          cleanedParagraphs.add(para);
        }
      }
    }

    // Step 4: Group paragraphs into logical chapters.
    final chapters = <RawChapterInput>[];
    var currentTitle = fallbackTitle;
    var currentStartPage = pages.first.pageNumber;
    var currentList = <RawParagraphInput>[];

    for (final p in cleanedParagraphs) {
      if (p.isHeading && _chapterHeadingRegex.hasMatch(p.text)) {
        if (currentList.isNotEmpty) {
          chapters.add(
            RawChapterInput(
              title: currentTitle,
              paragraphs: currentList,
              startPage: currentStartPage,
            ),
          );
          currentList = <RawParagraphInput>[];
        }
        currentTitle = p.text;
        currentStartPage = p.sourcePage;
        currentList.add(
          RawParagraphInput(
            text: p.text,
            isHeading: true,
            sourcePage: p.sourcePage,
          ),
        );
      } else {
        currentList.add(
          RawParagraphInput(
            text: p.text,
            isHeading: p.isHeading,
            sourcePage: p.sourcePage,
          ),
        );
      }
    }

    if (currentList.isNotEmpty) {
      chapters.add(
        RawChapterInput(
          title: currentTitle,
          paragraphs: currentList,
          startPage: currentStartPage,
        ),
      );
    }

    // If a large PDF had no explicit chapter headings, chunk every ~25 paragraphs
    // so audiobook navigation and chapter scrubbing feel crisp.
    if (chapters.length == 1 && chapters.first.paragraphs.length > 35) {
      return _splitIntoPageSections(chapters.first.paragraphs);
    }

    return chapters;
  }

  static Set<String> _detectRecurringHeadersAndFooters(
    List<List<String>> pageLines,
  ) {
    if (pageLines.length < 3) return const {};

    final counts = <String, int>{};
    for (final lines in pageLines) {
      final nonEmpty = lines.where((l) => l.isNotEmpty).toList();
      if (nonEmpty.isEmpty) continue;

      final candidates = <String>{
        nonEmpty.first,
        if (nonEmpty.length > 1) nonEmpty[1],
        nonEmpty.last,
        if (nonEmpty.length > 1) nonEmpty[nonEmpty.length - 2],
      };

      for (final c in candidates) {
        if (c.length > 90) continue; // Body lines are usually longer
        final key = _normalizeEdgeKey(c);
        if (key.isEmpty) continue;
        counts[key] = (counts[key] ?? 0) + 1;
      }
    }

    final threshold = (pageLines.length * 0.35).ceil().clamp(2, pageLines.length);
    return counts.entries
        .where((e) => e.value >= threshold)
        .map((e) => e.key)
        .toSet();
  }

  static String _normalizeEdgeKey(String line) {
    return line
        .toLowerCase()
        .replaceAll(RegExp(r'\d+'), '#')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static List<_PagedParagraph> _reconstructParagraphsFromLines(
    List<String> lines,
    int pageNumber,
  ) {
    final result = <_PagedParagraph>[];
    var buffer = '';

    void flush() {
      final cleaned = buffer.replaceAll(RegExp(r'\s+'), ' ').trim();
      if (cleaned.isNotEmpty) {
        final isHeading = _looksLikeHeading(cleaned);
        result.add(
          _PagedParagraph(
            text: cleaned,
            isHeading: isHeading,
            sourcePage: pageNumber,
          ),
        );
      }
      buffer = '';
    }

    for (final line in lines) {
      if (line.isEmpty) {
        flush();
        continue;
      }

      if (_chapterHeadingRegex.hasMatch(line)) {
        flush();
        result.add(
          _PagedParagraph(
            text: line,
            isHeading: true,
            sourcePage: pageNumber,
          ),
        );
        continue;
      }

      if (buffer.isEmpty) {
        buffer = line;
      } else {
        // Start a new paragraph if previous line ended with sentence punctuation
        // and was relatively short, or if the new line begins with a dialogue dash.
        final endsSentence = RegExp(r'[.!?…”"»]$').hasMatch(buffer.trimRight());
        final startsDialogue = line.startsWith('—') || line.startsWith('–');
        if (startsDialogue && endsSentence) {
          flush();
          buffer = line;
        } else {
          buffer = _joinDeHyphenated(buffer, line);
        }
      }
    }

    flush();
    return result;
  }

  /// Joins two lines while healing soft hyphens (`narra-` + `ción` -> `narración`).
  static String _joinDeHyphenated(String first, String second) {
    final left = first.trimRight();
    final right = second.trimLeft();
    if (left.isEmpty) return right;
    if (right.isEmpty) return left;

    // Hyphenated word wrap: letter + '-' at end, lowercase letter at start of next line.
    if (RegExp(r'[\p{L}]-$', unicode: true).hasMatch(left) &&
        RegExp(r'^[\p{Ll}]', unicode: true).hasMatch(right)) {
      return '${left.substring(0, left.length - 1)}$right';
    }

    return '$left $right';
  }

  static bool _shouldStitchAcrossPages(String prev, String next) {
    final trimmedPrev = prev.trimRight();
    final trimmedNext = next.trimLeft();
    if (trimmedPrev.isEmpty || trimmedNext.isEmpty) return false;

    // Already ends with a clean sentence terminator.
    if (RegExp(r'[.!?…»”"]$').hasMatch(trimmedPrev)) return false;

    // Hyphenated wrap across page break always stitches.
    if (RegExp(r'[\p{L}]-$', unicode: true).hasMatch(trimmedPrev)) return true;

    // Next page starts with lowercase letter or comma/semicolon continuation.
    if (RegExp(r'^[\p{Ll},;:]', unicode: true).hasMatch(trimmedNext)) {
      return true;
    }

    return false;
  }

  static bool _looksLikeHeading(String text) {
    if (_chapterHeadingRegex.hasMatch(text)) return true;
    if (text.length <= 65 &&
        !RegExp(r'[.,;:]$').hasMatch(text) &&
        text == text.toUpperCase() &&
        RegExp(r'[A-ZÁÉÍÓÚÑ]{3,}').hasMatch(text)) {
      return true;
    }
    return false;
  }

  static List<RawChapterInput> _splitIntoPageSections(
    List<RawParagraphInput> paragraphs,
  ) {
    final sections = <RawChapterInput>[];
    const chunkSize = 25;
    for (var i = 0; i < paragraphs.length; i += chunkSize) {
      final slice = paragraphs.sublist(
        i,
        (i + chunkSize).clamp(0, paragraphs.length),
      );
      final startPage = slice.first.sourcePage;
      final endPage = slice.last.sourcePage;
      final title = (startPage != null && endPage != null)
          ? (startPage == endPage
              ? 'Página $startPage'
              : 'Páginas $startPage–$endPage')
          : 'Parte ${sections.length + 1}';
      sections.add(
        RawChapterInput(
          title: title,
          paragraphs: slice,
          startPage: startPage,
        ),
      );
    }
    return sections;
  }
}

class _PagedParagraph {
  const _PagedParagraph({
    required this.text,
    required this.isHeading,
    required this.sourcePage,
  });

  final String text;
  final bool isHeading;
  final int sourcePage;
}
