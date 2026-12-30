import { describe, expect, it } from 'vitest';

import {
  concatenateWavChunksClient,
  estimateWordBoundariesClient,
  normalizeInBrowser,
} from './bridge';
import {
  createSampleBooks,
  getAllSentences,
  getBookStats,
  splitSentencesClient,
} from './sampleBooks';
import {
  BUILTIN_ONNX_PACKS,
  DEFAULT_NARRATION_RULES,
  DEFAULT_TTS_CONFIG,
} from '../types/cronista';

function makeSilentWavBase64(sampleRate: number, samples: number): string {
  const pcmBytes = samples * 2;
  const buf = new Uint8Array(44 + pcmBytes);
  const view = new DataView(buf.buffer);
  const write = (pos: number, s: string) => {
    for (let i = 0; i < s.length; i++) buf[pos + i] = s.charCodeAt(i);
  };
  write(0, 'RIFF');
  view.setUint32(4, 36 + pcmBytes, true);
  write(8, 'WAVE');
  write(12, 'fmt ');
  view.setUint32(16, 16, true);
  view.setUint16(20, 1, true);
  view.setUint16(22, 1, true);
  view.setUint32(24, sampleRate, true);
  view.setUint32(28, sampleRate * 2, true);
  view.setUint16(32, 2, true);
  view.setUint16(34, 16, true);
  write(36, 'data');
  view.setUint32(40, pcmBytes, true);
  let bin = '';
  for (let i = 0; i < buf.length; i++) bin += String.fromCharCode(buf[i]);
  return btoa(bin);
}

describe('Cronista Frontend Core', () => {
  it('splits Spanish/English sentences preserving abbreviations and inverted punctuation', () => {
    const out = splitSentencesClient(
      'El Dr. Valdivia escuchó el relato. ¿Te gustó la voz? ¡Qué claridad!',
    );
    expect(out).toEqual([
      'El Dr. Valdivia escuchó el relato.',
      '¿Te gustó la voz?',
      '¡Qué claridad!',
    ]);
  });

  it('normalizes citations, URLs, abbreviations, and Regex rules cleanly', () => {
    const cleaned = normalizeInBrowser(
      'El Dr. Méndez citó el Cap. 3 [14] en https://cronista.dev hoy.',
      DEFAULT_NARRATION_RULES,
      'es',
    );
    expect(cleaned).toContain('Doctor Méndez');
    expect(cleaned).toContain('Capítulo 3');
    expect(cleaned).not.toContain('[14]');
    expect(cleaned).not.toContain('https://');
  });

  it('estimates word boundaries proportionally for karaoke read-along sync', () => {
    const boundaries = estimateWordBoundariesClient('Hola, mundo editorial.', 1500);
    expect(boundaries).toHaveLength(3);
    expect(boundaries[0].word).toBe('Hola');
    expect(boundaries[2].word).toBe('editorial');
    expect(boundaries[2].endMs).toBeLessThanOrEqual(1505);
  });

  it('builds bilingual ES/EN sample books with valid stats and sentence indexing', () => {
    const samples = createSampleBooks();
    expect(samples).toHaveLength(2);
    expect(samples[0].language).toBe('es');
    expect(samples[1].language).toBe('en');

    const sentences = getAllSentences(samples[0]);
    expect(sentences.length).toBeGreaterThan(8);
    expect(sentences[0].globalIndex).toBe(0);
    expect(getBookStats(samples[0]).totalWords).toBeGreaterThan(150);
  });

  it('ships both Kokoro-82M and Piper VITS ONNX voice packs and defaults to local_onnx', () => {
    const kokoro = BUILTIN_ONNX_PACKS.filter((p) => p.architecture === 'kokoro_82m');
    const piper = BUILTIN_ONNX_PACKS.filter((p) => p.architecture === 'piper_vits');
    expect(kokoro.length).toBeGreaterThanOrEqual(5);
    expect(piper.length).toBeGreaterThanOrEqual(6);
    expect(DEFAULT_TTS_CONFIG.activeProvider).toBe('local_onnx');
    expect(DEFAULT_TTS_CONFIG.localOnnxPackId).toBe('kokoro_es_ef_dora');
  });

  it('concatenates chapter WAV chunks with inter-sentence silence gap', () => {
    const chunk = makeSilentWavBase64(24000, 2400); // 100ms
    const mergedB64 = concatenateWavChunksClient([chunk, chunk], 100);
    const bin = atob(mergedB64);
    // 44 header + (2400 + 2400 + 2400 gap) * 2 bytes = 44 + 14400 = 14444 bytes
    expect(bin.length).toBe(14444);
    expect(bin.slice(0, 4)).toBe('RIFF');
    expect(bin.slice(8, 12)).toBe('WAVE');
  });

  it('guards Android ForegroundService on idle loadBook and routes system_native to Android TTS', async () => {
    const { AudiobookEngine } = await import('./audiobookEngine');
    const calls: string[] = [];
    let lastUtteranceId = '';

    (globalThis as unknown as { window?: unknown }).window = {
      addEventListener: (name: string, fn: (ev: Event) => void) => {
        if (name === 'cronista-tts-event') {
          setTimeout(() => {
            fn({ detail: { type: 'boundary', id: lastUtteranceId, start: 0, end: 10 } } as unknown as Event);
            fn({ detail: { type: 'done', id: lastUtteranceId } } as unknown as Event);
          }, 5);
        }
      },
      removeEventListener: () => {},
      setTimeout: globalThis.setTimeout.bind(globalThis),
      CronistaAndroidAudio: {
        isAvailable: () => true,
        hasNativeTts: () => true,
        speakNativeTts: (_text: string, _lang: string, _voice: string, _rate: number, id: string) => {
          lastUtteranceId = id;
          calls.push('speakNativeTts');
          return true;
        },
        stopNativeTts: () => {
          calls.push('stopNativeTts');
        },
        updateSession: () => {
          calls.push('updateSession');
        },
        stopSession: () => {
          calls.push('stopSession');
        },
      },
    };

    const engine = new AudiobookEngine(
      { ...DEFAULT_TTS_CONFIG, activeProvider: 'system_native' },
      DEFAULT_NARRATION_RULES,
      () => {},
    );
    const [sampleBook] = createSampleBooks();
    engine.loadBook(sampleBook);

    // Must NOT call updateSession / startForegroundService while idle on app launch
    expect(calls).not.toContain('updateSession');

    await engine.testActiveVoice('es');
    expect(calls).toContain('speakNativeTts');
  });
});
