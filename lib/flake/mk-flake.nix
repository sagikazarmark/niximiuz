# mkFlake: the flake outputs of a content repository that follows the
# standard layout, for every system:
#
#   packages.<system>        <kind>-<entry>-<environment> and bake-<module>
#                            (mkPackages)
#   legacyPackages.<system>  preview { id; include; } and workspace { ... }
#                            (on-demand environments, mkEnvironmentPackages)
#                            and fingerprints (mkFingerprints)
#   checks.<system>          every package
#   devShells.<system>       default: the tools the recipes use (tools.nix)
#
# Takes `nixpkgs` (the flake), optional `systems`, and every other
# argument of mkContentPipeline but `pkgs`. A repository that needs more
# (arguments that depend on pkgs, other outputs) merges its own outputs
# into the result, or composes mkContentPipeline itself.
{ mkContentPipeline, overlay }:
{
  nixpkgs,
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
  ];

  forSystem =
    system:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      flake = import ./. { inherit pkgs; };
      content = mkContentPipeline (pipelineArgs // { inherit pkgs; });
      packages = flake.mkPackages content;
    in
    {
      inherit packages;

      legacyPackages = {
        preview = args: flake.flattenEnvironment (content.preview args);
        workspace = args: flake.flattenEnvironment (content.workspace args);
        fingerprints = flake.mkFingerprints content;
      };

      checks = packages;

      devShells.default = pkgs.mkShellNoCC {
        packages = import ../../tools.nix { pkgs = pkgs.extend overlay; };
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
