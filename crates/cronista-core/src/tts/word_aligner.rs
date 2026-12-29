use regex::Regex;
use std::sync::OnceLock;

use crate::models::WordBoundary;

/// Converts ElevenLabs character-level alignment arrays into exact [WordBoundary] items.
pub fn from_elevenlabs_alignment(
    characters: &[String],
    starts_sec: &[f64],
    ends_sec: &[f64],
) -> Vec<WordBoundary> {
    if characters.is_empty()
        || characters.len() != starts_sec.len()
        || characters.len() != ends_sec.len()
    {
        return Vec::new();
    }

    let mut boundaries = Vec::new();
    let mut in_word = false;
    let mut word_start_char = 0usize;
    let mut word_start_ms = 0u64;
    let mut word_end_ms = 0u64;
    let mut buf = String::new();

    for (i, ch) in characters.iter().enumerate() {
        let is_word_char = ch
            .chars()
            .any(|c| c.is_alphanumeric() || matches!(c, '\'' | '’' | '-'));

        if is_word_char {
            if !in_word {
                in_word = true;
                word_start_char = i;
                word_start_ms = (starts_sec[i].max(0.0) * 1000.0).round() as u64;
                buf.clear();
            }
            buf.push_str(ch);
            word_end_ms = (ends_sec[i].max(0.0) * 1000.0).round() as u64;
        } else if in_word {
            boundaries.push(WordBoundary {
                word: buf.clone(),
                char_start: word_start_char,
                char_end: i,
                start_ms: word_start_ms,
                end_ms: word_end_ms.max(word_start_ms + 20),
            });
            in_word = false;
        }
    }

    if in_word {
        boundaries.push(WordBoundary {
            word: buf,
            char_start: word_start_char,
            char_end: characters.len(),
            start_ms: word_start_ms,
            end_ms: word_end_ms.max(word_start_ms + 20),
        });
    }

    boundaries
}

/// Estimates natural word timings across `total_duration_ms` using Spanish/English
/// syllable weights and punctuation pause weights.
pub fn estimate_word_boundaries(text: &str, total_duration_ms: u64) -> Vec<WordBoundary> {
    if text.trim().is_empty() || total_duration_ms == 0 {
        return Vec::new();
    }

    static WORD_RE: OnceLock<Regex> = OnceLock::new();
    static VOWEL_RE: OnceLock<Regex> = OnceLock::new();

    let word_re = WORD_RE.get_or_init(|| {
        Regex::new(r"[\p{L}\p{N}]+(?:['’\-][\p{L}\p{N}]+)*").unwrap()
    });
    let vowel_re = VOWEL_RE.get_or_init(|| {
        Regex::new(r"[aeiouáéíóúüAEIOUÁÉÍÓÚÜyY]+").unwrap()
    });

    // Map byte offsets to Unicode char offsets so JS UTF-16/char slicing matches accurately.
    let mut byte_to_char: Vec<(usize, usize)> = text
        .char_indices()
        .enumerate()
        .map(|(c_idx, (b_idx, _))| (b_idx, c_idx))
        .collect();
    byte_to_char.push((text.len(), text.chars().count()));

    let lookup_char = |byte_idx: usize| -> usize {
        byte_to_char
            .binary_search_by_key(&byte_idx, |&(b, _)| b)
            .map(|i| byte_to_char[i].1)
            .unwrap_or(0)
    };

    let matches: Vec<(String, usize, usize, usize, usize)> = word_re
        .find_iter(text)
        .map(|m| {
            (
                m.as_str().to_string(),
                m.start(),
                m.end(),
                lookup_char(m.start()),
                lookup_char(m.end()),
            )
        })
        .collect();

    if matches.is_empty() {
        return Vec::new();
    }

    let mut weights = Vec::with_capacity(matches.len());
    let mut pauses = Vec::with_capacity(matches.len());

    for (i, (word, _, byte_end, _, _)) in matches.iter().enumerate() {
        let syllables = vowel_re.find_iter(word).count().max(1) as f64;
        let weight = 0.45 + (syllables * 0.85) + (word.chars().count() as f64 * 0.08);
        weights.push(weight);

        let next_byte_start = if i + 1 < matches.len() {
            matches[i + 1].1
        } else {
            text.len()
        };
        let gap = &text[*byte_end..next_byte_start];
        let pause = if gap.contains(['.', '!', '?', '…']) {
            1.6
        } else if gap.contains([';', ':', '—']) {
            1.1
        } else if gap.contains(',') {
            0.75
        } else {
            0.15
        };
        pauses.push(pause);
    }

    let total_weight: f64 = weights.iter().sum::<f64>() + pauses.iter().sum::<f64>();
    if total_weight <= 0.0 {
        return Vec::new();
    }

    let ms_per_weight = total_duration_ms as f64 / total_weight;
    let mut cursor: f64 = 0.0;
    let mut out = Vec::with_capacity(matches.len());

    for (i, (word, _, _, char_start, char_end)) in matches.into_iter().enumerate() {
        let start_ms = cursor.round() as u64;
        let dur = weights[i] * ms_per_weight;
        let end_ms = (cursor + dur).round() as u64;

        out.push(WordBoundary {
            word,
            char_start,
            char_end,
            start_ms,
            end_ms: end_ms.max(start_ms + 25),
        });
        cursor += dur + (pauses[i] * ms_per_weight);
    }

    out
}
