{ ... }:
{
  title = "Building the course";
  description = "Build the course and check what it produces.";

  playground.name = "niximiuz-example-2c20ac05";

  tasks = {
    verify_course_checked = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-simple-course-checked";
    };
  };
}
