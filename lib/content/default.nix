# Content-authoring layer on top of core. Takes { pkgs, core } and
# exposes channel helpers, markdown templating, and builders that handle
# the full authoring→core translation (static mode, or orchestrating mode
# that renders a source directory).
{ pkgs, core }:
let
  channel = import ./channel.nix { inherit (pkgs) lib; };
  template = import ./template.nix {
    inherit (pkgs) lib;
    inherit (core.lib) extractBlock;
  };

  # Assemble the content self-attrset so builders can reference channel
  # helpers + templating via `content.*` (same surface downstream
  # consumers see).
  content = {
    inherit (channel)
      substituteChannel
      prefixTitle
      resolveChannelFields
      publicAccessControl
      defaultAccessControl
      isChannelPublic
      mkChanneledContent
      ;
    inherit template;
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
  # Content builders, one entry point per kind. Static mode when the
  # caller supplies `manifest` (or loadManifest); orchestrating mode
  # (pages rendered from the source directory) when the caller supplies
  # `source`.
  inherit (playground) mkPlayground;
  inherit (tutorial) mkTutorial;
  inherit (challenge) mkChallenge;
  inherit (training) mkTraining;
  inherit (course) mkCourse;
  inherit (vendor) mkVendor;
}
