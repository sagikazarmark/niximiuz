# One scope per entry and environment, shared by manifests, default.nix
# and nested callPackage calls.
{
  collection,
  path,
  file,
  args,
  build,
  load,
  data,
  rootFiles,
  contentOverlay,
}:
let
  pkgs = args.pkgs or (throw "${toString file}: manifestArgs must provide pkgs");
  inherit (pkgs) lib;
  kind = lib.removeSuffix "s" collection;
  builder = (import ./kinds.nix { inherit lib; }).builderName kind;
  derivation = import ./derivation.nix { inherit lib; };

  scopedBuilder =
    final: options:
    build (
      {
        inherit (final) data;
        nodeManifestArgs = final.manifestArgs;
      }
      // options
      // {
        useNameFile = true;
        rootFiles = derivation.mergeRootFiles (toString file) (options.rootFiles or null) final.rootFiles;
      }
    )
    // {
      # Keep the entry directory (including solvers and tests) distinct
      # from the directory this environment renders.
      contentSource = path;
      contentRenderSource = options.source or null;
    };

  # Keep the package set lazy for plain manifests. Custom manifest
  # arguments shadow Nixpkgs packages, just like the built-in arguments.
  scope = lib.fix (
    final:
    let
      packages = pkgs // final.manifestArgs // final;
      prev = args // {
        inherit kind data rootFiles;
        entryPath = path;
        lib = lib // (args.lib or { });
        manifestArgs = args // {
          inherit (final) lib;
        };
        ${builder} = scopedBuilder final;
        callPackage = lib.callPackageWith packages;
      };
    in
    prev // contentOverlay packages (pkgs // prev)
  );
in
derivation.check { inherit kind builder file; } (load scope builder)
