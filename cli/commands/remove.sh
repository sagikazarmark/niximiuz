# shellcheck shell=bash disable=SC2154

# @cmd Remove an entry from an on-demand environment: a workspace or a preview.
#
# Reads the name the environment gives the entry from the flake, without
# building it, then runs `lab remove` with it. Refuses live and staging,
# even in CI: remove content there by its name with `lab remove`.
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Entry name (its directory)
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment: a workspace or a preview id
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries the environment holds
remove() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-}
  env_preview "$env"

  case "$env" in
    "")
      echo "error: no environment to remove from: pass --env, or set NIXIMIUZ_ENV to your workspace (export NIXIMIUZ_ENV=mark)" >&2
      return 1
      ;;
    live | staging)
      echo "error: refusing to remove $kind $name from $env: remove it by name with \`niximiuz lab remove\` if you really mean it" >&2
      return 1
      ;;
  esac

  local content_name
  content_name=$(entry_eval "$kind" "$name" "$env" 'drv: drv.contentName' | jq -r .)
  "$0" lab remove "$kind" "$content_name"
}
