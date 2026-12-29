import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import '../../models/tts_models.dart';
import '../tts_provider.dart';
import '../word_aligner.dart';

/// Native ElevenLabs TTS adapter unlocking audiobook-grade features:
/// - `/v1/text-to-speech/{voiceId}/with-timestamps` for exact character/word sync
/// - `previous_text` & `next_text` conditioning for seamless prosodic continuity
/// - Dynamic fetching of the user's ElevenLabs voice library
class ElevenLabsProvider implements TtsProvider {
  ElevenLabsProvider({
    required this.apiKey,
    this.modelId = 'eleven_multilingual_v2',
    this.stability = 0.50,
    this.similarityBoost = 0.75,
    this.style = 0.15,
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String apiKey;
  final String modelId;
  final double stability;
  final double similarityBoost;
  final double style;
  final http.Client _client;

  static const _baseUrl = 'https://api.elevenlabs.io/v1';

  static const List<VoiceProfile> defaultMultilingualVoices = [
    VoiceProfile(
      id: 'EXAVITQu4vr4xnSDxMaL',
      name: 'Sarah · Narradora Cálida',
      language: 'es',
      providerKind: TtsProviderKind.elevenLabs,
      accent: 'Multilingüe (ES/EN)',
      gender: 'Femenina',
      description: 'Voz suave y editorial ideal para narrativa y ensayos.',
    ),
    VoiceProfile(
      id: 'JBFqnCBsd6RMkjVDRZzb',
      name: 'George · Narrador Clásico',
      language: 'es',
      providerKind: TtsProviderKind.elevenLabs,
      accent: 'Multilingüe (ES/EN)',
      gender: 'Masculina',
      description: 'Tono grave y pausado tipo audiolibro de estudio.',
    ),
    VoiceProfile(
      id: 'pNInz6obpgDQGcFmaJgB',
      name: 'Adam · Documental',
      language: 'en',
      providerKind: TtsProviderKind.elevenLabs,
      accent: 'Multilingüe (EN/ES)',
      gender: 'Masculina',
      description: 'Dicción clara y enérgica para no ficción y biografías.',
    ),
    VoiceProfile(
      id: '21m00Tcm4TlvDq8ikWAM',
      name: 'Rachel · Relato Íntimo',
      language: 'en',
      providerKind: TtsProviderKind.elevenLabs,
      accent: 'Multilingüe (EN/ES)',
      gender: 'Femenina',
      description: 'Natural y expresiva en diálogos y ficción contemporánea.',
    ),
  ];

  @override
  TtsProviderKind get kind => TtsProviderKind.elevenLabs;

  @override
  String get displayName => 'ElevenLabs ($modelId)';

  @override
  TtsProviderCapabilities get capabilities => const TtsProviderCapabilities(
        offline: false,
        freeOpenSource: false,
        nativeWordTimestamps: true,
        supportsProsodyContext: true,
        supportsAudioCache: true,
        supportsExport: true,
      );

  @override
  String cacheNamespace(SynthesisRequest request) =>
      'elevenlabs::$modelId::${request.voiceId}::${stability.toStringAsFixed(2)}::${style.toStringAsFixed(2)}';

  @override
  Future<List<VoiceProfile>> listVoices({String? language}) async {
    if (apiKey.trim().isEmpty) {
      return defaultMultilingualVoices;
    }

    try {
      final response = await _client
          .get(
            Uri.parse('$_baseUrl/voices'),
            headers: {
              'xi-api-key': apiKey.trim(),
              'Accept': 'application/json',
            },
          )
          .timeout(const Duration(seconds: 12));

      if (response.statusCode != 200) {
        return defaultMultilingualVoices;
      }

      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final voices = (data['voices'] as List<dynamic>? ?? const []);
      if (voices.isEmpty) return defaultMultilingualVoices;

      return voices.map((raw) {
        final v = raw as Map<String, dynamic>;
        final labels = v['labels'] as Map<String, dynamic>? ?? const {};
        return VoiceProfile(
          id: v['voice_id'] as String? ?? '',
          name: v['name'] as String? ?? 'Voz ElevenLabs',
          language: (labels['language'] as String?) ?? 'es',
          providerKind: TtsProviderKind.elevenLabs,
          accent: labels['accent'] as String?,
          gender: labels['gender'] as String?,
          description: labels['description'] as String?,
        );
      }).where((v) => v.id.isNotEmpty).toList();
    } catch (_) {
      return defaultMultilingualVoices;
    }
  }

  @override
  Future<SynthesisResult> synthesize(SynthesisRequest request) async {
    final key = apiKey.trim();
    if (key.isEmpty) {
      throw const TtsProviderException(
        'Falta tu API Key de ElevenLabs. Configúrala en Estudio de Voz o cambia al motor Open Source gratuito.',
      );
    }

    final voiceId = request.voiceId.trim().isEmpty
        ? defaultMultilingualVoices.first.id
        : request.voiceId.trim();

    final uri = Uri.parse(
      '$_baseUrl/text-to-speech/$voiceId/with-timestamps?output_format=mp3_44100_128',
    );

    final payload = <String, dynamic>{
      'text': request.text,
      'model_id': modelId,
      'voice_settings': {
        'stability': stability.clamp(0.0, 1.0),
        'similarity_boost': similarityBoost.clamp(0.0, 1.0),
        'style': style.clamp(0.0, 1.0),
        'use_speaker_boost': true,
      },
    };

    // Prosodic continuity across sentences (audiobook secret weapon).
    final prev = request.previousText?.trim();
    if (prev != null && prev.isNotEmpty) {
      payload['previous_text'] =
          prev.length > 180 ? prev.substring(prev.length - 180) : prev;
    }
    final next = request.nextText?.trim();
    if (next != null && next.isNotEmpty) {
      payload['next_text'] = next.length > 180 ? next.substring(0, 180) : next;
    }

    final http.Response response;
    try {
      response = await _client
          .post(
            uri,
            headers: {
              'xi-api-key': key,
              'Content-Type': 'application/json',
              'Accept': 'application/json',
            },
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw TtsProviderException(
        'No se pudo conectar con ElevenLabs. Verifica tu conexión a internet.',
        cause: e,
      );
    }

    if (response.statusCode == 401) {
      throw const TtsProviderException(
        'API Key de ElevenLabs inválida o sin permisos.',
        statusCode: 401,
      );
    }
    if (response.statusCode == 429) {
      throw const TtsProviderException(
        'Límite de cuota o peticiones excedido en ElevenLabs.',
        statusCode: 429,
      );
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TtsProviderException(
        'Error de ElevenLabs (${response.statusCode}): ${_extractErrorDetail(response.body)}',
        statusCode: response.statusCode,
      );
    }

    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final audioBase64 = decoded['audio_base64'] as String?;
    if (audioBase64 == null || audioBase64.isEmpty) {
      throw const TtsProviderException(
        'ElevenLabs devolvió una respuesta sin datos de audio.',
      );
    }

    final Uint8List audioBytes = base64Decode(audioBase64);
    final alignment = decoded['alignment'] as Map<String, dynamic>?;
    var boundaries = alignment != null
        ? WordAligner.fromElevenLabsAlignment(
            originalText: request.text,
            alignment: alignment,
          )
        : <WordBoundary>[];

    final hasNativeAlignment = boundaries.isNotEmpty;
    final durationMs = hasNativeAlignment
        ? boundaries.last.endMs
        : _estimateMp3DurationMs(audioBytes.length, bitrateKbps: 128);

    if (!hasNativeAlignment) {
      boundaries = WordAligner.estimateBoundaries(
        text: request.text,
        totalDurationMs: durationMs,
      );
    }

    return SynthesisResult(
      audioBytes: audioBytes,
      mimeType: 'audio/mpeg',
      durationMs: durationMs,
      wordBoundaries: boundaries,
      fromCache: false,
      hasNativeAlignment: hasNativeAlignment,
    );
  }

  static int _estimateMp3DurationMs(int byteLength, {int bitrateKbps = 128}) {
    final bytesPerSecond = (bitrateKbps * 1000) / 8;
    return ((byteLength / bytesPerSecond) * 1000).round().clamp(300, 600000);
  }

  static String _extractErrorDetail(String body) {
    try {
      final parsed = jsonDecode(body) as Map<String, dynamic>;
      final detail = parsed['detail'];
      if (detail is Map && detail['message'] != null) {
        return detail['message'].toString();
      }
      if (detail != null) return detail.toString();
    } catch (_) {}
    return body.length > 140 ? '${body.substring(0, 140)}...' : body;
  }

  @override
  Future<void> dispose() async {
    _client.close();
  }
}
