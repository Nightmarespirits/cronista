use crate::models::{Book, ReaderMemoryHit, ReaderMemoryResult};

/// Anti-spoiler Reader X-Ray ("Memoria del Lector"):
/// Searches strictly up to `up_to_sentence_index` (`global_index <= up_to_sentence_index`)
/// so the reader can check who a character or place is without ever seeing spoilers from future chapters.
pub fn query_reader_memory(
    book: &Book,
    query: &str,
    up_to_sentence_index: usize,
) -> ReaderMemoryResult {
    let needle = query.trim();
    if needle.chars().count() < 2 {
        return ReaderMemoryResult {
            query: needle.to_string(),
            total_mentions_so_far: 0,
            first_mention: None,
            recent_mentions: Vec::new(),
        };
    }

    let needle_lower = needle.to_lowercase();
    let mut hits: Vec<ReaderMemoryHit> = Vec::new();

    for chapter in &book.chapters {
        for paragraph in &chapter.paragraphs {
            for sentence in &paragraph.sentences {
                if sentence.global_index > up_to_sentence_index {
                    break;
                }
                if contains_whole_term(&sentence.text.to_lowercase(), &needle_lower) {
                    hits.push(ReaderMemoryHit {
                        chapter_index: chapter.index,
                        chapter_title: chapter.title.clone(),
                        sentence_global_index: sentence.global_index,
                        excerpt: sentence.text.clone(),
                    });
                }
            }
        }
    }

    let total_mentions_so_far = hits.len();
    let first_mention = hits.first().cloned();
    // Up to 4 most recent mentions (excluding the first if already shown when > 1)
    let recent_mentions: Vec<ReaderMemoryHit> = hits
        .into_iter()
        .rev()
        .take(4)
        .collect();

    ReaderMemoryResult {
        query: needle.to_string(),
        total_mentions_so_far,
        first_mention,
        recent_mentions,
    }
}

fn contains_whole_term(haystack_lower: &str, needle_lower: &str) -> bool {
    for (idx, _) in haystack_lower.match_indices(needle_lower) {
        let before_ok = haystack_lower[..idx]
            .chars()
            .next_back()
            .is_none_or(|c| !c.is_alphanumeric());
        let after_idx = idx + needle_lower.len();
        let after_ok = haystack_lower[after_idx..]
            .chars()
            .next()
            .is_none_or(|c| !c.is_alphanumeric());
        if before_ok && after_ok {
            return true;
        }
    }
    false
}

/// Lightweight lexical mood classifier suggesting an ambient soundscape ID
/// (`mystery`, `fantasy`, `cosmos`, `rain_library`, `fireplace`) for a chapter.
pub fn suggest_chapter_ambient_mood(chapter_text: &str) -> &'static str {
    let lower = chapter_text.to_lowercase();

    let count_terms = |terms: &[&str]| -> usize {
        terms.iter().map(|t| lower.matches(t).count()).sum()
    };

    let mystery = count_terms(&[
        "sombra", "crimen", "misterio", "secreto", "oscur", "sangre", "silencio", "susurr",
        "cadáver", "detective", "niebla", "miedo", "shadow", "murder", "mystery", "dark",
        "whisper", "blood", "secret", "fog",
    ]);
    let cosmos = count_terms(&[
        "estrella", "órbita", "galaxia", "nave", "cosmos", "planeta", "espacio", "cuántic",
        "reactor", "star", "orbit", "galaxy", "spacecraft", "planet", "quantum", "cosmos",
    ]);
    let fantasy = count_terms(&[
        "espada", "reino", "dragón", "bosque", "magia", "hechizo", "trono", "leyenda", "castillo",
        "sword", "kingdom", "dragon", "forest", "magic", "spell", "throne", "castle",
    ]);
    let rain = count_terms(&[
        "lluvia", "tormenta", "ventana", "cristal", "biblioteca", "archivo", "manuscrito",
        "rain", "storm", "window", "library", "manuscript",
    ]);

    let best = [
        ("mystery", mystery),
        ("cosmos", cosmos),
        ("fantasy", fantasy),
        ("rain_library", rain),
    ]
    .into_iter()
    .max_by_key(|(_, score)| *score)
    .unwrap_or(("fireplace", 0));

    if best.1 >= 2 {
        best.0
    } else {
        "fireplace"
    }
}
