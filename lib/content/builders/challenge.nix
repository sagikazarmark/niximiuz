# Challenge content builder. Adds `solution` to the default tutorial-style
# shape by rendering solution.md (when present).
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };
in
{
  mkChallenge = common.mkChanneled {
    kind = "challenge";
    coreBuilder = core.mkChallenge;
    builderArgs =
      args@{ pages, ... }:
      common.defaultBuilderArgs args
      // {
        solution = if pages.has "solution.md" then pages.render "solution.md" else null;
      };
  };
}
