# niximiuz framework, core library, content-authoring SDK, loaders
# (storage conventions), and a top-level entrypoint.
{
  description = "niximiuz, content framework for iximiuz labs";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";
    treefmt-nix.url = "github:numtide/treefmt-nix";
    treefmt-nix.inputs.nixpkgs.follows = "nixpkgs";

    # labctl-bin: labctl's release binary, so publishing tools download
    # rather than build.
    labx.url = "github:sagikazarmark/labx";
    labx.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      self,
      nixpkgs,
      treefmt-nix,
      labx,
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
            pkgs = nixpkgs.legacyPackages.${system};
          }
        );

      treefmtFor =
        pkgs:
        treefmt-nix.lib.evalModule pkgs {
          projectRootFile = "flake.nix";
          programs.nixfmt.enable = true;
        };

      # Strip the `content` attr from `./lib/core`'s output so the content
      # layer is fed just the pure-core surface, not the combined bundle.
      pureCore = pkgs: removeAttrs (import ./lib/core { inherit pkgs; }) [ "content" ];

      # The niximiuz command line (cli/), versioned by this flake's revision,
      # with labctl's release binary: `pkgs` needs labx's overlay.
      niximiuzFor =
        pkgs:
        import ./cli {
          inherit pkgs;
          labctl = pkgs.labctl-bin;
          version = self.shortRev or self.dirtyShortRev or "dev";
        };
    in
    {
      # Library surface, four independently importable layers grouped
      # under `lib`. Consumers that only want core primitives use
      # `lib.core { inherit pkgs; }`; orchestrators compose with
      # `lib.content` + `lib.loaders`; flake-consumers hand an
      # `mkContentPipeline` output to `lib.flake.mkPackages` for the
      # flat projection into `packages.<system>.*`.
      lib = {
        # Core primitives (content bundled as `.content` for convenience).
        core = import ./lib/core;

        # Content-authoring SDK: higher-level interface that translates
        # environment / templating / access-control concepts down to the core
        # output format.
        content =
          { pkgs }:
          import ./lib/content {
            inherit pkgs;
            core = pureCore pkgs;
          };

        # Loaders: storage-convention readers. Walk repositories in the
        # iximiuz-standard shape (manifest.nix or default.nix / bake.nix / vars.nix
        # sidecars) and feed entries into the content builders. Pure
        # attrset of helpers; no `pkgs` at this layer.
        loaders = import ./lib/loaders;

        # Flake helpers: project the nested content-pipeline output
        # into the flat namespace `packages.<system>.*` requires, wrap
        # raw bake-file paths into derivations, etc.
        flake = { pkgs }: import ./lib/flake { inherit pkgs; };
      };

      # Top-level entrypoint: composes core + content + loaders with
      # iximiuz-standard repo conventions. Call with
      # `mkContentPipeline { pkgs; bake; root; registry; ... }`.
      inherit (import ./.) mkContentPipeline;

      # Shorthand for the 90% path: flatten an `mkContentPipeline` output
      # into `packages.<system>.*`. Equivalent to
      # `(lib.flake { inherit pkgs; }).mkPackages content`.
      mkPackages = { pkgs, content }: (import ./lib/flake { inherit pkgs; }).mkPackages content;

      # The same for one environment's content, such as a preview
      # (`content.preview { ... }`): `<kind>-<entry>` derivations.
      mkEnvironmentPackages =
        { pkgs, content }: (import ./lib/flake { inherit pkgs; }).flattenEnvironment content;

      # Every entry, as a list of `{ kind; name; }`, without building
      # anything. Equivalent to `(lib.flake { inherit pkgs; }).mkEntries
      # content`.
      mkEntries = { pkgs, content }: (import ./lib/flake { inherit pkgs; }).mkEntries content;

      # A JSON map of every entry to a hash of what it publishes, to find
      # the entries two revisions publish differently. Equivalent to
      # `(lib.flake { inherit pkgs; }).mkFingerprints content`.
      mkFingerprints = { pkgs, content }: (import ./lib/flake { inherit pkgs; }).mkFingerprints content;

      # A content repository's whole flake: packages, previews and
      # workspaces, fingerprints, checks and a dev shell, for every
      # system. Takes `nixpkgs`, optional `systems` and mkContentPipeline's
      # arguments (without `pkgs`). See lib/flake/mk-flake.nix.
      mkFlake = import ./lib/flake/mk-flake.nix {
        inherit (import ./.) mkContentPipeline;
        overlay = self.overlays.default;
      };

      # labx's overlay: `labctl-bin` (labctl's release binary, which the
      # dev shells use), `labctl` (built from source) and `labx`, plus
      # `niximiuz`, the command line. Building content needs none of them.
      overlays.default = nixpkgs.lib.composeExtensions labx.overlays.default (
        final: _: { niximiuz = niximiuzFor final; }
      );

      # The niximiuz command line (cli/): `nix run github:sagikazarmark/niximiuz -- --help`.
      # The dev shells (tools.nix) have it too.
      packages = forAllSystems (
        { pkgs, ... }:
        rec {
          niximiuz = (pkgs.extend self.overlays.default).niximiuz;
          default = niximiuz;
        }
      );

      formatter = forAllSystems ({ pkgs, ... }: (treefmtFor pkgs).config.build.wrapper);

      checks = forAllSystems (
        { pkgs, system }:
        {
          # Builds it, which shellchecks it.
          cli = self.packages.${system}.niximiuz;

          tests =
            pkgs.runCommand "niximiuz-tests"
              {
                nativeBuildInputs = [ pkgs.nix ];
                NIX_PATH = "nixpkgs=${nixpkgs}";
              }
              ''
                # nix wants to create its state dirs (/nix/var/nix/profiles)
                # on startup, which is not writable in the build sandbox.
                export HOME=$TMPDIR
                export NIX_STATE_DIR=$TMPDIR/nix/var/nix
                result=$(nix-instantiate --eval --strict \
                  --option experimental-features "" \
                  ${self}/tests/default.nix 2>&1) || {
                  echo "$result" >&2
                  exit 1
                }
                case "$result" in
                  *"all tests passed"*)
                    echo "$result"
                    touch $out
                    ;;
                  *)
                    echo "$result" >&2
                    exit 1
                    ;;
                esac
              '';

          formatting = (treefmtFor pkgs).config.build.check self;

          integration = import ./tests/integration.nix {
            inherit pkgs;
            core = self.lib.core { inherit pkgs; };
          };

          integration-content = import ./tests/integration-content.nix {
            inherit pkgs;
            content = (self.lib.core { inherit pkgs; }).content;
          };

          integration-course = import ./tests/integration-course.nix {
            inherit pkgs;
            core = self.lib.core { inherit pkgs; };
          };

          integration-pipeline = import ./tests/integration-pipeline.nix { inherit pkgs; };
        }
      );
    };
}
