<div align="center">

```
         .-~~~~-.            __
       .'  ,--.  '.         / /_____ _____ ___  ____ _
      /   (    )   \       / __/ __ `/ __ `__ \/ __ `/
     |     `--'     |     / /_/ /_/ / / / / / / /_/ /
      \            /      \__/\__,_/_/ /_/ /_/\__,_/
       '.        .'
         `-....-'          玉  the ball for your AI
```

**Your AI, on the same screen.**

A tiny floating ball for macOS that talks to the AI agents already on your Mac.<br>
Click to speak. Double-click to type. Never switch windows.

[![tama in action. Click to watch the full video.](docs/media/tama-preview.gif)](docs/media/tama-promo.mp4)

<sub>▶ Preview above. <a href="docs/media/tama-promo.mp4">Watch the full 95-second video</a> (MP4, with sound).</sub>

`macOS 14+` · `Apple silicon + Intel` · `~10 MB native` · `MIT`

</div>

---

```
 ┌─────────────────────────────────────────────────────────────┐
 │  You're watching a video, reading mail, writing code…       │
 │                                                        ( ●) │  <- tama sits here
 │                         ┌──────────────────────┐            │
 │                         │ Q: who made this?    │◀───────────│  click, speak,
 │                         │ A: Blender Studio…   │            │  answer appears
 │                         └──────────────────────┘            │  next to the ball
 └─────────────────────────────────────────────────────────────┘
```

## What it does

| | |
| - | - |
| **Click** | Talk. Wispr Flow (if installed) or Apple's on-device speech turns your voice into a request. |
| **Double-click** | A clean text box in the middle of the screen. Type `/` for commands. |
| **⌥-click** | Prompt creator: describe a task, answer a few questions, get a ready-to-paste prompt for any AI agent. |
| **⌃-click** | Ask something new while an agent is still working (a plain click just shows progress). |
| **Right-click** | Conversations, agent, profile, access mode, voice engine, ball style, size. |
| **Answers** | Appear in a bubble next to the ball. Follow up, copy, pin or stop. |

- **Brings your own agents.** Kiro and Codex today, driven directly over ACP or their headless modes. Every ACP agent is next.
- **Safe by default.** Reads run on their own. Deletes, kills, `git push` and `sudo` wait for your OK. Read-only mode blocks changes entirely.
- **Many requests at once.** Up to 3 conversations run in parallel; follow-ups queue in order.
- **Make it yours.** Orb, Rasen, Football, Sun, Earth or Bounce, in any colour and three sizes.

## How it talks to your agents

tama runs the agent command-line tools already on your Mac (`kiro-cli`, `codex`), found on your `PATH` and in the usual install folders, and uses their own sign-in. Nothing else to install, no server, no extra accounts.

## Requirements

- macOS 14 (Sonoma) or later, on Apple silicon or Intel
- At least one signed-in agent CLI: [Kiro](https://kiro.dev) (`kiro-cli`) or [Codex](https://github.com/openai/codex) (`codex`)
- Optional: [Wispr Flow](https://wisprflow.ai) for the best voice input

## Install

1. Download `tama-<version>.dmg` from [Releases](https://github.com/Mihirokte/tama/releases/latest).
2. Open it and drag **tama** to **Applications**, then open it from there.
3. This release isn't notarized by Apple yet, so macOS may block it the first time. Go to **System Settings → Privacy & Security → Open Anyway**.

## Something not working? Run the doctor

The doctor checks the install, permissions, AI agents, voice and tama's files, then offers to hand anything broken to an AI agent on your Mac to fix. The agent asks before every change.

- In tama: **right-click the ball → Doctor…**, or type `/doctor`.
- In Terminal, if tama won't even start:
  ```sh
  curl -fsSL https://raw.githubusercontent.com/Mihirokte/tama/main/scripts/doctor.sh | zsh -s -- --fix
  ```
- Or give your own AI agent the brief in [docs/AGENT_FIX_PROMPT.md](docs/AGENT_FIX_PROMPT.md). It explains how tama works, where everything lives, and how to fix and rebuild it safely.

## Build from source

```sh
swift test                     # core logic tests
scripts/build-app.sh           # build/tama.app (universal: arm64 + x86_64)
scripts/build-app.sh --dmg     # also build/tama.dmg
open build/tama.app
```

Builds with Xcode 16 or later (tested with Xcode 26.2 on an Intel Mac). `scripts/build-app.sh --dmg` also builds the release DMG; see [docs/RELEASING.md](docs/RELEASING.md).

```
 Sources/
 ├── MagicBallCore/   pure logic: approval policy, scheduler, slash commands, protocol parsers (tested)
 └── MagicBall/       the app: ball, panels, speech engines, agent drivers
 video/               the promo video, written in Remotion, with a synthesised soundtrack
 docs/                user guide, engineering notes, test plan, agent fix brief
```

## Docs

- [User guide](docs/USER_GUIDE.md)
- [Engineering notes](docs/ENGINEERING_NOTES.md): concurrency, approvals, voice, failure cases
- [Test plan](docs/TEST_PLAN.md)

Logs: `~/Library/Logs/MagicBall.log`. State: `~/Library/Application Support/MagicBall/`. (The source still uses the working name `MagicBall` for modules and the bundle id.)

## Promo video

`video/` is a Remotion project. `video/record.sh` records the footage (needs the app and Wispr Flow), `video/audio/make_audio.py` synthesises the soundtrack, and `npm run render` in `video/` renders it. The demo page plays *Big Buck Bunny* (© Blender Foundation, CC BY 3.0); download it to `video/stage/bbb.mp4` before recording.

## Credits and licence

```
  ( ●)  tama 玉  —  designed and built by Mihir Okte
```

Created by **[Mihir Okte](https://mihirokte.info)** ([@Mihirokte](https://github.com/Mihirokte)). Source code under the [MIT License](LICENSE), © 2026 Mihir Okte. Please keep the copyright notice in copies, and give forks a different name.

Third-party credits, prior art and trademarks are in [NOTICE.md](NOTICE.md).
