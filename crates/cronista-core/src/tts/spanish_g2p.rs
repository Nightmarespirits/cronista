use std::collections::HashMap;

/// Unstressed Spanish function words (clitics, articles, prepositions, conjunctions)
/// that do not carry primary lexical stress `ˈ` in connected audiobook prosody.
const UNSTRESSED_SPANISH_WORDS: &[&str] = &[
    "el", "la", "los", "las", "un", "una", "de", "del", "al", "a", "en", "con", "por", "para",
    "sin", "que", "se", "me", "te", "le", "les", "lo", "nos", "os", "su", "sus", "mi", "mis",
    "tu", "tus", "y", "e", "o", "u", "ni", "si", "mas",
];

/// Pure-Rust Spanish & basic English IPA Grapheme-to-Phoneme (G2P) converter
/// for Kokoro-82M and Piper VITS ONNX models.
///
/// Applies RAE phonological stress rules (`ˈ` on agudas/llanas/esdrújulas) and
/// prosodic punctuation pauses completely offline without bundling `espeak-ng`.
pub fn text_to_ipa_phonemes(text: &str, language: &str) -> Vec<String> {
    let is_english = language.to_lowercase().starts_with("en");
    if is_english {
        english_fallback_ipa(text)
    } else {
        spanish_to_ipa(text)
    }
}

/// Converts Spanish prose into IPA phoneme symbols compatible with Kokoro-82M and Piper VITS.
pub fn spanish_to_ipa(text: &str) -> Vec<String> {
    let mut out: Vec<String> = Vec::new();
    let lower = text.to_lowercase();
    let chars: Vec<char> = lower.chars().collect();
    let len = chars.len();
    let mut i = 0;

    while i < len {
        let c = chars[i];

        if c.is_whitespace() {
            push_space(&mut out);
            i += 1;
            continue;
        }

        // Sentence and prosodic pause punctuation (including parentheses & em-dashes)
        if matches!(c, ',' | '.' | ';' | ':' | '!' | '?' | '…') {
            trim_trailing_space(&mut out);
            out.push(c.to_string());
            i += 1;
            continue;
        }
        if matches!(c, '—' | '–' | '(' | ')') {
            trim_trailing_space(&mut out);
            if out
                .last()
                .is_some_and(|p| !matches!(p.as_str(), "," | "." | ";" | ":" | "!" | "?"))
            {
                out.push(",".to_string());
                out.push(" ".to_string());
            }
            i += 1;
            continue;
        }
        if matches!(c, '¡' | '¿' | '"' | '\'' | '’' | '«' | '»' | '“' | '”' | '[' | ']') {
            i += 1;
            continue;
        }

        // Collect a contiguous alphabetic word so we can compute exact Spanish lexical stress
        if c.is_alphabetic() {
            let start = i;
            while i < len && chars[i].is_alphabetic() {
                i += 1;
            }
            let word_chars = &chars[start..i];
            let word_str: String = word_chars.iter().collect();
            let word_ipa = spanish_word_to_ipa(word_chars, &word_str);
            out.extend(word_ipa);
            continue;
        }

        i += 1;
    }

    trim_trailing_space(&mut out);
    out
}

fn push_space(out: &mut Vec<String>) {
    if out.last().is_some_and(|p| p != " ") {
        out.push(" ".to_string());
    }
}

fn trim_trailing_space(out: &mut Vec<String>) {
    while out.last().is_some_and(|p| p == " ") {
        out.pop();
    }
}

/// Computes which character index in `word` receives primary Spanish stress `ˈ`.
/// IMPORTANT: Kokoro-82M & Piper VITS are trained on `espeak-ng` IPA where `ˈ` is placed
/// IMMEDIATELY BEFORE THE STRESSED VOWEL (e.g. `kɾˈonikas`, `oɾixinˈal`, `manwˈal`),
/// never before a consonant onset (which causes epenthetic schwa insertion in Kokoro).
fn find_spanish_stressed_vowel_index(word: &[char], word_str: &str) -> Option<usize> {
    // 1. Explicit written accent mark always wins (including accented monosyllables like "más", "qué")
    for (idx, &ch) in word.iter().enumerate() {
        if matches!(ch, 'á' | 'é' | 'í' | 'ó' | 'ú') {
            return Some(idx);
        }
    }

    // 2. Unstressed function words carry no primary stress
    if UNSTRESSED_SPANISH_WORDS.contains(&word_str) {
        return None;
    }

    // 3. Segment syllable vowel nuclei respecting diphthongs vs strong-vowel hiatuses.
    // For rising diphthongs (weak i/u + strong a/e/o, e.g. "ma-nual", "ob-ser-va-to-rio"),
    // the syllable peak is the strong vowel (`idx + 1`), not the semivowel glide.
    let mut nuclei: Vec<usize> = Vec::new();
    let mut i = 0;
    while i < word.len() {
        let ch = word[i];
        let next = word.get(i + 1).copied();
        let after = word.get(i + 2).copied();

        if (ch == 'q' || ch == 'g')
            && next == Some('u')
            && matches!(after, Some('e' | 'i' | 'é' | 'í'))
        {
            i += 2; // skip consonant + silent 'u'
            continue;
        }

        if is_vowel(ch) {
            if let Some(v2) = next.filter(|&n| is_vowel(n)) {
                if is_strong_vowel(ch) && is_strong_vowel(v2) {
                    // Hiatus (e.g., cre-a-da, po-e-ta): two separate syllable nuclei
                    nuclei.push(i);
                    i += 1;
                    continue;
                } else {
                    // Diphthong: pick strong vowel as peak (or second weak vowel in iu/ui)
                    let peak_idx = if is_weak_vowel(ch) && (is_strong_vowel(v2) || is_weak_vowel(v2)) {
                        i + 1
                    } else {
                        i
                    };
                    nuclei.push(peak_idx);
                    if after.is_some_and(is_weak_vowel) {
                        i += 3;
                    } else {
                        i += 2;
                    }
                    continue;
                }
            }
            nuclei.push(i);
        }
        i += 1;
    }

    // Unaccented monosyllables ("sur", "mar", "es", "voz") omit `ˈ` for smooth connected prosody
    if nuclei.len() < 2 {
        return None;
    }

    let last_char = *word.last()?;
    if is_vowel(last_char) || matches!(last_char, 'n' | 's') {
        Some(nuclei[nuclei.len() - 2])
    } else {
        Some(nuclei[nuclei.len() - 1])
    }
}

fn spanish_word_to_ipa(chars: &[char], word_str: &str) -> Vec<String> {
    let mut out = Vec::with_capacity(chars.len() + 2);
    let len = chars.len();
    let stressed_idx = find_spanish_stressed_vowel_index(chars, word_str);
    let mut i = 0;

    while i < len {
        if stressed_idx == Some(i) {
            out.push("ˈ".into());
        }

        let c = chars[i];
        let next = if i + 1 < len { Some(chars[i + 1]) } else { None };
        let prev = if i > 0 { Some(chars[i - 1]) } else { None };

        match c {
            'á' => {
                out.push("a".into());
                i += 1;
                continue;
            }
            'é' => {
                out.push("e".into());
                i += 1;
                continue;
            }
            'í' => {
                out.push("i".into());
                i += 1;
                continue;
            }
            'ó' => {
                out.push("o".into());
                i += 1;
                continue;
            }
            'ú' | 'ü' => {
                out.push("u".into());
                i += 1;
                continue;
            }
            _ => {}
        }

        // Spanish digraphs
        if c == 'c' && next == Some('h') {
            out.push("ʧ".into());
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
            'h' => {}
            'j' => out.push("x".into()),
            'ñ' => out.push("ɲ".into()),
            'r' => {
                let word_initial = prev.is_none();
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
                if next.is_none() {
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

/// Lightweight English fallback G2P for EN models when espeak-ng is absent.
fn english_fallback_ipa(text: &str) -> Vec<String> {
    let mut out = Vec::new();
    let lower = text.to_lowercase();
    let chars: Vec<char> = lower.chars().collect();
    let mut i = 0;

    while i < chars.len() {
        let c = chars[i];
        let next = if i + 1 < chars.len() { Some(chars[i + 1]) } else { None };

        if c.is_whitespace() {
            push_space(&mut out);
            i += 1;
            continue;
        }
        if matches!(c, ',' | '.' | ';' | ':' | '!' | '?') {
            trim_trailing_space(&mut out);
            out.push(c.to_string());
            i += 1;
            continue;
        }
        if matches!(c, '—' | '–' | '(' | ')') {
            trim_trailing_space(&mut out);
            out.push(",".into());
            out.push(" ".into());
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
            out.push("ʧ".into());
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
            'c' => out.push(if matches!(next, Some('e' | 'i' | 'y')) {
                "s".into()
            } else {
                "k".into()
            }),
            'r' => out.push("ɹ".into()),
            'g' => out.push("ɡ".into()),
            'j' => out.push("ʤ".into()),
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

    trim_trailing_space(&mut out);
    out
}

fn is_vowel(c: char) -> bool {
    matches!(
        c,
        'a' | 'e' | 'i' | 'o' | 'u' | 'á' | 'é' | 'í' | 'ó' | 'ú' | 'ü'
    )
}

fn is_strong_vowel(c: char) -> bool {
    matches!(c, 'a' | 'e' | 'o' | 'á' | 'é' | 'ó')
}

fn is_weak_vowel(c: char) -> bool {
    matches!(c, 'i' | 'u' | 'í' | 'ú' | 'ü')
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
        } else if sym == "ʧ" {
            for fallback in ["t", "ʃ"] {
                if let Some(mapped) = phoneme_id_map.get(fallback) {
                    for &id in mapped {
                        ids.push(id);
                        ids.push(pad_id);
                    }
                }
            }
        } else if sym == "ʤ" {
            for fallback in ["d", "ʒ"] {
                if let Some(mapped) = phoneme_id_map.get(fallback) {
                    for &id in mapped {
                        ids.push(id);
                        ids.push(pad_id);
                    }
                }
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
/// Uses the `model.vocab` map loaded from `tokenizer.json`.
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
