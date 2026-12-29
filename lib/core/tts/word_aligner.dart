import 'dart:math' as math;

import '../documents/sentence_splitter.dart';
import '../models/tts_models.dart';

/// Computes word-level timing boundaries for karaoke read-along highlighting.
///
/// Supports two modes:
/// 1. Native character-level alignment (e.g. ElevenLabs `/with-timestamps`).
/// 2. Syllabic-prosodic estimation for providers returning raw audio bytes
///    (Kokoro-82M, Piper VITS, OpenAI-compatible APIs).
class WordAligner {
  static final RegExp _vowelCluster =
      RegExp(r'[aeiouáéíóúüAEIOUÁÉÍÓÚÜyY]+', unicode: true);

  /// Converts ElevenLabs character timing arrays into clean [WordBoundary] items.
  static List<WordBoundary> fromElevenLabsAlignment({
    required String originalText,
    required Map<String, dynamic> alignment,
  }) {
    final chars = (alignment['characters'] as List<dynamic>?)
        ?.map((e) => e.toString())
        .toList();
    final starts = (alignment['character_start_times_seconds'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();
    final ends = (alignment['character_end_times_seconds'] as List<dynamic>?)
        ?.map((e) => (e as num).toDouble())
        .toList();

    if (chars == null ||
        starts == null ||
        ends == null ||
        chars.isEmpty ||
        chars.length != starts.length ||
        chars.length != ends.length) {
      return const [];
    }

    final boundaries = <WordBoundary>[];
    final wordRegex = RegExp(r"[\p{L}\p{N}'’\-]", unicode: true);

    var inWord = false;
    var wordStartChar = 0;
    var wordStartMs = 0;
    var wordEndMs = 0;
    final wordBuf = StringBuffer();

    for (var i = 0; i < chars.length; i++) {
      final ch = chars[i];
      final isWordChar = wordRegex.hasMatch(ch);

      if (isWordChar) {
        if (!inWord) {
          inWord = true;
          wordStartChar = i;
          wordStartMs = (starts[i] * 1000).round();
          wordBuf.clear();
        }
        wordBuf.write(ch);
        wordEndMs = (ends[i] * 1000).round();
      } else if (inWord) {
        boundaries.add(
          WordBoundary(
            word: wordBuf.toString(),
            charStart: wordStartChar,
            charEnd: i,
            startMs: wordStartMs,
            endMs: math.max(wordEndMs, wordStartMs + 20),
          ),
        );
        inWord = false;
      }
    }

    if (inWord) {
      boundaries.add(
        WordBoundary(
          word: wordBuf.toString(),
          charStart: wordStartChar,
          charEnd: chars.length,
          startMs: wordStartMs,
          endMs: math.max(wordEndMs, wordStartMs + 20),
        ),
      );
    }

    return boundaries;
  }

  /// Estimates natural word timings across [totalDurationMs] by weighting each
  /// word's syllable count and punctuation pauses (Spanish & English aware).
  static List<WordBoundary> estimateBoundaries({
    required String text,
    required int totalDurationMs,
  }) {
    final spans = SentenceSplitter.tokenizeWords(text);
    final wordSpans = spans.where((s) => s.isWord).toList();
    if (wordSpans.isEmpty || totalDurationMs <= 0) return const [];

    // Compute acoustic weight for each word + trailing punctuation pause.
    final weights = <double>[];
    final trailingPauseWeights = <double>[];

    for (var i = 0; i < wordSpans.length; i++) {
      final w = wordSpans[i];
      final syllables = math.max(1, _vowelCluster.allMatches(w.text).length);
      // Base onset weight + syllable weight tracks human articulation well.
      final wordWeight = 0.45 + (syllables * 0.85) + (w.text.length * 0.08);
      weights.add(wordWeight);

      // Inspect separator immediately following this word for punctuation pauses.
      final nextStart =
          (i + 1 < wordSpans.length) ? wordSpans[i + 1].start : text.length;
      final gap = text.substring(w.end, nextStart);
      var pause = 0.15;
      if (gap.contains('.') ||
          gap.contains('!') ||
          gap.contains('?') ||
          gap.contains('…')) {
        pause = 1.6;
      } else if (gap.contains(';') || gap.contains(':') || gap.contains('—')) {
        pause = 1.1;
      } else if (gap.contains(',')) {
        pause = 0.75;
      }
      trailingPauseWeights.add(pause);
    }

    final totalWeight = weights.fold<double>(0, (a, b) => a + b) +
        trailingPauseWeights.fold<double>(0, (a, b) => a + b);
    if (totalWeight <= 0) return const [];

    final msPerWeight = totalDurationMs / totalWeight;
    final result = <WordBoundary>[];
    var cursorMs = 0.0;

    for (var i = 0; i < wordSpans.length; i++) {
      final w = wordSpans[i];
      final startMs = cursorMs.round();
      final duration = weights[i] * msPerWeight;
      final endMs = (cursorMs + duration).round();

      result.add(
        WordBoundary(
          word: w.text,
          charStart: w.start,
          charEnd: w.end,
          startMs: startMs,
          endMs: math.max(endMs, startMs + 25),
        ),
      );

      cursorMs += duration + (trailingPauseWeights[i] * msPerWeight);
    }

    return result;
  }

  /// Finds the active word index at [positionMs] using binary search.
  static int findActiveWordIndex(
    List<WordBoundary> boundaries,
    int positionMs,
  ) {
    if (boundaries.isEmpty) return -1;
    var low = 0;
    var high = boundaries.length - 1;
    var best = 0;

    while (low <= high) {
      final mid = (low + high) >> 1;
      final b = boundaries[mid];
      if (positionMs < b.startMs) {
        high = mid - 1;
      } else if (positionMs > b.endMs) {
        best = mid;
        low = mid + 1;
      } else {
        return mid;
      }
    }
    return best;
  }
}
