import '../documents/sentence_splitter.dart';
import '../models/book.dart';

/// Built-in bilingual literary sample books so users can experience Cronista's
/// audiobook narration, read-along karaoke highlighting, and voice engines immediately.
class SampleBooks {
  static List<Book> buildDefaults() {
    final now = DateTime.now();
    return [
      _spanishSample(now),
      _englishSample(now.subtract(const Duration(hours: 2))),
    ];
  }

  static Book _spanishSample(DateTime timestamp) {
    final chapters = SentenceSplitter.buildCanonicalChapters(const [
      RawChapterInput(
        title: 'Capítulo I · El astrolabio de papel',
        paragraphs: [
          RawParagraphInput(
            text: 'Capítulo I · El astrolabio de papel',
            isHeading: true,
          ),
          RawParagraphInput(
            text:
                'En la parte más alta de la ciudad vieja, donde el viento del océano dobla las páginas abiertas sobre los balcones, existía una biblioteca sin silencios obligatorios. Sus visitantes no solo leían con los ojos: escuchaban cómo las historias cobraban respiración, pausa y cadencia.',
          ),
          RawParagraphInput(
            text:
                '—Un libro bien narrado no se limita a pronunciar palabras —explicó el viejo cartógrafo mientras ajustaba los anillos de bronce de su astrolabio—. Debe respetar el ritmo de cada coma, detenerse ante el asombro y dejar que el lector cierre los ojos sin perder el rumbo.',
          ),
          RawParagraphInput(
            text:
                'Sobre la mesa descansaban manuscritos en pergamino, tratados en formato PDF repletos de notas al pie [1] y crónicas digitales recién llegadas desde tierras lejanas. El Dr. Valdivia tomó uno de los volúmenes y pulsó el pequeño indicador ámbar en el borde inferior.',
          ),
          RawParagraphInput(
            text:
                '«La verdadera tecnología desaparece cuando comienza el relato», rezaba el epígrafe grabado en el frontispicio de madera.',
            isQuote: true,
          ),
          RawParagraphInput(
            text:
                'De inmediato, una voz cálida llenó la estancia. No había cortes mecánicos entre párrafos ni números de página interrumpiendo el suspenso; cada palabra se iluminaba suavemente sobre el papel marfil al compás exacto de la narración.',
          ),
        ],
      ),
      RawChapterInput(
        title: 'Capítulo II · Voces libres y horizontes abiertos',
        paragraphs: [
          RawParagraphInput(
            text: 'Capítulo II · Voces libres y horizontes abiertos',
            isHeading: true,
          ),
          RawParagraphInput(
            text:
                'Durante años, los viajeros habían creído que escuchar un libro con naturalidad exigía pagar costosas suscripciones por cada capítulo. Sin embargo, los nuevos modelos neuronales abiertos demostraron que un teléfono sencillo podía albergar voces claras, privadas y completamente offline.',
          ),
          RawParagraphInput(
            text:
                '—¿Y si algún día quiero la teatralidad de un estudio de grabación? —preguntó Elena, mirando los mapas estelares.',
          ),
          RawParagraphInput(
            text:
                '—Entonces conectas tu propia clave de ElevenLabs o cualquier servidor compatible con un solo toque —respondió el cronista sonriendo—. Tu biblioteca permanece tuya, tus marcadores siguen intactos y la voz se adapta a tu momento del día.',
          ),
        ],
      ),
      RawChapterInput(
        title: 'Capítulo III · La noche y el temporizador',
        paragraphs: [
          RawParagraphInput(
            text: 'Capítulo III · La noche y el temporizador',
            isHeading: true,
          ),
          RawParagraphInput(
            text:
                'Cuando caía la medianoche sobre los tejados, el papel se teñía de tinta nocturna para proteger la vista. El lector activaba el temporizador al finalizar el capítulo y dejaba que el volumen descendiera con la suavidad de la marea.',
          ),
          RawParagraphInput(
            text:
                'Al amanecer siguiente, bastaba pulsar reproducir en los auriculares para retomar la historia exactamente en la última frase escuchada, sin importar si el texto provenía de un EPUB clásico, un ensayo técnico en PDF o un borrador personal.',
          ),
        ],
      ),
    ]);

    return Book(
      id: 'sample_biblioteca_del_aire',
      title: 'El Cronista de la Biblioteca del Aire',
      author: 'Edición Cronista · Muestra ES',
      format: BookFormat.epub,
      language: 'es',
      chapters: chapters,
      addedAt: timestamp,
      lastOpenedAt: timestamp,
      coverAssetPath: 'assets/covers/biblioteca-del-aire.jpg',
      description:
          'Relato interactivo de demostración diseñado para probar la narración tipo audiolibro, diálogos, pausas prosódicas y resaltado sincronizado en español.',
      isSample: true,
    );
  }

  static Book _englishSample(DateTime timestamp) {
    final chapters = SentenceSplitter.buildCanonicalChapters(const [
      RawChapterInput(
        title: 'Chapter I · Signals from the Brass Lighthouse',
        paragraphs: [
          RawParagraphInput(
            text: 'Chapter I · Signals from the Brass Lighthouse',
            isHeading: true,
          ),
          RawParagraphInput(
            text:
                'At dusk, the brass lantern on Cape Meridian did not merely sweep white light across the Atlantic. It broadcast steady acoustic ripples that mariners could follow even when thick fog erased the horizon.',
          ),
          RawParagraphInput(
            text:
                '"Reading with your ears changes how memory holds a sentence," noted Dr. Mercer as she opened her digital folio. "When the cadence breathes naturally, complex ideas arrive effortlessly."',
          ),
          RawParagraphInput(
            text:
                'Cronista combines clean typography, smart PDF header removal, and pluggable neural speech engines—running open-source Kokoro or Piper models offline by default, while letting you switch to ElevenLabs or any OpenAI-compatible server whenever you choose.',
          ),
        ],
      ),
      RawChapterInput(
        title: 'Chapter II · The Calm Rhythm of Long-Form Audio',
        paragraphs: [
          RawParagraphInput(
            text: 'Chapter II · The Calm Rhythm of Long-Form Audio',
            isHeading: true,
          ),
          RawParagraphInput(
            text:
                'While the active sentence plays, the look-ahead engine quietly prepares the next paragraphs in the background and stores every synthesized segment in your local cache. Rewinding fifteen seconds is instantaneous and never wastes cloud credits.',
          ),
          RawParagraphInput(
            text:
                'Tap any sentence on this page to jump straight to that moment, open the Voice Studio to test local or cloud voices, or import your own EPUB, PDF, DOCX, Markdown, or TXT books from your device.',
          ),
        ],
      ),
    ]);

    return Book(
      id: 'sample_brass_lighthouse',
      title: 'Signals from the Brass Lighthouse',
      author: 'Cronista Press · Sample EN',
      format: BookFormat.epub,
      language: 'en',
      chapters: chapters,
      addedAt: timestamp,
      coverAssetPath: 'assets/covers/lighthouse-waves.jpg',
      description:
          'Interactive English audiobook sample crafted to preview Kokoro-82M offline narration, word-level highlighting, and bilingual switching.',
      isSample: true,
    );
  }
}
