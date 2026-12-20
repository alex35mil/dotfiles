#!/bin/bash
#
# Install JS mods into Vivaldi's UI.
#
#   mods.sh install | uninstall | status | ensure
#
# Vivaldi's UI is two pages inside the app bundle, with no supported way to run
# scripts in them. Each folder in mods/ is named after the page it goes into:
#
# - window/: window.html, one per window. Sees the window's UI and its keys.
# - main/: main.html, one for the whole browser. Holds Vivaldi's UI code and its
#   stores (tabs, settings, ...), which window.html can't reach.
#
# `install` copies mods/ next to the pages, with a generated config.js per
# folder, and adds a <script> tag to the page for each mod. Each page's
# original is kept as PAGE.orig: installing starts from it, `uninstall` puts it
# back.
#
# A mod's settings, which aren't committed, live next to it as NAME.local.json
# (window/profiles.local.json for window/profiles.js). config.js exposes each
# one to the mods as window.modsConfig.NAME.
#
# Vivaldi updates replace the pages, so the mods must be installed again after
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
MODS_DIR="$(cd "$(dirname "$0")" && pwd)/mods"

# The pages mods can go into: mods/PAGE/ is installed into PAGE.html.
PAGES=(window main)
INSTALLED_FOLDER="mods"
CONFIG_FILE="config.js"

usage() {
  sed -n '5p' "$0" | sed 's/^# *//'
  exit "${1:-0}"
}

die() {
  echo "error: $*" >&2
  exit 1
}

# The current version's UI folder, which holds the pages.
ui_dir() {
  local dir="$VIVALDI_APP/Contents/Frameworks/Vivaldi Framework.framework/Versions/Current/Resources/vivaldi" page
  for page in "${PAGES[@]}"; do
    [[ -f $dir/$page.html ]] || die "no $page.html in $dir"
  done
  (cd "$dir" && pwd -P)
}

# A page's mods in the repository, one file name per line.
mods() {
  local mod
  for mod in "$MODS_DIR/$1"/*.js; do
    [[ -f $mod ]] && basename "$mod"
  done
  return 0
}

# Builds the folder to install into $1: for each page with mods, its mods and
# a config.js with their NAME.local.json.
build() {
  local out=$1 page mod name settings config
  for page in "${PAGES[@]}"; do
    [[ -n $(mods "$page") ]] || continue
    mkdir -p "$out/$page"
    config="{}"
    while IFS= read -r mod; do
      cp "$MODS_DIR/$page/$mod" "$out/$page/"
      name=${mod%.js}
      [[ -f $MODS_DIR/$page/$name.local.json ]] || continue
      settings=$(jq -c . "$MODS_DIR/$page/$name.local.json") ||
        die "invalid JSON in $MODS_DIR/$page/$name.local.json"
      config=$(jq -c --arg name "$name" --argjson settings "$settings" '.[$name] = $settings' <<<"$config")
    done < <(mods "$page")
    printf 'window.modsConfig = %s;\n' "$config" >"$out/$page/$CONFIG_FILE"
  done
}

# Prints page $2 as installed in UI folder $1: its original with a <script>
# tag for config.js, then for each mod, before </body>.
page_with_mods() {
  local dir=$1 page=$2 original="$1/$2.html" block mod
  [[ -f $original.orig ]] && original="$original.orig"
  if [[ -z $(mods "$page") ]]; then
    cat "$original"
    return
  fi
  # config.js first: the mods read it when they load.
  block="  <script src=\"$INSTALLED_FOLDER/$page/$CONFIG_FILE\"></script>"
  while IFS= read -r mod; do
    block+=$'\n'"  <script src=\"$INSTALLED_FOLDER/$page/$mod\"></script>"
  done < <(mods "$page")
  BLOCK=$block awk '
    /<\/body>/ && !done { print ENVIRON["BLOCK"]; done = 1 }
    { print }
    END { if (!done) exit 1 }
  ' "$original" || die "no </body> in $original"
}

# Replaces a page with $2, keeping its permissions. Refuses content without
# </body>, so a failed edit never leaves Vivaldi without its UI.
replace_page() {
  local html=$1 content=$2 tmp
  [[ $content == *"</body>"* ]] || die "refusing to write $html without </body>"
  tmp=$(mktemp "$html.XXXXXX")
  printf '%s\n' "$content" >"$tmp"
  chmod "$(stat -f %Lp "$html")" "$tmp"
  mv "$tmp" "$html"
}

# Whether UI folder $1 holds exactly the mods built into $2, loaded by the pages.
up_to_date() {
  local dir=$1 built=$2 page
  diff -rq "$built" "$dir/$INSTALLED_FOLDER" >/dev/null 2>&1 || return 1
  for page in "${PAGES[@]}"; do
    [[ $(page_with_mods "$dir" "$page") == "$(cat "$dir/$page.html")" ]] || return 1
  done
}

install() {
  local dir built page content
  dir=$(ui_dir)
  built=$(mktemp -d)
  trap 'rm -rf "$built"' RETURN
  build "$built"

  for page in "${PAGES[@]}"; do
    [[ -f $dir/$page.html.orig ]] || cp -p "$dir/$page.html" "$dir/$page.html.orig"
  done
  rm -rf "${dir:?}/$INSTALLED_FOLDER"
  cp -R "$built" "$dir/$INSTALLED_FOLDER"
  chmod -R a+rX "$dir/$INSTALLED_FOLDER"
  for page in "${PAGES[@]}"; do
    content=$(page_with_mods "$dir" "$page")
    replace_page "$dir/$page.html" "$content"
  done

  echo "Installed into $dir:"
  (cd "$dir/$INSTALLED_FOLDER" && find . -type f | sed 's|^\./|  |' | sort)
  echo "Restart Vivaldi to load them."
}

uninstall() {
  local dir page
  dir=$(ui_dir)
  for page in "${PAGES[@]}"; do
    [[ -f $dir/$page.html.orig ]] && mv "$dir/$page.html.orig" "$dir/$page.html"
  done
  rm -rf "${dir:?}/$INSTALLED_FOLDER"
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
  local dir built page file
  dir=$(ui_dir)
  built=$(mktemp -d)
  trap 'rm -rf "$built"' RETURN
  build "$built"
  echo "$dir:"
  for page in "${PAGES[@]}"; do
    if [[ $(page_with_mods "$dir" "$page") == "$(cat "$dir/$page.html")" ]]; then
      echo "  $page.html: up to date"
    else
      echo "  $page.html: outdated (rerun install)"
    fi
  done
  {
    (cd "$built" && find . -type f)
    [[ -d $dir/$INSTALLED_FOLDER ]] && (cd "$dir/$INSTALLED_FOLDER" && find . -type f)
  } | sed 's|^\./||' | sort -u | while IFS= read -r file; do
    if [[ ! -f $dir/$INSTALLED_FOLDER/$file ]]; then
      echo "  $file: missing (rerun install)"
    elif [[ ! -f $built/$file ]]; then
      echo "  $file: removed from the repository (rerun install)"
    elif ! cmp -s "$dir/$INSTALLED_FOLDER/$file" "$built/$file"; then
      echo "  $file: outdated (rerun install)"
    else
      echo "  $file"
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
