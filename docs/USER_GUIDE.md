# Magic Ball User Guide

Draft documentation for v1. It describes the planned behaviour in [PRODUCT_SPEC.md](./PRODUCT_SPEC.md), so details may change before release.

## What Magic Ball is

Magic Ball is a small ball that floats on top of your screen. Click it and speak, or double-click it and type, and your request goes to an AI agent on your Mac, such as Kiro, Claude Code, or Codex. You never have to switch windows.

tama runs the agent command-line tools already on your Mac, using their own sign-in.

## Requirements

- macOS 14 (Sonoma) or later, on Apple silicon or Intel.
- At least one signed-in agent CLI: Kiro (`kiro-cli`), Codex (`codex`), Claude Code (`claude`), or Cursor Agent (`cursor-agent`).
- Optional: Wispr Flow, for better speech-to-text.

## Install

1. Open `MagicBall.dmg` and drag **Magic Ball** to **Applications**.
2. Open Magic Ball. The ball appears at the right edge of the screen.
3. On first use, macOS asks for Microphone and Speech Recognition access. Allow both to use voice.
4. Optional: open **Settings → Permissions** and grant Accessibility. This lets the agent know which app you are using when you ask.

## Using the ball

| To do this | Do this |
| - | - |
| Ask by voice | Click the ball, speak, then click again. With Apple speech, a pause also sends. |
| Type a request | Double-click the ball. A box opens in the middle of the screen. Press Return to send, Shift+Return for a new line. |
| Use a command | Type `/` in the box. Use the arrow keys and Tab or Return to pick one. |
| Open the menu | Right-click the ball (or Control-click). |
| See the latest activity | Look at the dots above the ball. Click a dot to open it. |
| Cancel | Press Esc in the box. Double-click while listening to cancel the voice capture. |
| Move the ball | Drag it. It snaps to the nearest screen edge. |

While you speak, only a small "Listening" label appears next to the ball. With Wispr Flow, Wispr's own indicator also shows. Your current app gets focus back as soon as the text has arrived.

### What the ball's colour means

| Colour | Meaning |
| - | - |
| Violet, slow swirl | Idle |
| Pink-red, swelling with your voice | Listening |
| Amber, pulsing | Turning speech into text, or waiting for your OK |
| Blue, fast swirl | An agent is working |
| Green flash | An answer arrived |
| Red flash | Something went wrong (a short message appears under the ball) |

### The dots

| Dot | Meaning |
| - | - |
| Orange | Needs your OK |
| Pulsing cyan | Working |
| Green with a white ring | New answer |
| Faded green | Answer you've seen |
| Red | Failed |

## Appearance

**Right-click → Appearance** has:
- **Ball:** Magic orb, Rasen, Football, Sun, Earth, or Bounce ball.
- **Size:** Small, Medium (default) or Large.
- **Orb colour:** 10 presets or **Custom…** (choosing a colour switches to the Magic orb).
- **Bounce when idle:** the ball hops in place, like the Bounce game.

Every style shows status the same way: the glow and rim change colour while listening, working or waiting for your OK.

Popups (the answer bubble, text box and labels) close when you click anywhere else. A pinned bubble stays open.

## Prompt creator

Turn tama into a prompt writer for AI agents: **⌥-click the ball** (a small ✎ badge appears), or Right-click → **Prompt creator**, or type `/prompt`. `/prompt <task>` starts one without switching modes.

1. Say or type the task, for example "add a dark mode toggle to my portfolio site".
2. tama reads your agent memory files and asks up to 3 short questions per round, often as A/B options, with a **Ready %** bar. Answer by typing (**Answer**) or speaking (**Say it**), e.g. "1 B, 2 A".
3. When it's at least 85% ready, after 3 rounds, or when you say "done" or click **Write it now**, it writes the final prompt. The prompt is copied to your clipboard automatically. **Copy prompt** copies it again; **Change something** refines it.

The prompt creator never does the task itself. It runs read-only and only reads files.

Memory it reads (Right-click → Prompt creator → Use my agent memory files):
- Kiro: `~/.kiro/steering`, `~/.kiro/memory`, `~/.kiro/crew/workspace/memory` and `/knowledge`
- Claude Code: `~/.claude/CLAUDE.md`, `~/.claude/rules`, `~/.claude/projects/*/memory`
- Codex: `~/.codex/AGENTS.md`, `~/.codex/memories`
- Gemini: `~/.gemini/GEMINI.md`
- Cursor: `~/.cursor/rules`

Add other folders or files, one per line, with **Add memory folders…**. tama puts the most relevant passages in its first message and lists the other files so the agent can read them if needed.

Finished prompt sessions count as quick conversations: auto-clean archives them a day later. Unfinished ones are kept.

## Following up by voice

- In an answer bubble, click the **mic** next to Follow up and speak.
- In the follow-up box, click the mic, or click the ball.
- Or right-click → Conversations → a conversation → **Continue by voice**.

The listening label says "Follow-up" while you speak, and the answer continues the same conversation.

## While tama is working

While an agent is working, a plain click on the ball doesn't start anything new. It shows what's in progress, so a stray click can't mix up answers. To ask something new anyway, **⌃-click** (talk) or **⌃-double-click** (type). Right-click still opens the menu.

## Voice: Wispr Flow or Apple

By default tama uses **Apple on-device speech**, its own recorder. It never starts Wispr Flow's dictation bar, so it can't get mixed up with your own fn-key Wispr dictation. It still uses your Wispr Flow dictionary: your custom words help recognition, and your replacements are applied to what you said. It stops by itself after a short pause, so you don't have to click again.

You can still choose **Wispr Flow** in Right-click → Voice. That mode drives Wispr's own dictation bar.

If you chose Wispr Flow but it isn't running or signed in, tama uses Apple's on-device speech instead and shows a small **amber "!" badge** on the ball. Hover over the ball, or open Right-click → Voice, to see why. The badge goes away by itself a few seconds after Wispr Flow is running again. If Wispr returns nothing twice in a row, tama also switches to Apple speech until a Wispr capture works.

## Moving the ball

Drag the ball anywhere: it snaps to the nearest side edge of that screen. You can also pick **Right-click → Appearance → Position** (left or right edge; top, middle or bottom). The position is remembered per display, so it comes back to the same place after a restart or after you unplug and replug a monitor.

## Auto-clean

One-off questions, like "What's the capital of Peru?", are archived a day after you last used them. Their conversation is also deleted from the agent (Kiro or Codex), so it doesn't pile up on your Mac.

tama keeps a conversation if any of these is true:
- It has follow-ups.
- It used Full access, a work profile, or a Kiro agent or workflow.
- The agent changed something.
- It mentions files, projects or code.
- You haven't read the answer yet.
- You chose **Keep**.

Archived conversations stay under **Conversations → Archived** for 30 days. Continuing one starts a fresh agent session with a short recap. Turn this off with **Conversations → Auto-clean quick questions**, or run it now with **Clean up now**.

## Sending several requests

- Each voice request, and each request typed from a double-click, starts a **new conversation**. New conversations run side by side, up to 3 at a time.
- **Follow up** in the answer bubble continues that conversation with the same agent and context. Follow-ups wait their turn: the second one runs after the first finishes.
- A new answer never replaces the bubble you're reading. Its dot lights up, and you get a notification.

## Access

Choose in **Right-click → Access**, or type `/read` or `/full`.

| Mode | Runs by itself | Asks you first | Blocked |
| - | - | - | - |
| Read only | Looking at files, `ls`, `ps`, `git status`, and other reads | Commands it can't classify | Edits, deletes, installs |
| Full access | Reads and edits | Deletes, killing processes, `sudo`, `git push`, installs | — |

When Magic Ball asks, the answer bubble shows the exact command with **Deny**, **Allow once** and **Always allow**.

## Profiles

A profile sets the agent, the access mode, and instructions for new conversations. The built-in profiles are **Quick answer** (Kiro, read only, short answers) and **Engineer** (Kiro, full access, step-by-step work). For Kiro you can also pick one of Kiro's own agents under **Profile → Kiro agent**. To add or change profiles, choose **Profile → Edit profiles…**, edit the JSON file, then choose **Reload profiles**.

## Choosing an agent

Right-click the ball and choose **Agent**: Kiro or Codex. Agents that aren't installed or signed in are greyed out. Requests run in a scratch folder, `~/MagicBall`. A project picker comes later.

## The answer bubble

- **Copy** copies the answer.
- **Follow up** asks a follow-up in the same conversation.
- **Stop** ends a running request.
- **Pin** keeps the bubble open. Unpinned bubbles close after 20 seconds without hover.

## Voice engines

Choose the engine in **Settings → Voice**.

| Engine | When to use it |
| - | - |
| Wispr Flow | Best accuracy and clean-up. Needs the Wispr Flow desktop app installed and signed in. Magic Ball starts and stops Wispr for you, and Wispr's own indicator shows while it listens. Your screen focus moves to Magic Ball for a moment while Wispr types the text. |
| Apple (on-device) | Uses the Mac's built-in Siri speech models. Works offline, private, no setup. Less clean-up of filler words. |

If Wispr Flow does not return text within a few seconds, Magic Ball switches to Apple speech for that request and tells you.

## Settings

| Section | Options |
| - | - |
| General | Launch at login, shortcut, ball size, auto-dim, hide during full-screen video |
| Agents | Default agent and model, default mode, confirm before starting tasks |
| Voice | Engine, click-to-talk or hold-to-talk, silence timeout, language |
| Agents list | Sign-in status per agent, refresh |
| Approvals | Commands you chose to always allow; clear them |
| Permissions | Microphone, Speech Recognition, Accessibility, Notifications |

## Privacy

- Magic Ball keeps a local history of requests and answers on your Mac. You can limit or clear it in Settings.
- Your requests go to the agent you chose and are handled under that agent's terms.
- With Apple on-device speech, audio stays on your Mac. With Wispr Flow, audio is handled under Wispr's privacy policy.
- Tokens are stored in the macOS Keychain.

## Troubleshooting

| Problem | Fix |
| - | - |
| Agent shows "needs sign-in" | Run the command shown next to it (for example `claude` or `cursor-agent login`) in Terminal once. |
| The agent is missing from the list | Install its CLI, then choose **Refresh agents**. |
| Voice does nothing | Check **Settings → Permissions**. If you use Wispr Flow, make sure it is running and signed in. |
| Wispr Flow listens but no text arrives | Update Wispr Flow, or switch to Apple speech. Wispr's start and stop links are not an official API and can change. |
| The ball covers something | Drag it to another edge, or press the shortcut to hide it. |
