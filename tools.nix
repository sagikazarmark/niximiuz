# The tools a content repository's recipes use: labctl to publish, just to
# run the recipes, jq and yq to read their output. docker (with buildx) and
# git are expected on the host. Shared by mkFlake's dev shell and the devenv
# module, so both give the same tools.
{
  pkgs,
  labctl ? pkgs.callPackage ./packages/labctl.nix { },
}:
[
  labctl
  pkgs.just
  pkgs.jq
  pkgs.yq-go
]
