use base64::{engine::general_purpose::STANDARD as BASE64, Engine as _};
use serde::{Deserialize, Serialize};
use sha2::{Digest, Sha256};
use std::path::{Path, PathBuf};

use crate::models::{AudioCacheStats, CoreError, SynthesisPayload, WordBoundary};

#[derive(Debug, Serialize, Deserialize)]
#[serde(rename_all = "camelCase")]
struct CacheMeta {
    ext: String,
    mime_type: String,
    duration_ms: u64,
    has_native_alignment: bool,
    word_boundaries: Vec<WordBoundary>,
}

/// Content-addressed SHA-256 disk audio cache (`hash(namespace + text)`).
///
/// Reuses previously synthesized audiobook fragments across sessions so
/// rewinding is instant and cloud API credits (like ElevenLabs) are never wasted.
#[derive(Debug, Clone)]
pub struct DiskAudioCache {
    root: PathBuf,
}

impl DiskAudioCache {
    pub fn new(root: impl AsRef<Path>) -> Result<Self, CoreError> {
        let root_path = root.as_ref().to_path_buf();
        std::fs::create_dir_all(&root_path)?;
        Ok(Self { root: root_path })
    }

    pub fn compute_key(namespace: &str, text: &str) -> String {
        let mut hasher = Sha256::new();
        hasher.update(namespace.as_bytes());
        hasher.update(b"::");
        hasher.update(text.as_bytes());
        hex::encode(hasher.finalize())
    }

    pub fn get(&self, key: &str) -> Option<SynthesisPayload> {
        let meta_path = self.root.join(format!("{key}.json"));
        let raw_meta = std::fs::read_to_string(meta_path).ok()?;
        let meta: CacheMeta = serde_json::from_str(&raw_meta).ok()?;

        let audio_path = self.root.join(format!("{key}.{}", meta.ext));
        let bytes = std::fs::read(audio_path).ok()?;

        Some(SynthesisPayload {
            audio_base64: BASE64.encode(bytes),
            mime_type: meta.mime_type,
            duration_ms: meta.duration_ms,
            word_boundaries: meta.word_boundaries,
            from_cache: true,
            has_native_alignment: meta.has_native_alignment,
        })
    }

    pub fn put(&self, key: &str, audio_bytes: &[u8], payload: &SynthesisPayload) -> Result<(), CoreError> {
        let ext = if payload.mime_type.contains("wav") {
            "wav"
        } else if payload.mime_type.contains("ogg") || payload.mime_type.contains("opus") {
            "ogg"
        } else {
            "mp3"
        };

        let audio_path = self.root.join(format!("{key}.{ext}"));
        let meta_path = self.root.join(format!("{key}.json"));

        std::fs::write(audio_path, audio_bytes)?;
        let meta = CacheMeta {
            ext: ext.to_string(),
            mime_type: payload.mime_type.clone(),
            duration_ms: payload.duration_ms,
            has_native_alignment: payload.has_native_alignment,
            word_boundaries: payload.word_boundaries.clone(),
        };
        std::fs::write(meta_path, serde_json::to_string(&meta)?)?;
        Ok(())
    }

    pub fn stats(&self) -> AudioCacheStats {
        let mut entry_count = 0usize;
        let mut total_bytes = 0u64;

        if let Ok(entries) = std::fs::read_dir(&self.root) {
            for entry in entries.flatten() {
                if let Ok(meta) = entry.metadata() {
                    if meta.is_file() {
                        total_bytes += meta.len();
                        if entry
                            .path()
                            .extension()
                            .is_some_and(|e| e == "json")
                        {
                            entry_count += 1;
                        }
                    }
                }
            }
        }

        AudioCacheStats {
            entry_count,
            total_bytes,
        }
    }

    pub fn clear(&self) -> Result<(), CoreError> {
        if let Ok(entries) = std::fs::read_dir(&self.root) {
            for entry in entries.flatten() {
                let _ = std::fs::remove_file(entry.path());
            }
        }
        Ok(())
    }
}
