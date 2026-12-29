/// Pure-Rust RIFF/WAVE encoder and multi-chunk audiobook chapter concatenator.
pub fn encode_float32_mono_wav(samples: &[f32], sample_rate: u32) -> Vec<u8> {
    let data_size = (samples.len() * 2) as u32;
    let mut out = Vec::with_capacity(44 + data_size as usize);

    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data_size).to_le_bytes());
    out.extend_from_slice(b"WAVE");

    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes()); // PCM fmt chunk size
    out.extend_from_slice(&1u16.to_le_bytes()); // PCM format
    out.extend_from_slice(&1u16.to_le_bytes()); // Mono
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes()); // Byte rate
    out.extend_from_slice(&2u16.to_le_bytes()); // Block align
    out.extend_from_slice(&16u16.to_le_bytes()); // Bits per sample

    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_size.to_le_bytes());

    for &sample in samples {
        let clamped = sample.clamp(-1.0, 1.0);
        let pcm16 = (clamped * 32767.0).round().clamp(-32768.0, 32767.0) as i16;
        out.extend_from_slice(&pcm16.to_le_bytes());
    }

    out
}

/// Parses exact duration in milliseconds from a standard PCM WAV header.
pub fn parse_wav_duration_ms(bytes: &[u8]) -> Option<u64> {
    if bytes.len() < 44 || &bytes[0..4] != b"RIFF" || &bytes[8..12] != b"WAVE" {
        return None;
    }
    let byte_rate = u32::from_le_bytes([bytes[28], bytes[29], bytes[30], bytes[31]]);
    if byte_rate == 0 {
        return None;
    }
    let data_size = (bytes.len() - 44) as f64;
    Some(((data_size / byte_rate as f64) * 1000.0).round() as u64)
}

/// Concatenates compatible 16-bit mono WAV chunks with natural silence gaps
/// between sentences for offline audiobook chapter export.
pub fn concatenate_wav_chunks(chunks: &[Vec<u8>], gap_ms: u32) -> Option<Vec<u8>> {
    let valid: Vec<&[u8]> = chunks
        .iter()
        .filter(|c| c.len() > 44 && &c[0..4] == b"RIFF")
        .map(|c| c.as_slice())
        .collect();
    if valid.is_empty() {
        return None;
    }

    let first = valid[0];
    let sample_rate = u32::from_le_bytes([first[24], first[25], first[26], first[27]]);
    let gap_samples = ((sample_rate as u64 * gap_ms as u64) / 1000) as usize;
    let gap_bytes = vec![0u8; gap_samples * 2];

    let mut total_pcm: usize = 0;
    for (i, chunk) in valid.iter().enumerate() {
        total_pcm += chunk.len() - 44;
        if i + 1 < valid.len() {
            total_pcm += gap_bytes.len();
        }
    }

    let data_size = total_pcm as u32;
    let mut out = Vec::with_capacity(44 + total_pcm);
    out.extend_from_slice(b"RIFF");
    out.extend_from_slice(&(36 + data_size).to_le_bytes());
    out.extend_from_slice(b"WAVE");
    out.extend_from_slice(b"fmt ");
    out.extend_from_slice(&16u32.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&1u16.to_le_bytes());
    out.extend_from_slice(&sample_rate.to_le_bytes());
    out.extend_from_slice(&(sample_rate * 2).to_le_bytes());
    out.extend_from_slice(&2u16.to_le_bytes());
    out.extend_from_slice(&16u16.to_le_bytes());
    out.extend_from_slice(b"data");
    out.extend_from_slice(&data_size.to_le_bytes());

    for (i, chunk) in valid.iter().enumerate() {
        out.extend_from_slice(&chunk[44..]);
        if i + 1 < valid.len() {
            out.extend_from_slice(&gap_bytes);
        }
    }

    Some(out)
}
