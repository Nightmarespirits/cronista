import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../core/documents/document_importer.dart';
import '../core/models/book.dart';
import '../core/models/narration_rules.dart';
import '../core/models/tts_models.dart';
import '../core/storage/cronista_storage.dart';
import '../core/tts/audio_cache.dart';
import '../core/tts/audiobook_engine.dart';
import '../core/tts/providers/elevenlabs_provider.dart';
import '../core/tts/providers/sherpa_local_provider.dart';
import '../core/tts/providers/system_tts_provider.dart';

/// Tracks ongoing download progress of a local open-source ONNX voice pack.
class VoicePackDownloadState {
  const VoicePackDownloadState({
    required this.packId,
    required this.progress,
    required this.statusLabel,
  });

  final String packId;
  final double progress;
  final String statusLabel;
}

/// Complete reactive application state for Cronista.
class CronistaState {
  const CronistaState({
    this.isInitialized = false,
    this.isImporting = false,
    this.importStatus,
    this.books = const [],
    this.activeBookId,
    this.ttsConfig = const TtsConfiguration(),
    this.narrationRules = const NarrationRules(),
    this.readerPrefs = const ReaderPreferences(),
    this.playback = const AudiobookPlaybackState(),
    this.installedLocalPackIds = const {},
    this.activeDownload,
    this.elevenLabsVoices = ElevenLabsProvider.defaultMultilingualVoices,
    this.systemVoices = const [],
    this.cacheStats = const AudioCacheStats(entryCount: 0, totalBytes: 0),
  });

  final bool isInitialized;
  final bool isImporting;
  final String? importStatus;
  final List<Book> books;
  final String? activeBookId;
  final TtsConfiguration ttsConfig;
  final NarrationRules narrationRules;
  final ReaderPreferences readerPrefs;
  final AudiobookPlaybackState playback;
  final Set<String> installedLocalPackIds;
  final VoicePackDownloadState? activeDownload;
  final List<VoiceProfile> elevenLabsVoices;
  final List<VoiceProfile> systemVoices;
  final AudioCacheStats cacheStats;

  Book? get activeBook {
    if (activeBookId == null) return books.isNotEmpty ? books.first : null;
    for (final b in books) {
      if (b.id == activeBookId) return b;
    }
    return books.isNotEmpty ? books.first : null;
  }

  CronistaState copyWith({
    bool? isInitialized,
    bool? isImporting,
    String? importStatus,
    bool clearImportStatus = false,
    List<Book>? books,
    String? activeBookId,
    TtsConfiguration? ttsConfig,
    NarrationRules? narrationRules,
    ReaderPreferences? readerPrefs,
    AudiobookPlaybackState? playback,
    Set<String>? installedLocalPackIds,
    VoicePackDownloadState? activeDownload,
    bool clearActiveDownload = false,
    List<VoiceProfile>? elevenLabsVoices,
    List<VoiceProfile>? systemVoices,
    AudioCacheStats? cacheStats,
  }) {
    return CronistaState(
      isInitialized: isInitialized ?? this.isInitialized,
      isImporting: isImporting ?? this.isImporting,
      importStatus:
          clearImportStatus ? null : (importStatus ?? this.importStatus),
      books: books ?? this.books,
      activeBookId: activeBookId ?? this.activeBookId,
      ttsConfig: ttsConfig ?? this.ttsConfig,
      narrationRules: narrationRules ?? this.narrationRules,
      readerPrefs: readerPrefs ?? this.readerPrefs,
      playback: playback ?? this.playback,
      installedLocalPackIds:
          installedLocalPackIds ?? this.installedLocalPackIds,
      activeDownload: clearActiveDownload
          ? null
          : (activeDownload ?? this.activeDownload),
      elevenLabsVoices: elevenLabsVoices ?? this.elevenLabsVoices,
      systemVoices: systemVoices ?? this.systemVoices,
      cacheStats: cacheStats ?? this.cacheStats,
    );
  }
}

final cronistaProvider =
    NotifierProvider<CronistaController, CronistaState>(CronistaController.new);

class CronistaController extends Notifier<CronistaState> {
  static const _uuid = Uuid();

  late final CronistaStorage _storage;
  late final AudioCache _audioCache;
  late final LocalVoicePackManager _packManager;
  late final AudiobookEngine _engine;
  StreamSubscription<AudiobookPlaybackState>? _playbackSub;

  @override
  CronistaState build() {
    _storage = CronistaStorage();
    _audioCache = AudioCache();
    _packManager = LocalVoicePackManager();
    _engine = AudiobookEngine(
      audioCache: _audioCache,
      packManager: _packManager,
      onProgressPersist: _handleProgressPersist,
    );

    _playbackSub = _engine.stateStream.listen((playbackState) {
      state = state.copyWith(playback: playbackState);
    });

    ref.onDispose(() {
      _playbackSub?.cancel();
      _engine.dispose();
    });

    unawaited(_bootstrap());
    return const CronistaState();
  }

  AudiobookEngine get engine => _engine;

  Future<void> _bootstrap() async {
    final books = await _storage.loadLibrary();
    final ttsConfig = await _storage.loadTtsConfig();
    final rules = await _storage.loadNarrationRules();
    final prefs = await _storage.loadReaderPreferences();
    final installedPacks = await _packManager.installedPackIds();
    final cacheStats = await _audioCache.getStats();

    _engine.updateConfig(ttsConfig, rules);
    String? initialBookId;
    if (books.isNotEmpty) {
      initialBookId = books.first.id;
      _engine.loadBook(books.first);
    }

    state = state.copyWith(
      isInitialized: true,
      books: books,
      activeBookId: initialBookId,
      ttsConfig: ttsConfig,
      narrationRules: rules,
      readerPrefs: prefs,
      playback: _engine.state,
      installedLocalPackIds: installedPacks,
      cacheStats: cacheStats,
    );

    // Load OS voices asynchronously without blocking startup.
    unawaited(_loadSystemVoices());
  }

  Future<void> _loadSystemVoices() async {
    try {
      final sys = SystemTtsProvider();
      final voices = await sys.listVoices();
      state = state.copyWith(systemVoices: voices);
    } catch (_) {}
  }

  // ---------------------------------------------------------------------------
  // Library & Book Operations
  // ---------------------------------------------------------------------------

  Future<Book> importDocumentBytes({
    required Uint8List bytes,
    required String fileName,
  }) async {
    state = state.copyWith(
      isImporting: true,
      importStatus: 'Procesando $fileName...',
    );

    try {
      final book = await DocumentImporter.importBytes(
        bytes: bytes,
        fileName: fileName,
        onPdfProgress: (curr, total) {
          state = state.copyWith(
            importStatus: 'Limpiando PDF ($curr/$total págs.)...',
          );
        },
      );

      await _storage.saveBook(book);
      final updated = [book, ...state.books];
      _engine.loadBook(book);

      state = state.copyWith(
        isImporting: false,
        clearImportStatus: true,
        books: updated,
        activeBookId: book.id,
      );
      return book;
    } catch (e) {
      state = state.copyWith(
        isImporting: false,
        clearImportStatus: true,
      );
      rethrow;
    }
  }

  Future<void> openBook(String bookId) async {
    final idx = state.books.indexWhere((b) => b.id == bookId);
    if (idx == -1) return;

    final opened = state.books[idx].copyWith(lastOpenedAt: DateTime.now());
    final updated = List<Book>.from(state.books)..[idx] = opened;
    _engine.loadBook(opened);
    state = state.copyWith(books: updated, activeBookId: opened.id);
    unawaited(_storage.saveBook(opened));
  }

  Future<void> deleteBook(String bookId) async {
    if (state.activeBookId == bookId) {
      await _engine.stop();
    }
    await _storage.deleteBook(bookId);
    final remaining = state.books.where((b) => b.id != bookId).toList();
    final nextActive = remaining.isNotEmpty ? remaining.first.id : null;
    if (remaining.isNotEmpty) {
      _engine.loadBook(remaining.first);
    }
    state = state.copyWith(
      books: remaining,
      activeBookId: nextActive,
    );
  }

  Future<void> setBookLanguage(String bookId, String language) async {
    final idx = state.books.indexWhere((b) => b.id == bookId);
    if (idx == -1) return;
    final updatedBook = state.books[idx].copyWith(language: language);
    final list = List<Book>.from(state.books)..[idx] = updatedBook;
    state = state.copyWith(books: list);
    if (state.activeBookId == bookId) {
      _engine.loadBook(updatedBook);
    }
    await _storage.saveBook(updatedBook);
  }

  Future<void> addBookmark({
    required String bookId,
    required BookSentence sentence,
    String? note,
  }) async {
    final idx = state.books.indexWhere((b) => b.id == bookId);
    if (idx == -1) return;

    final book = state.books[idx];
    final existing = book.bookmarks.indexWhere(
      (b) => b.sentenceGlobalIndex == sentence.globalIndex,
    );
    final bookmarks = List<BookBookmark>.from(book.bookmarks);
    if (existing != -1) {
      bookmarks.removeAt(existing);
    } else {
      final snippet = sentence.text.length > 110
          ? '${sentence.text.substring(0, 110)}...'
          : sentence.text;
      bookmarks.insert(
        0,
        BookBookmark(
          id: _uuid.v4(),
          chapterIndex: sentence.chapterIndex,
          sentenceGlobalIndex: sentence.globalIndex,
          excerpt: snippet,
          createdAt: DateTime.now(),
          note: note,
        ),
      );
    }

    final updatedBook = book.copyWith(bookmarks: bookmarks);
    final list = List<Book>.from(state.books)..[idx] = updatedBook;
    state = state.copyWith(books: list);
    await _storage.saveBook(updatedBook);
  }

  void _handleProgressPersist(
    String bookId,
    int chapterIndex,
    int sentenceIndex,
  ) {
    final idx = state.books.indexWhere((b) => b.id == bookId);
    if (idx == -1) return;
    final current = state.books[idx];
    if (current.currentSentenceIndex == sentenceIndex &&
        current.currentChapterIndex == chapterIndex) {
      return;
    }

    final updatedBook = current.copyWith(
      currentChapterIndex: chapterIndex,
      currentSentenceIndex: sentenceIndex,
      lastOpenedAt: DateTime.now(),
    );
    final list = List<Book>.from(state.books)..[idx] = updatedBook;
    state = state.copyWith(books: list);
    unawaited(_storage.saveBook(updatedBook));
    unawaited(refreshCacheStats());
  }

  // ---------------------------------------------------------------------------
  // TTS Provider Configuration & Voice Studio
  // ---------------------------------------------------------------------------

  Future<void> updateTtsConfig(TtsConfiguration next) async {
    state = state.copyWith(ttsConfig: next);
    _engine.updateConfig(next, state.narrationRules);
    await _storage.saveTtsConfig(next);
  }

  Future<void> applyGenericPreset(GenericApiPreset preset) async {
    await updateTtsConfig(
      state.ttsConfig.copyWith(
        activeProvider: TtsProviderKind.openaiCompatible,
        genericBaseUrl: preset.baseUrl,
        genericModel: preset.model,
        genericVoiceEs: preset.defaultVoiceEs,
        genericVoiceEn: preset.defaultVoiceEn,
      ),
    );
  }

  Future<void> downloadLocalVoicePack(LocalVoicePack pack) async {
    state = state.copyWith(
      activeDownload: VoicePackDownloadState(
        packId: pack.id,
        progress: 0.01,
        statusLabel: 'Preparando descarga...',
      ),
    );

    try {
      await _packManager.downloadPack(
        pack,
        onProgress: (progress, statusLabel) {
          state = state.copyWith(
            activeDownload: VoicePackDownloadState(
              packId: pack.id,
              progress: progress,
              statusLabel: statusLabel,
            ),
          );
        },
      );
      final installed = await _packManager.installedPackIds();
      state = state.copyWith(
        installedLocalPackIds: installed,
        clearActiveDownload: true,
      );
      // Automatically select newly installed pack!
      await updateTtsConfig(
        state.ttsConfig.copyWith(
          activeProvider: TtsProviderKind.sherpaLocal,
          sherpaPackId: pack.id,
          sherpaSpeakerId:
              pack.speakers.isNotEmpty ? pack.speakers.first.sid : 0,
        ),
      );
    } catch (e) {
      state = state.copyWith(clearActiveDownload: true);
      rethrow;
    }
  }

  Future<void> deleteLocalVoicePack(LocalVoicePack pack) async {
    await _packManager.deletePack(pack);
    final installed = await _packManager.installedPackIds();
    state = state.copyWith(installedLocalPackIds: installed);
  }

  Future<List<VoiceProfile>> fetchElevenLabsVoices() async {
    final provider = ElevenLabsProvider(
      apiKey: state.ttsConfig.elevenLabsApiKey,
      modelId: state.ttsConfig.elevenLabsModelId,
    );
    final voices = await provider.listVoices();
    state = state.copyWith(elevenLabsVoices: voices);
    return voices;
  }

  Future<void> refreshCacheStats() async {
    final stats = await _audioCache.getStats();
    state = state.copyWith(cacheStats: stats);
  }

  Future<void> clearAudioCache() async {
    await _audioCache.clear();
    await refreshCacheStats();
  }

  // ---------------------------------------------------------------------------
  // Narration Rules & Reader Typography
  // ---------------------------------------------------------------------------

  Future<void> updateNarrationRules(NarrationRules next) async {
    state = state.copyWith(narrationRules: next);
    _engine.updateConfig(state.ttsConfig, next);
    await _storage.saveNarrationRules(next);
  }

  Future<void> addPronunciationRule({
    required String pattern,
    required String replacement,
    required bool isRegex,
  }) async {
    final newRule = PronunciationRule(
      id: _uuid.v4(),
      pattern: pattern.trim(),
      replacement: replacement.trim(),
      isRegex: isRegex,
    );
    await updateNarrationRules(
      state.narrationRules.copyWith(
        customRules: [newRule, ...state.narrationRules.customRules],
      ),
    );
  }

  Future<void> togglePronunciationRule(String ruleId) async {
    final updated = state.narrationRules.customRules.map((r) {
      return r.id == ruleId ? r.copyWith(enabled: !r.enabled) : r;
    }).toList();
    await updateNarrationRules(
      state.narrationRules.copyWith(customRules: updated),
    );
  }

  Future<void> deletePronunciationRule(String ruleId) async {
    final updated = state.narrationRules.customRules
        .where((r) => r.id != ruleId)
        .toList();
    await updateNarrationRules(
      state.narrationRules.copyWith(customRules: updated),
    );
  }

  Future<void> updateReaderPreferences(ReaderPreferences next) async {
    state = state.copyWith(readerPrefs: next);
    await _storage.saveReaderPreferences(next);
  }
}
