# The tools a content repository's recipes use: the niximiuz command line,
# labctl to push, just to run the recipes, jq and yq to read their
# output. docker (with buildx), git and nix are expected on the host.
# Shared by mkFlake's dev shell and the devenv module, so both give the
# same tools. niximiuz, and labctl by default (labx's `labctl-bin`,
# labctl's release binary), come from niximiuz's overlay: `pkgs` needs it.
{
  pkgs,
  labctl ?
    pkgs.labctl-bin
      or (throw "niximiuz: pkgs has no labctl-bin; apply niximiuz's overlay (overlays.default) or pass labctl"),
}:
[
  (pkgs.niximiuz
    or (throw "niximiuz: pkgs has no niximiuz; apply niximiuz's overlay (overlays.default)")
  )
  labctl
  pkgs.just
  pkgs.jq
  pkgs.yq-go
]
