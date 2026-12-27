{ ... }:
{
  title = "Inspecting the output";
  description = "Build the course and check what it produces.";

  playground.name = "niximiuz-example-2c20ac05";

  tasks = {
    verify_checklist_done = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-modular-course-checked";
    };
  };
}
