# shellcheck shell=bash disable=SC2154

# @cmd Print the tests `test` runs, a CI job each: playgrounds, tutorials, challenges, course lessons.
#
# For every entry of the flake, every entry of KIND, one entry (KIND
# NAME), the lessons under a path into a course (course
# COURSE/MODULE/LESSON), or the entries --entries lists. Courses are
# built in ENV to read their lessons; vendors and trainings have no
# tests. Each test is a session on the platform.
#
# A test per tier: premium, then free unless NIXIMIUZ_FREE_TIER=false;
# --tier picks one.
#
# A table by default; -o json prints a JSON array of {kind, name, title,
# label, tier}, [] when there are none: a CI matrix, each row a `test
# KIND NAME --tier TIER`, with the title and label (as `entries` prints
# them) to name the job. A lesson's name is its path in the course:
# COURSE/MODULE/LESSON, or COURSE/LESSON in a simple course; its title
# is the course's › its number and own (Course › Lesson 2.1: Title, the
# first lesson of the second module).
# @option -o --output[=table|json] <FORMAT>  Output format
# @option --tier[premium|free] <TIER>  Only tests as this tier
# @option --entries <JSON>  Only these entries: [{kind, name}, ...], as `changed -o json` prints them
# @arg kind[playground|tutorial|challenge|course|training|vendor]  Only entries of this kind
# @arg name  Only this entry, or the lessons under a path into a course: COURSE/MODULE/LESSON
# @option -e --env $NIXIMIUZ_ENV <ENV>  Environment titles and courses are read in (default: staging)
# @flag --preview $NIXIMIUZ_PREVIEW  The environment is a preview (pr-12), not a workspace
# @env NIXIMIUZ_INCLUDE  JSON [{kind, name}, ...]: the entries an on-demand environment holds
# @env NIXIMIUZ_FREE_TIER  false: the content has no free tier: no free tier tests
tests() {
  local kind=${argc_kind:-} name=${argc_name:-} env=${argc_env:-staging}
  env_preview "$env"
  local path='' tiers

  if [[ -n "${argc_tier:-}" ]]; then
    session_tier_check "$argc_tier"
    tiers=$argc_tier
  else
    tiers=$(session_tiers)
  fi
  if [[ -n "$name" ]]; then
    session_target "$kind" "$name"
    name=$session_name path=$session_path
  fi

  local selected titled
  selected=$(select_entries "$kind" "$name" "${argc_entries:-}")
  titled=$(entries_titled "$env" "$(jq -c 'map(select(.kind != "training" and .kind != "vendor"))' <<<"$selected")")

  local rows=() entry e_kind e_name lessons rel lesson_title number
  while IFS= read -r entry; do
    [[ -n "$entry" ]] || continue
    e_kind=$(jq -r .kind <<<"$entry")
    e_name=$(jq -r .name <<<"$entry")
    if [[ "$e_kind" == course ]]; then
      session_name=$e_name
      session_entry course "$e_name" "$env" </dev/null
      lessons=$(session_lessons "$path" </dev/null)
      while IFS=$'\t' read -r rel _ lesson_title _ number _; do
        [[ -n "$rel" ]] || continue
        rows+=("$(jq -c --arg name "$e_name/$rel" --arg lesson "Lesson $number: $lesson_title" '.name = $name | .title += " › " + $lesson' <<<"$entry")")
      done <<<"$lessons"
    else
      rows+=("$entry")
    fi
  done < <(jq -c '.[]' <<<"$titled")

  # Each test on each tier, a test's tiers one after the other.
  printf '%s\n' ${rows[@]+"${rows[@]}"} |
    jq -sc --arg tiers "$tiers" '[.[] | . as $test | $tiers | split("\n")[] | $test + {tier: .}]' |
    print_entries "$argc_output" "No tests"
}
