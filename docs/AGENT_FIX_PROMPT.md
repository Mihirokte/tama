# Fix tama with your AI agent

Copy everything below the line into your AI agent (Kiro, Claude Code, Codex, Cursor, or any agent that can run shell commands on your Mac). If you ran the doctor (`scripts/doctor.sh`), paste its report after the prompt; `doctor.sh --fix` does both for you.

---

You are helping me get **tama** working on my Mac. Read this whole brief before acting.

## What tama is

tama (玉) is an open-source macOS app (MIT, by Mihir Okte, https://github.com/Mihirokte/tama). It shows a small floating ball. Clicking it records voice, double-clicking opens a text box, and the request goes to an AI agent CLI installed on this Mac. The answer appears in a bubble next to the ball. tama doesn't need any server. It runs agent CLIs itself as child processes.

## How it works (high level)

- **App:** native Swift (AppKit + SwiftUI), a single universal binary (arm64 + x86_64), macOS 14 or later. Bundle id `dev.magicball.app`; executable `tama.app/Contents/MacOS/MagicBall` (the source still uses the working name MagicBall).
- **Agents:** found by name on these folders, in this order: `~/.local/bin`, `/usr/local/bin`, `/opt/homebrew/bin`, `~/.cargo/bin`, `/usr/bin`, `/bin`. GUI apps don't inherit the shell's PATH, so an agent installed somewhere else is invisible to tama.
  - **Kiro:** `kiro-cli acp --agent-engine=v3 --auth-method=cli` (Agent Client Protocol, JSON-RPC over stdio). Sign-in check: `kiro-cli whoami`.
  - **Codex:** `codex exec --json …`. Sign-in check: `codex login status`. Codex keeps its sign-in in `CODEX_HOME` (default `~/.codex`). GUI apps don't inherit shell variables, so tama looks for `auth.json` in `~/.codex`, then in the folder that contains the `codex` binary.
  - Other agents (Claude Code, Cursor, Gemini…) are not driven by tama yet.
- **Voice:**
  - *Wispr Flow* (`/Applications/Wispr Flow.app`): tama opens `wispr-flow://start-hands-free` and `wispr-flow://stop-hands-free`, takes the text Wispr pastes into tama's own field, or reads it from Wispr's local database `~/Library/Application Support/Wispr Flow/flow.sqlite` (table `History`, read-only).
  - *Apple on-device speech*: the fallback. It needs the Microphone and Speech Recognition permissions.
- **Voice fallback:** if Wispr Flow is chosen but not running or signed in, tama uses Apple speech and shows an amber "!" badge on the ball. That's expected, not a bug.
- **Auto-clean:** one-off questions are archived after a day, and their Kiro or Codex sessions are deleted. Pending deletions are listed under `retired` in `state.json`. A conversation that seems to be "missing" is probably under Conversations → Archived.
- **Approvals:** tama auto-allows read-only commands, blocks changes in Read-only mode, and asks the user before destructive commands in Full access mode.

## Where things are

| What | Path |
| - | - |
| App | `/Applications/tama.app` (or `~/Applications/tama.app`) |
| Log (start here) | `~/Library/Logs/MagicBall.log` |
| Settings, history | `~/Library/Application Support/MagicBall/state.json` |
| Profiles | `~/Library/Application Support/MagicBall/profiles.json` |
| Agents' working folder | `~/MagicBall` |
| Doctor report | `~/Library/Logs/tama-doctor.txt` |
| Source | https://github.com/Mihirokte/tama (`Sources/MagicBall/`, `Sources/MagicBallCore/`) |

The log prints one line per event with a timestamp, such as `discovery: kiro at … signedIn=true`, `permissions: microphone=… speech=…`, `voice: …`, `wispr: …`, `job … -> failed: <reason>`, and `approval: …`.

## Permissions tama needs

| Permission | Why | How the user grants it |
| - | - | - |
| Microphone | Apple speech engine | System Settings → Privacy & Security → Microphone → tama |
| Speech Recognition | Apple speech engine | System Settings → Privacy & Security → Speech Recognition → tama |
| Notifications | "Answer ready" or "needs your OK" alerts | System Settings → Notifications → tama |

You cannot grant these yourself. No app or script can. Open the right pane for me with `open "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone"` (or `Privacy_SpeechRecognition`) or `open "x-apple.systempreferences:com.apple.Notifications-Settings.extension"`, and tell me what to click.

## Common problems and fixes

| Symptom | Likely cause | Fix |
| - | - | - |
| "tama can't be opened" / "unidentified developer" | The download isn't notarized yet | Ask me first, then: `xattr -dr com.apple.quarantine /Applications/tama.app`. Or System Settings → Privacy & Security → Open Anyway. |
| App runs from a strange `/private/var/…/AppTranslocation/` path | It was opened from Downloads or the DMG | Move it to /Applications and open it from there |
| Agent greyed out / "not installed" | The CLI isn't in the folders listed above | Find it (`command -v kiro-cli`), then ask me before adding a symlink in `~/.local/bin` |
| Agent "needs sign-in" | Not logged in | Have me run `kiro-cli login` or `codex login` in Terminal. Logins are interactive; don't fake them. |
| Codex fails with 401 | Signed in under a different `CODEX_HOME` | Find the folder with `auth.json` (`echo $CODEX_HOME`, `ls ~/.codex`), compare `codex login status` with and without `CODEX_HOME` set, then ask me before signing in again with `codex login` |
| Voice does nothing (Apple) | Missing permissions | See the permissions table |
| "Wispr Flow didn't return any text" | Wispr not running or not signed in, or a Wispr update changed its links or database | Start Wispr Flow and check it's signed in. Otherwise switch tama to Apple speech: right-click the ball → Voice |
| Ball missing | App not running, or it's off-screen after a display change | `open /Applications/tama.app`. The ball snaps back on screen at launch. |
| Settings broken or tama won't start after an update | Corrupt `state.json` | Back it up (`cp state.json state.json.bak`), then ask me before deleting it. tama recreates it. |
| Every request fails | Agent CLI error | Read the `job … -> failed:` lines in the log. Run the same CLI by hand to see the real error. |

## Build from source (if the download won't run on this Mac)

```sh
xcode-select -p || xcode-select --install       # needs Xcode 16+ or its command-line tools
git clone https://github.com/Mihirokte/tama.git && cd tama
swift test                                       # core logic tests
scripts/build-app.sh                             # -> build/tama.app (universal)
open build/tama.app                              # or copy it to /Applications first
```

## Rules for you

1. **Diagnose first.** Read the log and the doctor report, and run read-only checks. Explain what you found in plain words before changing anything.
2. **Ask me before every change:** deleting or moving files, `xattr`, symlinks, installs (`brew`, `npm`), editing tama's files, killing processes.
3. **Never** use `sudo` unless I ask you to. Never turn off Gatekeeper or SIP (`spctl --master-disable`, `csrutil`), never edit the TCC database, and never touch other apps' data beyond reading what's listed here.
4. **Back up** any file before you edit it.
5. **Finish with a summary:** what was wrong, what you changed, and how to check it now works (for example, "click the ball and ask 'what time is it'").
6. If the cause is a bug in tama itself, don't patch the installed app; that breaks its signature. Instead, write me a GitHub issue I can file at https://github.com/Mihirokte/tama/issues, with: macOS version, Mac chip, tama version, what I did, what happened, and the relevant log lines with personal paths and names removed.
