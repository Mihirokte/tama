# tama v1.1: evals and simulations

Run on an Intel MacBook Pro, macOS 15.7.5, on 2026-11-30. Unit tests and evals: `swift test` (27 tests, all passing). The simulations used a build with recording hooks (`scripts/build-app.sh --debug-hooks`) on a clean state file; the user's state was restored afterwards.

## Classifier eval (`Tests/MagicBallCoreTests/CleanerTests.swift`)

| Set | Size | Result |
| - | - | - |
| Work prompts that must never be one-off (scripts, repo fixes, drafts, "what's using port 3773 on my Mac", "Should we use Postgres or Mongo…") | 28 | 0 misclassified as one-off |
| One-off questions (GK, history, definitions, conversions, translations) | 29 | 29 caught (100%) |
| Strong signals (follow-ups, work profile, Full access, Kiro mode, pinned, approvals, writes) | 7 | All kept |

## Live simulations

| # | Scenario | Result |
| - | - | - |
| 1 | Wispr Flow quit, user's voice set to Wispr | Badge on the ball (211 amber pixels in a screenshot); log "Wispr Flow isn't running. Using Apple speech."; next capture "voice: start via apple" |
| 2 | Wispr Flow started again | Badge cleared within one check; next capture used Wispr |
| 3 | Spoken follow-up ("And what is its population?" after "capital of Australia") | Captured with Wispr in 1.46 s; sent as a follow-up in the same conversation; answer "About 470,000…" (Canberra) |
| 4 | Cleaner: a one-off Kiro question and a Kiro work request, both aged 25 h | Question archived ("one-off question"); work kept ("refers to your work"); conversation with follow-ups kept; Kiro session folder for the question removed from `~/.kiro/sessions` |
| 5 | Follow-up to the archived question ("What language do most people speak there?") | Reopened in a fresh session with a recap; answer "Spanish" (Peru) |
| 6 | Cleaner on a Codex question aged 30 h | Archived; `codex delete --force` removed its rollout file |
| 7 | Warm spare session left over from the previous launch | Deleted by the first sweep, 23 s after relaunch |
| 8 | Ball moved to the left edge at 90% height, app restarted | Same position after the restart, saved per display |
| 9 | Corrupt `state.json` | Unreadable file kept as `state.unreadable-<time>.json` before anything was saved; the user sees a message |

## Gap reviews

Three review agents read the code in parallel: voice (Codex GPT-6.2 Sol, high effort), sessions and cleaner (Kiro, Claude Sonnet 5.5), and UI and concurrency (Codex GPT-6.1 Terra). Fixed in this version:
- Wispr readiness and routing.
- History rows scoped to tama.
- The late-permission microphone race.
- Double-click sending speech.
- On-device-only Apple speech.
- Spoken follow-ups.
- The pill showing the capture's real engine.
- Cleanup state persisted per conversation.
- Tombstones and retry.
- Only deleting ids tama created.
- `--force` for Codex.
- Unread answers never deleted.
- At most 5 deletions per sweep.
- Unsure conversations kept.
- Recap after a lost session.
- Missing follow-up targets rejected.
- Clear history retiring sessions.
- Spare-session leak.
- Corrupt-state backup.
- Approvals no longer covering each other.
- Drafts kept.
- Duplicate-check scoped per conversation.
- Toast timing.
- Toast and pill kept on screen.
- Multi-display screen choice.

**Known, not fixed yet:**
- A Wispr paste can still land in another app if focus changes in the very last moment of a capture.
- A delete that fails 5 times is dropped from retries.
- The classifier rules are English-only.

## Prompt creator (2026-12-03)

Unit tests (`PromptCraftTests`, 8): parsing questions and final prompts, the "done" cues ("it should be done by Friday" doesn't count), forcing the final prompt after 3 rounds, memory digest relevance and budget, and the must-ask rule. 35 tests pass in total.

Live runs with Kiro and the real memory files on this Mac:

| # | Scenario | Result |
| - | - | - |
| 1 | "I want to add a dark mode toggle to my portfolio site" | Scanned 45 memory files, used 5 in the brief. Round 1 at readiness 70%: three A/B questions. The first noticed from memory that a DAY/NIGHT toggle already exists in `~/projects/portfolio` and asked whether to build a new one or finish it. |
| 2 | Answered "1 B, 2 A, 3 A" | Readiness 100%. A 4,159-character prompt (goal, behaviour, verification, local only) was copied to the clipboard automatically. |
| 3 | "Write a Python script to back up my notes", then Write it now | Asked first (readiness 55%), then wrote the final prompt on request. |

The first version skipped questions entirely, because memory filled so much in. Short tasks now must get at least one round of questions.

## Click lock and voice default (2026-12-03)

- `ClickPolicy` and `DictionaryFix` unit tests: 37 tests pass in total.
- Live run: during a running Kiro task, a plain click started nothing. ⌃-click started a new capture with Apple speech, and Wispr Flow's bar didn't open.
- Wispr mode now holds focus for at most 2 s after stop. The log showed it pulling focus back about 12 s after a stop while the user switched apps.
