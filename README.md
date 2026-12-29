# Cronista

**Lector de libros electrónicos de próxima generación enfocado en narración tipo audiolibro.**  
Construido desde cero en **Flutter** (Android primero, listo para escalar a iOS y Web) con motores **TTS Open Source gratuitos y offline por defecto**, y arquitectura conectable para **ElevenLabs** y cualquier API compatible con OpenAI.

---

## Características Principales

### 1. Motor de Narración Tipo Audiolibro (Pluggable TTS)
Cronista desacopla la lectura del motor de voz mediante una interfaz agnóstica (`TtsProvider`):

- **Motor Neuronal Local Open Source (`sherpa_onnx` · Costo \$0 · 100% Offline)**:
  - Descarga directa desde la app de modelos neuronales ONNX en **Español e Inglés**: **Kokoro-82M v1.0 Multilingüe** (Apache 2.0) y **Piper VITS** (`es_MX` Aldo/Claudia, `es_ES` David, `en_US` Lessac).
- **Voz del Sistema (`flutter_tts` · Instantánea · 0 MB)**:
  - Funciona inmediatamente al abrir la app con las voces del teléfono y resaltado palabra por palabra nativo.
- **ElevenLabs Nativo (Opcional · Calidad Estudio)**:
  - Conexión directa a `/v1/text-to-speech/{voice_id}/with-timestamps` con **sincronización milimétrica por carácter**, **continuidad prosódica entre frases** (`previous_text` / `next_text`) y carga automática de tus voces.
- **Conector Genérico OpenAI-Compatible (Universal)**:
  - Conecta servidores open source auto-alojados (**Kokoro-FastAPI**, **Qwen3-TTS**, **Chatterbox**, **Speaches**) o proveedores cloud (**OpenAI TTS**, **DeepInfra**, **OpenRouter**) mediante `Base URL`, `API Key` opcional, `Modelo` y `Voz`.

### 2. Pipeline Inteligente Multi-Formato
Soporta **EPUB 2/3, PDF, DOCX, Markdown y TXT**:
- **Limpiador Inteligente de PDF (`PdfAudiobookCleaner`)**: detecta y elimina encabezados y pies de página repetitivos, borra numeraciones aisladas, une palabras partidas con guion al salto de línea (`narra-\nción` → `narración`) y cose oraciones cortadas entre páginas.
- **Normalizador y Diccionario de Pronunciación**: reglas Regex personalizadas, salto automático de citas bibliográficas `[1]`, URLs y expansión de abreviaturas en español e inglés.

### 3. Experiencia Editorial de Próxima Generación
- **4 temas cuidados**: *Papel Marfil*, *Pergamino Sepia*, *Tinta Nocturna* y *OLED Puro*.
- **Lectura sincronizada (*Read-Along Karaoke*)**: toca cualquier frase para narrar desde ahí, navega libremente sin cortar el audio y vuelve al narrador con un toque.
- **Pre-generación en segundo plano (*Look-Ahead Prefetch*) + Caché SHA-256**: cero pausas robóticas entre frases y ahorro real de créditos si usas APIs pagas.
- **Controles de audiolibro**: velocidad fina (`0.75x – 2.50x`), salto `±15s`, temporizador de sueño (incluyendo *Fin de capítulo* con *fade-out* suave) y **exportación de capítulos a `.wav`**.

---

## Arquitectura del Código

```text
lib/
├── core/
│   ├── documents/     # EPUB, PDF (pdfrx + PdfAudiobookCleaner), DOCX, MD, TXT, SentenceSplitter, Normalizer
│   ├── models/        # Modelos canónicos Book/Chapter/Sentence, TtsConfiguration, NarrationRules
│   ├── storage/       # Persistencia local + 2 libros de muestra bilingües (ES/EN)
│   ├── theme/         # 4 paletas editoriales + tipografía Newsreader / Literata / Plus Jakarta Sans
│   └── tts/           # TtsProvider, AudiobookEngine, WordAligner, AudioCache, WavEncoder, 4 conectores
├── state/             # Controlador reactivo Riverpod (cronista_providers.dart)
└── features/
    ├── library/       # Estantería + Hero "Continúa escuchando" + Importador multi-formato
    ├── reader/        # Lector inmersivo + Cápsula flotante + Reproductor Teatro + TOC/Tipografía
    └── voice_studio/  # Estudio de Voz + Gestor de paquetes ONNX + Diccionario de pronunciación
```

---

## Desarrollo Local

Requisitos: **Flutter 3.27+** (probado en Flutter 3.50 / Dart 3.14) y Android SDK 24+.

```bash
flutter pub get
flutter test
flutter run
```

Para compilar un APK de Android:
```bash
flutter build apk --release
```
