# Tutorial content builder. In static mode (no source), forwards caller's
# args unchanged to core.mkTutorial. In orchestrating mode (source given),
# renders index.md as a template and uses it as the body.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };
in
{
  mkTutorial = common.mkChanneled {
    kind = "tutorial";
    coreBuilder = core.mkTutorial;
  };
}
