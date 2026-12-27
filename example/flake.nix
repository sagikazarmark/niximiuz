{
  description = "niximiuz example content repository";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

    bake.url = "github:sagikazarmark/nix-docker-bake/v0.9.0";
    bake.inputs.nixpkgs.follows = "nixpkgs";

    niximiuz.url = "path:..";
    niximiuz.inputs.nixpkgs.follows = "nixpkgs";
  };

  # Every entry under playgrounds/, tutorials/, challenges/, ... surfaces
  # as packages.<system>.<kind>-<entry>-<environment> without touching
  # this file. legacyPackages holds the on-demand environments
  # (`preview { id; }`, `workspace { id; }`), which `just build`
  # uses for ids other than live and staging, and the fingerprints
  # `niximiuz changed` compares. devShells.default has the recipes' tools,
  # like devenv.nix. `nix flake check` builds every entry.
  outputs =
    {
      nixpkgs,
      bake,
      niximiuz,
      ...
    }:
    niximiuz.mkFlake {
      inherit nixpkgs;
      root = ./.;
      bake = {
        lib = bake.lib;
        registry = "ghcr.io/sagikazarmark/niximiuz/examples";
      };
    };
}
