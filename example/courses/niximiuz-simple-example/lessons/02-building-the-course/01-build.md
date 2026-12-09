# Building the course

Build the channel you are currently reading:

```bash
nix build .#course-niximiuz-simple-example-{{ .Channel }}
```

Pages are rendered with labx, so they can use its template data. The
command above names the channel through `{{ "{{ .Channel }}" }}`.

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
