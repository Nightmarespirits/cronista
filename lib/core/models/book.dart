import 'dart:convert';

/// Supported input document formats in Cronista.
enum BookFormat {
  epub('EPUB'),
  pdf('PDF'),
  docx('DOCX'),
  markdown('MD'),
  txt('TXT');

  const BookFormat(this.badge);
  final String badge;

  static BookFormat fromExtension(String ext) {
    final clean = ext.toLowerCase().replaceFirst('.', '').trim();
    return switch (clean) {
      'epub' => BookFormat.epub,
      'pdf' => BookFormat.pdf,
      'docx' => BookFormat.docx,
      'md' || 'markdown' => BookFormat.markdown,
      _ => BookFormat.txt,
    };
  }

  static BookFormat fromName(String? name) {
    return BookFormat.values.firstWhere(
      (f) => f.name == name,
      orElse: () => BookFormat.txt,
    );
  }
}

/// A single word span inside a [BookSentence], used for karaoke highlighting.
class WordSpan {
  const WordSpan({
    required this.text,
    required this.start,
    required this.end,
    required this.isWord,
  });

  final String text;
  final int start;
  final int end;
  final bool isWord;
}

/// Atomic narratable unit inside a paragraph.
class BookSentence {
  const BookSentence({
    required this.globalIndex,
    required this.chapterIndex,
    required this.paragraphIndex,
    required this.sentenceIndexInParagraph,
    required this.text,
    this.isHeading = false,
    this.isDialogue = false,
    this.sourcePage,
  });

  final int globalIndex;
  final int chapterIndex;
  final int paragraphIndex;
  final int sentenceIndexInParagraph;
  final String text;
  final bool isHeading;
  final bool isDialogue;
  final int? sourcePage;

  Map<String, dynamic> toJson() => {
        'globalIndex': globalIndex,
        'chapterIndex': chapterIndex,
        'paragraphIndex': paragraphIndex,
        'sentenceIndexInParagraph': sentenceIndexInParagraph,
        'text': text,
        'isHeading': isHeading,
        'isDialogue': isDialogue,
        'sourcePage': sourcePage,
      };

  factory BookSentence.fromJson(Map<String, dynamic> json) => BookSentence(
        globalIndex: json['globalIndex'] as int,
        chapterIndex: json['chapterIndex'] as int,
        paragraphIndex: json['paragraphIndex'] as int,
        sentenceIndexInParagraph: json['sentenceIndexInParagraph'] as int,
        text: json['text'] as String,
        isHeading: json['isHeading'] as bool? ?? false,
        isDialogue: json['isDialogue'] as bool? ?? false,
        sourcePage: json['sourcePage'] as int?,
      );
}

/// Semantic paragraph inside a chapter, composed of one or more [BookSentence]s.
class BookParagraph {
  const BookParagraph({
    required this.index,
    required this.text,
    required this.sentences,
    this.isHeading = false,
    this.isQuote = false,
    this.sourcePage,
  });

  final int index;
  final String text;
  final List<BookSentence> sentences;
  final bool isHeading;
  final bool isQuote;
  final int? sourcePage;

  Map<String, dynamic> toJson() => {
        'index': index,
        'text': text,
        'sentences': sentences.map((s) => s.toJson()).toList(),
        'isHeading': isHeading,
        'isQuote': isQuote,
        'sourcePage': sourcePage,
      };

  factory BookParagraph.fromJson(Map<String, dynamic> json) => BookParagraph(
        index: json['index'] as int,
        text: json['text'] as String,
        sentences: (json['sentences'] as List<dynamic>)
            .map((e) => BookSentence.fromJson(e as Map<String, dynamic>))
            .toList(),
        isHeading: json['isHeading'] as bool? ?? false,
        isQuote: json['isQuote'] as bool? ?? false,
        sourcePage: json['sourcePage'] as int?,
      );
}

/// A chapter or section of a canonical [Book].
class BookChapter {
  const BookChapter({
    required this.index,
    required this.title,
    required this.paragraphs,
    this.startPage,
  });

  final int index;
  final String title;
  final List<BookParagraph> paragraphs;
  final int? startPage;

  int get sentenceCount =>
      paragraphs.fold(0, (acc, p) => acc + p.sentences.length);

  int get wordCount => paragraphs.fold(
        0,
        (acc, p) =>
            acc +
            p.text
                .split(RegExp(r'\s+'))
                .where((w) => w.isNotEmpty)
                .length,
      );

  /// Estimated audiobook duration at 155 words per minute.
  Duration get estimatedDuration =>
      Duration(seconds: ((wordCount / 155.0) * 60).round());

  Map<String, dynamic> toJson() => {
        'index': index,
        'title': title,
        'paragraphs': paragraphs.map((p) => p.toJson()).toList(),
        'startPage': startPage,
      };

  factory BookChapter.fromJson(Map<String, dynamic> json) => BookChapter(
        index: json['index'] as int,
        title: json['title'] as String,
        paragraphs: (json['paragraphs'] as List<dynamic>)
            .map((e) => BookParagraph.fromJson(e as Map<String, dynamic>))
            .toList(),
        startPage: json['startPage'] as int?,
      );
}

/// Saved bookmark pointing to a specific chapter and sentence.
class BookBookmark {
  const BookBookmark({
    required this.id,
    required this.chapterIndex,
    required this.sentenceGlobalIndex,
    required this.excerpt,
    required this.createdAt,
    this.note,
  });

  final String id;
  final int chapterIndex;
  final int sentenceGlobalIndex;
  final String excerpt;
  final DateTime createdAt;
  final String? note;

  Map<String, dynamic> toJson() => {
        'id': id,
        'chapterIndex': chapterIndex,
        'sentenceGlobalIndex': sentenceGlobalIndex,
        'excerpt': excerpt,
        'createdAt': createdAt.toIso8601String(),
        'note': note,
      };

  factory BookBookmark.fromJson(Map<String, dynamic> json) => BookBookmark(
        id: json['id'] as String,
        chapterIndex: json['chapterIndex'] as int,
        sentenceGlobalIndex: json['sentenceGlobalIndex'] as int,
        excerpt: json['excerpt'] as String,
        createdAt: DateTime.tryParse(json['createdAt'] as String? ?? '') ??
            DateTime.now(),
        note: json['note'] as String?,
      );
}

/// Canonical book representation shared across EPUB, PDF, DOCX, Markdown, and TXT.
class Book {
  const Book({
    required this.id,
    required this.title,
    required this.author,
    required this.format,
    required this.language,
    required this.chapters,
    required this.addedAt,
    this.coverAssetPath,
    this.coverBase64,
    this.description,
    this.lastOpenedAt,
    this.currentChapterIndex = 0,
    this.currentSentenceIndex = 0,
    this.bookmarks = const [],
    this.isSample = false,
  });

  final String id;
  final String title;
  final String author;
  final BookFormat format;
  final String language; // 'es' or 'en'
  final List<BookChapter> chapters;
  final DateTime addedAt;
  final String? coverAssetPath;
  final String? coverBase64;
  final String? description;
  final DateTime? lastOpenedAt;
  final int currentChapterIndex;
  final int currentSentenceIndex;
  final List<BookBookmark> bookmarks;
  final bool isSample;

  List<BookSentence> get allSentences {
    final list = <BookSentence>[];
    for (final chapter in chapters) {
      for (final paragraph in chapter.paragraphs) {
        list.addAll(paragraph.sentences);
      }
    }
    return list;
  }

  int get totalSentences =>
      chapters.fold(0, (acc, c) => acc + c.sentenceCount);

  int get totalWords => chapters.fold(0, (acc, c) => acc + c.wordCount);

  Duration get estimatedTotalDuration =>
      Duration(seconds: ((totalWords / 155.0) * 60).round());

  double get progress {
    final total = totalSentences;
    if (total <= 1) return 0.0;
    return (currentSentenceIndex / (total - 1)).clamp(0.0, 1.0);
  }

  Duration get remainingDuration {
    final totalSecs = estimatedTotalDuration.inSeconds;
    return Duration(seconds: (totalSecs * (1.0 - progress)).round());
  }

  Book copyWith({
    String? title,
    String? author,
    String? language,
    DateTime? lastOpenedAt,
    int? currentChapterIndex,
    int? currentSentenceIndex,
    List<BookBookmark>? bookmarks,
  }) {
    return Book(
      id: id,
      title: title ?? this.title,
      author: author ?? this.author,
      format: format,
      language: language ?? this.language,
      chapters: chapters,
      addedAt: addedAt,
      coverAssetPath: coverAssetPath,
      coverBase64: coverBase64,
      description: description,
      lastOpenedAt: lastOpenedAt ?? this.lastOpenedAt,
      currentChapterIndex: currentChapterIndex ?? this.currentChapterIndex,
      currentSentenceIndex: currentSentenceIndex ?? this.currentSentenceIndex,
      bookmarks: bookmarks ?? this.bookmarks,
      isSample: isSample,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'format': format.name,
        'language': language,
        'chapters': chapters.map((c) => c.toJson()).toList(),
        'addedAt': addedAt.toIso8601String(),
        'coverAssetPath': coverAssetPath,
        'coverBase64': coverBase64,
        'description': description,
        'lastOpenedAt': lastOpenedAt?.toIso8601String(),
        'currentChapterIndex': currentChapterIndex,
        'currentSentenceIndex': currentSentenceIndex,
        'bookmarks': bookmarks.map((b) => b.toJson()).toList(),
        'isSample': isSample,
      };

  factory Book.fromJson(Map<String, dynamic> json) => Book(
        id: json['id'] as String,
        title: json['title'] as String,
        author: json['author'] as String,
        format: BookFormat.fromName(json['format'] as String?),
        language: json['language'] as String? ?? 'es',
        chapters: (json['chapters'] as List<dynamic>)
            .map((e) => BookChapter.fromJson(e as Map<String, dynamic>))
            .toList(),
        addedAt: DateTime.tryParse(json['addedAt'] as String? ?? '') ??
            DateTime.now(),
        coverAssetPath: json['coverAssetPath'] as String?,
        coverBase64: json['coverBase64'] as String?,
        description: json['description'] as String?,
        lastOpenedAt: json['lastOpenedAt'] != null
            ? DateTime.tryParse(json['lastOpenedAt'] as String)
            : null,
        currentChapterIndex: json['currentChapterIndex'] as int? ?? 0,
        currentSentenceIndex: json['currentSentenceIndex'] as int? ?? 0,
        bookmarks: (json['bookmarks'] as List<dynamic>? ?? const [])
            .map((e) => BookBookmark.fromJson(e as Map<String, dynamic>))
            .toList(),
        isSample: json['isSample'] as bool? ?? false,
      );

  String encodeJson() => jsonEncode(toJson());
  factory Book.decodeJson(String raw) =>
      Book.fromJson(jsonDecode(raw) as Map<String, dynamic>);
}
