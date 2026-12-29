import '../models/tts_models.dart';

/// Exception thrown by a [TtsProvider] with user-friendly Spanish diagnostics.
class TtsProviderException implements Exception {
  const TtsProviderException(this.message, {this.statusCode, this.cause});

  final String message;
  final int? statusCode;
  final Object? cause;

  @override
  String toString() =>
      statusCode != null ? 'TtsProviderException($statusCode): $message' : message;
}

/// Pluggable interface implemented by every TTS engine in Cronista
/// (Open-Source Local ONNX, ElevenLabs, Generic OpenAI-Compatible, System OS).
abstract class TtsProvider {
  TtsProviderKind get kind;
  String get displayName;
  TtsProviderCapabilities get capabilities;

  /// Lists voices available for this provider (optionally filtered by language).
  Future<List<VoiceProfile>> listVoices({String? language});

  /// Synthesizes audio bytes + word alignment for a single sentence.
  /// Providers that speak directly through OS channels (like [SystemTtsProvider])
  /// may throw [UnsupportedError] and be driven via direct streaming playback.
  Future<SynthesisResult> synthesize(SynthesisRequest request);

  /// Stable cache fingerprint for the current voice/model configuration so
  /// cached audiobook segments never collide when switching voices.
  String cacheNamespace(SynthesisRequest request);

  Future<void> dispose() async {}
}
