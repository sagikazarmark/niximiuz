# Tutorial content builder. In static mode (no source), forwards caller's
# args to core.mkTutorial. In orchestrating mode (source given), renders
# index.md as a template and uses it as the body.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };
in
{
  mkTutorial = common.mkBuilder {
    kind = "tutorial";
    coreBuilder = core.mkTutorial;
  };
}
