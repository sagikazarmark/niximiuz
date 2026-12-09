# Playground content builder. Places access control in the manifest
# before rendering. In orchestrating mode, inlines the rendered README.md
# as manifest.markdown. Does NOT add a `.content-name` root file or a
# `body` arg, core.mkPlayground doesn't accept those.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };

  # The environment's access control, else the authored one, else
  # owner-only.
  withAccessControl =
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
  # mkPlayground accepts an optional `postResolve` hook
  # (env: resolved: resolved, `env` being { id, isLive }) that runs AFTER
  # access control is in place. Consumers use it to layer repo-specific
  # defaults (drive-size budgets, per-machine shapes, ...) without forking
  # the content builder.
  mkPlayground =
    args@{
      postResolve ? (_env: resolved: resolved),
      ...
    }:
    common.mkBuilder {
      kind = "playground";
      coreBuilder = core.mkPlayground;
      postResolve = ctx: resolved: postResolve ctx.env (withAccessControl ctx.accessControl resolved);

      builderArgs =
        {
          name,
          resolved,
          pages,
          staticDir,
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
    } args;
}
