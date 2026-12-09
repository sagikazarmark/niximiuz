# devenv module for content repositories that use devenv for their shell:
# `niximiuz.enable` adds the same tools as mkFlake's dev shell (see
# tools.nix). Building content stays in the repository's flake.
#
# devenv.yaml:
#
#   inputs:
#     niximiuz:
#       url: github:sagikazarmark/niximiuz
#       flake: false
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
    enable = lib.mkEnableOption "the tools niximiuz content repositories publish with (labctl, just, jq, yq)";

    labctl.package = lib.mkOption {
      type = lib.types.package;
      default = pkgs.callPackage ../packages/labctl.nix { };
      defaultText = lib.literalMD "the labctl niximiuz packages";
      description = "The labctl to publish with.";
    };
  };

  config = lib.mkIf cfg.enable {
    packages = import ../tools.nix {
      inherit pkgs;
      labctl = cfg.labctl.package;
    };
  };
}
