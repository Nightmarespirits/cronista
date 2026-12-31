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
│           │   ├── text_normalizer.rs   # Diccionario Regex, salto de citas [1] y URLs
│           │   └── xray.rs              # Memoria del Lector Sin Spoilers + clasificador léxico de atmósfera por capítulo
│           └── tts/
│               ├── local_onnx.rs        # Motor ONNX Runtime nativo (ort 2.0): Kokoro-82M (24 kHz + Alquimia 256-dim) y Piper VITS ES/EN offline
│               ├── spanish_g2p.rs       # Conversor IPA Español/Inglés puro en Rust + tokenizadores Kokoro & Piper (sin espeak-ng)
│               ├── providers.rs         # Router HTTP sin CORS: ONNX Local, Modo Teatro Multivoz, ElevenLabs y API Genérica
│               ├── audio_cache.rs       # Caché SHA-256 en disco (reutiliza audio y ahorra créditos API)
│               ├── word_aligner.rs      # Alineación exacta carácter->palabra y estimador silábico-prosódico
│               └── wav_encoder.rs       # Codificador WAV PCM 16-bit y concatenador de capítulos
├── src-tauri/                 # Contenedor Tauri v2 (Android, iOS, Desktop) y comandos IPC tipados
│   └── gen/android/app/src/main/java/dev/cronista/app/
│       ├── CronistaMediaService.kt      # Foreground Service Android: MediaSessionCompat, pantalla de bloqueo y WakeLock
│       ├── CronistaAudioBridge.kt       # Puente JS <-> Kotlin (Android TextToSpeech nativo + control de barras y botones de volumen)
│       └── MainActivity.kt              # Insets seguros Android 12-16, paso de página con volumen y permisos de notificación
└── src/                       # Interfaz editorial en React + TypeScript + Vanilla CSS
    ├── core/                  # Bridge dual, AudiobookEngine, AmbientSoundscapeEngine (Web Audio Vocal Pocket) y storage IndexedDB
    └── components/            # Estantería, Lector paginado 3D (PageCurlOverlay), Reproductor Audiolibro y Estudio de Voz
```

---

## Capacidades Clave

- **Paso de Página Realista + Ergonomía Moon+ Reader Pro**:
  - **4 modos de lectura**: **Hoja 3D Realista** (tipo Apple Books / Moon+ con sombra cilíndrica y sangrado sutil de tinta al arrastrar), **Deslizar Suave** (tipo Google Play Books a 60 fps), **Fundido Editorial** (OLED / E-Ink) y **Pergamino Continuo**, con **vuelta de hoja automática** sincronizada con la voz del narrador.
  - **Gestos Moon+**: deslizamiento vertical en el borde izquierdo para **filtro nocturno extra** bajo el 0% de brillo físico, modo inmersivo a pantalla completa y **paso de página con botones físicos de volumen** en Android cuando el audio está en pausa.
- **Música de Fondo Susurrada y Mezcla Psicoacústica (*Vocal Pocket*)**:
  - **6 atmósferas procedurales 100% offline (`0 MB`)** (*Misterio Nocturno*, *Biblioteca Lluviosa*, *Chimenea Cálida*, *Piano Nocturno*, *Bosque Etéreo*, *Órbita Profunda*) + **importación de pistas propias (`.mp3`, `.ogg`, `.wav`)**.
  - **Ecualización Vocal Pocket (`-8.5 dB @ 2.15 kHz`) + Auto-Ducking (`-3.5 dB`)**: esculpe espacio para las consonantes del narrador, adapta automáticamente la atmósfera al humor del capítulo y se funde suavemente junto con el Temporizador de Sueño.
- **Modo Teatro Multivoz, Alquimia Kokoro-82M y Memoria Sin Spoilers**:
  - **Modo Teatro Multivoz**: alterna automáticamente entre la voz del narrador y una segunda voz ONNX en diálogos literarios (`—`, `«…»`, `"…"`), con ritmo prosódico humano adaptativo.
  - **Alquimia de Voces (256-dim)**: interpola tensores vectoriales de estilo de Kokoro-82M directamente en Rust para crear timbres personalizados.
  - **Memoria del Lector Sin Spoilers (*X-Ray*) + Subrayados de 4 Colores**: mantén pulsada cualquier frase para subrayarla o consultar quién es un personaje buscando estrictamente hasta tu oración actual (`0% spoilers`).
- **ONNX Open Source Nativo por Defecto ($0 · 100% Offline)** + **Extensible a cualquier proveedor**:
  - **Kokoro-82M v1.0 (24 kHz · Apache-2.0) en Rust (`ort 2.0`)**: inferencia neuronal local de calidad estudio con base cuantizada compartida de 92 MB y embeddings individuales de ~0.5 MB (`ef_dora`, `em_alex`, `af_heart`, `af_bella`, `bm_george`).
  - **Piper VITS (MIT) en Rust (`ort 2.0`)**: voces ultraligeras ES/EN (`es-MX` Claudia HD / Aldo, `es-ES` David, `es-AR` Daniela, `en-US` Lessac, `en-GB` Cori) con conversor **G2P IPA en Rust puro** (sin necesidad de `espeak-ng`).
  - **Voz del Sistema** instantánea offline en Español e Inglés con karaoke nativo en Android (`android.speech.tts.TextToSpeech`).
  - **Conector Universal OpenAI-Compatible** y **ElevenLabs Nativo** (`/with-timestamps` + continuidad prosódica).
- **Reproducción en segundo plano nativa en Android** y **Exportación de capítulos a audiolibro (`.wav` / `.mp3`)**.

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

# Android ARM64 Release APK (instalable directamente en teléfono)
npx tauri android build --apk --target aarch64
npx tauri android dev
```

### 4. Releases automáticos de APK en GitHub
El workflow [`.github/workflows/android-apk.yml`](.github/workflows/android-apk.yml) compila y adjunta `cronista-android-arm64.apk` en GitHub Releases cada vez que se publica un tag `v*` o se dispara manualmente desde Actions.

