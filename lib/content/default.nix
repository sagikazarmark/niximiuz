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

  playground = import ./builders/playground.nix builderDeps;
  tutorial = import ./builders/tutorial.nix builderDeps;
  challenge = import ./builders/challenge.nix builderDeps;
  training = import ./builders/training.nix builderDeps;
  course = import ./builders/course.nix builderDeps;
  vendor = import ./builders/vendor.nix builderDeps;
in
content
// {
  # Content builders, one entry point per kind. Each builds one entry for
  # one environment (`env`, from mkEnvironment). Static mode when the
  # caller supplies the parts (body, ...); orchestrating mode (pages
  # rendered from the source directory) when the caller supplies `source`.
  inherit (playground) mkPlayground;
  inherit (tutorial) mkTutorial;
  inherit (challenge) mkChallenge;
  inherit (training) mkTraining;
  inherit (course) mkCourse;
  inherit (vendor) mkVendor;
}
