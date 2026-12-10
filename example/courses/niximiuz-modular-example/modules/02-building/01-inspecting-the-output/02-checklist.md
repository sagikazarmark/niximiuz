# Build checklist

- The root index has `kind: course` and the course introduction.
- Both module indexes have `kind: module` and nothing below their
  frontmatter.
- Each lesson index has `kind: lesson` and nothing below its frontmatter.
- The lesson you added appears under `01-authoring`, with its page.
- This checklist is a separate page next to the previous one.
- The build command on the previous page names the environment you built.

When every item holds, tick the checklist off in the lesson's playground:

```bash
touch /tmp/niximiuz-modular-course-checked
```

::simple-task
---
:tasks: tasks
:name: verify_checklist_done
---
#active
Waiting for `/tmp/niximiuz-modular-course-checked` to appear...

#completed
Checklist done.
::
