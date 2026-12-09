{
  lib,
  ...
}:
{
  name = "niximiuz-example-9b788ed3";
  title = "Niximiuz Example";
  description = "Tutorial that exercises the niximiuz content pipeline end to end.";

  categories = [ "linux" ];

  playground = {
    # The playground's name in the environment being built: a preview
    # links to the preview's playground when the pull request changes it
    # too, and to the staging one otherwise.
    name = lib.nameOf "playground" "niximiuz-example";
  };

  tasks = {
    verify_marker_file = {
      machine = "ubuntu";
      user = "laborant";
      run = "test -f /tmp/niximiuz-tutorial-done";
    };
  };
}
