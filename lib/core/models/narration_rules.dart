import '../theme/cronista_theme.dart';

/// Custom Regex / text replacement rule for audiobook pronunciation (Moon+ Reader heritage).
class PronunciationRule {
  const PronunciationRule({
    required this.id,
    required this.pattern,
    required this.replacement,
    this.isRegex = false,
    this.caseSensitive = false,
    this.enabled = true,
  });

  final String id;
  final String pattern;
  final String replacement;
  final bool isRegex;
  final bool caseSensitive;
  final bool enabled;

  PronunciationRule copyWith({
    String? pattern,
    String? replacement,
    bool? isRegex,
    bool? caseSensitive,
    bool? enabled,
  }) {
    return PronunciationRule(
      id: id,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      isRegex: isRegex ?? this.isRegex,
      caseSensitive: caseSensitive ?? this.caseSensitive,
      enabled: enabled ?? this.enabled,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'pattern': pattern,
        'replacement': replacement,
        'isRegex': isRegex,
        'caseSensitive': caseSensitive,
        'enabled': enabled,
      };

  factory PronunciationRule.fromJson(Map<String, dynamic> json) =>
      PronunciationRule(
        id: json['id'] as String,
        pattern: json['pattern'] as String,
        replacement: json['replacement'] as String,
        isRegex: json['isRegex'] as bool? ?? false,
        caseSensitive: json['caseSensitive'] as bool? ?? false,
        enabled: json['enabled'] as bool? ?? true,
      );

  static const defaultRules = <PronunciationRule>[
    PronunciationRule(
      id: 'rule_cap',
      pattern: r'\bCap\.\s*(\d+)',
      replacement: r'Capítulo $1',
      isRegex: true,
    ),
    PronunciationRule(
      id: 'rule_pag',
      pattern: r'\b(?:pág|pags?|pp)\.\s*(\d+)',
      replacement: r'página $1',
      isRegex: true,
    ),
    PronunciationRule(
      id: 'rule_etc',
      pattern: r'\betc\.',
      replacement: 'etcétera',
      isRegex: true,
    ),
  ];
}

/// Audiobook narration behavior & text cleaning toggles.
class NarrationRules {
  const NarrationRules({
    this.skipBracketCitations = true,
    this.skipUrls = true,
    this.skipLongParentheticals = false,
    this.smartPdfCleaning = true,
    this.headingPauseMs = 750,
    this.paragraphPauseMs = 320,
    this.expandCommonAbbreviations = true,
    this.autoFollowScroll = true,
    this.customRules = PronunciationRule.defaultRules,
  });

  final bool skipBracketCitations;
  final bool skipUrls;
  final bool skipLongParentheticals;
  final bool smartPdfCleaning;
  final int headingPauseMs;
  final int paragraphPauseMs;
  final bool expandCommonAbbreviations;
  final bool autoFollowScroll;
  final List<PronunciationRule> customRules;

  NarrationRules copyWith({
    bool? skipBracketCitations,
    bool? skipUrls,
    bool? skipLongParentheticals,
    bool? smartPdfCleaning,
    int? headingPauseMs,
    int? paragraphPauseMs,
    bool? expandCommonAbbreviations,
    bool? autoFollowScroll,
    List<PronunciationRule>? customRules,
  }) {
    return NarrationRules(
      skipBracketCitations: skipBracketCitations ?? this.skipBracketCitations,
      skipUrls: skipUrls ?? this.skipUrls,
      skipLongParentheticals:
          skipLongParentheticals ?? this.skipLongParentheticals,
      smartPdfCleaning: smartPdfCleaning ?? this.smartPdfCleaning,
      headingPauseMs: headingPauseMs ?? this.headingPauseMs,
      paragraphPauseMs: paragraphPauseMs ?? this.paragraphPauseMs,
      expandCommonAbbreviations:
          expandCommonAbbreviations ?? this.expandCommonAbbreviations,
      autoFollowScroll: autoFollowScroll ?? this.autoFollowScroll,
      customRules: customRules ?? this.customRules,
    );
  }

  Map<String, dynamic> toJson() => {
        'skipBracketCitations': skipBracketCitations,
        'skipUrls': skipUrls,
        'skipLongParentheticals': skipLongParentheticals,
        'smartPdfCleaning': smartPdfCleaning,
        'headingPauseMs': headingPauseMs,
        'paragraphPauseMs': paragraphPauseMs,
        'expandCommonAbbreviations': expandCommonAbbreviations,
        'autoFollowScroll': autoFollowScroll,
        'customRules': customRules.map((r) => r.toJson()).toList(),
      };

  factory NarrationRules.fromJson(Map<String, dynamic> json) => NarrationRules(
        skipBracketCitations: json['skipBracketCitations'] as bool? ?? true,
        skipUrls: json['skipUrls'] as bool? ?? true,
        skipLongParentheticals:
            json['skipLongParentheticals'] as bool? ?? false,
        smartPdfCleaning: json['smartPdfCleaning'] as bool? ?? true,
        headingPauseMs: json['headingPauseMs'] as int? ?? 750,
        paragraphPauseMs: json['paragraphPauseMs'] as int? ?? 320,
        expandCommonAbbreviations:
            json['expandCommonAbbreviations'] as bool? ?? true,
        autoFollowScroll: json['autoFollowScroll'] as bool? ?? true,
        customRules: (json['customRules'] as List<dynamic>?)
                ?.map(
                  (e) => PronunciationRule.fromJson(e as Map<String, dynamic>),
                )
                .toList() ??
            PronunciationRule.defaultRules,
      );
}

/// Visual typography & reading layout preferences.
class ReaderPreferences {
  const ReaderPreferences({
    this.themeMode = CronistaThemeMode.ivory,
    this.fontFamily = ReaderFontFamily.editorialSerif,
    this.fontSize = 19.5,
    this.lineHeight = 1.72,
    this.horizontalPadding = 24.0,
    this.justifyText = false,
    this.highlightWordLevel = true,
  });

  final CronistaThemeMode themeMode;
  final ReaderFontFamily fontFamily;
  final double fontSize;
  final double lineHeight;
  final double horizontalPadding;
  final bool justifyText;
  final bool highlightWordLevel;

  ReaderPreferences copyWith({
    CronistaThemeMode? themeMode,
    ReaderFontFamily? fontFamily,
    double? fontSize,
    double? lineHeight,
    double? horizontalPadding,
    bool? justifyText,
    bool? highlightWordLevel,
  }) {
    return ReaderPreferences(
      themeMode: themeMode ?? this.themeMode,
      fontFamily: fontFamily ?? this.fontFamily,
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      horizontalPadding: horizontalPadding ?? this.horizontalPadding,
      justifyText: justifyText ?? this.justifyText,
      highlightWordLevel: highlightWordLevel ?? this.highlightWordLevel,
    );
  }

  Map<String, dynamic> toJson() => {
        'themeMode': themeMode.id,
        'fontFamily': fontFamily.id,
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'horizontalPadding': horizontalPadding,
        'justifyText': justifyText,
        'highlightWordLevel': highlightWordLevel,
      };

  factory ReaderPreferences.fromJson(Map<String, dynamic> json) =>
      ReaderPreferences(
        themeMode: CronistaThemeMode.fromId(json['themeMode'] as String?),
        fontFamily: ReaderFontFamily.fromId(json['fontFamily'] as String?),
        fontSize: (json['fontSize'] as num?)?.toDouble() ?? 19.5,
        lineHeight: (json['lineHeight'] as num?)?.toDouble() ?? 1.72,
        horizontalPadding:
            (json['horizontalPadding'] as num?)?.toDouble() ?? 24.0,
        justifyText: json['justifyText'] as bool? ?? false,
        highlightWordLevel: json['highlightWordLevel'] as bool? ?? true,
      );
}
