{ mkGuide, callPackage }:
mkGuide {
  manifest.title = "Generated guide";
  body = "# Getting started";
  static."example.txt" = callPackage (
    {
      writeText,
      lib,
      env,
      repoLabel,
    }:
    writeText "example" (
      lib.concatStringsSep ":" [
        env.id
        lib.examplePlayground
        repoLabel
      ]
    )
  ) { };
}
