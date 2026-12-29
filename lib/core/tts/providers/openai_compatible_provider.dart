import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../models/tts_models.dart';
import '../tts_provider.dart';
import '../wav_encoder.dart';
import '../word_aligner.dart';

/// Generic OpenAI-compatible TTS provider (`POST {baseUrl}/audio/speech`).
///
/// Works seamlessly with self-hosted open-source servers (`Kokoro-FastAPI`,
/// `Qwen3-TTS`, `Chatterbox`, `Speaches/Piper`, `LiteLLM`) as well as commercial
/// cloud APIs (`OpenAI TTS`, `DeepInfra`, `OpenRouter`, `Groq`, Azure proxies).
class OpenAiCompatibleProvider implements TtsProvider {
  OpenAiCompatibleProvider({
    required this.baseUrl,
    required this.model,
    this.apiKey = '',
    this.responseFormat = 'mp3',
    http.Client? client,
  }) : _client = client ?? http.Client();

  final String baseUrl;
  final String model;
  final String apiKey;
  final String responseFormat;
  final http.Client _client;

  @override
  TtsProviderKind get kind => TtsProviderKind.openaiCompatible;

  @override
  String get displayName => 'API Genérica ($model)';

  @override
  TtsProviderCapabilities get capabilities => const TtsProviderCapabilities(
        offline: false,
        freeOpenSource: true,
        nativeWordTimestamps: false,
        supportsProsodyContext: false,
        supportsAudioCache: true,
        supportsExport: true,
      );

  @override
  String cacheNamespace(SynthesisRequest request) =>
      'openai_compat::${_normalizedBaseUrl()}::$model::${request.voiceId}::$responseFormat';

  String _normalizedBaseUrl() {
    var url = baseUrl.trim();
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  Uri _speechEndpoint() {
    final base = _normalizedBaseUrl();
    if (base.endsWith('/audio/speech')) {
      return Uri.parse(base);
    }
    return Uri.parse('$base/audio/speech');
  }

  @override
  Future<List<VoiceProfile>> listVoices({String? language}) async {
    // Try optional `{baseUrl}/audio/voices` (supported by Kokoro-FastAPI & Speaches).
    final base = _normalizedBaseUrl();
    if (base.isNotEmpty) {
      try {
        final headers = <String, String>{'Accept': 'application/json'};
        if (apiKey.trim().isNotEmpty) {
          headers['Authorization'] = 'Bearer ${apiKey.trim()}';
        }
        final res = await _client
            .get(Uri.parse('$base/audio/voices'), headers: headers)
            .timeout(const Duration(seconds: 6));
        if (res.statusCode == 200) {
          final parsed = jsonDecode(res.body);
          final rawVoices = parsed is Map
              ? (parsed['voices'] as List<dynamic>? ?? const [])
              : (parsed is List ? parsed : const []);
          if (rawVoices.isNotEmpty) {
            return rawVoices.map((entry) {
              final id = entry is String
                  ? entry
                  : (entry as Map<String, dynamic>)['id']?.toString() ??
                      entry['name']?.toString() ??
                      '';
              return VoiceProfile(
                id: id,
                name: id,
                language: id.startsWith('e') ? 'es' : 'en',
                providerKind: TtsProviderKind.openaiCompatible,
              );
            }).where((v) => v.id.isNotEmpty).toList();
          }
        }
      } catch (_) {
        // Fallback to standard OpenAI / Kokoro preset voices.
      }
    }

    return const [
      VoiceProfile(
        id: 'ef_dora',
        name: 'ef_dora (Kokoro Español)',
        language: 'es',
        providerKind: TtsProviderKind.openaiCompatible,
        gender: 'Femenina',
      ),
      VoiceProfile(
        id: 'em_alex',
        name: 'em_alex (Kokoro Español)',
        language: 'es',
        providerKind: TtsProviderKind.openaiCompatible,
        gender: 'Masculina',
      ),
      VoiceProfile(
        id: 'af_heart',
        name: 'af_heart (Kokoro English)',
        language: 'en',
        providerKind: TtsProviderKind.openaiCompatible,
        gender: 'Female',
      ),
      VoiceProfile(
        id: 'sage',
        name: 'sage (OpenAI Multilingual)',
        language: 'es',
        providerKind: TtsProviderKind.openaiCompatible,
      ),
      VoiceProfile(
        id: 'nova',
        name: 'nova (OpenAI Multilingual)',
        language: 'en',
        providerKind: TtsProviderKind.openaiCompatible,
      ),
    ];
  }

  @override
  Future<SynthesisResult> synthesize(SynthesisRequest request) async {
    final base = _normalizedBaseUrl();
    if (base.isEmpty) {
      throw const TtsProviderException(
        'Configura la URL base del servidor TTS compatible con OpenAI en Estudio de Voz.',
      );
    }

    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'audio/*',
    };
    if (apiKey.trim().isNotEmpty) {
      headers['Authorization'] = 'Bearer ${apiKey.trim()}';
    }

    final body = jsonEncode({
      'model': model.trim().isEmpty ? 'kokoro' : model.trim(),
      'input': request.text,
      'voice': request.voiceId.trim().isEmpty ? 'ef_dora' : request.voiceId.trim(),
      'response_format': responseFormat,
      'speed': request.speed.clamp(0.5, 2.5),
    });

    final http.Response response;
    try {
      response = await _client
          .post(_speechEndpoint(), headers: headers, body: body)
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw TtsProviderException(
        'No se pudo conectar con $base. Verifica la dirección del servidor o red local.',
        cause: e,
      );
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw TtsProviderException(
        'El proveedor devolvió HTTP ${response.statusCode}: ${_shortBody(response.body)}',
        statusCode: response.statusCode,
      );
    }

    final audioBytes = response.bodyBytes;
    if (audioBytes.isEmpty) {
      throw const TtsProviderException(
        'El servidor TTS devolvió un audio vacío.',
      );
    }

    final contentType = response.headers['content-type'] ?? '';
    final isWav = responseFormat == 'wav' || contentType.contains('wav');
    final mimeType = isWav
        ? 'audio/wav'
        : (responseFormat == 'opus' ? 'audio/ogg' : 'audio/mpeg');

    final wavMs = isWav ? WavEncoder.parseWavDurationMs(audioBytes) : null;
    final durationMs = wavMs ??
        ((audioBytes.length / 16000.0) * 1000).round().clamp(350, 600000);

    final boundaries = WordAligner.estimateBoundaries(
      text: request.text,
      totalDurationMs: durationMs,
    );

    return SynthesisResult(
      audioBytes: audioBytes,
      mimeType: mimeType,
      durationMs: durationMs,
      wordBoundaries: boundaries,
      fromCache: false,
      hasNativeAlignment: false,
    );
  }

  static String _shortBody(String body) {
    final trimmed = body.trim();
    return trimmed.length > 140 ? '${trimmed.substring(0, 140)}...' : trimmed;
  }

  @override
  Future<void> dispose() async {
    _client.close();
  }
}
