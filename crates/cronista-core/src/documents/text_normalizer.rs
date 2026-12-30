use regex::{Regex, RegexBuilder};
use std::sync::OnceLock;

use crate::models::NarrationRules;

/// Pre-processes sentence text before sending it to a TTS engine so narration
/// sounds smooth and natural like a studio-produced audiobook.
pub fn normalize_for_speech(input: &str, rules: &NarrationRules, language: &str) -> String {
    static CITATION_RE: OnceLock<Regex> = OnceLock::new();
    static URL_RE: OnceLock<Regex> = OnceLock::new();
    static PAREN_RE: OnceLock<Regex> = OnceLock::new();
    static SPACE_PUNCT_RE: OnceLock<Regex> = OnceLock::new();
    static MULTI_WS_RE: OnceLock<Regex> = OnceLock::new();

    let citation_re = CITATION_RE.get_or_init(|| {
        Regex::new(r"(?i)\[\s*(?:\d+(?:\s*[-–,]\s*\d+)*|nota\s*\d+|cita\s*\d+)\s*\]").unwrap()
    });
    let url_re = URL_RE.get_or_init(|| Regex::new(r"(?i)https?://\S+|www\.\S+").unwrap());
    let paren_re = PAREN_RE.get_or_init(|| Regex::new(r"\([^()]{45,}\)").unwrap());
    let space_punct_re = SPACE_PUNCT_RE.get_or_init(|| Regex::new(r"\s+([,.;:!?])").unwrap());
    let multi_ws_re = MULTI_WS_RE.get_or_init(|| Regex::new(r"\s{2,}").unwrap());

    let mut text = super::parsers::decode_html_entities(input);

    if rules.skip_urls {
        text = url_re.replace_all(&text, "").into_owned();
    }
    if rules.skip_bracket_citations {
        text = citation_re.replace_all(&text, "").into_owned();
    }
    if rules.skip_long_parentheticals {
        text = paren_re.replace_all(&text, "").into_owned();
    }
    if rules.expand_common_abbreviations {
        text = expand_abbreviations(&text, language);
    }

    for rule in &rules.custom_rules {
        if !rule.enabled || rule.pattern.trim().is_empty() {
            continue;
        }
        let pattern = if rule.is_regex {
            rule.pattern.clone()
        } else {
            regex::escape(&rule.pattern)
        };
        if let Ok(re) = RegexBuilder::new(&pattern)
            .case_insensitive(!rule.case_sensitive)
            .build()
        {
            text = re.replace_all(&text, rule.replacement.as_str()).into_owned();
        }
    }

    text = text
        .replace('—', ", ")
        .replace('–', ", ")
        .replace(['«', '»'], "\"");
    text = space_punct_re.replace_all(&text, "$1").into_owned();
    text = multi_ws_re.replace_all(&text, " ").into_owned();
    text.trim().to_string()
}

fn expand_abbreviations(input: &str, language: &str) -> String {
    let is_spanish = language.to_lowercase().starts_with("es");
    let replacements: &[(&str, &str)] = if is_spanish {
        &[
            (r"\bSr\.\s*", "Señor "),
            (r"\bSra\.\s*", "Señora "),
            (r"\bSrta\.\s*", "Señorita "),
            (r"\bDr\.\s*", "Doctor "),
            (r"\bDra\.\s*", "Doctora "),
            (r"\bProf\.\s*", "Profesor "),
            (r"\bUd\.\s*", "Usted "),
            (r"\bUds\.\s*", "Ustedes "),
            (r"\bp\.\s*ej\.", "por ejemplo"),
        ]
    } else {
        &[
            (r"\bMr\.\s*", "Mister "),
            (r"\bMrs\.\s*", "Missus "),
            (r"\bDr\.\s*", "Doctor "),
            (r"\bProf\.\s*", "Professor "),
            (r"(?i)\be\.g\.\s*", "for example, "),
            (r"(?i)\bi\.e\.\s*", "that is, "),
        ]
    };

    let mut out = input.to_string();
    for (pat, rep) in replacements {
        if let Ok(re) = Regex::new(pat) {
            out = re.replace_all(&out, *rep).into_owned();
        }
    }
    out
}
