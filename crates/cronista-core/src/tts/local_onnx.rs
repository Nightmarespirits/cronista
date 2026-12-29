use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use ort::environment::Environment;
use ort::session::Session;
use ort::value::Tensor;
use reqwest::Client;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::path::{Path, PathBuf};
use std::sync::{Arc, Mutex};
use std::time::Duration;

use crate::models::{CoreError, SynthesisPayload, SynthesisRequest};

use super::spanish_g2p::{encode_piper_phoneme_ids, text_to_ipa_phonemes};
use super::wav_encoder::encode_float32_mono_wav;
use super::word_aligner::estimate_word_boundaries;

/// Curated open-source ONNX voice model definition hosted on Hugging Face.
#[derive(Debug, Clone, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OnnxVoicePack {
    pub id: String,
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

/// Official open-source Spanish & English Piper VITS ONNX voice catalog.
pub fn builtin_onnx_catalog() -> Vec<OnnxVoicePack> {
    vec![
        OnnxVoicePack {
            id: "piper_es_mx_ald".into(),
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
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_mx_claude".into(),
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
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_es_davefx".into(),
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
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_es_ar_daniela".into(),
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
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_en_us_lessac".into(),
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
            installed: false,
        },
        OnnxVoicePack {
            id: "piper_en_gb_cori".into(),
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
            installed: false,
        },
    ]
}

/// Manages local ONNX model storage, Hugging Face downloads, and deletion on disk.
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

    pub fn model_path(&self, pack_id: &str) -> PathBuf {
        self.pack_dir(pack_id).join("model.onnx")
    }

    pub fn config_path(&self, pack_id: &str) -> PathBuf {
        self.pack_dir(pack_id).join("model.onnx.json")
    }

    pub fn is_installed(&self, pack_id: &str) -> bool {
        self.model_path(pack_id).is_file() && self.config_path(pack_id).is_file()
    }

    pub fn list_packs(&self) -> Vec<OnnxVoicePack> {
        builtin_onnx_catalog()
            .into_iter()
            .map(|mut pack| {
                pack.installed = self.is_installed(&pack.id);
                pack
            })
            .collect()
    }

    /// Downloads `.onnx` weights and `.onnx.json` phoneme config directly from Hugging Face.
    pub async fn download_pack(&self, pack_id: &str) -> Result<OnnxVoicePack, CoreError> {
        let mut pack = builtin_onnx_catalog()
            .into_iter()
            .find(|p| p.id == pack_id)
            .ok_or_else(|| CoreError::TtsProvider {
                status: 404,
                message: format!("Paquete ONNX desconocido: {pack_id}"),
            })?;

        let dir = self.pack_dir(pack_id);
        std::fs::create_dir_all(&dir)?;

        let client = Client::builder()
            .timeout(Duration::from_secs(300))
            .build()
            .map_err(|e| CoreError::Network(e.to_string()))?;

        // 1. Download config JSON first (small, fast validation)
        let cfg_res = client
            .get(&pack.config_url)
            .send()
            .await
            .map_err(|e| CoreError::Network(format!("Error descargando config ONNX: {e}")))?;
        if !cfg_res.status().is_success() {
            return Err(CoreError::TtsProvider {
                status: cfg_res.status().as_u16(),
                message: "No se pudo descargar el archivo .onnx.json del modelo.".into(),
            });
        }
        let cfg_bytes = cfg_res
            .bytes()
            .await
            .map_err(|e| CoreError::Network(e.to_string()))?;
        std::fs::write(self.config_path(pack_id), &cfg_bytes)?;

        // 2. Download ONNX weights
        let model_res = client
            .get(&pack.model_url)
            .send()
            .await
            .map_err(|e| CoreError::Network(format!("Error descargando modelo ONNX: {e}")))?;
        if !model_res.status().is_success() {
            return Err(CoreError::TtsProvider {
                status: model_res.status().as_u16(),
                message: "No se pudo descargar los pesos .onnx del modelo.".into(),
            });
        }
        let model_bytes = model_res
            .bytes()
            .await
            .map_err(|e| CoreError::Network(e.to_string()))?;
        std::fs::write(self.model_path(pack_id), &model_bytes)?;

        pack.installed = true;
        Ok(pack)
    }

    pub fn delete_pack(&self, pack_id: &str) -> Result<(), CoreError> {
        let dir = self.pack_dir(pack_id);
        if dir.exists() {
            std::fs::remove_dir_all(dir)?;
        }
        Ok(())
    }
}

struct LoadedOnnxModel {
    pack_id: String,
    session: Session,
    config: PiperOnnxConfig,
}

/// Native Rust ONNX Runtime inference engine (`ort 2.0`) running Piper VITS models offline.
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
        if let Ok(mut guard) = self.loaded.lock() {
            if guard.as_ref().is_some_and(|m| m.pack_id == pack_id) {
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

    /// Synthesizes speech offline using the installed Piper ONNX voice pack.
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

        let env = self.ensure_env()?;
        let mut loaded_guard = self.loaded.lock().map_err(|_| CoreError::TtsProvider {
            status: 500,
            message: "Error bloqueando sesión ONNX.".into(),
        })?;

        let needs_load = loaded_guard
            .as_ref()
            .is_none_or(|m| m.pack_id != pack_id);

        if needs_load {
            let cfg_raw = std::fs::read_to_string(self.manager.config_path(pack_id))?;
            let config: PiperOnnxConfig = serde_json::from_str(&cfg_raw)?;
            let session = Session::builder(&env)
                .map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error creando SessionBuilder ONNX: {e}"),
                })?
                .with_intra_threads(2)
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
                pack_id: pack_id.to_string(),
                session,
                config,
            });
        }

        let model = loaded_guard.as_mut().unwrap();
        let phonemes = text_to_ipa_phonemes(&request.text, &request.language);
        let phoneme_ids = encode_piper_phoneme_ids(&phonemes, &model.config.phoneme_id_map);
        let seq_len = phoneme_ids.len();

        let base_length_scale = model
            .config
            .inference
            .as_ref()
            .and_then(|i| i.length_scale)
            .unwrap_or(1.0);
        let speed = request.speed.clamp(0.5, 2.5);
        let length_scale = base_length_scale / speed;
        let noise_scale = model
            .config
            .inference
            .as_ref()
            .and_then(|i| i.noise_scale)
            .unwrap_or(0.667);
        let noise_w = model
            .config
            .inference
            .as_ref()
            .and_then(|i| i.noise_w)
            .unwrap_or(0.8);

        let input_tensor = Tensor::from_array(([1usize, seq_len], phoneme_ids))
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor input ONNX: {e}"),
            })?;
        let lengths_tensor = Tensor::from_array(([1usize], vec![seq_len as i64]))
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error tensor input_lengths ONNX: {e}"),
            })?;
        let scales_tensor =
            Tensor::from_array(([3usize], vec![noise_scale, length_scale, noise_w])).map_err(
                |e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error tensor scales ONNX: {e}"),
                },
            )?;

        let outputs = if model.config.num_speakers > 1 {
            let sid_tensor =
                Tensor::from_array(([1usize], vec![0i64])).map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error tensor sid ONNX: {e}"),
                })?;
            model.session.run(ort::inputs![
                "input" => input_tensor,
                "input_lengths" => lengths_tensor,
                "scales" => scales_tensor,
                "sid" => sid_tensor,
            ])
        } else {
            model.session.run(ort::inputs![
                "input" => input_tensor,
                "input_lengths" => lengths_tensor,
                "scales" => scales_tensor,
            ])
        }
        .map_err(|e| CoreError::TtsProvider {
            status: 500,
            message: format!("Error ejecutando inferencia ONNX: {e}"),
        })?;

        let (_shape, samples) = outputs[0]
            .try_extract_tensor::<f32>()
            .map_err(|e| CoreError::TtsProvider {
                status: 500,
                message: format!("Error leyendo salida de audio ONNX: {e}"),
            })?;

        let sample_rate = model.config.audio.sample_rate.max(16000);
        let wav_bytes = encode_float32_mono_wav(samples, sample_rate);
        let duration_ms = ((samples.len() as f64 / sample_rate as f64) * 1000.0).round() as u64;
        let boundaries = estimate_word_boundaries(&request.text, duration_ms);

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
