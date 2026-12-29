use regex::Regex;
use std::sync::OnceLock;

use crate::models::{BookChapter, BookParagraph, BookSentence};

const ABBREVIATIONS: &[&str] = &[
    // Spanish
    "sr", "sra", "srta", "dr", "dra", "prof", "ing", "lic", "ud", "uds", "vd", "vds",
    "pág", "pag", "págs", "pags", "cap", "art", "núm", "num", "vol", "ed", "etc",
    "ej", "aprox", "av", "avda", "gral", "sta", "sto", "d", "dña", "s", "a.c", "d.c",
    // English
    "mr", "mrs", "ms", "miss", "jr", "st", "mt", "vs", "fig", "no", "pp", "ch", "sec",
    "inc", "ltd", "co", "corp", "est", "jan", "feb", "mar", "apr", "jun", "jul", "aug",
    "sep", "sept", "oct", "nov", "dec", "e.g", "i.e", "u.s", "u.k",
];

#[derive(Debug, Clone)]
pub struct RawParagraphInput {
    pub text: String,
    pub is_heading: bool,
    pub is_quote: bool,
    pub source_page: Option<usize>,
}

#[derive(Debug, Clone)]
pub struct RawChapterInput {
    pub title: String,
    pub paragraphs: Vec<RawParagraphInput>,
    pub start_page: Option<usize>,
}

/// Splits a paragraph into narratable sentences, preserving Spanish inverted
/// punctuation (`¿`, `¡`), dialogues (`—`), and common ES/EN abbreviations.
pub fn split_sentences(paragraph: &str) -> Vec<String> {
    static WS_RE: OnceLock<Regex> = OnceLock::new();
    let ws = WS_RE.get_or_init(|| Regex::new(r"\s+").unwrap());
    let normalized = ws.replace_all(paragraph.trim(), " ");
    if normalized.is_empty() {
        return Vec::new();
    }

    let chars: Vec<char> = normalized.chars().collect();
    let mut sentences: Vec<String> = Vec::new();
    let mut buf = String::new();
    let mut i = 0;

    while i < chars.len() {
        let ch = chars[i];
        buf.push(ch);

        if !matches!(ch, '.' | '!' | '?' | '…') {
            i += 1;
            continue;
        }

        let mut j = i + 1;
        while j < chars.len()
            && matches!(
                chars[j],
                '.' | '!' | '?' | '…' | '"' | '\'' | '”' | '’' | '»' | ')' | ']'
            )
        {
            buf.push(chars[j]);
            j += 1;
        }

        let at_end = j >= chars.len();
        let next_is_space = !at_end && chars[j] == ' ';

        if !at_end && !next_is_space {
            i = j;
            continue;
        }

        let current = buf.trim();
        if ch == '.' && !at_end && (ends_with_abbreviation(current) || ends_with_initial(current)) {
            i = j;
            continue;
        }

        if !current.is_empty() {
            sentences.push(current.to_string());
            buf.clear();
        }
        i = if next_is_space { j + 1 } else { j };
    }

    let remainder = buf.trim();
    if !remainder.is_empty() {
        sentences.push(remainder.to_string());
    }

    // Merge tiny punctuation-only fragments into the previous sentence.
    let mut merged: Vec<String> = Vec::new();
    for s in sentences {
        let has_alnum = s.chars().any(|c| c.is_alphanumeric());
        if !merged.is_empty() && s.chars().count() < 4 && !has_alnum {
            if let Some(last) = merged.last_mut() {
                last.push_str(&s);
            }
        } else {
            merged.push(s);
        }
    }

    merged
}

fn ends_with_abbreviation(text: &str) -> bool {
    static ABBR_RE: OnceLock<Regex> = OnceLock::new();
    let re = ABBR_RE.get_or_init(|| Regex::new(r"([A-Za-zÁÉÍÓÚÑáéíóúñ\.]+)\.$").unwrap());
    let Some(caps) = re.captures(text.trim()) else {
        return false;
    };
    let token = caps[1].to_lowercase();
    ABBREVIATIONS.contains(&token.as_str())
}

fn ends_with_initial(text: &str) -> bool {
    static INIT_RE: OnceLock<Regex> = OnceLock::new();
    let re = INIT_RE.get_or_init(|| Regex::new(r"(?:^|\s)[A-ZÁÉÍÓÚÑ]\.$").unwrap());
    re.is_match(text.trim())
}

pub fn is_dialogue(sentence: &str) -> bool {
    let t = sentence.trim_start();
    t.starts_with('—')
        || t.starts_with('–')
        || t.starts_with('«')
        || t.starts_with('“')
        || t.starts_with('"')
}

/// Lightweight language heuristic distinguishing Spanish (`es`) vs English (`en`).
pub fn detect_language(sample: &str) -> String {
    let lower = format!(" {} ", sample.to_lowercase());
    const ES_MARKERS: &[&str] = &[
        " el ", " la ", " los ", " las ", " que ", " de ", " por ", " para ", " una ",
        " con ", " del ", " pero ", " como ", " sobre ", " entre ", "¿", "¡", "ñ", "ción",
    ];
    const EN_MARKERS: &[&str] = &[
        " the ", " and ", " that ", " with ", " from ", " have ", " this ", " would ",
        " their ", " which ", " there ", " into ", " about ", " were ",
    ];

    let es_score = ES_MARKERS.iter().filter(|m| lower.contains(**m)).count();
    let en_score = EN_MARKERS.iter().filter(|m| lower.contains(**m)).count();

    if en_score > es_score {
        "en".to_string()
    } else {
        "es".to_string()
    }
}

/// Builds canonical [BookChapter] objects with sequential global sentence indices.
pub fn build_canonical_chapters(raw_chapters: Vec<RawChapterInput>) -> Vec<BookChapter> {
    static WS_RE: OnceLock<Regex> = OnceLock::new();
    let ws = WS_RE.get_or_init(|| Regex::new(r"\s+").unwrap());

    let mut chapters = Vec::new();
    let mut global_idx = 0usize;

    for raw in raw_chapters {
        let chapter_idx = chapters.len();
        let mut paragraphs = Vec::new();

        for raw_p in raw.paragraphs {
            let clean = ws.replace_all(raw_p.text.trim(), " ").into_owned();
            if clean.is_empty() {
                continue;
            }
            let parts = if raw_p.is_heading {
                vec![clean.clone()]
            } else {
                split_sentences(&clean)
            };
            if parts.is_empty() {
                continue;
            }

            let p_idx = paragraphs.len();
            let mut sentences = Vec::with_capacity(parts.len());
            for (s_idx, text) in parts.into_iter().enumerate() {
                let dialogue = !raw_p.is_heading && is_dialogue(&text);
                sentences.push(BookSentence {
                    global_index: global_idx,
                    chapter_index: chapter_idx,
                    paragraph_index: p_idx,
                    sentence_index_in_paragraph: s_idx,
                    text,
                    is_heading: raw_p.is_heading,
                    is_dialogue: dialogue,
                    source_page: raw_p.source_page,
                });
                global_idx += 1;
            }

            paragraphs.push(BookParagraph {
                index: p_idx,
                text: clean,
                sentences,
                is_heading: raw_p.is_heading,
                is_quote: raw_p.is_quote,
                source_page: raw_p.source_page,
            });
        }

        if !paragraphs.is_empty() {
            let title = if raw.title.trim().is_empty() {
                format!("Sección {}", chapter_idx + 1)
            } else {
                raw.title.trim().to_string()
            };
            chapters.push(BookChapter {
                index: chapter_idx,
                title,
                paragraphs,
                start_page: raw.start_page,
            });
        }
    }

    chapters
}
