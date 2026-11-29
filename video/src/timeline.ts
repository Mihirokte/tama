export const FPS = 30;
export const WIDTH = 1920;
export const HEIGHT = 1080;
export const s = (sec: number) => Math.round(sec * FPS);

/** A piece of a source clip: [start, end) seconds, played at `rate`. */
export type Segment = { start: number; end: number; rate: number };
export const segFrames = (g: Segment) => Math.round(((g.end - g.start) / g.rate) * FPS);
export const totalFrames = (gs: Segment[]) => gs.reduce((a, g) => a + segFrames(g), 0);

/** Output frame (within the shot) at which a source time plays. */
export const srcToOut = (gs: Segment[], t: number) => {
  let out = 0;
  for (const g of gs) {
    if (t < g.end) return out + Math.round(((Math.max(t, g.start) - g.start) / g.rate) * FPS);
    out += segFrames(g);
  }
  return out;
};

/** Camera keyframe: look at (cx, cy) in screen points (1440x900) at `zoom`. */
export type Cam = { f: number; cx: number; cy: number; zoom: number };

// Source clips are full-screen Retina recordings: 2880x1800 px = 1440x900 pt.
// Where things are (pt): ball centre (1407, 383); answer bubble x 1010-1416, y 360-630;
// centred text box x 378-1060, y 340-480; approval card bubble y 360-758.

export const WIDE: Segment[] = [{ start: 0.5, end: 4.0, rate: 1 }];
export const VOICE: Segment[] = [
  { start: 1.2, end: 10.5, rate: 1.6 }, // click, listening, Wispr transcribes
  { start: 10.5, end: 17.5, rate: 2.8 }, // agent works
  { start: 17.5, end: 21.0, rate: 1.0 }, // answer
];
export const TYPE: Segment[] = [
  { start: 1.0, end: 9.6, rate: 1.6 }, // double-click, slash menu, typing
  { start: 9.6, end: 13.0, rate: 2.2 }, // agent works
  { start: 13.0, end: 16.5, rate: 1.0 }, // drafted reply
];
export const APPROVAL: Segment[] = [
  { start: 1.5, end: 9.0, rate: 2.5 },
  { start: 9.0, end: 14.5, rate: 1.0 }, // approval card, Deny
  { start: 14.5, end: 18.0, rate: 1.75 },
];
export const TYPE2: Segment[] = [
  { start: 0.1, end: 15.2, rate: 1.5 }, // double-click, "/" commands, typing the request
  { start: 15.2, end: 19.5, rate: 3.0 },  // agent works
  { start: 19.5, end: 23.0, rate: 1.0 },  // drafted reply
];
export const FOLLOWUP: Segment[] = [
  { start: 2.2, end: 10.8, rate: 1.5 }, // "Continue: …" box, typing the follow-up
  { start: 10.8, end: 19.0, rate: 3.0 },
  { start: 19.0, end: 22.5, rate: 1.0 },  // revised reply, same conversation
];
export const MENU: Segment[] = [{ start: 0.8, end: 16.8, rate: 1.5 }];
export const TASKS: Segment[] = [
  { start: 2.2, end: 16.0, rate: 2.4 },  // a Kiro task, then a Codex task, both running
  { start: 16.0, end: 20.4, rate: 1.0 },  // Conversations: both listed with status
  { start: 20.6, end: 26.0, rate: 3.0 },  // a long task starts
  { start: 26.0, end: 33.8, rate: 1.6 },  // Stop
];
export const STYLE: Segment[] = [{ start: 1.0, end: 25.0, rate: 2.3 }];
export const SKINS: Segment[] = STYLE;

const at = (gs: Segment[], t: number) => srcToOut(gs, t);

const BALL = { cx: 1407, cy: 383 };
const BUBBLE = { cx: 1150, cy: 500 };

export const SHOTS = {
  wide: { cams: [{ f: 0, cx: 720, cy: 450, zoom: 1 }, { f: s(3.5), cx: 790, cy: 450, zoom: 1.08 }] as Cam[] },
  voice: {
    cams: [
      { f: 0, cx: 790, cy: 450, zoom: 1.08 },
      { f: s(1.4), ...BUBBLE, zoom: 1.6 },
      { f: s(11), ...BUBBLE, zoom: 1.68 },
    ] as Cam[],
    clicks: [1.7, 9.5],
  },
  type: {
    cams: [
      { f: 0, cx: 720, cy: 470, zoom: 1.3 },
      { f: at(TYPE2, 1.8), cx: 720, cy: 500, zoom: 1.62 },  // slash list fully in view
      { f: at(TYPE2, 6.2), cx: 720, cy: 430, zoom: 1.78 },  // close on the text as it's typed
      { f: at(TYPE2, 14.6), cx: 720, cy: 430, zoom: 1.8 },
      { f: at(TYPE2, 15.6), ...BUBBLE, zoom: 1.6 },
      { f: totalFrames(TYPE2), ...BUBBLE, zoom: 1.66 },
    ] as Cam[],
    clicks: [1.0],
  },
  followup: {
    cams: [
      { f: 0, cx: 720, cy: 430, zoom: 1.6 },
      { f: at(FOLLOWUP, 3.5), cx: 720, cy: 430, zoom: 1.8 },
      { f: at(FOLLOWUP, 10.4), cx: 720, cy: 430, zoom: 1.8 },
      { f: at(FOLLOWUP, 11.4), ...BUBBLE, zoom: 1.6 },
      { f: totalFrames(FOLLOWUP), ...BUBBLE, zoom: 1.66 },
    ] as Cam[],
  },
  menu: { cams: [{ f: 0, cx: 980, cy: 450, zoom: 1.15 }, { f: totalFrames(MENU), cx: 1000, cy: 450, zoom: 1.22 }] as Cam[] },
  tasks: {
    cams: [
      { f: 0, cx: 900, cy: 440, zoom: 1.4 },
      { f: at(TASKS, 16.0), cx: 1000, cy: 440, zoom: 1.4 },
      { f: at(TASKS, 16.6), cx: 1100, cy: 450, zoom: 1.45 },
      { f: at(TASKS, 20.4), cx: 1100, cy: 450, zoom: 1.45 },
      { f: at(TASKS, 21.2), cx: 900, cy: 440, zoom: 1.45 },
      { f: at(TASKS, 26.2), cx: 900, cy: 440, zoom: 1.45 },
      { f: at(TASKS, 27.0), ...BUBBLE, zoom: 1.6 },
      { f: totalFrames(TASKS), ...BUBBLE, zoom: 1.64 },
    ] as Cam[],
    clicks: [2.4, 9.4, 20.9],
  },
  approval: {
    cams: [
      { f: 0, cx: 1000, cy: 520, zoom: 1.2 },
      { f: s(1.2), cx: 1150, cy: 580, zoom: 1.42 },
      { f: totalFrames(APPROVAL), cx: 1150, cy: 585, zoom: 1.48 },
    ] as Cam[],
  },
  skins: {
    cams: [
      { f: 0, cx: 1277, cy: 433, zoom: 2.2 },
      { f: totalFrames(STYLE), cx: 1277, cy: 433, zoom: 2.5 },
    ] as Cam[],
  },
};

export const BALL_POS = BALL;

const order = [
  ["intro", s(3.2)],
  ["wide", totalFrames(WIDE)],
  ["voice", totalFrames(VOICE)],
  ["type", totalFrames(TYPE2)],
  ["followup", totalFrames(FOLLOWUP)],
  ["menu", totalFrames(MENU)],
  ["tasks", totalFrames(TASKS)],
  ["agents", s(4.6)],
  ["approval", totalFrames(APPROVAL)],
  ["skins", totalFrames(STYLE)],
  ["outro", s(4.8)],
] as const;

export type SceneId = (typeof order)[number][0];
export type TransitionKind = "dissolve" | "push" | "match";

/** Transition into each scene after the first: kind and length in frames. Scenes overlap by that length. */
export const TRANSITIONS: Record<Exclude<SceneId, "intro">, { kind: TransitionKind; dur: number }> = {
  wide: { kind: "push", dur: 20 },
  voice: { kind: "match", dur: 16 },   // same screen: pure cross-dissolve, camera keeps moving
  type: { kind: "dissolve", dur: 28 },
  followup: { kind: "match", dur: 16 },  // same inbox, same conversation
  menu: { kind: "dissolve", dur: 24 },
  tasks: { kind: "dissolve", dur: 24 },
  agents: { kind: "push", dur: 42 },
  approval: { kind: "push", dur: 22 },
  skins: { kind: "dissolve", dur: 20 },
  outro: { kind: "push", dur: 24 },
};

export const ORDER = order;
export const SCENES = {} as Record<SceneId, { from: number; dur: number }>;
/** Midpoint of each transition, in seconds: where the music marks a cut. */
export const CUT_TIMES: number[] = [];
let cursor = 0;
order.forEach(([id, dur], i) => {
  if (i > 0) {
    const t = TRANSITIONS[id as Exclude<SceneId, "intro">].dur;
    cursor -= t;
    CUT_TIMES.push((cursor + t / 2) / FPS);
  }
  SCENES[id] = { from: cursor, dur };
  cursor += dur;
});
export const TOTAL = cursor;
