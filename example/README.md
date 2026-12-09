# niximiuz example

A minimal content repository demonstrating `mkContentPipeline`. It includes a playground, a tutorial, a challenge,
and two courses demonstrating flat lessons and lessons grouped into modules.

## Layout

```
example/
├── flake.nix
├── justfile
├── playgrounds/
│   └── niximiuz-example/: playground; builds a rootfs image
├── tutorials/
│   └── niximiuz-example/: markdown + labx template variables
├── challenges/
│   └── niximiuz-example/: index.md + solution.md
└── courses/
    ├── niximiuz-simple-example/: course → lessons
    └── niximiuz-modular-example/: course → modules → lessons
```

## Building

The flake auto-flattens every content entry into
`packages.<system>.<kind>-<entry>-<channel>`. Adding a new manifest.nix
under any content directory surfaces automatically, no flake edit.

```bash
nix flake show                                          # list everything
nix flake check                                         # build every content derivation
nix build .#playground-hello-live                       # single entry
nix build .#bake-hello-live                             # bake file for an image
nix build .#course-niximiuz-simple-example-live         # flat course
nix build .#course-niximiuz-modular-example-dev         # modular course
```

## Authoring courses

Courses use labx's course layout, with `manifest.nix` in place of
`manifest.yaml`:

```
courses/<course>/
├── manifest.nix                   title, description, channels
├── index.md                       course introduction
├── static/                        optional, at any level
└── lessons/<lesson>/              simple course, or
    modules/<module>/<lesson>/     modular course (not both)
```

- Every module and lesson directory has a `manifest.nix`: a plain attrset,
  or a function taking the course manifest's arguments plus `nodeName`
  (the directory's name). `kind` is set from the directory's position.
  `name` and `slug` (both required by the platform) default to the
  directory's name with and without its number prefix: `01-welcome` gets
  `name = "01-welcome"` and `slug = "welcome"`.
- A lesson's text lives in numbered pages (`01-overview.md`, ...). On
  iximiuz Labs a module's or lesson's `00-index.md` carries only its
  metadata, so `index.md` is only allowed at the course root, and modules
  hold lessons, not pages.
- Other files, such as notes to yourself, are not published.
- Pages render through labx, so they can use `{{ .Channel }}`, the lesson's
  `{{ .Manifest }}`, and `{{ .Course }}` / `{{ .Module }}`.

Output is under `result/content/`: `index.md` at the root, then one
directory per module and lesson with a `00-index.md` and the lesson's
pages. The `lessons/` and `modules/` directories don't appear in it.
`result/.content-name` holds the channel's slug for `just push`.

## Publishing

A `justfile` wraps the push workflow. Drop into the devshell and go:

```bash
nix develop                                             # labctl + yq + just
just build playground niximiuz-example live             # nix build → store path
just push-content challenge niximiuz-example dev        # labctl content push
just push-image niximiuz-example live                   # docker buildx bake --push
just push playground niximiuz-example live              # image then manifest
```

Images push to `ghcr.io/sagikazarmark/niximiuz/examples/playgrounds/<name>:<channel>`.
The registry is hardcoded in `flake.nix`, consumers building their own
content repo should point their flake at a registry they control.

## Integration testing

`just test` runs each content kind against the live platform via
`labctl`. Push first, authenticate (`labctl auth login ...`), then:

```bash
just test playground niximiuz-example live   # start → ssh tests.sh → destroy
just test tutorial niximiuz-example live     # start → solver → wait on tasks
just test challenge niximiuz-example live    # same flow as tutorial
```

Playgrounds run `playgrounds/<name>/tests.sh` over SSH. Tutorials and
challenges run `<kind>s/<name>/solution/run.sh` against a running
session, then `labctl playground tasks --wait --fail-fast` drains the
`tasks = { ... }` block in the manifest. Both use the example
playground as the session host; the tutorial/challenge manifests
reference it by slug.

## What CI does with this

`nix flake check` is run as a standalone job, independent from the
parent niximiuz tests. The parent flake exposes the framework itself;
this flake exposes content *produced* by the framework, so a regression
in either layer surfaces from a different angle.

## Reference, not template

This directory intentionally lives inside the niximiuz source tree: the
flake input reads `niximiuz.url = "path:.."`, which means every example
build is against the current working tree. A formal template that
scaffolds a new repo from this layout is out of scope here.
