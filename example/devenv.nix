{ pkgs, ... }:

{
  # Tooling for the justfile recipes. docker (with buildx) and git come from
  # the host.
  packages = with pkgs; [
    labctl

    just
    jq
    yq-go
  ];
}
