# devenv module for content repositories that use devenv for their shell:
# the same tools as mkFlake's dev shell (see tools.nix). Building content
# stays in the repository's flake.
#
# devenv.yaml:
#
#   inputs:
#     niximiuz:
#       url: github:sagikazarmark/niximiuz
#       flake: false
#   imports:
#     - niximiuz/devenv
{ pkgs, ... }:
{
  packages = import ../tools.nix { inherit pkgs; };
}
