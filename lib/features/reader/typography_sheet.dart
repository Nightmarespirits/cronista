import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/cronista_theme.dart';
import '../../state/cronista_providers.dart';

/// Typography, theme palette, margins, and karaoke highlight controls.
class TypographySheet extends ConsumerWidget {
  const TypographySheet({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(cronistaProvider).readerPrefs;
    final notifier = ref.read(cronistaProvider.notifier);
    final palette = context.palette;

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Center(
                child: Container(
                  width: 40,
                  height: 4,
                  decoration: BoxDecoration(
                    color: palette.hairline,
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
              const SizedBox(height: 18),
              Text(
                'Apariencia y Tipografía',
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),

              // 4 Curated Editorial Themes
              Row(
                children: CronistaThemeMode.values.map((mode) {
                  final p = CronistaPalette.forMode(mode);
                  final selected = prefs.themeMode == mode;
                  return Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: InkWell(
                        onTap: () => notifier.updateReaderPreferences(
                          prefs.copyWith(themeMode: mode),
                        ),
                        borderRadius: BorderRadius.circular(14),
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            vertical: 12,
                            horizontal: 6,
                          ),
                          decoration: BoxDecoration(
                            color: p.canvas,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: selected ? palette.accent : p.hairline,
                              width: selected ? 2.2 : 1,
                            ),
                          ),
                          child: Column(
                            children: [
                              Text(
                                'Aa',
                                style: TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w700,
                                  color: p.ink,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                mode.labelEs,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 10.5,
                                  color: p.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 20),

              // Font Family Picker
              Text(
                'Tipografía',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: palette.inkMuted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: ReaderFontFamily.values.map((family) {
                  final selected = prefs.fontFamily == family;
                  return ChoiceChip(
                    label: Text(family.displayName),
                    selected: selected,
                    selectedColor: palette.accentSoft,
                    onSelected: (_) => notifier.updateReaderPreferences(
                      prefs.copyWith(fontFamily: family),
                    ),
                  );
                }).toList(),
              ),

              const SizedBox(height: 18),

              // Font Size
              Row(
                children: [
                  Text(
                    'Tamaño de letra',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    '${prefs.fontSize.toStringAsFixed(0)} pt',
                    style: TextStyle(color: palette.inkMuted, fontSize: 12.5),
                  ),
                ],
              ),
              Slider(
                value: prefs.fontSize.clamp(14, 30),
                min: 14,
                max: 30,
                divisions: 16,
                onChanged: (v) => notifier.updateReaderPreferences(
                  prefs.copyWith(fontSize: v),
                ),
              ),

              // Line Height
              Row(
                children: [
                  Text(
                    'Interlineado',
                    style: TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w600,
                      color: palette.ink,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    prefs.lineHeight.toStringAsFixed(2),
                    style: TextStyle(color: palette.inkMuted, fontSize: 12.5),
                  ),
                ],
              ),
              Slider(
                value: prefs.lineHeight.clamp(1.3, 2.2),
                min: 1.3,
                max: 2.2,
                divisions: 18,
                onChanged: (v) => notifier.updateReaderPreferences(
                  prefs.copyWith(lineHeight: v),
                ),
              ),

              // Toggles
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Resaltado karaoke palabra por palabra'),
                subtitle: const Text(
                  'Ilumina cada palabra sincronizada con la voz del narrador',
                ),
                value: prefs.highlightWordLevel,
                onChanged: (v) => notifier.updateReaderPreferences(
                  prefs.copyWith(highlightWordLevel: v),
                ),
              ),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Texto justificado'),
                value: prefs.justifyText,
                onChanged: (v) => notifier.updateReaderPreferences(
                  prefs.copyWith(justifyText: v),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
