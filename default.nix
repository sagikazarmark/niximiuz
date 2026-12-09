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
      # The named environment that on-demand environments (previews and
      # workspaces) refer to for entries they don't include.
      fallbackEnvironment ? "staging",
      # The access control previews impose (anyone with the link, out of
      # listings). Workspaces impose none: like staging, they stay private.
      previewAccessControl ? {
        canList = [ "owner" ];
        canRead = [ "anyone" ];
        canStart = [ "anyone" ];
      },
      vars ? { }, # moduleArgs pass-through (kubeVersion, ...)

      # Per-entry template data. Called with bakeScope curried in so
      # repo-level wiring can reach module passthru. Templates read the
      # returned attrset as `@data.<key>...@`. Repo-specific conventions
      # (e.g. a `bake` key merging repo config with sibling vars.nix)
      # live in the caller's flake.nix; compose
      # `loaders.content.mkEntryData` if that pattern fits.
      data ?
        _scopeArgs: _name: _path:
        { },

      # Extra roots to scan for bake.nix modules beyond playgroundsDir.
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

      # Escape hatches
      extraBakeModuleArgs ? { },
      extraBakeLibExtensions ? _final: _prev: { },
      # Manifest-side helper namespace extensions. Manifests always get a
      # `lib` attrset; this hook layers repo-specific helpers onto it using
      # nixpkgs-overlay semantics (`final: prev: { ... }`). `env` is the
      # environment being built (content.mkEnvironment).
      extraManifestLibExtensions ?
        _name: _path: _env: _final: _prev:
        { },
      # Repo-specific manifest fields that are not helper functions. Use
      # `extraManifestLibExtensions` for anything that belongs under `lib`.
      extraManifestArgs ?
        _name: _path: _env:
        { },

      # Per-kind post-resolve hooks, keyed by plural kind
      # ({ playgrounds = env: resolved: resolved; courses = ...; }, `env`
      # being { id, isLive }). Each runs on the resolved manifest AFTER the
      # library's own transforms (environment name and title, access
      # control). Use these to layer repo-specific defaults like drive-size
      # budgets without forking the content builders.
      extraPostResolve ? { },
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

      # mkOnDemand: an environment built on request rather than as a
      # package. `include` lists the entries published in it
      # ([ { kind = "tutorial"; name = "foo"; } ], kinds singular);
      # references to anything else resolve to fallbackEnvironment. null
      # publishes everything in it.
      mkOnDemand =
        what: accessControl:
        {
          id,
          include ? null,
        }:
        if namedEnvironments ? ${id} then
          throw "${what}: \"${id}\" is a named environment"
        else
          content.mkEnvironment {
            inherit id accessControl;
            members = include;
            fallback =
              namedEnvironments.${fallbackEnvironment}
                or (throw "${what}: the fallback environment \"${fallbackEnvironment}\" is not a named environment");
          };

      # ---------- images ----------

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

      kinds = {
        playground = {
          dir = playgroundsDir;
          build = content.mkPlayground;
        };
        tutorial = {
          dir = tutorialsDir;
          build = content.mkTutorial;
        };
        challenge = {
          dir = challengesDir;
          build = content.mkChallenge;
        };
        training = {
          dir = trainingsDir;
          build = content.mkTraining;
        };
        course = {
          dir = coursesDir;
          build = content.mkCourse;
        };
        vendor = {
          dir = vendorsDir;
          build = content.mkVendor;
        };
      };

      pluralKinds = map (k: "${k}s") (builtins.attrNames kinds);

      unknownPostResolve = builtins.filter (k: !(builtins.elem k pluralKinds)) (
        builtins.attrNames extraPostResolve
      );

      # A kind's builder with its extraPostResolve hook, if any.
      buildWithHook =
        kind: k:
        if unknownPostResolve != [ ] then
          throw "mkContentPipeline: extraPostResolve has no kind ${lib.concatStringsSep ", " unknownPostResolve} (have: ${lib.concatStringsSep ", " pluralKinds})"
        else if extraPostResolve ? "${kind}s" then
          args: k.build (args // { postResolve = extraPostResolve."${kind}s"; })
        else
          k.build;

      entryPaths = builtins.mapAttrs (_: k: loaders.content.discoverManifests core k.dir) kinds;

      # Manifest helper surface. Mirrors nix-docker-bake's split between
      # plain args and a separately-extensible `lib` namespace so repos can
      # add manifest helpers without routing them through `extraManifestArgs`.
      manifestLibFor =
        name: path: e:
        lib.fix (
          final:
          let
            prev = {
              inherit (core) hashedCover;
              # `lib.nameOf "playground" "foo"`: the published name of
              # another entry in this environment.
              nameOf = env.nameOf names e;
            };
          in
          prev // (extraManifestLibExtensions name path e final prev)
        );

      manifestArgs = loaders.content.mkManifestArgs {
        inherit pkgs bakeScope;
        viewEnv = env.view;
        libFor = manifestLibFor;
        extras = extraManifestArgs;
      };

      # The authored name of every entry: { <kind> = { <entry> = name; }; },
      # read from the live manifests. Defaults to the directory name.
      names = builtins.mapAttrs (
        _kind:
        builtins.mapAttrs (
          entry: path:
          (import (path + "/manifest.nix") (manifestArgs entry path namedEnvironments.live)).name or entry
        )
      ) entryPaths;

      templateFunctions = e: {
        # `{% nameOf "playground" "foo" %}`
        nameOf = {
          params = [
            "string"
            "string"
          ];
          fn = a: env.nameOf names e (builtins.elemAt a 0) (builtins.elemAt a 1);
        };
      };

      collectors = loaders.content.mkCollectors {
        perKind = builtins.mapAttrs buildWithHook kinds;
        inherit core manifestArgs templateFunctions;
        templateDirs = loaders.content.mkTemplateDirs { globals = [ templatesDir ]; };
        data = data { inherit bakeScope; };
        extraRootFiles =
          name: path:
          if builtins.pathExists (path + "/bake.nix") && bakeFiles ? ${name} then
            { "docker-bake.json" = bakeFiles.${name}; }
          else
            { };
      };

      # forEnvironment: every entry built for one environment:
      # { playgrounds = { <entry> = drv; }; tutorials = ...; ... }. An
      # entry whose published name clashes with another's fails.
      forEnvironment =
        e:
        lib.mapAttrs' (
          kind: k:
          lib.nameValuePair "${kind}s" (
            builtins.mapAttrs (entry: drv: builtins.seq (env.checkUnique names e kind entry) drv) (
              collectors.${kind} k.dir e
            )
          )
        ) kinds;

      builtByEnvironment = builtins.mapAttrs (_: forEnvironment) namedEnvironments;

      # { <entry> = { <environment> = drv; }; } for one kind.
      byEntry =
        kind:
        builtins.mapAttrs (
          entry: _: builtins.mapAttrs (_: built: built."${kind}s".${entry}) builtByEnvironment
        ) entryPaths.${kind};
    in
    {
      bakeModules = modules;

      inherit bakeScope bakeFiles forEnvironment;

      environments = namedEnvironments;

      # preview { id = "pr-6"; include = [ { kind; name; } ... ]; }: every
      # entry built for a pull request preview, shaped like
      # `forEnvironment`'s result. Anyone with the link can see it.
      preview = args: forEnvironment (mkOnDemand "preview" previewAccessControl args);

      # workspace { id = "mark"; include = [ ... ]; }: the same for a
      # private working copy, such as one person's. Access is as authored,
      # owner-only by default, as on staging.
      workspace = args: forEnvironment (mkOnDemand "workspace" null args);

      # Named environments, nested: `<kind>s.<entry>.<environment>`.
      playgrounds = byEntry "playground";
      tutorials = byEntry "tutorial";
      challenges = byEntry "challenge";
      trainings = byEntry "training";
      courses = byEntry "course";
      vendors = byEntry "vendor";
    };
}
