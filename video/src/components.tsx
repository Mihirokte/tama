import React from "react";
import { AbsoluteFill, Easing, interpolate, OffthreadVideo, Sequence, spring, staticFile, useCurrentFrame, useVideoConfig } from "remotion";
import { loadFont as loadInter } from "@remotion/google-fonts/Inter";
import { loadFont as loadOutfit } from "@remotion/google-fonts/Outfit";
import { loadFont as loadJP } from "@remotion/google-fonts/NotoSansJP";
import { Cam, FPS, HEIGHT, Segment, segFrames, srcToOut, WIDTH } from "./timeline";

export const { fontFamily } = loadInter("normal", { weights: ["400", "500", "600", "800"], subsets: ["latin"] });
export const { fontFamily: brandFont } = loadOutfit("normal", { weights: ["600", "800"], subsets: ["latin"] });
export const { fontFamily: jpFont } = loadJP("normal", { weights: ["700"] });

/** Black and red brand palette. */
export const C = {
  black: "#050505",
  ink: "#0d0b0b",
  red: "#ff2d3d",
  crimson: "#e11d48",
  deep: "#7f0a16",
  text: "#f6f4f4",
  sub: "#b9b3b3",
};

const ease = Easing.bezier(0.65, 0, 0.35, 1);

/** Interpolated camera at frame f. */
export const cameraAt = (cams: Cam[], f: number) => {
  const fs = cams.map((c) => c.f);
  const opt = { extrapolateLeft: "clamp" as const, extrapolateRight: "clamp" as const, easing: ease };
  if (cams.length === 1) return cams[0];
  return {
    cx: interpolate(f, fs, cams.map((c) => c.cx), opt),
    cy: interpolate(f, fs, cams.map((c) => c.cy), opt),
    zoom: interpolate(f, fs, cams.map((c) => c.zoom), opt),
  };
};

/** Screen point (pt) to frame pixel for a camera, with edge clamping. */
export const project = (cam: { cx: number; cy: number; zoom: number }) => {
  const k = (WIDTH / 1440) * cam.zoom; // px per pt
  const left = Math.min(0, Math.max(WIDTH - 1440 * k, WIDTH / 2 - cam.cx * k));
  const top = Math.min(0, Math.max(HEIGHT - 900 * k, HEIGHT / 2 - cam.cy * k));
  return { k, left, top, toFrame: (x: number, y: number) => ({ x: left + x * k, y: top + y * k }) };
};

/**
 * A full-screen recording filling the frame, with a moving camera, a soft
 * spotlight on the point of interest, and click ripples on the ball.
 */
export const Shot: React.FC<{
  src: string; segments: Segment[]; cams: Cam[]; focus?: { x: number; y: number; r: number };
  clicks?: number[]; ball?: { x: number; y: number }; dim?: number;
}> = ({ src, segments, cams, focus, clicks = [], ball, dim = 0.55 }) => {
  const f = useCurrentFrame();
  const cam = cameraAt(cams, f);
  const p = project(cam);
  let from = 0;
  const fp = focus ? p.toFrame(focus.x, focus.y) : null;
  return (
    <AbsoluteFill style={{ overflow: "hidden", backgroundColor: C.black }}>
      <div style={{ position: "absolute", left: p.left, top: p.top, width: 1440 * p.k, height: 900 * p.k }}>
        {segments.map((g, i) => {
          const dur = segFrames(g);
          const el = (
            <Sequence key={i} from={from} durationInFrames={dur} layout="none">
              <OffthreadVideo src={staticFile(src)} muted trimBefore={Math.round(g.start * FPS)} playbackRate={g.rate}
                style={{ position: "absolute", inset: 0, width: "100%", height: "100%" }} />
            </Sequence>
          );
          from += dur;
          return el;
        })}
      </div>
      {fp && (
        <AbsoluteFill style={{ background: `radial-gradient(circle at ${fp.x}px ${fp.y}px, rgba(0,0,0,0) ${focus!.r * p.k * 0.55}px, rgba(0,0,0,${dim}) ${focus!.r * p.k * 1.5}px)` }} />
      )}
      {ball && clicks.map((t, i) => {
        const at = srcToOut(segments, t);
        const local = f - at;
        if (local < 0 || local > 24) return null;
        const b = p.toFrame(ball.x, ball.y);
        const r = interpolate(local, [0, 24], [10, 90], { easing: Easing.out(Easing.cubic) });
        const o = interpolate(local, [0, 24], [0.9, 0]);
        return (
          <div key={i} style={{ position: "absolute", left: b.x - r, top: b.y - r, width: r * 2, height: r * 2, borderRadius: "50%",
            border: `3px solid ${C.red}`, opacity: o, boxShadow: `0 0 30px ${C.red}` }} />
        );
      })}
    </AbsoluteFill>
  );
};

/** Dark corner scrims so overlay text reads over any footage. */
export const Scrims: React.FC<{ topLeft?: boolean; bottomRight?: boolean }> = ({ topLeft = true, bottomRight = true }) => (
  <AbsoluteFill style={{ pointerEvents: "none" }}>
    {topLeft && <AbsoluteFill style={{ background: "radial-gradient(ellipse 1100px 620px at 0% 0%, rgba(5,5,5,0.92) 0%, rgba(5,5,5,0.6) 45%, rgba(5,5,5,0) 75%)" }} />}
    {bottomRight && <AbsoluteFill style={{ background: "radial-gradient(ellipse 1000px 460px at 100% 100%, rgba(5,5,5,0.92) 0%, rgba(5,5,5,0.55) 50%, rgba(5,5,5,0) 78%)" }} />}
  </AbsoluteFill>
);

export const useEnter = (delay = 0, damping = 18) => {
  const f = useCurrentFrame();
  const { fps } = useVideoConfig();
  return spring({ frame: f - delay, fps, config: { damping, mass: 0.8 } });
};

/** Scene edges are handled by the transitions; kept so scenes stay wrapped consistently. */
export const SceneFade: React.FC<{ children: React.ReactNode; inF?: number; outF?: number }> = ({ children }) => <AbsoluteFill>{children}</AbsoluteFill>;

/** 1 while on screen, easing to 0 over the last `frames` frames of the scene, so text clears before the cut. */
export const useExit = (frames = 16, lead = 6) => {
  const f = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  return interpolate(f, [durationInFrames - frames - lead, durationInFrames - lead], [1, 0], {
    extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.in(Easing.cubic) });
};

/** Gentle film finish over everything: vignette and fine moving grain. */
export const FilmFinish: React.FC = () => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={{ pointerEvents: "none" }}>
      <AbsoluteFill style={{ background: "radial-gradient(ellipse at center, rgba(0,0,0,0) 60%, rgba(0,0,0,0.38) 100%)" }} />
      <AbsoluteFill style={{ opacity: 0.06, mixBlendMode: "overlay" }}>
        <svg width="100%" height="100%">
          <filter id="g"><feTurbulence type="fractalNoise" baseFrequency="0.9" numOctaves="2" seed={f % 30} /></filter>
          <rect width="100%" height="100%" filter="url(#g)" />
        </svg>
      </AbsoluteFill>
    </AbsoluteFill>
  );
};

/** Headline, top left: the first thing the eye lands on. */
export const Headline: React.FC<{ kicker: string; children: React.ReactNode; delay?: number; width?: number }> = ({ kicker, children, delay = 6, width = 760 }) => {
  const k = useEnter(delay);
  const h = useEnter(delay + 4);
  const out = useExit(14, 8);
  return (
    <div style={{ position: "absolute", left: 96, top: 84, width, opacity: out, transform: `translateY(${(1 - out) * -18}px)`, filter: `blur(${(1 - out) * 6}px)` }}>
      <div style={{ display: "flex", alignItems: "center", gap: 14, opacity: k, transform: `translateX(${(1 - k) * -30}px)` }}>
        <div style={{ width: 34, height: 4, background: C.red, borderRadius: 2, boxShadow: `0 0 14px ${C.red}` }} />
        <div style={{ fontFamily, fontSize: 22, fontWeight: 600, letterSpacing: 4, textTransform: "uppercase", color: C.red }}>{kicker}</div>
      </div>
      <div style={{ fontFamily, fontSize: 82, fontWeight: 800, lineHeight: 1.02, letterSpacing: -2.5, color: C.text, marginTop: 18,
        opacity: h, transform: `translateY(${(1 - h) * 36}px)`, textShadow: "0 4px 30px rgba(0,0,0,0.6)" }}>{children}</div>
    </div>
  );
};

/** Supporting line, bottom right: where the eye ends, diagonal to the headline. */
export const Caption: React.FC<{ children: React.ReactNode; delay?: number; width?: number }> = ({ children, delay = 16, width = 600 }) => {
  const p = useEnter(delay);
  const out = useExit(14, 10);
  return (
    <div style={{ position: "absolute", right: 96, bottom: 78, width, textAlign: "right", opacity: p * out, transform: `translateY(${(1 - p) * 24 + (1 - out) * 14}px)`, filter: `blur(${(1 - out) * 6}px)` }}>
      <div style={{ fontFamily, fontSize: 30, fontWeight: 400, lineHeight: 1.42, color: C.sub, textShadow: "0 2px 18px rgba(0,0,0,0.8)" }}>{children}</div>
      <div style={{ width: 80, height: 3, background: C.red, marginLeft: "auto", marginTop: 18, borderRadius: 2 }} />
    </div>
  );
};

/** Red glossy orb, CSS, for the logo. */
export const Orb: React.FC<{ size: number; glow?: number }> = ({ size, glow = 1 }) => {
  const f = useCurrentFrame();
  const rot = (f / FPS) * 40;
  return (
    <div style={{ width: size, height: size, position: "relative" }}>
      <div style={{ position: "absolute", inset: 0, borderRadius: "50%", boxShadow: `0 0 ${size * 0.4 * glow}px ${size * 0.06 * glow}px rgba(255,45,61,0.55)` }} />
      <div style={{ position: "absolute", inset: 0, borderRadius: "50%", overflow: "hidden", background: "radial-gradient(circle at 36% 30%, #ffb0b8 0%, #e11d48 45%, #3d0410 100%)" }}>
        <div style={{ position: "absolute", inset: "-15%", transform: `rotate(${-rot}deg)`, mixBlendMode: "screen", opacity: 0.55,
          background: "conic-gradient(from 0deg, rgba(255,120,80,0.7), rgba(255,40,120,0.5), rgba(225,29,72,0), rgba(255,120,80,0.7))" }} />
        <div style={{ position: "absolute", inset: 0, background: "radial-gradient(circle at 42% 38%, transparent 55%, rgba(0,0,0,0.6) 100%)" }} />
        <div style={{ position: "absolute", left: "17%", top: "13%", width: "46%", height: "34%", borderRadius: "50%", transform: "rotate(-20deg)",
          background: "radial-gradient(ellipse at center, rgba(255,255,255,0.85) 0%, rgba(255,255,255,0.22) 45%, rgba(255,255,255,0) 70%)" }} />
      </div>
      <div style={{ position: "absolute", inset: 0, borderRadius: "50%", border: "1.5px solid rgba(255,255,255,0.3)" }} />
    </div>
  );
};

/** tama wordmark: orb + lowercase name + 玉. */
export const Logo: React.FC<{ scale?: number; delay?: number }> = ({ scale = 1, delay = 0 }) => {
  const f = useCurrentFrame();
  const { fps } = useVideoConfig();
  const orb = spring({ frame: f - delay, fps, config: { damping: 9, mass: 0.7 } });
  const word = useEnter(delay + 10);
  const kanji = useEnter(delay + 18);
  return (
    <div style={{ display: "flex", alignItems: "center", gap: 34 * scale }}>
      <div style={{ transform: `scale(${orb}) translateY(${Math.sin(f / 12) * 4}px)` }}><Orb size={150 * scale} /></div>
      <div>
        <div style={{ fontFamily: brandFont, fontSize: 190 * scale, fontWeight: 800, letterSpacing: -8 * scale, lineHeight: 0.9, color: C.text,
          opacity: word, transform: `translateX(${(1 - word) * 40}px)` }}>tama</div>
        <div style={{ display: "flex", alignItems: "center", gap: 14 * scale, marginTop: 10 * scale, opacity: kanji }}>
          <span style={{ fontFamily: jpFont, fontSize: 40 * scale, fontWeight: 700, color: C.red }}>玉</span>
          <span style={{ fontFamily, fontSize: 22 * scale, letterSpacing: 6 * scale, color: C.sub, textTransform: "uppercase" }}>the ball for your AI</span>
        </div>
      </div>
    </div>
  );
};

export const BlackStage: React.FC<{ children: React.ReactNode }> = ({ children }) => {
  const f = useCurrentFrame();
  return (
    <AbsoluteFill style={{ background: C.black, overflow: "hidden" }}>
      <div style={{ position: "absolute", left: "50%", top: "50%", width: 1400, height: 1400, marginLeft: -700, marginTop: -700, borderRadius: "50%",
        background: "radial-gradient(circle, rgba(225,29,72,0.28) 0%, rgba(127,10,22,0.12) 40%, rgba(0,0,0,0) 70%)", transform: `scale(${1 + Math.sin(f / 40) * 0.04})` }} />
      <AbsoluteFill style={{ backgroundImage: "radial-gradient(rgba(255,255,255,0.045) 1px, transparent 1px)", backgroundSize: "30px 30px" }} />
      {children}
    </AbsoluteFill>
  );
};
