import { useEffect, useState } from 'react';
import {
  CheckCircle2,
  Cpu,
  Database,
  Download,
  Globe,
  Play,
  Plus,
  RefreshCw,
  Sparkles,
  Trash2,
  Volume2,
} from 'lucide-react';

import type {
  AudioCacheStats,
  NarrationRules,
  OnnxVoicePack,
  TtsConfiguration,
  TtsProviderKind,
  VoiceProfile,
} from '../types/cronista';
import { GENERIC_API_PRESETS } from '../types/cronista';

interface VoiceStudioViewProps {
  config: TtsConfiguration;
  rules: NarrationRules;
  onnxPacks: OnnxVoicePack[];
  elevenVoices: VoiceProfile[];
  cacheStats: AudioCacheStats;
  onUpdateConfig: (next: TtsConfiguration) => void;
  onUpdateRules: (next: NarrationRules) => void;
  onDownloadOnnxPack: (packId: string) => Promise<void>;
  onDeleteOnnxPack: (packId: string) => Promise<void>;
  onTestVoice: (lang: 'es' | 'en') => Promise<void>;
  onSyncElevenVoices: () => Promise<void>;
  onClearCache: () => Promise<void>;
}

const PROVIDERS: Array<{
  kind: TtsProviderKind;
  title: string;
  badge: string;
  subtitle: string;
  icon: typeof Cpu;
}> = [
  {
    kind: 'local_onnx',
    title: 'Motor ONNX Local (Rust)',
    badge: 'OPEN SOURCE · OFFLINE · $0',
    subtitle: 'Inferencia nativa en Rust (ort 2.0) con Kokoro-82M (24 kHz) y Piper VITS ES/EN sin internet.',
    icon: Cpu,
  },
  {
    kind: 'system_native',
    title: 'Voz del Sistema',
    badge: 'GRATIS · 0 MB',
    subtitle: 'Funciona al instante con las voces instaladas en el dispositivo y karaoke nativo.',
    icon: Volume2,
  },
  {
    kind: 'eleven_labs',
    title: 'ElevenLabs Nativo',
    badge: 'OPCIONAL · ESTUDIO',
    subtitle: 'Usa /with-timestamps y continuidad prosódica (previous_text / next_text) sin CORS.',
    icon: Sparkles,
  },
  {
    kind: 'openai_compatible',
    title: 'API Genérica Universal',
    badge: 'OPENAI-COMPATIBLE',
    subtitle: 'Conecta servidores open source (Kokoro-FastAPI, Qwen3-TTS) o APIs cloud (OpenAI, DeepInfra).',
    icon: Globe,
  },
];

export function VoiceStudioView({
  config,
  rules,
  onnxPacks,
  elevenVoices,
  cacheStats,
  onUpdateConfig,
  onUpdateRules,
  onDownloadOnnxPack,
  onDeleteOnnxPack,
  onTestVoice,
  onSyncElevenVoices,
  onClearCache,
}: VoiceStudioViewProps) {
  const [testing, setTesting] = useState(false);
  const [syncingVoices, setSyncingVoices] = useState(false);
  const [downloadingPackId, setDownloadingPackId] = useState<string | null>(null);
  const [onnxArchFilter, setOnnxArchFilter] = useState<'all' | 'kokoro_82m' | 'piper_vits'>('all');
  const [statusError, setStatusError] = useState<string | null>(null);
  const [systemVoices, setSystemVoices] = useState<Array<{ name: string; lang: string }>>([]);
  const [newPattern, setNewPattern] = useState('');
  const [newReplacement, setNewReplacement] = useState('');
  const [newIsRegex, setNewIsRegex] = useState(false);

  const visibleOnnxPacks = onnxPacks.filter(
    (pack) => onnxArchFilter === 'all' || pack.architecture === onnxArchFilter,
  );

  useEffect(() => {
    if (typeof window === 'undefined') return;

    const loadAndroidVoices = () => {
      try {
        const raw = window.CronistaAndroidAudio?.getNativeTtsVoices?.();
        if (!raw) return;
        const parsed = JSON.parse(raw) as Array<{ name: string; lang: string }>;
        if (Array.isArray(parsed)) {
          setSystemVoices(parsed);
        }
      } catch {
        // Ignore parse errors
      }
    };

    if (window.CronistaAndroidAudio?.hasNativeTts?.()) {
      loadAndroidVoices();
      const onTtsEvent = (ev: Event) => {
        const detail = (ev as CustomEvent<{ type?: string }>).detail;
        if (detail?.type === 'ready') loadAndroidVoices();
      };
      window.addEventListener('cronista-tts-event', onTtsEvent);
      return () => window.removeEventListener('cronista-tts-event', onTtsEvent);
    }

    if (!('speechSynthesis' in window)) return;
    const loadWebVoices = () => {
      const voices = window.speechSynthesis
        .getVoices()
        .filter((v) => v.lang.toLowerCase().startsWith('es') || v.lang.toLowerCase().startsWith('en'))
        .map((v) => ({ name: v.name, lang: v.lang }));
      setSystemVoices(voices);
    };
    loadWebVoices();
    window.speechSynthesis.onvoiceschanged = loadWebVoices;
  }, []);

  const handleTest = async (lang: 'es' | 'en') => {
    setTesting(true);
    setStatusError(null);
    try {
      await onTestVoice(lang);
    } catch (e) {
      setStatusError(e instanceof Error ? e.message : String(e));
    } finally {
      setTesting(false);
    }
  };

  const handleDownloadPack = async (packId: string) => {
    setDownloadingPackId(packId);
    setStatusError(null);
    try {
      await onDownloadOnnxPack(packId);
    } catch (e) {
      setStatusError(e instanceof Error ? e.message : String(e));
    } finally {
      setDownloadingPackId(null);
    }
  };

  const addPronunciationRule = () => {
    if (!newPattern.trim()) return;
    onUpdateRules({
      ...rules,
      customRules: [
        {
          id: `rule_${Date.now()}`,
          pattern: newPattern.trim(),
          replacement: newReplacement.trim(),
          isRegex: newIsRegex,
          caseSensitive: false,
          enabled: true,
        },
        ...rules.customRules,
      ],
    });
    setNewPattern('');
    setNewReplacement('');
    setNewIsRegex(false);
  };

  const formatBytes = (b: number) =>
    b < 1024
      ? `${b} B`
      : b < 1024 * 1024
        ? `${(b / 1024).toFixed(1)} KB`
        : `${(b / (1024 * 1024)).toFixed(1)} MB`;

  return (
    <section aria-label="Estudio de Voz">
      <header className="masthead">
        <div className="masthead-brand">
          <h1>Estudio de Voz</h1>
          <p className="masthead-subtitle">
            Kokoro-82M y Piper VITS en ONNX Runtime nativo · Conecta ElevenLabs o cualquier API cuando quieras.
          </p>
        </div>

        <div className="masthead-actions">
          <button
            id="test-voice-es-btn"
            className="btn btn-primary"
            disabled={testing}
            onClick={() => void handleTest('es')}
          >
            <Play size={16} />
            Probar Español
          </button>
          <button
            id="test-voice-en-btn"
            className="btn btn-secondary"
            disabled={testing}
            onClick={() => void handleTest('en')}
          >
            <Play size={16} />
            Test English
          </button>
        </div>
      </header>

      {statusError && <div className="error-toast">{statusError}</div>}

      {/* 2x2 Balanced Provider Cards */}
      <div className="studio-grid">
        {PROVIDERS.map((p) => {
          const Icon = p.icon;
          const active = config.activeProvider === p.kind;
          return (
            <button
              key={p.kind}
              id={`provider-card-${p.kind}`}
              className={`provider-card ${active ? 'active' : ''}`}
              onClick={() => onUpdateConfig({ ...config, activeProvider: p.kind })}
            >
              <div className="provider-card-top">
                <Icon size={20} color={active ? 'var(--accent)' : 'var(--ink-muted)'} />
                <span className="provider-badge">{p.badge}</span>
              </div>
              <div style={{ fontWeight: 700, fontSize: '0.96rem', color: 'var(--ink)' }}>
                {p.title}
              </div>
              <p style={{ margin: '5px 0 0', fontSize: '0.78rem', color: 'var(--ink-muted)' }}>
                {p.subtitle}
              </p>
            </button>
          );
        })}
      </div>

      {/* Native Rust ONNX Voice Pack Manager (Kokoro-82M + Piper VITS) */}
      {config.activeProvider === 'local_onnx' && (
        <div className="studio-panel">
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'flex-start', gap: 12, flexWrap: 'wrap', marginBottom: 14 }}>
            <div>
              <h3 style={{ margin: '0 0 4px' }} className="font-serif-editorial">
                Modelos Neuronales ONNX Offline (Kokoro-82M + Piper VITS)
              </h3>
              <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
                Kokoro-82M comparte una sola base cuantizada de 92 MB (+0.5 MB por cada voz nueva). Piper VITS ofrece voces ultraligeras para cualquier CPU.
              </p>
            </div>
            <span className="provider-badge">Rust ort 2.0 · 100% Offline</span>
          </div>

          <div className="filter-row" style={{ marginBottom: 14 }}>
            <button
              className={`chip ${onnxArchFilter === 'all' ? 'active' : ''}`}
              onClick={() => setOnnxArchFilter('all')}
            >
              Todas ({onnxPacks.length})
            </button>
            <button
              id="filter-onnx-kokoro"
              className={`chip ${onnxArchFilter === 'kokoro_82m' ? 'active' : ''}`}
              onClick={() => setOnnxArchFilter('kokoro_82m')}
            >
              Kokoro-82M · 24 kHz Estudio ({onnxPacks.filter((p) => p.architecture === 'kokoro_82m').length})
            </button>
            <button
              id="filter-onnx-piper"
              className={`chip ${onnxArchFilter === 'piper_vits' ? 'active' : ''}`}
              onClick={() => setOnnxArchFilter('piper_vits')}
            >
              Piper VITS · Ligero ({onnxPacks.filter((p) => p.architecture === 'piper_vits').length})
            </button>
          </div>

          <div style={{ display: 'grid', gridTemplateColumns: 'repeat(auto-fit, minmax(290px, 1fr))', gap: 10 }}>
            {visibleOnnxPacks.map((pack) => {
              const isSelected = config.localOnnxPackId === pack.id;
              const isDownloading = downloadingPackId === pack.id;
              const isKokoro = pack.architecture === 'kokoro_82m';
              return (
                <div
                  key={pack.id}
                  style={{
                    padding: 14,
                    borderRadius: 15,
                    background: isSelected ? 'var(--accent-soft)' : 'var(--canvas)',
                    border: `1px solid ${isSelected ? 'var(--accent)' : 'var(--hairline)'}`,
                    display: 'flex',
                    flexDirection: 'column',
                    justifyContent: 'space-between',
                    gap: 10,
                  }}
                >
                  <div>
                    <div style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', gap: 8 }}>
                      <span style={{ fontWeight: 700, fontSize: '0.9rem', color: 'var(--ink)' }}>
                        {pack.name}
                      </span>
                      <span
                        className="font-mono"
                        style={{
                          fontSize: '0.67rem',
                          color: isKokoro ? 'var(--accent)' : 'var(--ink-subtle)',
                          fontWeight: isKokoro ? 700 : 500,
                        }}
                      >
                        {pack.language} · {pack.sizeMb} MB
                      </span>
                    </div>
                    <div style={{ fontSize: '0.76rem', color: 'var(--ink-muted)', marginTop: 4 }}>
                      {pack.accent} · {pack.gender} · {pack.quality}
                    </div>
                    <div className="font-mono" style={{ fontSize: '0.67rem', color: 'var(--ink-subtle)', marginTop: 4 }}>
                      {pack.engineLabel} · {pack.license}
                    </div>
                  </div>

                  <div style={{ display: 'flex', alignItems: 'center', gap: 8 }}>
                    {pack.installed ? (
                      <>
                        <button
                          className={`btn ${isSelected ? 'btn-primary' : 'btn-ink'}`}
                          style={{ flex: 1, padding: '7px 12px', fontSize: '0.8rem' }}
                          onClick={() =>
                            onUpdateConfig({
                              ...config,
                              activeProvider: 'local_onnx',
                              localOnnxPackId: pack.id,
                            })
                          }
                        >
                          <CheckCircle2 size={14} />
                          {isSelected ? 'Voz activa' : 'Usar voz'}
                        </button>
                        <button
                          className="btn-icon"
                          aria-label={`Eliminar ${pack.name}`}
                          style={{ width: 34, height: 34 }}
                          onClick={() => void onDeleteOnnxPack(pack.id)}
                        >
                          <Trash2 size={15} />
                        </button>
                      </>
                    ) : (
                      <>
                        <button
                          className="btn btn-secondary"
                          style={{ flex: 1, padding: '7px 12px', fontSize: '0.8rem' }}
                          disabled={downloadingPackId !== null}
                          onClick={() => void handleDownloadPack(pack.id)}
                        >
                          <Download size={14} />
                          {isDownloading
                            ? 'Descargando...'
                            : `Descargar (${pack.sizeMb <= 1 ? '<1 MB' : `${pack.sizeMb} MB`})`}
                        </button>
                        <button
                          className={`chip ${isSelected ? 'active' : ''}`}
                          onClick={() =>
                            onUpdateConfig({ ...config, localOnnxPackId: pack.id })
                          }
                        >
                          {isSelected ? 'Seleccionada' : 'Elegir'}
                        </button>
                      </>
                    )}
                  </div>
                </div>
              );
            })}
          </div>
        </div>
      )}

      {/* Multi-Voice Theater Mode & 256-dim Kokoro-82M Voice Alchemy */}
      <div className="studio-panel" id="theater-alchemy-panel">
        <div
          style={{
            display: 'flex',
            justifyContent: 'space-between',
            alignItems: 'flex-start',
            gap: 12,
            flexWrap: 'wrap',
            marginBottom: 12,
          }}
        >
          <div>
            <h3 style={{ margin: '0 0 4px' }} className="font-serif-editorial">
              Modo Teatro Multivoz y Alquimia de Voces (Kokoro-82M)
            </h3>
            <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
              Asigna una voz distinta a los diálogos literarios (<code>—</code>, <code>«…»</code>, <code>"…"</code>) y fusiona vectores de estilo de 256 dimensiones para crear timbres únicos.
            </p>
          </div>
          <span className="provider-badge">Dramatización IA · $0</span>
        </div>

        <div className="toggle-row">
          <span>
            <strong>Modo Teatro Multivoz:</strong> cambiar automáticamente de voz en diálogos
          </span>
          <input
            id="toggle-theater-dialogue"
            type="checkbox"
            checked={config.theaterDialogueEnabled}
            onChange={(e) =>
              onUpdateConfig({ ...config, theaterDialogueEnabled: e.target.checked })
            }
          />
        </div>

        {config.theaterDialogueEnabled && (
          <div className="field-grid" style={{ marginBottom: 10 }}>
            <label className="field-label">
              Voz para Diálogos de Personajes (ONNX)
              <select
                className="field-input"
                value={config.dialogueOnnxPackId}
                onChange={(e) =>
                  onUpdateConfig({ ...config, dialogueOnnxPackId: e.target.value })
                }
              >
                {onnxPacks.map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name} ({p.language}){p.installed ? ' · Instalada' : ''}
                  </option>
                ))}
              </select>
            </label>
          </div>
        )}

        <div className="field-grid" style={{ marginTop: 10, marginBottom: 10 }}>
          <label className="field-label">
            Alquimia Kokoro-82M · Voz secundaria a fusionar
            <select
              className="field-input"
              value={config.kokoroBlendPackId}
              onChange={(e) => {
                const nextId = e.target.value;
                onUpdateConfig({
                  ...config,
                  kokoroBlendPackId: nextId,
                  kokoroBlendRatio: nextId
                    ? config.kokoroBlendRatio > 0
                      ? config.kokoroBlendRatio
                      : 0.25
                    : 0,
                });
              }}
            >
              <option value="">Sin mezcla (100% voz principal)</option>
              {onnxPacks
                .filter((p) => p.architecture === 'kokoro_82m' && p.id !== config.localOnnxPackId)
                .map((p) => (
                  <option key={p.id} value={p.id}>
                    {p.name} ({p.gender})
                  </option>
                ))}
            </select>
          </label>

          <label className="field-label">
            <span>
              Proporción de mezcla vectorial 256-dim ({Math.round(config.kokoroBlendRatio * 100)}%)
            </span>
            <input
              type="range"
              min={0}
              max={0.5}
              step={0.05}
              disabled={!config.kokoroBlendPackId}
              value={config.kokoroBlendRatio}
              onChange={(e) =>
                onUpdateConfig({
                  ...config,
                  kokoroBlendRatio: Number(e.target.value),
                })
              }
              style={{ accentColor: 'var(--accent)', marginTop: 8 }}
            />
          </label>
        </div>

        <div className="toggle-row">
          <span>
            <strong>Ritmo Prosódico Humano:</strong> cadencia adaptativa en títulos, citas y diálogos
          </span>
          <input
            type="checkbox"
            checked={config.adaptiveProsodyPacing}
            onChange={(e) =>
              onUpdateConfig({ ...config, adaptiveProsodyPacing: e.target.checked })
            }
          />
        </div>
      </div>

      {/* System Voices Configuration */}
      {config.activeProvider === 'system_native' && (
        <div className="studio-panel">
          <h3 style={{ margin: '0 0 4px' }} className="font-serif-editorial">
            Voces del Sistema (Español e Inglés)
          </h3>
          <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
            Reproducción inmediata sin servidores ni claves API, con sincronización palabra por palabra.
          </p>
          <div className="field-grid">
            <label className="field-label">
              Voz en Español
              <select
                className="field-input"
                value={config.systemVoiceEs}
                onChange={(e) =>
                  onUpdateConfig({ ...config, systemVoiceEs: e.target.value })
                }
              >
                <option value="">Predeterminada (es-ES)</option>
                {systemVoices
                  .filter((v) => v.lang.toLowerCase().startsWith('es'))
                  .map((v) => (
                    <option key={v.name} value={v.name}>
                      {v.name} ({v.lang})
                    </option>
                  ))}
              </select>
            </label>

            <label className="field-label">
              English Voice
              <select
                className="field-input"
                value={config.systemVoiceEn}
                onChange={(e) =>
                  onUpdateConfig({ ...config, systemVoiceEn: e.target.value })
                }
              >
                <option value="">Default (en-US)</option>
                {systemVoices
                  .filter((v) => v.lang.toLowerCase().startsWith('en'))
                  .map((v) => (
                    <option key={v.name} value={v.name}>
                      {v.name} ({v.lang})
                    </option>
                  ))}
              </select>
            </label>
          </div>
        </div>
      )}

      {/* ElevenLabs Native Configuration */}
      {config.activeProvider === 'eleven_labs' && (
        <div className="studio-panel">
          <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
            <div>
              <h3 style={{ margin: '0 0 4px' }} className="font-serif-editorial">
                Conexión Nativa ElevenLabs
              </h3>
              <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
                Ejecutado directo desde Rust en Tauri (sin CORS) con <code>/with-timestamps</code> y contexto entre oraciones.
              </p>
            </div>
            <button
              className="btn btn-secondary"
              disabled={syncingVoices}
              onClick={async () => {
                setSyncingVoices(true);
                try {
                  await onSyncElevenVoices();
                } finally {
                  setSyncingVoices(false);
                }
              }}
            >
              <RefreshCw size={15} />
              Sincronizar mis voces
            </button>
          </div>

          <div className="field-grid">
            <label className="field-label">
              API Key de ElevenLabs
              <input
                type="password"
                className="field-input"
                placeholder="sk_..."
                value={config.elevenLabsApiKey}
                onChange={(e) =>
                  onUpdateConfig({ ...config, elevenLabsApiKey: e.target.value })
                }
              />
            </label>

            <label className="field-label">
              Modelo
              <select
                className="field-input"
                value={config.elevenLabsModelId}
                onChange={(e) =>
                  onUpdateConfig({ ...config, elevenLabsModelId: e.target.value })
                }
              >
                <option value="eleven_multilingual_v2">
                  Eleven Multilingual v2 (Audiolibros ES/EN)
                </option>
                <option value="eleven_flash_v2_5">
                  Eleven Flash v2.5 (50% menos créditos · Baja latencia)
                </option>
                <option value="eleven_v3">
                  Eleven v3 (Expresividad cinematográfica)
                </option>
              </select>
            </label>

            <label className="field-label">
              Voz de Narración
              <select
                className="field-input"
                value={config.elevenLabsVoiceId}
                onChange={(e) => {
                  const chosen = elevenVoices.find((v) => v.id === e.target.value);
                  onUpdateConfig({
                    ...config,
                    elevenLabsVoiceId: e.target.value,
                    elevenLabsVoiceName: chosen?.name ?? e.target.value,
                  });
                }}
              >
                {elevenVoices.map((v) => (
                  <option key={v.id} value={v.id}>
                    {v.name}
                  </option>
                ))}
              </select>
            </label>
          </div>

          <div className="field-grid" style={{ marginTop: 14 }}>
            <label className="field-label">
              Estabilidad ({config.elevenLabsStability.toFixed(2)})
              <input
                type="range"
                min={0}
                max={1}
                step={0.05}
                value={config.elevenLabsStability}
                onChange={(e) =>
                  onUpdateConfig({
                    ...config,
                    elevenLabsStability: Number(e.target.value),
                  })
                }
                style={{ accentColor: 'var(--accent)' }}
              />
            </label>
            <label className="field-label">
              Expresividad ({config.elevenLabsStyle.toFixed(2)})
              <input
                type="range"
                min={0}
                max={1}
                step={0.05}
                value={config.elevenLabsStyle}
                onChange={(e) =>
                  onUpdateConfig({
                    ...config,
                    elevenLabsStyle: Number(e.target.value),
                  })
                }
                style={{ accentColor: 'var(--accent)' }}
              />
            </label>
          </div>
        </div>
      )}

      {/* Generic OpenAI-Compatible Panel */}
      {config.activeProvider === 'openai_compatible' && (
        <div className="studio-panel">
          <h3 style={{ margin: '0 0 4px' }} className="font-serif-editorial">
            Conector Universal OpenAI-Compatible
          </h3>
          <p style={{ margin: '0 0 14px', fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
            Elige un preset open source auto-alojado (Kokoro-FastAPI, Qwen3-TTS) o apunta a cualquier proveedor cloud compatible con <code>/v1/audio/speech</code>.
          </p>

          <div className="filter-row" style={{ marginBottom: 14 }}>
            {GENERIC_API_PRESETS.map((preset) => (
              <button
                key={preset.id}
                className="chip"
                onClick={() =>
                  onUpdateConfig({
                    ...config,
                    genericBaseUrl: preset.baseUrl,
                    genericModel: preset.model,
                    genericVoiceEs: preset.defaultVoiceEs,
                    genericVoiceEn: preset.defaultVoiceEn,
                  })
                }
              >
                {preset.name}
              </button>
            ))}
          </div>

          <div className="field-grid">
            <label className="field-label">
              Base URL
              <input
                className="field-input"
                value={config.genericBaseUrl}
                onChange={(e) =>
                  onUpdateConfig({ ...config, genericBaseUrl: e.target.value })
                }
                placeholder="http://localhost:8880/v1"
              />
            </label>
            <label className="field-label">
              API Key (opcional para servidores locales)
              <input
                type="password"
                className="field-input"
                value={config.genericApiKey}
                onChange={(e) =>
                  onUpdateConfig({ ...config, genericApiKey: e.target.value })
                }
              />
            </label>
            <label className="field-label">
              Modelo
              <input
                className="field-input"
                value={config.genericModel}
                onChange={(e) =>
                  onUpdateConfig({ ...config, genericModel: e.target.value })
                }
                placeholder="kokoro"
              />
            </label>
            <label className="field-label">
              Voz Español
              <input
                className="field-input"
                value={config.genericVoiceEs}
                onChange={(e) =>
                  onUpdateConfig({ ...config, genericVoiceEs: e.target.value })
                }
                placeholder="ef_dora"
              />
            </label>
            <label className="field-label">
              English Voice
              <input
                className="field-input"
                value={config.genericVoiceEn}
                onChange={(e) =>
                  onUpdateConfig({ ...config, genericVoiceEn: e.target.value })
                }
                placeholder="af_heart"
              />
            </label>
            <label className="field-label">
              Formato de audio
              <select
                className="field-input"
                value={config.genericResponseFormat}
                onChange={(e) =>
                  onUpdateConfig({
                    ...config,
                    genericResponseFormat: e.target.value as 'mp3' | 'wav',
                  })
                }
              >
                <option value="mp3">MP3 (Ligero)</option>
                <option value="wav">WAV (Sin pérdida · Exportable)</option>
              </select>
            </label>
          </div>
        </div>
      )}

      {/* Pronunciation & Cleaning Rules */}
      <div className="studio-panel">
        <h3 style={{ margin: '0 0 8px' }} className="font-serif-editorial">
          Limpieza Audiolibro y Diccionario Regex
        </h3>

        <div className="toggle-row">
          <span>Omitir citas y notas bibliográficas [1]</span>
          <input
            type="checkbox"
            checked={rules.skipBracketCitations}
            onChange={(e) =>
              onUpdateRules({ ...rules, skipBracketCitations: e.target.checked })
            }
          />
        </div>
        <div className="toggle-row">
          <span>Omitir enlaces (URLs)</span>
          <input
            type="checkbox"
            checked={rules.skipUrls}
            onChange={(e) => onUpdateRules({ ...rules, skipUrls: e.target.checked })}
          />
        </div>
        <div className="toggle-row">
          <span>Expandir abreviaturas (Dr., Sr., Cap.)</span>
          <input
            type="checkbox"
            checked={rules.expandCommonAbbreviations}
            onChange={(e) =>
              onUpdateRules({ ...rules, expandCommonAbbreviations: e.target.checked })
            }
          />
        </div>

        <div className="field-grid" style={{ marginTop: 14, alignItems: 'end' }}>
          <label className="field-label">
            Patrón o palabra
            <input
              className="field-input"
              value={newPattern}
              onChange={(e) => setNewPattern(e.target.value)}
              placeholder="Ej. Cap\. (\d+)"
            />
          </label>
          <label className="field-label">
            Pronunciar como
            <input
              className="field-input"
              value={newReplacement}
              onChange={(e) => setNewReplacement(e.target.value)}
              placeholder="Ej. Capítulo $1"
            />
          </label>
          <div style={{ display: 'flex', gap: 8, alignItems: 'center' }}>
            <button
              className={`chip ${newIsRegex ? 'active' : ''}`}
              onClick={() => setNewIsRegex(!newIsRegex)}
            >
              Regex
            </button>
            <button className="btn btn-primary" onClick={addPronunciationRule}>
              <Plus size={15} /> Agregar
            </button>
          </div>
        </div>

        <div style={{ marginTop: 14, display: 'flex', flexDirection: 'column', gap: 8 }}>
          {rules.customRules.map((r) => (
            <div
              key={r.id}
              style={{
                display: 'flex',
                alignItems: 'center',
                justifyContent: 'space-between',
                gap: 10,
                padding: '8px 12px',
                borderRadius: 12,
                background: 'var(--canvas)',
                border: '1px solid var(--hairline)',
              }}
            >
              <label style={{ display: 'flex', alignItems: 'center', gap: 10, cursor: 'pointer' }}>
                <input
                  type="checkbox"
                  checked={r.enabled}
                  onChange={() =>
                    onUpdateRules({
                      ...rules,
                      customRules: rules.customRules.map((item) =>
                        item.id === r.id ? { ...item, enabled: !item.enabled } : item,
                      ),
                    })
                  }
                />
                <span className="font-mono" style={{ fontSize: '0.8rem' }}>
                  {r.pattern} → {r.replacement}
                </span>
              </label>
              <button
                className="btn-icon"
                aria-label="Eliminar regla"
                style={{ width: 30, height: 30 }}
                onClick={() =>
                  onUpdateRules({
                    ...rules,
                    customRules: rules.customRules.filter((item) => item.id !== r.id),
                  })
                }
              >
                <Trash2 size={14} />
              </button>
            </div>
          ))}
        </div>
      </div>

      {/* Audio Cache Card */}
      <div className="studio-panel">
        <div style={{ display: 'flex', justifyContent: 'space-between', alignItems: 'center', gap: 12, flexWrap: 'wrap' }}>
          <div>
            <h3 style={{ margin: '0 0 4px', display: 'flex', alignItems: 'center', gap: 8 }} className="font-serif-editorial">
              <Database size={18} color="var(--accent)" />
              Caché SHA-256 en Disco (Rust)
            </h3>
            <p style={{ margin: 0, fontSize: '0.82rem', color: 'var(--ink-muted)' }}>
              {cacheStats.entryCount} fragmentos guardados · {formatBytes(cacheStats.totalBytes)} · Ahorra créditos al volver a escuchar.
            </p>
          </div>
          <button
            className="btn btn-secondary"
            disabled={cacheStats.entryCount === 0}
            onClick={() => void onClearCache()}
          >
            Limpiar caché
          </button>
        </div>
      </div>
    </section>
  );
}
