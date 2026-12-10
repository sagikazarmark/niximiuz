# shellcheck shell=bash

# Print a JSON array of entries ({kind, name}, maybe title and tier, or
# content and source as `changed` gives them) from stdin in a format:
#
#   table  KIND and NAME columns, then TITLE and TIER, or CHANGED (what
#          changed: content, source), when entries have them;
#          nothing on stdout when there are no entries, the message
#          (default: No entries) on stderr instead
#   json   the array, on one line ([] when there are no entries)
print_entries() {
  local format=$1 empty=${2:-No entries} entries
  entries=$(cat)

  case "$format" in
    json)
      jq -c . <<<"$entries"
      ;;
    table)
      if jq -e 'length == 0' <<<"$entries" >/dev/null; then
        echo "$empty" >&2
        return
      fi
      jq -r '
        map(if has("content") then .changed = ([if .content then "content" else empty end, if .source then "source" else empty end] | join(", ")) else . end)
        | . as $entries
        | (["kind", "name", "title", "tier", "changed"] | map(select(. as $key | IN("kind", "name") or any($entries[]; has($key))))) as $keys
        | [$keys | map(ascii_upcase)] + map([.[$keys[]] // ""])
        | (transpose | map(map(length) | max)) as $width
        | .[]
        | [to_entries[] | .value + " " * ($width[.key] - (.value | length) + 3)]
        | join("")
        | sub(" +$"; "")
      ' <<<"$entries"
      ;;
  esac
}

# list_entries: print every entry of the flake in the current directory
# as a JSON array of {kind, name}, by kind then name, from its
# `legacyPackages.<system>.entries`: evaluated, nothing built.
list_entries() {
  nix eval --json --no-write-lock-file ".#legacyPackages.@system@.entries"
}

# select_entries KIND NAME ENTRIES: print the flake's entries as a JSON
# array of {kind, name}: those ENTRIES lists (JSON, as `changed -o json`
# prints it), or else of KIND (every kind when empty), or else the one
# NAME. Fails on an entry the flake doesn't have.
select_entries() {
  local kind=$1 name=$2 entries=$3 all selected unknown

  if [[ -n "$entries" && -n "$kind" ]]; then
    echo "error: pass --entries or KIND [NAME], not both" >&2
    return 1
  fi

  all=$(list_entries) || return

  if [[ -n "$entries" ]]; then
    if ! jq -e 'type == "array" and all(.[]; (.kind | type) == "string" and (.name | type) == "string")' <<<"$entries" >/dev/null 2>&1; then
      echo "error: --entries is not a JSON array of {kind, name}: $entries" >&2
      return 1
    fi
    selected=$(jq -c 'unique_by([.kind, .name]) | map({kind, name})' <<<"$entries")
  else
    selected=$(jq -c --arg kind "$kind" --arg name "$name" \
      'map(select(($kind == "" or .kind == $kind) and ($name == "" or .name == $name)))' <<<"$all")
    if [[ -n "$name" && "$selected" == "[]" ]]; then
      echo "error: no $kind $name" >&2
      return 1
    fi
  fi

  unknown=$(jq -r --argjson all "$all" '.[] | select(. as $e | $all | index([$e]) | not) | "\(.kind) \(.name)"' <<<"$selected")
  if [[ -n "$unknown" ]]; then
    echo "error: no such entries: $(paste -sd, - <<<"$unknown")" >&2
    return 1
  fi
  printf '%s\n' "$selected"
}

# entries_titled ENV ENTRIES: ENTRIES (JSON [{kind, name}, ...]) with each
# entry's title as ENV shows it ([STAGING] Foo) and its kind as a label
# (Tutorial), to name CI jobs by. One evaluation for them all.
entries_titled() {
  local env=$1 entries=$2
  entries_eval "$env" "$entries" 'drv: drv.contentTitle' |
    jq -c --argjson entries "$entries" '
      [$entries, .] | transpose
      | map(.[0] + {title: (.[1] // .[0].name), label: ((.[0].kind[:1] | ascii_upcase) + .[0].kind[1:])})
    '
}
