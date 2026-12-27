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

  callEntry = import ../content/scope.nix;

  # For each kind, discover once and return { <entry> = env: drv; }.
  # The entry point and directory defaults are shared by all environments.
  mkEntryLoaders =
    {
      perKind,
      core,
      manifestArgs,
      templateDirs,
      data ? _name: _path: { },
      extraRootFiles ? _name: _path: { },
      templateFunctions ? _env: { },
      contentOverlay ? null,
    }:
    builtins.mapAttrs (
      collection: flavorBuilder: baseDir:
      builtins.mapAttrs (
        name: path:
        let
          explicit = builtins.pathExists (path + "/default.nix");
          file = path + (if explicit then "/default.nix" else "/manifest.nix");
          rootFiles = extraRootFiles name path;
          entryData = data name path;
          dirs = templateDirs path;
          fromManifest = args: {
            manifest = import file args;
            source = path;
          };
        in
        env:
        let
          args = manifestArgs name path env;
          build =
            options:
            flavorBuilder (
              {
                templateDirs = dirs;
                templateFunctions = templateFunctions env;
                nodeManifestArgs = args;
                data = entryData;
              }
              // options
              // {
                inherit name env;
              }
            );
        in
        # A standalone manifest collector needs neither Nixpkgs nor a
        # derivation contract. The preset always supplies an overlay.
        if !explicit && contentOverlay == null then
          build (fromManifest args // { inherit rootFiles; })
        else
          callEntry {
            inherit
              collection
              path
              file
              args
              build
              rootFiles
              ;
            data = entryData;
            contentOverlay = if contentOverlay == null then (_final: _prev: { }) else contentOverlay;
            load =
              scope: builder:
              if explicit then scope.callPackage file { } else scope.${builder} (fromManifest scope.manifestArgs);
          }
      ) (discoverContent core baseDir)
    ) perKind;

  # Environment-first projection for callers collecting a whole directory:
  # <kind> = baseDir: env: { <entry> = drv; }.
  mkCollectors =
    options:
    builtins.mapAttrs (
      _: load: baseDir:
      let
        entries = load baseDir;
      in
      env: builtins.mapAttrs (_: build: build env) entries
    ) (mkEntryLoaders options);
in
{
  inherit
    mkTemplateDirs
    mkManifestArgs
    mkEntryData
    discoverManifests
    discoverContent
    mkEntryLoaders
    mkCollectors
    ;
}
