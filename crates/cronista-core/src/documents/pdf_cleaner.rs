use regex::Regex;
use std::collections::{HashMap, HashSet};
use std::sync::OnceLock;

use super::sentence_splitter::{RawChapterInput, RawParagraphInput};

#[derive(Debug, Clone)]
pub struct PdfExtractedPage {
    pub page_number: usize,
    pub raw_text: String,
}

#[derive(Debug, Clone)]
struct PagedParagraph {
    text: String,
    is_heading: bool,
    source_page: usize,
}

/// Intelligent PDF-to-Audiobook cleaner in Rust:
/// 1. Detects and removes recurring headers & footers across pages.
/// 2. Strips standalone page numbers (`42`, `Página 42`, `- 12 -`).
/// 3. De-hyphenates soft line-wrap hyphens (`narra-\nción` -> `narración`).
/// 4. Reconstructs paragraphs and stitches sentences cut across page breaks.
pub fn clean_pdf_pages_to_chapters(
    pages: &[PdfExtractedPage],
    fallback_title: &str,
) -> Vec<RawChapterInput> {
    if pages.is_empty() {
        return Vec::new();
    }

    static PAGE_NUM_RE: OnceLock<Regex> = OnceLock::new();
    static CHAPTER_RE: OnceLock<Regex> = OnceLock::new();

    let page_num_re = PAGE_NUM_RE.get_or_init(|| {
        Regex::new(r"(?i)^\s*(?:[-–—•·]\s*)?(?:(?:página|pagina|pág\.?|page|p\.)\s*)?\d{1,5}(?:\s*(?:de|of|/)\s*\d{1,5})?(?:\s*[-–—•·])?\s*$").unwrap()
    });
    let chapter_re = CHAPTER_RE.get_or_init(|| {
        Regex::new(r"(?i)^(?:cap[íi]tulo|chapter|parte|part|pr[óo]logo|prologue|ep[íi]logo|epilogue|secci[óo]n|section)\b.{0,80}$").unwrap()
    });

    let page_lines: Vec<Vec<String>> = pages
        .iter()
        .map(|p| {
            p.raw_text
                .replace("\r\n", "\n")
                .replace('\r', "\n")
                .split('\n')
                .map(|l| l.trim().to_string())
                .collect()
        })
        .collect();

    let recurring_edges = detect_recurring_headers_and_footers(&page_lines);
    let mut cleaned: Vec<PagedParagraph> = Vec::new();

    for (idx, lines) in page_lines.iter().enumerate() {
        let page_num = pages[idx].page_number;
        let mut kept = Vec::with_capacity(lines.len());

        for (line_idx, line) in lines.iter().enumerate() {
            if line.is_empty() {
                kept.push(String::new());
                continue;
            }
            if page_num_re.is_match(line) {
                continue;
            }
            let near_edge = line_idx <= 2 || line_idx + 3 >= lines.len();
            if near_edge && recurring_edges.contains(&normalize_edge_key(line)) {
                continue;
            }
            kept.push(line.clone());
        }

        let page_paras = reconstruct_paragraphs(&kept, page_num, chapter_re);
        for para in page_paras {
            let should_stitch = cleaned.last().is_some_and(|prev| {
                !para.is_heading
                    && !prev.is_heading
                    && should_stitch_across_pages(&prev.text, &para.text)
            });

            if should_stitch {
                if let Some(prev) = cleaned.last_mut() {
                    prev.text = join_dehyphenated(&prev.text, &para.text);
                }
            } else {
                cleaned.push(para);
            }
        }
    }

    // Group into logical chapters.
    let mut chapters: Vec<RawChapterInput> = Vec::new();
    let mut current_title = fallback_title.to_string();
    let mut current_start_page = Some(pages[0].page_number);
    let mut current_list: Vec<RawParagraphInput> = Vec::new();

    for p in cleaned {
        if p.is_heading && chapter_re.is_match(&p.text) {
            if !current_list.is_empty() {
                chapters.push(RawChapterInput {
                    title: current_title,
                    paragraphs: std::mem::take(&mut current_list),
                    start_page: current_start_page,
                });
            }
            current_title = p.text.clone();
            current_start_page = Some(p.source_page);
            current_list.push(RawParagraphInput {
                text: p.text,
                is_heading: true,
                is_quote: false,
                source_page: Some(p.source_page),
            });
        } else {
            current_list.push(RawParagraphInput {
                text: p.text,
                is_heading: p.is_heading,
                is_quote: false,
                source_page: Some(p.source_page),
            });
        }
    }

    if !current_list.is_empty() {
        chapters.push(RawChapterInput {
            title: current_title,
            paragraphs: current_list,
            start_page: current_start_page,
        });
    }

    if chapters.len() == 1 && chapters[0].paragraphs.len() > 35 {
        return split_into_page_sections(chapters.remove(0).paragraphs);
    }

    chapters
}

fn detect_recurring_headers_and_footers(page_lines: &[Vec<String>]) -> HashSet<String> {
    if page_lines.len() < 3 {
        return HashSet::new();
    }

    let mut counts: HashMap<String, usize> = HashMap::new();
    for lines in page_lines {
        let non_empty: Vec<&String> = lines.iter().filter(|l| !l.is_empty()).collect();
        if non_empty.is_empty() {
            continue;
        }
        let mut candidates = HashSet::new();
        candidates.insert(non_empty[0].as_str());
        if non_empty.len() > 1 {
            candidates.insert(non_empty[1].as_str());
            candidates.insert(non_empty[non_empty.len() - 2].as_str());
        }
        candidates.insert(non_empty[non_empty.len() - 1].as_str());

        for c in candidates {
            if c.chars().count() > 90 {
                continue;
            }
            let key = normalize_edge_key(c);
            if !key.is_empty() {
                *counts.entry(key).or_insert(0) += 1;
            }
        }
    }

    let threshold = ((page_lines.len() as f32 * 0.35).ceil() as usize).clamp(2, page_lines.len());
    counts
        .into_iter()
        .filter(|(_, count)| *count >= threshold)
        .map(|(k, _)| k)
        .collect()
}

fn normalize_edge_key(line: &str) -> String {
    static NUM_RE: OnceLock<Regex> = OnceLock::new();
    static WS_RE: OnceLock<Regex> = OnceLock::new();
    let num_re = NUM_RE.get_or_init(|| Regex::new(r"\d+").unwrap());
    let ws_re = WS_RE.get_or_init(|| Regex::new(r"\s+").unwrap());

    let lowered = line.to_lowercase();
    let no_nums = num_re.replace_all(&lowered, "#");
    ws_re.replace_all(no_nums.trim(), " ").into_owned()
}

fn reconstruct_paragraphs(
    lines: &[String],
    page_number: usize,
    chapter_re: &Regex,
) -> Vec<PagedParagraph> {
    static WS_RE: OnceLock<Regex> = OnceLock::new();
    let ws_re = WS_RE.get_or_init(|| Regex::new(r"\s+").unwrap());

    let mut result = Vec::new();
    let mut buf = String::new();

    let flush = |buffer: &mut String, out: &mut Vec<PagedParagraph>| {
        let cleaned = ws_re.replace_all(buffer.trim(), " ").into_owned();
        buffer.clear();
        if !cleaned.is_empty() {
            let is_heading = looks_like_heading(&cleaned, chapter_re);
            out.push(PagedParagraph {
                text: cleaned,
                is_heading,
                source_page: page_number,
            });
        }
    };

    for line in lines {
        if line.is_empty() {
            flush(&mut buf, &mut result);
            continue;
        }
        if chapter_re.is_match(line) {
            flush(&mut buf, &mut result);
            result.push(PagedParagraph {
                text: line.clone(),
                is_heading: true,
                source_page: page_number,
            });
            continue;
        }
        if buf.is_empty() {
            buf.push_str(line);
        } else {
            let ends_sentence = buf
                .trim_end()
                .chars()
                .last()
                .is_some_and(|c| matches!(c, '.' | '!' | '?' | '…' | '”' | '"' | '»'));
            let starts_dialogue = line.starts_with('—') || line.starts_with('–');
            if ends_sentence && starts_dialogue {
                flush(&mut buf, &mut result);
                buf.push_str(line);
            } else {
                buf = join_dehyphenated(&buf, line);
            }
        }
    }
    flush(&mut buf, &mut result);
    result
}

pub fn join_dehyphenated(first: &str, second: &str) -> String {
    let left = first.trim_end();
    let right = second.trim_start();
    if left.is_empty() {
        return right.to_string();
    }
    if right.is_empty() {
        return left.to_string();
    }

    let mut left_chars = left.chars().rev();
    let ends_hyphen = left_chars.next() == Some('-')
        && left_chars.next().is_some_and(|c| c.is_alphabetic());
    let starts_lower = right.chars().next().is_some_and(|c| c.is_lowercase());

    if ends_hyphen && starts_lower {
        let trimmed = &left[..left.len() - 1];
        format!("{trimmed}{right}")
    } else {
        format!("{left} {right}")
    }
}

fn should_stitch_across_pages(prev: &str, next: &str) -> bool {
    let p = prev.trim_end();
    let n = next.trim_start();
    if p.is_empty() || n.is_empty() {
        return false;
    }
    if p.chars()
        .last()
        .is_some_and(|c| matches!(c, '.' | '!' | '?' | '…' | '»' | '”' | '"'))
    {
        return false;
    }
    let mut rev = p.chars().rev();
    if rev.next() == Some('-') && rev.next().is_some_and(|c| c.is_alphabetic()) {
        return true;
    }
    n.chars()
        .next()
        .is_some_and(|c| c.is_lowercase() || matches!(c, ',' | ';' | ':'))
}

fn looks_like_heading(text: &str, chapter_re: &Regex) -> bool {
    if chapter_re.is_match(text) {
        return true;
    }
    let len = text.chars().count();
    let ends_punct = text
        .chars()
        .last()
        .is_some_and(|c| matches!(c, '.' | ',' | ';' | ':'));
    let upper_letters = text.chars().filter(|c| c.is_uppercase()).count();
    len <= 65 && !ends_punct && upper_letters >= 3 && text == text.to_uppercase()
}

fn split_into_page_sections(paragraphs: Vec<RawParagraphInput>) -> Vec<RawChapterInput> {
    let mut sections = Vec::new();
    for (idx, chunk) in paragraphs.chunks(25).enumerate() {
        let start_page = chunk.first().and_then(|p| p.source_page);
        let end_page = chunk.last().and_then(|p| p.source_page);
        let title = match (start_page, end_page) {
            (Some(s), Some(e)) if s == e => format!("Página {s}"),
            (Some(s), Some(e)) => format!("Páginas {s}–{e}"),
            _ => format!("Parte {}", idx + 1),
        };
        sections.push(RawChapterInput {
            title,
            paragraphs: chunk.to_vec(),
            start_page,
        });
    }
    sections
}
