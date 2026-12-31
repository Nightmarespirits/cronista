use serde::{Deserialize, Serialize};
use thiserror::Error;

#[derive(Debug, Error)]
pub enum CoreError {
    #[error("Formato de documento inválido: {0}")]
    InvalidDocument(String),
    #[error("Error del proveedor TTS ({status}): {message}")]
    TtsProvider { status: u16, message: String },
    #[error("Error de red al conectar con el proveedor TTS: {0}")]
    Network(String),
    #[error("Error de E/S local: {0}")]
    Io(#[from] std::io::Error),
    #[error("Error de serialización: {0}")]
    Serde(#[from] serde_json::Error),
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum BookFormat {
    Epub,
    Pdf,
    Docx,
    Markdown,
    Txt,
}

impl BookFormat {
    pub fn from_extension(ext: &str) -> Self {
        match ext.trim_start_matches('.').to_lowercase().as_str() {
            "epub" => Self::Epub,
            "pdf" => Self::Pdf,
            "docx" => Self::Docx,
            "md" | "markdown" => Self::Markdown,
            _ => Self::Txt,
        }
    }
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookSentence {
    pub global_index: usize,
    pub chapter_index: usize,
    pub paragraph_index: usize,
    pub sentence_index_in_paragraph: usize,
    pub text: String,
    pub is_heading: bool,
    pub is_dialogue: bool,
    pub source_page: Option<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookParagraph {
    pub index: usize,
    pub text: String,
    pub sentences: Vec<BookSentence>,
    pub is_heading: bool,
    pub is_quote: bool,
    pub source_page: Option<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookChapter {
    pub index: usize,
    pub title: String,
    pub paragraphs: Vec<BookParagraph>,
    pub start_page: Option<usize>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookBookmark {
    pub id: String,
    pub chapter_index: usize,
    pub sentence_global_index: usize,
    pub excerpt: String,
    pub created_at: String,
    pub note: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct BookHighlight {
    pub id: String,
    pub chapter_index: usize,
    pub sentence_global_index: usize,
    pub text: String,
    pub color: String,
    pub note: Option<String>,
    pub created_at: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReaderMemoryHit {
    pub chapter_index: usize,
    pub chapter_title: String,
    pub sentence_global_index: usize,
    pub excerpt: String,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct ReaderMemoryResult {
    pub query: String,
    pub total_mentions_so_far: usize,
    pub first_mention: Option<ReaderMemoryHit>,
    pub recent_mentions: Vec<ReaderMemoryHit>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct Book {
    pub id: String,
    pub title: String,
    pub author: String,
    pub format: BookFormat,
    pub language: String,
    pub chapters: Vec<BookChapter>,
    pub added_at: String,
    pub cover_asset_path: Option<String>,
    pub cover_base64: Option<String>,
    pub description: Option<String>,
    pub last_opened_at: Option<String>,
    pub current_chapter_index: usize,
    pub current_sentence_index: usize,
    pub bookmarks: Vec<BookBookmark>,
    #[serde(default)]
    pub highlights: Vec<BookHighlight>,
    pub is_sample: bool,
}

#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum TtsProviderKind {
    LocalOnnx,
    SystemNative,
    ElevenLabs,
    OpenaiCompatible,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct VoiceProfile {
    pub id: String,
    pub name: String,
    pub language: String,
    pub provider_kind: TtsProviderKind,
    pub accent: Option<String>,
    pub gender: Option<String>,
    pub description: Option<String>,
}

#[derive(Debug, Clone, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "camelCase")]
pub struct WordBoundary {
    pub word: String,
    pub char_start: usize,
    pub char_end: usize,
    pub start_ms: u64,
    pub end_ms: u64,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SynthesisRequest {
    pub text: String,
    pub language: String,
    pub voice_id: String,
    pub speed: f32,
    pub previous_text: Option<String>,
    pub next_text: Option<String>,
    #[serde(default)]
    pub is_dialogue: bool,
    #[serde(default)]
    pub blend_voice_id: Option<String>,
    #[serde(default)]
    pub blend_ratio: Option<f32>,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct SynthesisPayload {
    pub audio_base64: String,
    pub mime_type: String,
    pub duration_ms: u64,
    pub word_boundaries: Vec<WordBoundary>,
    pub from_cache: bool,
    pub has_native_alignment: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct PronunciationRule {
    pub id: String,
    pub pattern: String,
    pub replacement: String,
    pub is_regex: bool,
    pub case_sensitive: bool,
    pub enabled: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct NarrationRules {
    pub skip_bracket_citations: bool,
    pub skip_urls: bool,
    pub skip_long_parentheticals: bool,
    pub smart_pdf_cleaning: bool,
    pub heading_pause_ms: u64,
    pub paragraph_pause_ms: u64,
    pub expand_common_abbreviations: bool,
    pub auto_follow_scroll: bool,
    pub custom_rules: Vec<PronunciationRule>,
}

impl Default for NarrationRules {
    fn default() -> Self {
        Self {
            skip_bracket_citations: true,
            skip_urls: true,
            skip_long_parentheticals: false,
            smart_pdf_cleaning: true,
            heading_pause_ms: 750,
            paragraph_pause_ms: 320,
            expand_common_abbreviations: true,
            auto_follow_scroll: true,
            custom_rules: vec![
                PronunciationRule {
                    id: "rule_cap".into(),
                    pattern: r"\bCap\.\s*(\d+)".into(),
                    replacement: "Capítulo $1".into(),
                    is_regex: true,
                    case_sensitive: false,
                    enabled: true,
                },
                PronunciationRule {
                    id: "rule_pag".into(),
                    pattern: r"\b(?:pág|pags?|pp)\.\s*(\d+)".into(),
                    replacement: "página $1".into(),
                    is_regex: true,
                    case_sensitive: false,
                    enabled: true,
                },
                PronunciationRule {
                    id: "rule_etc".into(),
                    pattern: r"\betc\.".into(),
                    replacement: "etcétera".into(),
                    is_regex: true,
                    case_sensitive: false,
                    enabled: true,
                },
            ],
        }
    }
}

fn default_onnx_pack_id() -> String {
    "kokoro_es_ef_dora".to_string()
}

fn default_dialogue_pack_id() -> String {
    "kokoro_es_em_alex".to_string()
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct TtsConfiguration {
    pub active_provider: TtsProviderKind,
    #[serde(default = "default_onnx_pack_id")]
    pub local_onnx_pack_id: String,
    #[serde(default)]
    pub theater_dialogue_enabled: bool,
    #[serde(default = "default_dialogue_pack_id")]
    pub dialogue_onnx_pack_id: String,
    #[serde(default)]
    pub kokoro_blend_pack_id: String,
    #[serde(default)]
    pub kokoro_blend_ratio: f32,
    pub eleven_labs_api_key: String,
    pub eleven_labs_model_id: String,
    pub eleven_labs_voice_id: String,
    pub eleven_labs_stability: f32,
    pub eleven_labs_similarity_boost: f32,
    pub eleven_labs_style: f32,
    pub generic_base_url: String,
    pub generic_api_key: String,
    pub generic_model: String,
    pub generic_voice_es: String,
    pub generic_voice_en: String,
    pub generic_response_format: String,
    pub enable_audio_cache: bool,
}

#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioCacheStats {
    pub entry_count: usize,
    pub total_bytes: u64,
}
