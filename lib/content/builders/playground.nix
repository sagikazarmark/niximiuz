# Playground content builder. Places access control in the manifest
# (under `playground`) before the caller's `postResolve` hook. In
# orchestrating mode, inlines the rendered README.md as
# manifest.markdown. Does NOT add a `.content-name` root file or a `body`
# arg, core.mkPlayground doesn't accept those.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };

  # The environment's access control, else the authored one, else
  # owner-only.
  placeAccessControl =
    accessControl: resolved:
    let
      pg = resolved.playground or { };
    in
    resolved
    // {
      playground = pg // {
        accessControl =
          if accessControl != null then
            accessControl
          else
            pg.accessControl or content.environment.defaultAccessControl;
      };
    };
in
{
  mkPlayground = common.mkBuilder {
    kind = "playground";
    coreBuilder = core.mkPlayground;
    inherit placeAccessControl;
    accessControlInFiles = true;

    builderArgs =
      {
        name,
        resolved,
        pages,
        staticDir,
        ...
      }:
      {
        inherit name;
        manifest =
          resolved
          // (
            if resolved ? markdown || !(pages.has "README.md") then
              { }
            else
              { markdown = pages.render "README.md"; }
          );
        static = staticDir;
      };
  };
}
