#!/bin/bash
#
# Sync common settings (appearance, shortcuts, gestures, command chains,
# toolbars, panels, ...) between Vivaldi profiles.
#
#   profile-settings.sh sync [--from NAME] [--prefer NAME] [--dry-run]
#   profile-settings.sh show [NAME...]
#
# `sync` compares every setting with the snapshot taken by the previous sync:
# a setting changed in one profile is copied to the others. A setting changed
# differently in several profiles is a conflict: nothing is written until it's
# resolved with --prefer NAME. Without a snapshot (first run), the source is
# --from NAME, or picked with fzf. --from always copies everything from NAME.
#
# Profiles are named by their display names. Vivaldi must be closed: it
# rewrites Preferences on exit. Each changed profile's Preferences is backed up
# next to it as Preferences.bak-<timestamp>.

set -o errexit
set -o nounset
set -o pipefail

VIVALDI_DIR="${VIVALDI_DIR:-$HOME/Library/Application Support/Vivaldi}"
STATE_FILE="${STATE_FILE:-${XDG_STATE_HOME:-$HOME/.local/state}/vivaldi/profile-settings.json}"

# Preferences paths synced between profiles.
SETTINGS='[
  "vivaldi.actions",
  "vivaldi.chained_commands",
  "vivaldi.themes",
  "vivaldi.system",
  "vivaldi.tabs",
  "vivaldi.toolbars",
  "vivaldi.panels",
  "vivaldi.address_bar",
  "vivaldi.status_bar",
  "vivaldi.auto_hide",
  "vivaldi.quick_commands",
  "vivaldi.keyboard",
  "vivaldi.webpages",
  "vivaldi.layouts",
  "vivaldi.appearance.css_ui_mods_directory",
  "webkit.webprefs",
  "intl.selected_languages",
  "spellcheck.dictionaries"
]'

# Values inside synced settings that every profile always gets, whatever it
# holds now: window state Vivaldi saves as a setting when it's toggled for a
# moment. A profile's own value never counts as a change, and resetting it is
# written without being listed.
PINNED='{
  "vivaldi.panels.window_defaults.barVisible": false
}'

# Values inside synced settings that each profile keeps for itself: they never
# count as a change and are never copied. A * matches any key or index.
IGNORED='[
  "vivaldi.layouts.saved.*.timestamp",
  "vivaldi.address_bar.show_search_suggestions_warning"
]'

usage() {
  sed -n '6,7p' "$0" | sed 's/^# *//'
  exit "${1:-0}"
}

die() {
  echo "error: $*" >&2
  exit 1
}

# Prints every profile as {dir, name, values: {setting: value}}, one per line.
read_profiles() {
  jq -r '.profile.info_cache | to_entries[] | [.key, .value.name] | @tsv' "$VIVALDI_DIR/Local State" |
    while IFS=$'\t' read -r dir name; do
      jq -c --arg dir "$dir" --arg name "$name" --argjson settings "$SETTINGS" '
        . as $prefs
        | {dir: $dir, name: $name,
           values: (reduce $settings[] as $s ({}; .[$s] = ($prefs | getpath($s | split(".")))))}
      ' "$VIVALDI_DIR/$dir/Preferences"
    done
}

show() {
  read_profiles | jq --args '
    select(($ARGS.positional | length) == 0 or (.name | IN($ARGS.positional[])))
  ' "$@"
}

# Decides each setting's value and the profiles it must be written to.
# Input: {profiles, snapshot (or null), from (or null), prefer (or null)}.
# Output: [{setting, outcome: "synced" | "copy" | "conflict", ...}], where
# each copy target and conflicting profile lists its changes: [{path, from, to}],
# and each copy target the value written to it (its IGNORED values kept). A copy
# target's changes leave out PINNED values being reset: they're written unlisted.
# Values are compared normalized: PINNED values set, IGNORED values removed.
PLAN='
  # Sets the PINNED values that lie inside setting $s (unless it is unset).
  def pin($s):
    if . == null then .
    else reduce ($pinned | to_entries[] | select(.key | startswith($s + "."))) as $p
           (.; setpath($p.key | ltrimstr($s + ".") | split("."); $p.value))
    end;

  # The paths inside this value of setting $s that match an IGNORED pattern.
  def ignored_paths($s):
    [$ignored[] | select(startswith($s + ".")) | ltrimstr($s + ".") | split(".")] as $patterns
    | [paths as $p
       | select(any($patterns[];
           length == ($p | length)
           and (. as $pattern | all(range(0; length); $pattern[.] == "*" or $pattern[.] == ($p[.] | tostring)))))
       | $p];

  def normalize($s):
    if . == null then . else pin($s) | delpaths(ignored_paths($s)) end;

  # This value of setting $s with the IGNORED values of $own put back.
  def keep_own($s; $own):
    if . == null or $own == null then .
    else reduce ($own | ignored_paths($s))[] as $p
           (.; if (try getpath($p[:-1]) catch null) != null then setpath($p; $own | getpath($p)) else . end)
    end;

  # Whether this change {path} of setting $s lies at or inside a PINNED value.
  def pinned_change($s):
    ($s + (if .path == "" then "" else "." + .path end)) as $p
    | any($pinned | keys[]; $p == . or ($p | startswith(. + ".")));

  # The leaf values that differ between $from and $to, as [{path, from, to}].
  def changes($from; $to):
    def leaves: paths(type != "object" and type != "array" or length == 0);
    if $from == $to then []
    else [[$from, $to][] | leaves] | unique
      | map(. as $p
            | {path: map(tostring) | join("."), from: ($from | getpath($p)), to: ($to | getpath($p))}
            | select(.from != .to))
      | if . == [] then [{path: "", from: $from, to: $to}] else . end
    end;

  .profiles as $profiles
  | .snapshot as $snapshot
  | .from as $from
  | .prefer as $prefer
  | $ARGS.positional[0] as $settings
  | [$settings[] as $s
     | ($profiles | map({name, dir, own: .values[$s], value: (.values[$s] | normalize($s))})) as $current
     | (if $from != null then
          {value: ($current[] | select(.name == $from) | .value), source: [$from]}
        else
          # Profiles that are new since the snapshot are targets only: their
          # defaults would otherwise overwrite everyone else.
          ($current | map(select(.dir | IN($snapshot.profiles[]))
                          | select((($snapshot.values | has($s)) | not)
                                   or .value != ($snapshot.values[$s] | normalize($s))))) as $changed
          | ($changed | map(.value) | unique) as $distinct
          | if ($distinct | length) == 0 then {value: ($snapshot.values[$s] | normalize($s)), source: []}
            elif ($distinct | length) == 1 then {value: $distinct[0], source: ($changed | map(.name))}
            elif ($changed | any(.name == $prefer)) then
              {value: ($changed[] | select(.name == $prefer) | .value), source: [$prefer]}
            else {conflict: $changed}
            end
        end) as $decision
     | if $decision.conflict then
         ($snapshot.values[$s] | normalize($s)) as $last
         | {setting: $s, outcome: "conflict",
            changed: ($decision.conflict | map({name, value, changes: changes($last; .value)}))}
       else
         ($current | map(.own as $own | select(($decision.value | keep_own($s; $own)) != $own))) as $targets
         | if ($targets | length) == 0 then
             {setting: $s, outcome: "synced", value: $decision.value}
           else
             {setting: $s, outcome: "copy", value: $decision.value,
              source: $decision.source,
              targets: ($targets | map(.own as $own | ($decision.value | keep_own($s; $own)) as $written
                                       | {name, dir, value: $written,
                                          changes: (changes(.own; $written) | map(select(pinned_change($s) | not)))}))}
           end
       end]
'

# Prints the changes of [{name, changes}] one per line, as
# "  NAMES: path: from -> to", with the profiles that share a change joined.
SHOW_CHANGES='
  def short: tojson | if length > 80 then .[:77] + "..." else . end;
  def show_changes:
    [.[] | .name as $name | .changes[] | {name: $name, path, from, to}]
    | group_by([.path, .from, .to])[]
    | "  \(map(.name) | join(", ")): \(.[0].path | if . == "" then "(whole)" else . end):"
      + " \(.[0].from | short) -> \(.[0].to | short)";
'

pick_profile() {
  command -v fzf >/dev/null || die "no snapshot yet: pass --from NAME"
  jq -r '.name' <<<"$1" | fzf --prompt 'Copy settings from: ' --height 10 --reverse ||
    die "no profile picked"
}

# Sets (or, for null, removes) each copied setting in one profile's Preferences.
write_profile() {
  local dir=$1 plan=$2 prefs="$VIVALDI_DIR/$1/Preferences"
  local tmp
  tmp=$(mktemp "$prefs.XXXXXX")
  cp -p "$prefs" "$prefs.bak-$(date +%Y%m%d-%H%M%S)"
  jq -c --arg dir "$dir" --argjson plan "$plan" '
    reduce ($plan[] | select(.outcome == "copy") | {setting} + (.targets[] | select(.dir == $dir))) as $c
      (.; ($c.setting | split(".")) as $path
          | if $c.value == null then delpaths([$path]) else setpath($path; $c.value) end)
  ' "$prefs" >"$tmp"
  mv "$tmp" "$prefs"
}

sync() {
  local from="" prefer="" dry_run=false
  while (($#)); do
    case $1 in
      --from) from=${2:?--from needs a profile name}; shift 2 ;;
      --prefer) prefer=${2:?--prefer needs a profile name}; shift 2 ;;
      --dry-run) dry_run=true; shift ;;
      -h | --help) usage ;;
      *) die "unknown option: $1" ;;
    esac
  done

  if ! $dry_run && pgrep -xq Vivaldi; then
    die "quit Vivaldi first: it overwrites Preferences on exit"
  fi

  local profiles snapshot=null
  profiles=$(read_profiles | jq -s .)
  [[ -f $STATE_FILE ]] && snapshot=$(<"$STATE_FILE")

  if [[ $snapshot == null && -z $from ]]; then
    echo "No snapshot from an earlier sync: pick the profile to copy settings from."
    from=$(pick_profile "$(jq -c '.[]' <<<"$profiles")")
  fi
  for name in "$from" "$prefer"; do
    [[ -z $name ]] || jq -e --arg n "$name" 'any(.name == $n)' <<<"$profiles" >/dev/null ||
      die "no profile named '$name'"
  done

  local plan
  plan=$(jq -cn --argjson profiles "$profiles" --argjson snapshot "$snapshot" \
    --arg from "$from" --arg prefer "$prefer" \
    '{profiles: $profiles, snapshot: $snapshot,
      from: (if $from == "" then null else $from end),
      prefer: (if $prefer == "" then null else $prefer end)}' |
    jq -c --argjson pinned "$PINNED" --argjson ignored "$IGNORED" "$PLAN" --jsonargs "$SETTINGS")

  jq -r "$SHOW_CHANGES"'
    .[] | select(.outcome == "copy")
    | .targets |= map(select(.changes != []))
    | select(.targets != [])
    | "\(.setting): \(if .source == [] then "last sync" else .source | join(", ") end)"
      + " -> \(.targets | map(.name) | join(", "))",
      (.targets | show_changes)' <<<"$plan"

  if jq -e 'any(.outcome == "conflict")' <<<"$plan" >/dev/null; then
    echo
    jq -r "$SHOW_CHANGES"'
      .[] | select(.outcome == "conflict")
      | "conflict: \(.setting) changed in \(.changed | map(.name) | join(" and "))",
        (.changed | show_changes)' <<<"$plan"
    die "nothing written: rerun with --prefer NAME to pick the winning profile"
  fi

  if jq -e 'all(.outcome == "synced" or (.outcome == "copy" and all(.targets[]; .changes == [])))' \
    <<<"$plan" >/dev/null; then
    echo "All profiles are in sync."
  fi
  $dry_run && return

  local dir
  jq -r '[.[] | select(.outcome == "copy") | .targets[].dir] | unique | .[]' <<<"$plan" |
    while IFS= read -r dir; do
      write_profile "$dir" "$plan"
    done

  mkdir -p "$(dirname "$STATE_FILE")"
  jq -n --argjson profiles "$profiles" --argjson plan "$plan" '
    {profiles: ($profiles | map(.dir)),
     values: ($plan | map({key: .setting, value: .value}) | from_entries)}
  ' >"$STATE_FILE"
}

case ${1:-} in
  sync) shift; sync "$@" ;;
  show) shift; show "$@" ;;
  -h | --help) usage ;;
  *) usage 1 ;;
esac
