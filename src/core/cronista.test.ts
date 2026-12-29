import { describe, expect, it } from 'vitest';

import {
  estimateWordBoundariesClient,
  normalizeInBrowser,
} from './bridge';
import {
  createSampleBooks,
  getAllSentences,
  getBookStats,
  splitSentencesClient,
} from './sampleBooks';
import { DEFAULT_NARRATION_RULES } from '../types/cronista';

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
});
