#!/usr/bin/env bash
# The niximiuz command line: what every command shares. The build appends
# lib/*.sh, then commands/*.sh, then argc's entry point, and turns the
# result into a standalone script. argc (https://github.com/sigoden/argc)
# reads the @ comments: they make the argument parsing, the help and the
# argc_* variables.
# shellcheck disable=SC2154
set -euo pipefail

# @describe Work with a niximiuz content repository: one whose flake comes from mkFlake.
#
# Commands run against the flake in the current directory, or in the one -C names.
# @meta version @version@
# @option -C --flake=. <DIR>  The content repository's flake directory

# Before any command: into the flake's directory. Not for `lab` commands,
# which don't use the flake: their relative paths stay the caller's.
_argc_before() {
  case "$argc__fn" in
    lab::*) return ;;
  esac
  if ! cd "$argc_flake" 2>/dev/null; then
    echo "error: no directory $argc_flake" >&2
    exit 1
  fi
}
