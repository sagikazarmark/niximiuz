# shellcheck shell=bash disable=SC2154

# @cmd Stop your sessions of an entry on iximiuz Labs.
#
# Destroys every session of a playground; stops your session of a
# tutorial, a challenge, or every lesson of a course under NAME
# (COURSE, COURSE/MODULE or COURSE/MODULE/LESSON). Stopping what isn't
# running succeeds. Vendors and trainings have no sessions. Needs labctl
# logged in.
# @arg kind![playground|tutorial|challenge|course|training|vendor]  Content kind
# @arg name!  Entry name (its directory), or a path into a course: COURSE/MODULE/LESSON
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment (default: staging): live, staging, a workspace or a preview id
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
stop() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-staging}
  env_preview "$env"

  session_target "$kind" "$name"
  case "$kind" in
    training | vendor) return ;;
  esac

  platform_require_login
  session_entry "$kind" "$session_name" "$env"

  case "$kind" in
    playground)
      local plays play
      plays=$(labctl playground list -q --filter "playground=$session_slug")
      for play in $plays; do
        session_stop playground "$play"
      done
      ;;
    tutorial | challenge) session_stop "$kind" "" ;;
    course)
      local lessons lesson module
      lessons=$(session_lessons "$session_path")
      while IFS=$'\t' read -r _ lesson _ _ _ module; do
        [[ -n "$lesson" ]] || continue
        session_stop course "" "$lesson" "$module" </dev/null
      done <<<"$lessons"
      ;;
  esac
}
