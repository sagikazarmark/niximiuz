{ ... }:
{
  name = "niximiuz-example-9b788ed3";
  title = "Niximiuz Example";
  description = "Tutorial that exercises the niximiuz content pipeline end to end.";

  categories = [ "linux" ];

  # Use the live playground even when previewing this tutorial.
  playground.name = "niximiuz-example-2c20ac05";

  tasks = {
    verify_marker_file = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-tutorial-done";
    };
  };
}
