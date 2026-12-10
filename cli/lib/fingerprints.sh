# shellcheck shell=bash

# The fingerprints of the flake in the current directory at a git
# revision: {"<kind>/<name>": "<sha256>", ...}. Fails when the revision
# doesn't exist or its fingerprints don't build.
fingerprints() {
  local top dir rev out
  top=$(git rev-parse --show-toplevel)
  dir=$(git rev-parse --show-prefix)
  dir="${dir%/}"
  rev=$(git rev-parse --verify --quiet "$1^{commit}") || return 1
  out=$(nix build --no-link --print-out-paths \
    "git+file://$top?rev=$rev${dir:+&dir=$dir}#legacyPackages.@system@.fingerprints") || return 1
  cat "$out"
}
