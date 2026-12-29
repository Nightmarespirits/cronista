import '../models/narration_rules.dart';

/// Pre-processes sentence text before sending it to a TTS engine so narration
/// sounds natural like a professionally produced audiobook.
class AudiobookTextNormalizer {
  static final RegExp _bracketCitations =
      RegExp(r'\[\s*(?:\d+(?:\s*[-–,]\s*\d+)*|nota\s*\d+|cita\s*\d+)\s*\]',
          caseSensitive: false);
  static final RegExp _urlPattern =
      RegExp(r'https?://\S+|www\.\S+', caseSensitive: false);
  static final RegExp _longParenthetical = RegExp(r'\([^()]{45,}\)');

  /// Transforms raw display text into clean speakable text according to [rules].
  static String normalizeForSpeech(
    String input, {
    required NarrationRules rules,
    required String language,
  }) {
    var text = input;

    if (rules.skipUrls) {
      text = text.replaceAll(_urlPattern, '');
    }

    if (rules.skipBracketCitations) {
      text = text.replaceAll(_bracketCitations, '');
    }

    if (rules.skipLongParentheticals) {
      text = text.replaceAll(_longParenthetical, '');
    }

    if (rules.expandCommonAbbreviations) {
      text = _expandAbbreviations(text, language);
    }

    // Apply user's custom Regex / literal pronunciation rules.
    for (final rule in rules.customRules) {
      if (!rule.enabled || rule.pattern.trim().isEmpty) continue;
      try {
        if (rule.isRegex) {
          final reg = RegExp(
            rule.pattern,
            caseSensitive: rule.caseSensitive,
          );
          text = text.replaceAllMapped(reg, (match) {
            var out = rule.replacement;
            for (var g = 1; g <= match.groupCount; g++) {
              out = out.replaceAll('\$$g', match.group(g) ?? '');
            }
            return out;
          });
        } else {
          final reg = RegExp(
            RegExp.escape(rule.pattern),
            caseSensitive: rule.caseSensitive,
          );
          text = text.replaceAll(reg, rule.replacement);
        }
      } catch (_) {
        // Ignore malformed user regexes gracefully so narration never crashes.
      }
    }

    // Clean typographic quirks that trip up open-source TTS engines.
    text = text
        .replaceAll('—', ', ')
        .replaceAll('–', ', ')
        .replaceAll('«', '"')
        .replaceAll('»', '"')
        .replaceAll(RegExp(r'\s+([,.;:!?])'), r'$1')
        .replaceAll(RegExp(r'\s{2,}'), ' ')
        .trim();

    return text;
  }

  static String _expandAbbreviations(String text, String language) {
    final isSpanish = language.toLowerCase().startsWith('es');
    if (isSpanish) {
      return text
          .replaceAll(RegExp(r'\bSr\.\s*'), 'Señor ')
          .replaceAll(RegExp(r'\bSra\.\s*'), 'Señora ')
          .replaceAll(RegExp(r'\bSrta\.\s*'), 'Señorita ')
          .replaceAll(RegExp(r'\bDr\.\s*'), 'Doctor ')
          .replaceAll(RegExp(r'\bDra\.\s*'), 'Doctora ')
          .replaceAll(RegExp(r'\bProf\.\s*'), 'Profesor ')
          .replaceAll(RegExp(r'\bUd\.\s*'), 'Usted ')
          .replaceAll(RegExp(r'\bUds\.\s*'), 'Ustedes ')
          .replaceAll(RegExp(r'\bp\.\s*ej\.'), 'por ejemplo');
    } else {
      return text
          .replaceAll(RegExp(r'\bMr\.\s*'), 'Mister ')
          .replaceAll(RegExp(r'\bMrs\.\s*'), 'Missus ')
          .replaceAll(RegExp(r'\bDr\.\s*'), 'Doctor ')
          .replaceAll(RegExp(r'\bProf\.\s*'), 'Professor ')
          .replaceAll(RegExp(r'\be\.g\.\s*', caseSensitive: false),
              'for example, ')
          .replaceAll(
              RegExp(r'\bi\.e\.\s*', caseSensitive: false), 'that is, ');
    }
  }
}
