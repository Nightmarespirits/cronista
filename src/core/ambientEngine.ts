import type { AmbientPresetId, AmbientSoundConfig } from '../types/cronista';
import { DEFAULT_AMBIENT_CONFIG } from '../types/cronista';

/**
 * Maps the user's 0..1 ambient whisper slider onto a subtle acoustic gain range (`0..0.155`).
 * Even at 100% on the ambient slider, background soundscapes stay delicately beneath speech.
 */
export function mapWhisperVolumeToGain(volume: number): number {
  const clamped = Math.min(1, Math.max(0, volume));
  if (clamped <= 0.001) return 0;
  return Math.pow(clamped, 1.35) * 0.155;
}

/**
 * Psychoacoustic Web Audio soundscape generator & custom audio loop mixer:
 * - Synthesizes 6 procedural atmospheric presets (`0 MB` offline: Mystery, Rainy Library,
 *   Fireplace, Piano Nocturne, Ethereal Forest, Deep Cosmos) + plays user-imported MP3/OGG/WAV loops.
 * - Carves a `-8.5 dB` "Vocal Pocket" peaking notch at `2.1 kHz` + `5.2 kHz` warm low-pass filter
 *   so background music never masks speech consonants.
 * - Automatically ducks `-3.5 dB` while the narrator speaks and swells gently between chapters.
 */
export class AmbientSoundscapeEngine {
  private config: AmbientSoundConfig = { ...DEFAULT_AMBIENT_CONFIG };
  private chapterSuggestedPreset: AmbientPresetId | null = null;
  private isNarratorPlaying = false;
  private isBetweenChapters = false;

  private ctx: AudioContext | null = null;
  private vocalPocketEq: BiquadFilterNode | null = null;
  private masterGain: GainNode | null = null;

  private activePresetRunning: AmbientPresetId = 'off';
  private teardownActiveGraph: (() => void) | null = null;

  private customAudioEl: HTMLAudioElement | null = null;
  private customMediaNode: MediaElementAudioSourceNode | null = null;

  updateConfig(next: AmbientSoundConfig) {
    const prevEffective = this.getEffectivePreset();
    const prevCustomUrl = this.config.customTrackDataUrl;
    this.config = { ...next };
    const nextEffective = this.getEffectivePreset();

    if (
      prevEffective !== nextEffective ||
      (nextEffective === 'custom' && prevCustomUrl !== next.customTrackDataUrl)
    ) {
      this.rebuildGenerator();
    } else {
      this.syncGainSmoothly();
    }
  }

  setChapterSuggestedMood(preset: AmbientPresetId | null) {
    if (this.chapterSuggestedPreset === preset) return;
    this.chapterSuggestedPreset = preset;
    if (this.config.adaptiveChapterMood && this.config.preset !== 'off') {
      this.rebuildGenerator();
    }
  }

  setNarratorState(isPlaying: boolean, isBetweenChapters = false) {
    this.isNarratorPlaying = isPlaying;
    this.isBetweenChapters = isBetweenChapters;
    const effective = this.getEffectivePreset();
    if (effective !== 'off' && (isPlaying || !this.config.playOnlyWhileNarrating)) {
      if (this.activePresetRunning !== effective) {
        this.rebuildGenerator();
        return;
      }
      if (this.ctx && this.ctx.state === 'suspended') {
        void this.ctx.resume().catch(() => {});
      }
      if (effective === 'custom' && this.customAudioEl && this.customAudioEl.paused) {
        void this.customAudioEl.play().catch(() => {});
      }
    }
    this.syncGainSmoothly();
  }

  /** Smoothly fades out the ambient bed over `durationMs` (used by Sleep Timer). */
  async fadeOut(durationMs = 900): Promise<void> {
    if (!this.ctx || !this.masterGain) return;
    const now = this.ctx.currentTime;
    this.masterGain.gain.cancelScheduledValues(now);
    this.masterGain.gain.setValueAtTime(this.masterGain.gain.value, now);
    this.masterGain.gain.linearRampToValueAtTime(0.0001, now + durationMs / 1000);
    await new Promise((r) => setTimeout(r, durationMs));
  }

  getEffectivePreset(): AmbientPresetId {
    if (this.config.preset === 'off') return 'off';
    if (
      this.config.adaptiveChapterMood &&
      this.config.preset !== 'custom' &&
      this.chapterSuggestedPreset &&
      this.chapterSuggestedPreset !== 'off'
    ) {
      return this.chapterSuggestedPreset;
    }
    return this.config.preset;
  }

  dispose() {
    this.stopGenerator();
    if (this.customAudioEl) {
      this.customAudioEl.pause();
      this.customAudioEl.src = '';
      this.customAudioEl = null;
      this.customMediaNode = null;
    }
    if (this.ctx) {
      void this.ctx.close().catch(() => {});
      this.ctx = null;
    }
  }

  private ensureContext(): AudioContext | null {
    if (typeof window === 'undefined') return null;
    const AudioCtx =
      window.AudioContext ||
      (window as unknown as { webkitAudioContext?: typeof AudioContext }).webkitAudioContext;
    if (!AudioCtx) return null;

    if (!this.ctx) {
      const ctx = new AudioCtx();
      const eq = ctx.createBiquadFilter();
      eq.type = 'peaking';
      eq.frequency.value = 2150;
      eq.Q.value = 0.9;
      eq.gain.value = -8.5; // Carves Vocal Pocket for narrator clarity

      const lp = ctx.createBiquadFilter();
      lp.type = 'lowpass';
      lp.frequency.value = 5200;
      lp.Q.value = 0.5;

      const gain = ctx.createGain();
      gain.gain.value = 0;

      eq.connect(lp);
      lp.connect(gain);
      gain.connect(ctx.destination);

      this.ctx = ctx;
      this.vocalPocketEq = eq;
      this.masterGain = gain;
    }
    if (this.ctx.state === 'suspended') {
      void this.ctx.resume().catch(() => {});
    }
    return this.ctx;
  }

  private computeTargetGain(): number {
    const effective = this.getEffectivePreset();
    if (effective === 'off') return 0;
    if (this.config.playOnlyWhileNarrating && !this.isNarratorPlaying) {
      return 0;
    }

    let gain = mapWhisperVolumeToGain(this.config.volume);
    if (this.config.autoDuck) {
      if (this.isNarratorPlaying && !this.isBetweenChapters) {
        gain *= 0.67; // -3.5 dB duck underneath active voice
      } else if (this.isBetweenChapters) {
        gain *= 1.18; // Subtle atmospheric swell on chapter transitions
      }
    }
    return gain;
  }

  private syncGainSmoothly() {
    if (!this.ctx || !this.masterGain) return;
    const target = this.computeTargetGain();
    const now = this.ctx.currentTime;
    this.masterGain.gain.cancelScheduledValues(now);
    const timeConstant = target > this.masterGain.gain.value ? 0.42 : 0.28;
    this.masterGain.gain.setTargetAtTime(target, now, timeConstant);

    if (target === 0 && this.customAudioEl && !this.customAudioEl.paused) {
      window.setTimeout(() => {
        if (this.computeTargetGain() === 0 && this.customAudioEl) {
          this.customAudioEl.pause();
        }
      }, 900);
    }
  }

  private stopGenerator() {
    if (this.teardownActiveGraph) {
      try {
        this.teardownActiveGraph();
      } catch {
        // Ignore teardown race
      }
      this.teardownActiveGraph = null;
    }
    this.activePresetRunning = 'off';
  }

  private rebuildGenerator() {
    this.stopGenerator();
    const effective = this.getEffectivePreset();
    if (effective === 'off') {
      this.syncGainSmoothly();
      return;
    }
    if (this.config.playOnlyWhileNarrating && !this.isNarratorPlaying) {
      return;
    }

    const ctx = this.ensureContext();
    if (!ctx || !this.vocalPocketEq) return;

    const bus = this.vocalPocketEq;
    this.activePresetRunning = effective;

    switch (effective) {
      case 'mystery':
        this.teardownActiveGraph = startMysterySoundscape(ctx, bus);
        break;
      case 'rain_library':
        this.teardownActiveGraph = startRainLibrarySoundscape(ctx, bus);
        break;
      case 'fireplace':
        this.teardownActiveGraph = startFireplaceSoundscape(ctx, bus);
        break;
      case 'piano_nocturne':
        this.teardownActiveGraph = startPianoNocturneSoundscape(ctx, bus);
        break;
      case 'fantasy':
        this.teardownActiveGraph = startFantasySoundscape(ctx, bus);
        break;
      case 'cosmos':
        this.teardownActiveGraph = startCosmosSoundscape(ctx, bus);
        break;
      case 'custom':
        this.teardownActiveGraph = this.startCustomAudioLoop(ctx, bus);
        break;
    }

    this.syncGainSmoothly();
  }

  private startCustomAudioLoop(ctx: AudioContext, bus: AudioNode): () => void {
    const url = this.config.customTrackDataUrl;
    if (!url) return () => {};

    if (!this.customAudioEl) {
      this.customAudioEl = new Audio();
      this.customAudioEl.loop = true;
      this.customAudioEl.preload = 'auto';
      this.customMediaNode = ctx.createMediaElementSource(this.customAudioEl);
    }

    if (this.customAudioEl.src !== url) {
      this.customAudioEl.src = url;
    }
    this.customMediaNode?.connect(bus);
    void this.customAudioEl.play().catch(() => {});

    return () => {
      this.customAudioEl?.pause();
      try {
        this.customMediaNode?.disconnect();
      } catch {
        // Ignore disconnect when not connected
      }
    };
  }
}

function createBrownNoiseBuffer(ctx: AudioContext, seconds = 4): AudioBuffer {
  const length = Math.floor(ctx.sampleRate * seconds);
  const buffer = ctx.createBuffer(1, length, ctx.sampleRate);
  const data = buffer.getChannelData(0);
  let last = 0;
  for (let i = 0; i < length; i++) {
    const white = Math.random() * 2 - 1;
    last = (last + 0.022 * white) / 1.022;
    data[i] = last * 3.1;
  }
  // Crossfade loop ends to eliminate seam clicks
  const fade = Math.min(2048, Math.floor(length * 0.05));
  for (let i = 0; i < fade; i++) {
    const t = i / fade;
    data[i] = data[i] * t + data[length - fade + i] * (1 - t);
  }
  return buffer;
}

function createPinkNoiseBuffer(ctx: AudioContext, seconds = 4): AudioBuffer {
  const length = Math.floor(ctx.sampleRate * seconds);
  const buffer = ctx.createBuffer(1, length, ctx.sampleRate);
  const data = buffer.getChannelData(0);
  let b0 = 0, b1 = 0, b2 = 0, b3 = 0, b4 = 0, b5 = 0, b6 = 0;
  for (let i = 0; i < length; i++) {
    const white = Math.random() * 2 - 1;
    b0 = 0.99886 * b0 + white * 0.0555179;
    b1 = 0.99332 * b1 + white * 0.0750759;
    b2 = 0.96900 * b2 + white * 0.1538520;
    b3 = 0.86650 * b3 + white * 0.3104856;
    b4 = 0.55000 * b4 + white * 0.5329522;
    b5 = -0.7616 * b5 - white * 0.0168980;
    data[i] = (b0 + b1 + b2 + b3 + b4 + b5 + b6 + white * 0.5362) * 0.09;
    b6 = white * 0.115926;
  }
  return buffer;
}

function startMysterySoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  // Deep C-minor noir cello drone (C2=65.41, G2=98.0, Eb3=155.56) + misty air
  const freqs = [65.41, 98.0, 155.56];
  const oscs: OscillatorNode[] = [];
  const lfos: OscillatorNode[] = [];
  const subOut = ctx.createGain();
  subOut.gain.value = 0.52;

  const filter = ctx.createBiquadFilter();
  filter.type = 'lowpass';
  filter.frequency.value = 340;
  filter.Q.value = 1.2;

  const filterLfo = ctx.createOscillator();
  const filterLfoGain = ctx.createGain();
  filterLfo.frequency.value = 0.07;
  filterLfoGain.gain.value = 110;
  filterLfo.connect(filterLfoGain);
  filterLfoGain.connect(filter.frequency);
  filterLfo.start();
  lfos.push(filterLfo);

  freqs.forEach((f, idx) => {
    const osc = ctx.createOscillator();
    osc.type = idx === 2 ? 'sine' : 'triangle';
    osc.frequency.value = f;
    osc.detune.value = (idx - 1) * 5;

    const g = ctx.createGain();
    g.gain.value = idx === 0 ? 0.45 : 0.25;
    osc.connect(g);
    g.connect(filter);
    osc.start();
    oscs.push(osc);
  });

  // Subtle nocturnal fog noise
  const fog = ctx.createBufferSource();
  fog.buffer = createBrownNoiseBuffer(ctx, 4);
  fog.loop = true;
  const fogBp = ctx.createBiquadFilter();
  fogBp.type = 'bandpass';
  fogBp.frequency.value = 260;
  fogBp.Q.value = 0.8;
  const fogGain = ctx.createGain();
  fogGain.gain.value = 0.22;
  fog.connect(fogBp);
  fogBp.connect(fogGain);
  fogGain.connect(subOut);
  fog.start();

  filter.connect(subOut);
  subOut.connect(bus);

  return () => {
    oscs.forEach((o) => o.stop());
    lfos.forEach((l) => l.stop());
    fog.stop();
    subOut.disconnect();
  };
}

function startRainLibrarySoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  const out = ctx.createGain();
  out.gain.value = 0.82;

  const rain = ctx.createBufferSource();
  rain.buffer = createPinkNoiseBuffer(ctx, 5);
  rain.loop = true;

  const glassFilter = ctx.createBiquadFilter();
  glassFilter.type = 'bandpass';
  glassFilter.frequency.value = 950;
  glassFilter.Q.value = 0.55;

  const rumble = ctx.createBufferSource();
  rumble.buffer = createBrownNoiseBuffer(ctx, 4);
  rumble.loop = true;
  const rumbleLp = ctx.createBiquadFilter();
  rumbleLp.type = 'lowpass';
  rumbleLp.frequency.value = 190;
  const rumbleGain = ctx.createGain();
  rumbleGain.gain.value = 0.35;

  rain.connect(glassFilter);
  glassFilter.connect(out);

  rumble.connect(rumbleLp);
  rumbleLp.connect(rumbleGain);
  rumbleGain.connect(out);

  out.connect(bus);
  rain.start();
  rumble.start();

  return () => {
    rain.stop();
    rumble.stop();
    out.disconnect();
  };
}

function startFireplaceSoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  const out = ctx.createGain();
  out.gain.value = 0.78;

  const hearth = ctx.createBufferSource();
  hearth.buffer = createBrownNoiseBuffer(ctx, 4);
  hearth.loop = true;
  const hearthLp = ctx.createBiquadFilter();
  hearthLp.type = 'lowpass';
  hearthLp.frequency.value = 240;
  hearth.connect(hearthLp);
  hearthLp.connect(out);
  hearth.start();

  // Gentle stochastic ember crackles
  const timer = window.setInterval(() => {
    if (ctx.state !== 'running') return;
    if (Math.random() > 0.62) return;
    const now = ctx.currentTime;
    const burst = ctx.createOscillator();
    const bp = ctx.createBiquadFilter();
    const env = ctx.createGain();
    burst.type = 'triangle';
    burst.frequency.setValueAtTime(900 + Math.random() * 1400, now);
    bp.type = 'bandpass';
    bp.frequency.value = 1400;
    bp.Q.value = 2.2;
    const amp = 0.04 + Math.random() * 0.06;
    env.gain.setValueAtTime(amp, now);
    env.gain.exponentialRampToValueAtTime(0.0005, now + 0.032);
    burst.connect(bp);
    bp.connect(env);
    env.connect(out);
    burst.start(now);
    burst.stop(now + 0.036);
  }, 240);

  out.connect(bus);

  return () => {
    window.clearInterval(timer);
    hearth.stop();
    out.disconnect();
  };
}

function startPianoNocturneSoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  const out = ctx.createGain();
  out.gain.value = 0.7;
  out.connect(bus);

  // Warm felt-piano room pad underneath
  const room = ctx.createOscillator();
  room.type = 'sine';
  room.frequency.value = 110; // A2 subtle pedal tone
  const roomGain = ctx.createGain();
  roomGain.gain.value = 0.1;
  room.connect(roomGain);
  roomGain.connect(out);
  room.start();

  // Contemplative A-minor / F-maj7 nocturne pitches (Hz)
  const scale = [220.0, 261.63, 293.66, 329.63, 349.23, 392.0, 440.0, 523.25];
  let step = 0;

  const strikeNote = () => {
    if (ctx.state !== 'running') return;
    const now = ctx.currentTime;
    const freq = scale[(step * 3 + Math.floor(Math.random() * 2)) % scale.length];
    step++;

    const osc1 = ctx.createOscillator();
    const osc2 = ctx.createOscillator();
    osc1.type = 'sine';
    osc2.type = 'triangle';
    osc1.frequency.setValueAtTime(freq, now);
    osc2.frequency.setValueAtTime(freq * 2, now);

    const feltLp = ctx.createBiquadFilter();
    feltLp.type = 'lowpass';
    feltLp.frequency.setValueAtTime(920, now);
    feltLp.frequency.exponentialRampToValueAtTime(320, now + 3.2);

    const env = ctx.createGain();
    env.gain.setValueAtTime(0.0001, now);
    env.gain.linearRampToValueAtTime(0.32, now + 0.06);
    env.gain.exponentialRampToValueAtTime(0.0008, now + 3.8);

    const harmGain = ctx.createGain();
    harmGain.gain.value = 0.08;

    osc1.connect(feltLp);
    osc2.connect(harmGain);
    harmGain.connect(feltLp);
    feltLp.connect(env);
    env.connect(out);

    osc1.start(now);
    osc2.start(now);
    osc1.stop(now + 3.9);
    osc2.stop(now + 3.9);
  };

  strikeNote();
  const timer = window.setInterval(strikeNote, 4100);

  return () => {
    window.clearInterval(timer);
    room.stop();
    out.disconnect();
  };
}

function startFantasySoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  // Lydian / Dorian ethereal fifths + gentle forest breeze (A2, E3, B3, C#4)
  const freqs = [110.0, 164.81, 246.94, 277.18];
  const oscs: OscillatorNode[] = [];
  const out = ctx.createGain();
  out.gain.value = 0.45;

  const lp = ctx.createBiquadFilter();
  lp.type = 'lowpass';
  lp.frequency.value = 620;

  freqs.forEach((f, i) => {
    const o = ctx.createOscillator();
    o.type = i % 2 === 0 ? 'sine' : 'triangle';
    o.frequency.value = f;
    o.detune.value = (i - 1.5) * 4;
    const g = ctx.createGain();
    g.gain.value = 0.22;
    o.connect(g);
    g.connect(lp);
    o.start();
    oscs.push(o);
  });

  const breeze = ctx.createBufferSource();
  breeze.buffer = createPinkNoiseBuffer(ctx, 5);
  breeze.loop = true;
  const breezeBp = ctx.createBiquadFilter();
  breezeBp.type = 'bandpass';
  breezeBp.frequency.value = 460;
  breezeBp.Q.value = 1.4;
  const breezeGain = ctx.createGain();
  breezeGain.gain.value = 0.24;
  breeze.connect(breezeBp);
  breezeBp.connect(breezeGain);
  breezeGain.connect(out);
  breeze.start();

  lp.connect(out);
  out.connect(bus);

  return () => {
    oscs.forEach((o) => o.stop());
    breeze.stop();
    out.disconnect();
  };
}

function startCosmosSoundscape(ctx: AudioContext, bus: AudioNode): () => void {
  // Warm deep-space D-suspended drone (D2=73.42, A2=110.0, E3=164.81)
  const freqs = [73.42, 110.0, 164.81];
  const oscs: OscillatorNode[] = [];
  const out = ctx.createGain();
  out.gain.value = 0.48;

  const bp = ctx.createBiquadFilter();
  bp.type = 'lowpass';
  bp.frequency.value = 420;
  bp.Q.value = 1.8;

  const lfo = ctx.createOscillator();
  const lfoGain = ctx.createGain();
  lfo.frequency.value = 0.05;
  lfoGain.gain.value = 160;
  lfo.connect(lfoGain);
  lfoGain.connect(bp.frequency);
  lfo.start();

  freqs.forEach((f, idx) => {
    const o = ctx.createOscillator();
    o.type = idx === 0 ? 'triangle' : 'sine';
    o.frequency.value = f;
    o.detune.value = idx * 6 - 6;
    const g = ctx.createGain();
    g.gain.value = idx === 0 ? 0.42 : 0.24;
    o.connect(g);
    g.connect(bp);
    o.start();
    oscs.push(o);
  });

  bp.connect(out);
  out.connect(bus);

  return () => {
    oscs.forEach((o) => o.stop());
    lfo.stop();
    out.disconnect();
  };
}
