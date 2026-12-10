# shellcheck shell=bash disable=SC2154

# @cmd Remove content from iximiuz Labs, if it exists.
#
# NAME is the content's name on the platform: any content, live
# included. Removing content that doesn't exist succeeds: labctl's
# remove does. Needs labctl logged in, as a session that has expired
# falls back to anonymous without an error.
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Content name on iximiuz Labs
lab::remove() {
  local kind=$argc_kind name=$argc_name
  platform_check_name "$kind" "$name"

  platform_require_login

  echo "Removing $kind $name" >&2
  case "$kind" in
    playground) labctl playground remove --force "$name" >/dev/null ;;
    *) labctl content remove --force "$kind" "$name" >/dev/null ;;
  esac
}
