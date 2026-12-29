import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:html/dom.dart' as html_dom;
import 'package:html/parser.dart' as html_parser;
import 'package:path/path.dart' as p;
import 'package:xml/xml.dart';

import '../models/book.dart';
import 'sentence_splitter.dart';

/// Pure-Dart EPUB 2 & EPUB 3 parser extracting metadata, cover art, spine order,
/// TOC titles, and clean narratable paragraphs across Android, iOS, and Web.
class EpubParser {
  static Book parse({
    required String id,
    required Uint8List bytes,
    required String fallbackTitle,
  }) {
    final archive = ZipDecoder().decodeBytes(bytes);
    final files = <String, ArchiveFile>{};
    for (final file in archive) {
      if (file.isFile) {
        files[_normalizeZipPath(file.name)] = file;
      }
    }

    // 1. Locate OPF package file via META-INF/container.xml
    final containerFile = files['meta-inf/container.xml'];
    if (containerFile == null) {
      throw const FormatException('Archivo EPUB inválido: falta container.xml');
    }

    final containerXml =
        XmlDocument.parse(_readUtf8(containerFile.content as List<int>));
    final rootfileElem = containerXml.findAllElements('rootfile').firstOrNull;
    final opfRelativePath = rootfileElem?.getAttribute('full-path');
    if (opfRelativePath == null || opfRelativePath.isEmpty) {
      throw const FormatException('Archivo EPUB inválido: falta rootfile OPF');
    }

    final opfPath = _normalizeZipPath(opfRelativePath);
    final opfDir = p.posix.dirname(opfPath);
    final opfFile = files[opfPath];
    if (opfFile == null) {
      throw FormatException('No se encontró el paquete OPF en $opfRelativePath');
    }

    final opfXml = XmlDocument.parse(_readUtf8(opfFile.content as List<int>));

    // 2. Extract Dublin Core metadata
    final title = _firstElementText(opfXml, 'title') ?? fallbackTitle;
    final author = _firstElementText(opfXml, 'creator') ?? 'Autor desconocido';
    final rawLang = _firstElementText(opfXml, 'language');
    final description = _firstElementText(opfXml, 'description');

    // 3. Build manifest map (id -> href, media-type, properties)
    final manifestHref = <String, String>{};
    final manifestMediaType = <String, String>{};
    String? coverId;
    String? navHref;
    String? ncxHref;

    for (final meta in opfXml.findAllElements('meta')) {
      if (meta.getAttribute('name')?.toLowerCase() == 'cover') {
        coverId = meta.getAttribute('content');
      }
    }

    for (final item in opfXml.findAllElements('item')) {
      final itemId = item.getAttribute('id');
      final href = item.getAttribute('href');
      if (itemId == null || href == null) continue;

      final resolved = _resolveRelative(opfDir, Uri.decodeFull(href));
      manifestHref[itemId] = resolved;
      manifestMediaType[itemId] = item.getAttribute('media-type') ?? '';

      final props = item.getAttribute('properties') ?? '';
      if (props.contains('cover-image')) {
        coverId = itemId;
      }
      if (props.contains('nav')) {
        navHref = resolved;
      }
      if (manifestMediaType[itemId] == 'application/x-dtbncx+xml') {
        ncxHref = resolved;
      }
    }

    // Extract cover image as base64 if present
    String? coverBase64;
    if (coverId != null && manifestHref.containsKey(coverId)) {
      final coverFile = files[manifestHref[coverId]!];
      if (coverFile != null) {
        final content = coverFile.content as List<int>;
        if (content.length <= 3 * 1024 * 1024) {
          coverBase64 = base64Encode(content);
        }
      }
    }

    // 4. Parse Table of Contents titles (EPUB3 NAV or EPUB2 NCX)
    final tocTitles = <String, String>{};
    if (navHref != null && files.containsKey(navHref)) {
      _extractNavTitles(files[navHref]!, p.posix.dirname(navHref), tocTitles);
    } else if (ncxHref != null && files.containsKey(ncxHref)) {
      _extractNcxTitles(files[ncxHref]!, p.posix.dirname(ncxHref), tocTitles);
    }

    // 5. Walk spine items and extract clean paragraphs
    final rawChapters = <RawChapterInput>[];
    final spineItems = opfXml.findAllElements('itemref');

    for (final itemref in spineItems) {
      final idref = itemref.getAttribute('idref');
      if (idref == null) continue;
      final linear = itemref.getAttribute('linear');
      if (linear == 'no') continue;

      final href = manifestHref[idref];
      if (href == null) continue;
      final chapterFile = files[href];
      if (chapterFile == null) continue;

      final htmlContent = _readUtf8(chapterFile.content as List<int>);
      final doc = html_parser.parse(htmlContent);
      final extracted = _extractParagraphsFromHtml(doc);
      if (extracted.isEmpty) continue;

      final headingCandidate = extracted
          .where((p) => p.isHeading && p.text.length <= 120)
          .firstOrNull
          ?.text;
      final tocTitle = tocTitles[href];
      final chapterTitle = (tocTitle != null && tocTitle.isNotEmpty)
          ? tocTitle
          : (headingCandidate ?? 'Capítulo ${rawChapters.length + 1}');

      rawChapters.add(
        RawChapterInput(title: chapterTitle, paragraphs: extracted),
      );
    }

    final chapters = SentenceSplitter.buildCanonicalChapters(rawChapters);
    if (chapters.isEmpty) {
      throw const FormatException(
        'No se pudo extraer texto narrable de este archivo EPUB.',
      );
    }

    final sampleText = chapters.first.paragraphs
        .take(8)
        .map((p) => p.text)
        .join(' ');
    final language = (rawLang != null && rawLang.trim().isNotEmpty)
        ? (rawLang.toLowerCase().startsWith('en') ? 'en' : 'es')
        : SentenceSplitter.detectLanguage(sampleText);

    return Book(
      id: id,
      title: title.trim(),
      author: author.trim(),
      format: BookFormat.epub,
      language: language,
      chapters: chapters,
      addedAt: DateTime.now(),
      coverBase64: coverBase64,
      description: description?.trim(),
    );
  }

  static List<RawParagraphInput> _extractParagraphsFromHtml(
    html_dom.Document doc,
  ) {
    final body = doc.body;
    if (body == null) return const [];

    // Remove non-narratable DOM elements.
    for (final el in body.querySelectorAll('script, style, nav, svg, noscript')) {
      el.remove();
    }

    final result = <RawParagraphInput>[];
    final blockTags = {
      'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'p', 'blockquote', 'li',
    };

    void walk(html_dom.Element element) {
      final tag = element.localName?.toLowerCase() ?? '';
      if (blockTags.contains(tag)) {
        // Avoid duplicating paragraphs nested inside blockquotes/lists.
        final hasNestedBlocks = element.children.any(
          (c) => blockTags.contains(c.localName?.toLowerCase() ?? ''),
        );
        if (hasNestedBlocks) {
          for (final child in element.children) {
            walk(child);
          }
          return;
        }

        final text = element.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (text.isNotEmpty) {
          result.add(
            RawParagraphInput(
              text: text,
              isHeading: tag.startsWith('h'),
              isQuote: tag == 'blockquote',
            ),
          );
        }
        return;
      }

      for (final child in element.children) {
        walk(child);
      }
    }

    walk(body);

    // Fallback: if XHTML uses bare <div> blocks without <p> tags.
    if (result.isEmpty) {
      final fallbackText = body.text.trim();
      for (final chunk in fallbackText.split(RegExp(r'\n{2,}'))) {
        final clean = chunk.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (clean.isNotEmpty) {
          result.add(RawParagraphInput(text: clean));
        }
      }
    }

    return result;
  }

  static void _extractNavTitles(
    ArchiveFile file,
    String navDir,
    Map<String, String> out,
  ) {
    try {
      final doc = html_parser.parse(_readUtf8(file.content as List<int>));
      for (final anchor in doc.querySelectorAll('nav a[href]')) {
        final href = anchor.attributes['href'];
        final label = anchor.text.replaceAll(RegExp(r'\s+'), ' ').trim();
        if (href == null || label.isEmpty) continue;
        final cleanHref = href.split('#').first;
        if (cleanHref.isEmpty) continue;
        final resolved = _resolveRelative(navDir, Uri.decodeFull(cleanHref));
        out.putIfAbsent(resolved, () => label);
      }
    } catch (_) {
      // Non-fatal: fallback to chapter headings.
    }
  }

  static void _extractNcxTitles(
    ArchiveFile file,
    String ncxDir,
    Map<String, String> out,
  ) {
    try {
      final xml = XmlDocument.parse(_readUtf8(file.content as List<int>));
      for (final navPoint in xml.findAllElements('navPoint')) {
        final label = navPoint
            .findAllElements('text')
            .firstOrNull
            ?.innerText
            .replaceAll(RegExp(r'\s+'), ' ')
            .trim();
        final src = navPoint
            .findAllElements('content')
            .firstOrNull
            ?.getAttribute('src');
        if (label == null || label.isEmpty || src == null) continue;
        final cleanSrc = src.split('#').first;
        final resolved = _resolveRelative(ncxDir, Uri.decodeFull(cleanSrc));
        out.putIfAbsent(resolved, () => label);
      }
    } catch (_) {
      // Non-fatal.
    }
  }

  static String? _firstElementText(XmlDocument doc, String localName) {
    for (final el in doc.descendants.whereType<XmlElement>()) {
      if (el.name.local.toLowerCase() == localName.toLowerCase()) {
        final txt = el.innerText.trim();
        if (txt.isNotEmpty) return txt;
      }
    }
    return null;
  }

  static String _resolveRelative(String baseDir, String relativePath) {
    final joined = (baseDir.isEmpty || baseDir == '.')
        ? relativePath
        : p.posix.join(baseDir, relativePath);
    return _normalizeZipPath(p.posix.normalize(joined));
  }

  static String _normalizeZipPath(String input) {
    return input
        .replaceAll('\\', '/')
        .replaceFirst(RegExp(r'^\./'), '')
        .replaceFirst(RegExp(r'^/'), '')
        .toLowerCase();
  }

  static String _readUtf8(List<int> bytes) {
    return utf8.decode(bytes, allowMalformed: true);
  }
}
