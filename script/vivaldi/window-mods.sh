#!/bin/bash
#
# Install JS mods into Vivaldi's browser UI.
#
#   window-mods.sh install | uninstall | status | ensure
#
# Vivaldi's UI is window.html inside the app bundle, and it has no supported
# way to run scripts there. `install` copies every window-mods/*.js into a
# mods/ folder next to window.html, with a generated config.js, and adds a
# <script> tag for each between marker comments. `uninstall` removes them.
#
# A mod's settings, which aren't committed, live next to it as
# window-mods/NAME.local.json (profiles.local.json for profiles.js). config.js
# exposes each one to the mods as window.windowModsConfig.NAME.
#
# Vivaldi updates replace window.html, so the mods must be installed again after
# each update, then Vivaldi restarted. `ensure` installs only when the installed
# mods differ from the repository's, then shows a notification to restart
# Vivaldi. A Keyboard Maestro macro runs it when Vivaldi's Versions folder
# changes: macOS lets only apps allowed in Privacy & Security > App Management
# change Vivaldi.app, so a LaunchAgent can't. Keyboard Maestro runs scripts with
# only the system PATH, so this script uses only system tools.
#
# Changing the bundle invalidates Vivaldi's code signature: macOS may warn once
# on the next launch.

set -o errexit
set -o nounset
set -o pipefail

VIVALDI_APP="${VIVALDI_APP:-/Applications/Vivaldi.app}"
MODS_DIR="$(cd "$(dirname "$0")" && pwd)/window-mods"

MODS_FOLDER="mods"
CONFIG_FILE="config.js"
BEGIN_MARKER="<!-- window mods: begin -->"
END_MARKER="<!-- window mods: end -->"

usage() {
  sed -n '5p' "$0" | sed 's/^# *//'
  exit "${1:-0}"
}

die() {
  echo "error: $*" >&2
  exit 1
}

# The current version's UI folder, which holds window.html.
ui_dir() {
  local dir="$VIVALDI_APP/Contents/Frameworks/Vivaldi Framework.framework/Versions/Current/Resources/vivaldi"
  [[ -f $dir/window.html ]] || die "no window.html in $dir"
  (cd "$dir" && pwd -P)
}

# The repository's mods, one path per line.
mods() {
  local mod
  for mod in "$MODS_DIR"/*.js; do
    [[ -f $mod ]] && echo "$mod"
  done
  return 0
}

# Builds the mods folder as it should be installed into $1: the mods, then
# config.js with each mod's NAME.local.json.
build() {
  local out=$1 mod name settings config="{}"
  while IFS= read -r mod; do
    cp "$mod" "$out/"
    name=$(basename "$mod" .js)
    [[ -f $MODS_DIR/$name.local.json ]] || continue
    settings=$(jq -c . "$MODS_DIR/$name.local.json") || die "invalid JSON in $MODS_DIR/$name.local.json"
    config=$(jq -c --arg name "$name" --argjson settings "$settings" '.[$name] = $settings' <<<"$config")
  done < <(mods)
  printf 'window.windowModsConfig = %s;\n' "$config" >"$out/$CONFIG_FILE"
}

# Prints window.html without the mods block.
without_mods() {
  awk -v begin="$BEGIN_MARKER" -v end="$END_MARKER" '
    index($0, begin) { skipping = 1 }
    !skipping { print }
    index($0, end) { skipping = 0 }
  ' "$1"
}

# Replaces window.html with $2, keeping its permissions. Refuses content without
# </body>, so a failed edit never leaves Vivaldi without its UI.
replace_window_html() {
  local html=$1 content=$2 tmp
  [[ $content == *"</body>"* ]] || die "refusing to write $html without </body>"
  tmp=$(mktemp "$html.XXXXXX")
  printf '%s\n' "$content" >"$tmp"
  chmod "$(stat -f %Lp "$html")" "$tmp"
  mv "$tmp" "$html"
}

# Whether $1 holds exactly the mods built into $2, loaded by window.html.
up_to_date() {
  local dir=$1 built=$2
  grep -qF "$BEGIN_MARKER" "$dir/window.html" && diff -rq "$built" "$dir/$MODS_FOLDER" >/dev/null 2>&1
}

install() {
  local dir html built
  dir=$(ui_dir)
  html="$dir/window.html"
  [[ -n $(mods) ]] || die "no mods in $MODS_DIR"

  built=$(mktemp -d)
  trap 'rm -rf "$built"' RETURN
  build "$built"

  [[ -f $html.orig ]] || cp -p "$html" "$html.orig"

  rm -rf "${dir:?}/$MODS_FOLDER"
  cp -R "$built" "$dir/$MODS_FOLDER"
  chmod 755 "$dir/$MODS_FOLDER"

  # config.js first: the mods read it when they load.
  local block="$BEGIN_MARKER"$'\n' mod
  block+="  <script src=\"$MODS_FOLDER/$CONFIG_FILE\"></script>"$'\n'
  while IFS= read -r mod; do
    block+="  <script src=\"$MODS_FOLDER/$(basename "$mod")\"></script>"$'\n'
  done < <(mods)
  block+="$END_MARKER"

  local content
  content=$(without_mods "$html" | BLOCK=$block awk '
    /<\/body>/ && !done { print ENVIRON["BLOCK"]; done = 1 }
    { print }
    END { if (!done) exit 1 }
  ') || die "no </body> in $html"
  replace_window_html "$html" "$content"

  echo "Installed into $dir:"
  ls "$dir/$MODS_FOLDER" | sed 's/^/  /'
  echo "Restart Vivaldi to load them."
}

uninstall() {
  local dir html content
  dir=$(ui_dir)
  html="$dir/window.html"
  content=$(without_mods "$html")
  replace_window_html "$html" "$content"
  rm -rf "${dir:?}/$MODS_FOLDER"
  rm -f "$html.orig"
  echo "Removed the mods from $dir. Restart Vivaldi to unload them."
}

ensure() {
  local dir built
  dir=$(ui_dir)
  built=$(mktemp -d)
  trap 'rm -rf "$built"' RETURN
  build "$built"
  up_to_date "$dir" "$built" && return
  install
  osascript -e 'display notification "Restart Vivaldi to load them." with title "Vivaldi mods reinstalled"'
}

status() {
  local dir built
  dir=$(ui_dir)
  if ! grep -qF "$BEGIN_MARKER" "$dir/window.html"; then
    echo "Not installed in $dir."
    return
  fi
  built=$(mktemp -d)
  trap 'rm -rf "$built"' RETURN
  build "$built"
  echo "Installed in $dir:"
  local name
  {
    ls "$built"
    ls "$dir/$MODS_FOLDER" 2>/dev/null
  } | sort -u | while IFS= read -r name; do
    if [[ ! -f $dir/$MODS_FOLDER/$name ]]; then
      echo "  $name: missing (rerun install)"
    elif [[ ! -f $built/$name ]]; then
      echo "  $name: removed from the repository (rerun install)"
    elif ! cmp -s "$dir/$MODS_FOLDER/$name" "$built/$name"; then
      echo "  $name: outdated (rerun install)"
    else
      echo "  $name"
    fi
  done
}

case ${1:-} in
  install) install ;;
  uninstall) uninstall ;;
  status) status ;;
  ensure) ensure ;;
  -h | --help) usage ;;
  *) usage 1 ;;
esac
