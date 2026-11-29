#!/bin/zsh
# Needs a build with hooks: scripts/build-app.sh --debug-hooks
# Records full-screen tama footage over demo pages (video player, inbox,
# editor). Needs the app built and Wispr Flow running. Uses debug hooks.
set -u
M=~/projects/magic-ball/build/mbctl
ST=~/projects/magic-ball/video/stage
OUT=~/projects/magic-ball/video/public
mkdir -p $OUT
rec() { rm -f $OUT/$1.mov; screencapture -x -v -V $2 $OUT/$1.mov & }
typeit() { local t="$1"; for ((i=1;i<=${#t};i++)); do $M "type:${t[1,i]}"; sleep 0.045; done }
pkill -x MagicBall; sleep 1
open --env MAGICBALL_DEBUG=1 ~/projects/magic-ball/build/tama.app; sleep 9
$M size:medium; $M skin:orb; $M color:E11D48; $M voice:wispr; $M access:readOnly; $M agent:kiro; $M profile:quick; $M "move:1380,480"; $M hidebubble
$M "stage:$ST/player.html"; sleep 3; $M cursor:hide

# 1. Wide: just watching, the ball sits at the edge
rec wide 7; wait

# 2. Voice while watching
rec voice 26; sleep 1.5
$M click; sleep 1.8; say -v Samantha -r 175 "Who made this movie, Big Buck Bunny?"; sleep 1; $M click; sleep 2; $M pin; wait
$M hidebubble

# 3. Typing in the inbox
$M "stage:$ST/inbox.html"; sleep 2
rec type 24; sleep 1.2
$M doubleclick; sleep 1.0; typeit "/"; sleep 1.0; $M "type:"; sleep 0.3
typeit "Draft a short reply to Priya: the Q3 report will be ready by Friday."; sleep 0.8
$M escape; $M "submit:Draft a short, friendly reply to Priya saying the Q3 report will be ready by Friday. Just the email text."; sleep 1; $M pin; wait
$M hidebubble

# 4. Approval in the editor
$M "stage:$ST/editor.html"; $M profile:engineer; $M access:full; sleep 6
rec approval 22; sleep 1.2
$M "submit:Clean up: run the shell command rm -rf /tmp/tama-demo/logs"; sleep 2; $M pin
for i in {1..30}; do rg -q "approval: ask" ~/Library/Logs/MagicBall.log && break; sleep 0.5; done; sleep 4; $M deny; wait
$M hidebubble; $M profile:quick; $M access:readOnly

# 5. Skins, away from the edge so nothing is clipped
$M "stage:$ST/player.html"; $M size:large; $M "place:1240,430"; sleep 2
rec skins 15; sleep 1.5
for k in orb rasengan football sun earth; do $M skin:$k; sleep 2.2; done
$M skin:bounce; $M bounce; sleep 3; $M bounce; wait
$M skin:orb; $M size:medium; $M "stage:off"; $M cursor:show
echo done
