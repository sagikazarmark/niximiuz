# mkFlake: the flake outputs of a content repository that follows the
# standard layout, for every system:
#
#   packages.<system>        <kind>-<entry>-<environment>, optional
#                            bake-<module>, and niximiuz, the command line
#                            of the niximiuz this flake locks (for CI:
#                            `nix build .#niximiuz`)
#   legacyPackages.<system>  preview { id; } and workspace { id; }
#                            (on-demand environments, mkEnvironmentPackages)
#                            entries (mkEntries) and fingerprints
#                            (mkFingerprints)
#   checks.<system>          every package and published name uniqueness
#   devShells.<system>       default: the tools the recipes use (tools.nix)
#
# Takes `nixpkgs` (the flake), optional `systems` and `bake`, and every other
# argument of mkContentPipeline but `pkgs`. A repository that needs more
# (arguments that depend on pkgs, other outputs) merges its own outputs
# into the result, or composes mkContentPipeline itself.
{
  mkContentPipeline,
  mkBakePipeline,
  mkBakeOverlay,
  overlay,
}:
{
  nixpkgs,
  bake ? null,
  contentOverlay ? _final: _prev: { },
  systems ? [
    "x86_64-linux"
    "aarch64-linux"
    "x86_64-darwin"
    "aarch64-darwin"
  ],
  ...
}@args:
let
  inherit (nixpkgs) lib;

  pipelineArgs = removeAttrs args [
    "nixpkgs"
    "systems"
    "bake"
    "contentOverlay"
  ];

  forSystem =
    system:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      tools = pkgs.extend overlay;
      flake = import ./. { inherit pkgs; };
      images = mkBakePipeline (
        lib.filterAttrs (
          key: _:
          builtins.elem key [
            "root"
            "playgroundsDir"
            "vars"
          ]
        ) pipelineArgs
        // removeAttrs bake [ "lib" ]
        // {
          inherit pkgs;
          bake = bake.lib;
        }
      );
      content = mkContentPipeline (
        pipelineArgs
        // {
          inherit pkgs;
          contentOverlay =
            if bake == null then
              contentOverlay
            else
              lib.composeExtensions (mkBakeOverlay images) contentOverlay;
        }
      );
      packages =
        flake.mkPackages content
        // lib.optionalAttrs (bake != null) images.packages
        // {
          inherit (tools) niximiuz;
        };
    in
    {
      inherit packages;

      legacyPackages = {
        preview = args: flake.flattenEnvironment (content.preview args);
        workspace = args: flake.flattenEnvironment (content.workspace args);
        entries = flake.mkEntries content;
        fingerprints = flake.mkFingerprints content;
      };

      checks = packages // {
        content-names = flake.mkNameCheck content;
      };

      devShells.default = pkgs.mkShellNoCC {
        packages = import ../../tools.nix { pkgs = tools; };
      };
    };

  bySystem = lib.genAttrs systems forSystem;

  output = name: builtins.mapAttrs (_: outputs: outputs.${name}) bySystem;
in
{
  packages = output "packages";
  legacyPackages = output "legacyPackages";
  checks = output "checks";
  devShells = output "devShells";
}
