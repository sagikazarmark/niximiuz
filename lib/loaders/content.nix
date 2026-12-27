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

  discover =
    hasMarker: core: baseDir:
    core.discoverEntries {
      inherit baseDir hasMarker;
      toEntry = _name: path: path;
    };

  hasManifest = _name: path: builtins.pathExists (path + "/manifest.nix");
  discoverManifests = discover hasManifest;
  discoverContent = discover (
    name: path: hasManifest name path || builtins.pathExists (path + "/default.nix")
  );

  # A default.nix is a package function. Its dependencies include the
  # entry's manifest arguments and the builder bound to this directory
  # and environment. Nested callPackage calls see the same scope.
  callEntry =
    {
      kind,
      path,
      args,
      build,
      contentOverlay,
    }:
    let
      pkgs = args.pkgs or (throw "${toString path}/default.nix: manifestArgs must provide pkgs");
      inherit (pkgs) lib;
      singular = lib.removeSuffix "s" kind;
      builder = "mk${lib.toUpper (builtins.substring 0 1 singular)}${builtins.substring 1 (-1) singular}";
      scope = lib.fix (
        final:
        let
          prev =
            pkgs
            // args
            // {
              lib = lib // (args.lib or { });
              manifestArgs = args;
              # Keep the discovered directory for fingerprinting even if
              # the entry supplies its own body instead of a source tree.
              ${builder} = options: build (options // { entryDir = path; });
              callPackage = lib.callPackageWith final;
            };
        in
        prev // contentOverlay final prev
      );
      drv = scope.callPackage (path + "/default.nix") { };
    in
    if
      !lib.isDerivation drv
      || (drv.contentKind or null) != singular
      || !(drv ? contentBaseName && drv ? contentName && drv ? contentTitle && drv ? contentSource)
      || (singular == "playground" && !(drv ? manifest))
    then
      throw "${toString path}/default.nix: expected a ${singular} derivation from ${builder}"
    else
      drv;

  # mkCollectors: compose a set of flavor builders into repo-walking
  # loaders. Given a `perKind` map of flavor builders (each takes
  # `{ name, env, manifest, source, templateDirs, templateFunctions, data,
  # rootFiles, nodeManifestArgs }` and returns the entry built for `env`),
  # produces the same keys as
  # `baseDir -> env -> { <entry> = <drv>; ... }` functions.
  #
  # A manifest.nix is shorthand for calling the scoped builder with
  # source = ./. and the imported manifest. A default.nix takes precedence.
  mkCollectors =
    {
      perKind,
      core,
      manifestArgs,
      templateDirs,
      data,
      extraRootFiles ? _name: _path: { },
      templateFunctions ? _env: { },
      contentOverlay ? _final: _prev: { },
    }:
    builtins.mapAttrs (
      kind: flavorBuilder: baseDir: env:
      builtins.mapAttrs (
        name: path:
        let
          args = manifestArgs name path env;
          generated = extraRootFiles name path;
          build =
            options:
            flavorBuilder (
              {
                templateDirs = templateDirs path;
                templateFunctions = templateFunctions env;
                data = data name path;
                nodeManifestArgs = args;
              }
              // options
              // {
                inherit name env;
                rootFiles =
                  if (options.rootFiles or null) == null then
                    generated
                  else if generated == { } then
                    options.rootFiles
                  else if !builtins.isAttrs options.rootFiles || (options.rootFiles.type or null) == "derivation" then
                    throw "${kind} ${name}: generated files require an attrset of rootFiles"
                  else
                    options.rootFiles // generated;
              }
            );
        in
        if builtins.pathExists (path + "/default.nix") then
          callEntry {
            inherit
              kind
              path
              args
              build
              contentOverlay
              ;
          }
        else
          build {
            manifest = import (path + "/manifest.nix") args;
            source = path;
          }
      ) (discoverContent core baseDir)
    ) perKind;
in
{
  inherit
    mkTemplateDirs
    mkManifestArgs
    mkEntryData
    discoverManifests
    discoverContent
    mkCollectors
    ;
}
