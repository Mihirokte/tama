#!/bin/zsh
# tama doctor: checks that tama is installed and set up correctly, then
# (optionally) hands the findings to an AI agent on this Mac to fix them.
#
#   zsh scripts/doctor.sh              # run the checks
#   zsh scripts/doctor.sh --fix        # run the checks, then fix with an agent
#   zsh scripts/doctor.sh --fix codex  # pick the agent: kiro | claude | codex | cursor
#
# Without cloning:
#   curl -fsSL https://raw.githubusercontent.com/Mihirokte/tama/main/scripts/doctor.sh | zsh -s -- --fix
#
# The checks are read-only. Nothing is changed unless you approve it in the
# agent session that --fix starts.
emulate -L zsh
setopt no_unset pipe_fail

REPO_RAW="https://raw.githubusercontent.com/Mihirokte/tama/main"
REPORT="$HOME/Library/Logs/tama-doctor.txt"
LOG="$HOME/Library/Logs/MagicBall.log"
STATE_DIR="$HOME/Library/Application Support/MagicBall"
SEARCH=("$HOME/.local/bin" /usr/local/bin /opt/homebrew/bin "$HOME/.cargo/bin" /usr/bin /bin)
FIX=0; AGENT_CHOICE=""; INTERACTIVE=0
for a in "$@"; do
  case $a in
    --fix) FIX=1 ;;
    --interactive) INTERACTIVE=1 ;;
    kiro|claude|codex|cursor) AGENT_CHOICE=$a ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
  esac
done

fails=0; warns=0
out=()
line() { out+=("$1"); print -r -- "$1"; }
ok()   { line "  [ ok ] $1"; }
warn() { line "  [warn] $1"; warns=$((warns+1)); }
fail() { line "  [FAIL] $1"; fails=$((fails+1)); }
section() { line ""; line "$1"; }
find_bin() { for d in $SEARCH; do [[ -x "$d/$1" ]] && { print -r -- "$d/$1"; return 0; }; done; return 1; }
quiet() { "$@" >/dev/null 2>&1; }

line "tama doctor · $(date '+%Y-%m-%d %H:%M:%S')"

section "System"
osv=$(sw_vers -productVersion); arch=$(uname -m)
if [[ ${osv%%.*} -ge 14 ]]; then ok "macOS $osv on $arch"; else fail "macOS $osv: tama needs macOS 14 or later"; fi

section "Install"
APP=""
for p in /Applications/tama.app "$HOME/Applications/tama.app"; do [[ -d $p ]] && APP=$p && break; done
if [[ -z $APP ]]; then
  fail "tama.app not found in /Applications or ~/Applications"
else
  ver=$(defaults read "$APP/Contents/Info.plist" CFBundleShortVersionString 2>/dev/null || echo "?")
  ok "Found $APP (version $ver)"
  archs=$(lipo -archs "$APP/Contents/MacOS/MagicBall" 2>/dev/null || echo "?")
  [[ $archs == *$arch* ]] && ok "Built for this Mac ($archs)" || fail "Binary is for '$archs', this Mac is $arch"
  quiet codesign --verify --deep "$APP" && ok "Code signature is intact" || fail "Code signature is broken. Re-download tama or rebuild it."
  if xattr -p com.apple.quarantine "$APP" >/dev/null 2>&1; then
    warn "Quarantine flag is set. If macOS blocks tama: System Settings → Privacy & Security → Open Anyway, or xattr -dr com.apple.quarantine \"$APP\""
  else
    ok "No quarantine flag"
  fi
fi
if pgrep -x MagicBall >/dev/null; then
  running=$(ps -o comm= -p "$(pgrep -x MagicBall | head -1)")
  if [[ $running == *AppTranslocation* ]]; then warn "tama is running from a temporary copy (App Translocation). Move it to /Applications and open it from there."
  else ok "tama is running"; fi
else
  warn "tama is not running (open it: open -a tama)"
fi

section "Permissions (from tama's last launch)"
if [[ -f $LOG ]]; then
  perm=$(grep "permissions:" "$LOG" | tail -1)
  if [[ -n ${perm:-} ]]; then
    for k in microphone speech notifications; do
      v=$(print -r -- "$perm" | sed -nE "s/.*$k=([a-zA-Z]+).*/\1/p")
      case $v in
        granted) ok "$k: granted" ;;
        notDetermined) warn "$k: not asked yet (tama asks the first time it's needed)" ;;
        "") warn "$k: unknown" ;;
        *) warn "$k: $v. Open System Settings → Privacy & Security (Notifications: System Settings → Notifications)." ;;
      esac
    done
  else
    warn "No permission line in the log yet. Open tama once, then run the doctor again."
  fi
else
  warn "No log at $LOG yet. Open tama once."
fi

section "AI agents"
supported=0
if k=$(find_bin kiro-cli); then
  if quiet "$k" whoami; then ok "Kiro: $k, signed in (supported)"; supported=1
  else fail "Kiro: $k, NOT signed in. Run: kiro-cli login"; fi
else line "  [ -- ] Kiro: not installed"; fi
if c=$(find_bin codex); then
  ch=""
  # Codex keeps its sign-in in $CODEX_HOME (default ~/.codex); tama also looks next to the binary.
  [[ ! -f "$HOME/.codex/auth.json" && -f "${c:h}/auth.json" ]] && ch=${c:h}
  if [[ -n $ch ]] && CODEX_HOME=$ch quiet "$c" login status; then ok "Codex: $c, signed in (sign-in in ${ch//$HOME/~}) (supported)"; supported=1
  elif quiet "$c" login status; then ok "Codex: $c, signed in (supported)"; supported=1
  else fail "Codex: $c, NOT signed in. Run: codex login"; fi
else line "  [ -- ] Codex: not installed"; fi
for pair in "claude:Claude Code" "cursor-agent:Cursor" "gemini:Gemini CLI" "opencode:OpenCode" "goose:goose"; do
  b=${pair%%:*}; n=${pair#*:}
  if p=$(find_bin $b); then line "  [info] $n: found at $p (tama doesn't drive it yet; it can still run the --fix session)"; fi
done
for b in kiro-cli codex; do
  if ! find_bin $b >/dev/null && command -v $b >/dev/null 2>&1; then
    warn "$b is on your shell PATH at $(command -v $b) but not in a folder tama searches. Symlink it into ~/.local/bin."
  fi
done
(( supported )) || fail "No supported, signed-in agent. Install and sign in to Kiro (kiro-cli) or Codex (codex)."

section "Voice"
if [[ -d "/Applications/Wispr Flow.app" ]]; then
  pgrep -x "Wispr Flow" >/dev/null && ok "Wispr Flow is installed and running" || warn "Wispr Flow is installed but not running (tama starts it when needed)"
  db="$HOME/Library/Application Support/Wispr Flow/flow.sqlite"
  if [[ -f $db ]] && quiet /usr/bin/sqlite3 -readonly "$db" "select count(*) from History"; then ok "Wispr Flow history is readable"
  else warn "Can't read Wispr Flow's history. Paste still works; the backup path won't."; fi
else
  line "  [info] Wispr Flow not installed. tama uses Apple on-device speech."
fi

section "tama's files"
for f in state.json profiles.json; do
  p="$STATE_DIR/$f"
  if [[ ! -f $p ]]; then line "  [info] $f not created yet"
  elif quiet /usr/bin/plutil -lint "$p" || quiet /usr/bin/python3 -m json.tool "$p"; then ok "$f is valid"
  else fail "$f is not valid JSON. Back it up, then delete it; tama recreates it."; fi
done
if [[ -f $LOG ]]; then
  errs=$(grep -E -- "-> failed|failed to|error|Couldn't|NOT signed" "$LOG" | tail -8)
  if [[ -n $errs ]]; then
    warn "Recent problems in the log:"
    print -r -- "$errs" | while IFS= read -r l; do line "         ${l//$HOME/~}"; done
  else ok "No recent errors in the log"; fi
fi

section "Result"
if (( fails == 0 && warns == 0 )); then line "  Everything looks good."
else line "  $fails problem(s), $warns warning(s)."; fi
print -rl -- $out > "$REPORT"
line "  Report saved to ${REPORT//$HOME/~}"

if (( INTERACTIVE && FIX == 0 && fails + warns > 0 )); then
  print -n "\nFix this with an AI agent on this Mac? [y/N] "
  read -r reply < /dev/tty || reply=n
  [[ $reply == [yY]* ]] && FIX=1
fi
(( FIX )) || exit $(( fails > 0 ))

# --- Hand off to an agent -------------------------------------------------
here=${0:A:h}
prompt_file=""
for p in "$here/../docs/AGENT_FIX_PROMPT.md" "$here/AGENT_FIX_PROMPT.md"; do [[ -f $p ]] && prompt_file=$p && break; done
if [[ -n $prompt_file ]]; then brief=$(sed '1,/^---$/d' "$prompt_file")
else brief=$(curl -fsSL "$REPO_RAW/docs/AGENT_FIX_PROMPT.md" | sed '1,/^---$/d') || { print "Couldn't load the agent brief."; exit 1; }; fi
full="$brief

## Doctor report

\`\`\`
$(print -rl -- $out)
\`\`\`

Start by explaining what the report shows, then propose fixes one at a time and wait for my OK before each change."

typeset -A cmd=(kiro kiro-cli claude claude codex codex cursor cursor-agent)
order=(kiro claude codex cursor)
[[ -n $AGENT_CHOICE ]] && order=($AGENT_CHOICE)
for a in $order; do
  if b=$(find_bin ${cmd[$a]}) || b=$(command -v ${cmd[$a]} 2>/dev/null); then
    print "\nStarting $a to fix tama. It will ask before changing anything. Type /quit or Ctrl-C to leave.\n"
    case $a in
      kiro) exec "$b" chat "$full" < /dev/tty ;;
      *) exec "$b" "$full" < /dev/tty ;;
    esac
  fi
done
print "\nNo agent CLI found to run the fix. Copy the brief in docs/AGENT_FIX_PROMPT.md and the report at ${REPORT//$HOME/~} into any AI assistant."
exit 1
