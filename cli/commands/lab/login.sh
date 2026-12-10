# shellcheck shell=bash

# @cmd Log labctl in with the credentials in IXIMIUZ_SESSION_ID and IXIMIUZ_ACCESS_TOKEN.
#
# What CI does before testing: it also generates the SSH key `labctl ssh`
# needs (solvers, tests.sh). labctl reads those variables itself, but then
# counts as logged in without the key, and refuses to log in: this logs
# in without them in its environment.
# @env IXIMIUZ_SESSION_ID!  Session ID
# @env IXIMIUZ_ACCESS_TOKEN!  Access token
lab::login() {
  local session=$IXIMIUZ_SESSION_ID token=$IXIMIUZ_ACCESS_TOKEN
  (
    unset IXIMIUZ_SESSION_ID IXIMIUZ_ACCESS_TOKEN
    labctl auth login --session-id "$session" --access-token "$token"
  )
}
