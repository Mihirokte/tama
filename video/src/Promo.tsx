import React from "react";
import { AbsoluteFill, Audio, staticFile, useCurrentFrame } from "remotion";
import { TransitionSeries } from "@remotion/transitions";
import { presentation, timing } from "./transitions";
import { BlackStage, C, Caption, fontFamily, FilmFinish, Headline, Logo, project, SceneFade, Scrims, Shot, useEnter, useExit, cameraAt } from "./components";
import { APPROVAL, BALL_POS, FOLLOWUP, MENU, ORDER, SHOTS, SKINS, TASKS, TRANSITIONS, TYPE2, VOICE, WIDE, SceneId } from "./timeline";

const Intro: React.FC = () => (
  <SceneFade inF={4}>
    <BlackStage>
      <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}><Logo delay={2} /></AbsoluteFill>
    </BlackStage>
  </SceneFade>
);

/** Wide shot: the whole screen, with a callout on the tiny ball. */
const Wide: React.FC = () => {
  const f = useCurrentFrame();
  const cam = cameraAt(SHOTS.wide.cams, f);
  const b = project(cam).toFrame(BALL_POS.cx, BALL_POS.cy);
  const ring = useEnter(22, 12);
  const pulse = 1 + Math.sin(f / 6) * 0.08;
  const exit = useExit(14, 6);
  const label = useEnter(30) * exit;
  return (
    <SceneFade>
      <Shot src="wide.mov" segments={WIDE} cams={SHOTS.wide.cams} focus={{ x: BALL_POS.cx, y: BALL_POS.cy, r: 120 }} dim={0.35} />
      <Scrims bottomRight={false} />
      <div style={{ position: "absolute", left: b.x - 46, top: b.y - 46, width: 92, height: 92, borderRadius: "50%", border: `3px solid ${C.red}`,
        opacity: ring * exit, transform: `scale(${(0.4 + 0.6 * ring) * pulse})`, boxShadow: `0 0 34px ${C.red}` }} />
      <div style={{ position: "absolute", left: b.x - 430, top: b.y - 22, width: 360, textAlign: "right", opacity: label, transform: `translateX(${(1 - label) * -24}px)` }}>
        <span style={{ fontFamily, fontSize: 30, fontWeight: 800, color: C.text }}>This is tama.</span>
        <div style={{ fontFamily, fontSize: 22, color: C.sub, marginTop: 4 }}>That's all the space it takes.</div>
      </div>
      <Headline kicker="Watching. Reading. Working.">You're in the middle of something.</Headline>
    </SceneFade>
  );
};

const FootageScene: React.FC<{
  src: string; shot: { cams: any; clicks?: number[] }; segments: any; kicker: string; title: React.ReactNode; caption: React.ReactNode;
  focus?: { x: number; y: number; r: number }; ball?: boolean; titleWidth?: number; captionDelay?: number;
}> = ({ src, shot, segments, kicker, title, caption, focus, ball = true, titleWidth, captionDelay }) => (
  <SceneFade>
    <Shot src={src} segments={segments} cams={shot.cams} clicks={shot.clicks} ball={ball ? { x: BALL_POS.cx, y: BALL_POS.cy } : undefined}
      focus={focus ?? { x: 1170, y: 500, r: 330 }} dim={0.5} />
    <Scrims />
    <Headline kicker={kicker} width={titleWidth}>{title}</Headline>
    <Caption delay={captionDelay}>{caption}</Caption>
  </SceneFade>
);

const AGENTS = ["Claude Code", "Codex", "Kiro", "Gemini CLI", "Cursor", "GitHub Copilot", "OpenCode", "goose", "Amp", "Cline", "Mistral Vibe", "+ any ACP agent"];

const Agents: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <SceneFade>
      <BlackStage>
        <Headline kicker="Bring your own agent" width={1100}>Any AI agent on your Mac.</Headline>
        <div style={{ position: "absolute", left: 96, right: 96, top: 420, display: "flex", flexWrap: "wrap", gap: 18, justifyContent: "center" }}>
          {AGENTS.map((a, i) => {
            const p = useEnter(10 + i * 3, 14);
            const hot = i < 3;
            return (
              <div key={a} style={{ fontFamily, fontSize: 30, fontWeight: 600, padding: "16px 28px", borderRadius: 999, color: C.text,
                background: hot ? "rgba(225,29,72,0.22)" : "rgba(255,255,255,0.05)", border: `1.5px solid ${hot ? C.red : "rgba(255,255,255,0.18)"}`,
                boxShadow: hot ? `0 0 30px rgba(255,45,61,0.35)` : "none", opacity: p, transform: `translateY(${(1 - p) * 40 + Math.sin((f + i * 9) / 18) * 3}px)` }}>{a}</div>
            );
          })}
        </div>
        <Caption delay={40}>tama finds the agents you've installed and connects them. No setup.</Caption>
      </BlackStage>
    </SceneFade>
  );
};

const Outro: React.FC = () => {
  const t = useEnter(26);
  return (
    <SceneFade outF={16}>
      <BlackStage>
        <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
          <div style={{ marginTop: -60 }}><Logo scale={0.8} delay={0} /></div>
          <div style={{ fontFamily, fontSize: 44, fontWeight: 800, color: C.text, marginTop: 64, opacity: t, letterSpacing: -1 }}>
            Your AI, on the same screen.
          </div>
          <div style={{ fontFamily, fontSize: 24, color: C.sub, marginTop: 14, opacity: useEnter(34) }}>macOS 14+ · Apple silicon & Intel</div>
        </AbsoluteFill>
        <div style={{ position: "absolute", bottom: 34, width: "100%", textAlign: "center", fontFamily, fontSize: 15, color: "#6f6868" }}>
          Big Buck Bunny © Blender Foundation · peach.blender.org · CC BY 3.0
        </div>
      </BlackStage>
    </SceneFade>
  );
};

export const Promo: React.FC = () => {
  const scenes: Record<SceneId, React.ReactNode> = {
    intro: <Intro />,
    wide: <Wide />,
    voice: (
      <FootageScene src="voice.mov" shot={SHOTS.voice} segments={VOICE} kicker="Click"
        title={<>Click. Ask.<br />Keep watching.</>}
        caption={<>Talk to your AI agent without leaving the video. Wispr Flow or Apple speech does the typing.</>} />
    ),
    type: (
      <FootageScene src="type2.mov" shot={SHOTS.type} segments={TYPE2} kicker="Double-click"
        title={<>Type it,<br />right here.</>}
        caption={<>A clean box in the middle of your screen. Type <b style={{ color: C.text }}>/</b> for tama and agent commands.</>}
        focus={{ x: 900, y: 470, r: 440 }} captionDelay={60} />
    ),
    followup: (
      <FootageScene src="followup.mov" shot={SHOTS.followup} segments={FOLLOWUP} kicker="Follow up" ball={false}
        title={<>Pick up where<br />you left off.</>}
        caption={<>Continue any conversation. Your agent keeps the context, even after a restart.</>}
        focus={{ x: 900, y: 470, r: 440 }} />
    ),
    menu: (
      <FootageScene src="menu.mov" shot={SHOTS.menu} segments={MENU} kicker="Right-click" ball={false}
        title={<>Everything,<br />one click away.</>}
        caption={<>Conversations, agents, Kiro's own agents and workflows, access, voice and style.</>}
        focus={{ x: 1300, y: 330, r: 380 }} />
    ),
    tasks: (
      <FootageScene src="tasks.mov" shot={SHOTS.tasks} segments={TASKS} kicker="Delegate"
        title={<>Start agents.<br />Run workflows.</>}
        caption={<>Hand real work to Kiro or Codex. Run several at once, check on them, stop any one.</>}
        focus={{ x: 1000, y: 450, r: 470 }} />
    ),
    agents: <Agents />,
    approval: (
      <FootageScene src="approval.mov" shot={SHOTS.approval} segments={APPROVAL} kicker="Safe by default"
        title={<>Asks before<br />anything destructive.</>}
        caption={<>Reads run on their own. Deletes, kills and pushes wait for your OK.</>}
        focus={{ x: 1180, y: 560, r: 380 }} />
    ),
    skins: (
      <FootageScene src="style.mov" shot={SHOTS.skins} segments={SKINS} kicker="Make it yours" ball={false}
        title={<>Your ball,<br />your style.</>}
        caption={<>Six styles, any colour, three sizes. It even bounces.</>}
        focus={{ x: 1277, y: 433, r: 110 }} />
    ),
    outro: <Outro />,
  };
  return (
    <AbsoluteFill style={{ backgroundColor: C.black }}>
      <TransitionSeries>
        {ORDER.flatMap(([id, dur], i) => {
          const items: React.ReactNode[] = [];
          if (i > 0) {
            const t = TRANSITIONS[id as Exclude<SceneId, "intro">];
            items.push(<TransitionSeries.Transition key={`t-${id}`} presentation={presentation(t.kind)} timing={timing(t.dur)} />);
          }
          items.push(<TransitionSeries.Sequence key={id} durationInFrames={dur} name={id}>{scenes[id]}</TransitionSeries.Sequence>);
          return items;
        })}
      </TransitionSeries>
      <FilmFinish />
      <Audio src={staticFile("soundtrack.wav")} />
    </AbsoluteFill>
  );
};
