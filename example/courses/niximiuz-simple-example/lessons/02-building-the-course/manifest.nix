{
  lib,
  ...
}:
{
  title = "Building the course";
  description = "Build the course and check what it produces.";

  # A lesson can come with a playground: this one runs on the example
  # playground, by its name in the environment being built.
  playground = {
    name = lib.nameOf "playground" "niximiuz-example";
  };

  tasks = {
    verify_course_checked = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-simple-course-checked";
    };
  };
}
