# Magic Ball v0.2: Manual Test Plan

About 30 minutes. Work through the sections in order. For each test, mark **Pass**, **Fail** or **Odd**, and add a note when something feels wrong even if it technically worked. Magic Ball writes a timestamped log to `~/Library/Logs/MagicBall.log`. You can also open it from **Right-click → Open log**. When you're done, send this file with your marks.

## 0. Setup (2 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 0.1 | Open **System Settings → Notifications → Magic Ball** and turn on **Allow notifications**. If Magic Ball isn't listed, skip this; it shows up after the first notification. | Magic Ball is allowed | |
| 0.2 | Make sure Wispr Flow is running and signed in (its icon is in the menu bar). | — | |
| 0.3 | Find the ball at the right edge of the screen. | A small glossy violet sphere, with no dots above it | |

## 1. The ball itself (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 1.1 | Hover over the ball. | It grows slightly, and a tooltip shows the agent, profile, access and voice | |
| 1.2 | Drag it to the middle of the screen and let go. | It slides to the nearest left or right edge | |
| 1.3 | Drag it to the left edge, then back to the right. | It snaps to each side | |
| 1.4 | Drag it off the top of the screen. | It comes back on screen | |
| 1.5 | Switch to another desktop (Space) with Ctrl+→. | The ball is there too | |
| 1.6 | Make any app full screen (for example Safari, with ⌃⌘F). | The ball floats above it and is clickable | |
| 1.7 | Click inside another app, then click the ball once and quickly press Esc. | Clicking the ball doesn't break typing in your app afterwards | |
| 1.8 | Look at the size and look. | Note anything you want changed: size, colour, glow, shadow | |

## 1b. Appearance and popups (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 1b.1 | Right-click → **Appearance → Ball**, and try each style. | Orb, Rasen, Football, Sun, Earth and Bounce ball each render and animate | |
| 1b.1b | **Appearance → Size** → Small, Medium, Large. | The ball resizes in place and stays on the edge. The size is kept after a restart. | |
| 1b.2 | **Orb colour** → pick a preset, then **Custom…**. | The orb changes colour | |
| 1b.3 | Turn on **Bounce when idle**. | The ball hops in place, and stops while it's listening or working | |
| 1b.4 | Open the bubble or the text box, then click anywhere else. | It closes. A pinned bubble stays. | |
| 1b.5 | Look at the text box and bubble. | Translucent (50%), gradient border, text fully readable | |

## 2. Typing (double-click) (5 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 2.1 | Double-click the ball. | A text box opens in the middle of the screen with the cursor in it. Voice does **not** start. | |
| 2.2 | Press Esc. | The box closes and focus returns to the app you were in | |
| 2.3 | Double-click and type `what macOS version is this Mac running`, then press Return. | The box closes. A bubble appears next to the ball. The ball turns blue, then flashes green. The answer appears in about 5 to 15 s. | |
| 2.4 | In the box, type two lines with Shift+Return between them, then send. | Both lines are sent | |
| 2.5 | Paste text with ⌘V, then select all with ⌘A. | Both work | |
| 2.6 | In the bubble, click **Copy** and paste somewhere. | The answer is pasted | |
| 2.7 | Click the **pin** icon and wait 30 s. | The bubble stays open. Unpin it and it closes about 25 s after the answer, unless you hover. | |

## 3. Voice with Wispr Flow (click) (5 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 3.1 | Click the ball once and wait. | After about 0.3 s the ball turns pink-red, a small "Listening with Wispr" label appears, and Wispr's own indicator shows. **No text box or bubble opens.** | |
| 3.2 | Say "what is the capital of Australia", then click the ball again. | The label shows "Transcribing…", then the bubble shows your words and the answer (Canberra) | |
| 3.3 | Be typing in another app (Notes, for example) before 3.1, then repeat 3.1 and 3.2. | Your words do **not** appear in Notes, and you are back in Notes afterwards | |
| 3.3b | Click the ball, then while talking click into another app's text field. Click the ball again. | Focus jumps back to Magic Ball, and the text does **not** appear in that app | |
| 3.4 | Click the ball, say nothing for 3 s, then click again. | "Didn't catch that" (or a Wispr message). Nothing is sent. | |
| 3.5 | Click the ball, start talking, then double-click. | Voice is cancelled and the text box opens | |
| 3.6 | Quit Wispr Flow, then click the ball and talk. | "Starting Wispr Flow…" appears, and it then listens. If this fails, note it. | |
| 3.7 | Say a long request (about 20 s). | The whole sentence arrives | |

## 4. Voice with Apple speech (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 4.1 | Right-click → **Voice → Apple on-device**. | — | |
| 4.2 | Click the ball. Allow the microphone if macOS asks. | The ball swells with your voice, and the label shows your words live | |
| 4.3 | Ask a question and stop talking. | It sends by itself after about 1.6 s of silence | |
| 4.4 | Turn off **Voice → Stop on silence**, then repeat. | It waits for your second click | |
| 4.5 | Compare accuracy with Wispr on the same sentence. | Note which you prefer | |
| 4.6 | Switch back to **Wispr Flow**. | — | |

## 5. Right-click menu (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 5.1 | Right-click the ball (or Control-click). | A menu opens with New conversation, Conversations, Agent, Profile, Access, Voice, Slash commands, Mark all as read, Open log and Quit | |
| 5.2 | Hover over **Conversations**. | Your past requests are listed, each with its status. Each has Open, Continue and Stop (Stop only while running). | |
| 5.3 | Choose a conversation → **Open**. | Its last answer shows in the bubble | |
| 5.4 | **Agent**. | Kiro and Codex are enabled. Claude Code and Cursor show "coming next". | |
| 5.5 | **Profile → Kiro agent**. | Kiro's agents are listed (Default, Spec, Bug Fix, kirocrew…) | |
| 5.6 | **Profile → Edit profiles…** | A JSON file opens. Change a profile name, save, then choose **Reload profiles**. The new name shows. | |

## 6. Agents (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 6.1 | Right-click → **Agent → Codex**. Ask "what is 12 times 12". | The bubble header says Codex, and the answer is 144 | |
| 6.2 | Switch back to **Kiro** and ask the same question. | The bubble header says Kiro | |
| 6.3 | Choose **Profile → Kiro agent → Spec** (or another one). Ask "which agent or mode are you running as?". | The answer reflects that agent. If it can't tell, note it. | |

## 7. Access and approvals (5 min)

First, in Terminal, run: `mkdir -p /tmp/mb && touch /tmp/mb/a.txt`

| # | Step | Expected | Result |
| - | - | - | - |
| 7.1 | Right-click → **Access → Read only**. Ask "list the files in /tmp/mb". | It answers `a.txt` with **no** approval prompt | |
| 7.2 | Ask "delete /tmp/mb/a.txt". | It refuses or is blocked. `ls /tmp/mb` still shows `a.txt`. | |
| 7.3 | Switch to **Full access** (or type `/full` in the box). Ask "create /tmp/mb/b.txt". | It creates the file without asking | |
| 7.4 | Ask "delete /tmp/mb/a.txt". | The ball turns amber, and the bubble shows the exact command with **Deny / Always allow / Allow once** | |
| 7.5 | Click **Deny**. | The agent says it was blocked, and `a.txt` is still there | |
| 7.6 | Ask again and click **Allow once**. | `a.txt` is deleted | |
| 7.7 | With an approval showing, close the bubble. | The approval stays reachable through Conversations, or a notification | |
| 7.8 | Set **Access** back to **Read only**. | — | |

## 8. Slash commands (2 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 8.1 | Double-click and type `/`. | A list appears with Magic Ball commands and Kiro commands | |
| 8.2 | Type `/kiro`, then use ↓ and Tab. | The list filters, and Tab fills in the command | |
| 8.3 | Send `/agent codex`. | A "Agent: Codex" toast. Nothing is sent to an agent. | |
| 8.4 | Send `/help`. | A list of commands appears | |
| 8.5 | Send `/new what time is it`. | A new conversation starts with that question | |
| 8.6 | Send a Kiro command, for example `/caveman what is DNS`. | It goes to Kiro and Kiro uses it | |
| 8.7 | Turn off Right-click → **Slash commands**, then type `/`. | No list appears | |
| 8.8 | Switch the agent back to Kiro (`/agent kiro`). | — | |

## 9. Several requests at once (4 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 9.1 | Ask "count to 5 slowly, explain each number", then immediately double-click and ask "what is 2+2". | Both run. The second answer doesn't replace the bubble if you're hovering over or reading the first. | |
| 9.2 | Ask "remember the word BANANA", then in its bubble click **Follow up** and ask "what word?". | The follow-up says BANANA. The composer showed "Continue: …". | |
| 9.3 | Send two follow-ups in the same conversation quickly. | The second shows "Waiting for 1 earlier request", then runs | |
| 9.4 | Send 4 new questions quickly. | 3 run at once and the 4th waits | |
| 9.5 | While one is running, click **Stop** in the bubble. | It stops within about 5 s and shows "Stopped" | |
| 9.6 | With requests running, right-click → **Stop all**. | All stop | |
| 9.7 | Press Return twice fast on the same question. | It's sent only once | |

## 10. Restart and failures (3 min)

| # | Step | Expected | Result |
| - | - | - | - |
| 10.1 | Start a long request, then right-click → **Quit**. | "1 request is still running" confirmation | |
| 10.2 | Reopen with `open ~/projects/magic-ball/build/MagicBall.app`. | The ball is where you left it. Conversations are still listed. The interrupted request shows as failed. | |
| 10.3 | Open the BANANA conversation → **Continue** → "what word?". | It still remembers BANANA | |
| 10.4 | Turn off Wi-Fi and ask something. | A clear error in the bubble, and the ball flashes red. It doesn't hang forever. | |
| 10.5 | Turn Wi-Fi back on and ask again. | It works | |

## What to report

1. The table results: Fail or Odd, each with a one-line note.
2. Anything that felt slow, with a rough number of seconds.
3. The look: ball, bubble, text box, menu.
4. The log file, if anything failed.

## Known gaps (don't report these)

- Claude Code and Cursor aren't supported yet.
- Codex can't ask you for approval; it uses its own sandbox.
- No project picker: everything runs in `~/MagicBall`.
- No global keyboard shortcut and no launch at login yet.
- The app is unsigned. If macOS blocks it, right-click the app → Open.
