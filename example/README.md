# niximiuz example

A minimal content repository demonstrating `mkContentPipeline`. It includes a playground, two tutorials, a challenge,
and two courses demonstrating flat lessons and lessons grouped into modules.

## Layout

```
example/
├── flake.nix: niximiuz.mkFlake, the whole flake
├── devenv.nix, devenv.yaml: the tools (niximiuz, labctl, just, ...), from niximiuz's devenv module
├── justfile
├── playgrounds/
│   └── niximiuz-example/: playground; builds a rootfs image
├── tutorials/
│   ├── niximiuz-example/: manifest.nix + templated markdown
│   └── niximiuz-generated-example/: default.nix + a generated download
├── challenges/
│   └── niximiuz-example/: index.md + solution.md
└── courses/
    ├── niximiuz-simple-example/: course → lessons
    └── niximiuz-modular-example/: course → modules → lessons
```

## Building

The flake auto-flattens every content entry into
`packages.<system>.<kind>-<entry>-<environment>`, for the `live` and
`staging` environments. Adding a `manifest.nix` or `default.nix` under any
content directory surfaces automatically, no flake edit.

```bash
nix flake show                                          # list everything
nix flake check                                         # build every content derivation
nix build .#tutorial-niximiuz-example-live               # implicit builder
nix build .#tutorial-niximiuz-generated-example-live     # explicit builder
nix build .#playground-hello-live                       # single entry
nix build .#bake-hello                                  # bake file for an image
nix build .#course-niximiuz-simple-example-live         # flat course
nix build .#course-niximiuz-modular-example-staging     # modular course
```

## Authoring tutorials

Start with [the manifest-only tutorial](tutorials/niximiuz-example/manifest.nix).
The framework renders `index.md` and packages the tutorial automatically.

Use [the explicit builder](tutorials/niximiuz-generated-example/default.nix)
when the build needs another derivation. It requests `gzip` and `runCommand`
from Nixpkgs to generate a download, while `source = ./.` keeps the same
Markdown rendering. Inspect the result after building the second tutorial:

```bash
gzip -dc result/content/__static__/greeting.txt.gz  # Hello from live!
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
`result/.content-name` holds the entry's name in the environment, as
`niximiuz show` gives it (`contentName`) without building.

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

## Pushing

The `niximiuz` command line checks, pushes and tests content; the
`justfile` has recipes to build content and images to look at. Drop
into a shell with the tools (niximiuz, labctl, just, jq, yq) and go;
docker with buildx and git come from the host. The flake's dev shell and
the [devenv](https://devenv.sh) shell have the same tools: use either.
CI needs neither: its workflows install Nix and build the flake's
`niximiuz` (`nix build .#niximiuz`), the version the flake locks.

```bash
nix develop                                                # or: devenv shell
just build playground niximiuz-example live                # nix build → store path
just bake-push niximiuz-example                            # docker buildx bake --push
niximiuz check playground niximiuz-example                 # build content + images, push nothing
niximiuz push playground niximiuz-example --env mark    # images, then content
niximiuz show course niximiuz-simple-example --env live    # name, title and page URL: JSON
```

`niximiuz push` needs an environment, `--env` or `$NIXIMIUZ_ENV`, and
refuses `live` and `staging` unless `CI=true`: only the release
workflows push there. Other commands default to `$NIXIMIUZ_ENV`, else
`staging`.

`push` is what the release workflows run. It pushes images before
content, because a playground manifest references its image. The
content must exist on the platform: `--create` creates it if it doesn't
(the workflows always pass it), so a typo in a name doesn't.

Images push to `ghcr.io/sagikazarmark/niximiuz/examples/playgrounds/<name>:<hash>`,
the same tag in every environment.
The registry is hardcoded in `flake.nix`, consumers building their own
content repo should point their flake at a registry they control.

## Working copies

`staging` is what `main` deploys. To try changes on the platform, push
to a workspace of your own: any id other than `live` and `staging`
(lowercase, up to 8 characters), such as your name. A workspace copy is
private like staging, named `<name>-<id>` and titled `[<ID>] ...`.

```bash
export NIXIMIUZ_ENV=mark                                    # every command now targets your workspace
niximiuz push playground niximiuz-example --create       # niximiuz-example-2c20ac05-mark
niximiuz test playground niximiuz-example
niximiuz remove playground niximiuz-example                 # remove it again
```

A workspace holds only what you push to it, so references to other
entries go to staging: the tutorial above runs on the staging playground. To
point them at your copies, list them in `NIXIMIUZ_INCLUDE`:

```bash
export NIXIMIUZ_INCLUDE='[{"kind": "tutorial", "name": "niximiuz-example"}, {"kind": "playground", "name": "niximiuz-example"}]'
niximiuz push playground niximiuz-example
niximiuz push tutorial niximiuz-example --create         # runs on niximiuz-example-2c20ac05-mark
```

Workspaces are owned by whoever `labctl` is logged in as. If your team
shares one platform account, they can all see each other's workspaces.

## Releasing

Three GitHub workflows release the example content, and a fourth tests
it by hand: `.github/workflows/example-*.yaml`. Each is a short caller
of a shared workflow that does the work (`pull-request.yaml`, `release.yaml`,
`deploy.yaml`, `test.yaml` next to them, see the niximiuz README's
[GitHub workflows](../README.md#github-workflows)). A content repository
copies the callers (without the `example-` prefix) with two changes: it
references the shared workflows as
`sagikazarmark/niximiuz/.github/workflows/<name>.yaml@<ref>`, and it
leaves out `working-directory: example`, as its flake is at the root.
The example's names show in the Actions tab as "Example pull request"
and so on.

- **Pull request** (`example-pull-request.yaml`): on a pull
  request, `niximiuz changed` lists the entries the PR changes (see below).
  Each one is pushed as a preview named
  `<name>-pr-<number>` (`niximiuz push --preview`), with a `[PR-<number>]` title.
  Anyone with the link can open it, but it stays out of listings. Entries
  changed in the same PR refer to each other's previews (a tutorial to
  its playground's, say); references to anything else go to staging.
  A comment on the PR lists the changed entries as soon as they're
  known ("Pushing"), then links to every preview once it is pushed
  ("Ready", or "Failed"). A newer push cancels the run and writes its
  own. Closing the PR removes the
  preview of every entry that has one (`niximiuz remove`), including
  entries the PR changed at some point but no longer does. PRs from
  forks and from Dependabot get no secrets: they build content and
  images (`niximiuz check`) and push nothing.
  "Pull request / Checks" sums up the matrix as a single status
  check: the one to require in branch protection.
- **Release** (`example-release.yaml`): on a push to `main`,
  starts one "Deploy" run per changed entry, named by its title
  ("Example deploy / Course: Niximiuz Simple Example"). A
  first push or a force push releases everything. Deployments don't wait
  for each other: when a push adds a playground along with content that
  uses it, approve the playground for live first, and re-run a staging
  deployment that went out before the playground did.
- **Deploy** (`example-deploy.yaml`):
  pushes one entry to staging, then to live once approved. Start it by hand
  to (re-)deploy a single entry. A newer deployment of the same entry
  cancels an older one, including one waiting for approval.

An entry changes in two ways. Its **content** changes when what it would
push does: `niximiuz changed` builds the flake's `fingerprints` (a hash
of each entry's output in every named environment, bake file included)
at both revisions and compares them. So a change to shared files, to an
entry another one refers to, to the niximiuz framework or to a flake
input counts for exactly the entries whose output it changes, and a
change that leaves the output alone (a refactor) doesn't. Its **source**
changes when any file in its directory does, those it doesn't push
included: a solver, tests, notes. A pull request previews and tests
entries changed either way; Release deploys only those whose content
changed (`niximiuz changed --content`): a solver or test fix alone was
tested on the preview, and has nothing new to push. The base is the
merge base of the two revisions; if its fingerprints don't build (they
predate this, say), everything counts. Only committed changes count.

To preview locally, against a made-up id:

```bash
niximiuz changed main HEAD                                  # KIND / NAME table
niximiuz push course niximiuz-simple-example --env local --preview --create   # niximiuz-simple-example-local
niximiuz remove course niximiuz-simple-example --env local --preview
```

A preview holds only the entry being previewed; references to other
entries go to staging. To preview several together, as CI does for a PR, list
them in `NIXIMIUZ_INCLUDE`:

```bash
export NIXIMIUZ_INCLUDE=$(niximiuz changed -o json main HEAD)
niximiuz push tutorial niximiuz-example --env local --preview --create
```

The workflows need, in the repository settings:

- Secrets `IXIMIUZ_SESSION_ID` and `IXIMIUZ_ACCESS_TOKEN`, from
  `~/.iximiuz/labctl/config.yaml` (`session_id` and `access_token`) after
  `labctl auth login`.
- Environments `preview`, `staging` and `live`. Required reviewers on
  `live` hold every deployment to live until someone approves it.
- On `staging` and `live`, deployment branches limited to `main`
  ("Selected branches and tags"). That is what keeps a deployment started
  from any other branch from pushing: such a run uses that branch's
  workflow file, so a condition in the workflow could be edited away.

## Integration testing

`niximiuz test` starts a session of an entry on the platform, tests it,
and stops it, via `labctl`. Push first, authenticate (`labctl auth
login`), then:

```bash
niximiuz test playground niximiuz-example --env live        # start → ssh tests.sh → destroy
niximiuz test tutorial niximiuz-example --env live          # start → solver → wait on tasks → stop
niximiuz test challenge niximiuz-example --env live         # same flow as tutorial
niximiuz test course niximiuz-modular-example --env live    # the same, per lesson with a playground
niximiuz test tutorial niximiuz-example --env live --tier free   # as a free tier user
niximiuz test tutorial niximiuz-example --env live --debug  # on failure, leave the session running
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
solver, a test only checks that the session starts. Both tutorials, the
challenge and a lesson in each course run on the example playground,
referenced with `lib.nameOf`. `solution/` and `tests/` directories are
not published.

### In your workspace

```bash
export NIXIMIUZ_ENV=mark
niximiuz push tutorial niximiuz-example --create
niximiuz test tutorial niximiuz-example                 # premium tier
niximiuz test tutorial niximiuz-example --tier free
```

A workspace entry refers to the staging copies of everything else. To
test on your own copy of the playground, push both with
`NIXIMIUZ_INCLUDE` set (see [Working copies](#working-copies)), and keep
it set for `niximiuz test`.

To work on a solver or tests, start a session, test it as often as you
like, then stop it:

```bash
play=$(niximiuz start tutorial niximiuz-example --open)  # prints the play ID
niximiuz test tutorial niximiuz-example --play "$play"   # no start, no stop
niximiuz stop tutorial niximiuz-example
```

A course has a session per lesson: name the lesson by its path for
`start` and `test --play`, such as
`niximiuz-modular-example/02-building/01-inspecting-the-output` (or
`niximiuz-simple-example/02-building-the-course` in a simple course). A
path to a module or a lesson also tests only what is under it.
`niximiuz test --debug` leaves a session that fails its test running,
and prints how to test it again and stop it.

### In CI

Every test runs in the shared `test.yaml` workflow, which Test (by
hand), Pull request and Deploy call. It lists the tests with `niximiuz tests`: one
per playground, tutorial and challenge, and one per course lesson with a
playground, named by its path, on each tier: premium, and free unless
the repository variable `NIXIMIUZ_FREE_TIER` is `false` (for content
with no free tier). Each test on each tier runs in a job of its own, one
at a time: a failed lesson or tier can be re-run alone. It needs only
Nix: each job builds the flake's `niximiuz` (`nix build .#niximiuz`),
the version the flake locks, which brings labctl, and logs in with
`niximiuz lab login`, which also generates the SSH key `labctl ssh`
needs. A re-run with debug logging passes `--debug`, so a session that
fails its test is left running to inspect. A run cancelled mid-test (or
timed out) stops the entry's sessions with `niximiuz stop`.

- **Pull request**: once every preview of the PR is pushed, the changed
  entries are tested on them. A failure fails "Pull request / Checks".
- **Deploy**: after each push, as jobs of their own.
  A failure on staging holds the deployment back from live.
- **Test**, by hand, without pushing: every entry, every entry of a
  kind, one entry, or a module or lesson of a course (its path, such as
  `niximiuz-simple-example/02-building-the-course`), on one tier or both,
  on staging, live or a pull request's preview (`pr-12`). The tests come from the branch you start
  it from.

A change to an entry's tests or solver alone makes its pull request
preview and test it, but doesn't deploy it. A test or solver outside
the entry's directory (a shared script) doesn't count for it: start
"Test" from the branch instead, on the PR's preview.

A course removed and created again under the same name (a reopened PR,
a workspace pushed again after `niximiuz remove`) can't be tested for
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
