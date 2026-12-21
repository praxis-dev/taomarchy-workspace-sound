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
       {"pid":300,"workspace":{"id":1}},{"pid":300,"workspace":{"id":7}},
       {"pid":500,"workspace":{"id":-98}}]'
S
# streams: 1 player (playing), 2 game (playing, pid known only to the client
# record), 3 browser (paused), 4 daemon, 5 second stream of the game
cat >"$t/bin/pactl" <<'S'
#!/bin/bash
state="$(dirname "$0")/../mutes"
muted() { grep -qx "$1" "$state" 2>/dev/null && echo true || echo false; }
case "$*" in
  "-f json list sink-inputs")
    echo "[{\"index\":1,\"client\":\"11\",\"corked\":false,\"mute\":$(muted 1),\"properties\":{\"application.process.id\":\"102\",\"application.name\":\"player\"}},
           {\"index\":2,\"client\":\"12\",\"corked\":false,\"mute\":$(muted 2),\"properties\":{\"application.process.id\":\"7\"}},
           {\"index\":3,\"client\":\"13\",\"corked\":true,\"mute\":$(muted 3),\"properties\":{\"application.process.id\":\"301\"}},
           {\"index\":4,\"client\":\"14\",\"corked\":false,\"mute\":$(muted 4),\"properties\":{\"application.process.id\":\"400\"}},
           {\"index\":5,\"client\":\"12\",\"corked\":true,\"mute\":$(muted 5),\"properties\":{}}]" ;;
  "-f json list clients")
    echo '[{"index":12,"properties":{"pipewire.sec.pid":"250"}},{"index":11,"properties":{}}]' ;;
  "set-sink-input-mute "*)
    touch "$state"; grep -vx "$2" "$state" >"$state.new" || true
    [[ $3 == 1 ]] && echo "$2" >>"$state.new"; mv "$state.new" "$state" ;;
esac
S
chmod +x "$t/bin/"*
export PATH="$t/bin:$PATH" WORKSPACE_SOUND_PROC="$t/proc"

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
"$tool" toggle 9 && rc=0 || rc=$?
check "a workspace without streams: nothing to do, exit 1" 1 "$rc"
check "the daemon's stream was never touched" '' "$(grep -x 4 "$t/mutes" || true)"

echo '{"2":"on","4":"muted"}' >"$t/fake"
check "fake data: status" '{"2":"on","4":"muted"}' "$(WORKSPACE_SOUND_FAKE="$t/fake" "$tool" status)"
WORKSPACE_SOUND_FAKE="$t/fake" "$tool" toggle 2
check "fake data: toggle" '{"2":"muted","4":"muted"}' "$(WORKSPACE_SOUND_FAKE="$t/fake" "$tool" status)"

((fails == 0)) && echo "all passed" || { echo "$fails failed"; exit 1; }
