# Evaluate an explicit entry with the same dependencies in default.nix and
# nested callPackage calls. The builder is bound to this entry and environment.
{
  collection,
  path,
  args,
  build,
  rootFiles,
  contentOverlay,
}:
let
  file = path + "/default.nix";
  pkgs = args.pkgs or (throw "${toString file}: manifestArgs must provide pkgs");
  inherit (pkgs) lib;
  kind = lib.removeSuffix "s" collection;
  builder = (import ./kinds.nix { inherit lib; }).builderName kind;
  derivation = import ./derivation.nix { inherit lib; };

  scopedBuilder =
    options:
    build (
      options
      // {
        useNameFile = true;
        rootFiles = derivation.mergeRootFiles (toString file) (options.rootFiles or null) rootFiles;
      }
    )
    // {
      # Fingerprint the discovered directory, even with a generated body
      # or a source tree rendered from elsewhere.
      contentSource = path;
    };

  scope = lib.fix (
    lib.extends contentOverlay (
      final:
      pkgs
      // args
      // {
        lib = lib // (args.lib or { });
        manifestArgs = args;
        ${builder} = scopedBuilder;
        callPackage = lib.callPackageWith final;
      }
    )
  );
in
derivation.check { inherit kind builder file; } (scope.callPackage file { })
