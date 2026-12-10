# shellcheck shell=bash

# An entry's content: built, its images baked, pushed to iximiuz Labs,
# and looked up there. Output goes to stderr, so stdout carries only what
# a command prints as its result.

# content_build KIND NAME ENV: build the entry in ENV and print its output
# path.
content_build() {
  local drv
  drv=$(entry_eval "$1" "$2" "$3" 'drv: drv.drvPath' | jq -r .) || return
  nix build --no-link --print-out-paths "$drv^out"
}

# content_bake OUT [ARGS...]: build the images of a built entry with
# docker buildx bake, ARGS passed on (--push pushes them); nothing when it
# has none (no docker-bake.json). On GitHub Actions, each image reads and
# writes the Actions cache, under a scope of its own (its repository,
# without the tag) so images don't evict each other's cache; a failed
# cache write doesn't fail the build. The workflow exposes the cache's URL
# and token (crazy-max/ghaction-github-runtime): buildx run outside an
# action doesn't get them otherwise.
content_bake() {
  local file="$1/docker-bake.json" flags=()
  shift
  if [[ ! -f "$file" ]]; then
    echo "No images" >&2
    return
  fi

  if [[ "${GITHUB_ACTIONS:-}" == true ]]; then
    mapfile -t flags < <(jq -r '
      .target | to_entries[]
      | .key as $target
      | ((.value.tags // [])[0] // $target
          | sub(":[^:/]*$"; "")
          | gsub("[^A-Za-z0-9._-]"; "-")) as $scope
      | "--set=\($target).cache-from=type=gha,scope=\($scope)",
        "--set=\($target).cache-to=type=gha,mode=max,ignore-error=true,scope=\($scope)"
    ' "$file") || return
  fi

  BUILDX_BAKE_ENTITLEMENTS_FS=0 docker buildx bake ${flags[@]+"${flags[@]}"} -f "$file" "$@" >&2
}

# content_create KIND NAME ENV: create the entry in ENV on the platform
# unless it exists, with `lab ensure`: empty, or a playground from its
# manifest and base, read from the flake without building.
content_create() {
  local kind=$1 name=$2 env=$3 entry content_name base
  if [[ "$kind" != playground ]]; then
    content_name=$(entry_eval "$kind" "$name" "$env" 'drv: drv.contentName' | jq -r .) || return
    "$0" lab ensure "$kind" "$content_name"
    return
  fi

  entry=$(entry_eval "$kind" "$name" "$env" 'drv: { name = drv.contentName; inherit (drv) manifest; }') || return
  content_name=$(jq -r .name <<<"$entry")
  base=$(jq -r '.manifest.base // ""' <<<"$entry")
  if [[ -z "$base" ]]; then
    echo "error: playground $name has no base: set one in its manifest (e.g. base = \"flexbox\")" >&2
    return 1
  fi

  # JSON is YAML: labctl reads the manifest from stdin.
  jq .manifest <<<"$entry" | "$0" lab ensure playground "$content_name" --base "$base" --file -
}

# content_push KIND CONTENT_NAME OUT: push a built entry's content to the
# platform, where it exists already. Content other than playgrounds keeps
# no access control in its files: the build hands over what the
# environment gives, if anything, to set through the API the way the web
# UI does. Without it, the platform's access control stays as it is.
content_push() {
  local kind=$1 name=$2 out=$3
  local dir="$out/content"
  if [[ ! -d "$dir" ]]; then
    echo "error: no content/ in $out" >&2
    return 1
  fi

  echo "Pushing $kind $name" >&2
  case "$kind" in
    playground) labctl playground update "$name" --dir "$dir" --force >&2 || return ;;
    *) labctl content push --dir "$dir" --force "$kind" "$name" >&2 || return ;;
  esac

  if [[ -f "$out/.access-control.json" ]]; then
    echo "Setting access control of $name" >&2
    jq -c '{accessControl: .}' "$out/.access-control.json" |
      labctl api "/${kind}s/$name" --method PATCH --input - --silent >&2
  fi
}

# content_url KIND CONTENT_NAME: print the content's page URL on the
# platform; nothing when it isn't there.
content_url() {
  local kind=$1 name=$2 content rc=0
  content=$(platform_get "$kind" "$name") || rc=$?
  case "$rc" in
    0) ;;
    1) return 0 ;;
    *) return "$rc" ;;
  esac

  case "$kind" in
    playground) echo "https://labs.iximiuz.com/playgrounds/$name" ;;
    *) jq -r '.pageUrl // empty' <<<"$content" ;;
  esac
}

# content_show KIND NAME ENV: print the entry in ENV as JSON: kind, name,
# env, its name and title on the platform (contentName, title), and its
# page URL there (url; null when it isn't there).
content_show() {
  local kind=$1 name=$2 env=$3 entry url
  entry=$(entry_eval "$kind" "$name" "$env" 'drv: { contentName = drv.contentName; title = drv.contentTitle; }') || return
  url=$(content_url "$kind" "$(jq -r .contentName <<<"$entry")") || return
  jq --arg kind "$kind" --arg name "$name" --arg env "$env" --arg url "$url" \
    '{kind: $kind, name: $name, env: $env} + . + {url: (if $url == "" then null else $url end)}' <<<"$entry"
}
