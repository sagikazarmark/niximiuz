This tutorial ships with the `niximiuz` example flake and exists to
exercise the full content pipeline: `manifest.nix`, body markdown,
template rendering, per-environment output, and integration testing via
`labctl`.

You are on the **`@env.id@`** environment, filled in by the pipeline when it
rendered this body. Your playground is `{% nameOf "playground" "niximiuz-example" %}`.

## The task

Create the marker file the verifier looks for:

```bash
touch /tmp/niximiuz-tutorial-done
```

::simple-task
---
:tasks: tasks
:name: verify_marker_file
---
#active
Waiting for `/tmp/niximiuz-tutorial-done` to appear...

#completed
Marker file created.
::

Once the task passes, you have confirmed the full round trip works:
`manifest.nix` evaluated, the pipeline rendered this body for your
environment, `labctl` pushed the result, and the verifier ran on
the playground machine the manifest references.
