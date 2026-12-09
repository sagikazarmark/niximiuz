# Organizing lessons

Open `courses/niximiuz-modular-example/`. Instead of `lessons/`, the course
has a `modules/` directory. Each module is a directory with a
`manifest.nix`, and each of its subdirectories is a lesson:

```text
modules/
├── 01-authoring/
│   ├── manifest.nix
│   └── 01-organizing-lessons/
│       ├── manifest.nix
│       └── 01-overview.md
└── 02-building/
    ├── manifest.nix
    └── 01-inspecting-the-output/
        ├── manifest.nix
        ├── 01-build.md
        └── 02-checklist.md
```

A course has either `lessons/` or `modules/`, never both, and modules hold
only lessons. Directory names set the order.

Modules have no text of their own. A module's `manifest.nix` gives it a
title and a description; anything longer belongs in a lesson. This lesson
lives in the **{{ .Module.Title }}** module, and labx makes the module's
manifest available to its pages for exactly this kind of reference.

## Try it

Add a lesson to this module: create `02-review/` next to this lesson's
directory, give it a `manifest.nix` with a title, and add a
`01-overview.md` page. Build the course in the next module and confirm that
it appears alongside this lesson.
