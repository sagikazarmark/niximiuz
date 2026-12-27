# Content-authoring layer on top of core. Takes { pkgs, core } and
# exposes environments, markdown templating, and builders that handle
# the full authoring→core translation (static mode, or orchestrating mode
# that renders a source directory) for one environment at a time.
{ pkgs, core }:
let
  environment = import ./environment.nix { inherit (pkgs) lib; };
  template = import ./template.nix {
    inherit (pkgs) lib;
    inherit (core.lib) extractBlock;
  };

  # Assemble the content self-attrset so builders can reference
  # environment helpers + templating via `content.*` (same surface
  # downstream consumers see).
  content = {
    inherit environment template;
    inherit (environment) mkEnvironment publicAccessControl defaultAccessControl;
  };

  builderDeps = {
    inherit core content pkgs;
  };

  kinds = import ./kinds.nix { inherit (pkgs) lib; };
  builders = pkgs.lib.genAttrs' kinds.names (
    kind:
    let
      name = kinds.builderName kind;
    in
    pkgs.lib.nameValuePair name (import (./builders + "/${kind}.nix") builderDeps).${name}
  );
in
content // builders
