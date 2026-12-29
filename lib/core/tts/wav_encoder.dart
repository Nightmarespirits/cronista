import 'dart:typed_data';

/// Pure-Dart RIFF/WAVE encoder for local ONNX synthesis and audiobook export.
class WavEncoder {
  /// Encodes mono Float32 samples in `[-1.0, 1.0]` into a standard 16-bit PCM WAV.
  static Uint8List encodeFloat32Mono({
    required Float32List samples,
    required int sampleRate,
  }) {
    final numSamples = samples.length;
    final dataSize = numSamples * 2;
    final fileSize = 44 + dataSize;
    final bytes = Uint8List(fileSize);
    final view = ByteData.view(bytes.buffer);

    // RIFF header
    _writeAscii(bytes, 0, 'RIFF');
    view.setUint32(4, 36 + dataSize, Endian.little);
    _writeAscii(bytes, 8, 'WAVE');

    // fmt chunk
    _writeAscii(bytes, 12, 'fmt ');
    view.setUint32(16, 16, Endian.little); // PCM fmt chunk size
    view.setUint16(20, 1, Endian.little); // AudioFormat = 1 (PCM)
    view.setUint16(22, 1, Endian.little); // NumChannels = 1 (Mono)
    view.setUint32(24, sampleRate, Endian.little);
    view.setUint32(28, sampleRate * 2, Endian.little); // ByteRate
    view.setUint16(32, 2, Endian.little); // BlockAlign
    view.setUint16(34, 16, Endian.little); // BitsPerSample

    // data chunk
    _writeAscii(bytes, 36, 'data');
    view.setUint32(40, dataSize, Endian.little);

    var offset = 44;
    for (var i = 0; i < numSamples; i++) {
      final clamped = samples[i].clamp(-1.0, 1.0);
      final pcm16 = (clamped * 32767.0).round().clamp(-32768, 32767);
      view.setInt16(offset, pcm16, Endian.little);
      offset += 2;
    }

    return bytes;
  }

  /// Computes duration in milliseconds from a WAV buffer header if valid,
  /// otherwise returns null.
  static int? parseWavDurationMs(Uint8List bytes) {
    if (bytes.length < 44) return null;
    final header = String.fromCharCodes(bytes.sublist(0, 4));
    if (header != 'RIFF') return null;

    final view = ByteData.view(
      bytes.buffer,
      bytes.offsetInBytes,
      bytes.lengthInBytes,
    );
    final byteRate = view.getUint32(28, Endian.little);
    if (byteRate <= 0) return null;

    final dataSize = bytes.length - 44;
    return ((dataSize / byteRate) * 1000).round();
  }

  /// Concatenates multiple compatible 16-bit mono WAV chunks with an optional
  /// silence gap between sentences (for chapter audiobook export).
  static Uint8List? concatenateWavChunks(
    List<Uint8List> chunks, {
    int gapMs = 260,
  }) {
    final validChunks = chunks.where((c) => c.length > 44).toList();
    if (validChunks.isEmpty) return null;

    final firstView = ByteData.view(
      validChunks.first.buffer,
      validChunks.first.offsetInBytes,
      validChunks.first.lengthInBytes,
    );
    final sampleRate = firstView.getUint32(24, Endian.little);
    final gapSamples = ((sampleRate * gapMs) / 1000).round();
    final gapBytes = Uint8List(gapSamples * 2);

    var totalPcmBytes = 0;
    for (var i = 0; i < validChunks.length; i++) {
      totalPcmBytes += validChunks[i].length - 44;
      if (i + 1 < validChunks.length) {
        totalPcmBytes += gapBytes.length;
      }
    }

    final out = Uint8List(44 + totalPcmBytes);
    final outView = ByteData.view(out.buffer);
    _writeAscii(out, 0, 'RIFF');
    outView.setUint32(4, 36 + totalPcmBytes, Endian.little);
    _writeAscii(out, 8, 'WAVE');
    _writeAscii(out, 12, 'fmt ');
    outView.setUint32(16, 16, Endian.little);
    outView.setUint16(20, 1, Endian.little);
    outView.setUint16(22, 1, Endian.little);
    outView.setUint32(24, sampleRate, Endian.little);
    outView.setUint32(28, sampleRate * 2, Endian.little);
    outView.setUint16(32, 2, Endian.little);
    outView.setUint16(34, 16, Endian.little);
    _writeAscii(out, 36, 'data');
    outView.setUint32(40, totalPcmBytes, Endian.little);

    var offset = 44;
    for (var i = 0; i < validChunks.length; i++) {
      final pcm = validChunks[i].sublist(44);
      out.setRange(offset, offset + pcm.length, pcm);
      offset += pcm.length;
      if (i + 1 < validChunks.length) {
        out.setRange(offset, offset + gapBytes.length, gapBytes);
        offset += gapBytes.length;
      }
    }

    return out;
  }

  static void _writeAscii(Uint8List target, int offset, String value) {
    for (var i = 0; i < value.length; i++) {
      target[offset + i] = value.codeUnitAt(i);
    }
  }
}
