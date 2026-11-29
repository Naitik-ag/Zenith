// Every time in the film, in seconds. Scenes read from here so the edit lives in one place.

export const FPS = 60;
export const DURATION = 42.5;

export const T = {
  laptopIn: [0.1, 1.4],
  lidOpen: [0.8, 3.4],
  orbit: [0.0, 4.6],
  screenWake: [2.5, 3.7],
  zoomIn: [4.1, 6.9],

  music: 7.1,
  pointerToIsland: [8.9, 9.45],
  hoverLift: 9.5,
  playerOpen: 9.68,
  pointerAway: [12.1, 12.75],
  playerClose: 12.3,

  hud: 12.9,
  hudKeys: [12.9, 13.18, 13.46, 13.74],
  hudDisplay: 14.35,
  hudDisplayKeys: [14.35, 14.63, 14.91],

  airpods: 15.65,
  airpodsEnd: 18.25,

  timer: 18.7,
  timerEnd: 22.0,

  dragStart: 21.85,
  dropZoneOpen: 22.55,
  dropOver: 23.15,
  drop: 23.65,

  calendar: 25.95,
  calendarEnd: 29.55,

  claude: 29.75,
  claudeDone: 31.65,
  claudeEnd: 33.45,

  pullBack: [33.9, 36.7],
  endCard: [36.2, 42.5],
};

/** Captions: short, plain, British English. */
export const CAPTIONS: {from: number; to: number; text: string}[] = [
  {from: 4.6, to: 6.8, text: 'Your notch, brought to life.'},
  {from: 7.25, to: 9.55, text: 'Now Playing sits beside the camera.'},
  {from: 9.8, to: 12.2, text: 'Hover to open the full player.'},
  {from: 13.0, to: 15.5, text: 'Volume and brightness, kept small.'},
  {from: 15.8, to: 18.55, text: 'AirPods show their battery as they connect.'},
  {from: 18.85, to: 21.95, text: 'Timers count down in the notch.'},
  {from: 22.05, to: 25.7, text: 'Drop a file on the notch to keep it.'},
  {from: 26.1, to: 29.5, text: 'Your next event, one glance away.'},
  {from: 29.9, to: 33.4, text: 'See when Claude Code is done.'},
];

/**
 * Close-up framing: compact shapes get a tighter shot than open panels. Each entry is when the
 * island starts becoming that kind of shape.
 */
export const FRAMING: {at: number; panel: boolean}[] = [
  {at: 0, panel: false},
  {at: T.playerOpen, panel: true},
  {at: T.playerClose, panel: false},
  {at: T.dropZoneOpen, panel: true},
  {at: T.calendarEnd, panel: false},
];
