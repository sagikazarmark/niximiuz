{ mkGuide, callPackage }:
mkGuide {
  manifest.title = "Generated guide";
  body = "# Getting started";
  static."example.txt" = callPackage (
    {
      writeText,
      lib,
      env,
    }:
    writeText "example" (
      lib.concatStringsSep ":" [
        env.id
        (lib.nameOf "playground" "etcd")
      ]
    )
  ) { };
}
