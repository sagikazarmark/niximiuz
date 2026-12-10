# shellcheck shell=bash disable=SC2154

# @cmd Test an entry against iximiuz Labs: start a session, test it, stop it.
#
# Tests what ENV has on the platform: push first. Needs labctl logged in
# with `labctl auth login`, which generates the SSH key `labctl ssh`
# needs (solvers, tests.sh).
#
# A playground's test is tests/run.sh, run with the session's play ID,
# else tests.sh over `labctl ssh` on the machine of its first terminal
# tab. A tutorial's or challenge's is its solver, solution/run.sh, run
# with the play ID, then a wait for the manifest's tasks to pass. A
# course's is the same for every lesson with a playground, after
# enrolling in the course if needed: NAME/MODULE, NAME/MODULE/LESSON (or
# NAME/LESSON in a simple course) tests the lessons under that path.
# Without tests or a solver, only that the session starts. Vendors and
# trainings have nothing to test.
#
# With --play, tests a session that is running already (from `start`),
# and neither starts nor stops it: a course's takes the path to its
# lesson. With --debug, a session that fails its test is left running to
# inspect.
# @arg kind![playground|tutorial|challenge|course|training|vendor]  Content kind
# @arg name!  Entry name (its directory), or a path into a course: COURSE/MODULE/LESSON
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment (default: staging): live, staging, a workspace or a preview id
# @option --tier[=premium|free] <TIER>  Start sessions as a premium or a free tier user
# @option --play <ID>  Test this running session instead
# @flag --debug  On failure, leave the session running to inspect
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
# @env NIXIMIUZ_FREE_TIER  false: the content has no free tier: --tier free is refused
test() {
  local kind=$argc_kind name=$argc_name env=${argc_env:-staging}
  env_preview "$env"
  local tier=$argc_tier play=${argc_play:-} debug=${argc_debug:-0}

  session_tier_check "$tier"
  session_target "$kind" "$name"
  case "$kind" in
    training | vendor)
      echo "Nothing to test for a $kind" >&2
      return
      ;;
  esac

  platform_require_login
  session_entry "$kind" "$session_name" "$env"

  if [[ "$kind" != course ]]; then
    if [[ -n "$play" ]]; then
      session_test "$kind" "$play"
    else
      test_session "$kind" "$name" "$env" "$tier" "$debug"
    fi
    return
  fi

  local lessons
  lessons=$(session_lessons "$session_path")
  if [[ -z "$lessons" ]]; then
    echo "No lessons with a playground in course $name: nothing to test" >&2
    return
  fi

  if [[ -n "$play" ]]; then
    if [[ "$(wc -l <<<"$lessons")" -ne 1 ]]; then
      echo "error: --play tests one lesson's session: name the lesson ($session_name/MODULE/LESSON)" >&2
      return 1
    fi
    session_test course "$play" "$(cut -f4 <<<"$lessons")"
    return
  fi

  echo "==> Enrolling in $session_slug" >&2
  session_retry_not_found session_enroll

  local rel lesson lesson_src module
  while IFS=$'\t' read -r rel lesson _ lesson_src _ module; do
    echo "==> Lesson $rel" >&2
    # Not the loop's stdin: that holds the remaining lessons.
    test_session course "$session_name/$rel" "$env" "$tier" "$debug" "$lesson" "$module" "$lesson_src" </dev/null
  done <<<"$lessons"
}

# test_session KIND NAME ENV TIER DEBUG [LESSON MODULE LESSON_SRC]:
# start a session, test it and stop it, unless DEBUG=1 and the test
# failed. Stops it on an interrupt too. NAME is what to name it by in
# messages: a lesson's path for a course.
test_session() {
  local kind=$1 name=$2 env=$3 tier=$4 debug=$5 lesson=${6:-} module=${7:-} lesson_src=${8:-}
  local play rc=0

  play=$(session_start "$kind" "$tier" false "$lesson" "$module")
  echo "Started session $play" >&2

  trap 'session_stop "$kind" "$play" "$lesson" "$module"; exit 130' INT TERM
  session_test "$kind" "$play" "$lesson_src" || rc=$?
  trap - INT TERM

  if ((rc != 0)) && [[ "$debug" == 1 ]]; then
    echo "Test failed: left session $play running (--debug)." >&2
    echo "  Test it again: niximiuz test $kind $name --env $env${NIXIMIUZ_PREVIEW:+ --preview} --play $play" >&2
    echo "  Stop it:       niximiuz stop $kind $name --env $env${NIXIMIUZ_PREVIEW:+ --preview}" >&2
    return "$rc"
  fi

  session_stop "$kind" "$play" "$lesson" "$module"
  return "$rc"
}
