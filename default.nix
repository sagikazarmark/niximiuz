# Independent pipelines. mkFlake optionally connects them with mkBakeOverlay.
{
  mkBakePipeline = import ./lib/bake/pipeline.nix;
  mkBakeOverlay = import ./lib/bake/overlay.nix;

  mkContentPipeline =
    {
      pkgs,
      root,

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
      # Shared repository values for default.nix and contentOverlay.
      vars ? { },

      # Path overrides (defaults mirror the iximiuz-repo layout)
      playgroundsDir ? root + "/playgrounds",
      tutorialsDir ? root + "/tutorials",
      challengesDir ? root + "/challenges",
      trainingsDir ? root + "/trainings",
      coursesDir ? root + "/courses",
      vendorsDir ? root + "/vendors",
      templatesDir ? root + "/_templates",

      # Extend the entry's builder, lib, manifestArgs and template data
      # for both manifest.nix and default.nix, once per environment.
      contentOverlay ? _final: _prev: { },
    }:
    let
      inherit (pkgs) lib;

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
        inherit pkgs;
        viewEnv = env.view;
        libFor = _name: _path: _env: { inherit (core) hashedCover; };
      };

      entryLoaders = loaders.content.mkEntryLoaders {
        perKind = lib.genAttrs kinds.names (kind: content.${kinds.builderName kind});
        inherit core manifestArgs;
        contentOverlay = lib.composeExtensions (_final: _prev: { inherit vars; }) contentOverlay;
        templateDirs = loaders.content.mkTemplateDirs { globals = [ templatesDir ]; };
      };

      # Both projections start from the same <kind>s.<entry> = env: drv.
      entries = lib.mapAttrs' (kind: load: lib.nameValuePair "${kind}s" (load dirs.${kind})) entryLoaders;
      mapEntries = f: builtins.mapAttrs (_kind: byName: builtins.mapAttrs (_name: f) byName) entries;
      forEnvironment = e: mapEntries (build: build e);
    in
    {
      inherit forEnvironment;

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
