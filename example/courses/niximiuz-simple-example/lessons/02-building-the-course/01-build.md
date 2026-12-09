# Building the course

Build the environment you are currently reading:

```bash
nix build .#course-niximiuz-simple-example-@env.id@
```

Pages are rendered as templates, so they can use the course's data. The
command above names the environment through `{% "@env.id@" %}`.

The result contains the following publishable content:

```text
result/content/
├── index.md
├── 01-getting-started/
│   ├── 00-index.md
│   └── 01-course-layout.md
└── 02-building-the-course/
    ├── 00-index.md
    ├── 01-build.md
    └── 02-check-your-work.md
```

The root `index.md` starts with the course's YAML frontmatter, followed by
the introduction. Each lesson's `00-index.md` holds only its frontmatter;
its pages sit next to it.
