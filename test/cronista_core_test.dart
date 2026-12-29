import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:cronista/app.dart';
import 'package:cronista/core/documents/epub_parser.dart';
import 'package:cronista/core/documents/pdf_cleaner.dart';
import 'package:cronista/core/documents/sentence_splitter.dart';
import 'package:cronista/core/documents/text_normalizer.dart';
import 'package:cronista/core/models/narration_rules.dart';
import 'package:cronista/core/models/tts_models.dart';
import 'package:cronista/core/tts/providers/elevenlabs_provider.dart';
import 'package:cronista/core/tts/providers/openai_compatible_provider.dart';
import 'package:cronista/core/tts/wav_encoder.dart';
import 'package:cronista/core/tts/word_aligner.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('SentenceSplitter', () {
    test('preserves Spanish/English abbreviations and splits cleanly', () {
      const text =
          'El Dr. Valdivia llegó a las ocho. ¿Escuchaste la voz? ¡Qué claridad!';
      final sentences = SentenceSplitter.splitSentences(text);

      expect(sentences, [
        'El Dr. Valdivia llegó a las ocho.',
        '¿Escuchaste la voz?',
        '¡Qué claridad!',
      ]);
    });

    test('detects Spanish vs English accurately', () {
      expect(
        SentenceSplitter.detectLanguage(
          'En la biblioteca del aire los libros se narran con pausas naturales.',
        ),
        'es',
      );
      expect(
        SentenceSplitter.detectLanguage(
          'The brass lighthouse broadcasts acoustic signals across the dark ocean.',
        ),
        'en',
      );
    });
  });

  group('PdfAudiobookCleaner', () {
    test('removes recurring headers/footers, page numbers, de-hyphenates, and stitches across pages', () {
      final pages = [
        const PdfExtractedPage(
          pageNumber: 1,
          rawText: '''
CRÓNICAS DEL VIENTO
Capítulo 1 El inicio
La narra-
ción comenzó al caer la tarde sobre el puerto y los barcos espera-
Página 1
''',
        ),
        const PdfExtractedPage(
          pageNumber: 2,
          rawText: '''
CRÓNICAS DEL VIENTO
ban en silencio junto al muelle antiguo.
—Todo está listo —dijo el capitán.
Página 2
''',
        ),
        const PdfExtractedPage(
          pageNumber: 3,
          rawText: '''
CRÓNICAS DEL VIENTO
El viaje continuó bajo las estrellas.
Página 3
''',
        ),
      ];

      final chapters = PdfAudiobookCleaner.cleanToChapters(pages);
      expect(chapters, isNotEmpty);

      final allText = chapters
          .expand((c) => c.paragraphs)
          .map((p) => p.text)
          .join('\n');

      // Recurring header & standalone page numbers must be gone.
      expect(allText, isNot(contains('CRÓNICAS DEL VIENTO')));
      expect(allText, isNot(contains('Página 1')));
      expect(allText, isNot(contains('Página 2')));
      // De-hyphenation and cross-page sentence stitching must succeed.
      expect(allText, contains('narración comenzó'));
      expect(allText, contains('esperaban en silencio'));
    });
  });

  group('AudiobookTextNormalizer', () {
    test('skips bracket citations, URLs, expands abbreviations, and applies regex rules', () {
      const rules = NarrationRules(
        skipBracketCitations: true,
        skipUrls: true,
        expandCommonAbbreviations: true,
        customRules: [
          PronunciationRule(
            id: 'r1',
            pattern: r'\bCap\.\s*(\d+)',
            replacement: r'Capítulo $1',
            isRegex: true,
          ),
        ],
      );

      final out = AudiobookTextNormalizer.normalizeForSpeech(
        'El Dr. Méndez citó el Cap. 4 [12] en https://cronista.dev hoy.',
        rules: rules,
        language: 'es',
      );

      expect(out, contains('Doctor Méndez'));
      expect(out, contains('Capítulo 4'));
      expect(out, isNot(contains('[12]')));
      expect(out, isNot(contains('https://')));
    });
  });

  group('EpubParser', () {
    test('parses a minimal valid EPUB 3 zip archive into canonical chapters', () {
      final archive = Archive();

      void addStr(String path, String content) {
        final bytes = utf8.encode(content);
        archive.addFile(ArchiveFile(path, bytes.length, bytes));
      }

      addStr('META-INF/container.xml', '''
<?xml version="1.0"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>
''');

      addStr('OEBPS/content.opf', '''
<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" version="3.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/">
    <dc:title>Relatos de Prueba</dc:title>
    <dc:creator>Autor Cronista</dc:creator>
    <dc:language>es</dc:language>
  </metadata>
  <manifest>
    <item id="ch1" href="ch1.xhtml" media-type="application/xhtml+xml"/>
  </manifest>
  <spine>
    <itemref idref="ch1"/>
  </spine>
</package>
''');

      addStr('OEBPS/ch1.xhtml', '''
<html xmlns="http://www.w3.org/1999/xhtml">
  <body>
    <h1>Prólogo</h1>
    <p>Primera oración del libro. Segunda oración con ritmo.</p>
  </body>
</html>
''');

      final zipBytes = Uint8List.fromList(ZipEncoder().encode(archive));
      final book = EpubParser.parse(
        id: 'test_epub',
        bytes: zipBytes,
        fallbackTitle: 'Fallback',
      );

      expect(book.title, 'Relatos de Prueba');
      expect(book.author, 'Autor Cronista');
      expect(book.language, 'es');
      expect(book.chapters.length, 1);
      expect(book.chapters.first.title, 'Prólogo');
      expect(book.totalSentences, 3);
    });
  });

  group('WordAligner & WavEncoder', () {
    test('parses ElevenLabs character alignment into accurate word boundaries', () {
      const text = 'Hola mundo';
      final alignment = {
        'characters': ['H', 'o', 'l', 'a', ' ', 'm', 'u', 'n', 'd', 'o'],
        'character_start_times_seconds': [0.0, 0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9],
        'character_end_times_seconds': [0.1, 0.2, 0.3, 0.4, 0.5, 0.6, 0.7, 0.8, 0.9, 1.0],
      };

      final boundaries = WordAligner.fromElevenLabsAlignment(
        originalText: text,
        alignment: alignment,
      );

      expect(boundaries.length, 2);
      expect(boundaries[0].word, 'Hola');
      expect(boundaries[0].startMs, 0);
      expect(boundaries[0].endMs, 400);
      expect(boundaries[1].word, 'mundo');
      expect(boundaries[1].startMs, 500);
      expect(boundaries[1].endMs, 1000);
      expect(WordAligner.findActiveWordIndex(boundaries, 650), 1);
    });

    test('encodes Float32 PCM to valid RIFF/WAV and concatenates chunks', () {
      final samples = Float32List(2400); // 100ms at 24kHz
      final wav1 = WavEncoder.encodeFloat32Mono(
        samples: samples,
        sampleRate: 24000,
      );
      expect(WavEncoder.parseWavDurationMs(wav1), 100);

      final merged = WavEncoder.concatenateWavChunks([wav1, wav1], gapMs: 100);
      expect(merged, isNotNull);
      expect(WavEncoder.parseWavDurationMs(merged!), 300);
    });
  });

  group('Pluggable TTS HTTP Providers', () {
    test('ElevenLabsProvider calls /with-timestamps with prosody context', () async {
      late http.Request captured;
      final mockClient = MockClient((req) async {
        captured = req;
        return http.Response(
          jsonEncode({
            'audio_base64': base64Encode([1, 2, 3, 4]),
            'alignment': {
              'characters': ['H', 'o', 'l', 'a'],
              'character_start_times_seconds': [0.0, 0.1, 0.2, 0.3],
              'character_end_times_seconds': [0.1, 0.2, 0.3, 0.4],
            },
          }),
          200,
        );
      });

      final provider = ElevenLabsProvider(
        apiKey: 'test_key',
        client: mockClient,
      );
      final res = await provider.synthesize(
        const SynthesisRequest(
          text: 'Hola',
          language: 'es',
          voiceId: 'voice123',
          previousText: 'Frase previa.',
          nextText: 'Frase siguiente.',
        ),
      );

      expect(captured.url.path, contains('/v1/text-to-speech/voice123/with-timestamps'));
      expect(captured.headers['xi-api-key'], 'test_key');
      final body = jsonDecode(captured.body) as Map<String, dynamic>;
      expect(body['previous_text'], 'Frase previa.');
      expect(body['next_text'], 'Frase siguiente.');
      expect(res.hasNativeAlignment, isTrue);
      expect(res.wordBoundaries.first.word, 'Hola');
    });

    test('OpenAiCompatibleProvider calls /audio/speech cleanly without mandatory API key', () async {
      late http.Request captured;
      final wavStub = WavEncoder.encodeFloat32Mono(
        samples: Float32List(1600),
        sampleRate: 16000,
      );
      final mockClient = MockClient((req) async {
        captured = req;
        return http.Response.bytes(
          wavStub,
          200,
          headers: {'content-type': 'audio/wav'},
        );
      });

      final provider = OpenAiCompatibleProvider(
        baseUrl: 'http://localhost:8880/v1',
        model: 'kokoro',
        responseFormat: 'wav',
        client: mockClient,
      );
      final res = await provider.synthesize(
        const SynthesisRequest(
          text: 'Prueba local abierta',
          language: 'es',
          voiceId: 'ef_dora',
        ),
      );

      expect(captured.url.toString(), 'http://localhost:8880/v1/audio/speech');
      expect(captured.headers.containsKey('Authorization'), isFalse);
      expect(res.mimeType, 'audio/wav');
      expect(res.durationMs, 100);
      expect(res.wordBoundaries.length, 3);
    });
  });

  group('CronistaApp Widget Smoke Test', () {
    testWidgets('renders Library and Voice Studio navigation cleanly', (tester) async {
      SharedPreferences.setMockInitialValues({});
      await tester.pumpWidget(
        const ProviderScope(
          child: CronistaApp(),
        ),
      );
      await tester.pump(const Duration(milliseconds: 300));

      expect(find.text('Cronista'), findsOneWidget);
      expect(find.text('Estantería'), findsOneWidget);
      expect(find.text('Estudio de Voz'), findsOneWidget);
    });
  });
}
