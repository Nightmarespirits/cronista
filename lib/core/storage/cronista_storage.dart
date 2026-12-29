import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/book.dart';
import '../models/narration_rules.dart';
import '../models/tts_models.dart';
import 'sample_books.dart';

/// Persists Cronista's library, reading progress, bookmarks, reader typography,
/// pluggable TTS provider configurations, and pronunciation rules locally.
class CronistaStorage {
  static const _keyTtsConfig = 'cronista_tts_config_v1';
  static const _keyNarrationRules = 'cronista_narration_rules_v1';
  static const _keyReaderPrefs = 'cronista_reader_prefs_v1';
  static const _keyLibraryWeb = 'cronista_library_books_v1';
  static const _keySeeded = 'cronista_seeded_samples_v1';

  Future<SharedPreferences> get _prefs => SharedPreferences.getInstance();

  Future<Directory?> _booksDirectory() async {
    if (kIsWeb) return null;
    try {
      final dir = await getApplicationDocumentsDirectory();
      final booksDir = Directory(p.join(dir.path, 'cronista_books'));
      if (!await booksDir.exists()) {
        await booksDir.create(recursive: true);
      }
      return booksDir;
    } catch (_) {
      return null;
    }
  }

  Future<List<Book>> loadLibrary() async {
    final prefs = await _prefs;
    final seeded = prefs.getBool(_keySeeded) ?? false;
    final books = <Book>[];

    final dir = await _booksDirectory();
    if (dir != null) {
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.json')) {
          try {
            final raw = await entity.readAsString();
            books.add(Book.decodeJson(raw));
          } catch (_) {}
        }
      }
    } else {
      final rawList = prefs.getStringList(_keyLibraryWeb) ?? const [];
      for (final raw in rawList) {
        try {
          books.add(Book.decodeJson(raw));
        } catch (_) {}
      }
    }

    if (books.isEmpty && !seeded) {
      final samples = SampleBooks.buildDefaults();
      for (final book in samples) {
        await saveBook(book);
      }
      await prefs.setBool(_keySeeded, true);
      books.addAll(samples);
    }

    books.sort((a, b) {
      final aDate = a.lastOpenedAt ?? a.addedAt;
      final bDate = b.lastOpenedAt ?? b.addedAt;
      return bDate.compareTo(aDate);
    });

    return books;
  }

  Future<void> saveBook(Book book) async {
    final dir = await _booksDirectory();
    if (dir != null) {
      final file = File(p.join(dir.path, '${book.id}.json'));
      await file.writeAsString(book.encodeJson(), flush: true);
      return;
    }

    final prefs = await _prefs;
    final rawList = List<String>.from(prefs.getStringList(_keyLibraryWeb) ?? []);
    final updated = <String>[];
    var replaced = false;
    for (final raw in rawList) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        if (decoded['id'] == book.id) {
          updated.add(book.encodeJson());
          replaced = true;
        } else {
          updated.add(raw);
        }
      } catch (_) {}
    }
    if (!replaced) {
      updated.add(book.encodeJson());
    }
    await prefs.setStringList(_keyLibraryWeb, updated);
  }

  Future<void> deleteBook(String bookId) async {
    final dir = await _booksDirectory();
    if (dir != null) {
      final file = File(p.join(dir.path, '$bookId.json'));
      if (await file.exists()) {
        await file.delete();
      }
      return;
    }

    final prefs = await _prefs;
    final rawList = prefs.getStringList(_keyLibraryWeb) ?? const [];
    final kept = rawList.where((raw) {
      try {
        final decoded = jsonDecode(raw) as Map<String, dynamic>;
        return decoded['id'] != bookId;
      } catch (_) {
        return false;
      }
    }).toList();
    await prefs.setStringList(_keyLibraryWeb, kept);
  }

  Future<TtsConfiguration> loadTtsConfig() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyTtsConfig);
    if (raw == null || raw.isEmpty) return const TtsConfiguration();
    try {
      return TtsConfiguration.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const TtsConfiguration();
    }
  }

  Future<void> saveTtsConfig(TtsConfiguration config) async {
    final prefs = await _prefs;
    await prefs.setString(_keyTtsConfig, jsonEncode(config.toJson()));
  }

  Future<NarrationRules> loadNarrationRules() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyNarrationRules);
    if (raw == null || raw.isEmpty) return const NarrationRules();
    try {
      return NarrationRules.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } catch (_) {
      return const NarrationRules();
    }
  }

  Future<void> saveNarrationRules(NarrationRules rules) async {
    final prefs = await _prefs;
    await prefs.setString(_keyNarrationRules, jsonEncode(rules.toJson()));
  }

  Future<ReaderPreferences> loadReaderPreferences() async {
    final prefs = await _prefs;
    final raw = prefs.getString(_keyReaderPrefs);
    if (raw == null || raw.isEmpty) return const ReaderPreferences();
    try {
      return ReaderPreferences.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return const ReaderPreferences();
    }
  }

  Future<void> saveReaderPreferences(ReaderPreferences prefsModel) async {
    final prefs = await _prefs;
    await prefs.setString(_keyReaderPrefs, jsonEncode(prefsModel.toJson()));
  }
}
