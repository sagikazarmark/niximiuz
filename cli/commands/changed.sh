# shellcheck shell=bash disable=SC2154

# @cmd Print the content changed between two git revisions.
#
# Compares what each entry builds at the two revisions (the flake's
# `fingerprints`), not which files changed: an entry counts when anything
# it is built from changed what it would push, the framework and flake
# inputs included. The base is the merge base of the two revisions; an
# empty base, or one whose fingerprints don't build, means everything.
# Only committed changes count.
#
# A table by default; -o json prints a JSON array of {kind, name}, [] when
# nothing changed.
# @option -o --output[=table|json] <FORMAT>  Output format
# @arg base  Base revision (empty: everything)
# @arg head=HEAD  Head revision
changed() {
  local new old merge_base
  new=$(fingerprints "$argc_head")
  old='{}'

  if [[ -n "${argc_base:-}" ]]; then
    if ! merge_base=$(git merge-base "$argc_base" "$argc_head") || ! old=$(fingerprints "$merge_base"); then
      echo "No usable base at $argc_base (no merge base with $argc_head, or no fingerprints): treating all content as changed" >&2
      old='{}'
    fi
  fi

  jq -nc --argjson old "$old" --argjson new "$new" '
    [$new
      | to_entries[]
      | select($old[.key] != .value)
      | .key
      | split("/")
      | {kind: .[0], name: .[1]}]
    | sort_by(.kind, .name)
  ' | print_entries "$argc_output" "No content changed"
}
