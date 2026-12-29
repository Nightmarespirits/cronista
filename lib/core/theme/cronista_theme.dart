import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Curated editorial reading themes for Cronista.
enum CronistaThemeMode {
  ivory('marfil', 'Papel Marfil', 'Ivory Paper'),
  sepia('sepia', 'Pergamino', 'Warm Sepia'),
  midnight('nocturna', 'Tinta Nocturna', 'Midnight Ink'),
  oled('oled', 'OLED Puro', 'Pure OLED');

  const CronistaThemeMode(this.id, this.labelEs, this.labelEn);
  final String id;
  final String labelEs;
  final String labelEn;

  static CronistaThemeMode fromId(String? id) {
    return CronistaThemeMode.values.firstWhere(
      (mode) => mode.id == id,
      orElse: () => CronistaThemeMode.ivory,
    );
  }
}

/// Editorial font families available inside the reader canvas.
enum ReaderFontFamily {
  editorialSerif('newsreader', 'Editorial Serif'),
  literarySerif('literata', 'Literata Clásica'),
  humanistSans('jakarta', 'Sans Moderna'),
  mono('mono', 'Monoespaciada');

  const ReaderFontFamily(this.id, this.displayName);
  final String id;
  final String displayName;

  static ReaderFontFamily fromId(String? id) {
    return ReaderFontFamily.values.firstWhere(
      (f) => f.id == id,
      orElse: () => ReaderFontFamily.editorialSerif,
    );
  }
}

/// Semantic color tokens for Cronista's reading surfaces and chrome.
@immutable
class CronistaPalette extends ThemeExtension<CronistaPalette> {
  const CronistaPalette({
    required this.canvas,
    required this.surface,
    required this.surfaceElevated,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.accent,
    required this.accentSoft,
    required this.sentenceHighlight,
    required this.wordHighlight,
    required this.wordHighlightText,
    required this.hairline,
    required this.success,
    required this.warning,
    required this.brightness,
  });

  final Color canvas;
  final Color surface;
  final Color surfaceElevated;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color accent;
  final Color accentSoft;
  final Color sentenceHighlight;
  final Color wordHighlight;
  final Color wordHighlightText;
  final Color hairline;
  final Color success;
  final Color warning;
  final Brightness brightness;

  static const ivory = CronistaPalette(
    canvas: Color(0xFFF8F5EE),
    surface: Color(0xFFEEE9DE),
    surfaceElevated: Color(0xFFFFFFFF),
    ink: Color(0xFF1C1917),
    inkMuted: Color(0xFF57534E),
    inkSubtle: Color(0xFF8A837A),
    accent: Color(0xFFB45309),
    accentSoft: Color(0x22B45309),
    sentenceHighlight: Color(0x18B45309),
    wordHighlight: Color(0x45D97706),
    wordHighlightText: Color(0xFF1C1917),
    hairline: Color(0x1E1C1917),
    success: Color(0xFF15803D),
    warning: Color(0xFFB45309),
    brightness: Brightness.light,
  );

  static const sepia = CronistaPalette(
    canvas: Color(0xFFF0E6D2),
    surface: Color(0xFFE5D7BC),
    surfaceElevated: Color(0xFFF7EFE0),
    ink: Color(0xFF2B2118),
    inkMuted: Color(0xFF5C4B3B),
    inkSubtle: Color(0xFF85725F),
    accent: Color(0xFF9A4D12),
    accentSoft: Color(0x249A4D12),
    sentenceHighlight: Color(0x1B9A4D12),
    wordHighlight: Color(0x4AC26D1F),
    wordHighlightText: Color(0xFF23180F),
    hairline: Color(0x222B2118),
    success: Color(0xFF166534),
    warning: Color(0xFF9A4D12),
    brightness: Brightness.light,
  );

  static const midnight = CronistaPalette(
    canvas: Color(0xFF121519),
    surface: Color(0xFF1B2026),
    surfaceElevated: Color(0xFF232931),
    ink: Color(0xFFE8E4DC),
    inkMuted: Color(0xFFA6A198),
    inkSubtle: Color(0xFF75726B),
    accent: Color(0xFFE09145),
    accentSoft: Color(0x28E09145),
    sentenceHighlight: Color(0x1CE09145),
    wordHighlight: Color(0x52E09145),
    wordHighlightText: Color(0xFFFFFBF2),
    hairline: Color(0x1FE8E4DC),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFF59E0B),
    brightness: Brightness.dark,
  );

  static const oled = CronistaPalette(
    canvas: Color(0xFF000000),
    surface: Color(0xFF101214),
    surfaceElevated: Color(0xFF181B1F),
    ink: Color(0xFFDFDCD4),
    inkMuted: Color(0xFF949088),
    inkSubtle: Color(0xFF66635D),
    accent: Color(0xFFE59A4B),
    accentSoft: Color(0x2AE59A4B),
    sentenceHighlight: Color(0x1EE59A4B),
    wordHighlight: Color(0x58E59A4B),
    wordHighlightText: Color(0xFFFFFFFF),
    hairline: Color(0x22FFFFFF),
    success: Color(0xFF4ADE80),
    warning: Color(0xFFFBBF24),
    brightness: Brightness.dark,
  );

  static CronistaPalette forMode(CronistaThemeMode mode) {
    return switch (mode) {
      CronistaThemeMode.ivory => ivory,
      CronistaThemeMode.sepia => sepia,
      CronistaThemeMode.midnight => midnight,
      CronistaThemeMode.oled => oled,
    };
  }

  @override
  CronistaPalette copyWith({
    Color? canvas,
    Color? surface,
    Color? surfaceElevated,
    Color? ink,
    Color? inkMuted,
    Color? inkSubtle,
    Color? accent,
    Color? accentSoft,
    Color? sentenceHighlight,
    Color? wordHighlight,
    Color? wordHighlightText,
    Color? hairline,
    Color? success,
    Color? warning,
    Brightness? brightness,
  }) {
    return CronistaPalette(
      canvas: canvas ?? this.canvas,
      surface: surface ?? this.surface,
      surfaceElevated: surfaceElevated ?? this.surfaceElevated,
      ink: ink ?? this.ink,
      inkMuted: inkMuted ?? this.inkMuted,
      inkSubtle: inkSubtle ?? this.inkSubtle,
      accent: accent ?? this.accent,
      accentSoft: accentSoft ?? this.accentSoft,
      sentenceHighlight: sentenceHighlight ?? this.sentenceHighlight,
      wordHighlight: wordHighlight ?? this.wordHighlight,
      wordHighlightText: wordHighlightText ?? this.wordHighlightText,
      hairline: hairline ?? this.hairline,
      success: success ?? this.success,
      warning: warning ?? this.warning,
      brightness: brightness ?? this.brightness,
    );
  }

  @override
  CronistaPalette lerp(ThemeExtension<CronistaPalette>? other, double t) {
    if (other is! CronistaPalette) return this;
    return CronistaPalette(
      canvas: Color.lerp(canvas, other.canvas, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceElevated: Color.lerp(surfaceElevated, other.surfaceElevated, t)!,
      ink: Color.lerp(ink, other.ink, t)!,
      inkMuted: Color.lerp(inkMuted, other.inkMuted, t)!,
      inkSubtle: Color.lerp(inkSubtle, other.inkSubtle, t)!,
      accent: Color.lerp(accent, other.accent, t)!,
      accentSoft: Color.lerp(accentSoft, other.accentSoft, t)!,
      sentenceHighlight:
          Color.lerp(sentenceHighlight, other.sentenceHighlight, t)!,
      wordHighlight: Color.lerp(wordHighlight, other.wordHighlight, t)!,
      wordHighlightText:
          Color.lerp(wordHighlightText, other.wordHighlightText, t)!,
      hairline: Color.lerp(hairline, other.hairline, t)!,
      success: Color.lerp(success, other.success, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      brightness: t < 0.5 ? brightness : other.brightness,
    );
  }
}

/// Builds a complete Material 3 ThemeData tuned for Cronista's tactile literary look.
class CronistaTheme {
  static ThemeData build(CronistaThemeMode mode) {
    final palette = CronistaPalette.forMode(mode);
    final isDark = palette.brightness == Brightness.dark;

    final colorScheme = ColorScheme(
      brightness: palette.brightness,
      primary: palette.accent,
      onPrimary: isDark ? const Color(0xFF14110E) : Colors.white,
      secondary: palette.inkMuted,
      onSecondary: palette.canvas,
      error: isDark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
      onError: Colors.white,
      surface: palette.surfaceElevated,
      onSurface: palette.ink,
      surfaceContainerHighest: palette.surface,
      outline: palette.hairline,
    );

    final baseTextTheme =
        (isDark ? ThemeData.dark().textTheme : ThemeData.light().textTheme)
            .apply(
      fontFamily: GoogleFonts.plusJakartaSans().fontFamily,
      bodyColor: palette.ink,
      displayColor: palette.ink,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: palette.brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: palette.canvas,
      textTheme: baseTextTheme.copyWith(
        displaySmall: GoogleFonts.newsreader(
          fontSize: 30,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.5,
          color: palette.ink,
        ),
        headlineMedium: GoogleFonts.newsreader(
          fontSize: 24,
          fontWeight: FontWeight.w500,
          letterSpacing: -0.3,
          color: palette.ink,
        ),
        headlineSmall: GoogleFonts.newsreader(
          fontSize: 20,
          fontWeight: FontWeight.w500,
          color: palette.ink,
        ),
        titleMedium: GoogleFonts.plusJakartaSans(
          fontSize: 16,
          fontWeight: FontWeight.w600,
          color: palette.ink,
        ),
        bodyMedium: GoogleFonts.plusJakartaSans(
          fontSize: 14,
          height: 1.5,
          color: palette.ink,
        ),
        labelMedium: GoogleFonts.plusJakartaSans(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          letterSpacing: 0.3,
          color: palette.inkMuted,
        ),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.canvas,
        foregroundColor: palette.ink,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: palette.surfaceElevated,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: palette.hairline, width: 1),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.hairline,
        thickness: 1,
        space: 1,
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.surfaceElevated,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
        ),
      ),
      sliderTheme: SliderThemeData(
        activeTrackColor: palette.accent,
        inactiveTrackColor: palette.hairline,
        thumbColor: palette.accent,
        overlayColor: palette.accentSoft,
        trackHeight: 3,
      ),
      extensions: [palette],
    );
  }

  /// Resolves the reader prose TextStyle based on the user's typography settings.
  static TextStyle readerProseStyle({
    required ReaderFontFamily family,
    required double fontSize,
    required double lineHeight,
    required Color color,
    FontWeight fontWeight = FontWeight.w400,
    FontStyle fontStyle = FontStyle.normal,
  }) {
    return switch (family) {
      ReaderFontFamily.editorialSerif => GoogleFonts.newsreader(
          fontSize: fontSize,
          height: lineHeight,
          color: color,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
        ),
      ReaderFontFamily.literarySerif => GoogleFonts.literata(
          fontSize: fontSize,
          height: lineHeight,
          color: color,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
        ),
      ReaderFontFamily.humanistSans => GoogleFonts.plusJakartaSans(
          fontSize: fontSize,
          height: lineHeight,
          color: color,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
        ),
      ReaderFontFamily.mono => GoogleFonts.jetBrainsMono(
          fontSize: fontSize - 1,
          height: lineHeight,
          color: color,
          fontWeight: fontWeight,
          fontStyle: fontStyle,
        ),
    };
  }
}

extension CronistaPaletteContext on BuildContext {
  CronistaPalette get palette =>
      Theme.of(this).extension<CronistaPalette>() ?? CronistaPalette.ivory;
}
