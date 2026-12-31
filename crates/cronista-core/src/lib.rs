pub mod documents;
pub mod models;
pub mod tts;

#[cfg(test)]
mod tests {
    use std::io::{Cursor, Write};
    use zip::write::SimpleFileOptions;
    use zip::ZipWriter;

    use crate::documents::parsers::parse_epub;
    use crate::documents::pdf_cleaner::{clean_pdf_pages_to_chapters, PdfExtractedPage};
    use crate::documents::sentence_splitter::{detect_language, split_sentences};
    use crate::documents::text_normalizer::normalize_for_speech;
    use crate::models::{NarrationRules, PronunciationRule, SynthesisPayload};
    use crate::tts::audio_cache::DiskAudioCache;
    use crate::tts::wav_encoder::{
        concatenate_wav_chunks, encode_float32_mono_wav, parse_wav_duration_ms,
    };
    use crate::tts::word_aligner::{estimate_word_boundaries, from_elevenlabs_alignment};

    #[test]
    fn sentence_splitter_preserves_spanish_english_abbreviations() {
        let text = "El Dr. Valdivia llegó a las ocho. ¿Escuchaste la voz? ¡Qué claridad!";
        let parts = split_sentences(text);
        assert_eq!(
            parts,
            vec![
                "El Dr. Valdivia llegó a las ocho.",
                "¿Escuchaste la voz?",
                "¡Qué claridad!",
            ]
        );
        assert_eq!(detect_language(text), "es");
        assert_eq!(
            detect_language("The brass lighthouse broadcasts acoustic ripples across the ocean."),
            "en"
        );
    }

    #[test]
    fn pdf_cleaner_removes_headers_numbers_and_stitches_pages() {
        let pages = vec![
            PdfExtractedPage {
                page_number: 1,
                raw_text: "CRÓNICAS DEL VIENTO\nCapítulo 1 El inicio\nLa narra-\nción comenzó al caer la tarde y los barcos espera-\nPágina 1".into(),
            },
            PdfExtractedPage {
                page_number: 2,
                raw_text: "CRÓNICAS DEL VIENTO\nban en silencio junto al muelle antiguo.\n—Todo está listo —dijo el capitán.\nPágina 2".into(),
            },
            PdfExtractedPage {
                page_number: 3,
                raw_text: "CRÓNICAS DEL VIENTO\nEl viaje continuó bajo las estrellas.\nPágina 3".into(),
            },
        ];

        let chapters = clean_pdf_pages_to_chapters(&pages, "Fallback");
        assert!(!chapters.is_empty());

        let joined: String = chapters
            .iter()
            .flat_map(|c| c.paragraphs.iter())
            .map(|p| p.text.as_str())
            .collect::<Vec<_>>()
            .join("\n");

        assert!(!joined.contains("CRÓNICAS DEL VIENTO"));
        assert!(!joined.contains("Página 1"));
        assert!(!joined.contains("Página 2"));
        assert!(joined.contains("narración comenzó"));
        assert!(joined.contains("esperaban en silencio"));
    }

    #[test]
    fn text_normalizer_skips_citations_urls_and_applies_regex() {
        let rules = NarrationRules {
            custom_rules: vec![PronunciationRule {
                id: "cap".into(),
                pattern: r"\bCap\.\s*(\d+)".into(),
                replacement: "Capítulo $1".into(),
                is_regex: true,
                case_sensitive: false,
                enabled: true,
            }],
            ..NarrationRules::default()
        };

        let out = normalize_for_speech(
            "El Dr. Méndez citó el Cap. 4 [12] en https://cronista.dev hoy.",
            &rules,
            "es",
        );

        assert!(out.contains("Doctor Méndez"));
        assert!(out.contains("Capítulo 4"));
        assert!(!out.contains("[12]"));
        assert!(!out.contains("https://"));
    }

    #[test]
    fn epub_parser_extracts_metadata_and_sentences() {
        let mut cursor = Cursor::new(Vec::new());
        {
            let mut zip = ZipWriter::new(&mut cursor);
            let opts = SimpleFileOptions::default();

            zip.start_file("META-INF/container.xml", opts).unwrap();
            zip.write_all(
                br#"<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>"#,
            )
            .unwrap();

            zip.start_file("OEBPS/content.opf", opts).unwrap();
            zip.write_all(
                br#"<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Relatos en Rust</dc:title>
    <dc:creator>Cronista Press</dc:creator>
    <dc:language>es</dc:language>
  </metadata>
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine><itemref idref="ch1"/></spine>
</package>"#,
            )
            .unwrap();

            zip.start_file("OEBPS/ch1.xhtml", opts).unwrap();
            zip.write_all(
                r#"<html xmlns="http://www.w3.org/1999/xhtml"><body>
  <h1>Prólogo</h1>
  <p>Primera oración narrada. Segunda oración con calma.</p>
</body></html>"#
                    .as_bytes(),
            )
            .unwrap();
            zip.finish().unwrap();
        }

        let book = parse_epub("ep1", cursor.get_ref(), "Fallback").unwrap();
        assert_eq!(book.title, "Relatos en Rust");
        assert_eq!(book.author, "Cronista Press");
        assert_eq!(book.language, "es");
        assert_eq!(book.chapters.len(), 1);
        assert_eq!(book.chapters[0].title, "Prólogo");
        let total_sentences: usize = book.chapters[0]
            .paragraphs
            .iter()
            .map(|p| p.sentences.len())
            .sum();
        assert_eq!(total_sentences, 3);
    }

    #[test]
    fn word_aligner_wav_encoder_and_disk_cache_work_end_to_end() {
        let chars: Vec<String> = "Hola mundo".chars().map(|c| c.to_string()).collect();
        let starts = vec![0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9];
        let ends = vec![0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0];
        let aligned = from_elevenlabs_alignment(&chars, &starts, &ends);
        assert_eq!(aligned.len(), 2);
        assert_eq!(aligned[0].word, "Hola");
        assert_eq!(aligned[1].word, "mundo");

        let estimated = estimate_word_boundaries("Hola, mundo bonito.", 1500);
        assert_eq!(estimated.len(), 3);

        let wav1 = encode_float32_mono_wav(&vec![0.0f32; 2400], 24000);
        assert_eq!(parse_wav_duration_ms(&wav1), Some(100));
        let merged = concatenate_wav_chunks(&[wav1.clone(), wav1.clone()], 100).unwrap();
        assert_eq!(parse_wav_duration_ms(&merged), Some(300));

        let temp = tempfile::tempdir().unwrap();
        let cache = DiskAudioCache::new(temp.path()).unwrap();
        let key = DiskAudioCache::compute_key("kokoro::ef_dora", "Hola mundo");
        let payload = SynthesisPayload {
            audio_base64: String::new(),
            mime_type: "audio/wav".into(),
            duration_ms: 100,
            word_boundaries: aligned,
            from_cache: false,
            has_native_alignment: true,
        };
        cache.put(&key, &wav1, &payload).unwrap();
        let hit = cache.get(&key).unwrap();
        assert!(hit.from_cache);
        assert_eq!(hit.duration_ms, 100);
        assert_eq!(cache.stats().entry_count, 1);
    }

    #[test]
    fn spanish_g2p_and_onnx_model_manager_work_offline() {
        use crate::tts::local_onnx::OnnxModelManager;
        use crate::tts::spanish_g2p::{encode_piper_phoneme_ids, spanish_to_ipa};
        use std::collections::HashMap;

        let ipa = spanish_to_ipa("¡Hola, señor cronista! El río corre rápido.");
        assert!(ipa.contains(&"ɲ".to_string())); // ñ -> ɲ
        assert!(ipa.contains(&"ˈ".to_string())); // stressed í / á
        assert!(ipa.contains(&"r".to_string())); // rr / initial r -> trilled r
        assert!(!ipa.contains(&"h".to_string())); // silent h

        let mut map = HashMap::new();
        map.insert("_".to_string(), vec![0]);
        map.insert("^".to_string(), vec![1]);
        map.insert("$".to_string(), vec![2]);
        map.insert("ˈ".to_string(), vec![9]);
        map.insert("o".to_string(), vec![10]);
        map.insert("l".to_string(), vec![11]);
        map.insert("a".to_string(), vec![12]);

        let ids = encode_piper_phoneme_ids(&spanish_to_ipa("hola"), &map);
        assert_eq!(ids, vec![1, 0, 9, 0, 10, 0, 11, 0, 12, 0, 2]);

        // Verify natural espeak-ng / Kokoro Spanish vowel-nucleus stress on agudas & llanas
        assert_eq!(spanish_to_ipa("original").join(""), "oɾixinˈal");
        assert_eq!(spanish_to_ipa("aventuras").join(""), "aβentˈuɾas");
        assert_eq!(spanish_to_ipa("manual").join(""), "manuˈal");

        let temp = tempfile::tempdir().unwrap();
        let manager = OnnxModelManager::new(temp.path()).unwrap();
        let packs = manager.list_packs();
        assert!(packs.len() >= 6);
        assert!(packs.iter().any(|p| p.id == "piper_es_mx_claude"));
        assert!(packs.iter().all(|p| !p.installed));

        // Simulate installed pack files on disk
        let dir = manager.pack_dir("piper_es_mx_claude");
        std::fs::create_dir_all(&dir).unwrap();
        std::fs::write(manager.model_path("piper_es_mx_claude"), b"onnx").unwrap();
        std::fs::write(manager.config_path("piper_es_mx_claude"), b"{}").unwrap();
        assert!(manager.is_installed("piper_es_mx_claude"));

        manager.delete_pack("piper_es_mx_claude").unwrap();
        assert!(!manager.is_installed("piper_es_mx_claude"));
    }

    #[test]
    fn kokoro_82m_tokenizer_style_vector_and_shared_storage_work() {
        use crate::documents::parsers::decode_html_entities;
        use crate::tts::local_onnx::{
            parse_kokoro_style_vector, parse_kokoro_vocab, split_into_onnx_clauses,
            OnnxArchitecture, OnnxModelManager,
        };
        use crate::tts::spanish_g2p::{encode_kokoro_phoneme_ids, spanish_to_ipa};

        assert_eq!(
            decode_html_entities("desde ni&ntilde;os, sue&#241;os y &iquest;preguntas?"),
            "desde niños, sueños y ¿preguntas?"
        );

        let long_sentence = "Las crónicas del observatorio antiguo (Ancient Observatory, en su edición original ilustrada), a menudo citadas como manual del navegante, constituyen una obra técnica creada por el astrónomo, cartógrafo y escritor europeo Carlos Valdivia, más conocido bajo su seudónimo literario.";
        let clauses = split_into_onnx_clauses(long_sentence, 175);
        assert!(clauses.len() >= 2);
        assert!(clauses.iter().all(|c| c.chars().count() <= 185));

        let tokenizer_json = r#"{
            "model": {
                "vocab": {
                    "ˈ": 156,
                    "o": 57,
                    "l": 54,
                    "a": 43,
                    " ": 16
                }
            }
        }"#;
        let vocab = parse_kokoro_vocab(tokenizer_json).unwrap();
        let ids = encode_kokoro_phoneme_ids(&spanish_to_ipa("hola"), &vocab);
        assert_eq!(ids, vec![0, 156, 57, 54, 43, 0]);

        // Build synthetic [4, 256] f32 little-endian voice.bin where row r has value r as f32
        let mut voice_bytes = Vec::with_capacity(4 * 256 * 4);
        for row in 0..4usize {
            for _ in 0..256 {
                voice_bytes.extend_from_slice(&(row as f32).to_le_bytes());
            }
        }
        let style_row_2 = parse_kokoro_style_vector(&voice_bytes, 2).unwrap();
        assert_eq!(style_row_2.len(), 256);
        assert!((style_row_2[0] - 2.0).abs() < 1e-6);
        let style_clamped = parse_kokoro_style_vector(&voice_bytes, 999).unwrap();
        assert!((style_clamped[0] - 3.0).abs() < 1e-6);

        // Verify shared Kokoro base model deduplication, language auto-resolution, and cleanup
        let temp = tempfile::tempdir().unwrap();
        let manager = OnnxModelManager::new(temp.path()).unwrap();
        let packs = manager.list_packs();
        assert!(packs
            .iter()
            .any(|p| p.id == "kokoro_es_ef_dora" && p.architecture == OnnxArchitecture::Kokoro82m));

        let shared_model = manager.model_path("kokoro_es_ef_dora");
        let shared_cfg = manager.config_path("kokoro_es_ef_dora");
        assert_eq!(shared_model, manager.model_path("kokoro_es_em_alex"));

        std::fs::create_dir_all(shared_model.parent().unwrap()).unwrap();
        std::fs::write(&shared_model, b"kokoro-q8").unwrap();
        std::fs::write(&shared_cfg, tokenizer_json).unwrap();

        // Install Dora (ES), Alex (ES), and Heart (EN)
        for id in ["kokoro_es_ef_dora", "kokoro_es_em_alex", "kokoro_en_af_heart"] {
            std::fs::create_dir_all(manager.pack_dir(id)).unwrap();
            std::fs::write(manager.voice_embedding_path(id), &voice_bytes).unwrap();
        }
        // Even if Heart (EN) was the last selected pack, a Spanish book resolves to Dora (ES)
        assert_eq!(
            manager.resolve_pack_for_language("kokoro_en_af_heart", "es"),
            "kokoro_es_ef_dora"
        );
        // And an English book keeps Heart (EN)
        assert_eq!(
            manager.resolve_pack_for_language("kokoro_en_af_heart", "en"),
            "kokoro_en_af_heart"
        );

        let bella = manager
            .list_packs()
            .into_iter()
            .find(|p| p.id == "kokoro_en_af_bella")
            .unwrap();
        assert_eq!(bella.size_mb, 1);

        manager.delete_pack("kokoro_en_af_heart").unwrap();
        manager.delete_pack("kokoro_es_ef_dora").unwrap();
        assert!(!manager.is_installed("kokoro_es_ef_dora"));
        assert!(manager.is_installed("kokoro_es_em_alex"));
        assert!(shared_model.is_file());

        manager.delete_pack("kokoro_es_em_alex").unwrap();
        assert!(!manager.is_installed("kokoro_es_em_alex"));
        assert!(!shared_model.exists());
    }

    #[test]
    fn reader_memory_xray_mood_and_kokoro_style_blending_work() {
        use crate::documents::parsers::parse_plain_text;
        use crate::documents::xray::{query_reader_memory, suggest_chapter_ambient_mood};
        use crate::models::BookFormat;
        use crate::tts::local_onnx::blend_kokoro_style_vectors;

        let primary = vec![1.0f32; 256];
        let secondary = vec![3.0f32; 256];
        let blended = blend_kokoro_style_vectors(&primary, &secondary, 0.25);
        assert_eq!(blended.len(), 256);
        assert!((blended[0] - 1.5).abs() < 1e-6);

        let manuscript = "\
## Capítulo 1: La llegada
Elena abrió el cuaderno antiguo junto al faro. El cuaderno tenía mapas astronómicos.

## Capítulo 2: El secreto final
Elena descubrió que el capitán era su hermano perdido en la niebla.";

        let book = parse_plain_text(
            "mem-book",
            manuscript,
            "Crónica del Faro",
            BookFormat::Markdown,
        )
        .unwrap();

        // Sentence indices:
        // 0: Capítulo 1: La llegada
        // 1: Elena abrió el cuaderno antiguo junto al faro.
        // 2: El cuaderno tenía mapas astronómicos.
        // 3: Capítulo 2: El secreto final
        // 4: Elena descubrió que el capitán era su hermano perdido en la niebla.
        let safe_memory = query_reader_memory(&book, "Elena", 2);
        assert_eq!(safe_memory.total_mentions_so_far, 1);
        assert_eq!(
            safe_memory.first_mention.as_ref().unwrap().sentence_global_index,
            1
        );
        assert!(safe_memory
            .recent_mentions
            .iter()
            .all(|h| !h.excerpt.contains("hermano perdido")));

        // Spoilers for "capitán" at sentence 2 must return 0 mentions!
        let spoiler_blocked = query_reader_memory(&book, "capitán", 2);
        assert_eq!(spoiler_blocked.total_mentions_so_far, 0);

        // Once reader reaches sentence 4, "capitán" becomes visible
        let unlocked = query_reader_memory(&book, "capitán", 4);
        assert_eq!(unlocked.total_mentions_so_far, 1);

        assert_eq!(
            suggest_chapter_ambient_mood("La sombra del misterio avanzaba en silencio entre la niebla."),
            "mystery"
        );
        assert_eq!(
            suggest_chapter_ambient_mood("La nave cruzó la órbita del planeta hacia la galaxia lejana."),
            "cosmos"
        );
        assert_eq!(
            suggest_chapter_ambient_mood("La lluvia golpeaba el cristal de la biblioteca llena de manuscritos."),
            "rain_library"
        );
    }
}



