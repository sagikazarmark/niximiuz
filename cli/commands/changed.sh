# shellcheck shell=bash disable=SC2154

# @cmd Print the content changed between two git revisions.
#
# Compares the flake's `fingerprints` at the two revisions, not which
# files changed. An entry changes in two ways, which can come together:
#
#   content  what it would push: anything it is built from, shared
#            files, entries it refers to, the framework and flake
#            inputs included
#   source   any file in the entry directory or external source trees
#            used in named environments, including solvers and tests
#
# The base is the merge base of the two revisions; an empty base, or one
# whose fingerprints don't build, means everything changed both ways. A
# revision from before the source fingerprint has none: its entries'
# sources count as changed. Only committed changes count.
#
# A table by default; -o json prints a JSON array of {kind, name,
# content, source} (booleans), [] when nothing changed. --content lists
# only entries whose content changed: what to deploy.
# @option -o --output[=table|json] <FORMAT>  Output format
# @flag --content  Only entries whose content (what they push) changed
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

  # A fingerprint from before the source one is the content hash alone.
  jq -nc --argjson old "$old" --argjson new "$new" --arg only_content "${argc_content:-0}" '
    def both: if type == "string" then {content: ., source: null} else . // {} end;
    [$new
      | to_entries[]
      | ($old[.key] | both) as $was
      | (.value | both) as $now
      | {
          key,
          content: ($was.content != $now.content),
          source: ($was.source != $now.source or $now.source == null)
        }
      | select(.content or (.source and $only_content != "1"))
      | (.key | split("/")) as $id
      | {kind: $id[0], name: $id[1], content, source}]
    | sort_by(.kind, .name)
  ' | print_entries "$argc_output" "No content changed"
}
