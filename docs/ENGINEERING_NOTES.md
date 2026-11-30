# Magic Ball: Engineering Notes (v0.2 prototype)

How the prototype handles multiple requests, focus, voice, approvals and failures. Every behaviour marked "tested" was run on this Mac (Intel, macOS 15.7.5) through the debug hooks described at the end.

## Code layout

| Path | Contents |
| - | - |
| `Sources/MagicBallCore/` | Pure logic with no AppKit and no I/O: models, `ApprovalPolicy`, `Scheduler`, `Feed`, `Dedupe`, `SlashCommands`, ACP and Codex line parsers. Covered by 17 unit tests (`swift test`). |
| `Sources/MagicBall/Agents.swift` | Agent discovery, ACP connection, Kiro sessions, Codex runs, and the job service. |
| `Sources/MagicBall/Speech.swift` | Wispr Flow desktop engine and Apple on-device engine. |
| `Sources/MagicBall/BallView.swift` | Sphere rendering, gestures, feed dots. |
| `Sources/MagicBall/UI.swift` | Answer bubble, composer, listening pill (SwiftUI). |
| `Sources/MagicBall/Menu.swift` | Right-click menu with nested submenus. |
| `Sources/MagicBall/AppController.swift` | Panels, gesture state machine, attention rules. |
| `scripts/build-app.sh` | Universal `.app`, plus `--dmg` for a DMG. |

## Multiple requests

Each request is a **job**. A job belongs to a **conversation**, which holds one agent session.

| Rule | Why | Tested |
| - | - | - |
| One job at a time per conversation; later jobs queue in order | An agent session takes one prompt at a time, and a follow-up needs the previous answer | Yes: two follow-ups sent 1 s apart answered 400, then 100, in order |
| Different conversations run in parallel, up to 3 | A slow task shouldn't block a quick question | Yes: two new questions sent 2 s apart both answered |
| Voice and a double-click from the ball start a **new** conversation; **Follow up** in the bubble continues one | Predictable: you always know where a request goes | Yes |
| The same text within 2 s is dropped | Double Enter, or a voice result arriving twice | Unit test |
| Queued jobs show "Waiting for N earlier requests" | Visible queue | — |
| A job running at quit is marked failed on the next launch | Agents can't resume a turn mid-way | — |
| Quitting with running jobs asks for confirmation | Avoid losing work | — |

### Which answer the bubble shows

The bubble shows one job. A new event never replaces what you are reading.
- A new request opens its bubble, unless the bubble is pinned, being hovered, or showing an approval.
- A finished job opens its bubble only if the bubble is closed or idle. Otherwise its dot lights up and a notification is posted.
- An approval request always opens its bubble (unless the composer is open) and posts a notification.
- Finished, unpinned bubbles close after 25 s without hover.

### Feed dots

Up to 6 dots sit above the ball. Approvals come first, then running jobs, unread answers, and read answers. Colours: orange means it needs your OK, pulsing cyan is running, green is done, red is failed, grey is stopped. An unread dot has a white ring. Clicking a dot opens that job.

## Agents

| Agent | How it runs | Follow-ups | Stop | Tested |
| - | - | - | - | - |
| Kiro | `kiro-cli acp --agent-engine=v3 --auth-method=cli`, one process per active conversation | Same ACP session; after a restart or idle close, `session/load` resumes it | `session/cancel`; the process is killed if the agent doesn't stop within 5 s | Answer, follow-up, resume after relaunch ("PINEAPPLE"), stop |
| Codex | `codex exec --json`, one process per job, with `CODEX_HOME` set to wherever Codex's `auth.json` is found | `codex exec resume <thread>` | Process terminated | Answer and follow-up ("4242") |

- **Warm start:** one Kiro process with a fresh session is kept ready, which saves about 5 s on the first request of a new conversation. Idle Kiro processes are closed after 10 minutes.
- **Discovery:** CLIs are found in `~/.local/bin`, `/usr/local/bin`, `/opt/homebrew/bin` and `~/.cargo/bin`. Sign-in is checked with `kiro-cli whoami` and `codex login status`. Agents that aren't ready are greyed out in the menu.
- **Kiro agents:** the modes Kiro reports over ACP (Default, Spec, Bug Fix, the kirocrew agents, and others) are listed under **Profile → Kiro agent** and applied with `session/set_config_option`.
- **Slash commands:** Kiro sends its commands over ACP (`available_commands_update`, 88 on this Mac). They are offered in the composer alongside Magic Ball's own commands (`/new`, `/agent`, `/read`, `/full`, `/profile`, `/help`). Agent commands are sent unchanged.

## Access modes and approvals

Kiro asks permission even for `ls`. Magic Ball answers those requests with `ApprovalPolicy`:

| | Read (`ls`, `ps`, `lsof`, `git status`, file reads) | Write (edits, `mkdir`, `git commit`) | Destructive (`rm`, `kill`, `sudo`, `git push/reset`, `find -delete`) | Unclear (`curl … \| sh`, `$( )`, unknown binaries) |
| - | - | - | - | - |
| **Read only** | Allow | Block | Block | Ask |
| **Full access** | Allow | Allow | Ask | Ask |

The command is parsed segment by segment (`;`, `&&`, `\|`), with quotes respected and `2>&1` handled. The riskiest segment decides, so `ls && rm x` counts as destructive.

Tested:
- Read only: the agent was asked to delete a file, the request was blocked, and the file stayed.
- Full access: the same request showed an approval card, Deny was chosen, and the file stayed.
- `sw_vers` and `ls` were allowed with no prompt.

Codex runs in its own sandbox (`read-only` or `workspace-write`). Its non-interactive mode cannot ask for approval, so destructive Codex actions outside the workspace are refused by Codex itself.

## Voice

### Gestures

| Phase | Click | Double-click |
| - | - | - |
| Idle | Start voice after 0.3 s, so a double-click can cancel it | Open the composer |
| Listening | Stop and send | Cancel voice, open the composer |
| Transcribing | "Still transcribing…" toast | Open the composer |

While listening, only a small pill next to the ball shows status. No window opens.

### Wispr Flow (fixed in v0.2)

The spike failed for two reasons, both found in the logs:
1. Opening the `wispr-flow://` link brought Wispr Flow to the front, so Wispr pasted into Wispr itself. The fix opens links with `activates = false`.
2. Magic Ball is a menu-less accessory app, so ⌘V never reached its text field. The fix adds a hidden Edit menu. Without it, paste also fails in the composer.

The flow now:
1. Magic Ball becomes frontmost with an invisible text field focused.
2. It sends `start-hands-free`.
3. On the second click it sends `stop-hands-free`.
4. It takes the pasted text, or the newest row in Wispr's History table if the paste is missing.
5. It keeps focus until the paste has landed, at most 1.5 s, so the text can't leak into your app.
6. It gives focus back to the previous app.

If Wispr isn't running, Magic Ball launches it and waits 4 s first.

Tested with speech played through the speakers: the text pasted 1.26 s after stop, and Kiro answered 6 s later. History also records `app=dev.magicball.app`, which confirms Wispr targeted Magic Ball.

### Apple on-device

`SFSpeechRecognizer` with `requiresOnDeviceRecognition`. The pill shows live partial text. Recording stops after 1.6 s of silence once speech has been heard, or after 8 s if nothing is said (this can be turned off in the menu).

## Auto-clean (v1.1)

- **Classifier:** `ConversationClassifier` in `MagicBallCore/Cleaner.swift` is a deterministic rule set; it doesn't call a model.
  - It keeps a conversation if it's pinned, uses a non-Quick profile, Full access or a Kiro mode, the agent took actions, it has follow-ups, it's a slash command, mentions work words (files, code, my/our…), or opens with a work verb.
  - It marks a conversation one-off only when the first message opens like a lookup ("what", "who", "define"…), it's at most 30 words, and the answer is at most 1,500 characters.
  - Everything else is unsure, and unsure is never auto-deleted.
- **Planner:** `CleanupPlanner` picks conversations idle at least 24 h. It skips active, open (bubble, composer or voice follow-up) and unread ones, and takes the oldest first, at most 5 per sweep. A clock that has gone backwards counts as fresh.
- **Deletion:**
  - Sessions to delete are written as tombstones (`retired` in state.json) before anything is deleted, and a tombstone is removed only once the delete succeeds. Each gets at most 5 tries, so a quit or crash mid-clean is retried at the next launch.
  - Kiro is deleted with ACP `session/delete` over a short-lived connection; this removes `~/.kiro/sessions/<hash>/<sid>/`. Codex is deleted with `codex delete --force <uuid>`, which needs `--force` when there's no terminal.
  - Only session ids tama stored are ever deleted.
  - The unused warm spare is also tombstoned, so it doesn't leak across launches.
- **Sweeps** run 20 s after launch, then every 30 min.
- **Follow-up to an archived conversation** un-archives it and starts a fresh session with a recap of up to 3 earlier exchanges. The profile instructions and read-only preamble are sent again. The same happens when Kiro `session/load` fails.

## Voice routing (v1.1)

- `VoiceRouter` picks Wispr only when `WisprEngine.state()` is `.ready`: installed, running (by bundle id), and signed in (`session.json` has a session entry; no token is read). Otherwise it picks Apple and sets `voiceWarning`, which shows as the badge on the ball.
- The badge is re-checked every 3 s while idle. Two empty Wispr captures in a row also switch to Apple.
- Only Wispr History rows whose `app` is tama's bundle id are accepted, so dictation into other apps can't become a prompt.
- Apple speech requires on-device recognition (audio never leaves the Mac) and surfaces recognition errors. A capture token stops a permission prompt that's answered late from starting the mic.
- Gestures wait the full system double-click interval before starting or stopping, so a double-click cancels instead of sending.
- Spoken follow-ups carry `voiceFollowUp` through to `submit`.

## Other failure cases

| Case | Behaviour |
| - | - |
| Agent not installed or not signed in | Greyed out in the menu; a request shows a toast and a red flash |
| Agent process crashes | The running job fails with "Kiro stopped unexpectedly"; the next job restarts the process and resumes the session |
| Agent ignores Stop | Killed after 5 s |
| Wispr returns nothing | "Didn't catch that"; after 12 s, a "Wispr Flow didn't return any text" toast |
| Display changes, or the ball is dragged off screen | The ball snaps back to the nearest edge |
| Menu or answer while in a full-screen app | Panels use `canJoinAllSpaces` and `fullScreenAuxiliary` |
| Saved settings from an older version | Missing keys fall back to defaults instead of resetting state |

## Not done yet

- Claude Code and Cursor drivers. Both are listed as "coming next" in the menu.
- A Codex approval flow (needs `codex app-server`).
- Projects or working-folder picker. Everything runs in `~/MagicBall` for now.
- Global shortcut, launch at login, Sparkle updates, signing and notarization.

## Debug hooks

Start with `open --env MAGICBALL_DEBUG=1 build/MagicBall.app`, then run `build/mbctl <action>`. Actions:
- `click`, `doubleclick`
- `submit:<text>`, `followup:<text>`
- `agent:kiro|codex`, `access:readOnly|full`, `voice:wispr|apple`, `profile:<id>`
- `approve`, `deny`, `cancel`
- `type:<text>`, `escape`
- `dump`

The hooks are off in a normal launch.
