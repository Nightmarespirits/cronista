import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/cronista_theme.dart';
import '../../state/cronista_providers.dart';

/// Narration filters & custom Regex pronunciation dictionary (Moon+ heritage).
class PronunciationRulesSheet extends ConsumerStatefulWidget {
  const PronunciationRulesSheet({super.key});

  @override
  ConsumerState<PronunciationRulesSheet> createState() =>
      _PronunciationRulesSheetState();
}

class _PronunciationRulesSheetState
    extends ConsumerState<PronunciationRulesSheet> {
  final _patternCtrl = TextEditingController();
  final _replacementCtrl = TextEditingController();
  bool _isRegex = false;

  @override
  void dispose() {
    _patternCtrl.dispose();
    _replacementCtrl.dispose();
    super.dispose();
  }

  Future<void> _addRule() async {
    if (_patternCtrl.text.trim().isEmpty) return;
    await ref.read(cronistaProvider.notifier).addPronunciationRule(
          pattern: _patternCtrl.text,
          replacement: _replacementCtrl.text,
          isRegex: _isRegex,
        );
    _patternCtrl.clear();
    _replacementCtrl.clear();
    setState(() => _isRegex = false);
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(cronistaProvider).narrationRules;
    final notifier = ref.read(cronistaProvider.notifier);
    final palette = context.palette;

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.of(context).viewInsets.bottom,
        ),
        child: SizedBox(
          height: MediaQuery.of(context).size.height * 0.78,
          child: Column(
            children: [
              const SizedBox(height: 12),
              Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: palette.hairline,
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(22, 16, 22, 8),
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Text(
                    'Limpieza y Pronunciación',
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                ),
              ),
              Expanded(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(22, 4, 22, 24),
                  children: [
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Omitir citas y notas [1]'),
                      subtitle: const Text(
                        'Evita leer corchetes bibliográficos en libros y PDFs',
                      ),
                      value: rules.skipBracketCitations,
                      onChanged: (v) => notifier.updateNarrationRules(
                        rules.copyWith(skipBracketCitations: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Omitir enlaces (URLs)'),
                      value: rules.skipUrls,
                      onChanged: (v) => notifier.updateNarrationRules(
                        rules.copyWith(skipUrls: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Omitir paréntesis extensos'),
                      value: rules.skipLongParentheticals,
                      onChanged: (v) => notifier.updateNarrationRules(
                        rules.copyWith(skipLongParentheticals: v),
                      ),
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Expandir abreviaturas (Dr., Sr., Cap.)'),
                      value: rules.expandCommonAbbreviations,
                      onChanged: (v) => notifier.updateNarrationRules(
                        rules.copyWith(expandCommonAbbreviations: v),
                      ),
                    ),
                    const Divider(height: 28),
                    Text(
                      'Diccionario de Reemplazos',
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: palette.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _patternCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Texto o Regex',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _replacementCtrl,
                            decoration: const InputDecoration(
                              labelText: 'Pronunciar como',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        FilterChip(
                          label: const Text('Usar Regex'),
                          selected: _isRegex,
                          onSelected: (v) => setState(() => _isRegex = v),
                        ),
                        const Spacer(),
                        FilledButton.icon(
                          onPressed: _addRule,
                          icon: const Icon(Icons.add_rounded, size: 18),
                          label: const Text('Agregar regla'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    ...rules.customRules.map((rule) {
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          dense: true,
                          leading: Checkbox(
                            value: rule.enabled,
                            onChanged: (_) =>
                                notifier.togglePronunciationRule(rule.id),
                          ),
                          title: Text(
                            '${rule.pattern}  →  ${rule.replacement}',
                            style: GoogleFonts.jetBrainsMono(fontSize: 12.5),
                          ),
                          subtitle: Text(
                            rule.isRegex ? 'Expresión regular' : 'Texto exacto',
                            style: const TextStyle(fontSize: 11),
                          ),
                          trailing: IconButton(
                            onPressed: () =>
                                notifier.deletePronunciationRule(rule.id),
                            icon: const Icon(Icons.close_rounded, size: 18),
                          ),
                        ),
                      );
                    }),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
