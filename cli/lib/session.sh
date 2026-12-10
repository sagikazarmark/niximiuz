# shellcheck shell=bash disable=SC2034

# Sessions of an entry on iximiuz Labs, as the caller (labctl logged
# in): started, tested and stopped through labctl. A playground runs any
# number of sessions; a tutorial or a challenge one per user; a course
# one per lesson per user.
#
# Functions here don't rely on `set -e`: they run where bash ignores it
# (a condition, a `||` list), so every step checks for itself.

# session_entry KIND NAME ENV: read what sessions of the entry need into
# globals:
#   session_slug      its name on the platform, in ENV
#   session_src       its source directory (tests, solvers)
#   session_manifest  a playground's manifest (JSON)
#   session_content   a course's built content: the one entry built, to
#                     read its lessons
session_entry() {
  local kind=$1 name=$2 env=$3 entry out
  session_src="$PWD/${kind}s/$name"
  case "$kind" in
    playground)
      entry=$(entry_eval "$kind" "$name" "$env" 'drv: { name = drv.contentName; inherit (drv) manifest; }') || return
      session_manifest=$(jq -c .manifest <<<"$entry") || return
      ;;
    course)
      entry=$(entry_eval "$kind" "$name" "$env" 'drv: { name = drv.contentName; inherit (drv) drvPath; }') || return
      out=$(nix build --no-link --print-out-paths "$(jq -r .drvPath <<<"$entry")^out") || return
      session_content="$out/content"
      ;;
    *)
      entry=$(entry_eval "$kind" "$name" "$env" 'drv: { name = drv.contentName; }') || return
      ;;
  esac
  session_slug=$(jq -r .name <<<"$entry")
}

# session_front EXPR FILE: query a page's front matter.
session_front() {
  yq --front-matter=extract -r "$1" "$2"
}

# session_target KIND NAME: split NAME into the entry, session_name, and
# for a course a path into it, session_path: a module or a lesson
# directory (module/lesson in a modular course, lesson in a simple one).
# Fails on a path into anything but a course.
session_target() {
  local kind=$1 name=$2
  session_name=${name%%/*}
  session_path=
  if [[ "$name" == */* ]]; then
    session_path=${name#*/}
    if [[ "$kind" != course ]]; then
      echo "error: a $kind has no lessons: name it without a path, not $name" >&2
      return 1
    fi
    if [[ ! "$session_path" =~ ^[A-Za-z0-9][A-Za-z0-9._-]*(/[A-Za-z0-9][A-Za-z0-9._-]*)?$ ]]; then
      echo "error: invalid path into course $session_name: $session_path (a module, a lesson, or module/lesson)" >&2
      return 1
    fi
  fi
  entry_check "$kind" "$session_name"
}

# session_position DIR: DIR's 1-based position among its sibling
# directories with a 00-index.md (modules, or lessons), in name order: the
# order the course shows them in.
session_position() {
  local dir=$1 index n=0
  for index in "$(dirname "$dir")"/*/00-index.md; do
    n=$((n + 1))
    if [[ "$(dirname "$index")" == "$dir" ]]; then
      echo "$n"
      return
    fi
  done
}

# session_lessons [PATH]: print the course's lessons with a playground
# (session_entry first), every one or those under PATH (session_target),
# one per line, tab-separated: the lesson's path in the course, its name
# and title on the platform, its source directory, its number in the
# course (2.1: the first lesson of the second module; 2 in a simple
# course), and its module's name on the platform (empty in a simple
# course, so last). Fails when PATH is no module or
# lesson of the course, or a lesson without a playground.
session_lessons() {
  local path=${1:-} index rel lesson title module number lesson_src found=0
  local indexes
  indexes=$(find "$session_content" -mindepth 2 -name 00-index.md | sort) || return

  while IFS= read -r index; do
    [[ -n "$index" ]] || continue
    [[ "$(session_front .kind "$index")" == lesson ]] || continue
    [[ -n "$(session_front '.playground.name // ""' "$index")" ]] || continue

    # The output mirrors the source tree, minus lessons/ and modules/.
    rel=$(dirname "${index#"$session_content/"}")
    [[ -z "$path" || "$rel" == "$path" || "$rel" == "$path"/* ]] || continue

    lesson=$(session_front .name "$index")
    title=$(session_front '.title // ""' "$index")
    title=${title:-$lesson}
    module=
    number=$(session_position "$session_content/$rel")
    if [[ "$rel" == */* ]]; then
      module=$(session_front .name "$session_content/${rel%%/*}/00-index.md")
      number="$(session_position "$session_content/${rel%%/*}").$number"
      lesson_src="$session_src/modules/$rel"
    else
      lesson_src="$session_src/lessons/$rel"
    fi
    found=$((found + 1))
    printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$rel" "$lesson" "$title" "$lesson_src" "$number" "$module"
  done <<<"$indexes"

  if [[ -n "$path" ]] && ((found == 0)); then
    if [[ ! -f "$session_content/$path/00-index.md" ]]; then
      echo "error: course $session_name has no module or lesson $path" >&2
      return 1
    fi
    if [[ "$(session_front .kind "$session_content/$path/00-index.md")" == lesson ]]; then
      echo "error: lesson $path of course $session_name has no playground" >&2
      return 1
    fi
  fi
}

# session_retry_not_found COMMAND...: run COMMAND, retrying "not found"
# for up to 10 minutes. The platform's course learning endpoints
# (enrolling, starting a lesson) look courses up through a cache that
# lags behind for a few minutes after a course is created, and differs
# between servers. Keeps the command's stdout; reads its stderr.
session_retry_not_found() {
  local err attempt
  err=$(mktemp)
  for attempt in $(seq 1 40); do
    if "$@" 2>"$err"; then
      rm -f "$err"
      return 0
    fi
    grep -q "not found" "$err" || break
    echo "Course not found yet, retrying in 15s ($attempt/40)" >&2
    sleep 15
  done
  cat "$err" >&2
  rm -f "$err"
  return 1
}

# session_enroll: enroll the caller in the course (session_entry first),
# as opening it on the website does: lessons start only for someone
# enrolled. A new course (a preview) has no one enrolled. Succeeds when
# enrolled already.
session_enroll() {
  local err
  err=$(labctl api "/courses/$session_slug/learning" --method POST --silent 2>&1) ||
    [[ "$err" == *"already enrolled"* ]] ||
    {
      printf '%s\n' "$err" >&2
      return 1
    }
}

# session_tiers: the tiers to test as, one per line: premium, then free
# unless NIXIMIUZ_FREE_TIER=false turns the free tier off.
session_tiers() {
  echo premium
  if [[ "${NIXIMIUZ_FREE_TIER:-true}" != false ]]; then
    echo free
  fi
}

# session_tier_check TIER: fail unless TIER is one session_tiers gives.
session_tier_check() {
  if ! session_tiers | grep -qx -- "$1"; then
    echo "error: the $1 tier is turned off (NIXIMIUZ_FREE_TIER=false)" >&2
    return 1
  fi
}

# session_start KIND TIER OPEN [LESSON MODULE]: start a session of the
# entry (session_entry first; a course's lesson after session_enroll)
# and print its play ID. A tutorial's, challenge's or lesson's running
# session is stopped first: there is one per user. OPEN=true opens it in
# the browser. labctl's own output goes to stderr.
session_start() {
  local kind=$1 tier=$2 open=$3 lesson=${4:-} module=${5:-} play
  local args=()
  if [[ "$tier" == free ]]; then
    args+=(--as-free-tier-user)
  fi

  case "$kind" in
    playground)
      if [[ "$open" == true ]]; then
        args+=(--open)
      fi
      play=$(labctl playground start -q ${args[@]+"${args[@]}"} "$session_slug") || return
      ;;

    tutorial | challenge)
      if [[ "$open" != true ]]; then
        args+=(--no-open)
      fi
      labctl "$kind" stop "$session_slug" >/dev/null 2>&1 || true
      labctl "$kind" start ${args[@]+"${args[@]}"} --no-ssh "$session_slug" >&2 || return
      play=$(platform_get "$kind" "$session_slug" | jq -r '.play.id // empty') || return
      ;;

    course)
      local lesson_args=()
      if [[ -n "$module" ]]; then
        lesson_args+=(--module "$module")
      fi
      if [[ "$open" != true ]]; then
        args+=(--no-open)
      fi
      labctl course stop ${lesson_args[@]+"${lesson_args[@]}"} "$session_slug" "$lesson" >/dev/null 2>&1 || true
      play=$(session_retry_not_found labctl course start -q ${args[@]+"${args[@]}"} ${lesson_args[@]+"${lesson_args[@]}"} --no-ssh "$session_slug" "$lesson") || return
      ;;
  esac

  if [[ -z "$play" ]]; then
    echo "error: started $kind $session_slug, but found no session" >&2
    return 1
  fi
  printf '%s\n' "$play"
}

# session_stop KIND PLAY [LESSON MODULE]: stop a session: destroy a
# playground's PLAY; stop the caller's session of a tutorial, a
# challenge or a course's LESSON (there is one).
session_stop() {
  local kind=$1 play=$2 lesson=${3:-} module=${4:-}
  case "$kind" in
    playground) labctl playground destroy "$play" >&2 ;;
    tutorial | challenge) labctl "$kind" stop "$session_slug" >&2 ;;
    course)
      local lesson_args=()
      if [[ -n "$module" ]]; then
        lesson_args+=(--module "$module")
      fi
      labctl course stop ${lesson_args[@]+"${lesson_args[@]}"} "$session_slug" "$lesson" >&2
      ;;
  esac
}

# session_solve SOLVER PLAY: run a solver against a session, then wait
# for its tasks to pass.
session_solve() {
  local solver=$1 play=$2
  if [[ ! -f "$solver" ]]; then
    echo "No solver at $solver: the session started, nothing else to check" >&2
    return
  fi
  "$solver" "$play" || return
  labctl playground tasks "$play" --wait --fail-fast --timeout 120s
}

# session_test KIND PLAY [LESSON_SRC]: run the entry's tests against a
# running session (session_entry first):
#   playground  tests/run.sh with the play ID (for tests that need
#               several machines), else tests.sh over `labctl ssh`, on
#               the machine of the first terminal tab, as its default user
#   tutorial,   the solver, solution/run.sh, then wait for the
#   challenge   manifest's tasks to pass
#   course      the same, with the lesson's solver (in LESSON_SRC)
# Without tests or a solver, only that the session started.
session_test() {
  local kind=$1 play=$2 lesson_src=${3:-}
  case "$kind" in
    playground)
      if [[ -f "$session_src/tests/run.sh" ]]; then
        "$session_src/tests/run.sh" "$play"
      elif [[ -f "$session_src/tests.sh" ]]; then
        local machine
        machine=$(jq -r '[(.playground.tabs // [])[] | select(.kind == "terminal") | .machine][0] // .playground.machines[0].name' <<<"$session_manifest") || return
        labctl ssh --machine "$machine" "$play" <"$session_src/tests.sh"
      else
        echo "No tests at $session_src/tests/run.sh or $session_src/tests.sh: the session started, nothing else to check" >&2
      fi
      ;;
    tutorial | challenge) session_solve "$session_src/solution/run.sh" "$play" ;;
    course) session_solve "$lesson_src/solution/run.sh" "$play" ;;
  esac
}
