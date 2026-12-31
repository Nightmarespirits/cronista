use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use regex::Regex;
use std::collections::HashMap;
use std::io::{Cursor, Read};
use std::sync::OnceLock;
use uuid::Uuid;
use zip::ZipArchive;

use crate::models::{Book, BookFormat, CoreError};

use super::pdf_cleaner::{clean_pdf_pages_to_chapters, PdfExtractedPage};
use super::sentence_splitter::{
    build_canonical_chapters, detect_language, RawChapterInput, RawParagraphInput,
};

/// Unified multi-format importer supporting EPUB 2/3, PDF, DOCX, Markdown, and TXT.
pub fn import_document_bytes(file_name: &str, bytes: &[u8]) -> Result<Book, CoreError> {
    let ext = file_name
        .rsplit('.')
        .next()
        .unwrap_or("txt")
        .to_lowercase();
    let base_name = file_name
        .rsplit('/')
        .next()
        .unwrap_or(file_name)
        .rsplit('\\')
        .next()
        .unwrap_or(file_name);
    let fallback_title = base_name
        .strip_suffix(&format!(".{ext}"))
        .unwrap_or(base_name)
        .replace('_', " ");

    let id = Uuid::new_v4().to_string();
    match BookFormat::from_extension(&ext) {
        BookFormat::Epub => parse_epub(&id, bytes, &fallback_title),
        BookFormat::Pdf => parse_pdf(&id, bytes, &fallback_title),
        BookFormat::Docx => parse_docx(&id, bytes, &fallback_title),
        BookFormat::Markdown => {
            let text = String::from_utf8_lossy(bytes);
            parse_plain_text(&id, &text, &fallback_title, BookFormat::Markdown)
        }
        BookFormat::Txt => {
            let text = String::from_utf8_lossy(bytes);
            parse_plain_text(&id, &text, &fallback_title, BookFormat::Txt)
        }
    }
}

/// Pure-Rust EPUB 2 & EPUB 3 parser extracting metadata, cover art, TOC titles,
/// spine order, and clean paragraphs.
pub fn parse_epub(id: &str, bytes: &[u8], fallback_title: &str) -> Result<Book, CoreError> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|e| CoreError::InvalidDocument(format!("EPUB ZIP inválido: {e}")))?;

    let mut files: HashMap<String, Vec<u8>> = HashMap::new();
    for i in 0..archive.len() {
        let mut entry = archive
            .by_index(i)
            .map_err(|e| CoreError::InvalidDocument(e.to_string()))?;
        if entry.is_dir() {
            continue;
        }
        let mut buf = Vec::new();
        entry.read_to_end(&mut buf)?;
        files.insert(normalize_zip_path(entry.name()), buf);
    }

    let container_bytes = files
        .get("meta-inf/container.xml")
        .ok_or_else(|| CoreError::InvalidDocument("Falta META-INF/container.xml".into()))?;
    let container_str = String::from_utf8_lossy(container_bytes);
    let container_doc = roxmltree::Document::parse(&container_str)
        .map_err(|e| CoreError::InvalidDocument(format!("container.xml inválido: {e}")))?;

    let opf_rel = container_doc
        .descendants()
        .find(|n| n.has_tag_name("rootfile"))
        .and_then(|n| n.attribute("full-path"))
        .ok_or_else(|| CoreError::InvalidDocument("Falta atributo full-path en container.xml".into()))?;

    let opf_path = normalize_zip_path(opf_rel);
    let opf_dir = parent_dir(&opf_path);
    let opf_bytes = files
        .get(&opf_path)
        .ok_or_else(|| CoreError::InvalidDocument(format!("OPF no encontrado: {opf_rel}")))?;
    let opf_str = String::from_utf8_lossy(opf_bytes);
    let opf_doc = roxmltree::Document::parse(&opf_str)
        .map_err(|e| CoreError::InvalidDocument(format!("OPF XML inválido: {e}")))?;

    let title = first_xml_text(&opf_doc, "title").unwrap_or_else(|| fallback_title.to_string());
    let author = first_xml_text(&opf_doc, "creator").unwrap_or_else(|| "Autor desconocido".into());
    let raw_lang = first_xml_text(&opf_doc, "language");
    let description = first_xml_text(&opf_doc, "description");

    let mut cover_id: Option<String> = None;
    for meta in opf_doc.descendants().filter(|n| n.tag_name().name().eq_ignore_ascii_case("meta")) {
        if meta.attribute("name").is_some_and(|n| n.eq_ignore_ascii_case("cover")) {
            cover_id = meta.attribute("content").map(str::to_string);
        }
    }

    let mut manifest_href: HashMap<String, String> = HashMap::new();
    let mut ncx_href: Option<String> = None;

    for item in opf_doc.descendants().filter(|n| n.tag_name().name().eq_ignore_ascii_case("item")) {
        let Some(item_id) = item.attribute("id") else { continue };
        let Some(href) = item.attribute("href") else { continue };
        let resolved = resolve_relative(&opf_dir, href);
        manifest_href.insert(item_id.to_string(), resolved.clone());

        if item.attribute("properties").is_some_and(|p| p.contains("cover-image")) {
            cover_id = Some(item_id.to_string());
        }
        if item.attribute("media-type") == Some("application/x-dtbncx+xml") {
            ncx_href = Some(resolved);
        }
    }

    let cover_base64 = cover_id
        .and_then(|cid| manifest_href.get(&cid))
        .and_then(|href| files.get(href))
        .filter(|b| b.len() <= 3 * 1024 * 1024)
        .map(|b| BASE64.encode(b));

    let mut toc_titles: HashMap<String, String> = HashMap::new();
    if let Some(ncx_path) = ncx_href {
        if let Some(ncx_bytes) = files.get(&ncx_path) {
            extract_ncx_titles(ncx_bytes, &parent_dir(&ncx_path), &mut toc_titles);
        }
    }

    let mut raw_chapters = Vec::new();
    for itemref in opf_doc.descendants().filter(|n| n.tag_name().name().eq_ignore_ascii_case("itemref")) {
        if itemref.attribute("linear") == Some("no") {
            continue;
        }
        let Some(idref) = itemref.attribute("idref") else { continue };
        let Some(href) = manifest_href.get(idref) else { continue };
        let Some(chapter_bytes) = files.get(href) else { continue };

        let html = String::from_utf8_lossy(chapter_bytes);
        let paragraphs = extract_paragraphs_from_html(&html);
        if paragraphs.is_empty() {
            continue;
        }

        let heading_candidate = paragraphs
            .iter()
            .find(|p| p.is_heading && p.text.chars().count() <= 120)
            .map(|p| p.text.clone());
        let chapter_title = toc_titles
            .get(href)
            .cloned()
            .or(heading_candidate)
            .unwrap_or_else(|| format!("Capítulo {}", raw_chapters.len() + 1));

        raw_chapters.push(RawChapterInput {
            title: chapter_title,
            paragraphs,
            start_page: None,
        });
    }

    let chapters = build_canonical_chapters(raw_chapters);
    if chapters.is_empty() {
        return Err(CoreError::InvalidDocument(
            "No se pudo extraer texto narrable de este archivo EPUB.".into(),
        ));
    }

    let sample: String = chapters[0]
        .paragraphs
        .iter()
        .take(8)
        .map(|p| p.text.as_str())
        .collect::<Vec<_>>()
        .join(" ");

    let language = match raw_lang {
        Some(l) if l.to_lowercase().starts_with("en") => "en".to_string(),
        Some(l) if l.to_lowercase().starts_with("es") => "es".to_string(),
        _ => detect_language(&sample),
    };

    Ok(Book {
        id: id.to_string(),
        title: title.trim().to_string(),
        author: author.trim().to_string(),
        format: BookFormat::Epub,
        language,
        chapters,
        added_at: current_iso_timestamp(),
        cover_asset_path: None,
        cover_base64,
        description: description.map(|d| d.trim().to_string()),
        last_opened_at: None,
        current_chapter_index: 0,
        current_sentence_index: 0,
        bookmarks: Vec::new(),
        highlights: Vec::new(),
        is_sample: false,
    })
}

/// Pure-Rust PDF text extractor piped through [clean_pdf_pages_to_chapters].
pub fn parse_pdf(id: &str, bytes: &[u8], fallback_title: &str) -> Result<Book, CoreError> {
    let doc = lopdf::Document::load_mem(bytes)
        .map_err(|e| CoreError::InvalidDocument(format!("PDF inválido o protegido: {e}")))?;

    let page_numbers: Vec<u32> = doc.get_pages().keys().copied().collect();
    let total_pages = page_numbers.len();
    let mut extracted = Vec::new();

    for page_num in page_numbers {
        if let Ok(text) = doc.extract_text(&[page_num]) {
            if !text.trim().is_empty() {
                extracted.push(PdfExtractedPage {
                    page_number: page_num as usize,
                    raw_text: text,
                });
            }
        }
    }

    if extracted.is_empty() {
        return Err(CoreError::InvalidDocument(
            "Este PDF no contiene texto seleccionable (parece escaneado).".into(),
        ));
    }

    let raw_chapters = clean_pdf_pages_to_chapters(&extracted, fallback_title);
    let chapters = build_canonical_chapters(raw_chapters);
    if chapters.is_empty() {
        return Err(CoreError::InvalidDocument(
            "No se encontró texto narrable tras limpiar el PDF.".into(),
        ));
    }

    let sample: String = chapters[0]
        .paragraphs
        .iter()
        .take(8)
        .map(|p| p.text.as_str())
        .collect::<Vec<_>>()
        .join(" ");

    Ok(Book {
        id: id.to_string(),
        title: fallback_title.to_string(),
        author: format!("Documento PDF ({total_pages} págs.)"),
        format: BookFormat::Pdf,
        language: detect_language(&sample),
        chapters,
        added_at: current_iso_timestamp(),
        cover_asset_path: None,
        cover_base64: None,
        description: None,
        last_opened_at: None,
        current_chapter_index: 0,
        current_sentence_index: 0,
        bookmarks: Vec::new(),
        highlights: Vec::new(),
        is_sample: false,
    })
}

/// Pure-Rust DOCX parser extracting headings and paragraphs from `word/document.xml`.
pub fn parse_docx(id: &str, bytes: &[u8], fallback_title: &str) -> Result<Book, CoreError> {
    let mut archive = ZipArchive::new(Cursor::new(bytes))
        .map_err(|e| CoreError::InvalidDocument(format!("DOCX inválido: {e}")))?;

    let mut xml_str = String::new();
    let mut found = false;
    for i in 0..archive.len() {
        let mut entry = archive
            .by_index(i)
            .map_err(|e| CoreError::InvalidDocument(e.to_string()))?;
        if normalize_zip_path(entry.name()) == "word/document.xml" {
            entry.read_to_string(&mut xml_str)?;
            found = true;
            break;
        }
    }

    if !found {
        return Err(CoreError::InvalidDocument(
            "Archivo DOCX inválido: falta word/document.xml".into(),
        ));
    }

    let doc = roxmltree::Document::parse(&xml_str)
        .map_err(|e| CoreError::InvalidDocument(format!("DOCX XML inválido: {e}")))?;

    let mut raw_chapters = Vec::new();
    let mut current_title = fallback_title.to_string();
    let mut current_paras = Vec::new();

    for p_node in doc.descendants().filter(|n| n.tag_name().name() == "p") {
        let mut buf = String::new();
        let mut is_heading = false;

        for node in p_node.descendants() {
            match node.tag_name().name() {
                "t" => {
                    if let Some(txt) = node.text() {
                        buf.push_str(txt);
                    }
                }
                "tab" | "br" => buf.push(' '),
                "pStyle" => {
                    if let Some(val) = node.attributes().find(|a| a.name() == "val").map(|a| a.value().to_lowercase()) {
                        if val.contains("heading") || val.contains("titulo") || val.contains("title") {
                            is_heading = true;
                        }
                    }
                }
                _ => {}
            }
        }

        let clean = buf.split_whitespace().collect::<Vec<_>>().join(" ");
        if clean.is_empty() {
            continue;
        }

        if is_heading && clean.chars().count() <= 100 {
            if !current_paras.is_empty() {
                raw_chapters.push(RawChapterInput {
                    title: current_title,
                    paragraphs: std::mem::take(&mut current_paras),
                    start_page: None,
                });
            }
            current_title = clean.clone();
            current_paras.push(RawParagraphInput {
                text: clean,
                is_heading: true,
                is_quote: false,
                source_page: None,
            });
        } else {
            current_paras.push(RawParagraphInput {
                text: clean,
                is_heading: false,
                is_quote: false,
                source_page: None,
            });
        }
    }

    if !current_paras.is_empty() {
        raw_chapters.push(RawChapterInput {
            title: current_title,
            paragraphs: current_paras,
            start_page: None,
        });
    }

    let chapters = build_canonical_chapters(raw_chapters);
    if chapters.is_empty() {
        return Err(CoreError::InvalidDocument(
            "No se encontró texto narrable en este documento DOCX.".into(),
        ));
    }

    let sample: String = chapters[0]
        .paragraphs
        .iter()
        .take(8)
        .map(|p| p.text.as_str())
        .collect::<Vec<_>>()
        .join(" ");

    Ok(Book {
        id: id.to_string(),
        title: fallback_title.to_string(),
        author: "Documento Word".into(),
        format: BookFormat::Docx,
        language: detect_language(&sample),
        chapters,
        added_at: current_iso_timestamp(),
        cover_asset_path: None,
        cover_base64: None,
        description: None,
        last_opened_at: None,
        current_chapter_index: 0,
        current_sentence_index: 0,
        bookmarks: Vec::new(),
        highlights: Vec::new(),
        is_sample: false,
    })
}

/// Smart TXT & Markdown parser with automatic chapter heading recognition.
pub fn parse_plain_text(
    id: &str,
    content: &str,
    fallback_title: &str,
    format: BookFormat,
) -> Result<Book, CoreError> {
    static MD_HEADING_RE: OnceLock<Regex> = OnceLock::new();
    static CHAPTER_RE: OnceLock<Regex> = OnceLock::new();

    let md_heading = MD_HEADING_RE.get_or_init(|| Regex::new(r"^(#{1,3})\s+(.+)$").unwrap());
    let chapter_re = CHAPTER_RE.get_or_init(|| {
        Regex::new(r"(?i)^(?:cap[íi]tulo|chapter|parte|part|pr[óo]logo|prologue|ep[íi]logo|epilogue)\b.{0,80}$").unwrap()
    });

    let normalized = content.replace("\r\n", "\n").replace('\r', "\n");
    let mut raw_chapters = Vec::new();
    let mut current_title = fallback_title.to_string();
    let mut detected_title: Option<String> = None;
    let mut current_paras = Vec::new();
    let mut buf = String::new();

    let flush = |buffer: &mut String, paras: &mut Vec<RawParagraphInput>| {
        let raw = buffer.trim().to_string();
        buffer.clear();
        if raw.is_empty() {
            return;
        }
        let is_quote = raw.starts_with('>');
        let cleaned = if format == BookFormat::Markdown {
            strip_markdown_inline(raw.trim_start_matches('>').trim())
        } else {
            raw
        };
        if !cleaned.is_empty() {
            paras.push(RawParagraphInput {
                text: cleaned,
                is_heading: false,
                is_quote,
                source_page: None,
            });
        }
    };

    for raw_line in normalized.split('\n') {
        let line = raw_line.trim();
        if line.is_empty() {
            flush(&mut buf, &mut current_paras);
            continue;
        }

        if format == BookFormat::Markdown {
            if let Some(caps) = md_heading.captures(line) {
                flush(&mut buf, &mut current_paras);
                let level = caps[1].len();
                let heading = strip_markdown_inline(&caps[2]);
                if level == 1 && detected_title.is_none() && raw_chapters.is_empty() && current_paras.is_empty() {
                    detected_title = Some(heading.clone());
                    current_title = heading;
                    continue;
                }
                if !current_paras.is_empty() {
                    raw_chapters.push(RawChapterInput {
                        title: current_title,
                        paragraphs: std::mem::take(&mut current_paras),
                        start_page: None,
                    });
                }
                current_title = heading.clone();
                current_paras.push(RawParagraphInput {
                    text: heading,
                    is_heading: true,
                    is_quote: false,
                    source_page: None,
                });
                continue;
            }
        }

        if chapter_re.is_match(line) {
            flush(&mut buf, &mut current_paras);
            if !current_paras.is_empty() {
                raw_chapters.push(RawChapterInput {
                    title: current_title,
                    paragraphs: std::mem::take(&mut current_paras),
                    start_page: None,
                });
            }
            current_title = line.to_string();
            current_paras.push(RawParagraphInput {
                text: line.to_string(),
                is_heading: true,
                is_quote: false,
                source_page: None,
            });
            continue;
        }

        if !buf.is_empty() {
            buf.push(' ');
        }
        buf.push_str(line);
    }

    flush(&mut buf, &mut current_paras);
    if !current_paras.is_empty() {
        raw_chapters.push(RawChapterInput {
            title: current_title,
            paragraphs: current_paras,
            start_page: None,
        });
    }

    let chapters = build_canonical_chapters(raw_chapters);
    if chapters.is_empty() {
        return Err(CoreError::InvalidDocument("El documento no contiene texto.".into()));
    }

    let sample: String = content.chars().take(1500).collect();

    Ok(Book {
        id: id.to_string(),
        title: detected_title.unwrap_or_else(|| fallback_title.to_string()),
        author: "Autor desconocido".into(),
        format,
        language: detect_language(&sample),
        chapters,
        added_at: current_iso_timestamp(),
        cover_asset_path: None,
        cover_base64: None,
        description: None,
        last_opened_at: None,
        current_chapter_index: 0,
        current_sentence_index: 0,
        bookmarks: Vec::new(),
        highlights: Vec::new(),
        is_sample: false,
    })
}

fn extract_paragraphs_from_html(html: &str) -> Vec<RawParagraphInput> {
    static SCRIPT_STYLE_RE: OnceLock<Regex> = OnceLock::new();
    static BLOCK_RE: OnceLock<Regex> = OnceLock::new();
    static TAG_RE: OnceLock<Regex> = OnceLock::new();

    let script_re = SCRIPT_STYLE_RE.get_or_init(|| {
        Regex::new(r"(?is)<(?:script|style|nav|svg|noscript)\b[^>]*>.*?</(?:script|style|nav|svg|noscript)>").unwrap()
    });
    let block_re = BLOCK_RE.get_or_init(|| {
        Regex::new(r"(?is)<(h[1-6]|p|blockquote|li)\b[^>]*>(.*?)</(?:h[1-6]|p|blockquote|li)>").unwrap()
    });
    let tag_re = TAG_RE.get_or_init(|| Regex::new(r"(?s)<[^>]+>").unwrap());

    let stripped = script_re.replace_all(html, " ");
    let mut paragraphs = Vec::new();

    for caps in block_re.captures_iter(&stripped) {
        let tag = caps[1].to_lowercase();
        let inner = tag_re.replace_all(&caps[2], " ");
        let decoded = decode_html_entities(&inner);
        let clean = decoded.split_whitespace().collect::<Vec<_>>().join(" ");
        if clean.is_empty() {
            continue;
        }
        paragraphs.push(RawParagraphInput {
            text: clean,
            is_heading: tag.starts_with('h'),
            is_quote: tag == "blockquote",
            source_page: None,
        });
    }

    paragraphs
}

pub fn decode_html_entities(s: &str) -> String {
    static NUM_ENTITY_RE: OnceLock<Regex> = OnceLock::new();
    let named = s
        .replace("&nbsp;", " ")
        .replace("&amp;", "&")
        .replace("&lt;", "<")
        .replace("&gt;", ">")
        .replace("&quot;", "\"")
        .replace("&#39;", "'")
        .replace("&apos;", "'")
        .replace("&mdash;", "—")
        .replace("&ndash;", "–")
        .replace("&laquo;", "«")
        .replace("&raquo;", "»")
        .replace("&ldquo;", "“")
        .replace("&rdquo;", "”")
        .replace("&lsquo;", "‘")
        .replace("&rsquo;", "’")
        .replace("&hellip;", "…")
        .replace("&iquest;", "¿")
        .replace("&iexcl;", "¡")
        .replace("&ntilde;", "ñ")
        .replace("&Ntilde;", "Ñ")
        .replace("&aacute;", "á")
        .replace("&eacute;", "é")
        .replace("&iacute;", "í")
        .replace("&oacute;", "ó")
        .replace("&uacute;", "ú")
        .replace("&uuml;", "ü")
        .replace("&Aacute;", "Á")
        .replace("&Eacute;", "É")
        .replace("&Iacute;", "Í")
        .replace("&Oacute;", "Ó")
        .replace("&Uacute;", "Ú")
        .replace("&Uuml;", "Ü");

    if !named.contains("&#") {
        return named;
    }

    let re = NUM_ENTITY_RE.get_or_init(|| Regex::new(r"&#(?:x([0-9a-fA-F]+)|(\d+));").unwrap());
    re.replace_all(&named, |caps: &regex::Captures| {
        let code = if let Some(hex) = caps.get(1) {
            u32::from_str_radix(hex.as_str(), 16).ok()
        } else {
            caps.get(2).and_then(|d| d.as_str().parse::<u32>().ok())
        };
        code.and_then(char::from_u32)
            .map(|c| c.to_string())
            .unwrap_or_default()
    })
    .into_owned()
}

fn extract_ncx_titles(bytes: &[u8], ncx_dir: &str, out: &mut HashMap<String, String>) {
    let text = String::from_utf8_lossy(bytes);
    let Ok(doc) = roxmltree::Document::parse(&text) else {
        return;
    };
    for nav_point in doc.descendants().filter(|n| n.tag_name().name() == "navPoint") {
        let label = nav_point
            .descendants()
            .find(|n| n.tag_name().name() == "text")
            .and_then(|n| n.text())
            .map(|t| t.split_whitespace().collect::<Vec<_>>().join(" "));
        let src = nav_point
            .descendants()
            .find(|n| n.tag_name().name() == "content")
            .and_then(|n| n.attribute("src"));
        if let (Some(lbl), Some(href)) = (label, src) {
            if !lbl.is_empty() {
                let clean_href = href.split('#').next().unwrap_or("");
                let resolved = resolve_relative(ncx_dir, clean_href);
                out.entry(resolved).or_insert(lbl);
            }
        }
    }
}

fn strip_markdown_inline(s: &str) -> String {
    static IMG_RE: OnceLock<Regex> = OnceLock::new();
    static LINK_RE: OnceLock<Regex> = OnceLock::new();
    let img_re = IMG_RE.get_or_init(|| Regex::new(r"!\[[^\]]*\]\([^)]+\)").unwrap());
    let link_re = LINK_RE.get_or_init(|| Regex::new(r"\[([^\]]+)\]\([^)]+\)").unwrap());

    let no_img = img_re.replace_all(s, "");
    let no_link = link_re.replace_all(&no_img, "$1");
    no_link
        .replace(['*', '_', '`', '~'], "")
        .trim_start_matches("- ")
        .trim()
        .to_string()
}

fn first_xml_text(doc: &roxmltree::Document, local_name: &str) -> Option<String> {
    doc.descendants()
        .find(|n| n.tag_name().name().eq_ignore_ascii_case(local_name))
        .and_then(|n| n.text())
        .map(|t| t.trim().to_string())
        .filter(|t| !t.is_empty())
}

fn parent_dir(path: &str) -> String {
    match path.rsplit_once('/') {
        Some((dir, _)) => dir.to_string(),
        None => String::new(),
    }
}

fn resolve_relative(base_dir: &str, rel: &str) -> String {
    let joined = if base_dir.is_empty() {
        rel.to_string()
    } else {
        format!("{base_dir}/{rel}")
    };
    let mut stack: Vec<&str> = Vec::new();
    for part in joined.split('/') {
        match part {
            "" | "." => {}
            ".." => {
                stack.pop();
            }
            p => stack.push(p),
        }
    }
    stack.join("/").to_lowercase()
}

fn normalize_zip_path(path: &str) -> String {
    path.replace('\\', "/")
        .trim_start_matches("./")
        .trim_start_matches('/')
        .to_lowercase()
}

fn current_iso_timestamp() -> String {
    use std::time::{SystemTime, UNIX_EPOCH};
    let secs = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_secs())
        .unwrap_or(0);
    format!("epoch-{secs}")
}
