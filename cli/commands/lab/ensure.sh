# shellcheck shell=bash disable=SC2154

# @cmd Create content on iximiuz Labs unless it exists.
#
# NAME is the content's name on the platform. A playground needs --base,
# and is created from --file (a manifest; - reads stdin), else from the
# base's own manifest, access control included. Other kinds are created
# empty. Needs labctl logged in, and stops on any error looking the
# content up but "not found".
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Content name on iximiuz Labs
# @option --base <PLAYGROUND>  Base playground (playgrounds only, required)
# @option --file <FILE>  Manifest to create the playground from; - reads stdin (playgrounds only)
lab::ensure() {
  local kind=$argc_kind name=$argc_name base=${argc_base:-} file=${argc_file:-}
  platform_check_name "$kind" "$name"

  if [[ "$kind" == playground ]]; then
    if [[ -z "$base" ]]; then
      echo "error: a playground needs --base" >&2
      return 1
    fi
  elif [[ -n "$base" || -n "$file" ]]; then
    echo "error: --base and --file are for playgrounds only" >&2
    return 1
  fi

  platform_require_login

  local rc=0
  platform_get "$kind" "$name" >/dev/null || rc=$?
  case "$rc" in
    0)
      echo "$kind $name exists" >&2
      return
      ;;
    1) ;;
    *) return "$rc" ;;
  esac

  echo "Creating $kind $name" >&2
  case "$kind" in
    playground)
      labctl playground create --quiet --base "$base" ${file:+--file "$file"} "$name" >/dev/null
      ;;
    *)
      # create pulls sample files unless something exists at --dir (it
      # only stats it): /dev/null always does.
      labctl content create --no-open --quiet --dir /dev/null "$kind" "$name" >/dev/null
      ;;
  esac
}
