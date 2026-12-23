#!/bin/bash
# Tests of bin/workspace-sound against a made-up sound server, window list and
# process tree. Nothing real is read or muted. Run: bash tests/run.sh
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
tool="$here/../bin/workspace-sound"
t=$(mktemp -d)
trap 'rm -rf "$t"' EXIT
mkdir -p "$t/bin" "$t/proc"

# process tree: 100 terminal (window, workspace 3) > 101 shell > 102 player
#               200 launcher (window, workspace 5), unit app-game.scope
#               250 game, left the launcher's tree, same unit
#               300 browser (windows on workspaces 1 and 7) > 301 audio service
#               400 a daemon without a window
proc() { # pid parent unit
  mkdir -p "$t/proc/$1"
  echo "$1 (some (odd) name) S $2 0 0" >"$t/proc/$1/stat"
  echo "0::/user.slice/user-1000.slice/user@1000.service/$3" >"$t/proc/$1/cgroup"
}
proc 100 1 app.slice/app-term.scope; proc 101 100 app.slice/app-term.scope; proc 102 101 app.slice/app-term.scope
proc 200 1 app.slice/app-game.scope; proc 250 1 app.slice/app-game.scope
proc 300 1 app.slice/app-web.scope; proc 301 300 app.slice/app-web.scope
proc 400 1 session.slice/daemon.service

cat >"$t/bin/hyprctl" <<'S'
#!/bin/bash
echo '[{"pid":100,"workspace":{"id":3}},{"pid":200,"workspace":{"id":5}},
       {"pid":300,"workspace":{"id":1},"title":"New Tab - Browser","class":"browser-chat.example__-Default","address":"0xa1"},
       {"pid":300,"workspace":{"id":7},"title":"(2) A Long Song - Videos - Browser","address":"0xa7"},
       {"pid":500,"workspace":{"id":-98}}]'
S
# what the browser says it plays: the file "player" holds "<status> <title>", absent = says nothing
cat >"$t/bin/busctl" <<'S'
#!/bin/bash
said="$(dirname "$0")/../player"
case "$*" in
  *monitor*) touch "$said.changes"; exec tail -n0 -f "$said.changes" ;;
  *" list") echo '[{"name":"org.freedesktop.DBus","pid":1},{"name":":1.5","pid":300},{"name":"org.mpris.MediaPlayer2.browser.instance300","pid":300}]' ;;
  *GetAll*)
    [[ -f $said ]] || { echo '{"type":"a{sv}","data":[{"PlaybackStatus":{"type":"s","data":"Stopped"},"Metadata":{"type":"a{sv}","data":{}}}]}'; exit; }
    read -r status title <"$said"
    echo "{\"type\":\"a{sv}\",\"data\":[{\"PlaybackStatus\":{\"type\":\"s\",\"data\":\"$status\"},\"Metadata\":{\"type\":\"a{sv}\",\"data\":{\"xesam:title\":{\"type\":\"s\",\"data\":\"$title\"}}}}]}" ;;
esac
S
# streams: 1 player (playing), 2 game (playing, pid known only to the client
# record), 3 browser (paused), 4 daemon, 5 second stream of the game, 6 a
# second stream of the browser, there while the file "ding" is
cat >"$t/bin/pactl" <<'S'
#!/bin/bash
state="$(dirname "$0")/../mutes"
muted() { grep -qx "$1" "$state" 2>/dev/null && echo true || echo false; }
# the browser's stream is paused until the file "plays" is there
paused3=$([[ -f "$(dirname "$0")/../plays" ]] && echo false || echo true)
ding=""
[[ -f "$(dirname "$0")/../ding" ]] && ding=',{"index":6,"client":"13","corked":false,"mute":false,"properties":{"application.process.id":"301"}}'
case "$*" in
  "-f json list sink-inputs")
    echo "[{\"index\":1,\"client\":\"11\",\"corked\":false,\"mute\":$(muted 1),\"properties\":{\"application.process.id\":\"102\",\"application.name\":\"player\"}},
           {\"index\":2,\"client\":\"12\",\"corked\":false,\"mute\":$(muted 2),\"properties\":{\"application.process.id\":\"7\"}},
           {\"index\":3,\"client\":\"13\",\"corked\":$paused3,\"mute\":$(muted 3),\"properties\":{\"application.process.id\":\"301\"}},
           {\"index\":4,\"client\":\"14\",\"corked\":false,\"mute\":$(muted 4),\"properties\":{\"application.process.id\":\"400\"}},
           {\"index\":5,\"client\":\"12\",\"corked\":true,\"mute\":$(muted 5),\"properties\":{}}$ding]" ;;
  "-f json list clients")
    echo '[{"index":12,"properties":{"pipewire.sec.pid":"250"}},{"index":11,"properties":{}}]' ;;
  subscribe) exec sleep 300 ;;
  "set-sink-input-mute "*)
    touch "$state"; grep -vx "$2" "$state" >"$state.new" || true
    [[ $3 == 1 ]] && echo "$2" >>"$state.new"; mv "$state.new" "$state" ;;
esac
S
# the sound of a stream: loud for the streams listed in the file "loud", else silence
cat >"$t/bin/parec" <<'S'
#!/bin/bash
index=${1#--monitor-stream=}
while :; do
  if grep -qx "$index" "$(dirname "$0")/../loud" 2>/dev/null; then printf 'aaaaaaaaaaaaaaaaaaaa'; else head -c 20 /dev/zero; fi
  sleep 0.05
done
S
printf '%s\n' 1 2 3 5 >"$t/loud"
chmod +x "$t/bin/"*
export PATH="$t/bin:$PATH" WORKSPACE_SOUND_PROC="$t/proc"
# the window manager's events: what is appended to the file "titles" goes to whoever listens
export XDG_RUNTIME_DIR="$t/run" HYPRLAND_INSTANCE_SIGNATURE=test
mkdir -p "$t/run/hypr/test"; touch "$t/titles"
python3 - "$t/run/hypr/test/.socket2.sock" "$t/titles" <<'S' &
import socket, sys, time
server = socket.socket(socket.AF_UNIX); server.bind(sys.argv[1]); server.listen(1)
client, _ = server.accept()
with open(sys.argv[2]) as events:
    while True:
        line = events.readline()
        client.sendall(line.encode()) if line else time.sleep(0.05)
S
events=$!
trap 'kill $events 2>/dev/null; rm -rf "$t"' EXIT

fails=0
check() { # what expected actual
  if [[ $2 == "$3" ]]; then echo "ok   $1"; else echo "FAIL $1: expected $2, got $3"; fails=$((fails + 1)); fi
}

check "a player in a terminal and a game outside its launcher's tree are found; a paused stream is silent" \
  '{"3":"on","5":"on"}' "$("$tool" status)"
"$tool" toggle 5
check "toggle mutes every stream of the workspace, the paused one too" '2 5' "$(sort "$t/mutes" | xargs)"
check "a muted workspace is shown as muted" '{"3":"on","5":"muted"}' "$("$tool" status)"
"$tool" toggle 5
check "toggle again unmutes them" '' "$(sort "$t/mutes" | xargs)"
"$tool" mute 1
check "a stream of a program with windows on two workspaces counts for both" \
  '{"1":"muted","3":"on","5":"on","7":"muted"}' "$("$tool" status)"
"$tool" unmute 7
check "and is unmuted from either" '{"3":"on","5":"on"}' "$("$tool" status)"

# the browser plays (stream 3 runs) and says what
touch "$t/plays"
check "a playing browser that says nothing marks each of its workspaces" \
  '{"1":"on","3":"on","5":"on","7":"on"}' "$("$tool" status)"
echo "Playing A Long Song" >"$t/player"
check "the title it plays is in one window's title: only that workspace is marked" \
  '{"3":"on","5":"on","7":"on"}' "$("$tool" status)"
"$tool" toggle 1 && rc=0 || rc=$?
check "the other workspace of the browser has nothing to mute" "1 " "$rc $(sort "$t/mutes" | xargs)"
"$tool" toggle 7
check "the playing one is muted from its workspace" '{"3":"on","5":"on","7":"muted"}' "$("$tool" status)"
"$tool" toggle 7
echo "Playing Some Other Song" >"$t/player"
check "a title in no window's title (a tab behind another): each workspace again" \
  '{"1":"on","3":"on","5":"on","7":"on"}' "$("$tool" status)"
echo "Paused A Long Song" >"$t/player"
check "a browser that says it is paused shows nothing, though its stream runs on" \
  '{"3":"on","5":"on"}' "$("$tool" status)"
"$tool" mute 7
check "paused and muted, it keeps the crossed mark on the workspace of its window" \
  '{"3":"on","5":"on","7":"muted"}' "$("$tool" status)"
"$tool" unmute 7
echo "Playing Browser" >"$t/player"
check "a title in the titles of both windows marks both" \
  '{"1":"on","3":"on","5":"on","7":"on"}' "$("$tool" status)"

echo "Playing A Long Song" >"$t/player"
printf '%s\n' 1 2 >"$t/loud"
check "a stream that plays only silence is not marked" '{"3":"on","5":"on"}' "$("$tool" status)"
"$tool" mute 7
check "muted, it keeps the crossed mark" '{"3":"on","5":"on","7":"muted"}' "$("$tool" status)"
"$tool" unmute 7
printf '%s\n' 1 2 3 >"$t/loud"

# watch: the browser starts to play and names the title a moment later
rm "$t/player"
"$tool" watch >"$t/watched" &
watcher=$!
sleep 0.8
check "watch: a browser that has not said what it plays yet is not marked at once" '{"3":"on","5":"on"}' "$(tail -n1 "$t/watched")"
echo "Playing A Long Song" >"$t/player"
sleep 0.8
check "watch: marked on the workspace of its window as soon as it says" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
echo "Playing Some Other Song" >"$t/player"
sleep 1
check "watch: when the title stops matching, the mark stays where it was for a moment" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
sleep 5 # the next look comes within three seconds, the wait for a title is two
check "watch: and then every workspace of the browser is marked" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
echo "Paused A Long Song" >"$t/player"; echo changed >>"$t/player.changes"
sleep 0.8
check "watch: a pause is shown as soon as the browser says it" '{"3":"on","5":"on"}' "$(tail -n1 "$t/watched")"
echo "Playing A Long Song" >"$t/player"; echo changed >>"$t/player.changes"
sleep 0.8
check "watch: and its return" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
printf '%s\n' 1 2 >"$t/loud"
sleep 1
check "watch: a stream gone silent keeps its mark for a moment (a gap between songs)" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
sleep 1.6
check "watch: and then loses it" '{"3":"on","5":"on"}' "$(tail -n1 "$t/watched")"
printf '%s\n' 1 2 3 >"$t/loud"
sleep 0.6
check "watch: the mark is back as soon as it sounds again" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
# a second sound in the browser, beside the music
printf '%s\n' 1 2 3 6 >"$t/loud"
touch "$t/ding"; echo changed >>"$t/player.changes"
sleep 1.2
check "watch: a sound that only began, from a window that cannot be told, marks nothing and leaves the music's mark" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
printf '%s\n' '{"type":"method_call","sender":":1.5","member":"Notify","payload":{"type":"susssasa{sv}i","data":["Browser",0,"","Someone","<a href=\"https://chat.example/\">chat.example</a>\n\nhello",[],{},-1]}}' >>"$t/player.changes"
sleep 0.8
check "watch: a notification the browser sent as it began names the site: the workspace of that site's window is marked" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
sleep 3
check "watch: and stays marked while the sound lasts" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
rm "$t/ding"; echo changed >>"$t/player.changes"
sleep 0.8
check "watch: the sound over, its mark goes" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
touch "$t/ding"; echo changed >>"$t/player.changes"
sleep 1.2
check "watch: the same sound without a notification marks nothing at first" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
sleep 4.5
check "watch: two lasting sounds that cannot be told apart mark every workspace of the browser" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
rm "$t/ding"; echo changed >>"$t/player.changes"
sleep 0.8
echo "windowtitlev2>>b9,some other window" >>"$t/titles"
echo "windowtitlev2>>a1,(1) New Tab - Browser" >>"$t/titles"
touch "$t/ding"; echo changed >>"$t/player.changes"
sleep 1.2
check "watch: one window of the browser alone changed its title as the sound began: its workspace is marked" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
rm "$t/ding"; echo changed >>"$t/player.changes"
sleep 0.8
echo "windowtitlev2>>a1,New Tab - Browser" >>"$t/titles"
echo "windowtitlev2>>a7,(3) A Long Song - Videos - Browser" >>"$t/titles"
touch "$t/ding"; echo changed >>"$t/player.changes"
sleep 1.2
check "watch: two windows changed their titles: the sound is not placed" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
rm "$t/ding"; echo changed >>"$t/player.changes"
sleep 0.8
echo "activewindowv2>>a1" >>"$t/titles"
sleep 0.8
touch "$t/ding"; echo changed >>"$t/player.changes"
sleep 1.2
check "watch: a sound no title places, begun with a window of the browser in focus, marks nothing at first" '{"3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
echo "activewindowv2>>a7" >>"$t/titles"
sleep 4.5
check "watch: once it lasts, it marks the workspace of that window, also after the focus moved on" '{"1":"on","3":"on","5":"on","7":"on"}' "$(tail -n1 "$t/watched")"
rm "$t/ding"; printf '%s\n' 1 2 3 >"$t/loud"
kill "$watcher"; wait "$watcher" 2>/dev/null || true
echo "Playing Browser" >"$t/player"
rm "$t/plays"
echo "Paused A Long Song" >"$t/player"
"$tool" mute 7
check "its only stream, paused and muted, stays on the workspace of the paused title" \
  '{"3":"on","5":"on","7":"muted"}' "$("$tool" status)"
"$tool" unmute 7
rm "$t/player"

"$tool" toggle 9 && rc=0 || rc=$?
check "a workspace without streams: nothing to do, exit 1" 1 "$rc"
check "the daemon's stream was never touched" '' "$(grep -x 4 "$t/mutes" || true)"

echo '{"2":"on","4":"muted"}' >"$t/fake"
check "fake data: status" '{"2":"on","4":"muted"}' "$(WORKSPACE_SOUND_FAKE="$t/fake" "$tool" status)"
WORKSPACE_SOUND_FAKE="$t/fake" "$tool" toggle 2
check "fake data: toggle" '{"2":"muted","4":"muted"}' "$(WORKSPACE_SOUND_FAKE="$t/fake" "$tool" status)"

((fails == 0)) && echo "all passed" || { echo "$fails failed"; exit 1; }
