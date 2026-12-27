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
  repository laid out as `manifest.nix` or [an explicit `default.nix`](#explicit-content-builders)
  with optional `bake.nix` / `vars.nix` sidecars, and feed entries into the content builders.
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
      # Any other mkContentPipeline argument (vars, environments,
      # contentOverlay, ...), and optionally `systems`.
    };
}
```

That gives, for every system:

- `packages.<system>.<kind>-<entry>-<environment>` and `bake-<module>`
  ([`mkPackages`](#flake-outputs)). Each entry's derivation has
  `contentName` and `contentTitle`, its name and title on the platform
  in that environment (`[STAGING] Foo`), and a playground's has
  `manifest`, what its manifest.yaml holds: `nix eval` reads them
  without building.
- `packages.<system>.niximiuz`: the [command line](#command-line) of
  the niximiuz the flake locks, so it always matches the library that
  builds the content. CI needs only Nix: `nix build .#niximiuz`.
- `legacyPackages.<system>.preview { id; }` and `.workspace { id; }`:
  the on-demand environments, `<kind>-<entry>` derivations (see
  [Environments](#environments)).
- `legacyPackages.<system>.entries`: every entry, as a list of
  `{ kind; name; }`, evaluated without building anything. The command
  line lists entries from it.
- `legacyPackages.<system>.fingerprints`: a JSON map of every entry to
  two hashes: `content`, of what it pushes, and `source`, of its entry
  and external source directories (solvers and tests included). Compare two revisions' to find
  the entries to preview (either changed) or release (content changed).
  Each entry's derivation carries its source directory as
  `contentSource`.
- `checks.<system>`: every package plus `content-names`, so `nix flake check`
  builds every entry and checks for duplicate platform names.
- `devShells.<system>.default`: the tools pushing takes (the niximiuz
  command line, labctl, just, jq, yq). labctl is its release binary, `labctl-bin` from
  [labx](https://github.com/sagikazarmark/labx), so the shell downloads it
  rather than building it. docker (with buildx), git and nix come from the host.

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
    # niximiuz's overlay provides niximiuz and labctl-bin, the module's default labctl.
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
  # Optional: push with another labctl, such as one built from source.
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
        # Optional: expose @data.entry@ in Markdown for every entry.
        # contentOverlay = _final: prev: {
        #   data = prev.data // { entry = prev.name; };
        # };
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

        # Every entry, as [{ kind; name; }]: what the command line lists.
        entries = niximiuz.mkEntries { inherit pkgs content; };

        # JSON map of every entry to hashes of what it pushes and of its
        # source: compare two revisions' to find the entries to preview
        # or release.
        fingerprints = niximiuz.mkFingerprints { inherit pkgs content; };
      };
    };
}
```

## Command line

`niximiuz` works with a content repository whose flake comes from
`mkFlake`, or has the same outputs. The
dev shells have it; elsewhere, `nix run github:sagikazarmark/niximiuz --`.
It runs against the flake in the current directory, or in the one `-C`
names.

```bash
niximiuz --help
niximiuz changed main HEAD              # KIND / NAME table
niximiuz changed -o json main HEAD      # [{"kind":"tutorial","name":"foo"}, ...]
niximiuz -C example changed "" HEAD     # every entry
niximiuz check tutorial foo             # build it and its images, push nothing
export NIXIMIUZ_ENV=mark                # or --env mark on each command
niximiuz push tutorial foo --create     # push it to workspace mark, creating it the first time
niximiuz show tutorial foo              # its name, title and page URL there: JSON
niximiuz test tutorial foo              # start a session, run its solver, stop it
niximiuz start tutorial foo             # start a session, print its play ID
niximiuz test tutorial foo --play ID    # test that session, leave it running
niximiuz stop tutorial foo              # stop your session
niximiuz remove tutorial foo            # remove it from the workspace
niximiuz push tutorial foo --env pr-6 --preview --create   # a preview
niximiuz test course foo/basics/intro --env staging   # only that lesson (foo/basics: that module's lessons)
niximiuz entries                        # every entry, with its title on staging
niximiuz tests -o json course           # one row per course lesson with a playground: a CI matrix
niximiuz lab ensure tutorial foo-bar    # create tutorial foo-bar on iximiuz Labs, unless it exists
niximiuz lab remove tutorial foo-bar    # remove it, if it exists
```

`niximiuz changed [BASE] [HEAD]` prints the entries that changed
between the merge base of the two revisions and `HEAD`, by comparing
their fingerprints, and how: `content` (what it pushes) and `source`
(any file in the entry or its external `source` trees, including tests and solvers). `--content`
lists only content changes: what to deploy. An empty base, or one whose
fingerprints don't build, means every entry, both ways; a revision from
before the source fingerprint counts every source as changed. Only
committed changes count. It prints a table, or with `-o json` a JSON
array of `{kind, name, content, source}` (`[]` when nothing changed) for
scripts and CI.

Commands that work with an entry take its environment as `-e, --env`,
else `$NIXIMIUZ_ENV`: `push` and `remove` need one, the others
default to staging. An environment other than live and staging is a
workspace, or a preview with `--preview` (or `NIXIMIUZ_PREVIEW=true`).
They read the entry from the flake without building it where they can:
its `contentName` and `contentTitle` and, for a playground, its
`manifest`.

`niximiuz check KIND NAME` builds an entry and its images (`docker
buildx bake`), and pushes nothing: CI checks pull requests from forks
with it. `niximiuz push KIND NAME` builds it, builds and pushes its
images, and pushes its content to the platform, and its access control
if the environment sets any (`.access-control.json`). The entry must
exist there: `--create` creates it first when it doesn't (empty, or a
playground from its manifest and `base`, with `niximiuz lab ensure`),
so a typo doesn't. Live and staging need `CI=true`. It prints the
entry's page URL, or with `-o json` what `show` prints; progress goes to
stderr. On GitHub Actions, images use the Actions cache, one scope per
image: the workflow exposes the cache's URL and token
(`crazy-max/ghaction-github-runtime`). `niximiuz show KIND NAME` prints
the entry as JSON: `kind`, `name`, `env`, `contentName`, `title` and
`url`, its page on the platform (`null` when it isn't there).

`niximiuz remove KIND NAME` removes an entry from a workspace or a
preview, if it is there, with `niximiuz lab remove`. It refuses live and
staging, CI or not.

In `test`, `start`, `stop` and `tests`, `NAME` can be a path into a
course: `COURSE/MODULE` for a module's lessons, `COURSE/MODULE/LESSON`
for one (`COURSE/LESSON` in a simple course, which has no modules). The
parts are directory names, as in the source tree. `start` and `test
--play` take a path to one lesson. Commands about whole entries
(`check`, `push`, `show`, `remove`) take a plain name.

`niximiuz test KIND NAME` starts a session of what the environment has on
the platform, tests it and stops it: a playground with `tests/run.sh` or
`tests.sh`, a tutorial or a challenge with its solver
(`solution/run.sh`) and its tasks, a course the same way per lesson
with a playground. `--tier free` starts it as a free tier user, unless
`NIXIMIUZ_FREE_TIER=false` says the content has no free tier. `--debug`
leaves a session that fails its test running to inspect. `--play ID`
tests a running session instead, without starting or stopping it:
`niximiuz start KIND NAME` starts one and prints its play ID,
`niximiuz stop KIND NAME` stops your sessions of the entry. All three
need labctl
logged in with `labctl auth login` (or `niximiuz lab login`), which
generates the SSH key tests use.

`niximiuz entries [KIND]` lists the flake's entries (from
`legacyPackages.entries`), or those `--entries` names, with each one's
title as the environment shows it (`[PR-6] Foo`) and its kind as a label
(`Tutorial`): evaluated, nothing built. Use it to go through every
entry (`changed "" HEAD` lists the same but builds them all), or with
`-o json` to name CI jobs by title.

`niximiuz tests [KIND [NAME]]` lists what `test` runs, one test
(one session on the platform) per row: a playground, tutorial or
challenge, or a course lesson with a playground (building the course to
read its lessons), on each tier: premium, then free unless
`NIXIMIUZ_FREE_TIER=false`, or the one `--tier` picks. Vendors and
trainings have none. It covers every entry, those of `KIND`, one entry,
the lessons under a course path, or the entries `--entries` names (as
`changed -o json` prints them). With `-o json` it is a CI matrix of
`{kind, name, title, label, tier}`: each row is one `niximiuz test KIND
NAME --tier TIER`, a lesson named by its path, and `title` (as the environment
shows it, `[PR-6] Course › Lesson 2.1: Title` for the first lesson of
the second module) and `label` (the kind,
capitalized) name its job.

`niximiuz lab ...` commands work with iximiuz Labs directly, by the names
content has there, without the flake (`-C` doesn't apply).
`niximiuz lab ensure KIND NAME` creates content unless it exists: empty,
or a playground from `--base` and `--file` (a manifest, `-` for stdin).
`niximiuz lab remove KIND NAME` removes any content by name, live
included; removing content that doesn't exist succeeds, as labctl's
remove does. Both need labctl logged in (labctl otherwise goes on
anonymously, and private content looks missing). `lab ensure` stops on
any error looking the content up but "not found". `niximiuz lab login`
logs labctl in with `$IXIMIUZ_SESSION_ID` and `$IXIMIUZ_ACCESS_TOKEN`,
as CI does: labctl reads those itself, but then has no SSH key for
`labctl ssh` and refuses to log in.

The command line brings the tools it runs, also to the scripts it runs
(solvers, tests): labctl (its release binary), jq and yq. nix and git
come from the host.

The commands are declared in [argc](https://github.com/sigoden/argc)
comments, one file per command in `cli/commands/` (a group's commands in
`cli/commands/<group>/`), with shared helpers in `cli/lib/` and the
global options in `cli/main.sh`. The build
concatenates them and turns the result into a standalone script.

## GitHub workflows

Four shared workflows run a content repository's CI with the command
line, given only Nix: each job builds the flake's `niximiuz`, the
version its `flake.lock` holds. They live in this repository's
`.github/workflows/`, where GitHub requires them, and a content
repository calls each from a short workflow of its own:

| Shared workflow | Caller (trigger) | What it does |
| --- | --- | --- |
| `pull-request.yaml` | Pull request (`pull_request`: opened, synchronize, reopened, closed) | Pushes each changed entry as a preview (`pr-<number>`), tests them, comments the links; removes the previews on close. A fork's PR only builds. |
| `release.yaml` | Release (`push` to the default branch) | Starts one Deploy run per changed entry. |
| `deploy.yaml` | Deploy (`workflow_dispatch`: `kind`, `name`, `ref`, `title`) | Pushes the entry to staging, tests it, waits for approval on the `live` environment, pushes it to live, tests it again. |
| `test.yaml` | Test (`workflow_dispatch`: `env`, `kind`, `name`, `tier`) | Tests content against an environment, one job per test and tier. Pull request and Deploy call it too. |

```yaml
# .github/workflows/pull-request.yaml in a content repository
name: Pull request
on:
  pull_request:
    types: [opened, synchronize, reopened, closed]
permissions:
  contents: read
  packages: write        # the previews' images
  pull-requests: write   # the comment
concurrency:
  group: pull-request-${{ github.event.pull_request.number }}
  cancel-in-progress: true
jobs:
  preview:
    name: Pull request
    uses: sagikazarmark/niximiuz/.github/workflows/pull-request.yaml@<ref>
    secrets:
      IXIMIUZ_SESSION_ID: ${{ secrets.IXIMIUZ_SESSION_ID }}
      IXIMIUZ_ACCESS_TOKEN: ${{ secrets.IXIMIUZ_ACCESS_TOKEN }}
```

Every shared workflow takes `working-directory`, the flake's directory
in the repository, default the root. The example's callers in
`.github/workflows/` (`example-pull-request.yaml`, `example-release.yaml`,
`example-deploy.yaml`, `example-test.yaml`) are the ones to copy: they
call the shared workflows by local path and pass `working-directory:
example`, which a repository with its flake at the root leaves out.
What stays with the caller:

- **Triggers, permissions and concurrency.** A called workflow gets at
  most what its caller grants, and GitHub ignores its `run-name`.
- **Secrets** `IXIMIUZ_SESSION_ID` and `IXIMIUZ_ACCESS_TOKEN`, and the
  repository variable `NIXIMIUZ_FREE_TIER` (`false`: no free tier tests).
- **Environments** `preview`, `staging` and `live`, with required
  reviewers on `live` and both `staging` and `live` limited to the
  default branch.
- **Deploy's inputs:** Release starts the repository's `deploy.yaml`
  (its `deploy-workflow` input; the example's is `example-deploy.yaml`)
  with `kind`, `name`, `ref` and `title`, the entry's label and live
  title (`Course: Observability 101`). The caller declares all four, or
  GitHub refuses the run; it names the run by the title, as a called
  workflow's `run-name` is ignored:
  `run-name: Deploy / ${{ inputs.title || format('{0} / {1}', inputs.kind, inputs.name) }}`.

Pin `<ref>` to the niximiuz version `flake.lock` holds: the workflows
run that version's command line.

## Flake outputs

| Output | Signature | Notes |
| --- | --- | --- |
| `lib.core` | `{ pkgs }: → core // { content = ... }` | Core primitives + content layer as `.content`. |
| `lib.content` | `{ pkgs }: → content` | Content layer on its own (no core attached). |
| `lib.loaders` | `{ bake, content }` | Directory-walk helpers. No `pkgs` at this layer. |
| `lib.flake` | `{ pkgs }: → { flatten, flattenEnvironment, wrapPaths, mkPackages, mkEntries, mkNameCheck, mkFingerprints }` | Flake-output shaping. Flatten nested content into `packages.<system>.*`. |
| `mkFlake` | `{ nixpkgs, systems ? <4 systems>, ... }: → { packages, legacyPackages, checks, devShells }` | A content repository's whole flake; the rest of the arguments go to `mkContentPipeline` (without `pkgs`). See [Usage](#usage). |
| `mkContentPipeline` | `{ pkgs, bake, root, registry, ... }: → { bakeScope, bakeFiles, environments, forEnvironment, preview, playgrounds, tutorials, challenges, trainings, courses, vendors }` | Top-level entrypoint. |
| `mkPackages` | `{ pkgs, content }: → { "<kind>-<entry>-<environment>" = drv; "bake-<module>" = drv; ... }` | Shorthand for `lib.flake.mkPackages`. |
| `mkEnvironmentPackages` | `{ pkgs, content }: → { "<kind>-<entry>" = drv; ... }` | The same for one environment's content, such as `content.preview { ... }`. |
| `mkEntries` | `{ pkgs, content }: → [{ kind, name }]` | Every entry of a content pipeline, kind singular, by kind then name. Evaluates only. |
| `mkFingerprints` | `{ pkgs, content }: → drv` | Builds a JSON object mapping `"<kind>/<entry>"` to `{ content; source; }`: SHA-256s of what the entry pushes in every named environment, and of its entry and source directories. |
| `overlays.default` | `pkgs.niximiuz` (the [command line](#command-line)), plus [labx](https://github.com/sagikazarmark/labx)'s overlay: `pkgs.labctl-bin` (labctl's release binary), `pkgs.labctl` (built from source) and `pkgs.labx` | For pushing; building content needs no extra tools. |
| `packages.<system>.niximiuz` (`default`) | The [command line](#command-line) | `nix run github:sagikazarmark/niximiuz -- --help` |

## Pick the right layer

- **Full preset**: use `mkContentPipeline`. Repo conventions baked in.
- **Custom repo layout**: `lib.loaders.content.mkEntryLoaders` gives you
  one loader per kind. Apply it to a directory to get `{ <entry> = env: drv; }`,
  or use `mkCollectors` with the same options for `dir: env: { <entry> = drv; }`.
  See `default.nix` for how the pipeline uses the entry-first form.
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
  previewAccessControl = { canList = [ "owner" ]; canRead = [ "anyone" ]; canStart = [ "anyone" ]; };
  vars                = { kubeVersion = "..."; ... };                 # shared values passed to bake modules
  extraImageRoots     = [ ];                                         # extra dirs with bake.nix modules; each must exist

  # Path overrides (defaults follow the standard layout)
  playgroundsDir, tutorialsDir, challengesDir, trainingsDir,
  coursesDir, templatesDir,

  # Escape hatches
  extraBakeModuleArgs     = {};                                     # bake-only overrides, after vars
  extraBakeLibExtensions  = _final: _prev: {};                       # bake lib helpers
  contentOverlay          = _final: _prev: {};                       # builders, manifest args, helpers and template data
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
- **Manifest lib**: every `manifest.nix` gets `pkgs.lib` plus
  `lib.hashedCover` and any helpers added by the [content overlay](#content-overlay).
- **Bake arguments**: the module receives the defaults, then `vars`, then
  `extraBakeModuleArgs`. A sibling `vars.nix` overrides that module's
  arguments. Choose which values to expose to templates in `contentOverlay`.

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
  `$out/.access-control.json`, for pushing to set through the
  platform's API (`niximiuz push` does): `canPreview`
  defaults to `canRead`, a challenge's `canReadSolution` to the owner
  alone, and vendors drop `canStart`.
- **References** are explicit platform names. Set `playground.name` to
  the live playground's name, including any suffix assigned by the platform.
  Staging, previews and workspaces keep that value, even if you deploy
  both entries together. Use `@manifest.playground.name@` in Markdown.
- **Collisions** are checked separately by `mkFlake`'s `content-names`
  check. It compares the final names of entries of each kind across all
  named environments, including live. Building an individual entry does
  not evaluate its siblings. On-demand environments are outside this check.

To try a tutorial and playground together, explicitly choose the other
playground in the tutorial's manifest. For example, only `pr-6` uses the
preview playground here:

```nix
{ env, ... }:
{
  title = "Getting Started with Foo";
  playground.name = if env.id == "pr-6" then "foo-playground-pr-6" else "foo-playground";
}
```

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

These lists apply to the staging copies. A tutorial using a live
playground needs that playground to grant access to its readers too.

Named environments are packages (`tutorial-foo-staging`). Previews and
workspaces have arbitrary ids, which flake outputs can't enumerate, so
they come from functions,
`content.preview { id = "pr-6"; }` and `content.workspace { id = "mark"; }`,
which differ only in access control. Select the entries you want from the result.
Expose them as above and build one entry with:

```bash
drv=$(nix eval --raw --impure .#legacyPackages --apply '
  lp: (lp.${builtins.currentSystem}.preview { id = "pr-6"; }).tutorial-foo.drvPath')
nix build "$drv^out"
```

## Templates

Markdown pages (`index.md`, `solution.md`, a playground's `README.md`,
course pages) are templates. They render while Nix evaluates, as plain
string processing: no build step, no import-from-derivation, and it works
under read-only evaluation (`nix-instantiate --eval`). Mistakes fail
evaluation with the file and the offending markup in the message.

For vendors, every top-level `.md` file is a template. `index.md` gets
its frontmatter from `manifest.nix`. Other pages supply their own
frontmatter, which can also use template expressions.

### Data: `@path@`

```markdown
You are on **@env.id@**, reading @manifest.title@ (k8s @data.bake.kubeVersion@).
```

| Root | Value |
| --- | --- |
| `env` | the environment being built: `env.id` (`live`, `staging`, `pr-6`, ...), `env.isLive` |
| `manifest` | the entry's resolved manifest (camelCase keys, as in `manifest.nix`); on a lesson page, the lesson's |
| `data` | the [content overlay](#content-overlay)'s `data` (default `{}`), or the builder's explicit `data` |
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
`render` accepts extra `functions`.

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
{ ... }:
{
  title = "Getting Started with Foo";
  playground.name = "foo-playground";
}
```

Fields available in `manifest.nix`:
- `name` (the entry's directory name), `env` (`{ id, isLive }`), `pkgs`,
  `bakeScope`, always provided by niximiuz.
- `lib`, including Nixpkgs helpers and `lib.hashedCover`.
- `images`, when a bake module matches this entry, this is its
  `targets` attrset. Authors reach content-addressed refs via
  `images.<target>.passthru.imageRef`.
- anything added to `manifestArgs` by the [content overlay](#content-overlay).

## Explicit content builders

Discovery accepts `manifest.nix` and `default.nix` in the same repository.
When both exist in an entry, only `default.nix` runs. For example, adding
this file to an existing tutorial gives the same build as `manifest.nix`
alone:

```nix
# tutorials/getting-started/default.nix
{ mkTutorial, manifestArgs }:
mkTutorial {
  source = ./.;
  manifest = import ./manifest.nix manifestArgs;
}
```

`source = ./.` uses the usual templates, pages and `static/` directory.
An explicit `static` replaces that directory. Omit `source` to supply
the parts directly, for example to package a generated download:

```nix
# tutorials/networking/default.nix
{ mkTutorial, writeText }:
mkTutorial {
  manifest = {
    title = "Networking Basics";
    playground.name = "ubuntu";
  };
  body = ./index.md;  # passed through without template rendering
  static."hosts.txt" = writeText "hosts" "127.0.0.1 localhost\n";
}
```

The pipeline calls `default.nix` once per environment using `callPackage`.
Ask for Nixpkgs packages by name, or for any of the manifest arguments
above. `lib` combines `pkgs.lib` and the manifest helpers (helpers win).
`manifestArgs` is the same set an implicit `manifest.nix` receives.
Nested `callPackage` calls use the same scope; `pkgs.callPackage` uses
the ordinary Nixpkgs scope.

Return the directory's content derivation, using `mkTutorial`,
`mkPlayground`, `mkChallenge`, `mkTraining`, `mkCourse` or `mkVendor`.
The builder supplies the entry name, environment, template defaults and
bake file. Set `manifest.name` to change the published slug. Course
modules and lessons still use `manifest.nix`.

The pipeline reads `contentKind`, `contentBaseName` (before environment
suffixes), `contentName`, `contentTitle` and `contentSource` from the
derivation without building it. Playgrounds also expose `manifest`.
The source fingerprint always covers the discovered directory, even when
the builder takes `body` directly. It also covers each external `source`
directory (`contentRenderSource`) used by a named environment. A change to
unpublished files there triggers preview and testing, but not a release.

## Content overlay

`mkFlake` and `mkContentPipeline` apply `contentOverlay` once per entry
and environment. Both `manifest.nix` and `default.nix` use the resulting
builder. Use `prev` for the builder or values you are extending and
`final` for dependencies that should see the overlay.

```nix
contentOverlay = final: prev: {
  lib = prev.lib // {
    label = name: "${name}-${prev.env.id}";
  };
  manifestArgs = prev.manifestArgs // {
    repoLabel = final.lib.label prev.name;
  };
  data = prev.data // {
    label = final.manifestArgs.repoLabel;  # @data.label@ in Markdown
  };

  # Apply a policy to every playground, after environment transforms.
  mkPlayground = args: prev.mkPlayground (args // {
    postResolve = env: resolved: resolved // { base = "base-${env.id}"; };
  });

  # An optional builder that tutorials can request in default.nix.
  mkLinuxTutorial = args: prev.mkTutorial (args // {
    manifest = { categories = [ "linux" ]; } // args.manifest;
  });
};
```

`prev.kind` is singular, `prev.name` is the directory name and
`prev.entryPath` is its path. `prev.env` exposes `id` and `isLive`.
`prev.images` and `prev.bakeScope` are also available. Only the current
kind's builder is bound. Course modules and lessons receive the course's
`manifestArgs` plus `nodeName`.

### Migrating pipeline options

| Removed option | Replacement inside `contentOverlay` |
| --- | --- |
| `extraManifestArgs` | Extend `prev.manifestArgs`; these fields are also available to `callPackage`. |
| `extraManifestLibExtensions` | Extend `prev.lib` for manifests and packages. |
| `data` | Set `data` to the entry's template values. An explicit builder can override them. |
| `extraPostResolve.<kind>s` | Wrap the corresponding builder and supply `postResolve`, as above. |

For example, to reuse a shared `vars` set in Markdown, use
`data = niximiuz.lib.loaders.content.mkEntryData { bakeConfigData = vars; } prev.name prev.entryPath;`
in the overlay. This merges the entry's `vars.nix` into `@data.bake.*@`
without exposing `extraBakeModuleArgs`.
