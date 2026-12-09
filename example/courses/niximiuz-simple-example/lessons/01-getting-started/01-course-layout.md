# The course layout

A simple course puts lessons directly beneath the course root. It is a good
fit for a short sequence that does not need grouping into modules.

Open `courses/niximiuz-simple-example/`. The pipeline finds the course
because its root has a `manifest.nix`, the same as every other kind of
content:

```text
niximiuz-simple-example/
├── manifest.nix        title, description, channels
├── index.md            the course introduction
└── lessons/
    ├── 01-getting-started/
    │   ├── manifest.nix
    │   └── 01-course-layout.md
    └── 02-building-the-course/
        ├── manifest.nix
        ├── 01-build.md
        └── 02-check-your-work.md
```

Each lesson is a directory under `lessons/`:

- Its name, such as `01-getting-started`, sets the order and becomes its
  directory in the output.
- Its `manifest.nix` holds the lesson's metadata. The pipeline sets
  `kind = "lesson"` for you.
- Its numbered pages (`01-*.md`, `02-*.md`, ...) hold the lesson's text.
  Other files, like notes to yourself, are not published.

A lesson has no `index.md`: on iximiuz Labs a lesson's index carries only
its metadata, so all of its text lives in numbered pages.

## Try it

Change this lesson's title in its `manifest.nix` and add a paragraph to
this page. In the next lesson, build the course and find both changes in
the output.
