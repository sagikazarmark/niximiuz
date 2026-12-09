# The tools a content repository's recipes use: labctl to publish, just to
# run the recipes, jq and yq to read their output. docker (with buildx) and
# git are expected on the host. Shared by mkFlake's dev shell and the devenv
# module, so both give the same tools. labctl defaults to labx's
# `labctl-bin`, labctl's release binary: `pkgs` needs niximiuz's overlay.
{
  pkgs,
  labctl ?
    pkgs.labctl-bin
      or (throw "niximiuz: pkgs has no labctl-bin; apply niximiuz's overlay (overlays.default) or pass labctl"),
}:
[
  labctl
  pkgs.just
  pkgs.jq
  pkgs.yq-go
]
