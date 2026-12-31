use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use cronista_core::documents::parsers::import_document_bytes;
use cronista_core::documents::text_normalizer::normalize_for_speech;
use cronista_core::documents::xray::{query_reader_memory, suggest_chapter_ambient_mood};
use cronista_core::models::{
    AudioCacheStats, Book, NarrationRules, ReaderMemoryResult, SynthesisPayload, SynthesisRequest,
    TtsConfiguration, VoiceProfile,
};
use cronista_core::tts::audio_cache::DiskAudioCache;
use cronista_core::tts::local_onnx::{
    builtin_onnx_catalog, OnnxModelManager, OnnxTtsEngine, OnnxVoicePack,
};
use cronista_core::tts::providers::{list_elevenlabs_voices, synthesize_with_cache};
use cronista_core::tts::wav_encoder::concatenate_wav_chunks;
use std::sync::{Arc, Mutex};
use tauri::{Manager, State};

struct AppRuntime {
    cache: Mutex<Option<DiskAudioCache>>,
    onnx: Mutex<Option<Arc<OnnxTtsEngine>>>,
}

#[tauri::command]
fn import_document(file_name: String, bytes_base64: String) -> Result<Book, String> {
    let raw = BASE64
        .decode(bytes_base64)
        .map_err(|e| format!("Base64 inválido: {e}"))?;
    import_document_bytes(&file_name, &raw).map_err(|e| e.to_string())
}

#[tauri::command]
fn normalize_sentence(text: String, rules: NarrationRules, language: String) -> String {
    normalize_for_speech(&text, &rules, &language)
}

#[tauri::command]
fn search_reader_memory(
    book: Book,
    query: String,
    up_to_sentence_index: usize,
) -> ReaderMemoryResult {
    query_reader_memory(&book, &query, up_to_sentence_index)
}

#[tauri::command]
fn detect_chapter_mood(chapter_text: String) -> String {
    suggest_chapter_ambient_mood(&chapter_text).to_string()
}

#[tauri::command]
async fn synthesize_sentence(
    config: TtsConfiguration,
    request: SynthesisRequest,
    runtime: State<'_, AppRuntime>,
) -> Result<SynthesisPayload, String> {
    let cache_clone = runtime.cache.lock().ok().and_then(|g| g.clone());
    let onnx_clone = runtime.onnx.lock().ok().and_then(|g| g.clone());
    synthesize_with_cache(&config, &request, cache_clone.as_ref(), onnx_clone)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn list_onnx_voice_packs(runtime: State<'_, AppRuntime>) -> Vec<OnnxVoicePack> {
    runtime
        .onnx
        .lock()
        .ok()
        .and_then(|g| g.as_ref().map(|e| e.manager().list_packs()))
        .unwrap_or_else(builtin_onnx_catalog)
}

#[tauri::command]
async fn download_onnx_voice_pack(
    pack_id: String,
    runtime: State<'_, AppRuntime>,
) -> Result<OnnxVoicePack, String> {
    let engine = runtime
        .onnx
        .lock()
        .ok()
        .and_then(|g| g.clone())
        .ok_or_else(|| "Gestor ONNX no disponible.".to_string())?;
    engine
        .manager()
        .download_pack(&pack_id)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn delete_onnx_voice_pack(pack_id: String, runtime: State<'_, AppRuntime>) -> Result<(), String> {
    if let Ok(guard) = runtime.onnx.lock() {
        if let Some(engine) = guard.as_ref() {
            engine.evict_pack(&pack_id);
            engine
                .manager()
                .delete_pack(&pack_id)
                .map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

#[tauri::command]
async fn fetch_elevenlabs_voices(api_key: String) -> Result<Vec<VoiceProfile>, String> {
    list_elevenlabs_voices(&api_key)
        .await
        .map_err(|e| e.to_string())
}

#[tauri::command]
fn get_cache_stats(runtime: State<'_, AppRuntime>) -> AudioCacheStats {
    runtime
        .cache
        .lock()
        .ok()
        .and_then(|g| g.as_ref().map(DiskAudioCache::stats))
        .unwrap_or(AudioCacheStats {
            entry_count: 0,
            total_bytes: 0,
        })
}

#[tauri::command]
fn clear_audio_cache(runtime: State<'_, AppRuntime>) -> Result<(), String> {
    if let Ok(guard) = runtime.cache.lock() {
        if let Some(cache) = guard.as_ref() {
            cache.clear().map_err(|e| e.to_string())?;
        }
    }
    Ok(())
}

#[tauri::command]
fn export_chapter_wav(
    wav_chunks_base64: Vec<String>,
    gap_ms: Option<u32>,
) -> Result<String, String> {
    let mut chunks = Vec::with_capacity(wav_chunks_base64.len());
    for b64 in wav_chunks_base64 {
        let bytes = BASE64
            .decode(b64)
            .map_err(|e| format!("Fragmento WAV inválido: {e}"))?;
        chunks.push(bytes);
    }

    let merged = concatenate_wav_chunks(&chunks, gap_ms.unwrap_or(260))
        .ok_or_else(|| "No hay fragmentos WAV válidos para concatenar.".to_string())?;

    Ok(BASE64.encode(merged))
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .setup(|app| {
            let cache_dir = app
                .path()
                .app_cache_dir()
                .ok()
                .map(|d| d.join("cronista_audio_cache"));
            let cache = cache_dir.and_then(|dir| DiskAudioCache::new(dir).ok());

            let models_dir = app
                .path()
                .app_data_dir()
                .ok()
                .map(|d| d.join("cronista_onnx_models"));
            let onnx = models_dir
                .and_then(|dir| OnnxModelManager::new(dir).ok())
                .map(OnnxTtsEngine::new);

            app.manage(AppRuntime {
                cache: Mutex::new(cache),
                onnx: Mutex::new(onnx),
            });
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            import_document,
            normalize_sentence,
            search_reader_memory,
            detect_chapter_mood,
            synthesize_sentence,
            list_onnx_voice_packs,
            download_onnx_voice_pack,
            delete_onnx_voice_pack,
            fetch_elevenlabs_voices,
            get_cache_stats,
            clear_audio_cache,
            export_chapter_wav,
        ])
        .run(tauri::generate_context!())
        .expect("Error ejecutando Cronista (Tauri v2)");
}
