# shellcheck shell=bash disable=SC2154

# @cmd Build an entry and its images, and push nothing.
#
# What `push` builds, without logging in to anything: CI checks pull
# requests from forks with it, which get no secrets.
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Entry name (its directory)
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment (default: staging): live, staging, a workspace or a preview id
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
check() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-staging} out
  env_preview "$env"

  echo "==> Building $kind $name in $env" >&2
  out=$(content_build "$kind" "$name" "$env")
  echo "==> Building images" >&2
  content_bake "$out"
}
