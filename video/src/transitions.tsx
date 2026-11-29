import React from "react";
import { AbsoluteFill, Easing, interpolate } from "remotion";
import { linearTiming, TransitionPresentation, TransitionPresentationComponentProps } from "@remotion/transitions";
import { TransitionKind } from "./timeline";

type P = { kind: TransitionKind };

/**
 * One presentation, three looks:
 * - push: the outgoing shot zooms past the camera and blurs while the next
 *   settles in from slightly behind (a "push-through", used between sections);
 * - dissolve: soft cross-dissolve with a gentle settle;
 * - match: plain cross-dissolve, for cuts where the camera keeps moving.
 */
const Present: React.FC<TransitionPresentationComponentProps<P>> = ({ children, presentationDirection, presentationProgress: p, passedProps }) => {
  const { kind } = passedProps;
  const entering = presentationDirection === "entering";
  let opacity = 1, scale = 1, blur = 0, bright = 1;
  if (kind === "push") {
    if (entering) {
      opacity = interpolate(p, [0.08, 0.92], [0, 1], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.inOut(Easing.sin) });
      scale = interpolate(p, [0, 1], [0.9, 1]);
      blur = interpolate(p, [0, 0.7], [14, 0], { extrapolateRight: "clamp" });
    } else {
      opacity = interpolate(p, [0.1, 0.95], [1, 0], { extrapolateLeft: "clamp", extrapolateRight: "clamp", easing: Easing.inOut(Easing.sin) });
      scale = interpolate(p, [0, 1], [1, 1.16]);
      blur = interpolate(p, [0, 1], [0, 18]);
      bright = interpolate(p, [0, 1], [1, 1.1]);
    }
  } else if (kind === "dissolve") {
    if (entering) {
      opacity = p;
      scale = interpolate(p, [0, 1], [1.035, 1]);
      blur = interpolate(p, [0, 1], [6, 0]);
    } else {
      opacity = 1;
      blur = interpolate(p, [0, 1], [0, 4]);
    }
  } else {
    opacity = entering ? p : 1;
  }
  return (
    <AbsoluteFill style={{ opacity, transform: `scale(${scale})`, filter: `blur(${blur.toFixed(2)}px) brightness(${bright.toFixed(3)})` }}>
      {children}
    </AbsoluteFill>
  );
};

export const presentation = (kind: TransitionKind): TransitionPresentation<P> => ({ component: Present, props: { kind } });

export const timing = (dur: number) => linearTiming({ durationInFrames: dur, easing: Easing.bezier(0.65, 0, 0.35, 1) });
