{
  lib,
  ...
}:
{
  title = "Inspecting the output";
  description = "Build the course and check what it produces.";

  # A lesson can come with a playground: this one runs on the example
  # playground, by its name in the environment being built.
  playground = {
    name = lib.nameOf "playground" "niximiuz-example";
  };

  tasks = {
    verify_checklist_done = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-modular-course-checked";
    };
  };
}
