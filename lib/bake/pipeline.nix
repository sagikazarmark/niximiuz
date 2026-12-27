# Build the module graph once, independently of any content environments.
{
  pkgs,
  bake,
  root,
  registry,
  defaultRoot ? "docker-image://ghcr.io/iximiuz/labs/rootfs:ubuntu-24-04",
  playgroundsDir ? root + "/playgrounds",
  extraImageRoots ? [ ],
  extraBakeModules ? { },
  vars ? { },
  extraBakeModuleArgs ? { },
  extraBakeLibExtensions ? _final: _prev: { },
}:
let
  inherit (pkgs) lib;
  loader = import ../loaders/bake.nix;
  image = import ../core/image.nix;
  flake = import ../flake { inherit pkgs; };
  platforms = [ "linux/amd64" ];

  # Explicit roots must exist; the conventional playgrounds/ is optional.
  invalidRoot = lib.findFirst (dir: !lib.filesystem.pathIsDirectory dir) null extraImageRoots;
  modules = builtins.foldl' (acc: dir: acc // loader.discoverBakeModules dir) extraBakeModules (
    extraImageRoots ++ [ playgroundsDir ]
  );

  scope = loader.mkScope {
    inherit bake modules;
    moduleArgs = {
      inherit registry defaultRoot platforms;
    }
    // vars
    // extraBakeModuleArgs;
    lib =
      final: prev:
      {
        # Avoid invalidating image contexts on edits to Nix tooling.
        nixFileFilter =
          p: _type:
          !(builtins.elem (baseNameOf p) [
            "bake.nix"
            "default.nix"
            "manifest.nix"
          ]);
        mkRootTarget =
          args:
          prev.mkTarget (
            {
              inherit platforms;
              contexts.root = defaultRoot;
            }
            // args
          );
        tagTarget =
          path: target:
          image.tagTarget {
            inherit path target;
            repository = registry;
          };
        inherit (import ../core/utils.nix lib) toBuildArgs;
      }
      // extraBakeLibExtensions final prev;
  };

  files = loader.collectBakeFiles { inherit bake scope; };
in
assert lib.assertMsg (
  invalidRoot == null
) "mkBakePipeline: extraImageRoots: expected an existing directory at ${toString invalidRoot}";
{
  inherit modules scope files;
  packages = flake.wrapPaths (lib.mapAttrs' (name: lib.nameValuePair "bake-${name}") files);
}
