// A direct port of IslandPathBuilder (Packages/IslandCore/Sources/IslandCore/IslandShape.swift).
// The path always has the same 14 elements, so any two states interpolate cleanly.

export type ShapeSpec = {bodyWidth: number; height: number; cornerRadius: number; shoulderRadius: number};

const KAPPA = 0.55228475;
const CONTINUOUS_EXTENT = 1.52866483;

export function lerpSpec(a: ShapeSpec, b: ShapeSpec, t: number): ShapeSpec {
  return {
    bodyWidth: a.bodyWidth + (b.bodyWidth - a.bodyWidth) * t,
    height: a.height + (b.height - a.height) * t,
    cornerRadius: a.cornerRadius + (b.cornerRadius - a.cornerRadius) * t,
    shoulderRadius: a.shoulderRadius + (b.shoulderRadius - a.shoulderRadius) * t,
  };
}

function clamped(spec: ShapeSpec): ShapeSpec {
  const s = {...spec};
  s.bodyWidth = Math.max(0, s.bodyWidth);
  s.height = Math.max(0, s.height);
  s.shoulderRadius = Math.max(0, Math.min(s.shoulderRadius, s.height / 2));
  const maxCornerExtent = Math.max(0, Math.min(s.bodyWidth / 2, s.height - s.shoulderRadius));
  s.cornerRadius = Math.max(0, Math.min(s.cornerRadius, maxCornerExtent / CONTINUOUS_EXTENT));
  return s;
}

type P = [number, number];
const f = (n: number) => n.toFixed(3);
const pt = (p: P) => `${f(p[0])} ${f(p[1])}`;

/** SVG path data, y-down with the screen's top edge at y = 0, centred on `centerX`. */
export function islandPath(raw: ShapeSpec, centerX: number): string {
  const s = clamped(raw);
  const rs = s.shoulderRadius;
  const r = s.cornerRadius;
  const h = s.height;
  const left = centerX - s.bodyWidth / 2;
  const right = centerX + s.bodyWidth / 2;
  const k = KAPPA * rs;
  const d: string[] = [];

  d.push(`M ${pt([left - rs, 0])}`);
  d.push(`C ${pt([left - rs + k, 0])} ${pt([left, rs - k])} ${pt([left, rs])}`);
  d.push(`L ${pt([left, h - CONTINUOUS_EXTENT * r])}`);
  d.push(...corner([left, h], r, [0, 1], [1, 0]));
  d.push(`L ${pt([right - CONTINUOUS_EXTENT * r, h])}`);
  d.push(...corner([right, h], r, [1, 0], [0, -1]));
  d.push(`L ${pt([right, rs])}`);
  d.push(`C ${pt([right, rs - k])} ${pt([right + rs - k, 0])} ${pt([right + rs, 0])}`);
  // Slightly above the screen edge so no hairline of wallpaper shows at the top.
  d.push(`L ${pt([right + rs, -2])} L ${pt([left - rs, -2])}`);
  d.push('Z');
  return d.join(' ');
}

function corner(v: P, r: number, a: P, b: P): string[] {
  const p = (before: number, after: number): P => [
    v[0] - a[0] * before * r + b[0] * after * r,
    v[1] - a[1] * before * r + b[1] * after * r,
  ];
  return [
    `C ${pt(p(1.08849299, 0))} ${pt(p(0.86840701, 0))} ${pt(p(0.63149399, 0.074911))}`,
    `C ${pt(p(0.37282401, 0.16905899))} ${pt(p(0.16906001, 0.37282199))} ${pt(p(0.074911, 0.63149399))}`,
    `C ${pt(p(0, 0.86840701))} ${pt(p(0, 1.08849299))} ${pt(p(0, 1.52866483))}`,
  ];
}
