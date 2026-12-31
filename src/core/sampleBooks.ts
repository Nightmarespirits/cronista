import type { Book, BookChapter, BookParagraph, BookSentence } from '../types/cronista';

interface RawParagraph {
  text: string;
  isHeading?: boolean;
  isQuote?: boolean;
}

interface RawChapter {
  title: string;
  paragraphs: RawParagraph[];
}

const ABBREVIATIONS = new Set([
  'sr', 'sra', 'srta', 'dr', 'dra', 'prof', 'ing', 'lic', 'ud', 'uds',
  'pág', 'pag', 'cap', 'etc', 'mr', 'mrs', 'ms', 'jr', 'st', 'vs', 'fig',
]);

export function splitSentencesClient(paragraph: string): string[] {
  const normalized = paragraph.replace(/\s+/g, ' ').trim();
  if (!normalized) return [];

  const out: string[] = [];
  let buf = '';
  for (let i = 0; i < normalized.length; i++) {
    const ch = normalized[i];
    buf += ch;
    if (ch !== '.' && ch !== '!' && ch !== '?' && ch !== '…') continue;

    let j = i + 1;
    while (j < normalized.length && /[.!?…"”’»)\]]/.test(normalized[j])) {
      buf += normalized[j];
      j++;
    }

    const atEnd = j >= normalized.length;
    const nextIsSpace = !atEnd && normalized[j] === ' ';
    if (!atEnd && !nextIsSpace) {
      i = j - 1;
      continue;
    }

    const cur = buf.trim();
    const abbrMatch = cur.match(/([A-Za-zÁÉÍÓÚÑáéíóúñ]+)\.$/);
    if (ch === '.' && !atEnd && abbrMatch && ABBREVIATIONS.has(abbrMatch[1].toLowerCase())) {
      i = j - 1;
      continue;
    }

    if (cur) {
      out.push(cur);
      buf = '';
    }
    i = nextIsSpace ? j : j - 1;
  }

  if (buf.trim()) out.push(buf.trim());
  return out;
}

export function buildChaptersFromRaw(rawChapters: RawChapter[]): BookChapter[] {
  let globalIndex = 0;
  return rawChapters.map((rc, chapterIndex) => {
    const paragraphs: BookParagraph[] = [];
    for (const rp of rc.paragraphs) {
      const clean = rp.text.replace(/\s+/g, ' ').trim();
      if (!clean) continue;
      const parts = rp.isHeading ? [clean] : splitSentencesClient(clean);
      const paragraphIndex = paragraphs.length;
      const sentences: BookSentence[] = parts.map((text, sIdx) => ({
        globalIndex: globalIndex++,
        chapterIndex,
        paragraphIndex,
        sentenceIndexInParagraph: sIdx,
        text,
        isHeading: Boolean(rp.isHeading),
        isDialogue: !rp.isHeading && /^[—–«“"]/.test(text.trim()),
      }));
      paragraphs.push({
        index: paragraphIndex,
        text: clean,
        sentences,
        isHeading: Boolean(rp.isHeading),
        isQuote: Boolean(rp.isQuote),
      });
    }
    return {
      index: chapterIndex,
      title: rc.title,
      paragraphs,
    };
  });
}

export function getAllSentences(book: Book): BookSentence[] {
  const list: BookSentence[] = [];
  for (const ch of book.chapters) {
    for (const p of ch.paragraphs) {
      list.push(...p.sentences);
    }
  }
  return list;
}

export function getBookStats(book: Book) {
  const sentences = getAllSentences(book);
  const totalWords = sentences.reduce(
    (acc, s) => acc + s.text.split(/\s+/).filter(Boolean).length,
    0,
  );
  const totalMinutes = Math.max(1, Math.round(totalWords / 155));
  const progress =
    sentences.length <= 1
      ? 0
      : Math.min(1, Math.max(0, book.currentSentenceIndex / (sentences.length - 1)));
  const remainingMinutes = Math.max(1, Math.round(totalMinutes * (1 - progress)));
  return {
    totalSentences: sentences.length,
    totalWords,
    totalMinutes,
    progress,
    remainingMinutes,
  };
}

export function createSampleBooks(): Book[] {
  const now = new Date().toISOString();

  const esBook: Book = {
    id: 'sample_biblioteca_del_aire',
    title: 'El Cronista de la Biblioteca del Aire',
    author: 'Edición Cronista · Muestra ES',
    format: 'epub',
    language: 'es',
    addedAt: now,
    lastOpenedAt: now,
    coverAssetPath: '/covers/biblioteca-del-aire.jpg',
    description:
      'Relato interactivo diseñado para probar narración tipo audiolibro, pausas prosódicas, diálogos y resaltado karaoke palabra por palabra.',
    currentChapterIndex: 0,
    currentSentenceIndex: 0,
    bookmarks: [],
    highlights: [],
    isSample: true,
    chapters: buildChaptersFromRaw([
      {
        title: 'Capítulo I · El astrolabio de papel',
        paragraphs: [
          { text: 'Capítulo I · El astrolabio de papel', isHeading: true },
          {
            text: 'En la parte más alta de la ciudad vieja, donde el viento del océano dobla las páginas abiertas sobre los balcones, existía una biblioteca sin silencios obligatorios. Sus visitantes no solo leían con los ojos: escuchaban cómo las historias cobraban respiración, pausa y cadencia.',
          },
          {
            text: '—Un libro bien narrado no se limita a pronunciar palabras —explicó el viejo cartógrafo mientras ajustaba los anillos de bronce de su astrolabio—. Debe respetar el ritmo de cada coma, detenerse ante el asombro y dejar que el lector cierre los ojos sin perder el rumbo.',
          },
          {
            text: 'Sobre la mesa descansaban manuscritos en pergamino, tratados en formato PDF repletos de notas al pie [1] y crónicas digitales recién llegadas desde tierras lejanas. El Dr. Valdivia tomó uno de los volúmenes y pulsó el pequeño indicador ámbar en el borde inferior.',
          },
          {
            text: '«La verdadera tecnología desaparece cuando comienza el relato», rezaba el epígrafe grabado en el frontispicio de madera.',
            isQuote: true,
          },
          {
            text: 'De inmediato, una voz cálida llenó la estancia. No había cortes mecánicos entre párrafos ni números de página interrumpiendo el suspenso; cada palabra se iluminaba suavemente sobre el papel marfil al compás exacto de la narración.',
          },
        ],
      },
      {
        title: 'Capítulo II · Voces libres y horizontes abiertos',
        paragraphs: [
          { text: 'Capítulo II · Voces libres y horizontes abiertos', isHeading: true },
          {
            text: 'Durante años, los viajeros habían creído que escuchar un libro con naturalidad exigía pagar costosas suscripciones por cada capítulo. Sin embargo, los nuevos motores neuronales abiertos en Rust y ONNX demostraron que cualquier dispositivo podía albergar voces claras, privadas y gratuitas.',
          },
          {
            text: '—¿Y si algún día quiero la teatralidad de un estudio de grabación? —preguntó Elena, mirando los mapas estelares.',
          },
          {
            text: '—Entonces conectas tu clave de ElevenLabs o cualquier servidor compatible con un solo toque —respondió el cronista sonriendo—. Tu biblioteca permanece tuya, tus marcadores siguen intactos y la caché guarda cada frase para no gastar dos veces.',
          },
        ],
      },
      {
        title: 'Capítulo III · La noche y el temporizador',
        paragraphs: [
          { text: 'Capítulo III · La noche y el temporizador', isHeading: true },
          {
            text: 'Cuando caía la medianoche sobre los tejados, el papel se teñía de tinta nocturna para proteger la vista. El lector activaba el temporizador al finalizar el capítulo y dejaba que el volumen descendiera con la suavidad de la marea.',
          },
          {
            text: 'Al amanecer siguiente, bastaba pulsar reproducir para retomar la historia exactamente en la última frase escuchada, sin importar si provenía de un EPUB clásico, un PDF académico o un borrador personal.',
          },
        ],
      },
    ]),
  };

  const enBook: Book = {
    id: 'sample_brass_lighthouse',
    title: 'Signals from the Brass Lighthouse',
    author: 'Cronista Press · Sample EN',
    format: 'epub',
    language: 'en',
    addedAt: now,
    coverAssetPath: '/covers/lighthouse-waves.jpg',
    description:
      'Interactive English audiobook edition built to preview Rust-powered narration, synchronized word highlighting, and pluggable TTS providers.',
    currentChapterIndex: 0,
    currentSentenceIndex: 0,
    bookmarks: [],
    highlights: [],
    isSample: true,
    chapters: buildChaptersFromRaw([
      {
        title: 'Chapter I · Acoustic Ripples over Cape Meridian',
        paragraphs: [
          { text: 'Chapter I · Acoustic Ripples over Cape Meridian', isHeading: true },
          {
            text: 'At dusk, the brass lantern on Cape Meridian did not merely sweep white light across the Atlantic. It broadcast steady acoustic ripples that mariners could follow even when thick fog erased the horizon.',
          },
          {
            text: '"Reading with your ears changes how memory holds a sentence," noted Dr. Mercer as she opened her digital folio. "When the cadence breathes naturally, complex ideas arrive effortlessly."',
          },
          {
            text: 'Built on Tauri v2 and Rust, Cronista combines clean editorial typography, smart PDF header removal, and a pluggable speech engine—running open-source models by default while welcoming ElevenLabs or any OpenAI-compatible API.',
          },
        ],
      },
      {
        title: 'Chapter II · The Calm Rhythm of Long-Form Audio',
        paragraphs: [
          { text: 'Chapter II · The Calm Rhythm of Long-Form Audio', isHeading: true },
          {
            text: 'While the active sentence plays, the look-ahead engine quietly prepares upcoming paragraphs in the background and stores every synthesized segment in your SHA-256 cache. Rewinding fifteen seconds is instantaneous and never wastes cloud credits.',
          },
          {
            text: 'Tap any sentence on this page to narrate right from that line, open Voice Studio to compare open-source and cloud engines, or import your own EPUB, PDF, DOCX, Markdown, or TXT books.',
          },
        ],
      },
    ]),
  };

  return [esBook, enBook];
}
