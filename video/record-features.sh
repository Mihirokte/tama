#!/bin/zsh
# Needs a build with hooks: scripts/build-app.sh --debug-hooks
# Records the feature clips: typing, follow-up, right-click menu, tasks and
# workflows (parallel + stop), and ball styles/sizes/colours. Uses debug hooks.
set -u
M=~/projects/magic-ball/build/mbctl
ST=~/projects/magic-ball/video/stage
OUT=~/projects/magic-ball/video/public
LOG=~/Library/Logs/MagicBall.log
rec() { rm -f $OUT/$1.mov; screencapture -x -v -V $2 $OUT/$1.mov & }
clean() { $M escape; $M hidebubble; sleep 0.4; }
typeit() { local t="$1"; for ((i=1;i<=${#t};i++)); do $M "type:${t[1,i]}"; sleep ${2:-0.07}; done }
waitdone() { local n=$(rg -c " -> done| -> failed| -> cancelled" $LOG 2>/dev/null || echo 0); for i in {1..90}; do [[ $(rg -c " -> done| -> failed| -> cancelled" $LOG 2>/dev/null || echo 0) -gt $n ]] && return; sleep 0.5; done }
$M size:medium; $M skin:orb; $M color:E11D48; $M access:readOnly; $M agent:kiro; $M profile:quick; $M "move:1380,480"; $M hidebubble; $M cursor:hide

# 1. Typing, at reading speed, over the inbox
$M "stage:$ST/inbox.html"; sleep 2
rec type2 30; sleep 1.2
clean; $M doubleclick; sleep 1.2; typeit "/" ; sleep 1.6; typeit "/ag" 0.2; sleep 1.4; $M "type:"; sleep 0.5
typeit "Draft a short reply to Priya: the Q3 report will be ready by Friday."; sleep 1.0
$M send; sleep 1; $M pin; wait

# 2. Follow up in the same conversation
rec followup 30; sleep 1.5
clean; $M composer:followup; sleep 1.5
typeit "Make it warmer, and say I'll share a first draft on Wednesday."; sleep 1.0
$M send; sleep 1; $M pin; wait
$M hidebubble

# 3. Tasks and workflows: Kiro task + Codex task in parallel, then a stop
$M "stage:$ST/editor.html"; $M profile:engineer; $M access:readOnly; sleep 2
rec tasks 34; sleep 1.2
clean; $M doubleclick; sleep 0.8; typeit "Plan 3 steps to make this Node build faster." 0.045; sleep 0.5; $M send; sleep 2.5
$M agent:codex
clean; $M doubleclick; sleep 0.8; typeit "Explain git rebase in two sentences." 0.045; sleep 0.5; $M send; sleep 3
clean; $M "menu:conversations,3.2"; sleep 4.2
$M agent:kiro
clean; $M doubleclick; sleep 0.8; typeit "Write a 2000-word guide to TypeScript generics." 0.045; sleep 0.5; $M send; sleep 4; $M pin; sleep 1.2; $M cancel; wait
$M hidebubble; $M profile:quick

[[ "${1:-all}" == "chat" ]] && { $M "stage:off"; $M cursor:show; echo done; exit 0; }

# 4. Right-click menu tour
$M "stage:$ST/player.html"; sleep 2
rec menu 22; sleep 1.2
clean; $M "menu:main,3.2"; sleep 3.8
clean; $M "menu:agent,2.4"; sleep 3.0
clean; $M "menu:profile,2.6"; sleep 3.2
clean; $M "menu:access,2.2"; sleep 2.8
clean; $M "menu:voice,2.0"; sleep 2.6
wait

# 5. Styles, colours, sizes, bounce (away from the edge so nothing clips)
$M size:large; $M "place:1240,430"; sleep 1.5
rec style 26; sleep 1.2
for k in orb rasengan football sun earth bounce; do $M skin:$k; sleep 1.9; done
$M skin:orb; sleep 0.6
for c in E11D48 0EA5E9 F59E0B 10B981 EC4899 E11D48; do $M color:$c; sleep 0.9; done
$M size:small; sleep 1.2; $M size:medium; sleep 1.2; $M size:large; sleep 1.2
$M bounce; sleep 3.5; $M bounce
wait
$M size:medium; $M "stage:off"; $M cursor:show
echo done
