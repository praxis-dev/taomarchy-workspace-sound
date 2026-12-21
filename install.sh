#!/bin/bash
# Installs workspace-sound for the current user, or removes it.
#   ./install.sh            install
#   ./install.sh --remove   remove
# Install: links the `workspace-sound` command, writes the post-update hook,
# builds the workspaces widget with the sound marks and puts it in the bar in
# place of the workspaces widget that is there.
set -euo pipefail
here="$(dirname "$(readlink -f "$0")")"
config="${WORKSPACE_SOUND_CONFIG:-$HOME/.config/omarchy}"
cfg="$config/shell.json"
id="${USER:-$(id -un)}.workspace-sound"
# "zz-": after the hooks of other tweaks that rebuild their own copy of the
# workspaces widget, so this one is built from their fresh result.
hook="$config/hooks/post-update.d/zz-workspace-sound"
link="$HOME/.local/bin/workspace-sound"

swap() { # from to: the bar entry `from` becomes `to`
  grep -qF "\"id\": \"$1\"" "$cfg" || return 1
  cp "$cfg" "$cfg.bak.$(date +%s)"
  sed -i "s/\"id\": \"${1//./\\.}\"/\"id\": \"$2\"/" "$cfg"
}

if [[ ${1:-} == --remove ]]; then
  back=omarchy.workspaces
  [[ -f $config/plugins/$id/manifest.json ]] && back="$("$here/rebuild" --source)"
  swap "$id" "$back" || true
  rm -f "$hook"
  [[ -n ${WORKSPACE_SOUND_CONFIG:-} ]] || { [[ $(readlink -f "$link") == "$here/bin/workspace-sound" ]] && rm -f "$link"; }
  rm -rf "${config:?}/plugins/$id"
  echo "Removed. The bar shows $back again."
  exit 0
fi

for need in pactl hyprctl python3 jq rsync; do
  type -P "$need" >/dev/null || { echo "workspace-sound needs the command '$need'." >&2; exit 1; }
done

if [[ -z ${WORKSPACE_SOUND_CONFIG:-} ]]; then
  mkdir -p "$(dirname "$link")"
  ln -sfn "$here/bin/workspace-sound" "$link"
fi

mkdir -p "$(dirname "$hook")"
printf '#!/bin/bash\nexec %q\n' "$here/rebuild" >"$hook"
chmod +x "$hook"

old="$("$here/rebuild" --source)"
"$here/rebuild"

if ! grep -qF "\"id\": \"$id\"" "$cfg"; then
  swap "$old" "$id" || swap omarchy.workspaces "$id" ||
    { echo "No workspaces widget found in the bar; add \"$id\" to $cfg by hand." >&2; exit 1; }
fi
echo "Installed: the bar shows $id in place of $old."
