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
# `defaultBuilderArgs` captures the tutorial-style shape (body from
# index.md, static). Publication sidecars are shared by both modes.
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

  # Arguments the builders take that are not the core builder's.
  builderOnlyArgs = [
    "env"
    "entryDir"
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

  # Keep the authored slug independent of resolution: nameOf and collision
  # checks read it even when two manifests reference one another.
  withContent =
    kind: args: resolved: drv:
    drv
    // {
      contentKind = kind;
      contentBaseName = args.manifest.name or args.name;
      contentName = resolved.name;
      contentTitle = resolved.title or resolved.name;
      contentSource = args.entryDir or (args.source or null);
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
      manifest = resolved;
      body = pages.render "index.md";
      static = staticDir;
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

      coreArgs =
        if source == null then
          builtins.removeAttrs args builderOnlyArgs // { manifest = resolved; }
        else
          builderArgs {
            inherit
              name
              env
              source
              templateDirs
              templateFunctions
              data
              resolved
              args
              ;
            pages = templatePages kind resolved args;
            staticDir = args.static or (core.discoverAssets source).static;
          };

      # Discovered entries use the same publication layout whether they
      # render a source tree or supply their own body. Standalone static
      # builders keep the resolved name in the header as before.
      separateName = kind != "playground" && (source != null || args ? entryDir);
      sidecars =
        lib.optionalAttrs separateName (contentNameFile resolved.name)
        // lib.optionalAttrs (!accessControlInFiles) (accessControlFile kind env manifest);
    in
    withContent kind args resolved (
      coreBuilder (
        coreArgs
        // {
          manifest =
            if separateName then builtins.removeAttrs coreArgs.manifest [ "name" ] else coreArgs.manifest;
          # Keep sidecars lazy: reading contentBaseName must not resolve public.
          rootFiles = mergeRootFiles "${label kind}.rootFiles" rootFiles sidecars;
        }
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
