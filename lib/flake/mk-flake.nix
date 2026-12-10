# mkFlake: the flake outputs of a content repository that follows the
# standard layout, for every system:
#
#   packages.<system>        <kind>-<entry>-<environment> and bake-<module>
#                            (mkPackages), and niximiuz, the command line
#                            of the niximiuz this flake locks (for CI:
#                            `nix build .#niximiuz`)
#   legacyPackages.<system>  preview { id; include; } and workspace { ... }
#                            (on-demand environments, mkEnvironmentPackages)
#                            entries (mkEntries) and fingerprints
#                            (mkFingerprints)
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
      tools = pkgs.extend overlay;
      flake = import ./. { inherit pkgs; };
      content = mkContentPipeline (pipelineArgs // { inherit pkgs; });
      packages = flake.mkPackages content // {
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

      checks = packages;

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
