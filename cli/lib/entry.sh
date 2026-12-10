# shellcheck shell=bash

# Entries of the flake in the current directory, as an environment
# pushes them.
#
# live and staging are the flake's named environments: packages
# <kind>-<name>-<env>. Any other environment is built on demand from
# legacyPackages: a preview when NIXIMIUZ_PREVIEW=true, a private
# workspace otherwise, holding the entries NIXIMIUZ_INCLUDE lists (JSON:
# [{"kind": "tutorial", "name": "foo"}, ...], default: this entry).

# entry_check KIND NAME: fail unless NAME can name an entry, so it is safe
# in a flake attribute path.
entry_check() {
  if [[ ! "$2" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
    echo "error: invalid $1 name: $2" >&2
    return 1
  fi
}

# entries_eval ENV ENTRIES APPLY: apply APPLY, a Nix function, to the
# derivation of every entry ENTRIES lists (JSON [{kind, name}, ...]) in
# ENV and print the results as a JSON array, in the same order: null for
# an entry the flake doesn't have. One evaluation for them all; nothing
# is built. An on-demand environment holds NIXIMIUZ_INCLUDE, else
# ENTRIES.
entries_eval() {
  local env=$1 entries=$2 apply=$3 build=named include=

  case "$env" in
    live | staging) ;;
    *)
      build=workspace
      if [[ "${NIXIMIUZ_PREVIEW:-}" == true ]]; then
        build=preview
      fi
      include="${NIXIMIUZ_INCLUDE:-$entries}"
      ;;
  esac

  # Values go through the environment, not spliced into the expression.
  ENTRY_BUILD="$build" ENTRY_ENV="$env" ENTRY_INCLUDE="${include:-[]}" ENTRY_ENTRIES="$entries" \
    nix eval --json --impure --no-write-lock-file .#. --apply "
      flake:
      let
        getEnv = builtins.getEnv;
        build = getEnv \"ENTRY_BUILD\";
        env = getEnv \"ENTRY_ENV\";
        packages =
          if build == \"named\" then
            flake.packages.@system@
          else
            flake.legacyPackages.@system@.\${build} {
              id = env;
              include = builtins.fromJSON (getEnv \"ENTRY_INCLUDE\");
            };
        attr = e: if build == \"named\" then \"\${e.kind}-\${e.name}-\${env}\" else \"\${e.kind}-\${e.name}\";
      in
      map (e: if packages ? \${attr e} then ($apply) packages.\${attr e} else null)
        (builtins.fromJSON (getEnv \"ENTRY_ENTRIES\"))
    "
}

# entry_eval KIND NAME ENV APPLY: apply APPLY, a Nix function, to the
# entry's derivation in ENV and print the result as JSON. Evaluates only:
# nothing is built. Fails when the flake has no such entry. An on-demand
# environment holds NIXIMIUZ_INCLUDE, else this entry.
entry_eval() {
  local kind=$1 name=$2 env=$3 apply=$4 result
  entry_check "$kind" "$name" || return 1

  result=$(entries_eval "$env" "$(jq -nc --arg kind "$kind" --arg name "$name" '[{kind: $kind, name: $name}]')" "$apply") || return 1
  result=$(jq -c '.[0]' <<<"$result")
  if [[ "$result" == null ]]; then
    echo "error: no $kind $name in $env" >&2
    return 1
  fi
  printf '%s\n' "$result"
}
