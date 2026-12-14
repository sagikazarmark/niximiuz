# Shared orchestrator for content builders. Translates one entry from its
# authoring shape into a core-builder call for one environment.
#
# Every builder resolves the authored manifest the same way (`resolve`):
# name and title derived for the environment, the environment's access
# control placed where the kind keeps it, then the caller's `postResolve`
# hook.
#
# Static mode (source == null): caller-supplied `restArgs` (body, static,
# rootFiles, ...) forward to the core builder unchanged, next to the
# resolved manifest.
#
# Orchestrating mode (source != null): pages in the source are rendered
# with content.template. The kind's `builderArgs` callback produces the
# full args for the core builder from
#   { name, env, source, templateDirs, templateFunctions, data,
#     resolved, pages, staticDir, args }
# where
#   pages.has "solution.md"     whether the source has that file
#   pages.render "solution.md"  its rendered text
#   args                        the builder's own arguments, for
#                               kind-specific ones
# `defaultBuilderArgs` captures the tutorial-style shape (manifest minus
# name, body from index.md, static, .content-name rootFile) and kinds
# compose off it as needed.
{
  core,
  content,
  pkgs,
}:
let
  inherit (pkgs) lib;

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

  # label: the builder's name in errors, "content.mkPlayground".
  label =
    kind: "content.mk${lib.toUpper (builtins.substring 0 1 kind)}${builtins.substring 1 (-1) kind}";

  # withContent: the content's name and title on the platform, as the
  # environment derives them from the resolved manifest, as the
  # derivation's `contentName` (the slug) and `contentTitle` (the name
  # when the manifest has no title), and its source directory as
  # `contentSource` (null without one), to read without building.
  # Attributes only: the output stays the same.
  withContent =
    resolved: source: drv:
    drv
    // {
      contentName = resolved.name;
      contentTitle = resolved.title or resolved.name;
      contentSource = source;
    };

  # contentNameFile: the `.content-name` root file carrying the slug, which
  # stays out of the manifest header.
  contentNameFile = name: {
    ".content-name" = pkgs.writeText "content-name" name;
  };

  # accessControlFile: the `.access-control.json` root file, for kinds
  # whose access control is set through the platform's API rather than
  # kept in their files: the access control `env` gives the authored
  # manifest (content.environment.apiAccessControl), none when it gives
  # none. Publishing applies the file.
  accessControlFile =
    kind: env: manifest:
    let
      accessControl = content.environment.accessControlFor env manifest;
    in
    lib.optionalAttrs (accessControl != null) {
      ".access-control.json" = pkgs.writeText "access-control.json" (
        builtins.toJSON (content.environment.apiAccessControl kind accessControl)
      );
    };

  # Default core-builder args for tutorial / training / challenge. Not
  # used by playground (no body) or course (renders its own tree).
  defaultBuilderArgs =
    {
      name,
      resolved,
      pages,
      staticDir,
      ...
    }:
    {
      inherit name;
      manifest = builtins.removeAttrs resolved [ "name" ];
      body = pages.render "index.md";
      static = staticDir;
      rootFiles = contentNameFile resolved.name;
    };

  # templatePages: the `pages` helper for a source directory. Templates
  # see the resolved manifest, including the published kind and cover.
  templatePages =
    kind: resolved:
    {
      source,
      env,
      templateDirs ? [ ],
      templateFunctions ? { },
      data ? { },
      ...
    }:
    let
      partials = content.template.partialsFrom templateDirs;
      vars = {
        env = content.environment.view env;
        manifest = templateManifest (resolved // { inherit kind; });
        inherit data;
      };
    in
    {
      has = rel: builtins.pathExists (source + "/${rel}");
      render =
        rel:
        content.template.renderFile {
          dir = source;
          functions = templateFunctions;
          inherit partials vars;
        } (source + "/${rel}");
    };

  # templateManifest: a manifest as templates see it.
  templateManifest = manifest: (core.lib.resolve.resolveCover manifest).manifest;

  noHook = _: resolved: resolved;

  # resolve: the authored manifest as published in `env`.
  #
  #   placeAccessControl  accessControl: resolved: resolved, where the kind
  #                       keeps the access control the environment gives
  #                       (null: leave it as authored)
  #   postResolve         env: resolved: resolved, the caller's last word
  #                       (`env` being the environment's view, { id, isLive })
  resolve =
    {
      kind,
      name,
      env,
      manifest,
      placeAccessControl ? noHook,
      postResolve ? noHook,
    }:
    postResolve (content.environment.view env) (
      placeAccessControl (content.environment.accessControlFor env manifest) (
        content.environment.resolveManifest {
          inherit env;
          defaultName = name;
          where = "${label kind} ${name}";
        } manifest
      )
    );

  # mkBuilder: a content builder for one kind. `placeAccessControl` as for
  # `resolve`; the builder takes the caller's `postResolve`. Unless
  # `accessControlInFiles` (playgrounds, whose manifest is the only place
  # the platform reads it from), the output carries `accessControlFile`.
  mkBuilder =
    {
      kind,
      coreBuilder,
      placeAccessControl ? noHook,
      builderArgs ? defaultBuilderArgs,
      accessControlInFiles ? false,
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
      postResolve ? noHook,
      ...
    }@args:
    let
      restArgs = builtins.removeAttrs args builderOnlyArgs;

      accessControlRootFiles = if accessControlInFiles then { } else accessControlFile kind env manifest;

      resolved = resolve {
        inherit
          kind
          name
          env
          manifest
          placeAccessControl
          postResolve
          ;
      };

      pages = templatePages kind resolved args;
    in
    withContent resolved source (
      coreBuilder (
        applyRootFiles "${label kind}.rootFiles" (
          if source == null then
            restArgs
            // {
              inherit name;
              manifest = resolved;
            }
          else
            # Orchestrating mode: hand off to the kind's builderArgs, then merge
            # any caller-provided root sidecars.
            applyRootFiles "${label kind}.rootFiles" (builderArgs {
              inherit
                name
                env
                source
                templateDirs
                templateFunctions
                data
                resolved
                pages
                args
                ;
              staticDir = (core.discoverAssets source).static;
            }) rootFiles
        ) accessControlRootFiles
      )
    );
in
{
  inherit
    accessControlFile
    builderOnlyArgs
    contentNameFile
    defaultBuilderArgs
    mkBuilder
    resolve
    templateManifest
    templatePages
    withContent
    ;
}
