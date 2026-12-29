import { useRef, useState } from 'react';
import {
  BookOpen,
  Cpu,
  Headphones,
  Moon,
  Play,
  Plus,
  Sun,
  Trash2,
} from 'lucide-react';

import { getBookStats } from '../core/sampleBooks';
import { isTauriRuntime } from '../core/bridge';
import type {
  AudiobookPlaybackState,
  Book,
  CronistaThemeMode,
} from '../types/cronista';

interface LibraryViewProps {
  books: Book[];
  activeBook: Book | null;
  playback: AudiobookPlaybackState;
  themeMode: CronistaThemeMode;
  isImporting: boolean;
  onImportFile: (file: File) => Promise<void>;
  onOpenBook: (book: Book, autoPlay: boolean) => void;
  onDeleteBook: (bookId: string) => void;
  onCycleTheme: () => void;
}

const COVER_PALETTES = [
  { bg: '#1F3A52', fg: '#F3E7D3' },
  { bg: '#3E2C23', fg: '#F2E2C9' },
  { bg: '#233D36', fg: '#EBE4D3' },
  { bg: '#4A2525', fg: '#F5E6D3' },
];

function BookCover({ book }: { book: Book }) {
  if (book.coverAssetPath) {
    return (
      <div className="book-cover">
        <img src={book.coverAssetPath} alt={`Portada de ${book.title}`} />
      </div>
    );
  }
  if (book.coverBase64) {
    return (
      <div className="book-cover">
        <img
          src={`data:image/jpeg;base64,${book.coverBase64}`}
          alt={`Portada de ${book.title}`}
        />
      </div>
    );
  }

  const hash = Array.from(book.title).reduce((a, c) => a + c.charCodeAt(0), 0);
  const swatch = COVER_PALETTES[hash % COVER_PALETTES.length];
  return (
    <div className="book-cover" style={{ background: swatch.bg }}>
      <div className="typographic-cover" style={{ color: swatch.fg }}>
        <span className="font-mono" style={{ fontSize: '0.65rem', opacity: 0.85 }}>
          {book.format.toUpperCase()} · {book.language.toUpperCase()}
        </span>
        <div>
          <div
            className="font-serif-editorial"
            style={{ fontSize: '1.05rem', fontWeight: 600, lineHeight: 1.2 }}
          >
            {book.title}
          </div>
          <div style={{ fontSize: '0.7rem', opacity: 0.75, marginTop: 6 }}>
            {book.author}
          </div>
        </div>
      </div>
    </div>
  );
}

export function LibraryView({
  books,
  activeBook,
  playback,
  themeMode,
  isImporting,
  onImportFile,
  onOpenBook,
  onDeleteBook,
  onCycleTheme,
}: LibraryViewProps) {
  const [filter, setFilter] = useState<'all' | 'epub' | 'pdf' | 'es' | 'en'>('all');
  const fileInputRef = useRef<HTMLInputElement>(null);

  const filteredBooks = books.filter((b) => {
    if (filter === 'epub') return b.format === 'epub';
    if (filter === 'pdf') return b.format === 'pdf';
    if (filter === 'es') return b.language.toLowerCase().startsWith('es');
    if (filter === 'en') return b.language.toLowerCase().startsWith('en');
    return true;
  });

  const heroStats = activeBook ? getBookStats(activeBook) : null;
  const heroChapter = activeBook
    ? activeBook.chapters[
        Math.min(activeBook.currentChapterIndex, activeBook.chapters.length - 1)
      ]?.title ?? ''
    : '';
  const isDark = themeMode === 'nocturna' || themeMode === 'oled';

  return (
    <section aria-label="Estantería de Cronista">
      <header className="masthead">
        <div className="masthead-brand">
          <h1>Cronista</h1>
          <p className="masthead-subtitle">
            <span>Lectura viva y narración audiolibro</span>
            <span className="runtime-pill">
              <Cpu size={11} />
              {isTauriRuntime() ? 'Tauri v2 · Rust Nativo' : 'Tauri v2 · Web Preview'}
            </span>
          </p>
        </div>

        <div className="masthead-actions">
          <button
            id="theme-toggle-btn"
            className="btn-icon"
            title={`Cambiar tema (${themeMode})`}
            onClick={onCycleTheme}
          >
            {isDark ? <Sun size={18} /> : <Moon size={18} />}
          </button>

          <input
            ref={fileInputRef}
            type="file"
            accept=".epub,.pdf,.docx,.md,.txt"
            style={{ display: 'none' }}
            onChange={(e) => {
              const file = e.target.files?.[0];
              if (file) void onImportFile(file);
              e.target.value = '';
            }}
          />

          <button
            id="import-book-btn"
            className="btn btn-primary"
            disabled={isImporting}
            onClick={() => fileInputRef.current?.click()}
          >
            <Plus size={18} />
            {isImporting ? 'Importando...' : 'Importar libro'}
          </button>
        </div>
      </header>

      {/* Hero Continue Listening Card */}
      {activeBook && heroStats && (
        <article
          className="hero-card"
          onClick={() => onOpenBook(activeBook, false)}
        >
          <BookCover book={activeBook} />
          <div>
            <div className="hero-eyebrow">
              <Headphones size={14} />
              {playback.isPlaying && playback.bookId === activeBook.id
                ? 'Narrando ahora'
                : 'Continúa escuchando'}
            </div>
            <h2 className="hero-title">{activeBook.title}</h2>
            <p className="hero-chapter">{heroChapter}</p>

            <div className="progress-track">
              <div
                className="progress-fill"
                style={{ width: `${Math.max(3, Math.round(heroStats.progress * 100))}%` }}
              />
            </div>
            <div className="hero-meta">
              <span>
                {Math.round(heroStats.progress * 100)}% · ~{heroStats.remainingMinutes} min restantes
              </span>
              <span>{playback.activeProviderLabel}</span>
            </div>

            <div className="hero-actions">
              <button
                id="hero-listen-btn"
                className="btn btn-ink"
                onClick={(e) => {
                  e.stopPropagation();
                  onOpenBook(activeBook, true);
                }}
              >
                <Play size={16} />
                Escuchar ahora
              </button>
              <button
                className="btn btn-secondary"
                onClick={(e) => {
                  e.stopPropagation();
                  onOpenBook(activeBook, false);
                }}
              >
                <BookOpen size={16} />
                Abrir lector
              </button>
            </div>
          </div>
        </article>
      )}

      {/* Shelf Filters */}
      <div className="shelf-header">
        <h2>Tu Estantería</h2>
        <div className="filter-row" role="tablist" aria-label="Filtrar libros">
          {(
            [
              ['all', 'Todos'],
              ['epub', 'EPUB'],
              ['pdf', 'PDF'],
              ['es', 'Español'],
              ['en', 'English'],
            ] as const
          ).map(([id, label]) => (
            <button
              key={id}
              className={`chip ${filter === id ? 'active' : ''}`}
              onClick={() => setFilter(id)}
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      {/* Bookshelf Grid */}
      {filteredBooks.length === 0 ? (
        <div className="studio-panel" style={{ textAlign: 'center', padding: 40 }}>
          <p style={{ margin: 0, fontWeight: 600 }}>Sin obras en este filtro</p>
          <p style={{ margin: '6px 0 0', fontSize: '0.85rem', color: 'var(--ink-muted)' }}>
            Importa archivos EPUB, PDF, DOCX, Markdown o TXT para narrarlos al instante.
          </p>
        </div>
      ) : (
        <div className="book-grid">
          {filteredBooks.map((book) => {
            const stats = getBookStats(book);
            return (
              <div
                key={book.id}
                className="book-tile"
                onClick={() => onOpenBook(book, false)}
              >
                <div className="book-tile-cover-wrap">
                  <BookCover book={book} />
                  <span className="cover-badge">
                    {book.format.toUpperCase()} · {book.language.toUpperCase()}
                  </span>
                  <button
                    className="cover-play-btn"
                    title={`Escuchar ${book.title}`}
                    onClick={(e) => {
                      e.stopPropagation();
                      onOpenBook(book, true);
                    }}
                  >
                    <Play size={17} fill="currentColor" />
                  </button>
                </div>

                <h3 className="book-tile-title">{book.title}</h3>
                <div className="book-tile-meta">
                  <span style={{ overflow: 'hidden', textOverflow: 'ellipsis', whiteSpace: 'nowrap' }}>
                    {book.author}
                  </span>
                  <span style={{ display: 'inline-flex', alignItems: 'center', gap: 6 }}>
                    <span className="font-mono">{Math.round(stats.progress * 100)}%</span>
                    {!book.isSample && (
                      <button
                        title="Eliminar libro"
                        style={{
                          border: 'none',
                          background: 'transparent',
                          color: 'var(--ink-subtle)',
                          cursor: 'pointer',
                          padding: 2,
                        }}
                        onClick={(e) => {
                          e.stopPropagation();
                          onDeleteBook(book.id);
                        }}
                      >
                        <Trash2 size={13} />
                      </button>
                    )}
                  </span>
                </div>
              </div>
            );
          })}
        </div>
      )}
    </section>
  );
}
