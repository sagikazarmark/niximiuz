# shellcheck shell=bash

# require_writable ENV: fail unless commands may write to ENV: one is
# chosen, and it is not live or staging outside CI (GitHub Actions sets
# CI=true).
require_writable() {
  local env=$1

  if [[ -z "$env" ]]; then
    echo "error: no environment to push to: pass --env, or set NIXIMIUZ_ENV to your workspace (export NIXIMIUZ_ENV=mark)" >&2
    return 1
  fi

  case "$env" in
    live | staging)
      if [[ "${CI:-}" != true ]]; then
        echo "error: only CI pushes to $env. Push to your workspace instead, or run with CI=true if you really mean it." >&2
        return 1
      fi
      ;;
  esac
}

# env_preview ENV: apply --preview (bound to NIXIMIUZ_PREVIEW): ENV is a
# preview, which live and staging can't be. Exports NIXIMIUZ_PREVIEW=true
# for what reads the flake, or unsets it.
env_preview() {
  local env=$1
  if [[ "${argc_preview:-0}" != 1 ]]; then
    unset NIXIMIUZ_PREVIEW
    return
  fi
  case "$env" in
    live | staging)
      echo "error: $env is not a preview: --preview (NIXIMIUZ_PREVIEW) is for an on-demand environment, such as pr-12" >&2
      return 1
      ;;
  esac
  export NIXIMIUZ_PREVIEW=true
}
