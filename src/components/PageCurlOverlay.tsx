import type { CronistaThemeMode } from '../types/cronista';

interface PageCurlOverlayProps {
  /** Curl completion from 0 (right edge) to 1 (left edge). */
  progress: number;
  /** Normalized vertical finger coordinate (0..1) controlling paper corner tilt. */
  touchYRatio: number;
  themeMode: CronistaThemeMode;
}

const PAPER_PALETTES: Record<
  CronistaThemeMode,
  {
    edgeDark: string;
    midLight: string;
    creaseSpecular: string;
    inkBleed: string;
    castShadow: string;
  }
> = {
  marfil: {
    edgeDark: '#DED6C6',
    midLight: '#FCFBF7',
    creaseSpecular: '#FFFFFF',
    inkBleed: 'rgba(28, 25, 23, 0.08)',
    castShadow: 'rgba(20, 17, 14, 0.26)',
  },
  sepia: {
    edgeDark: '#D2C0A0',
    midLight: '#F7EFE0',
    creaseSpecular: '#FFFDF7',
    inkBleed: 'rgba(43, 33, 24, 0.09)',
    castShadow: 'rgba(29, 21, 13, 0.30)',
  },
  nocturna: {
    edgeDark: '#0D1014',
    midLight: '#232933',
    creaseSpecular: '#363F4D',
    inkBleed: 'rgba(232, 228, 220, 0.06)',
    castShadow: 'rgba(0, 0, 0, 0.62)',
  },
  oled: {
    edgeDark: '#050608',
    midLight: '#181B20',
    creaseSpecular: '#2A2F38',
    inkBleed: 'rgba(225, 222, 214, 0.05)',
    castShadow: 'rgba(0, 0, 0, 0.76)',
  },
};

/**
 * 60fps Apple Books / Moon+ Reader Pro 3D Page Curl overlay:
 * Renders cylindrical paper backside shading, specular crease highlight,
 * faint translucent ink bleed-through lines, and soft perspective cast shadows.
 */
export function PageCurlOverlay({
  progress,
  touchYRatio,
  themeMode,
}: PageCurlOverlayProps) {
  const p = Math.min(0.995, Math.max(0.005, progress));
  const palette = PAPER_PALETTES[themeMode];

  // Normalized 1000x1400 SVG coordinate space for crisp vector curl physics
  const W = 1000;
  const H = 1400;
  const arc = Math.sin(p * Math.PI);
  const tilt = (Math.min(0.85, Math.max(0.15, touchYRatio)) - 0.5) * 230 * arc;

  const foldCenterX = (1 - p) * W;
  const foldTopX = Math.min(W + 60, Math.max(-60, foldCenterX + tilt));
  const foldBottomX = Math.min(W + 60, Math.max(-60, foldCenterX - tilt));

  const flapWidth = Math.max(18, arc * 320);
  const backTopX = foldTopX - flapWidth * (1 - (touchYRatio - 0.5) * 0.22);
  const backBottomX = foldBottomX - flapWidth * (1 + (touchYRatio - 0.5) * 0.22);

  const shadowWidth = Math.max(22, arc * 150);

  // Backside curled flap polygon
  const flapPoints = `${backTopX},0 ${foldTopX},0 ${foldBottomX},${H} ${backBottomX},${H}`;
  // Cast shadow falling onto the revealed page to the right of the fold
  const rightShadowPoints = `${foldTopX},0 ${foldTopX + shadowWidth},0 ${foldBottomX + shadowWidth},${H} ${foldBottomX},${H}`;
  // Soft ambient shadow cast onto the turning page to the left of the curled flap
  const leftShadowPoints = `${backTopX - shadowWidth * 0.55},0 ${backTopX},0 ${backBottomX},${H} ${backBottomX - shadowWidth * 0.55},${H}`;

  return (
    <svg
      className="page-curl-overlay"
      viewBox={`0 0 ${W} ${H}`}
      preserveAspectRatio="none"
      aria-hidden="true"
    >
      <defs>
        <linearGradient id="cronista-curl-cylinder" x1="0%" y1="0%" x2="100%" y2="0%">
          <stop offset="0%" stopColor={palette.edgeDark} />
          <stop offset="28%" stopColor={palette.midLight} />
          <stop offset="76%" stopColor={palette.midLight} />
          <stop offset="94%" stopColor={palette.creaseSpecular} />
          <stop offset="100%" stopColor={palette.edgeDark} />
        </linearGradient>

        <linearGradient id="cronista-curl-right-shadow" x1="0%" y1="0%" x2="100%" y2="0%">
          <stop offset="0%" stopColor={palette.castShadow} />
          <stop offset="45%" stopColor={palette.castShadow} stopOpacity="0.38" />
          <stop offset="100%" stopColor={palette.castShadow} stopOpacity="0" />
        </linearGradient>

        <linearGradient id="cronista-curl-left-shadow" x1="0%" y1="0%" x2="100%" y2="0%">
          <stop offset="0%" stopColor={palette.castShadow} stopOpacity="0" />
          <stop offset="100%" stopColor={palette.castShadow} stopOpacity="0.45" />
        </linearGradient>

        <clipPath id="cronista-flap-clip">
          <polygon points={flapPoints} />
        </clipPath>
      </defs>

      {/* Cast shadow onto underlying revealed page */}
      <polygon points={rightShadowPoints} fill="url(#cronista-curl-right-shadow)" />

      {/* Soft occlusion shadow under curled flap edge */}
      <polygon points={leftShadowPoints} fill="url(#cronista-curl-left-shadow)" />

      {/* Curled paper backside cylinder */}
      <polygon points={flapPoints} fill="url(#cronista-curl-cylinder)" />

      {/* Faint mirrored typography lines bleeding subtly through paper stock */}
      <g clipPath="url(#cronista-flap-clip)">
        {Array.from({ length: 18 }).map((_, idx) => {
          const y = 130 + idx * 64;
          if (idx % 6 === 5) return null;
          return (
            <line
              key={idx}
              x1={Math.min(backTopX, backBottomX) + 26}
              y1={y}
              x2={Math.max(foldTopX, foldBottomX) - 24}
              y2={y + tilt * 0.04}
              stroke={palette.inkBleed}
              strokeWidth="9"
              strokeLinecap="round"
            />
          );
        })}
      </g>

      {/* Crisp paper fold specular spine */}
      <line
        x1={foldTopX}
        y1={0}
        x2={foldBottomX}
        y2={H}
        stroke={palette.creaseSpecular}
        strokeWidth="3"
        strokeOpacity="0.85"
      />
    </svg>
  );
}
