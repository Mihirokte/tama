// Writes audio cue times (seconds) from the video timeline, so the music lines up with the edit.
import { writeFileSync } from "node:fs";
const m = await import("./src/timeline.ts");
const at = (scene, out) => m.SCENES[scene].from / m.FPS + out;
const cues = {
  duration: m.TOTAL / m.FPS,
  cuts: m.CUT_TIMES,
  drop: m.CUT_TIMES[0],
  outro: m.SCENES.outro.from / m.FPS,
  pops: [
    at("voice", m.srcToOut(m.VOICE, 1.7) / m.FPS), at("voice", m.srcToOut(m.VOICE, 9.5) / m.FPS),
    at("type", m.srcToOut(m.TYPE2, 1.0) / m.FPS), at("type", m.srcToOut(m.TYPE2, 2.4) / m.FPS),
    at("followup", m.srcToOut(m.FOLLOWUP, 2.4) / m.FPS),
    ...[1.2, 4.6, 7.6, 10.8, 13.6].map((t) => at("menu", m.srcToOut(m.MENU, t) / m.FPS)),
    ...[2.4, 9.4, 20.9, 31.4].map((t) => at("tasks", m.srcToOut(m.TASKS, t) / m.FPS)),
    at("agents", 0.45), at("agents", 0.6), at("agents", 0.75),
    at("approval", m.srcToOut(m.APPROVAL, 9.0) / m.FPS),
    ...[2.2, 4.1, 6.0, 7.9, 9.8, 11.7].map((t) => at("skins", m.srcToOut(m.STYLE, t) / m.FPS)),
  ],

};
writeFileSync("audio/cues.json", JSON.stringify(cues, null, 2));
console.log(JSON.stringify(cues));
