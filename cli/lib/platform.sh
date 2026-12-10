# shellcheck shell=bash

# The iximiuz Labs platform, through labctl.

# platform_check_name KIND NAME: fail unless NAME can name content on
# the platform, so it is safe in an API path.
platform_check_name() {
  if [[ ! "$2" =~ ^[a-z0-9][a-z0-9-]*$ ]]; then
    echo "error: invalid $1 name: $2" >&2
    return 1
  fi
}

# platform_require_login: fail unless labctl is logged in. With missing or
# expired credentials labctl goes on anonymously, and content it can't
# see then looks like content that doesn't exist. `labctl auth whoami`
# exits 0 either way, but prints the user only when the session is valid
# (the API's /auth/me says anonymous even then).
platform_require_login() {
  local me err
  err=$(mktemp)
  if ! me=$(labctl auth whoami 2>"$err") || ! grep -q '^userId:' <<<"$me"; then
    echo "error: labctl is not logged in: $(cat "$err")" >&2
    rm -f "$err"
    return 1
  fi
  rm -f "$err"
}

# platform_get KIND NAME: print the content as the API returns it (JSON).
# Returns 1 when it doesn't exist, 2 on any other error (labctl's
# message on stderr). Fetched by name: listings leave out content the
# platform considers incomplete (a course without a category, say),
# which still exists and can't be created again.
platform_get() {
  local kind=$1 name=$2 out err
  err=$(mktemp)
  if out=$(labctl api "/${kind}s/${name}" 2>"$err"); then
    rm -f "$err"
    printf '%s\n' "$out"
    return 0
  fi

  # labctl reports a 404 as "not found" and has no other way to tell it.
  if grep -q "not found" "$err"; then
    rm -f "$err"
    return 1
  fi
  cat "$err" >&2
  rm -f "$err"
  return 2
}
