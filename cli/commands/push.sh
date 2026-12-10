# shellcheck shell=bash disable=SC2154

# @cmd Push an entry to an environment on iximiuz Labs: its images and its content.
#
# Builds the entry in ENV, builds and pushes its images (docker buildx
# bake) if it has any, and pushes its content, and its access control if
# the environment sets any. The entry must exist on the platform already:
# --create creates it first when it doesn't (the first push to an
# environment), empty, or a playground from its manifest. Writing to live
# or staging needs CI=true. Needs labctl logged in, and docker with
# buildx for images.
#
# --preview pushes a preview (pr-12): anyone with the link, out of
# listings. References to the entries NIXIMIUZ_INCLUDE lists resolve to
# their previews, to staging otherwise.
#
# Prints the entry's page URL, or with -o json what `show` prints.
# Progress goes to stderr.
# @arg kind![playground|tutorial|challenge|training|course|vendor]  Content kind
# @arg name!  Entry name (its directory)
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment: live, staging, a workspace or a preview id
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @flag --create  Create the entry on the platform if it doesn't exist
# @option -o --output[=url|json] <FORMAT>  Output format: the page URL, or what `show` prints
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
push() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-} create=${argc_create:-0}
  require_writable "$env"
  env_preview "$env"
  platform_require_login

  local content_name rc=0
  content_name=$(entry_eval "$kind" "$name" "$env" 'drv: drv.contentName' | jq -r .)
  if [[ "$create" != 1 ]]; then
    platform_get "$kind" "$content_name" >/dev/null || rc=$?
    case "$rc" in
      0) ;;
      1)
        echo "error: $kind $content_name doesn't exist on iximiuz Labs: pass --create to create it" >&2
        return 1
        ;;
      *) return "$rc" ;;
    esac
  fi

  local out
  echo "==> Building $kind $name in $env" >&2
  out=$(content_build "$kind" "$name" "$env")
  echo "==> Building and pushing images" >&2
  content_bake "$out" --push

  echo "==> Pushing content" >&2
  if [[ "$create" == 1 ]]; then
    content_create "$kind" "$name" "$env"
  fi
  content_push "$kind" "$content_name" "$out"

  local shown
  shown=$(content_show "$kind" "$name" "$env")
  case "$argc_output" in
    json) printf '%s\n' "$shown" ;;
    *) jq -r '.url // .contentName' <<<"$shown" ;;
  esac
}
