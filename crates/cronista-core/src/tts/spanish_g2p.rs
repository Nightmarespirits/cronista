use std::collections::HashMap;

/// Pure-Rust Spanish & basic English IPA Grapheme-to-Phoneme (G2P) converter
/// for Piper VITS ONNX models.
///
/// Spanish orthography is nearly 1:1 phonemic, allowing clean, completely
/// offline IPA synthesis on Android/iOS/Desktop without bundling `espeak-ng`.
pub fn text_to_ipa_phonemes(text: &str, language: &str) -> Vec<String> {
    let is_english = language.to_lowercase().starts_with("en");
    if is_english {
        english_fallback_ipa(text)
    } else {
        spanish_to_ipa(text)
    }
}

/// Converts Spanish prose into IPA phoneme symbols compatible with Piper `es_MX` / `es_ES` / `es_AR` `phoneme_id_map`.
pub fn spanish_to_ipa(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let lower = text.to_lowercase();
    let chars: Vec<char> = lower.chars().collect();
    let len = chars.len();
    let mut i = 0;

    while i < len {
        let c = chars[i];
        let next = if i + 1 < len { Some(chars[i + 1]) } else { None };
        let prev = if i > 0 { Some(chars[i - 1]) } else { None };

        // Whitespace and sentence punctuation
        if c.is_whitespace() {
            if out.last().is_some_and(|p: &String| p != " ") {
                out.push(" ".to_string());
            }
            i += 1;
            continue;
        }
        if matches!(c, ',' | '.' | ';' | ':' | '!' | '?' | '—' | '–') {
            out.push(if matches!(c, '—' | '–') { ",".to_string() } else { c.to_string() });
            i += 1;
            continue;
        }
        if matches!(c, '¡' | '¿' | '"' | '\'' | '«' | '»' | '(' | ')' | '[' | ']') {
            i += 1;
            continue;
        }

        // Accented vowels carry primary stress marker ˈ before the vowel
        match c {
            'á' => {
                out.push("ˈ".into());
                out.push("a".into());
                i += 1;
                continue;
            }
            'é' => {
                out.push("ˈ".into());
                out.push("e".into());
                i += 1;
                continue;
            }
            'í' => {
                out.push("ˈ".into());
                out.push("i".into());
                i += 1;
                continue;
            }
            'ó' => {
                out.push("ˈ".into());
                out.push("o".into());
                i += 1;
                continue;
            }
            'ú' => {
                out.push("ˈ".into());
                out.push("u".into());
                i += 1;
                continue;
            }
            'ü' => {
                out.push("u".into());
                i += 1;
                continue;
            }
            _ => {}
        }

        // Spanish digraphs
        if c == 'c' && next == Some('h') {
            out.push("t".into());
            out.push("ʃ".into());
            i += 2;
            continue;
        }
        if c == 'l' && next == Some('l') {
            out.push("ʝ".into());
            i += 2;
            continue;
        }
        if c == 'r' && next == Some('r') {
            out.push("r".into());
            i += 2;
            continue;
        }
        if c == 'q' && next == Some('u') {
            out.push("k".into());
            i += 2;
            continue;
        }
        if c == 'g' && next == Some('u') {
            let after_u = if i + 2 < len { Some(chars[i + 2]) } else { None };
            if matches!(after_u, Some('e' | 'i' | 'é' | 'í')) {
                out.push("ɡ".into());
                i += 2;
                continue;
            }
        }

        // Single Spanish graphemes
        match c {
            'a' | 'e' | 'i' | 'o' | 'u' | 'f' | 'k' | 'l' | 'm' | 'n' | 'p' | 's' | 't' => {
                out.push(c.to_string());
            }
            'b' | 'v' => {
                if prev.is_some_and(is_vowel) && next.is_some_and(is_vowel) {
                    out.push("β".into());
                } else {
                    out.push("b".into());
                }
            }
            'c' => {
                if matches!(next, Some('e' | 'i' | 'é' | 'í')) {
                    out.push("s".into());
                } else {
                    out.push("k".into());
                }
            }
            'd' => {
                if prev.is_some_and(is_vowel) && next.is_some_and(is_vowel) {
                    out.push("ð".into());
                } else {
                    out.push("d".into());
                }
            }
            'g' => {
                if matches!(next, Some('e' | 'i' | 'é' | 'í')) {
                    out.push("x".into());
                } else {
                    out.push("ɡ".into());
                }
            }
            'h' => {
                // Silent in Spanish
            }
            'j' => out.push("x".into()),
            'ñ' => out.push("ɲ".into()),
            'r' => {
                let word_initial = prev.is_none() || prev.is_some_and(|p| !p.is_alphabetic());
                if word_initial || matches!(prev, Some('l' | 'n' | 's')) {
                    out.push("r".into());
                } else {
                    out.push("ɾ".into());
                }
            }
            'w' => out.push("w".into()),
            'x' => {
                out.push("k".into());
                out.push("s".into());
            }
            'y' => {
                if next.is_none() || next.is_some_and(|n| !n.is_alphabetic()) {
                    out.push("i".into());
                } else {
                    out.push("ʝ".into());
                }
            }
            'z' => out.push("s".into()),
            _ => {}
        }

        i += 1;
    }

    out
}

/// Lightweight English fallback G2P for Piper EN models when espeak-ng is absent.
fn english_fallback_ipa(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let lower = text.to_lowercase();
    let chars: Vec<char> = lower.chars().collect();
    let mut i = 0;

    while i < chars.len() {
        let c = chars[i];
        let next = if i + 1 < chars.len() { Some(chars[i + 1]) } else { None };

        if c.is_whitespace() {
            if out.last().is_some_and(|p: &String| p != " ") {
                out.push(" ".into());
            }
            i += 1;
            continue;
        }
        if matches!(c, ',' | '.' | ';' | ':' | '!' | '?') {
            out.push(c.to_string());
            i += 1;
            continue;
        }

        if c == 't' && next == Some('h') {
            out.push("ð".into());
            i += 2;
            continue;
        }
        if c == 's' && next == Some('h') {
            out.push("ʃ".into());
            i += 2;
            continue;
        }
        if c == 'c' && next == Some('h') {
            out.push("t".into());
            out.push("ʃ".into());
            i += 2;
            continue;
        }
        if c == 'n' && next == Some('g') {
            out.push("ŋ".into());
            i += 2;
            continue;
        }
        if c == 'e' && next == Some('e') {
            out.push("i".into());
            out.push("ː".into());
            i += 2;
            continue;
        }
        if c == 'o' && next == Some('o') {
            out.push("u".into());
            out.push("ː".into());
            i += 2;
            continue;
        }

        match c {
            'a' => out.push("æ".into()),
            'e' => out.push("ɛ".into()),
            'i' => out.push("ɪ".into()),
            'o' => out.push("ɑ".into()),
            'u' => out.push("ʌ".into()),
            'c' => out.push(if matches!(next, Some('e' | 'i' | 'y')) { "s".into() } else { "k".into() }),
            'r' => out.push("ɹ".into()),
            'g' => out.push("ɡ".into()),
            'j' => {
                out.push("d".into());
                out.push("ʒ".into());
            }
            'q' => out.push("k".into()),
            'x' => {
                out.push("k".into());
                out.push("s".into());
            }
            'y' => out.push("j".into()),
            'b' | 'd' | 'f' | 'h' | 'k' | 'l' | 'm' | 'n' | 'p' | 's' | 't' | 'v' | 'w' | 'z' => {
                out.push(c.to_string());
            }
            _ => {}
        }
        i += 1;
    }

    out
}

fn is_vowel(c: char) -> bool {
    matches!(c, 'a' | 'e' | 'i' | 'o' | 'u' | 'á' | 'é' | 'í' | 'ó' | 'ú' | 'ü')
}

/// Encodes IPA symbols into Piper VITS token IDs using the model's `.onnx.json` `phoneme_id_map`.
/// Inserts BOS (`^`), inter-phoneme pad (`_`), and EOS (`$`) as required by VITS.
pub fn encode_piper_phoneme_ids(
    phonemes: &[String],
    phoneme_id_map: &HashMap<String, Vec<i64>>,
) -> Vec<i64> {
    let pad_id = phoneme_id_map
        .get("_")
        .and_then(|v| v.first().copied())
        .unwrap_or(0);
    let bos_id = phoneme_id_map
        .get("^")
        .and_then(|v| v.first().copied())
        .unwrap_or(1);
    let eos_id = phoneme_id_map
        .get("$")
        .and_then(|v| v.first().copied())
        .unwrap_or(2);

    let mut ids = Vec::with_capacity(phonemes.len() * 2 + 4);
    ids.push(bos_id);
    ids.push(pad_id);

    for sym in phonemes {
        if let Some(mapped) = phoneme_id_map.get(sym) {
            for &id in mapped {
                ids.push(id);
                ids.push(pad_id);
            }
        } else if sym == "ɡ" {
            if let Some(mapped) = phoneme_id_map.get("g") {
                for &id in mapped {
                    ids.push(id);
                    ids.push(pad_id);
                }
            }
        } else if sym == "ɾ" {
            if let Some(mapped) = phoneme_id_map.get("r") {
                for &id in mapped {
                    ids.push(id);
                    ids.push(pad_id);
                }
            }
        }
    }

    ids.push(eos_id);
    ids
}

/// Encodes IPA phoneme tokens into Kokoro-82M `input_ids` (`[0, tok_1, ..., tok_N, 0]`, max 510 tokens).
/// Uses the `model.vocab` map loaded from `tokenizer.json` (with fallback to Kokoro v1.0 IPA table).
pub fn encode_kokoro_phoneme_ids(
    phonemes: &[String],
    vocab: &HashMap<String, i64>,
) -> Vec<i64> {
    let mut ids = Vec::with_capacity(phonemes.len().min(510) + 2);
    ids.push(0); // Kokoro BOS pad token

    for sym in phonemes {
        if ids.len() >= 511 {
            break;
        }
        if let Some(&id) = vocab.get(sym) {
            ids.push(id);
        } else if sym == "g" {
            if let Some(&id) = vocab.get("ɡ") {
                ids.push(id);
            }
        } else if sym == "ɡ" {
            if let Some(&id) = vocab.get("g") {
                ids.push(id);
            }
        } else if sym == "r" {
            if let Some(&id) = vocab.get("ɾ") {
                ids.push(id);
            }
        } else {
            // Try character-by-character fallback for multi-char symbols
            for ch in sym.chars() {
                if ids.len() >= 511 {
                    break;
                }
                let key = ch.to_string();
                if let Some(&id) = vocab.get(&key) {
                    ids.push(id);
                }
            }
        }
    }

    ids.push(0); // Kokoro EOS pad token
    ids
}

