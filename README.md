# niximiuz

Nix framework for building and publishing content for the
[iximiuz-labs](https://labs.iximiuz.com) platform.

Four layers, each usable on its own:

- **Core** (`./lib/core`), low-level primitives that emit the platform
  output contract (manifest.yaml layout, index.md frontmatter,
  `$out/content/...` file shapes). Plus yaml/image/resolve/utils/check
  helpers.
- **Content** (`./lib/content`), authoring SDK on top of core. Adds
  environments (see [Environments](#environments)), access control,
  markdown templating (rendered during evaluation, see
  [Templates](#templates)), and builders that build one entry for one
  environment. This is the higher-level interface authors work against.
- **Loaders** (`./lib/loaders`), directory-convention readers. Walk a
  repository laid out as `manifest.nix` + optional `bake.nix` / `vars.nix`
  sidecars, and feed entries into the content builders.
- **Entrypoint** (`default.nix`), `mkContentPipeline` wires all three
  layers together with iximiuz-standard repo conventions (amd64-only
  platforms, ubuntu rootfs default, `live` + `staging` environments and pull
  request previews, content-addressed `${registry}/${path}:${hash}` image
  tags).

## Usage

A content repository's whole flake, for a repository in the standard
layout (`playgrounds/<name>/manifest.nix`, `tutorials/<name>/manifest.nix`,
..., with optional `bake.nix` / `vars.nix` sidecars next to each
playground):

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    bake.url = "github:sagikazarmark/nix-docker-bake";
    niximiuz.url = "github:sagikazarmark/niximiuz";  # example URL
    niximiuz.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs = { nixpkgs, bake, niximiuz, ... }:
    niximiuz.mkFlake {
      inherit nixpkgs;
      bake = bake.lib;
      root = ./.;
      registry = "ghcr.io/you/your-labs";
      # Any other mkContentPipeline argument (vars, environments, data,
      # extraManifestLibExtensions, ...), and optionally `systems`.
    };
}
```

That gives, for every system:

- `packages.<system>.<kind>-<entry>-<environment>` and `bake-<module>`
  ([`mkPackages`](#flake-outputs)).
- `legacyPackages.<system>.preview { id; include; }` and `.workspace { ... }`:
  the on-demand environments, `<kind>-<entry>` derivations (see
  [Environments](#environments)).
- `legacyPackages.<system>.fingerprints`: a JSON map of every entry to a
  hash of what it publishes. Compare two revisions' to find the entries
  to preview or release.
- `checks.<system>`: every package, so `nix flake check` builds every entry.
- `devShells.<system>.default`: the tools publishing takes (labctl, just,
  jq, yq). labctl is its release binary, `labctl-bin` from
  [labx](https://github.com/sagikazarmark/labx), so the shell downloads it
  rather than building it. docker (with buildx) and git come from the host.

For a complete runnable repository, see `./example`.

### A devenv shell instead

Building content stays in the flake, but the shell can come from
[devenv](https://devenv.sh), with the same tools as the flake's dev shell:

```yaml
# devenv.yaml
inputs:
  niximiuz:
    url: github:sagikazarmark/niximiuz  # example URL
    inputs:
      nixpkgs:
        follows: nixpkgs
    # niximiuz's overlay provides labctl-bin, the module's default labctl.
    overlays:
      - default
imports:
  - niximiuz/devenv
```

```nix
# devenv.nix
{ pkgs, ... }:
{
  niximiuz.enable = true;
  # Optional: publish with another labctl, such as one built from source.
  # niximiuz.labctl.package = pkgs.labctl;
}
```

### Composing the pipeline yourself

For arguments that depend on `pkgs`, other outputs or another naming
scheme, call `mkContentPipeline` and the projections directly:

```nix
{
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    bake.url = "github:sagikazarmark/nix-docker-bake";
    niximiuz.url = "github:sagikazarmark/niximiuz";  # example URL
  };

  outputs = { self, nixpkgs, bake, niximiuz, ... }:
    let
      system = "aarch64-darwin";
      pkgs = nixpkgs.legacyPackages.${system};

      content = niximiuz.mkContentPipeline {
        inherit pkgs;
        bake = bake.lib;
        root = ./.;
        registry = "ghcr.io/you/your-labs";
        vars = {
          # Threaded into bake moduleArgs.
          kubeVersion = "v1.34.0";
        };
        # Optional: extend the manifest-side `lib` namespace. niximiuz
        # injects `lib.hashedCover` by default; add repo-specific helpers
        # here instead of threading them through `extraManifestArgs`.
        # extraManifestLibExtensions = _name: _path: _env: final: prev: {
        #   mkDefaultMachine = ...;
        # };
        # Optional: per-entry data exposed to templates as `@data.<key>@`.
        # Called with `{ bakeScope }` curried in so the wiring can reach
        # module passthru / sibling vars.nix. Compose
        # `lib.loaders.content.mkEntryData` if the `@data.bake.*@`
        # convention fits; otherwise return whatever shape your templates
        # want.
        # data = { bakeScope }: name: path: { ... };
      };
    in {
      # Nested surface: `content.<kind>.<entry>.<environment>` and
      # `content.bakeFiles.<module>`. Useful for custom projections
      # or if you want to expose a different naming scheme.
      inherit (content) bakeScope bakeFiles playgrounds tutorials challenges trainings courses;

      # Flat projection: `packages.<system>.<kind>-<entry>-<environment>`
      # and `packages.<system>.bake-<module>`. Ready for `nix build`
      # and `nix flake check`.
      packages.${system} = niximiuz.mkPackages { inherit pkgs content; };

      # Previews and workspaces, which packages can't enumerate. See
      # [Environments](#environments).
      legacyPackages.${system} = {
        preview = args: niximiuz.mkEnvironmentPackages { inherit pkgs; content = content.preview args; };
        workspace = args: niximiuz.mkEnvironmentPackages { inherit pkgs; content = content.workspace args; };

        # JSON map of every entry to a hash of what it publishes: compare
        # two revisions' to find the entries to preview or release.
        fingerprints = niximiuz.mkFingerprints { inherit pkgs content; };
      };
    };
}
```

## Flake outputs

| Output | Signature | Notes |
| --- | --- | --- |
| `lib.core` | `{ pkgs }: → core // { content = ... }` | Core primitives + content layer as `.content`. |
| `lib.content` | `{ pkgs }: → content` | Content layer on its own (no core attached). |
| `lib.loaders` | `{ bake, content }` | Directory-walk helpers. No `pkgs` at this layer. |
| `lib.flake` | `{ pkgs }: → { flatten, flattenEnvironment, wrapPaths, mkPackages, mkFingerprints }` | Flake-output shaping. Flatten nested content into `packages.<system>.*`. |
| `mkFlake` | `{ nixpkgs, systems ? <4 systems>, ... }: → { packages, legacyPackages, checks, devShells }` | A content repository's whole flake; the rest of the arguments go to `mkContentPipeline` (without `pkgs`). See [Usage](#usage). |
| `mkContentPipeline` | `{ pkgs, bake, root, registry, ... }: → { bakeScope, bakeFiles, environments, forEnvironment, preview, playgrounds, tutorials, challenges, trainings, courses, vendors }` | Top-level entrypoint. |
| `mkPackages` | `{ pkgs, content }: → { "<kind>-<entry>-<environment>" = drv; "bake-<module>" = drv; ... }` | Shorthand for `lib.flake.mkPackages`. |
| `mkEnvironmentPackages` | `{ pkgs, content }: → { "<kind>-<entry>" = drv; ... }` | The same for one environment's content, such as `content.preview { ... }`. |
| `mkFingerprints` | `{ pkgs, content }: → drv` | Builds a JSON object mapping `"<kind>/<entry>"` to a SHA-256 of what the entry publishes in every named environment. Two revisions' differ exactly for the entries whose output changed. |
| `overlays.default` | [labx](https://github.com/sagikazarmark/labx)'s overlay: `pkgs.labctl-bin` (labctl's release binary), `pkgs.labctl` (built from source) and `pkgs.labx` | For publishing; building content needs no extra tools. |

## Pick the right layer

- **Full preset**: use `mkContentPipeline`. Repo conventions baked in.
- **Custom repo layout**: compose `lib.loaders` + `lib.content` + `lib.core` yourself. See `default.nix` for the reference composition.
- **Custom content shape**: `lib.content` is the most repo-neutral.
  Environments + templates + builders, no directory assumptions. Usable from
  non-standard layouts or even programmatic manifest sources.
- **No opinions at all**: use `lib.core` directly. You get the platform
  output contract and nothing else.

## `mkContentPipeline` knobs

```nix
mkContentPipeline {
  # Required
  pkgs, bake, root, registry,

  # Common
  defaultRoot         = "docker-image://.../rootfs:ubuntu-24-04";   # override if needed
  environments        = { staging = { }; };                          # named environments besides live: { <id> = { accessControl ? null; }; }
  fallbackEnvironment = "staging";                                    # where previews' and workspaces' references to entries they don't include go
  previewAccessControl = { canList = [ "owner" ]; canRead = [ "anyone" ]; canStart = [ "anyone" ]; };
  vars                = { kubeVersion = "..."; ... };                 # moduleArgs passthrough
  data                = { bakeScope }: name: path: { ... };          # per-entry template data (@data.*@); default: empty
  extraImageRoots     = [ ];                                         # extra dirs with bake.nix modules

  # Path overrides (defaults follow the standard layout)
  playgroundsDir, tutorialsDir, challengesDir, trainingsDir,
  coursesDir, templatesDir,

  # Escape hatches
  extraBakeModuleArgs     = {};
  extraBakeLibExtensions  = _final: _prev: {};
  extraManifestLibExtensions = _name: _path: _env: _final: _prev: {}; # repo-specific manifest helpers under `lib`
  extraManifestArgs       = _name: _path: _env: {};                  # repo-specific manifest fields
  extraPostResolve        = { playgrounds = env: resolved: resolved; }; # per-kind manifest defaults, any of playgrounds, tutorials, ... vendors
}
```

## Opinions `mkContentPipeline` bakes in

These are the conventions `mkContentPipeline` bakes in. If yours
differ, compose your own entrypoint from the `content/` and `loaders/`
layers instead of using the preset.

- **Platforms**: `[ "linux/amd64" ]`. Hardcoded, the platform is
  single-arch by design.
- **Tag format**: `lib.tagTarget "path" target` tags the target
  `${registry}/${path}:${hash}`, a hash of everything that goes into the
  build, and sets `passthru.imageRef` for manifests. There is no moving
  tag: images don't depend on the environment, so staging, previews and live
  share them, and releasing to live pushes nothing new.
- **Manifest lib**: every `manifest.nix` gets a `lib` attrset with
  `lib.hashedCover` and `lib.nameOf`; repos extend it with
  `extraManifestLibExtensions`.
- **vars.nix sidecar**: per-entry `vars.nix` overrides (for both bake
  modules and template `@data.bake.*@` data) picked up automatically.

## Environments

An entry is built once per environment: `live`, the named environments
(`staging` by default, what the main branch deploys), and on demand: pull
request previews (`pr-6`) and
private workspaces (`mark`, one person's working copy). The environment
decides what the copy is called and who can see it; the content is the
same.

| | live | staging | preview `pr-6` | workspace `mark` |
| --- | --- | --- | --- | --- |
| name | `foo` | `foo-staging` | `foo-pr-6` | `foo-mark` |
| title | `Foo Bar` | `[STAGING] Foo Bar` | `[PR-6] Foo Bar` | `[MARK] Foo Bar` |
| access | `public = true` opens it up | as authored, or the environment's `accessControl` | anyone with the link, unlisted | as authored |

- **Names** come from the manifest's `name`, or the entry's directory name
  without one. The platform allows 5 to 80 characters; an authored name
  gets 71, so the longest suffix (`-pr-99999`) still fits. Lowercase
  letters, digits and dashes only.
- **Titles** must be 10 to 120 characters on the platform; an authored
  title gets 109, to leave room for `[PR-99999] `. Course module and
  lesson titles are not marked.
- **Access control** comes from the environment: a named environment's
  `accessControl` (see below), `previewAccessControl` for previews, and
  `public = true` in a manifest for the live copy (other environments
  ignore it). Without any, the copy keeps what it has on the platform
  (owner-only for new content). Playgrounds carry it in their manifest
  (under `playground`). Every other kind carries it as
  `$out/.access-control.json`, for publishing to set through the
  platform's API (the example's `just publish` does): `canPreview`
  defaults to `canRead`, a challenge's `canReadSolution` to the owner
  alone, and vendors drop `canStart`.
- **References** to other entries go through `lib.nameOf kind entry` in
  manifests and `{% nameOf "kind" "entry" %}` in pages, which give the
  other entry's name in the same environment:
  `lib.nameOf "playground" "foo"` is `foo-staging` on staging. A preview or
  workspace publishes only the entries it `include`s; references to
  anything else resolve to `fallbackEnvironment` (staging).
- **Collisions** fail evaluation: two entries of a kind with the same
  name, or an entry whose staging name is another entry's name
  (`foo-staging`, derived from `foo`, against a real `foo-staging`).

To share staging with a group of people, give it an access control.
`github:<handle>` names a person; the platform's
[access control docs](https://labs.iximiuz.com/docs/content-authoring/access-control)
list the other forms (`authenticated`, `student:<training>`, ...):

```nix
environments.staging.accessControl =
  let
    team = [ "owner" "github:alice" "github:bob" ];
  in
  {
    canList = [ "owner" ];  # out of listings
    canRead = team;
    canStart = team;
  };
```

Every kind gets the same lists, so a staging tutorial's playground is
startable by everyone who can start the tutorial.

Named environments are packages (`tutorial-foo-staging`). Previews and
workspaces have arbitrary ids, which flake outputs can't enumerate, so
they come from functions,
`content.preview { id = "pr-6"; include = [ { kind = "tutorial"; name = "foo"; } ]; }`
and `content.workspace { ... }`, which differ only in access control.
Expose them as above and build one entry with:

```bash
drv=$(nix eval --raw --impure .#legacyPackages --apply '
  lp: ((lp.${builtins.currentSystem}.preview {
    id = "pr-6";
    include = [ { kind = "tutorial"; name = "foo"; } ];
  }).tutorial-foo).drvPath')
nix build "$drv^out"
```

## Templates

Markdown pages (`index.md`, `solution.md`, a playground's `README.md`,
course pages) are templates. They render while Nix evaluates, as plain
string processing: no build step, no import-from-derivation, and it works
under read-only evaluation (`nix-instantiate --eval`). Mistakes fail
evaluation with the file and the offending markup in the message.

### Data: `@path@`

```markdown
You are on **@env.id@**, reading @manifest.title@ (k8s @data.bake.kubeVersion@).
```

| Root | Value |
| --- | --- |
| `env` | the environment being built: `env.id` (`live`, `staging`, `pr-6`, ...), `env.isLive` |
| `manifest` | the entry's resolved manifest (camelCase keys, as in `manifest.nix`); on a lesson page, the lesson's |
| `data` | what the pipeline's `data` hook returns for the entry |
| `course`, `module` | on course pages: the course's and (modular courses) the module's manifest |
| `args` | inside a partial: its `key="value"` arguments |

Strings, numbers and booleans render as text; anything else is an error,
as is a missing key under a known root. Text whose first segment is not a
root (`user@example.com`, `@types/node@18`) is left alone.

### Functions: `{% ... %}`

```markdown
{% readFileBlock "solution/install.sh" "download" | unindent %}
```

A directive calls a function with literal arguments: double-quoted strings
(`\"` and `\\` escape) and integers. `|` pipes a result into the next
function as its last argument. A bare string renders itself, which is how
to write markup literally: `{% "@env.id@" %}`, `{% "{%" %}`. Nothing else
needs escaping: `{{ .Values.x }}` and `${{ github.ref }}` pass through.

| Function | Result |
| --- | --- |
| `readFile path` | the file's content |
| `readFileLine path n` | line `n` (1-based) |
| `readFileRange path from to` | lines `from` to `to`, inclusive |
| `readFileUntil path n` | lines 1 to `n` |
| `readFileBlock path name` | the lines between `@block:name` and `@endblock` |
| `unindent s` | `s` without the leading spaces its non-blank lines share |
| `trim s` | `s` without surrounding whitespace |
| `trimPrefix prefix s`, `trimSuffix suffix s` | `s` without `prefix` / `suffix` |
| `include name key="value" ...` | the partial `templates/<name>.md`, rendered |
| `nameOf kind entry` | another entry's name in this environment (`mkContentPipeline` only), see [Environments](#environments) |

Paths are relative to the page's directory (a lesson's directory, for
course pages) and cannot leave it. File content is inserted as-is:
`@...@` inside an embedded file is not substituted.

Block markers sit in comments: `# @block:install` ... `# @endblock`.
Blocks may nest or overlap: inside a block only a bare `@endblock` or its
own `@endblock:<name>` closes it, and other blocks' markers are dropped
from the output.

Partials come from the pipeline's `templatesDir` (`_templates/`), then the
entry's `templates/`, then, for lesson pages, the lesson's `templates/`;
a later directory's file wins. A partial's final newline is dropped, so
`{% include %}` works inline. The rendering functions are also available
directly as `content.template.{render,renderFile,partialsFrom}`;
`render` takes extra `functions` the way `mkContentPipeline` adds
`nameOf`.

## Writing a manifest

```nix
# playgrounds/foo/manifest.nix
{ lib, images ? {}, ... }:
{
  name = "foo-playground";   # optional, defaults to the directory name
  title = "Foo Playground";
  public = true;             # the live copy is open to everyone
  playground = {
    machines = [ {
      name = "foo";
      drives = [ { source = images.main.passthru.imageRef; } ];
    } ];
  };
}

# tutorials/foo/manifest.nix
{ lib, ... }:
{
  title = "Getting Started with Foo";
  playground.name = lib.nameOf "playground" "foo";
}
```

Fields available in `manifest.nix`:
- `name` (the entry's directory name), `env` (`{ id, isLive }`), `pkgs`,
  `bakeScope`, always provided by niximiuz.
- `lib`, always provided by niximiuz. Built-ins currently include
  `lib.hashedCover` and `lib.nameOf`; repos add helpers via
  `extraManifestLibExtensions`.
- `images`, when a bake module matches this entry, this is its
  `targets` attrset. Authors reach content-addressed refs via
  `images.<target>.passthru.imageRef`.
- anything you injected in `extraManifestArgs` (personal defaults,
  ...).
