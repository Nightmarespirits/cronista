# Cronista — Tauri v2 + Rust + React

**Lector de libros electrónicos de próxima generación enfocado en narración tipo audiolibro.**  
Construido con **Tauri v2 + Rust** (núcleo nativo multiplataforma para Android, iOS, Windows, macOS y Linux) y una interfaz editorial propia en **React + TypeScript + CSS**.

> **Nota de ramas:** El prototipo inicial en Flutter quedó resguardado en la rama [`archive/flutter`](../../tree/archive/flutter). La rama principal (`main`) aloja la arquitectura **Tauri v2 + Rust**.

---

## Arquitectura del Proyecto

```text
cronista/
├── crates/
│   └── cronista-core/         # Núcleo puro en Rust (100% portable a Android/iOS/Desktop)
│       └── src/
│           ├── models.rs      # Modelos canónicos Book, Chapter, Sentence, WordBoundary, TtsConfiguration
│           ├── documents/
│           │   ├── parsers.rs           # Parsers nativos EPUB 2/3, PDF (lopdf), DOCX, Markdown, TXT
│           │   ├── pdf_cleaner.rs       # Limpiador inteligente PDF: headers/footers, paginación, guiones y costura entre páginas
│           │   ├── sentence_splitter.rs # Divisor ES/EN con abreviaturas y detección de diálogos
│           │   └── text_normalizer.rs   # Diccionario Regex, salto de citas [1] y URLs
│           └── tts/
│               ├── local_onnx.rs        # Motor ONNX Runtime nativo (ort 2.0) + gestor de modelos Piper VITS ES/EN offline
│               ├── spanish_g2p.rs       # Conversor IPA Español/Inglés puro en Rust (0 dependencias externas / sin espeak-ng)
│               ├── providers.rs         # Router HTTP sin CORS: ONNX Local, ElevenLabs (/with-timestamps + prosodia) y API Genérica
│               ├── audio_cache.rs       # Caché SHA-256 en disco (reutiliza audio y ahorra créditos API)
│               ├── word_aligner.rs      # Alineación exacta carácter->palabra y estimador silábico-prosódico
│               └── wav_encoder.rs       # Codificador WAV PCM 16-bit y concatenador de capítulos
├── src-tauri/                 # Contenedor Tauri v2 (Android, iOS, Desktop) y comandos IPC tipados
└── src/                       # Interfaz editorial en React + TypeScript + Vanilla CSS
    ├── core/                  # Bridge dual (Rust Tauri / Web Preview), AudiobookEngine con prefetching y storage IndexedDB
    └── components/            # Estantería, Lector inmersivo con karaoke, Reproductor Audiolibro y Estudio de Voz
```

---

## Capacidades Clave

- **ONNX Open Source Nativo por Defecto (\$0 · 100% Offline)** + **Extensible a cualquier proveedor**:
  - **Motor ONNX Local en Rust (`ort 2.0`)**: ejecuta modelos neuronales abiertos **Piper VITS** en Español (`es-MX` Claudia HD / Aldo, `es-ES` David, `es-AR` Daniela) e Inglés (`en-US` Lessac, `en-GB` Cori) directamente en CPU con un conversor **G2P IPA en Rust puro** (sin necesidad de `espeak-ng`) y descarga directa desde Hugging Face.
  - **Voz del Sistema** instantánea offline en Español e Inglés con karaoke nativo.
  - **Conector Universal OpenAI-Compatible** desde Rust (sin CORS) con presets de 1 toque para **Kokoro-FastAPI (ES/EN)**, **Qwen3-TTS**, **OpenAI TTS** y **DeepInfra**.
  - **ElevenLabs Nativo** usando `/v1/text-to-speech/{voice_id}/with-timestamps` + continuidad prosódica (`previous_text` / `next_text`) y sincronización de voces de cuenta.
- **Limpieza inteligente de documentos**: extrae y limpia **EPUB 2/3, PDF, DOCX, Markdown y TXT** eliminando cabeceras/pies repetitivos y números de página para lograr una narración continua tipo audiolibro.
- **Experiencia de lectura moderna**: 4 temas editoriales (*Papel Marfil*, *Pergamino*, *Tinta Nocturna*, *OLED*), resaltado palabra por palabra, navegación libre con píldora *"Volver al narrador"*, temporizador de sueño (*Fin de capítulo* con *fade-out*) y diccionario Regex de pronunciación.

---

## Comandos de Desarrollo

### 1. Pruebas del núcleo Rust (`cronista-core`)
```bash
cargo test -p cronista-core
```

### 2. Frontend (Web Preview & Tests)
```bash
npm install
npm test
npm run dev
```

### 3. App Nativa Tauri v2 (Desktop y Android)
```bash
# Escritorio (Linux/macOS/Windows)
npm run tauri dev

# Android (requiere Android SDK/NDK y targets Rust: rustup target add aarch64-linux-android)
npm run tauri android init
npm run tauri android dev
```
