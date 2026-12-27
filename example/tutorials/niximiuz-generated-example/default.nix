{
  mkTutorial,
  lib,
  env,
  runCommand,
  gzip,
}:
mkTutorial {
  source = ./.;
  manifest = {
    title = "Reproducible gzip Files";
    description = "Create a compressed file without embedding its original name or timestamp.";
    categories = [ "linux" ];
    playground.name = lib.nameOf "playground" "niximiuz-example";
  };

  static."greeting.txt.gz" = runCommand "greeting.txt.gz" { nativeBuildInputs = [ gzip ]; } ''
    printf 'Hello from ${env.id}!\n' | gzip -n > "$out"
  '';
}
