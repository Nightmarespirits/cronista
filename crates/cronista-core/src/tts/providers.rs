use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use reqwest::Client;
use serde::Deserialize;
use serde_json::{json, Value};
use std::sync::Arc;
use std::time::Duration;

use crate::models::{
    CoreError, SynthesisPayload, SynthesisRequest, TtsConfiguration, TtsProviderKind, VoiceProfile,
};

use super::audio_cache::DiskAudioCache;
use super::local_onnx::OnnxTtsEngine;
use super::wav_encoder::parse_wav_duration_ms;
use super::word_aligner::{estimate_word_boundaries, from_elevenlabs_alignment};

const ELEVENLABS_BASE: &str = "https://api.elevenlabs.io/v1";

/// Unified Rust synthesis router supporting:
/// - Native offline ONNX Runtime (`ort 2.0`) for open-source Kokoro-82M & Piper VITS models (zero API cost)
/// - ElevenLabs native `/with-timestamps` + `previous_text`/`next_text` prosody continuity
/// - Generic OpenAI-compatible servers (`Kokoro-FastAPI`, `Qwen3-TTS`, `Chatterbox`, `OpenAI`, `DeepInfra`, etc.)
/// - Transparent SHA-256 disk cache lookup & write-through
pub async fn synthesize_with_cache(
    config: &TtsConfiguration,
    request: &SynthesisRequest,
    cache: Option<&DiskAudioCache>,
    onnx_engine: Option<Arc<OnnxTtsEngine>>,
) -> Result<SynthesisPayload, CoreError> {
    let mut effective_req = request.clone();
    let effective_onnx_pack = if config.active_provider == TtsProviderKind::LocalOnnx {
        let base_pref = if request.is_dialogue
            && config.theater_dialogue_enabled
            && !config.dialogue_onnx_pack_id.trim().is_empty()
        {
            config.dialogue_onnx_pack_id.trim()
        } else if !request.voice_id.trim().is_empty()
            && (request.voice_id.starts_with("kokoro_") || request.voice_id.starts_with("piper_"))
        {
            request.voice_id.trim()
        } else if config.local_onnx_pack_id.trim().is_empty() {
            "kokoro_es_ef_dora"
        } else {
            config.local_onnx_pack_id.trim()
        };

        let resolved = onnx_engine
            .as_ref()
            .map(|e| e.manager().resolve_pack_for_language(base_pref, &request.language))
            .unwrap_or_else(|| base_pref.to_string());

        // Apply Kokoro Voice Alchemy blend if configured and not overridden per-request
        if effective_req.blend_voice_id.is_none()
            && !request.is_dialogue
            && config.kokoro_blend_ratio > 0.01
            && !config.kokoro_blend_pack_id.trim().is_empty()
        {
            effective_req.blend_voice_id = Some(config.kokoro_blend_pack_id.trim().to_string());
            effective_req.blend_ratio = Some(config.kokoro_blend_ratio);
        }

        resolved
    } else {
        String::new()
    };

    let namespace = build_cache_namespace(config, &effective_req, &effective_onnx_pack);
    let cache_key = DiskAudioCache::compute_key(&namespace, &effective_req.text);

    if config.enable_audio_cache {
        if let Some(disk_cache) = cache {
            if let Some(hit) = disk_cache.get(&cache_key) {
                return Ok(hit);
            }
        }
    }

    let (audio_bytes, payload) = match config.active_provider {
        TtsProviderKind::LocalOnnx => {
            let engine = onnx_engine.ok_or_else(|| CoreError::TtsProvider {
                status: 500,
                message: "Motor ONNX local no inicializado en este entorno.".into(),
            })?;
            let pack_id = effective_onnx_pack;
            let req_for_onnx = effective_req.clone();
            tokio::task::spawn_blocking(move || engine.synthesize(&pack_id, &req_for_onnx))
                .await
                .map_err(|e| CoreError::TtsProvider {
                    status: 500,
                    message: format!("Error interno en hilo ONNX: {e}"),
                })??
        }
        TtsProviderKind::ElevenLabs => synthesize_elevenlabs(config, &effective_req).await?,
        TtsProviderKind::OpenaiCompatible => {
            synthesize_openai_compatible(config, &effective_req).await?
        }
        TtsProviderKind::SystemNative => {
            return Err(CoreError::TtsProvider {
                status: 400,
                message: "La voz del sistema se reproduce directamente en el frontend.".into(),
            });
        }
    };

    if config.enable_audio_cache {
        if let Some(disk_cache) = cache {
            let _ = disk_cache.put(&cache_key, &audio_bytes, &payload);
        }
    }

    Ok(payload)
}

fn build_cache_namespace(
    config: &TtsConfiguration,
    req: &SynthesisRequest,
    effective_onnx_pack: &str,
) -> String {
    match config.active_provider {
        TtsProviderKind::LocalOnnx => format!(
            "local_onnx_v2::{}::{}::{}::{:.2}::{:.2}",
            effective_onnx_pack,
            req.language,
            req.blend_voice_id.as_deref().unwrap_or(""),
            req.blend_ratio.unwrap_or(0.0),
            req.speed
        ),
        TtsProviderKind::ElevenLabs => format!(
            "elevenlabs::{}::{}::{:.2}::{:.2}",
            config.eleven_labs_model_id,
            req.voice_id,
            config.eleven_labs_stability,
            config.eleven_labs_style
        ),
        TtsProviderKind::OpenaiCompatible => format!(
            "openai_compat::{}::{}::{}::{}",
            config.generic_base_url.trim_end_matches('/'),
            config.generic_model,
            req.voice_id,
            config.generic_response_format
        ),
        TtsProviderKind::SystemNative => format!("system::{}::{}", req.language, req.voice_id),
    }
}

#[derive(Debug, Deserialize)]
struct ElevenLabsTimestampResponse {
    audio_base64: Option<String>,
    alignment: Option<ElevenLabsAlignment>,
}

#[derive(Debug, Deserialize)]
struct ElevenLabsAlignment {
    characters: Vec<String>,
    character_start_times_seconds: Vec<f64>,
    character_end_times_seconds: Vec<f64>,
}

async fn synthesize_elevenlabs(
    config: &TtsConfiguration,
    request: &SynthesisRequest,
) -> Result<(Vec<u8>, SynthesisPayload), CoreError> {
    let key = config.eleven_labs_api_key.trim();
    if key.is_empty() {
        return Err(CoreError::TtsProvider {
            status: 401,
            message: "Falta tu API Key de ElevenLabs. Configúrala en Estudio de Voz o usa un motor Open Source gratuito.".into(),
        });
    }

    let voice_id = if request.voice_id.trim().is_empty() {
        "EXAVITQu4vr4xnSDxMaL"
    } else {
        request.voice_id.trim()
    };

    let url = format!(
        "{ELEVENLABS_BASE}/text-to-speech/{voice_id}/with-timestamps?output_format=mp3_44100_128"
    );

    let mut body = json!({
        "text": request.text,
        "model_id": config.eleven_labs_model_id,
        "voice_settings": {
            "stability": config.eleven_labs_stability.clamp(0.0, 1.0),
            "similarity_boost": config.eleven_labs_similarity_boost.clamp(0.0, 1.0),
            "style": config.eleven_labs_style.clamp(0.0, 1.0),
            "use_speaker_boost": true,
        }
    });

    if let Some(prev) = request.previous_text.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        let tail: String = prev.chars().rev().take(180).collect::<String>().chars().rev().collect();
        body["previous_text"] = Value::String(tail);
    }
    if let Some(next) = request.next_text.as_deref().map(str::trim).filter(|s| !s.is_empty()) {
        let head: String = next.chars().take(180).collect();
        body["next_text"] = Value::String(head);
    }

    let client = Client::builder()
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(|e| CoreError::Network(e.to_string()))?;

    let res = client
        .post(&url)
        .header("xi-api-key", key)
        .header("Accept", "application/json")
        .json(&body)
        .send()
        .await
        .map_err(|e| CoreError::Network(e.to_string()))?;

    let status = res.status().as_u16();
    if !(200..300).contains(&status) {
        let detail = res.text().await.unwrap_or_default();
        return Err(CoreError::TtsProvider {
            status,
            message: detail.chars().take(180).collect(),
        });
    }

    let decoded: ElevenLabsTimestampResponse = res
        .json()
        .await
        .map_err(|e| CoreError::Network(format!("JSON inválido de ElevenLabs: {e}")))?;

    let audio_b64 = decoded.audio_base64.ok_or_else(|| CoreError::TtsProvider {
        status: 502,
        message: "ElevenLabs devolvió respuesta sin audio_base64.".into(),
    })?;

    let audio_bytes = BASE64
        .decode(&audio_b64)
        .map_err(|e| CoreError::Network(format!("Base64 inválido: {e}")))?;

    let mut boundaries = decoded
        .alignment
        .map(|a| {
            from_elevenlabs_alignment(
                &a.characters,
                &a.character_start_times_seconds,
                &a.character_end_times_seconds,
            )
        })
        .unwrap_or_default();

    let has_native = !boundaries.is_empty();
    let duration_ms = if has_native {
        boundaries.last().map(|b| b.end_ms).unwrap_or(1000)
    } else {
        // 128 kbps MP3 ~ 16000 bytes/sec
        ((audio_bytes.len() as f64 / 16000.0) * 1000.0).round() as u64
    };

    if !has_native {
        boundaries = estimate_word_boundaries(&request.text, duration_ms);
    }

    let payload = SynthesisPayload {
        audio_base64: audio_b64,
        mime_type: "audio/mpeg".to_string(),
        duration_ms,
        word_boundaries: boundaries,
        from_cache: false,
        has_native_alignment: has_native,
    };

    Ok((audio_bytes, payload))
}

async fn synthesize_openai_compatible(
    config: &TtsConfiguration,
    request: &SynthesisRequest,
) -> Result<(Vec<u8>, SynthesisPayload), CoreError> {
    let base = config.generic_base_url.trim().trim_end_matches('/');
    if base.is_empty() {
        return Err(CoreError::TtsProvider {
            status: 400,
            message: "Configura la URL base del servidor TTS compatible con OpenAI en Estudio de Voz.".into(),
        });
    }

    let endpoint = if base.ends_with("/audio/speech") {
        base.to_string()
    } else {
        format!("{base}/audio/speech")
    };

    let client = Client::builder()
        .timeout(Duration::from_secs(30))
        .build()
        .map_err(|e| CoreError::Network(e.to_string()))?;

    let mut req_builder = client
        .post(&endpoint)
        .header("Accept", "audio/*")
        .json(&json!({
            "model": if config.generic_model.trim().is_empty() { "kokoro" } else { config.generic_model.trim() },
            "input": request.text,
            "voice": if request.voice_id.trim().is_empty() { "ef_dora" } else { request.voice_id.trim() },
            "response_format": config.generic_response_format,
            "speed": request.speed.clamp(0.5, 2.5),
        }));

    if !config.generic_api_key.trim().is_empty() {
        req_builder = req_builder.bearer_auth(config.generic_api_key.trim());
    }

    let res = req_builder
        .send()
        .await
        .map_err(|e| CoreError::Network(format!("No se pudo conectar con {base}: {e}")))?;

    let status = res.status().as_u16();
    let content_type = res
        .headers()
        .get("content-type")
        .and_then(|v| v.to_str().ok())
        .unwrap_or("")
        .to_string();

    if !(200..300).contains(&status) {
        let detail = res.text().await.unwrap_or_default();
        return Err(CoreError::TtsProvider {
            status,
            message: detail.chars().take(180).collect(),
        });
    }

    let bytes = res
        .bytes()
        .await
        .map_err(|e| CoreError::Network(e.to_string()))?
        .to_vec();

    if bytes.is_empty() {
        return Err(CoreError::TtsProvider {
            status: 502,
            message: "El servidor TTS devolvió un audio vacío.".into(),
        });
    }

    let is_wav = config.generic_response_format == "wav" || content_type.contains("wav");
    let mime_type = if is_wav {
        "audio/wav".to_string()
    } else if config.generic_response_format == "opus" {
        "audio/ogg".to_string()
    } else {
        "audio/mpeg".to_string()
    };

    let duration_ms = if is_wav {
        parse_wav_duration_ms(&bytes)
    } else {
        None
    }
    .unwrap_or_else(|| {
        (((bytes.len() as f64 / 16000.0) * 1000.0).round() as u64).clamp(350, 600_000)
    });

    let boundaries = estimate_word_boundaries(&request.text, duration_ms);
    let payload = SynthesisPayload {
        audio_base64: BASE64.encode(&bytes),
        mime_type,
        duration_ms,
        word_boundaries: boundaries,
        from_cache: false,
        has_native_alignment: false,
    };

    Ok((bytes, payload))
}

/// Fetches the user's real voice catalog from ElevenLabs `/v1/voices`.
pub async fn list_elevenlabs_voices(api_key: &str) -> Result<Vec<VoiceProfile>, CoreError> {
    let key = api_key.trim();
    if key.is_empty() {
        return Ok(Vec::new());
    }

    let client = Client::builder()
        .timeout(Duration::from_secs(12))
        .build()
        .map_err(|e| CoreError::Network(e.to_string()))?;

    let res = client
        .get(format!("{ELEVENLABS_BASE}/voices"))
        .header("xi-api-key", key)
        .header("Accept", "application/json")
        .send()
        .await
        .map_err(|e| CoreError::Network(e.to_string()))?;

    if !res.status().is_success() {
        return Err(CoreError::TtsProvider {
            status: res.status().as_u16(),
            message: "No se pudieron cargar las voces de ElevenLabs.".into(),
        });
    }

    let json: Value = res
        .json()
        .await
        .map_err(|e| CoreError::Network(e.to_string()))?;
    let voices = json["voices"]
        .as_array()
        .cloned()
        .unwrap_or_default()
        .into_iter()
        .filter_map(|v| {
            let id = v["voice_id"].as_str()?.to_string();
            let name = v["name"].as_str().unwrap_or("Voz ElevenLabs").to_string();
            let labels = &v["labels"];
            Some(VoiceProfile {
                id,
                name,
                language: labels["language"].as_str().unwrap_or("es").to_string(),
                provider_kind: TtsProviderKind::ElevenLabs,
                accent: labels["accent"].as_str().map(str::to_string),
                gender: labels["gender"].as_str().map(str::to_string),
                description: labels["description"].as_str().map(str::to_string),
            })
        })
        .collect();

    Ok(voices)
}
