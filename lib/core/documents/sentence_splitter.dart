import '../models/book.dart';

/// Spanish & English abbreviation-aware sentence & word tokenizer.
class SentenceSplitter {
  static final Set<String> _abbreviations = {
    // Spanish
    'sr', 'sra', 'srta', 'dr', 'dra', 'prof', 'ing', 'lic', 'ud', 'uds',
    'vd', 'vds', 'pág', 'pag', 'págs', 'pags', 'cap', 'art', 'núm', 'num',
    'vol', 'ed', 'etc', 'ej', 'aprox', 'av', 'avda', 'gral', 'sta', 'sto',
    'd', 'dña', 's', 'a.c', 'd.c',
    // English
    'mr', 'mrs', 'ms', 'miss', 'jr', 'st', 'mt', 'vs', 'fig', 'no',
    'pp', 'ch', 'sec', 'inc', 'ltd', 'co', 'corp', 'est', 'jan', 'feb',
    'mar', 'apr', 'jun', 'jul', 'aug', 'sep', 'sept', 'oct', 'nov', 'dec',
    'e.g', 'i.e', 'u.s', 'u.k',
  };

  /// Splits a paragraph into narratable sentences, preserving Spanish inverted
  /// punctuation (`¿`, `¡`), dialogues (`—`), and common abbreviations.
  static List<String> splitSentences(String paragraph) {
    final normalized = paragraph.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (normalized.isEmpty) return const [];

    final sentences = <String>[];
    final buffer = StringBuffer();
    final chars = normalized.split('');

    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      buffer.write(ch);

      final isTerminator = ch == '.' || ch == '!' || ch == '?' || ch == '…';
      if (!isTerminator) continue;

      // Consume consecutive terminators or closing quotes/brackets.
      var j = i + 1;
      while (j < chars.length &&
          (chars[j] == '.' ||
              chars[j] == '!' ||
              chars[j] == '?' ||
              chars[j] == '…' ||
              chars[j] == '"' ||
              chars[j] == "'" ||
              chars[j] == '”' ||
              chars[j] == '’' ||
              chars[j] == '»' ||
              chars[j] == ')' ||
              chars[j] == ']')) {
        buffer.write(chars[j]);
        j++;
      }

      final atEnd = j >= chars.length;
      final nextIsSpace = !atEnd && chars[j] == ' ';

      if (!atEnd && !nextIsSpace) {
        i = j - 1;
        continue;
      }

      // Check if this period belongs to a known abbreviation or decimal/initial.
      final current = buffer.toString().trim();
      if (ch == '.' && !atEnd && _endsWithAbbreviation(current)) {
        i = j - 1;
        continue;
      }

      // Avoid splitting single initials like "J. R. R. Tolkien".
      if (ch == '.' &&
          !atEnd &&
          RegExp(r'(?:^|\s)[A-ZÁÉÍÓÚÑ]\.$').hasMatch(current)) {
        i = j - 1;
        continue;
      }

      // Flush sentence if it has real content.
      if (current.isNotEmpty) {
        sentences.add(current);
        buffer.clear();
      }

      i = j; // skip the trailing space
    }

    final remainder = buffer.toString().trim();
    if (remainder.isNotEmpty) {
      sentences.add(remainder);
    }

    // Merge overly tiny dangling fragments (< 4 chars) into previous sentence.
    final merged = <String>[];
    for (final s in sentences) {
      if (merged.isNotEmpty && s.length < 4 && !RegExp(r'[A-Za-zÁÉÍÓÚÑáéíóúñ0-9]').hasMatch(s)) {
        merged[merged.length - 1] = '${merged.last}$s';
      } else {
        merged.add(s);
      }
    }

    return merged;
  }

  static bool _endsWithAbbreviation(String text) {
    final match =
        RegExp(r'([A-Za-zÁÉÍÓÚÑáéíóúñ\.]+)\.$').firstMatch(text.trim());
    if (match == null) return false;
    final token = match.group(1)!.toLowerCase();
    return _abbreviations.contains(token);
  }

  /// Detects if a sentence looks like direct dialogue in Spanish or English.
  static bool isDialogue(String sentence) {
    final trimmed = sentence.trimLeft();
    return trimmed.startsWith('—') ||
        trimmed.startsWith('–') ||
        trimmed.startsWith('«') ||
        trimmed.startsWith('“') ||
        trimmed.startsWith('"');
  }

  /// Tokenizes a sentence into word and separator spans for karaoke rendering.
  static List<WordSpan> tokenizeWords(String sentence) {
    final spans = <WordSpan>[];
    final regex = RegExp(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*", unicode: true);
    var cursor = 0;

    for (final match in regex.allMatches(sentence)) {
      if (match.start > cursor) {
        spans.add(
          WordSpan(
            text: sentence.substring(cursor, match.start),
            start: cursor,
            end: match.start,
            isWord: false,
          ),
        );
      }
      spans.add(
        WordSpan(
          text: match.group(0)!,
          start: match.start,
          end: match.end,
          isWord: true,
        ),
      );
      cursor = match.end;
    }

    if (cursor < sentence.length) {
      spans.add(
        WordSpan(
          text: sentence.substring(cursor),
          start: cursor,
          end: sentence.length,
          isWord: false,
        ),
      );
    }

    return spans;
  }

  /// Lightweight language heuristic distinguishing Spanish (`es`) vs English (`en`).
  static String detectLanguage(String sample) {
    final lower = ' ${sample.toLowerCase()} ';
    const esMarkers = [
      ' el ', ' la ', ' los ', ' las ', ' que ', ' de ', ' por ', ' para ',
      ' una ', ' con ', ' del ', ' pero ', ' como ', ' sobre ', ' entre ',
      '¿', '¡', 'ñ', 'ción',
    ];
    const enMarkers = [
      ' the ', ' and ', ' that ', ' with ', ' from ', ' have ', ' this ',
      ' would ', ' their ', ' which ', ' there ', ' into ', ' about ', ' were ',
    ];

    var esScore = 0;
    for (final m in esMarkers) {
      if (lower.contains(m)) esScore++;
    }
    var enScore = 0;
    for (final m in enMarkers) {
      if (lower.contains(m)) enScore++;
    }

    return enScore > esScore ? 'en' : 'es';
  }

  /// Builds canonical [BookChapter] objects with sequential global sentence indices.
  static List<BookChapter> buildCanonicalChapters(
    List<RawChapterInput> rawChapters,
  ) {
    final chapters = <BookChapter>[];
    var globalSentenceIndex = 0;

    for (var cIdx = 0; cIdx < rawChapters.length; cIdx++) {
      final raw = rawChapters[cIdx];
      final paragraphs = <BookParagraph>[];

      for (var pIdx = 0; pIdx < raw.paragraphs.length; pIdx++) {
        final rawP = raw.paragraphs[pIdx];
        final cleanText = rawP.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (cleanText.isEmpty) continue;

        final parts = rawP.isHeading
            ? <String>[cleanText]
            : splitSentences(cleanText);
        if (parts.isEmpty) continue;

        final sentences = <BookSentence>[];
        for (var sIdx = 0; sIdx < parts.length; sIdx++) {
          final sentenceText = parts[sIdx];
          sentences.add(
            BookSentence(
              globalIndex: globalSentenceIndex++,
              chapterIndex: cIdx,
              paragraphIndex: paragraphs.length,
              sentenceIndexInParagraph: sIdx,
              text: sentenceText,
              isHeading: rawP.isHeading,
              isDialogue: !rawP.isHeading && isDialogue(sentenceText),
              sourcePage: rawP.sourcePage,
            ),
          );
        }

        paragraphs.add(
          BookParagraph(
            index: paragraphs.length,
            text: cleanText,
            sentences: sentences,
            isHeading: rawP.isHeading,
            isQuote: rawP.isQuote,
            sourcePage: rawP.sourcePage,
          ),
        );
      }

      if (paragraphs.isNotEmpty) {
        chapters.add(
          BookChapter(
            index: chapters.length,
            title: raw.title.trim().isEmpty
                ? 'Sección ${chapters.length + 1}'
                : raw.title.trim(),
            paragraphs: paragraphs,
            startPage: raw.startPage,
          ),
        );
      }
    }

    return chapters;
  }
}

/// Intermediate paragraph structure emitted by format parsers before sentence indexing.
class RawParagraphInput {
  const RawParagraphInput({
    required this.text,
    this.isHeading = false,
    this.isQuote = false,
    this.sourcePage,
  });

  final String text;
  final bool isHeading;
  final bool isQuote;
  final int? sourcePage;
}

/// Intermediate chapter structure emitted by format parsers.
class RawChapterInput {
  const RawChapterInput({
    required this.title,
    required this.paragraphs,
    this.startPage,
  });

  final String title;
  final List<RawParagraphInput> paragraphs;
  final int? startPage;
}
