# Notes for AI agents working on tama

- **Fixing tama on someone's Mac?** Read [docs/AGENT_FIX_PROMPT.md](docs/AGENT_FIX_PROMPT.md) first, and run `zsh scripts/doctor.sh`.
- **Changing the code:**
  - Pure logic lives in `Sources/MagicBallCore` (no AppKit, no I/O) and has tests: `swift test`.
  - The app shell is `Sources/MagicBall`.
  - Build with `scripts/build-app.sh`; add `--debug-hooks` only for the scripted recordings in `video/`, and never ship that build.
- **Conventions:**
  - Keep logic pure and testable.
  - New approval rules go in `ApprovalPolicy`, with a test for each class.
  - Settings must decode with defaults for missing keys (see `Settings.init(from:)`).
- **Safety:** tama runs agents with the user's rights. Anything destructive must go through the approval flow; don't add ways to skip it.
