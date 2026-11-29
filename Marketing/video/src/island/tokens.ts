// Values mirror the app: Packages/IslandUI/Sources/IslandUI/Tokens.swift,
// Packages/IslandCore/Sources/IslandCore/MotionTokens.swift and design.md.
// Everything inside the island is in points (pt); the screen is drawn at 1 CSS px = 1 pt and
// then zoomed, so the type stays sharp in the close-up.

export const C = {
  base: '#000000',
  primary: '#FFFFFF',
  secondary: 'rgba(255,255,255,0.6)',
  tertiary: 'rgba(255,255,255,0.16)',
  tertiaryText: 'rgba(255,255,255,0.5)',
  separator: 'rgba(255,255,255,0.12)',
  card: 'rgb(28,28,28)', // white 0.11
  scrubFill: 'rgb(219,219,224)', // 0.86, 0.86, 0.88
  // System tints (dark appearance).
  orange: 'rgb(255,158,10)',
  red: 'rgb(255,69,59)',
  green: 'rgb(51,214,74)',
  indigo: 'rgb(94,92,230)',
  sky: 'rgb(64,158,255)',
  claude: 'rgb(217,119,87)', // #D97757, ClaudeSessions.swift
  blue: 'rgb(10,132,255)',
};

export const FONT_TEXT = '"SF Pro", -apple-system, system-ui, sans-serif';
export const FONT_ROUNDED = '"SF Pro Rounded", "SF Pro", -apple-system, system-ui, sans-serif';

type FontSpec = {fontFamily: string; fontSize: number; fontWeight: number; fontVariantNumeric?: string};
const tab = 'tabular-nums';
export const F: Record<string, FontSpec> = {
  compact: {fontFamily: FONT_ROUNDED, fontSize: 13, fontWeight: 600, fontVariantNumeric: tab},
  hero: {fontFamily: FONT_ROUNDED, fontSize: 26, fontWeight: 600, fontVariantNumeric: tab},
  peek: {fontFamily: FONT_TEXT, fontSize: 15, fontWeight: 600},
  dayNumber: {fontFamily: FONT_TEXT, fontSize: 46, fontWeight: 300},
  grid: {fontFamily: FONT_ROUNDED, fontSize: 11, fontWeight: 600, fontVariantNumeric: tab},
  peekTitle: {fontFamily: FONT_TEXT, fontSize: 14, fontWeight: 600},
  title: {fontFamily: FONT_TEXT, fontSize: 17, fontWeight: 600},
  body: {fontFamily: FONT_TEXT, fontSize: 13, fontWeight: 400},
  caption: {fontFamily: FONT_TEXT, fontSize: 11, fontWeight: 500},
};

export const SPACE = {xs: 4, s: 8, m: 12, l: 16, xl: 24};
export const RADIUS = {tile: 10, zone: 14};
export const DOT_SIZE = 5;

/** A spring in Apple's terms: response (s) and damping ratio. */
export type SpringToken = {response: number; dampingRatio: number};
export const MOTION = {
  islandExpand: {response: 0.34, dampingRatio: 0.8},
  islandCollapse: {response: 0.36, dampingRatio: 0.8},
  islandPeek: {response: 0.32, dampingRatio: 0.72},
  islandKeyboard: {response: 0.26, dampingRatio: 0.9},
  hoverLift: {response: 0.4, dampingRatio: 0.45},
  hoverRest: {response: 0.44, dampingRatio: 0.71},
  contentEnter: {response: 0.36, dampingRatio: 0.7},
} satisfies Record<string, SpringToken>;

/** Island geometry (IslandLayout). The notch is a 14-inch MacBook's at default scaling. */
export const NOTCH = {width: 185, height: 32};
export const LAYOUT = {
  shoulderRadius: 6,
  dormantCornerRadius: 10,
  compactEarWidth: 40,
  earInnerPad: 8,
  earOuterPad: 10,
  maxCompactEar: 100,
  compactCornerRadius: 10,
  peekExtraHeight: 24,
  peekMinWidth: 320,
  peekCornerRadius: 14,
  bubbleGap: 6,
  expandedCornerRadius: 24,
  panelWidth: 440,
};
