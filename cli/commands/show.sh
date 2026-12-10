# shellcheck shell=bash disable=SC2154

# @cmd Print an entry as an environment has it, on iximiuz Labs: JSON.
#
# Its kind and name, the environment, its name and title on the platform
# (contentName, title: read from the flake, nothing built), and its page
# URL there (url: null when it isn't there). Needs labctl logged in:
# content it can't see looks missing otherwise.
#
#   niximiuz show tutorial foo --env staging | jq -r .url
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Entry name (its directory)
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment (default: staging): live, staging, a workspace or a preview id
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
show() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-staging}
  env_preview "$env"
  platform_require_login
  content_show "$kind" "$name" "$env"
}
