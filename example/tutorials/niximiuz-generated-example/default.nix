{
  mkTutorial,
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
    playground.name = "niximiuz-example-2c20ac05";
  };

  static."greeting.txt.gz" = runCommand "greeting.txt.gz" { nativeBuildInputs = [ gzip ]; } ''
    printf 'Hello from ${env.id}!\n' | gzip -n > "$out"
  '';
}
