# shellcheck shell=bash disable=SC2154

# @cmd Start a session of an entry on iximiuz Labs and print its play ID.
#
# A session of what ENV has on the platform, to work in or to run `test
# --play` against; stop it with `stop`. A tutorial's, challenge's or
# lesson's running session is stopped first: there is one per user. A
# course's session is a lesson's: name it COURSE/MODULE/LESSON (or
# COURSE/LESSON in a simple course); starting it enrolls in the course if
# needed. Needs labctl logged in.
# @arg kind![playground|tutorial|challenge|course]  Content kind
# @arg name!  Entry name (its directory), or a course lesson: COURSE/MODULE/LESSON
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment (default: staging): live, staging, a workspace or a preview id
# @option --tier[=premium|free] <TIER>  Start it as a premium or a free tier user
# @flag --open  Open it in the browser
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
# @env NIXIMIUZ_FREE_TIER  false: the content has no free tier: --tier free is refused
start() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-staging} open=false
  env_preview "$env"
  if [[ "${argc_open:-0}" == 1 ]]; then
    open=true
  fi

  session_tier_check "$argc_tier"
  session_target "$kind" "$name"
  if [[ "$kind" == course && -z "$session_path" ]]; then
    echo "error: a course has a session per lesson: name one ($name/MODULE/LESSON, or $name/LESSON)" >&2
    return 1
  fi

  platform_require_login
  session_entry "$kind" "$session_name" "$env"

  local lesson='' module=''
  if [[ "$kind" == course ]]; then
    local lessons
    lessons=$(session_lessons "$session_path")
    if [[ -z "$lessons" || "$(wc -l <<<"$lessons")" -ne 1 ]]; then
      echo "error: $session_path of course $session_name is not one lesson with a playground: name one ($name/LESSON)" >&2
      return 1
    fi
    lesson=$(cut -f2 <<<"$lessons")
    module=$(cut -f5 <<<"$lessons")
    session_retry_not_found session_enroll
  fi
  session_start "$kind" "$argc_tier" "$open" "$lesson" "$module"
}
