import { openDB, type IDBPDatabase } from 'idb';

import type {
  AmbientSoundConfig,
  Book,
  NarrationRules,
  ReaderPreferences,
  TtsConfiguration,
} from '../types/cronista';
import {
  DEFAULT_AMBIENT_CONFIG,
  DEFAULT_NARRATION_RULES,
  DEFAULT_READER_PREFS,
  DEFAULT_TTS_CONFIG,
} from '../types/cronista';
import { createSampleBooks } from './sampleBooks';

const DB_NAME = 'cronista_tauri_db_v1';
const BOOKS_STORE = 'books';
const SETTINGS_STORE = 'settings';

let dbPromise: Promise<IDBPDatabase> | null = null;

function getDb(): Promise<IDBPDatabase> {
  if (!dbPromise) {
    dbPromise = openDB(DB_NAME, 1, {
      upgrade(db) {
        if (!db.objectStoreNames.contains(BOOKS_STORE)) {
          db.createObjectStore(BOOKS_STORE, { keyPath: 'id' });
        }
        if (!db.objectStoreNames.contains(SETTINGS_STORE)) {
          db.createObjectStore(SETTINGS_STORE);
        }
      },
    });
  }
  return dbPromise;
}

export const cronistaStorage = {
  async loadBooks(): Promise<Book[]> {
    try {
      const db = await getDb();
      const books = ((await db.getAll(BOOKS_STORE)) as Book[]).map((b) => ({
        ...b,
        highlights: b.highlights ?? [],
      }));
      const seeded = await db.get(SETTINGS_STORE, 'seeded');

      if (books.length === 0 && !seeded) {
        const samples = createSampleBooks();
        for (const s of samples) {
          await db.put(BOOKS_STORE, s);
        }
        await db.put(SETTINGS_STORE, true, 'seeded');
        return samples;
      }

      return books.sort((a, b) => {
        const da = a.lastOpenedAt ?? a.addedAt;
        const dbDate = b.lastOpenedAt ?? b.addedAt;
        return dbDate.localeCompare(da);
      });
    } catch {
      return createSampleBooks();
    }
  },

  async saveBook(book: Book): Promise<void> {
    try {
      const db = await getDb();
      await db.put(BOOKS_STORE, book);
    } catch {
      // Ignore storage errors in restricted contexts
    }
  },

  async deleteBook(bookId: string): Promise<void> {
    try {
      const db = await getDb();
      await db.delete(BOOKS_STORE, bookId);
    } catch {
      // Ignore
    }
  },

  async loadTtsConfig(): Promise<TtsConfiguration> {
    try {
      const db = await getDb();
      const saved = (await db.get(SETTINGS_STORE, 'ttsConfig')) as
        | Partial<TtsConfiguration>
        | undefined;
      return saved ? { ...DEFAULT_TTS_CONFIG, ...saved } : DEFAULT_TTS_CONFIG;
    } catch {
      return DEFAULT_TTS_CONFIG;
    }
  },

  async saveTtsConfig(config: TtsConfiguration): Promise<void> {
    try {
      const db = await getDb();
      await db.put(SETTINGS_STORE, config, 'ttsConfig');
    } catch {
      // Ignore
    }
  },

  async loadNarrationRules(): Promise<NarrationRules> {
    try {
      const db = await getDb();
      const saved = (await db.get(SETTINGS_STORE, 'narrationRules')) as
        | Partial<NarrationRules>
        | undefined;
      return saved ? { ...DEFAULT_NARRATION_RULES, ...saved } : DEFAULT_NARRATION_RULES;
    } catch {
      return DEFAULT_NARRATION_RULES;
    }
  },

  async saveNarrationRules(rules: NarrationRules): Promise<void> {
    try {
      const db = await getDb();
      await db.put(SETTINGS_STORE, rules, 'narrationRules');
    } catch {
      // Ignore
    }
  },

  async loadReaderPrefs(): Promise<ReaderPreferences> {
    try {
      const db = await getDb();
      const saved = (await db.get(SETTINGS_STORE, 'readerPrefs')) as
        | Partial<ReaderPreferences>
        | undefined;
      return saved ? { ...DEFAULT_READER_PREFS, ...saved } : DEFAULT_READER_PREFS;
    } catch {
      return DEFAULT_READER_PREFS;
    }
  },

  async saveReaderPrefs(prefs: ReaderPreferences): Promise<void> {
    try {
      const db = await getDb();
      await db.put(SETTINGS_STORE, prefs, 'readerPrefs');
    } catch {
      // Ignore
    }
  },

  async loadAmbientConfig(): Promise<AmbientSoundConfig> {
    try {
      const db = await getDb();
      const saved = (await db.get(SETTINGS_STORE, 'ambientConfig')) as
        | Partial<AmbientSoundConfig>
        | undefined;
      return saved ? { ...DEFAULT_AMBIENT_CONFIG, ...saved } : DEFAULT_AMBIENT_CONFIG;
    } catch {
      return DEFAULT_AMBIENT_CONFIG;
    }
  },

  async saveAmbientConfig(config: AmbientSoundConfig): Promise<void> {
    try {
      const db = await getDb();
      await db.put(SETTINGS_STORE, config, 'ambientConfig');
    } catch {
      // Ignore
    }
  },
};
