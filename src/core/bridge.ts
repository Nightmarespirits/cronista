import { invoke } from '@tauri-apps/api/core';
import JSZip from 'jszip';

import type {
  AudioCacheStats,
  Book,
  NarrationRules,
  OnnxVoicePack,
  SynthesisPayload,
  SynthesisRequest,
  TtsConfiguration,
  VoiceProfile,
  WordBoundary,
} from '../types/cronista';
import { BUILTIN_ONNX_PACKS, DEFAULT_ELEVENLABS_VOICES } from '../types/cronista';
import { buildChaptersFromRaw } from './sampleBooks';

/** Returns true when executing inside the native Tauri v2 runtime (Android/iOS/Desktop). */
export function isTauriRuntime(): boolean {
  return typeof window !== 'undefined' && '__TAURI_INTERNALS__' in window;
}

function uint8ToBase64(bytes: Uint8Array): string {
  let binary = '';
  const chunkSize = 0x8000;
  for (let i = 0; i < bytes.length; i += chunkSize) {
    binary += String.fromCharCode(...bytes.subarray(i, i + chunkSize));
  }
  return btoa(binary);
}

/**
 * Dual-runtime bridge:
 * - Inside Tauri v2: executes natively in Rust (`cronista-core` + `ort` ONNX Runtime) with zero CORS and disk SHA-256 cache.
 * - Inside standalone Web browser: provides clean TypeScript fallbacks so previewing and testing always work.
 */
export const cronistaBridge = {
  async importDocument(fileName: string, bytes: Uint8Array): Promise<Book> {
    if (isTauriRuntime()) {
      return invoke<Book>('import_document', {
        fileName,
        bytesBase64: uint8ToBase64(bytes),
      });
    }
    return importDocumentInBrowser(fileName, bytes);
  },

  async normalizeSentence(
    text: string,
    rules: NarrationRules,
    language: string,
  ): Promise<string> {
    if (isTauriRuntime()) {
      return invoke<string>('normalize_sentence', { text, rules, language });
    }
    return normalizeInBrowser(text, rules, language);
  },

  async synthesizeSentence(
    config: TtsConfiguration,
    request: SynthesisRequest,
  ): Promise<SynthesisPayload> {
    if (isTauriRuntime()) {
      return invoke<SynthesisPayload>('synthesize_sentence', { config, request });
    }
    if (config.activeProvider === 'local_onnx') {
      throw new Error(
        'La inferencia ONNX nativa (Rust ort) corre dentro de la app Tauri (Android/Desktop). En vista Web usa "Voz del Sistema", ElevenLabs o API Genérica.',
      );
    }
    return synthesizeInBrowser(config, request);
  },

  async listOnnxVoicePacks(): Promise<OnnxVoicePack[]> {
    if (isTauriRuntime()) {
      return invoke<OnnxVoicePack[]>('list_onnx_voice_packs');
    }
    return BUILTIN_ONNX_PACKS;
  },

  async downloadOnnxVoicePack(packId: string): Promise<OnnxVoicePack> {
    if (isTauriRuntime()) {
      return invoke<OnnxVoicePack>('download_onnx_voice_pack', { packId });
    }
    throw new Error(
      'La descarga directa de modelos .onnx a disco está disponible en la app nativa Tauri v2 (Android / Desktop).',
    );
  },

  async deleteOnnxVoicePack(packId: string): Promise<void> {
    if (isTauriRuntime()) {
      await invoke('delete_onnx_voice_pack', { packId });
    }
  },

  async fetchElevenLabsVoices(apiKey: string): Promise<VoiceProfile[]> {
    if (!apiKey.trim()) return DEFAULT_ELEVENLABS_VOICES;
    if (isTauriRuntime()) {
      const voices = await invoke<VoiceProfile[]>('fetch_elevenlabs_voices', {
        apiKey,
      });
      return voices.length > 0 ? voices : DEFAULT_ELEVENLABS_VOICES;
    }

    const res = await fetch('https://api.elevenlabs.io/v1/voices', {
      headers: { 'xi-api-key': apiKey.trim(), Accept: 'application/json' },
    });
    if (!res.ok) return DEFAULT_ELEVENLABS_VOICES;
    const json = (await res.json()) as {
      voices?: Array<{
        voice_id: string;
        name: string;
        labels?: Record<string, string>;
      }>;
    };
    if (!json.voices?.length) return DEFAULT_ELEVENLABS_VOICES;
    return json.voices.map((v) => ({
      id: v.voice_id,
      name: v.name,
      language: v.labels?.language ?? 'es',
      providerKind: 'eleven_labs',
      accent: v.labels?.accent,
      gender: v.labels?.gender,
    }));
  },

  async getCacheStats(): Promise<AudioCacheStats> {
    if (isTauriRuntime()) {
      return invoke<AudioCacheStats>('get_cache_stats');
    }
    return {
      entryCount: memoryAudioCache.size,
      totalBytes: Array.from(memoryAudioCache.values()).reduce(
        (acc, item) => acc + Math.round((item.audioBase64.length * 3) / 4),
        0,
      ),
    };
  },

  async clearAudioCache(): Promise<void> {
    memoryAudioCache.clear();
    if (isTauriRuntime()) {
      await invoke('clear_audio_cache');
    }
  },
};

const memoryAudioCache = new Map<string, SynthesisPayload>();

export function normalizeInBrowser(
  input: string,
  rules: NarrationRules,
  language: string,
): string {
  let text = input;
  if (rules.skipUrls) {
    text = text.replace(/https?:\/\/\S+|www\.\S+/gi, '');
  }
  if (rules.skipBracketCitations) {
    text = text.replace(/\[\s*(?:\d+(?:\s*[-–,]\s*\d+)*|nota\s*\d+|cita\s*\d+)\s*\]/gi, '');
  }
  if (rules.skipLongParentheticals) {
    text = text.replace(/\([^()]{45,}\)/g, '');
  }
  if (rules.expandCommonAbbreviations) {
    if (language.toLowerCase().startsWith('es')) {
      text = text
        .replace(/\bDr\.\s*/g, 'Doctor ')
        .replace(/\bDra\.\s*/g, 'Doctora ')
        .replace(/\bSr\.\s*/g, 'Señor ')
        .replace(/\bSra\.\s*/g, 'Señora ')
        .replace(/\bProf\.\s*/g, 'Profesor ');
    } else {
      text = text
        .replace(/\bDr\.\s*/g, 'Doctor ')
        .replace(/\bMr\.\s*/g, 'Mister ')
        .replace(/\bMrs\.\s*/g, 'Missus ');
    }
  }
  for (const rule of rules.customRules) {
    if (!rule.enabled || !rule.pattern.trim()) continue;
    try {
      const flags = rule.caseSensitive ? 'g' : 'gi';
      const re = rule.isRegex
        ? new RegExp(rule.pattern, flags)
        : new RegExp(rule.pattern.replace(/[.*+?^${}()|[\]\\]/g, '\\$&'), flags);
      text = text.replace(re, rule.replacement);
    } catch {
      // Ignore invalid user regex
    }
  }
  return text
    .replace(/[—–]/g, ', ')
    .replace(/[«»]/g, '"')
    .replace(/\s+([,.;:!?])/g, '$1')
    .replace(/\s{2,}/g, ' ')
    .trim();
}

export function estimateWordBoundariesClient(
  text: string,
  totalDurationMs: number,
): WordBoundary[] {
  const matches = Array.from(text.matchAll(/[\p{L}\p{N}]+(?:['’-][\p{L}\p{N}]+)*/gu));
  if (matches.length === 0 || totalDurationMs <= 0) return [];

  const weights: number[] = [];
  const pauses: number[] = [];

  for (let i = 0; i < matches.length; i++) {
    const word = matches[i][0];
    const start = matches[i].index ?? 0;
    const end = start + word.length;
    const syllables = Math.max(1, (word.match(/[aeiouáéíóúüAEIOUÁÉÍÓÚÜyY]+/g) ?? []).length);
    weights.push(0.45 + syllables * 0.85 + word.length * 0.08);

    const nextStart = i + 1 < matches.length ? (matches[i + 1].index ?? text.length) : text.length;
    const gap = text.slice(end, nextStart);
    if (/[.!?…]/.test(gap)) pauses.push(1.6);
    else if (/[;:—]/.test(gap)) pauses.push(1.1);
    else if (/,/.test(gap)) pauses.push(0.75);
    else pauses.push(0.15);
  }

  const totalW = weights.reduce((a, b) => a + b, 0) + pauses.reduce((a, b) => a + b, 0);
  const msPerW = totalDurationMs / totalW;
  let cursor = 0;

  return matches.map((m, i) => {
    const charStart = m.index ?? 0;
    const charEnd = charStart + m[0].length;
    const startMs = Math.round(cursor);
    const dur = weights[i] * msPerW;
    const endMs = Math.max(startMs + 25, Math.round(cursor + dur));
    cursor += dur + pauses[i] * msPerW;
    return { word: m[0], charStart, charEnd, startMs, endMs };
  });
}

async function synthesizeInBrowser(
  config: TtsConfiguration,
  request: SynthesisRequest,
): Promise<SynthesisPayload> {
  const key = `${config.activeProvider}::${request.voiceId}::${request.text}`;
  if (config.enableAudioCache && memoryAudioCache.has(key)) {
    return { ...memoryAudioCache.get(key)!, fromCache: true };
  }

  if (config.activeProvider === 'eleven_labs') {
    const apiKey = config.elevenLabsApiKey.trim();
    if (!apiKey) {
      throw new Error('Falta tu API Key de ElevenLabs en Estudio de Voz.');
    }
    const voiceId = request.voiceId || config.elevenLabsVoiceId;
    const res = await fetch(
      `https://api.elevenlabs.io/v1/text-to-speech/${voiceId}/with-timestamps?output_format=mp3_44100_128`,
      {
        method: 'POST',
        headers: {
          'xi-api-key': apiKey,
          'Content-Type': 'application/json',
          Accept: 'application/json',
        },
        body: JSON.stringify({
          text: request.text,
          model_id: config.elevenLabsModelId,
          voice_settings: {
            stability: config.elevenLabsStability,
            similarity_boost: config.elevenLabsSimilarityBoost,
            style: config.elevenLabsStyle,
            use_speaker_boost: true,
          },
          previous_text: request.previousText?.slice(-180),
          next_text: request.nextText?.slice(0, 180),
        }),
      },
    );
    if (!res.ok) {
      throw new Error(`Error ElevenLabs (${res.status}): ${await res.text()}`);
    }
    const data = (await res.json()) as {
      audio_base64: string;
      alignment?: {
        characters: string[];
        character_start_times_seconds: number[];
        character_end_times_seconds: number[];
      };
    };
    const estDuration = Math.max(
      400,
      Math.round(((data.audio_base64.length * 0.75) / 16000) * 1000),
    );
    const boundaries = data.alignment
      ? parseElevenAlignmentClient(data.alignment)
      : estimateWordBoundariesClient(request.text, estDuration);
    const durationMs =
      boundaries.length > 0 ? boundaries[boundaries.length - 1].endMs : estDuration;
    const payload: SynthesisPayload = {
      audioBase64: data.audio_base64,
      mimeType: 'audio/mpeg',
      durationMs,
      wordBoundaries: boundaries,
      fromCache: false,
      hasNativeAlignment: Boolean(data.alignment),
    };
    if (config.enableAudioCache) memoryAudioCache.set(key, payload);
    return payload;
  }

  // Generic OpenAI-compatible (Kokoro-FastAPI, Qwen3-TTS, OpenAI, DeepInfra, etc.)
  const base = config.genericBaseUrl.trim().replace(/\/+$/, '');
  if (!base) {
    throw new Error('Configura la URL base del servidor TTS en Estudio de Voz.');
  }
  const endpoint = base.endsWith('/audio/speech') ? base : `${base}/audio/speech`;
  const headers: Record<string, string> = {
    'Content-Type': 'application/json',
    Accept: 'audio/*',
  };
  if (config.genericApiKey.trim()) {
    headers.Authorization = `Bearer ${config.genericApiKey.trim()}`;
  }
  const res = await fetch(endpoint, {
    method: 'POST',
    headers,
    body: JSON.stringify({
      model: config.genericModel || 'kokoro',
      input: request.text,
      voice: request.voiceId || 'ef_dora',
      response_format: config.genericResponseFormat,
      speed: request.speed,
    }),
  });
  if (!res.ok) {
    throw new Error(`Error del servidor TTS (${res.status}): ${await res.text()}`);
  }
  const buf = new Uint8Array(await res.arrayBuffer());
  const mimeType =
    config.genericResponseFormat === 'wav' ? 'audio/wav' : 'audio/mpeg';
  const durationMs = Math.max(400, Math.round((buf.length / 16000) * 1000));
  const payload: SynthesisPayload = {
    audioBase64: uint8ToBase64(buf),
    mimeType,
    durationMs,
    wordBoundaries: estimateWordBoundariesClient(request.text, durationMs),
    fromCache: false,
    hasNativeAlignment: false,
  };
  if (config.enableAudioCache) memoryAudioCache.set(key, payload);
  return payload;
}

function parseElevenAlignmentClient(alignment: {
  characters: string[];
  character_start_times_seconds: number[];
  character_end_times_seconds: number[];
}): WordBoundary[] {
  const { characters, character_start_times_seconds: starts, character_end_times_seconds: ends } =
    alignment;
  const out: WordBoundary[] = [];
  let inWord = false;
  let wStart = 0;
  let startMs = 0;
  let endMs = 0;
  let word = '';

  for (let i = 0; i < characters.length; i++) {
    const ch = characters[i];
    if (/[\p{L}\p{N}'’-]/u.test(ch)) {
      if (!inWord) {
        inWord = true;
        wStart = i;
        startMs = Math.round((starts[i] ?? 0) * 1000);
        word = '';
      }
      word += ch;
      endMs = Math.round((ends[i] ?? 0) * 1000);
    } else if (inWord) {
      out.push({
        word,
        charStart: wStart,
        charEnd: i,
        startMs,
        endMs: Math.max(endMs, startMs + 20),
      });
      inWord = false;
    }
  }
  if (inWord) {
    out.push({
      word,
      charStart: wStart,
      charEnd: characters.length,
      startMs,
      endMs: Math.max(endMs, startMs + 20),
    });
  }
  return out;
}

async function importDocumentInBrowser(
  fileName: string,
  bytes: Uint8Array,
): Promise<Book> {
  const ext = fileName.split('.').pop()?.toLowerCase() ?? 'txt';
  const baseTitle = fileName.replace(/\.[^.]+$/, '').replace(/_/g, ' ');
  const now = new Date().toISOString();
  const id = `book_${Date.now()}_${Math.random().toString(36).slice(2, 7)}`;

  if (ext === 'epub') {
    const zip = await JSZip.loadAsync(bytes);
    const htmlEntries = Object.keys(zip.files)
      .filter((k) => /\.(x?html|htm)$/i.test(k) && !zip.files[k].dir)
      .sort();
    const rawChapters: Array<{ title: string; paragraphs: Array<{ text: string; isHeading?: boolean }> }> = [];

    for (const path of htmlEntries) {
      const content = await zip.files[path].async('string');
      const doc = new DOMParser().parseFromString(content, 'text/html');
      const blocks = Array.from(doc.body.querySelectorAll('h1,h2,h3,p,blockquote'));
      const paragraphs = blocks
        .map((el) => ({
          text: (el.textContent ?? '').replace(/\s+/g, ' ').trim(),
          isHeading: /^H[1-3]$/.test(el.tagName),
        }))
        .filter((p) => p.text.length > 0);
      if (paragraphs.length > 0) {
        const heading = paragraphs.find((p) => p.isHeading)?.text;
        rawChapters.push({
          title: heading ?? `Capítulo ${rawChapters.length + 1}`,
          paragraphs,
        });
      }
    }
    const chapters = buildChaptersFromRaw(rawChapters);
    if (chapters.length === 0) throw new Error('No se pudo extraer texto del EPUB.');
    return {
      id,
      title: baseTitle,
      author: 'Libro EPUB',
      format: 'epub',
      language: 'es',
      chapters,
      addedAt: now,
      currentChapterIndex: 0,
      currentSentenceIndex: 0,
      bookmarks: [],
      isSample: false,
    };
  }

  // Fallback for TXT / Markdown in standalone browser preview
  const text = new TextDecoder().decode(bytes);
  const blocks = text
    .replace(/\r\n/g, '\n')
    .split(/\n{2,}/)
    .map((p) => p.trim())
    .filter(Boolean);
  const chapters = buildChaptersFromRaw([
    {
      title: baseTitle,
      paragraphs: blocks.map((b) => ({
        text: b.replace(/^#+\s+/, ''),
        isHeading: /^#+\s+/.test(b),
      })),
    },
  ]);

  return {
    id,
    title: baseTitle,
    author: ext === 'pdf' ? 'Documento PDF' : 'Documento Local',
    format: ext === 'md' ? 'markdown' : ext === 'pdf' ? 'pdf' : 'txt',
    language: 'es',
    chapters,
    addedAt: now,
    currentChapterIndex: 0,
    currentSentenceIndex: 0,
    bookmarks: [],
    isSample: false,
  };
}
