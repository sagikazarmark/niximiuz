# shellcheck shell=bash disable=SC2154

# @cmd Print the flake's entries, with their titles in ENV.
#
# Every entry, KIND's, or the entries --entries lists, from the flake's
# `entries` output, with each one's title as ENV shows it ([STAGING] Foo)
# and its kind as a label (Tutorial): evaluated, nothing built. A table
# by default; -o json prints a JSON array of {kind, name, title, label},
# to name CI jobs by.
# @option -o --output[=table|json] <FORMAT>  Output format
# @option --entries <JSON>  Only these entries: [{kind, name}, ...], as `changed -o json` prints them
# @arg kind[playground|tutorial|challenge|course|training|vendor]  Only entries of this kind
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment for titles (default: staging)
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
entries() {
  local env=${argc_env:-staging} selected
  env_preview "$env"
  selected=$(select_entries "${argc_kind:-}" "" "${argc_entries:-}")
  entries_titled "$env" "$selected" | print_entries "$argc_output" "No entries"
}
