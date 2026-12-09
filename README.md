# niximiuz

Nix framework for building and publishing content for the
[iximiuz-labs](https://labs.iximiuz.com) platform.

Four layers, each usable on its own:

- **Core** (`./lib/core`), low-level primitives that emit the platform
  output contract (manifest.yaml layout, index.md frontmatter,
  `$out/content/...` file shapes). Plus yaml/image/resolve/utils/check
  helpers.
- **Content** (`./lib/content`), authoring SDK on top of core. Adds
  channels, access control, markdown templating (rendered during
  evaluation, see [Templates](#templates)), and channel-iterating
  builders. This is the higher-level interface authors
  work against.
- **Loaders** (`./lib/loaders`), directory-convention readers. Walk a
  repository laid out as `manifest.nix` + optional `bake.nix` / `vars.nix`
  sidecars, and feed entries into the content builders.
- **Entrypoint** (`default.nix`), `mkContentPipeline` wires all three
  layers together with iximiuz-standard repo conventions (amd64-only
  platforms, ubuntu rootfs default, `live`+extras channel convention,
  `${registry}/${path}:${channel}` moving-tag format).

## Usage

As a flake input:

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
          # Threaded into bake moduleArgs for every channel.
          kubeVersion = "v1.34.0";
        };
        # Optional: extend the manifest-side `lib` namespace. niximiuz
        # injects `lib.hashedCover` by default; add repo-specific helpers
        # here instead of threading them through `extraManifestArgs`.
        # extraManifestLibExtensions = _name: _path: _channel: final: prev: {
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
      # Nested surface: `content.<kind>.<entry>.<channel>` and
      # `content.bakeFiles.<entry>.<channel>`. Useful for custom projections
      # or if you want to expose a different naming scheme.
      inherit (content) bakeScope bakeFiles playgrounds tutorials challenges trainings courses;

      # Flat projection: `packages.<system>.<kind>-<entry>-<channel>` and
      # `packages.<system>.bake-<entry>-<channel>`. Ready for `nix build`
      # and `nix flake check`.
      packages.${system} = niximiuz.mkPackages { inherit pkgs content; };
    };
}
```

That assumes your repo follows the standard layout:
`playgrounds/<name>/manifest.nix`, `tutorials/<name>/manifest.nix`, etc.,
and optional `bake.nix` / `vars.nix` sidecars next to each playground.
For a complete runnable flake, see `./example/flake.nix`.

## Flake outputs

| Output | Signature | Notes |
| --- | --- | --- |
| `lib.core` | `{ pkgs }: → core // { content = ... }` | Core primitives + content layer as `.content`. |
| `lib.content` | `{ pkgs }: → content` | Content layer on its own (no core attached). |
| `lib.loaders` | `{ bake, content }` | Directory-walk helpers. No `pkgs` at this layer. |
| `lib.flake` | `{ pkgs }: → { flatten, wrapPaths, mkPackages }` | Flake-output shaping. Flatten nested content into `packages.<system>.*`. |
| `mkContentPipeline` | `{ pkgs, bake, root, registry, ... }: → { bakeScope, bakeFiles, playgrounds, tutorials, challenges, trainings, courses }` | Top-level entrypoint. |
| `mkPackages` | `{ pkgs, content }: → { "<kind>-<entry>-<channel>" = drv; ... }` | Shorthand for `lib.flake.mkPackages`. |
| `overlays.default` | overlay providing `pkgs.labctl` | For publishing; building content needs no extra tools. |
| `packages.*.labctl` | CLI tool | Apply via the overlay or reference directly. |

## Pick the right layer

- **Full preset**: use `mkContentPipeline`. Repo conventions baked in.
- **Custom repo layout**: compose `lib.loaders` + `lib.content` + `lib.core` yourself. See `default.nix` for the reference composition.
- **Custom content shape**: `lib.content` is the most repo-neutral.
  Channels + templates + builders, no directory assumptions. Usable from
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
  channels            = [ "dev" ];                                   # extra channels; "live" is always present
  vars                = { kubeVersion = "..."; ... };                 # moduleArgs passthrough
  data                = { bakeScope }: name: path: { ... };          # per-entry template data (@data.*@); default: empty
  extraImageRoots     = [ ];                                         # extra dirs with bake.nix modules

  # Path overrides (defaults follow the standard layout)
  playgroundsDir, tutorialsDir, challengesDir, trainingsDir,
  coursesDir, templatesDir,

  # Escape hatches
  extraBakeModuleArgs     = _channel: {};
  extraBakeLibExtensions  = _channel: _final: _prev: {};
  extraManifestLibExtensions = _name: _path: _channel: _final: _prev: {}; # repo-specific manifest helpers under `lib`
  extraManifestArgs       = _name: _path: _channel: {};                  # repo-specific manifest fields
}
```

## Opinions `mkContentPipeline` bakes in

These are the conventions `mkContentPipeline` bakes in. If yours
differ, compose your own entrypoint from the `content/` and `loaders/`
layers instead of using the preset.

- **Platforms**: `[ "linux/amd64" ]`. Hardcoded, the platform is
  single-arch by design.
- **Tag format**: `lib.tag channel "path"` produces
  `${registry}/${path}:${channel}`. `lib.tagTarget channel "path" target`
  adds that as the companion moving tag alongside the content-addressed
  hash tag.
- **Manifest lib**: every `manifest.nix` gets a `lib` attrset with
  `lib.hashedCover`; repos extend it with `extraManifestLibExtensions`.
- **vars.nix sidecar**: per-entry `vars.nix` overrides (for both bake
  modules and template `@data.bake.*@` data) picked up automatically.

## Templates

Markdown pages (`index.md`, `solution.md`, a playground's `README.md`,
course pages) are templates. They render while Nix evaluates, as plain
string processing: no build step, no import-from-derivation, and it works
under read-only evaluation (`nix-instantiate --eval`). Mistakes fail
evaluation with the file and the offending markup in the message.

### Data: `@path@`

```markdown
You are on **@channel@**, reading @manifest.title@ (k8s @data.bake.kubeVersion@).
```

| Root | Value |
| --- | --- |
| `channel` | the channel being built |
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
to write markup literally: `{% "@channel@" %}`, `{% "{%" %}`. Nothing else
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
directly as `content.template.{render,renderFile,partialsFrom}`.

## Writing a manifest

```nix
# playgrounds/foo/manifest.nix
{ name, channel ? null, registry, defaultRoot, pkgs, lib, images ? {}, ... }:
{
  inherit name;
  title = "Foo";
  channels = {
    live = { name = "foo"; public = true; };
    dev  = { name = "foo.dev"; };
  };
  playground = if channel == null then { } else {
    machines = [ {
      name = "foo";
      drives = [ { source = images.main.passthru.imageRef; } ];
    } ];
  };
}
```

Fields available in `manifest.nix`:
- `name`, `channel`, `pkgs`, `bakeScope`, always provided by niximiuz.
- `lib`, always provided by niximiuz. Built-ins currently include
  `lib.hashedCover`; repos add helpers via `extraManifestLibExtensions`.
- `images`, when a bake module matches this entry, this is its
  `targets` attrset. Authors reach content-addressed refs via
  `images.<target>.passthru.imageRef`.
- anything you injected in `extraManifestArgs` (pinDigest, personal
  defaults, ...).
