use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use ort::environment::Environment;
use ort::session::Session;
use ort::value::Tensor;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use serde_json::Value;
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use crate::models::{CoreError, SynthesisPayload, SynthesisRequest};

use super::spanish_g2p::{
    encode_kokoro_phoneme_ids, encode_piper_phoneme_ids, text_to_ipa_phonemes,
};
use super::wav_encoder::encode_float32_mono_wav;
use super::word_aligner::estimate_word_boundaries;

const KOKORO_SHARED_KEY: &str = "kokoro_v1_0_q8";
const KOKORO_MODEL_URL: &str =
    "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/onnx/model_quantized.onnx";
const KOKORO_TOKENIZER_URL: &str =
    "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/tokenizer.json";
const KOKORO_SAMPLE_RATE: u32 = 24_000;
const KOKORO_STYLE_DIM: usize = 256;

/// Supported native Rust ONNX TTS architectures.
#[derive(Debug, Clone, Copy, PartialEq, Eq, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum OnnxArchitecture {
    Kokoro82m,
    PiperVits,
}

/// Curated open-source ONNX voice model definition hosted on Hugging Face.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OnnxVoicePack {
    pub id: String,
    pub architecture: OnnxArchitecture,
    pub name: String,
    pub engine_label: String,
    pub language: String,
    pub accent: String,
    pub gender: String,
    pub quality: String,
    pub size_mb: u32,
    pub license: String,
    pub model_url: String,
    pub config_url: String,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub voice_url: Option<String>,
    #[serde(skip_serializing_if = "Option::is_none")]
    pub shared_model_key: Option<String>,
    pub installed: bool,
}

#[derive(Debug, Deserialize)]
pub struct PiperOnnxConfig {
    pub audio: PiperAudioConfig,
    pub inference: Option<PiperInferenceConfig>,
    pub phoneme_id_map: HashMap<String, Vec<i64>>,
    #[serde(default)]
    pub num_speakers: usize,
}

#[derive(Debug, Deserialize)]
pub struct PiperAudioConfig {
    pub sample_rate: u32,
}

#[derive(Debug, Deserialize)]
pub struct PiperInferenceConfig {
    pub noise_scale: Option<f32>,
    pub length_scale: Option<f32>,
    pub noise_w: Option<f32>,
}

/// Official open-source Spanish & English Kokoro-82M + Piper VITS ONNX voice catalog.
pub fn builtin_onnx_catalog() -> Vec<OnnxVoicePack> {
    vec![
        // --- Kokoro-82M v1.0 (Apache-2.0 · 24 kHz Studio · Shared 92 MB quantized base + 0.5 MB per voice) ---
        OnnxVoicePack {
            id: "kokoro_es_ef_dora".into(),
            architecture: OnnxArchitecture::Kokoro82m,
            name: "Dora · Kokoro-82M Español HD".into(),
            engine_label: "Kokoro-82M Q8 · 24 kHz ONNX".into(),
            language: "es-ES".into(),
            accent: "Español Neutro".into(),
            gender: "Femenina".into(),
            quality: "Estudio · Ultra Natural".into(),
            size_mb: 92,
            license: "Apache-2.0".into(),
            model_url: KOKORO_MODEL_URL.into(),
            config_url: KOKORO_TOKENIZER_URL.into(),
            voice_url: Some(
                "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/ef_dora.bin"
                    .into(),
            ),
            shared_model_key: Some(KOKORO_SHARED_KEY.into()),
            installed: false,
        },
        OnnxVoicePack {
            id: "kokoro_es_em_alex".into(),
            architecture: OnnxArchitecture::Kokoro82m,
            name: "Alex · Kokoro-82M Español HD".into(),
            engine_label: "Kokoro-82M Q8 · 24 kHz ONNX".into(),
            language: "es-ES".into(),
            accent: "Español Neutro".into(),
            gender: "Masculina".into(),
            quality: "Estudio · Profunda".into(),
            size_mb: 92,
            license: "Apache-2.0".into(),
            model_url: KOKORO_MODEL_URL.into(),
            config_url: KOKORO_TOKENIZER_URL.into(),
            voice_url: Some(
                "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/em_alex.bin"
                    .into(),
            ),
            shared_model_key: Some(KOKORO_SHARED_KEY.into()),
            installed: false,
        },
        OnnxVoicePack {
            id: "kokoro_en_af_heart".into(),
            architecture: OnnxArchitecture::Kokoro82m,
            name: "Heart · Kokoro-82M English Studio".into(),
            engine_label: "Kokoro-82M Q8 · 24 kHz ONNX".into(),
            language: "en-US".into(),
            accent: "United States".into(),
            gender: "Female".into(),
            quality: "Frontier · Audiobook".into(),
            size_mb: 92,
            license: "Apache-2.0".into(),
            model_url: KOKORO_MODEL_URL.into(),
            config_url: KOKORO_TOKENIZER_URL.into(),
            voice_url: Some(
                "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/af_heart.bin"
                    .into(),
            ),
            shared_model_key: Some(KOKORO_SHARED_KEY.into()),
            installed: false,
        },
        OnnxVoicePack {
            id: "kokoro_en_af_bella".into(),
            architecture: OnnxArchitecture::Kokoro82m,
            name: "Bella · Kokoro-82M Warm".into(),
            engine_label: "Kokoro-82M Q8 · 24 kHz ONNX".into(),
            language: "en-US".into(),
            accent: "United States".into(),
            gender: "Female".into(),
            quality: "Studio · Expressive".into(),
            size_mb: 92,
            license: "Apache-2.0".into(),
            model_url: KOKORO_MODEL_URL.into(),
            config_url: KOKORO_TOKENIZER_URL.into(),
            voice_url: Some(
                "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/af_bella.bin"
                    .into(),
            ),
            shared_model_key: Some(KOKORO_SHARED_KEY.into()),
            installed: false,
        },
        OnnxVoicePack {
            id: "kokoro_en_bm_george".into(),
            architecture: OnnxArchitecture::Kokoro82m,
            name: "George · Kokoro-82M British".into(),
            engine_label: "Kokoro-82M Q8 · 24 kHz ONNX".into(),
            language: "en-GB".into(),
            accent: "United Kingdom".into(),
            gender: "Male".into(),
            quality: "Studio · Literary".into(),
            size_mb: 92,
            license: "Apache-2.0".into(),
            model_url: KOKORO_MODEL_URL.into(),
            config_url: KOKORO_TOKENIZER_URL.into(),
            voice_url: Some(
                "https://huggingface.co/onnx-community/Kokoro-82M-v1.0-ONNX/resolve/main/voices/bm_george.bin"
                    .into(),
            ),
            shared_model_key: Some(KOKORO_SHARED_KEY.into()),
            installed: false,
        },
        // --- Piper VITS (MIT / Open Weights · Ultra-fast lightweight CPU models) ---
        OnnxVoicePack {
            id: "piper_es_mx_claude".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "Claudia · Español Latino HD".into(),
            engine_label: "Piper VITS High · ONNX Runtime".into(),
            language: "es-MX".into(),
            accent: "Latinoamérica (MX)".into(),
            gender: "Femenina".into(),
            quality: "Alta · Audiolibro".into(),
            size_mb: 75,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/claude/high/es_MX-claude-high.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/claude/high/es_MX-claude-high.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_mx_ald".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "Aldo · Español Latino".into(),
            engine_label: "Piper VITS · ONNX Runtime".into(),
            language: "es-MX".into(),
            accent: "Latinoamérica (MX)".into(),
            gender: "Masculina".into(),
            quality: "Media · Rápida".into(),
            size_mb: 63,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/ald/medium/es_MX-ald-medium.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_MX/ald/medium/es_MX-ald-medium.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_es_davefx".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "David · Español España".into(),
            engine_label: "Piper VITS · ONNX Runtime".into(),
            language: "es-ES".into(),
            accent: "España".into(),
            gender: "Masculina".into(),
            quality: "Media · Clara".into(),
            size_mb: 63,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_ES/davefx/medium/es_ES-davefx-medium.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_ES/davefx/medium/es_ES-davefx-medium.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_ar_daniela".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "Daniela · Español Río de la Plata".into(),
            engine_label: "Piper VITS High · ONNX Runtime".into(),
            language: "es-AR".into(),
            accent: "Argentina / Cono Sur".into(),
            gender: "Femenina".into(),
            quality: "Alta · Natural".into(),
            size_mb: 75,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_AR/daniela/high/es_AR-daniela-high.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/es/es_AR/daniela/high/es_AR-daniela-high.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_en_us_lessac".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "Lessac · English US Studio".into(),
            engine_label: "Piper VITS High · ONNX Runtime".into(),
            language: "en-US".into(),
            accent: "United States".into(),
            gender: "Female".into(),
            quality: "High · Audiobook".into(),
            size_mb: 75,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/high/en_US-lessac-high.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_US/lessac/high/en_US-lessac-high.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_en_gb_cori".into(),
            architecture: OnnxArchitecture::PiperVits,
            name: "Cori · English UK Classic".into(),
            engine_label: "Piper VITS High · ONNX Runtime".into(),
            language: "en-GB".into(),
            accent: "United Kingdom".into(),
            gender: "Female".into(),
            quality: "High · Literary".into(),
            size_mb: 75,
            license: "MIT / Open Weights".into(),
            model_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/cori/high/en_GB-cori-high.onnx".into(),
            config_url: "https://huggingface.co/rhasspy/piper-voices/resolve/main/en/en_GB/cori/high/en_GB-cori-high.onnx.json".into(),
            voice_url: None,
            shared_model_key: None,
            installed: false,
        },
    ]
}

pub fn find_onnx_pack(pack_id: &str) -> Option<OnnxVoicePack> {
    builtin_onnx_catalog().into_iter().find(|p| p.id == pack_id)
}

/// Manages local ONNX model storage, shared Kokoro weights deduplication,
/// Hugging Face downloads, and deletion on disk.
#[derive(Debug, Clone)]
pub struct OnnxModelManager {
    root: PathBuf,
}

impl OnnxModelManager {
    pub fn new(root: impl AsRef<Path>) -> Result<Self, CoreError> {
        let root_path = root.as_ref().to_path_buf();
        std::fs::create_dir_all(&root_path)?;
        Ok(Self { root: root_path })
    }

    pub fn pack_dir(&self, pack_id: &str) -> PathBuf {
        self.root.join(pack_id)
    }

    pub fn shared_dir(&self, shared_key: &str) -> PathBuf {
        self.root.join("_shared").join(shared_key)
    }

    pub fn model_path(&self, pack_id: &str) -> PathBuf {
        if let Some(pack) = find_onnx_pack(pack_id) {
            if let Some(key) = pack.shared_model_key {
                return self.shared_dir(&key).join("model.onnx");
            }
        }
        self.pack_dir(pack_id).join("model.onnx")
    }

    pub fn config_path(&self, pack_id: &str) -> PathBuf {
        if let Some(pack) = find_onnx_pack(pack_id) {
            if let Some(key) = pack.shared_model_key {
                return self.shared_dir(&key).join("tokenizer.json");
            }
        }
        self.pack_dir(pack_id).join("model.onnx.json")
    }

    pub fn voice_embedding_path(&self, pack_id: &str) -> PathBuf {
        self.pack_dir(pack_id).join("voice.bin")
    }

    pub fn is_installed(&self, pack_id: &str) -> bool {
        let Some(pack) = find_onnx_pack(pack_id) else {
            return self.pack_dir(pack_id).join("model.onnx").is_file()
                && self.pack_dir(pack_id).join("model.onnx.json").is_file();
        };
        let base_ok = self.model_path(pack_id).is_file() && self.config_path(pack_id).is_file();
        match pack.architecture {
            OnnxArchitecture::PiperVits => base_ok,
            OnnxArchitecture::Kokoro82m => base_ok && self.voice_embedding_path(pack_id).is_file(),
        }
    }

    pub fn list_packs(&self) -> Vec<OnnxVoicePack> {
        let shared_kokoro_ready = self.shared_dir(KOKORO_SHARED_KEY).join("model.onnx").is_file();
        builtin_onnx_catalog()
            .into_iter()
            .map(|mut pack| {
                pack.installed = self.is_installed(&pack.id);
                // If shared Kokoro base weights are already downloaded, additional Kokoro voices only need 1 MB
                if pack.architecture == OnnxArchitecture::Kokoro82m
                    && shared_kokoro_ready
                    && !pack.installed
                {
                    pack.size_mb = 1;
                }
                pack
            })
            .collect()
    }

    /// Resolves the best installed ONNX voice pack for `book_language`:
    /// - Keeps `preferred_pack_id` if it is installed AND matches `book_language` (`es` vs `en`).
    /// - If `preferred_pack_id` is for another language (e.g., user downloaded both Dora ES and Heart EN,
    ///   leaving Heart EN selected, and opens a Spanish book), prefers an installed pack matching `book_language`.
    /// - Falls back to `preferred_pack_id` (or any installed pack) if only one language is installed.
    pub fn resolve_pack_for_language(&self, preferred_pack_id: &str, book_language: &str) -> String {
        let want_en = book_language.trim().to_lowercase().starts_with("en");
        let matches_lang = |lang: &str| lang.to_lowercase().starts_with("en") == want_en;

        if let Some(pref) = find_onnx_pack(preferred_pack_id) {
            if self.is_installed(&pref.id) && matches_lang(&pref.language) {
                return pref.id;
            }
        }

        let catalog = builtin_onnx_catalog();
        // Prefer an installed pack matching both the book language and Kokoro-82M first
        if let Some(found) = catalog
            .iter()
            .find(|p| self.is_installed(&p.id) && matches_lang(&p.language))
        {
            return found.id.clone();
        }

        if self.is_installed(preferred_pack_id) {
            return preferred_pack_id.to_string();
        }

        if let Some(any_installed) = catalog.iter().find(|p| self.is_installed(&p.id)) {
            return any_installed.id.clone();
        }

        preferred_pack_id.to_string()
    }

    /// Downloads `.onnx` weights, tokenizer/phoneme JSON config, and (for Kokoro) voice `.bin` embedding.
    pub async fn download_pack(&self, pack_id: &str) -> Result<OnnxVoicePack, CoreError> {
        let mut pack = find_onnx_pack(pack_id).ok_or_else(|| CoreError::TtsProvider {
            status: 404,
            message: format!("Paquete ONNX desconocido: {pack_id}"),
        })?;

        let dir = self.pack_dir(pack_id);
        std::fs::create_dir_all(&dir)?;

        let model_dst = self.model_path(pack_id);
        let cfg_dst = self.config_path(pack_id);
        if let Some(parent) = model_dst.parent() {
            std::fs::create_dir_all(parent)?;
        }

        let client = Client::builder()
            .timeout(Duration::from_secs(360))
            .build()
            .map_err(|e| CoreError::Network(e.to_string()))?;

        // 1. Download tokenizer / phoneme config JSON if not already cached (shared for Kokoro)
        if !cfg_dst.is_file() {
            download_to_file(&client, &pack.config_url, &cfg_dst, "configuración ONNX").await?;
        }

        // 2. Download ONNX weights streamed directly to disk (shared 92 MB for Kokoro, zero RAM spike on mobile)
        if !model_dst.is_file() {
            download_to_file(&client, &pack.model_url, &model_dst, "pesos .onnx").await?;
        }

        // 3. For Kokoro-82M, download the 522 KB voice style embedding
        if let Some(voice_url) = &pack.voice_url {
            let voice_dst = self.voice_embedding_path(pack_id);
            download_to_file(&client, voice_url, &voice_dst, "embedding de voz Kokoro").await?;
        }

        pack.installed = true;
        Ok(pack)
    }

    pub fn delete_pack(&self, pack_id: &str) -> Result<(), CoreError> {
        let dir = self.pack_dir(pack_id);
        if dir.exists() {
            std::fs::remove_dir_all(dir)?;
        }

        // If deleting a Kokoro pack and no other Kokoro voice remains installed, free the shared 92 MB base
        if let Some(pack) = find_onnx_pack(pack_id) {
            if let Some(shared_key) = pack.shared_model_key {
                let any_remaining = builtin_onnx_catalog().into_iter().any(|other| {
                    other.id != pack_id
                        && other.shared_model_key.as_deref() == Some(shared_key.as_str())
                        && self.voice_embedding_path(&other.id).is_file()
                });
                if !any_remaining {
                    let shared = self.shared_dir(&shared_key);
                    if shared.exists() {
                        let _ = std::fs::remove_dir_all(shared);
                    }
                }
            }
        }
        Ok(())
    }
}

async fn download_to_file(
    client: &Client,
    url: &str,
    dst: &Path,
    label: &str,
) -> Result<(), CoreError> {
    use tokio::io::AsyncWriteExt;

    let mut res = client
        .get(url)
        .send()
        .await
        .map_err(|e| CoreError::Network(format!("Error descargando {label}: {e}")))?;
    if !res.status().is_success() {
        return Err(CoreError::TtsProvider {
            status: res.status().as_u16(),
            message: format!(
                "No se pudo descargar {label} (HTTP {}).",
                res.status().as_u16()
            ),
        });
    }

    let tmp_path = dst.with_extension("part");
    let mut file = tokio::fs::File::create(&tmp_path).await?;
    while let Some(chunk) = res
        .chunk()
        .await
        .map_err(|e| CoreError::Network(format!("Error recibiendo {label}: {e}")))?
    {
        file.write_all(&chunk).await?;
    }
    file.flush().await?;
    drop(file);
    tokio::fs::rename(&tmp_path, dst).await?;
    Ok(())
}

/// Parses Kokoro-82M `tokenizer.json` to extract `model.vocab` (`phoneme -> token_id`).
pub fn parse_kokoro_vocab(raw_json: &str) -> Result<HashMap<String, i64>, CoreError> {
    let root: Value = serde_json::from_str(raw_json)?;
    let vocab_obj = root
        .get("model")
        .and_then(|m| m.get("vocab"))
        .and_then(Value::as_object)
        .or_else(|| root.get("vocab").and_then(Value::as_object))
        .ok_or_else(|| CoreError::TtsProvider {
            status: 500,
            message: "tokenizer.json de Kokoro no contiene el mapa model.vocab.".into(),
        })?;

    let mut map = HashMap::with_capacity(vocab_obj.len());
    for (k, v) in vocab_obj {
        if let Some(id) = v.as_i64() {
            map.insert(k.clone(), id);
        }
    }
    Ok(map)
}

/// Extracts the 256-dim Kokoro style vector (`f32`) for a phoneme sequence length from raw `.bin` bytes.
/// Each Kokoro v1.0 voice `.bin` stores `[510, 1, 256]` little-endian `f32` values (522,240 bytes).
pub fn parse_kokoro_style_vector(
    voice_bytes: &[u8],
    phoneme_token_count: usize,
) -> Result<Vec<f32>, CoreError> {
    let stride_bytes = KOKORO_STYLE_DIM * 4;
    if voice_bytes.len() < stride_bytes {
        return Err(CoreError::TtsProvider {
            status: 500,
            message: "Archivo voice.bin de Kokoro corrupto o incompleto.".into(),
        });
    }
    let max_rows = voice_bytes.len() / stride_bytes;
    let row_idx = phoneme_token_count.min(max_rows.saturating_sub(1));
    let start = row_idx * stride_bytes;
    let slice = &voice_bytes[start..start + stride_bytes];

    let mut style = Vec::with_capacity(KOKORO_STYLE_DIM);
    for chunk in slice.chunks_exact(4) {
        style.push(f32::from_le_bytes([chunk[0], chunk[1], chunk[2], chunk[3]]));
    }
    Ok(style)
}

enum LoadedModelConfig {
    Piper(PiperOnnxConfig),
    Kokoro { vocab: HashMap<String, i64> },
}

struct LoadedOnnxModel {
    session_key: String,
    session: Session,
    config: LoadedModelConfig,
}

/// Native Rust ONNX Runtime inference engine (`ort 2.0`) supporting both:
/// - **Kokoro-82M v1.0** (StyleTTS2 · 24 kHz studio voices, shared quantized ONNX session)
/// - **Piper VITS** (ultra-lightweight fast offline voices)
pub struct OnnxTtsEngine {
    manager: OnnxModelManager,
    env: Mutex<Option<Environment>>,
    loaded: Mutex<Option<LoadedOnnxModel>>,
}

impl OnnxTtsEngine {
    pub fn new(manager: OnnxModelManager) -> Arc<Self> {
        Arc::new(Self {
            manager,
            env: Mutex::new(None),
            loaded: Mutex::new(None),
        })
    }

    pub fn manager(&self) -> &OnnxModelManager {
        &self.manager
    }

    pub fn evict_pack(&self, pack_id: &str) {
        let session_key = session_cache_key(pack_id);
        if let Ok(mut guard) = self.loaded.lock() {
            if guard
                .as_ref()
                .is_some_and(|m| m.session_key == session_key || m.session_key == pack_id)
            {
                *guard = None;
            }
        }
    }

    fn ensure_env(&self) -> Result<Environment, CoreError> {
        let mut guard = self.env.lock().map_err(|_| CoreError::TtsProvider {
            status: 500,
            message: "Error interno bloqueando entorno ONNX.".into(),
        })?;
        if let Some(env) = guard.as_ref() {
            return Ok(env.clone());
        }
        let env = ort::init()
            .with_name("cronista-onnx")
            .build()
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("No se pudo inicializar ONNX Runtime: {e}"),
            })?;
        *guard = Some(env.clone());
        Ok(env)
    }

    /// Synthesizes speech offline using the installed Kokoro-82M or Piper VITS ONNX voice pack.
    pub fn synthesize(
        &self,
        pack_id: &str,
        request: &SynthesisRequest,
    ) -> Result<(Vec<u8>, SynthesisPayload), CoreError> {
        if !self.manager.is_installed(pack_id) {
            return Err(CoreError::TtsProvider {
                status: 404,
                message: format!(
                    "El modelo ONNX '{pack_id}' no está instalado. Descárgalo gratis en Estudio de Voz."
                ),
            });
        }

        let arch = find_onnx_pack(pack_id)
            .map(|p| p.architecture)
            .unwrap_or(OnnxArchitecture::PiperVits);
        let session_key = session_cache_key(pack_id);

        let env = self.ensure_env()?;
        let mut loaded_guard = self.loaded.lock().map_err(|_| CoreError::TtsProvider {
            status: 500,
            message: "Error bloqueando sesión ONNX.".into(),
        })?;

        let needs_load = loaded_guard
            .as_ref()
            .is_none_or(|m| m.session_key != session_key);

        if needs_load {
            let cfg_raw = std::fs::read_to_string(self.manager.config_path(pack_id))?;
            let config = match arch {
                OnnxArchitecture::PiperVits => {
                    LoadedModelConfig::Piper(serde_json::from_str(&cfg_raw)?)
                }
                OnnxArchitecture::Kokoro82m => LoadedModelConfig::Kokoro {
                    vocab: parse_kokoro_vocab(&cfg_raw)?,
                },
            };

            let intra_threads = std::thread::available_parallelism()
                .map(|n| n.get().clamp(2, 4))
                .unwrap_or(2);

            let session = Session::builder(&env)
                .map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error creando SessionBuilder ONNX: {e}"),
                })?
                .with_intra_threads(intra_threads)
                .map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error configurando hilos ONNX: {e}"),
                })?
                .commit_from_file(self.manager.model_path(pack_id))
                .map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error cargando modelo .onnx: {e}"),
                })?;

            *loaded_guard = Some(LoadedOnnxModel {
                session_key,
                session,
                config,
            });
        }

        let model = loaded_guard.as_mut().unwrap();
        let clauses = split_into_onnx_clauses(&request.text, 175);
        let kokoro_voice_bytes = match &model.config {
            LoadedModelConfig::Kokoro { .. } => {
                Some(std::fs::read(self.manager.voice_embedding_path(pack_id))?)
            }
            LoadedModelConfig::Piper(_) => None,
        };
        let kokoro_blend_bytes = match (&model.config, request.blend_voice_id.as_deref()) {
            (LoadedModelConfig::Kokoro { .. }, Some(blend_id))
                if !blend_id.trim().is_empty()
                    && blend_id.trim() != pack_id
                    && self.manager.voice_embedding_path(blend_id.trim()).is_file() =>
            {
                std::fs::read(self.manager.voice_embedding_path(blend_id.trim())).ok()
            }
            _ => None,
        };
        let blend_ratio = request.blend_ratio.unwrap_or(0.0).clamp(0.0, 1.0);

        let mut sample_rate = KOKORO_SAMPLE_RATE;
        let mut speech_samples: Vec<f32> = Vec::new();

        for (idx, clause) in clauses.iter().enumerate() {
            let phonemes = text_to_ipa_phonemes(clause, &request.language);
            if phonemes.is_empty() {
                continue;
            }
            let (mut clause_samples, sr) = match &model.config {
                LoadedModelConfig::Piper(piper_cfg) => {
                    run_piper_inference(&mut model.session, piper_cfg, &phonemes, request.speed)?
                }
                LoadedModelConfig::Kokoro { vocab } => run_kokoro_inference(
                    &mut model.session,
                    vocab,
                    kokoro_voice_bytes.as_deref().unwrap_or(&[]),
                    kokoro_blend_bytes.as_deref(),
                    blend_ratio,
                    &phonemes,
                    request.speed,
                )?,
            };
            sample_rate = sr;
            apply_anti_pop_fade(&mut clause_samples, sample_rate, 3);

            if idx > 0 && !speech_samples.is_empty() {
                // 95ms natural breath pause between long-sentence clauses
                let pause_len = ((sample_rate as usize) * 95) / 1000;
                speech_samples.resize(speech_samples.len() + pause_len, 0.0);
            }
            speech_samples.extend_from_slice(&clause_samples);
        }

        // Prepend 75ms leading silence + 95ms trailing silence so mobile AudioTrack
        // wakes up cleanly without clipping or popping on the first phoneme.
        const LEAD_SILENCE_MS: u64 = 75;
        const TRAIL_SILENCE_MS: u64 = 95;
        let lead_samples = ((sample_rate as usize) * (LEAD_SILENCE_MS as usize)) / 1000;
        let trail_samples = ((sample_rate as usize) * (TRAIL_SILENCE_MS as usize)) / 1000;

        let speech_duration_ms =
            ((speech_samples.len() as f64 / sample_rate as f64) * 1000.0).round() as u64;

        let mut padded = Vec::with_capacity(lead_samples + speech_samples.len() + trail_samples);
        padded.resize(lead_samples, 0.0);
        padded.extend_from_slice(&speech_samples);
        padded.resize(padded.len() + trail_samples, 0.0);

        let wav_bytes = encode_float32_mono_wav(&padded, sample_rate);
        let duration_ms =
            ((padded.len() as f64 / sample_rate as f64) * 1000.0).round() as u64;
        let mut boundaries = estimate_word_boundaries(&request.text, speech_duration_ms);
        for b in &mut boundaries {
            b.start_ms += LEAD_SILENCE_MS;
            b.end_ms += LEAD_SILENCE_MS;
        }

        let payload = SynthesisPayload {
            audio_base64: BASE64.encode(&wav_bytes),
            mime_type: "audio/wav".to_string(),
            duration_ms,
            word_boundaries: boundaries,
            from_cache: false,
            has_native_alignment: false,
        };

        Ok((wav_bytes, payload))
    }
}

/// Applies a short linear fade-in and fade-out ramp (`fade_ms`) to prevent vocoder onset pops.
fn apply_anti_pop_fade(samples: &mut [f32], sample_rate: u32, fade_ms: usize) {
    let ramp = (((sample_rate as usize) * fade_ms) / 1000).min(samples.len() / 2);
    if ramp == 0 {
        return;
    }
    for i in 0..ramp {
        let gain = (i as f32) / (ramp as f32);
        samples[i] *= gain;
        let tail_idx = samples.len() - 1 - i;
        samples[tail_idx] *= gain;
    }
}

/// Splits long prose sentences (> `max_chars`) at natural clause boundaries (`;`, `:`, `—`, `(`, `)`, `, `)
/// so Kokoro-82M operates in its sweet-spot style window (~40-170 tokens) and never truncates at 510 tokens.
pub fn split_into_onnx_clauses(text: &str, max_chars: usize) -> Vec<String> {
    let trimmed = text.trim();
    if trimmed.is_empty() {
        return Vec::new();
    }
    if trimmed.chars().count() <= max_chars {
        return vec![trimmed.to_string()];
    }

    let mut clauses = Vec::new();
    let mut current = String::new();

    for token in trimmed.split_whitespace() {
        let candidate_len = if current.is_empty() {
            token.chars().count()
        } else {
            current.chars().count() + 1 + token.chars().count()
        };

        // If adding this token would exceed max_chars and we already have a reasonable clause, flush
        if !current.is_empty() && candidate_len > max_chars {
            clauses.push(current.trim().to_string());
            current.clear();
        }

        // Split right before an opening parenthesis if current clause already has >= 28 chars
        if token.starts_with('(') && current.chars().count() >= 28 {
            clauses.push(current.trim().to_string());
            current.clear();
        }

        if !current.is_empty() {
            current.push(' ');
        }
        current.push_str(token);

        let cur_len = current.chars().count();
        let ends_strong_break = token.ends_with(';')
            || token.ends_with(':')
            || token.ends_with('—')
            || token.ends_with(')');
        let ends_comma_break = token.ends_with(',');

        if (ends_strong_break && cur_len >= 32) || (ends_comma_break && cur_len >= 75) {
            clauses.push(current.trim().to_string());
            current.clear();
        }
    }

    if !current.trim().is_empty() {
        // Merge tiny trailing 1-2 word tail into the previous clause if it fits comfortably
        if current.chars().count() < 22 && !clauses.is_empty() {
            let last = clauses.last_mut().unwrap();
            if last.chars().count() + 1 + current.chars().count() <= max_chars + 40 {
                last.push(' ');
                last.push_str(current.trim());
                return clauses;
            }
        }
        clauses.push(current.trim().to_string());
    }

    clauses
}

fn session_cache_key(pack_id: &str) -> String {
    find_onnx_pack(pack_id)
        .and_then(|p| p.shared_model_key)
        .unwrap_or_else(|| pack_id.to_string())
}

fn run_piper_inference(
    session: &mut Session,
    config: &PiperOnnxConfig,
    phonemes: &[String],
    speed: f32,
) -> Result<(Vec<f32>, u32), CoreError> {
    let phoneme_ids = encode_piper_phoneme_ids(phonemes, &config.phoneme_id_map);
    let seq_len = phoneme_ids.len();

    let base_length_scale = config
        .inference
        .as_ref()
        .and_then(|i| i.length_scale)
        .unwrap_or(1.0);
    let length_scale = base_length_scale / speed.clamp(0.5, 2.5);
    let noise_scale = config
        .inference
        .as_ref()
        .and_then(|i| i.noise_scale)
        .unwrap_or(0.667);
    let noise_w = config
        .inference
        .as_ref()
        .and_then(|i| i.noise_w)
        .unwrap_or(0.8);

    let input_tensor = Tensor::from_array(([1usize, seq_len], phoneme_ids)).map_err(|e| {
        CoreError::TtsProvider {
            status: 500,
            message: format!("Error tensor input Piper ONNX: {e}"),
        }
    })?;
    let lengths_tensor = Tensor::from_array(([1usize], vec![seq_len as i64])).map_err(|e| {
        CoreError::TtsProvider {
            status: 500,
            message: format!("Error tensor input_lengths Piper ONNX: {e}"),
        }
    })?;
    let scales_tensor =
        Tensor::from_array(([3usize], vec![noise_scale, length_scale, noise_w])).map_err(|e| {
            CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor scales Piper ONNX: {e}"),
            }
        })?;

    let outputs = if config.num_speakers > 1 {
        let sid_tensor =
            Tensor::from_array(([1usize], vec![0i64])).map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor sid Piper ONNX: {e}"),
            })?;
        session.run(ort::inputs![
            "input" => input_tensor,
            "input_lengths" => lengths_tensor,
            "scales" => scales_tensor,
            "sid" => sid_tensor,
        ])
    } else {
        session.run(ort::inputs![
            "input" => input_tensor,
            "input_lengths" => lengths_tensor,
            "scales" => scales_tensor,
        ])
    }
    .map_err(|e| CoreError::TtsProvider {
        status: 500,
        message: format!("Error ejecutando inferencia Piper ONNX: {e}"),
    })?;

    let (_shape, samples) =
        outputs[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error leyendo salida de audio Piper ONNX: {e}"),
            })?;

    Ok((samples.to_vec(), config.audio.sample_rate.max(16_000)))
}

/// Linearly blends two 256-dim Kokoro-82M voice style embeddings (`0.0 = 100% primary`, `1.0 = 100% secondary`).
pub fn blend_kokoro_style_vectors(primary: &[f32], secondary: &[f32], ratio: f32) -> Vec<f32> {
    let r = ratio.clamp(0.0, 1.0);
    if r <= 0.001 || primary.len() != secondary.len() {
        return primary.to_vec();
    }
    let inv = 1.0 - r;
    primary
        .iter()
        .zip(secondary.iter())
        .map(|(&a, &b)| a * inv + b * r)
        .collect()
}

fn run_kokoro_inference(
    session: &mut Session,
    vocab: &HashMap<String, i64>,
    voice_bytes: &[u8],
    blend_voice_bytes: Option<&[u8]>,
    blend_ratio: f32,
    phonemes: &[String],
    speed: f32,
) -> Result<(Vec<f32>, u32), CoreError> {
    let input_ids = encode_kokoro_phoneme_ids(phonemes, vocab);
    let seq_len = input_ids.len();
    // Style row corresponds to the phoneme count without the 2 boundary pads
    let phoneme_count = seq_len.saturating_sub(2);
    let primary_style = parse_kokoro_style_vector(voice_bytes, phoneme_count)?;
    let style_vec = if let Some(sec_bytes) = blend_voice_bytes.filter(|_| blend_ratio > 0.001) {
        let sec_style = parse_kokoro_style_vector(sec_bytes, phoneme_count)?;
        blend_kokoro_style_vectors(&primary_style, &sec_style, blend_ratio)
    } else {
        primary_style
    };

    let ids_tensor = Tensor::from_array(([1usize, seq_len], input_ids)).map_err(|e| {
        CoreError::TtsProvider {
            status: 500,
            message: format!("Error tensor input_ids Kokoro ONNX: {e}"),
        }
    })?;
    let style_tensor =
        Tensor::from_array(([1usize, KOKORO_STYLE_DIM], style_vec)).map_err(|e| {
            CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor style Kokoro ONNX: {e}"),
            }
        })?;
    let speed_tensor =
        Tensor::from_array(([1usize], vec![speed.clamp(0.5, 2.5)])).map_err(|e| {
            CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor speed Kokoro ONNX: {e}"),
            }
        })?;

    let outputs = session
        .run(ort::inputs![
            "input_ids" => ids_tensor,
            "style" => style_tensor,
            "speed" => speed_tensor,
        ])
        .map_err(|e| CoreError::TtsProvider {
            status: 500,
            message: format!("Error ejecutando inferencia Kokoro-82M ONNX: {e}"),
        })?;

    let (_shape, samples) =
        outputs[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error leyendo salida de audio Kokoro-82M ONNX: {e}"),
            })?;

    Ok((samples.to_vec(), KOKORO_SAMPLE_RATE))
}
