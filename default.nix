# Top-level entrypoint. Composes core + content + loaders with the
# iximiuz conventions baked in (amd64-only platforms, ubuntu rootfs,
# live/staging environments plus on-demand previews and workspaces, content-addressed
# image tags, standard content-directory layout). A consumer's flake.nix
# typically only needs to set registry, vars, and root.
{
  mkContentPipeline =
    {
      # Required inputs
      pkgs,
      bake,
      root,
      registry,

      # Optional knobs
      defaultRoot ? "docker-image://ghcr.io/iximiuz/labs/rootfs:ubuntu-24-04",
      # Named environments besides live, each built for every entry:
      # { <id> = { accessControl ? null; }; }. Empty = live only. `staging`
      # is what the main branch deploys, waiting to go live.
      environments ? {
        staging = { };
      },
      # The access control previews impose (anyone with the link, out of
      # listings). Workspaces impose none: like staging, they stay private.
      previewAccessControl ? {
        canList = [ "owner" ];
        canRead = [ "anyone" ];
        canStart = [ "anyone" ];
      },
      vars ? { }, # moduleArgs pass-through (kubeVersion, ...)

      # Explicit roots must exist; the conventional playgrounds/ is optional.
      extraImageRoots ? [ ],

      # Explicit bake.nix modules to include in the bake scope. Useful for
      # consuming modules exposed by another flake without scanning its source
      # tree or projecting unrelated modules into this content pipeline.
      extraBakeModules ? { },

      # Path overrides (defaults mirror the iximiuz-repo layout)
      playgroundsDir ? root + "/playgrounds",
      tutorialsDir ? root + "/tutorials",
      challengesDir ? root + "/challenges",
      trainingsDir ? root + "/trainings",
      coursesDir ? root + "/courses",
      vendorsDir ? root + "/vendors",
      templatesDir ? root + "/_templates",

      # Bake-only arguments override shared vars. Bake helpers are shared
      # by all environments.
      extraBakeModuleArgs ? { },
      extraBakeLibExtensions ? _final: _prev: { },

      # Extend the entry's builder, lib, manifestArgs and template data
      # for both manifest.nix and default.nix, once per environment.
      contentOverlay ? _final: _prev: { },
    }:
    let
      inherit (pkgs) lib;

      platforms = [ "linux/amd64" ]; # iximiuz convention

      loaders = import ./lib/loaders;
      core = import ./lib/core { inherit pkgs; };
      content = core.content;
      env = content.environment;

      # ---------- environments ----------

      namedEnvironments = {
        live = content.mkEnvironment { id = "live"; };
      }
      // builtins.mapAttrs (id: opts: content.mkEnvironment (opts // { inherit id; })) environments;

      # On-demand environments are addressed by id. Callers select which
      # entries to build or push from the resulting set.
      mkOnDemand =
        what: accessControl:
        { id }:
        if namedEnvironments ? ${id} then
          throw "${what}: \"${id}\" is a named environment"
        else
          content.mkEnvironment { inherit id accessControl; };

      # ---------- images ----------

      invalidImageRoot = lib.findFirst (dir: !lib.filesystem.pathIsDirectory dir) null extraImageRoots;
      imageRoots = extraImageRoots ++ [ playgroundsDir ];
      discoveredBakeModules = builtins.foldl' (
        acc: dir: acc // loaders.bake.discoverBakeModules dir
      ) { } imageRoots;
      modules = extraBakeModules // discoveredBakeModules;

      # Images do not depend on the environment: every environment uses
      # the same content-addressed tags, so promoting content from staging to
      # live pushes no new image.
      bakeScope = loaders.bake.mkScope {
        inherit bake modules;
        moduleArgs = {
          inherit registry defaultRoot platforms;
        }
        // vars
        // extraBakeModuleArgs;
        lib =
          final: prev:
          {
            # Filter that excludes Nix tooling files from an imported
            # Docker context, so edits to those files do not invalidate
            # the context store-path hash. Consumed via
            # `lib.mkContextWith { path = ./.; filter = lib.nixFileFilter; }`.
            nixFileFilter =
              p: _t:
              !(builtins.elem (baseNameOf p) [
                "bake.nix"
                "default.nix"
                "manifest.nix"
              ]);

            # Shorthand for `lib.mkTarget` with the iximiuz defaults:
            # single-arch, rooted on the shared base rootfs. Targets
            # whose root is a chained image should call `lib.mkTarget`
            # directly and pass their own `contexts.root`.
            mkRootTarget =
              args:
              prev.mkTarget (
                {
                  inherit platforms;
                  contexts.root = defaultRoot;
                }
                // args
              );

            # Content-addressed tag: `lib.tagTarget "path" target` tags
            # the target `<registry>/<path>:<hash>` and sets
            # `passthru.imageRef` for manifests to use.
            tagTarget =
              path: target:
              core.lib.image.tagTarget {
                inherit path target;
                repository = registry;
              };

            # camelCase → UPPER_SNAKE attrset transform for Dockerfile
            # ARGs.
            toBuildArgs = core.lib.toBuildArgs;
          }
          // (extraBakeLibExtensions final prev);
      };

      bakeFiles = loaders.bake.collectBakeFiles {
        inherit bake;
        scope = bakeScope;
      };

      # ---------- content ----------

      kinds = import ./lib/content/kinds.nix { inherit lib; };
      dirs = {
        playground = playgroundsDir;
        tutorial = tutorialsDir;
        challenge = challengesDir;
        training = trainingsDir;
        course = coursesDir;
        vendor = vendorsDir;
      };

      manifestArgs = loaders.content.mkManifestArgs {
        inherit pkgs bakeScope;
        viewEnv = env.view;
        libFor = _name: _path: _env: { inherit (core) hashedCover; };
      };

      entryLoaders = loaders.content.mkEntryLoaders {
        perKind = lib.genAttrs kinds.names (kind: content.${kinds.builderName kind});
        inherit core manifestArgs contentOverlay;
        templateDirs = loaders.content.mkTemplateDirs { globals = [ templatesDir ]; };
        extraRootFiles =
          name: path:
          if builtins.pathExists (path + "/bake.nix") && bakeFiles ? ${name} then
            { "docker-bake.json" = bakeFiles.${name}; }
          else
            { };
      };

      # Both projections start from the same <kind>s.<entry> = env: drv.
      entries = lib.mapAttrs' (kind: load: lib.nameValuePair "${kind}s" (load dirs.${kind})) entryLoaders;
      mapEntries = f: builtins.mapAttrs (_kind: byName: builtins.mapAttrs (_name: f) byName) entries;
      forEnvironment = e: mapEntries (build: build e);
    in
    assert lib.assertMsg (invalidImageRoot == null)
      "mkContentPipeline: extraImageRoots: expected an existing directory at ${toString invalidImageRoot}";
    {
      bakeModules = modules;

      inherit bakeScope bakeFiles forEnvironment;

      environments = namedEnvironments;

      # preview { id = "pr-6"; }: every
      # entry built for a pull request preview, shaped like
      # `forEnvironment`'s result. Anyone with the link can see it.
      preview = args: forEnvironment (mkOnDemand "preview" previewAccessControl args);

      # workspace { id = "mark"; }: the same for a
      # private working copy, such as one person's. Access is as authored,
      # owner-only by default, as on staging.
      workspace = args: forEnvironment (mkOnDemand "workspace" null args);
    }
    # Named environments, nested: `<kind>s.<entry>.<environment>`.
    // mapEntries (build: builtins.mapAttrs (_: build) namedEnvironments);
}
