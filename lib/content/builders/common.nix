# Shared orchestrator for content builders. Translates one entry from its
# authoring shape into a core-builder call for one environment.
#
# Static mode (source == null): `manifest` is resolved for the
# environment; caller-supplied `restArgs` (body, static, rootFiles, ...)
# forward to the core builder unchanged.
#
# Orchestrating mode (source != null): pages in the source are rendered
# with content.template. `builderArgs` callback produces the full args for
# the core builder, gets { name, resolved, pages, staticDir }, where
#   pages.has "solution.md"     whether the source has that file
#   pages.render "solution.md"  its rendered text
# `defaultBuilderArgs` captures the tutorial-style shape (manifest minus
# name, body from index.md, static, .content-name rootFile) and kinds
# compose off it as needed.
{
  core,
  content,
  pkgs,
}:
let
  isPlainAttrs = v: builtins.isAttrs v && (v.type or null) != "derivation";

  mergeRootFiles =
    context: base: extra:
    if extra == null || extra == { } then
      base
    else if base == null then
      extra
    else if isPlainAttrs base && isPlainAttrs extra then
      base // extra
    else
      throw "${context}: generated rootFiles can only be merged with attrset rootFiles";

  applyRootFiles =
    context: args: extra:
    let
      merged = mergeRootFiles context (args.rootFiles or null) extra;
    in
    if merged == null then args else args // { rootFiles = merged; };

  # Arguments the builders take that are not the core builder's.
  builderOnlyArgs = [
    "env"
    "source"
    "templateDirs"
    "templateFunctions"
    "data"
    "nodeManifestArgs"
    "postResolve"
  ];

  # Default core-builder args for tutorial / training / course. Not used
  # by playground (no body) or challenge (adds solution).
  defaultBuilderArgs =
    {
      name,
      resolved,
      pages,
      staticDir,
    }:
    {
      inherit name;
      manifest = builtins.removeAttrs resolved [ "name" ];
      body = pages.render "index.md";
      static = staticDir;
      rootFiles = {
        ".content-name" = pkgs.writeText "content-name" resolved.name;
      };
    };

  # templatePages: the `pages` helper for a source directory. `vars` are
  # the template variables; `manifest` among them has its cover resolved
  # to the `__static__/...` string it publishes as.
  templatePages =
    {
      source,
      partials,
      functions,
      vars,
    }:
    {
      has = rel: builtins.pathExists (source + "/${rel}");
      render =
        rel:
        content.template.renderFile {
          dir = source;
          inherit partials functions vars;
        } (source + "/${rel}");
    };

  # templateManifest: a manifest as templates see it.
  templateManifest = manifest: (core.lib.resolve.resolveCover manifest).manifest;

  # resolve: the authored manifest as published in `env`, and the access
  # control the environment gives it (null: leave it as authored).
  resolve =
    {
      kind,
      name,
      env,
      manifest,
    }:
    {
      manifest = content.environment.resolveManifest {
        inherit env;
        defaultName = name;
        where = "content.mk${kind} ${name}";
      } manifest;
      accessControl = content.environment.accessControlFor env manifest;
    };

  # mkBuilder: a content builder for one kind.
  #
  #   postResolve  { env, accessControl }: resolved: resolved, the kind's
  #                own last word on the resolved manifest (where access
  #                control goes, for instance). `env` is the environment's
  #                view ({ id, isLive }).
  mkBuilder =
    {
      kind,
      coreBuilder,
      postResolve ? (_ctx: resolved: resolved),
      builderArgs ? defaultBuilderArgs,
    }:
    {
      name,
      env,
      manifest,
      source ? null,
      templateDirs ? [ ],
      templateFunctions ? { },
      data ? { },
      rootFiles ? null,
      ...
    }@args:
    let
      restArgs = builtins.removeAttrs args builderOnlyArgs;

      r = resolve {
        inherit
          kind
          name
          env
          manifest
          ;
      };
      envView = content.environment.view env;
      finalManifest = postResolve {
        env = envView;
        inherit (r) accessControl;
      } r.manifest;

      pages = templatePages {
        inherit source;
        partials = content.template.partialsFrom templateDirs;
        functions = templateFunctions;
        vars = {
          env = envView;
          manifest = templateManifest (finalManifest // { inherit kind; });
          inherit data;
        };
      };
    in
    coreBuilder (
      if source == null then
        restArgs
        // {
          inherit name;
          manifest = finalManifest;
        }
      else
        # Orchestrating mode: hand off to the kind's builderArgs, then merge
        # any caller-provided root sidecars.
        applyRootFiles "content.mk${kind}.rootFiles" (builderArgs {
          inherit name pages;
          resolved = finalManifest;
          staticDir = (core.discoverAssets source).static;
        }) rootFiles
    );
in
{
  inherit
    builderOnlyArgs
    mkBuilder
    defaultBuilderArgs
    applyRootFiles
    templatePages
    templateManifest
    resolve
    ;
}
