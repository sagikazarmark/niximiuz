# niximiuz example

A minimal content repository demonstrating `mkContentPipeline`. It includes a playground, a tutorial, a challenge,
and two courses demonstrating flat lessons and lessons grouped into modules.

## Layout

```
example/
├── flake.nix: niximiuz.mkFlake, the whole flake
├── devenv.nix, devenv.yaml: the justfile's tools, from niximiuz's devenv module
├── justfile
├── playgrounds/
│   └── niximiuz-example/: playground; builds a rootfs image
├── tutorials/
│   └── niximiuz-example/: markdown + template variables
├── challenges/
│   └── niximiuz-example/: index.md + solution.md
└── courses/
    ├── niximiuz-simple-example/: course → lessons
    └── niximiuz-modular-example/: course → modules → lessons
```

## Building

The flake auto-flattens every content entry into
`packages.<system>.<kind>-<entry>-<environment>`, for the `live` and
`staging` environments. Adding a new manifest.nix
under any content directory surfaces automatically, no flake edit.

```bash
nix flake show                                          # list everything
nix flake check                                         # build every content derivation
nix build .#playground-hello-live                       # single entry
nix build .#bake-hello                                  # bake file for an image
nix build .#course-niximiuz-simple-example-live         # flat course
nix build .#course-niximiuz-modular-example-staging     # modular course
```

## Authoring courses

Courses follow this layout:

```
courses/<course>/
├── manifest.nix                   title, description, createdAt
├── index.md                       course introduction
├── static/                        optional, at any level
├── templates/                     optional partials, also per lesson
└── lessons/<lesson>/              simple course, or
    modules/<module>/<lesson>/     modular course (not both)
```

- Every module and lesson directory has a `manifest.nix`: a plain attrset,
  or a function taking the course manifest's arguments plus `nodeName`
  (the directory's name). `kind` is set from the directory's position.
  `name` and `slug` (both required by the platform) default to the
  directory's name with and without its number prefix: `01-welcome` gets
  `name = "01-welcome"` and `slug = "welcome"`. Each needs a
  `description`, which the platform requires.
- The course needs a `createdAt` (`"2026-12-09"`). A module or lesson
  without its own inherits its parent's: the platform's lesson pages
  fail to load without one.
- A lesson's text lives in numbered pages (`01-overview.md`, ...). On
  iximiuz Labs a module's or lesson's `00-index.md` carries only its
  metadata, so `index.md` is only allowed at the course root, and modules
  hold lessons, not pages.
- Each page is published as a unit. It starts with its title as a
  `# Heading` line, which becomes the unit's title (and leaves the
  text); the unit's name is the file name without its number prefix
  (`01-overview.md` is `overview`).
- Other files, such as notes to yourself, are not published.
- Pages are templates (see [Templates](#templates)). A lesson page sees
  the lesson as `@manifest.*@`, plus `@course.*@` and, in a modular
  course, `@module.*@`.

Output is under `result/content/`: `index.md` at the root, then one
directory per module and lesson with a `00-index.md` and the lesson's
pages. The `lessons/` and `modules/` directories don't appear in it.
`result/.content-name` holds the environment's name for `just publish`.

## Templates

Markdown pages (`index.md`, `solution.md`, a playground's `README.md`,
course pages) are rendered while Nix evaluates the flake:

````markdown
You are on **@env.id@**, reading @manifest.title@ (k8s @data.bake.kubeVersion@).

```bash
{% readFileBlock "solution/install.sh" "download" | unindent %}
```

{% include "reporting-issues" what="tutorial" %}
````

- `@path@` inserts data: `env` (`env.id`, `env.isLive`), `manifest`, `data` (from the
  pipeline's `data` hook), and `course` / `module` on course pages. Other
  `@...@` text, like an e-mail address, is left alone.
- `{% ... %}` calls a function with quoted arguments. `|` pipes a result
  into the next function as its last argument.
- `include "name"` renders `templates/name.md`. Its `key="value"`
  arguments are `@args.key@` inside the partial.
- `nameOf "playground" "niximiuz-example"` gives another entry's name in
  the environment being built, as `lib.nameOf` does in a `manifest.nix`.
- To write the markup literally, wrap it in a string: `{% "@env.id@" %}`.

See the niximiuz README for the full function list.

## Publishing

A `justfile` wraps the push workflow. Drop into a shell with its tools
(labctl, just, jq, yq) and go; docker with buildx and git come from the
host. The flake's dev shell and the [devenv](https://devenv.sh) shell have
the same tools: use either (CI uses devenv).

```bash
nix develop                                             # or: devenv shell
just build playground niximiuz-example live             # nix build → store path
just check playground niximiuz-example staging          # build content + images, push nothing
just deploy challenge niximiuz-example mark             # labctl content push (content only)
just bake-push niximiuz-example                         # docker buildx bake --push
just publish playground niximiuz-example mark           # images, create if missing, then content
just url course niximiuz-simple-example live            # page URL on the platform
```

Recipes that write to the platform (`publish`, `deploy`) need an
environment, as an argument or `$NIXIMIUZ_ENV`, and refuse `live` and
`staging` unless `CI=true`: only the release workflows publish there.
Other recipes default to `$NIXIMIUZ_ENV`, else `staging`.

`publish` is what the release workflows run. It pushes images before
content, because a playground manifest references its image, and it
creates the content on the platform when it doesn't exist yet.

Images push to `ghcr.io/sagikazarmark/niximiuz/examples/playgrounds/<name>:<hash>`,
the same tag in every environment.
The registry is hardcoded in `flake.nix`, consumers building their own
content repo should point their flake at a registry they control.

## Working copies

`staging` is what `main` deploys. To try changes on the platform, publish
to a workspace of your own: any id other than `live` and `staging`
(lowercase, up to 8 characters), such as your name. A workspace copy is
private like staging, named `<name>-<id>` and titled `[<ID>] ...`.

```bash
export NIXIMIUZ_ENV=mark                                # every recipe now targets your workspace
just publish playground niximiuz-example                # niximiuz-example-2c20ac05-mark
just test playground niximiuz-example
just unpreview playground niximiuz-example mark         # remove it again
```

A workspace holds only what you publish to it, so references to other
entries go to staging: the tutorial above runs on the staging playground. To
point them at your copies, list them in `NIXIMIUZ_INCLUDE`:

```bash
export NIXIMIUZ_INCLUDE='[{"kind": "tutorial", "name": "niximiuz-example"}, {"kind": "playground", "name": "niximiuz-example"}]'
just publish playground niximiuz-example
just publish tutorial niximiuz-example                  # runs on niximiuz-example-2c20ac05-mark
```

Workspaces are owned by whoever `labctl` is logged in as. If your team
shares one platform account, they can all see each other's workspaces.

## Releasing

Three GitHub workflows release the example content:

- **Example preview** (`.github/workflows/example-preview.yaml`): on a pull
  request, `just changed` lists the entries the PR changes (see below).
  Each one is published as a preview named
  `<name>-pr-<number>` (`just preview`), with a `[PR-<number>]` title.
  Anyone with the link can open it, but it stays out of listings. Entries
  changed in the same PR refer to each other's previews (a tutorial to
  its playground's, say); references to anything else go to staging.
  A comment on the PR links to every preview. Closing the PR removes the
  preview of every entry that has one (`just unpreview`), including
  entries the PR changed at some point but no longer does. PRs from forks and from Dependabot get no
  secrets: they build content and images (`just check`) and push nothing.
  "Example preview checks" sums up the matrix as a single status check.
- **Example release** (`.github/workflows/example-release.yaml`): on a push
  to `main`, starts one "Example release content" run per changed entry. A
  first push or a force push releases everything. Releases don't wait
  for each other: when a push adds a playground along with content that
  uses it, approve the playground for live first, and re-run a staging
  release that went out before the playground did.
- **Example release content** (`.github/workflows/example-release-content.yaml`):
  publishes one entry to staging, then to live once approved. Start it by hand
  to (re-)release a single entry. A newer release of the same entry
  cancels an older one, including one waiting for approval.

An entry counts as changed when what it would publish changes, not when
its files do. `just changed` builds the flake's `fingerprints` (a hash of
each entry's output in every named environment, bake file included) at
both revisions and compares them. So a change to shared files, to an
entry another one refers to, to the niximiuz framework or to a flake
input counts for exactly the entries whose output it changes, and a
change that leaves the output alone (a comment, a refactor) counts for
none. The base is the merge base of the two revisions; if its
fingerprints don't build (they predate this, say), everything counts.
Only committed changes count.

To preview locally, against a made-up id:

```bash
just changed main HEAD                                  # [{"kind":..., "name":...}, ...]
just preview course niximiuz-simple-example local   # publish niximiuz-simple-example-local
just unpreview course niximiuz-simple-example local
```

A preview publishes only the entry being previewed; references to other
entries go to staging. To preview several together, as CI does for a PR, list
them in `NIXIMIUZ_INCLUDE`:

```bash
NIXIMIUZ_INCLUDE=$(just changed main HEAD) just preview tutorial niximiuz-example local
```

The workflows need, in the repository settings:

- Secrets `IXIMIUZ_SESSION_ID` and `IXIMIUZ_ACCESS_TOKEN`, from
  `~/.iximiuz/labctl/config.yaml` (`session_id` and `access_token`) after
  `labctl auth login`.
- Environments `preview`, `staging` and `release`. Required reviewers on
  `release` hold every live release until someone approves it.
- On `staging` and `release`, deployment branches limited to `main`
  ("Selected branches and tags"). That is what keeps a release started
  from any other branch from publishing: such a run uses that branch's
  workflow file, so a condition in the workflow could be edited away.

## Integration testing

`just test` runs an entry against the platform via `labctl`. Publish
first, authenticate (`labctl auth login`), then:

```bash
just test playground niximiuz-example live              # start → ssh tests.sh → destroy
just test tutorial niximiuz-example live                # start → solver → wait on tasks
just test challenge niximiuz-example live               # same flow as tutorial
just test course niximiuz-modular-example live          # the same, per lesson with a playground
just test tutorial niximiuz-example live --tier free    # as a free tier user
```

Playgrounds run `playgrounds/<name>/tests/run.sh` with the session's
ID, for tests that need several machines, else `tests.sh` over SSH, on
the machine of the first terminal tab, as its default user. Tutorials
and challenges run `<kind>s/<name>/solution/run.sh` against a running
session, then `labctl playground tasks --wait --fail-fast` drains the
`tasks = { ... }` block in the manifest. A course does the same for each
lesson with a `playground` in its `manifest.nix`, with the lesson's
`solution/run.sh`, after enrolling you in the course, as opening it on
the website does: lessons start only for someone enrolled. For a few
minutes after a course is created, the platform answers "not found" to
both, so the test retries for up to 10 minutes. Without tests or a
solver, a test only checks that the session starts. The tutorial, the
challenge and a lesson in each course run on the example playground,
referenced with `lib.nameOf`. `solution/` and `tests/` directories are
not published.

### In your workspace

```bash
export NIXIMIUZ_ENV=mark
just publish tutorial niximiuz-example
just test tutorial niximiuz-example                     # premium tier
just test tutorial niximiuz-example --tier free
```

A workspace entry refers to the staging copies of everything else. To
test on your own copy of the playground, publish both with
`NIXIMIUZ_INCLUDE` set (see [Working copies](#working-copies)), and keep
it set for `just test`.

To work on a solver, start a session (`just start tutorial
niximiuz-example`), then run the solver against it as often as you like
(`just solve tutorial niximiuz-example`). With `DEBUG=true`, `just test`
leaves its sessions running.

### In CI

The workflows log in with `labctl auth login`, which also generates the
SSH key `labctl ssh` needs, and test on both tiers, one session at a
time:

- **Example preview**: once every preview of the PR is published, each
  one is tested. A failure fails "Example preview checks".
- **Example release content**: after each publish. A failure on staging
  holds the release back from live.
- **Example test** (`.github/workflows/example-test.yaml`): by hand,
  without publishing: every entry, every entry of a kind, or one entry,
  on staging or live. The tests come from the branch you start it from.

Tests count as part of an entry only through what it publishes: a change
to tests or a solver alone doesn't make the entry changed, so the
preview and release workflows don't run it. Start "Example test" from
the branch instead.

A course removed and created again under the same name (a reopened PR,
a workspace published again after `just unpreview`) can't be tested for
a while: the platform resolves the name to the removed course when
enrolling.

## What CI does with this

Besides the release workflows above, `nix flake check` is run as a
standalone job, independent from the parent niximiuz tests. The parent flake exposes the framework itself;
this flake exposes content *produced* by the framework, so a regression
in either layer surfaces from a different angle.

## Reference, not template

This directory intentionally lives inside the niximiuz source tree: the
flake input reads `niximiuz.url = "path:.."`, which means every example
build is against the current working tree. A formal template that
scaffolds a new repo from this layout is out of scope here.
