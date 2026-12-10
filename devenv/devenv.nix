# devenv module for content repositories that use devenv for their shell:
# `niximiuz.enable` adds the same tools as mkFlake's dev shell (see
# tools.nix). Building content stays in the repository's flake.
#
# devenv.yaml:
#
#   inputs:
#     niximiuz:
#       url: github:sagikazarmark/niximiuz
#       inputs:
#         nixpkgs:
#           follows: nixpkgs
#       overlays:
#         - default       # labctl-bin
#   imports:
#     - niximiuz/devenv
#
# devenv.nix:
#
#   niximiuz.enable = true;
{
  config,
  lib,
  pkgs,
  ...
}:
let
  cfg = config.niximiuz;
in
{
  options.niximiuz = {
    enable = lib.mkEnableOption "the tools niximiuz content repositories push with (niximiuz, labctl, just, jq, yq)";

    labctl.package = lib.mkOption {
      type = lib.types.package;
      default =
        pkgs.labctl-bin
          or (throw "niximiuz.labctl.package: pkgs has no labctl-bin; add `overlays: [ default ]` to the niximiuz input in devenv.yaml, or set this option");
      defaultText = lib.literalExpression "pkgs.labctl-bin";
      description = "The labctl to push with. The default, labctl's release binary, comes from niximiuz's overlay.";
    };
  };

  config = lib.mkIf cfg.enable {
    packages = import ../tools.nix {
      inherit pkgs;
      labctl = cfg.labctl.package;
    };
  };
}
