# Discover module paths and collect files from a nix-docker-bake scope.
{
  # discoverBakeModules: walk a directory for subdirs containing bake.nix.
  # Returns { <dirname> = <path-to-bake.nix>; ... }. Compose multiple roots
  # with `//` to build a single `modules` attrset.
  discoverBakeModules =
    baseDir:
    let
      entries = if builtins.pathExists baseDir then builtins.readDir baseDir else { };
      subdirs = builtins.filter (name: entries.${name} == "directory") (builtins.attrNames entries);
      withBakeNix = builtins.filter (name: builtins.pathExists (baseDir + "/${name}/bake.nix")) subdirs;
    in
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value = baseDir + "/${name}/bake.nix";
      }) withBakeNix
    );

  # collectBakeFiles: `{ <module> = <file>; ... }` for a scope.
  collectBakeFiles =
    { bake, scope }: builtins.mapAttrs (_name: module: bake.mkBakeFile module) scope.modules;
}
