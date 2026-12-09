{
  description = "niximiuz example content repository";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    bake.url = "github:sagikazarmark/nix-docker-bake/v0.9.0";
    bake.inputs.nixpkgs.follows = "nixpkgs";

    niximiuz.url = "path:..";
    niximiuz.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      bake,
      niximiuz,
    }:
    let
      systems = [
        "x86_64-linux"
        "aarch64-linux"
        "x86_64-darwin"
        "aarch64-darwin"
      ];
      forAllSystems =
        f:
        nixpkgs.lib.genAttrs systems (
          system:
          f {
            inherit system;
            pkgs = import nixpkgs {
              inherit system;
              overlays = [ niximiuz.overlays.default ];
            };
          }
        );

      contentFor =
        pkgs:
        niximiuz.mkContentPipeline {
          inherit pkgs;
          bake = bake.lib;
          root = ./.;
          registry = "ghcr.io/sagikazarmark/niximiuz/examples";
        };

      packagesFor =
        pkgs:
        niximiuz.mkPackages {
          inherit pkgs;
          content = contentFor pkgs;
        };
    in
    {
      # Every content + bake artifact the pipeline produces, flattened
      # into a single `packages.<system>.*` namespace. Adding a new
      # manifest.nix (or bake.nix) anywhere under playgrounds/ tutorials/
      # challenges/ ... surfaces here automatically, no flake edit.
      packages = forAllSystems ({ pkgs, ... }: packagesFor pkgs);

      # On-demand environments, which flake outputs can't enumerate:
      # `preview { id = "pr-6"; include = [ { kind; name; } ]; }` (a pull
      # request preview, anyone with the link) and `workspace { ... }` (a
      # private working copy) give `<kind>-<entry>` derivations.
      # `just build` builds from them for ids other than live and staging.
      legacyPackages = forAllSystems (
        { pkgs, ... }:
        let
          content = contentFor pkgs;
          packagesOf =
            built:
            niximiuz.mkEnvironmentPackages {
              inherit pkgs;
              content = built;
            };
        in
        {
          preview = args: packagesOf (content.preview args);
          workspace = args: packagesOf (content.workspace args);

          # `{ "<kind>/<entry>" = <sha256 of what it publishes>; }` as
          # JSON: `just changed` compares two revisions' to find the
          # entries to preview or release.
          fingerprints = niximiuz.mkFingerprints { inherit pkgs content; };
        }
      );

      # `nix flake check` from inside example/ exercises the full
      # pipeline (template rendering, bake scope wiring, environments)
      # independently from the niximiuz tests.
      checks = forAllSystems ({ pkgs, ... }: packagesFor pkgs);
    };
}
