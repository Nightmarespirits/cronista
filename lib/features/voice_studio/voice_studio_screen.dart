import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/models/tts_models.dart';
import '../../core/theme/cronista_theme.dart';
import '../../state/cronista_providers.dart';
import 'pronunciation_rules_sheet.dart';

/// Flagship Voice Studio where users manage free open-source offline neural
/// voices (Kokoro-82M / Piper via sherpa_onnx), OS voices, optional ElevenLabs,
/// or any Generic OpenAI-compatible TTS API.
class VoiceStudioScreen extends ConsumerStatefulWidget {
  const VoiceStudioScreen({super.key, this.showBackButton = false});

  final bool showBackButton;

  @override
  ConsumerState<VoiceStudioScreen> createState() => _VoiceStudioScreenState();
}

class _VoiceStudioScreenState extends ConsumerState<VoiceStudioScreen> {
  final _elevenKeyCtrl = TextEditingController();
  final _genericUrlCtrl = TextEditingController();
  final _genericKeyCtrl = TextEditingController();
  final _genericModelCtrl = TextEditingController();
  final _genericVoiceEsCtrl = TextEditingController();
  final _genericVoiceEnCtrl = TextEditingController();

  bool _controllersSynced = false;
  bool _obscureKeys = true;
  bool _testingVoice = false;
  bool _loadingElevenVoices = false;

  @override
  void dispose() {
    _elevenKeyCtrl.dispose();
    _genericUrlCtrl.dispose();
    _genericKeyCtrl.dispose();
    _genericModelCtrl.dispose();
    _genericVoiceEsCtrl.dispose();
    _genericVoiceEnCtrl.dispose();
    super.dispose();
  }

  void _syncControllers(TtsConfiguration cfg) {
    if (_controllersSynced) return;
    _controllersSynced = true;
    _elevenKeyCtrl.text = cfg.elevenLabsApiKey;
    _genericUrlCtrl.text = cfg.genericBaseUrl;
    _genericKeyCtrl.text = cfg.genericApiKey;
    _genericModelCtrl.text = cfg.genericModel;
    _genericVoiceEsCtrl.text = cfg.genericVoiceEs;
    _genericVoiceEnCtrl.text = cfg.genericVoiceEn;
  }

  Future<void> _testVoice(String lang) async {
    setState(() => _testingVoice = true);
    try {
      await ref
          .read(cronistaProvider.notifier)
          .engine
          .testActiveVoice(language: lang);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.toString()),
            behavior: SnackBarBehavior.floating,
            backgroundColor: Colors.red.shade800,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _testingVoice = false);
    }
  }

  Future<void> _saveElevenLabs() async {
    final cfg = ref.read(cronistaProvider).ttsConfig;
    await ref.read(cronistaProvider.notifier).updateTtsConfig(
          cfg.copyWith(elevenLabsApiKey: _elevenKeyCtrl.text.trim()),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Configuración de ElevenLabs guardada.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  Future<void> _syncElevenLabsVoices() async {
    await _saveElevenLabs();
    setState(() => _loadingElevenVoices = true);
    try {
      final voices =
          await ref.read(cronistaProvider.notifier).fetchElevenLabsVoices();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('${voices.length} voces cargadas desde ElevenLabs.'),
          behavior: SnackBarBehavior.floating,
        ),
      );
    } finally {
      if (mounted) setState(() => _loadingElevenVoices = false);
    }
  }

  Future<void> _saveGenericApi() async {
    final cfg = ref.read(cronistaProvider).ttsConfig;
    await ref.read(cronistaProvider.notifier).updateTtsConfig(
          cfg.copyWith(
            genericBaseUrl: _genericUrlCtrl.text.trim(),
            genericApiKey: _genericKeyCtrl.text.trim(),
            genericModel: _genericModelCtrl.text.trim(),
            genericVoiceEs: _genericVoiceEsCtrl.text.trim(),
            genericVoiceEn: _genericVoiceEnCtrl.text.trim(),
          ),
        );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Proveedor genérico guardado.'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(cronistaProvider);
    final notifier = ref.read(cronistaProvider.notifier);
    final palette = context.palette;
    final cfg = state.ttsConfig;

    _syncControllers(cfg);

    return Scaffold(
      backgroundColor: palette.canvas,
      appBar: widget.showBackButton
          ? AppBar(
              title: Text(
                'Estudio de Voz',
                style: GoogleFonts.newsreader(fontWeight: FontWeight.w600),
              ),
            )
          : null,
      body: SafeArea(
        bottom: false,
        child: ListView(
          physics: const BouncingScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 120),
          children: [
            if (!widget.showBackButton) ...[
              Text(
                'Estudio de Voz',
                style: GoogleFonts.newsreader(
                  fontSize: 30,
                  fontWeight: FontWeight.w600,
                  letterSpacing: -0.5,
                  color: palette.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Open source gratuito por defecto · Conecta ElevenLabs o cualquier API cuando quieras.',
                style: TextStyle(fontSize: 13.5, color: palette.inkMuted),
              ),
              const SizedBox(height: 18),
            ],

            // Quick Preview Strip
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: palette.surfaceElevated,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: palette.hairline),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.record_voice_over_rounded,
                        size: 18,
                        color: palette.accent,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Motor activo: ${cfg.activeProvider.title}',
                          style: TextStyle(
                            fontSize: 13.5,
                            fontWeight: FontWeight.w700,
                            color: palette.ink,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed:
                              _testingVoice ? null : () => _testVoice('es'),
                          style: FilledButton.styleFrom(
                            backgroundColor: palette.accent,
                            foregroundColor: palette.brightness == Brightness.dark
                                ? const Color(0xFF14110E)
                                : Colors.white,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: _testingVoice
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Probar Español'),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed:
                              _testingVoice ? null : () => _testVoice('en'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: palette.ink,
                            side: BorderSide(color: palette.hairline),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Test English'),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),

            const SizedBox(height: 22),

            // Provider Selector Cards
            Text(
              'MOTORES DE SÍNTESIS',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: palette.inkSubtle,
              ),
            ),
            const SizedBox(height: 10),

            ...TtsProviderKind.values.map((kind) {
              final selected = cfg.activeProvider == kind;
              final badgeText = switch (kind) {
                TtsProviderKind.sherpaLocal => 'OPEN SOURCE · \$0',
                TtsProviderKind.systemNative => 'GRATIS · 0 MB',
                TtsProviderKind.elevenLabs => 'OPCIONAL · ESTUDIO',
                TtsProviderKind.openaiCompatible => 'GENÉRICO · API',
              };
              final icon = switch (kind) {
                TtsProviderKind.sherpaLocal => Icons.memory_rounded,
                TtsProviderKind.systemNative => Icons.phone_android_rounded,
                TtsProviderKind.elevenLabs => Icons.auto_awesome_rounded,
                TtsProviderKind.openaiCompatible => Icons.hub_outlined,
              };

              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: InkWell(
                  onTap: () => notifier.updateTtsConfig(
                    cfg.copyWith(activeProvider: kind),
                  ),
                  borderRadius: BorderRadius.circular(18),
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 180),
                    padding: const EdgeInsets.all(15),
                    decoration: BoxDecoration(
                      color: selected
                          ? palette.accentSoft
                          : palette.surfaceElevated,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: selected ? palette.accent : palette.hairline,
                        width: selected ? 1.8 : 1,
                      ),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: selected ? palette.accent : palette.surface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            icon,
                            size: 20,
                            color: selected
                                ? (palette.brightness == Brightness.dark
                                    ? const Color(0xFF14110E)
                                    : Colors.white)
                                : palette.inkMuted,
                          ),
                        ),
                        const SizedBox(width: 14),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      kind.title,
                                      style: TextStyle(
                                        fontSize: 14.5,
                                        fontWeight: FontWeight.w700,
                                        color: palette.ink,
                                      ),
                                    ),
                                  ),
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 7,
                                      vertical: 3,
                                    ),
                                    decoration: BoxDecoration(
                                      color: palette.surface,
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      badgeText,
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 9,
                                        fontWeight: FontWeight.w700,
                                        color: selected
                                            ? palette.accent
                                            : palette.inkMuted,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                kind.subtitle,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            }),

            const SizedBox(height: 12),

            // Context-specific configuration panel for the active provider
            if (cfg.activeProvider == TtsProviderKind.sherpaLocal)
              _buildSherpaLocalPanel(state, notifier),

            if (cfg.activeProvider == TtsProviderKind.systemNative)
              _buildSystemVoicesPanel(state, notifier),

            if (cfg.activeProvider == TtsProviderKind.elevenLabs)
              _buildElevenLabsPanel(state, notifier),

            if (cfg.activeProvider == TtsProviderKind.openaiCompatible)
              _buildGenericApiPanel(state, notifier),

            const SizedBox(height: 22),

            // Pronunciation Rules & Audiobook Cache Cards
            Text(
              'PRODUCCIÓN DE AUDIOLIBRO',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.0,
                color: palette.inkSubtle,
              ),
            ),
            const SizedBox(height: 10),

            Card(
              child: ListTile(
                onTap: () {
                  showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => const PronunciationRulesSheet(),
                  );
                },
                leading: Icon(Icons.spellcheck_rounded, color: palette.accent),
                title: const Text(
                  'Reglas de pronunciación y limpieza',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                subtitle: Text(
                  '${state.narrationRules.customRules.where((r) => r.enabled).length} reglas Regex activas · Saltar citas y URLs',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
              ),
            ),

            const SizedBox(height: 10),

            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(Icons.bolt_rounded, color: palette.accent, size: 20),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Caché de audio local y Pre-generación',
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w600,
                              color: palette.ink,
                            ),
                          ),
                        ),
                        Switch.adaptive(
                          value: cfg.enableAudioCache,
                          onChanged: (v) => notifier.updateTtsConfig(
                            cfg.copyWith(enableAudioCache: v),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Guarda cada frase narrada para retroceder al instante y evitar gastar créditos repetidos en APIs externas.',
                      style: TextStyle(fontSize: 12, color: palette.inkMuted),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Text(
                          '${state.cacheStats.entryCount} fragmentos · ${state.cacheStats.formattedSize}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11.5,
                            color: palette.inkSubtle,
                          ),
                        ),
                        const Spacer(),
                        TextButton(
                          onPressed: state.cacheStats.entryCount == 0
                              ? null
                              : () async {
                                  await notifier.clearAudioCache();
                                  if (context.mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      const SnackBar(
                                        content: Text('Caché de audio vaciado.'),
                                        behavior: SnackBarBehavior.floating,
                                      ),
                                    );
                                  }
                                },
                          child: const Text('Limpiar caché'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSherpaLocalPanel(
    CronistaState state,
    CronistaController notifier,
  ) {
    final palette = context.palette;
    final cfg = state.ttsConfig;
    final activeDownload = state.activeDownload;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Paquetes Neuronales Open Source (Offline)',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Descarga un modelo ONNX una sola vez en tu teléfono y narra sin internet y sin pagar suscripciones.',
              style: TextStyle(fontSize: 12.5, color: palette.inkMuted),
            ),
            const SizedBox(height: 14),
            ...LocalVoicePack.catalog.map((pack) {
              final installed = state.installedLocalPackIds.contains(pack.id);
              final isSelected = cfg.sherpaPackId == pack.id;
              final isDownloadingThis = activeDownload?.packId == pack.id;

              return Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isSelected ? palette.accentSoft : palette.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(
                    color: isSelected ? palette.accent : palette.hairline,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pack.name,
                                style: TextStyle(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: palette.ink,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                '${pack.engineLabel} · ${pack.accent} · ~${pack.sizeMb} MB · ${pack.license}',
                                style: TextStyle(
                                  fontSize: 11.5,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        if (installed)
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              FilledButton(
                                onPressed: () => notifier.updateTtsConfig(
                                  cfg.copyWith(
                                    activeProvider: TtsProviderKind.sherpaLocal,
                                    sherpaPackId: pack.id,
                                  ),
                                ),
                                style: FilledButton.styleFrom(
                                  backgroundColor:
                                      isSelected ? palette.accent : palette.ink,
                                  visualDensity: VisualDensity.compact,
                                ),
                                child: Text(isSelected ? 'Activo' : 'Usar'),
                              ),
                              IconButton(
                                tooltip: 'Eliminar modelo',
                                onPressed: () =>
                                    notifier.deleteLocalVoicePack(pack),
                                icon: Icon(
                                  Icons.delete_outline_rounded,
                                  size: 18,
                                  color: palette.inkMuted,
                                ),
                              ),
                            ],
                          )
                        else
                          OutlinedButton.icon(
                            onPressed: activeDownload != null
                                ? null
                                : () async {
                                    try {
                                      await notifier
                                          .downloadLocalVoicePack(pack);
                                    } catch (e) {
                                      if (mounted) {
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(e.toString()),
                                            backgroundColor:
                                                Colors.red.shade800,
                                            behavior: SnackBarBehavior.floating,
                                          ),
                                        );
                                      }
                                    }
                                  },
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                            ),
                            icon: const Icon(Icons.download_rounded, size: 16),
                            label: const Text('Descargar'),
                          ),
                      ],
                    ),
                    if (isDownloadingThis) ...[
                      const SizedBox(height: 10),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(
                          value: activeDownload!.progress,
                          color: palette.accent,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        activeDownload.statusLabel,
                        style: TextStyle(
                          fontSize: 11,
                          color: palette.inkMuted,
                        ),
                      ),
                    ],
                    if (pack.speakers.isNotEmpty && isSelected) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: pack.speakers.map((sp) {
                          final activeSpeaker = cfg.sherpaSpeakerId == sp.sid;
                          return ChoiceChip(
                            label: Text(
                              sp.name,
                              style: const TextStyle(fontSize: 11.5),
                            ),
                            selected: activeSpeaker,
                            selectedColor: palette.accentSoft,
                            onSelected: (_) => notifier.updateTtsConfig(
                              cfg.copyWith(sherpaSpeakerId: sp.sid),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
          ],
        ),
      ),
    );
  }

  Widget _buildSystemVoicesPanel(
    CronistaState state,
    CronistaController notifier,
  ) {
    final palette = context.palette;
    final cfg = state.ttsConfig;
    final esVoices = state.systemVoices
        .where((v) => v.languageGroup == 'es')
        .toList();
    final enVoices = state.systemVoices
        .where((v) => v.languageGroup == 'en')
        .toList();

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Voces del Sistema (Español e Inglés)',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Funciona al instante sin descargas ni cuenta. Ideal mientras descargas un paquete neuronal local.',
              style: TextStyle(fontSize: 12.5, color: palette.inkMuted),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              initialValue: esVoices.any((v) => v.id == cfg.systemVoiceEs)
                  ? cfg.systemVoiceEs
                  : '',
              decoration: const InputDecoration(
                labelText: 'Voz en Español',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Predeterminada del dispositivo (es)'),
                ),
                ...esVoices.map(
                  (v) => DropdownMenuItem(
                    value: v.id,
                    child: Text(
                      '${v.name} (${v.language})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (val) => notifier.updateTtsConfig(
                cfg.copyWith(systemVoiceEs: val ?? ''),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: enVoices.any((v) => v.id == cfg.systemVoiceEn)
                  ? cfg.systemVoiceEn
                  : '',
              decoration: const InputDecoration(
                labelText: 'English Voice',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem(
                  value: '',
                  child: Text('Device Default (en-US)'),
                ),
                ...enVoices.map(
                  (v) => DropdownMenuItem(
                    value: v.id,
                    child: Text(
                      '${v.name} (${v.language})',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: (val) => notifier.updateTtsConfig(
                cfg.copyWith(systemVoiceEn: val ?? ''),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildElevenLabsPanel(
    CronistaState state,
    CronistaController notifier,
  ) {
    final palette = context.palette;
    final cfg = state.ttsConfig;
    final voices = state.elevenLabsVoices;
    final currentVoiceValid = voices.any((v) => v.id == cfg.elevenLabsVoiceId);

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Conexión Nativa ElevenLabs',
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      color: palette.ink,
                    ),
                  ),
                ),
                Icon(Icons.verified_rounded, size: 18, color: palette.accent),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Usa /with-timestamps para resaltado karaoke exacto y contexto prosódico entre frases (previous_text / next_text).',
              style: TextStyle(fontSize: 12, color: palette.inkMuted),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _elevenKeyCtrl,
              obscureText: _obscureKeys,
              decoration: InputDecoration(
                labelText: 'ElevenLabs API Key',
                hintText: 'sk_...',
                border: const OutlineInputBorder(),
                suffixIcon: IconButton(
                  onPressed: () =>
                      setState(() => _obscureKeys = !_obscureKeys),
                  icon: Icon(
                    _obscureKeys ? Icons.visibility_off : Icons.visibility,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: cfg.elevenLabsModelId,
              decoration: const InputDecoration(
                labelText: 'Modelo',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(
                  value: 'eleven_multilingual_v2',
                  child: Text('Eleven Multilingual v2 (Mejor para audiolibros ES/EN)'),
                ),
                DropdownMenuItem(
                  value: 'eleven_flash_v2_5',
                  child: Text('Eleven Flash v2.5 (Ultrabaja latencia · 50% créditos)'),
                ),
                DropdownMenuItem(
                  value: 'eleven_v3',
                  child: Text('Eleven v3 (Expresividad cinematográfica)'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  notifier.updateTtsConfig(cfg.copyWith(elevenLabsModelId: v));
                }
              },
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue:
                  currentVoiceValid ? cfg.elevenLabsVoiceId : voices.first.id,
              decoration: const InputDecoration(
                labelText: 'Voz de narración',
                border: OutlineInputBorder(),
              ),
              items: voices
                  .map(
                    (v) => DropdownMenuItem(
                      value: v.id,
                      child: Text(
                        v.name,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (id) {
                if (id == null) return;
                final picked = voices.firstWhere((v) => v.id == id);
                notifier.updateTtsConfig(
                  cfg.copyWith(
                    elevenLabsVoiceId: picked.id,
                    elevenLabsVoiceName: picked.name,
                  ),
                );
              },
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Text(
                  'Estabilidad (${cfg.elevenLabsStability.toStringAsFixed(2)})',
                  style: const TextStyle(fontSize: 12.5),
                ),
                Expanded(
                  child: Slider(
                    value: cfg.elevenLabsStability,
                    onChanged: (v) => notifier.updateTtsConfig(
                      cfg.copyWith(elevenLabsStability: v),
                    ),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                Text(
                  'Expresividad (${cfg.elevenLabsStyle.toStringAsFixed(2)})',
                  style: const TextStyle(fontSize: 12.5),
                ),
                Expanded(
                  child: Slider(
                    value: cfg.elevenLabsStyle,
                    onChanged: (v) => notifier.updateTtsConfig(
                      cfg.copyWith(elevenLabsStyle: v),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    onPressed: _saveElevenLabs,
                    child: const Text('Guardar clave'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed:
                        _loadingElevenVoices ? null : _syncElevenLabsVoices,
                    icon: _loadingElevenVoices
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 17),
                    label: const Text('Mis voces'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGenericApiPanel(
    CronistaState state,
    CronistaController notifier,
  ) {
    final palette = context.palette;
    final cfg = state.ttsConfig;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Conector Universal OpenAI-Compatible',
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
                color: palette.ink,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Compatible con servidores open source en tu PC (Kokoro-FastAPI, Qwen3-TTS, Chatterbox, Speaches) o APIs cloud (OpenAI, DeepInfra, OpenRouter).',
              style: TextStyle(fontSize: 12, color: palette.inkMuted),
            ),
            const SizedBox(height: 12),

            // 1-Tap Quick Presets
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: GenericApiPreset.presets.map((preset) {
                return ActionChip(
                  avatar: Icon(
                    preset.requiresKey ? Icons.cloud_outlined : Icons.dns_outlined,
                    size: 15,
                  ),
                  label: Text(
                    preset.name,
                    style: const TextStyle(fontSize: 11.5),
                  ),
                  onPressed: () async {
                    await notifier.applyGenericPreset(preset);
                    _genericUrlCtrl.text = preset.baseUrl;
                    _genericModelCtrl.text = preset.model;
                    _genericVoiceEsCtrl.text = preset.defaultVoiceEs;
                    _genericVoiceEnCtrl.text = preset.defaultVoiceEn;
                  },
                );
              }).toList(),
            ),

            const SizedBox(height: 14),
            TextField(
              controller: _genericUrlCtrl,
              decoration: const InputDecoration(
                labelText: 'Base URL (POST {url}/audio/speech)',
                hintText: 'http://192.168.1.100:8880/v1',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _genericKeyCtrl,
              obscureText: _obscureKeys,
              decoration: const InputDecoration(
                labelText: 'API Key (opcional para servidores locales)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _genericModelCtrl,
              decoration: const InputDecoration(
                labelText: 'Modelo',
                hintText: 'kokoro / qwen3-tts-1.7b / gpt-4o-mini-tts',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _genericVoiceEsCtrl,
                    decoration: const InputDecoration(
                      labelText: 'Voz Español',
                      hintText: 'ef_dora',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _genericVoiceEnCtrl,
                    decoration: const InputDecoration(
                      labelText: 'English Voice',
                      hintText: 'af_heart',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              initialValue: cfg.genericResponseFormat,
              decoration: const InputDecoration(
                labelText: 'Formato de audio',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'mp3', child: Text('MP3 (Menor consumo)')),
                DropdownMenuItem(
                  value: 'wav',
                  child: Text('WAV (Sin pérdida · Permite exportar capítulo)'),
                ),
              ],
              onChanged: (v) {
                if (v != null) {
                  notifier.updateTtsConfig(
                    cfg.copyWith(genericResponseFormat: v),
                  );
                }
              },
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _saveGenericApi,
                child: const Text('Guardar proveedor genérico'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
