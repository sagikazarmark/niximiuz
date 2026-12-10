# Check your work

Open `result/content/01-getting-started/00-index.md` and find the title you
changed, then the paragraph you added in `01-course-layout.md` next to it.

Build the other environment (`live` or `staging`) and inspect the root
index: the staging course's title starts with `[STAGING]`, and
`result/.content-name` holds its name, `niximiuz-simple-example-staging`.
Lesson titles stay as authored.

## In the playground

This lesson comes with the example playground. Mark your work as checked
by creating the file its task waits for:

```bash
touch /tmp/niximiuz-simple-course-checked
```

::simple-task
---
:tasks: tasks
:name: verify_course_checked
---
#active
Waiting for `/tmp/niximiuz-simple-course-checked` to appear...

#completed
Work checked.
::

For a longer course, explore `niximiuz-modular-example`, which groups
lessons into modules.
