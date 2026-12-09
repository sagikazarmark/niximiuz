# Inspecting the output

Build this course for the current channel:

```bash
nix build .#course-niximiuz-modular-example-{{ .Channel }}
```

Before any lessons you add, the output looks like this:

```text
result/content/
├── index.md
├── 01-authoring/
│   ├── 00-index.md
│   └── 01-organizing-lessons/
│       ├── 00-index.md
│       └── 01-overview.md
└── 02-building/
    ├── 00-index.md
    └── 01-inspecting-the-output/
        ├── 00-index.md
        ├── 01-build.md
        └── 02-checklist.md
```

The `modules/` directory does not appear in the output: modules sit
directly under `content/`. Every module and lesson gets a `00-index.md`
holding only its metadata; a lesson's pages are copied next to it.

Read the checklist next and use it to verify your build.
