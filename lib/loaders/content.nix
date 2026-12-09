# Repo-level content pipeline primitives. Unopinionated plumbing around
# per-kind loaders, manifest-arg assembly, template directory resolution,
# and per-entry data. No flavor or personal-layer assumptions; opinions
# live one layer up.
let
  # mkTemplateDirs: factory for the per-entry template-dirs resolver. The
  # returned function takes an entry path and prepends any per-entry
  # `templates/` directory to the supplied globals. Non-existent globals
  # are silently dropped, a repo that doesn't maintain an `_templates/`
  # tree shouldn't fail eval over it.
  mkTemplateDirs =
    { globals }:
    path:
    let
      existingGlobals = builtins.filter builtins.pathExists globals;
      perEntry = if builtins.pathExists (path + "/templates") then [ (path + "/templates") ] else [ ];
    in
    existingGlobals ++ perEntry;

  # mkManifestArgs: build the function that feeds arguments into every
  # entry's `manifest.nix`. Returns a generic set (name, env, pkgs, lib);
  # when a `bakeScope` is supplied, additionally injects the per-name
  # bake-module targets and exposes `bakeScope` itself. `env` is an
  # environment (content.mkEnvironment); manifests see `viewEnv env`
  # (content.environment.view: { id, isLive }), while `libFor` and
  # `extras` get the environment itself. Consumers layer additional fields via `extras name path env`;
  # `libFor` computes the helper namespace separately so helper injection
  # doesn't need to piggyback on the generic extra-args hook.
  mkManifestArgs =
    {
      pkgs,
      viewEnv,
      bakeScope ? null,
      libFor ?
        _name: _path: _env:
        { },
      extras ?
        _name: _path: _env:
        { },
    }:
    name: path: env:
    {
      inherit name pkgs;
      env = viewEnv env;
      lib = libFor name path env;
    }
    // (
      if bakeScope != null then
        {
          images = bakeScope.modules.${name}.targets or { };
          inherit bakeScope;
        }
      else
        { }
    )
    // (extras name path env);

  # mkEntryData: factory for the per-entry `@data.bake.*@` data fn. Merges
  # the caller-supplied `bakeConfigData` (static across entries) with a
  # sibling `vars.nix` when present. Entries without a `vars.nix` just
  # get `bakeConfigData`; callers that want a fallback (e.g. from
  # bakeScope module `passthru.vars`) wrap this helper or write their
  # own fn, the library stays agnostic of scope shape.
  mkEntryData =
    { bakeConfigData }:
    name: path:
    let
      varsPath = path + "/vars.nix";
      siblingVars = if builtins.pathExists varsPath then import varsPath else { };
    in
    {
      bake = bakeConfigData // siblingVars;
    };

  # discoverManifests: { <entry> = <path>; } for every directory under
  # `baseDir` with a manifest.nix.
  discoverManifests =
    core: baseDir:
    core.discoverEntries {
      inherit baseDir;
      hasMarker = _name: p: builtins.pathExists (p + "/manifest.nix");
      toEntry = _name: path: path;
    };

  # mkCollectors: compose a set of flavor builders into repo-walking
  # loaders. Given a `perKind` map of flavor builders (each takes
  # `{ name, env, manifest, source, templateDirs, templateFunctions, data,
  # rootFiles, nodeManifestArgs }` and returns the entry built for `env`),
  # produces the same keys as
  # `baseDir -> env -> { <entry> = <drv>; ... }` functions.
  #
  # The flavor builder owns the authoring→core translation (template
  # rendering, body extraction, access control, etc.). This helper only
  # walks the directory, loads each manifest.nix for the environment and
  # wires each entry's path to its flavor builder.
  mkCollectors =
    {
      perKind,
      core,
      manifestArgs,
      templateDirs,
      data,
      extraRootFiles ? _name: _path: { },
      templateFunctions ? _env: { },
    }:
    builtins.mapAttrs (
      _kind: flavorBuilder: baseDir: env:
      builtins.mapAttrs (
        name: path:
        let
          args = manifestArgs name path env;
        in
        flavorBuilder {
          inherit name env;
          manifest = import (path + "/manifest.nix") args;
          source = path;
          templateDirs = templateDirs path;
          templateFunctions = templateFunctions env;
          data = data name path;
          rootFiles = extraRootFiles name path;
          # For builders that load more manifest.nix files below the
          # entry (course modules and lessons).
          nodeManifestArgs = args;
        }
      ) (discoverManifests core baseDir)
    ) perKind;
in
{
  inherit
    mkTemplateDirs
    mkManifestArgs
    mkEntryData
    discoverManifests
    mkCollectors
    ;
}
