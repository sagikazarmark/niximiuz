{
  mockPkgs,
  core,
  ...
}:
let
  loaders = import ../../lib/loaders;

  manifestArgs = loaders.content.mkManifestArgs {
    pkgs = mockPkgs;
    viewEnv = core.content.environment.view;
    libFor = _name: _path: env: {
      inherit (core) hashedCover;
      custom = "helper for ${env.id}";
    };
    extras = name: _path: env: {
      passthru = "${name}-${env.id}";
    };
  };

  args = manifestArgs "demo" ./. (core.content.mkEnvironment { id = "dev"; });
in
{
  testMkManifestArgsInjectsLib = {
    expr = builtins.attrNames args.lib;
    expected = [
      "custom"
      "hashedCover"
    ];
  };

  testMkManifestArgsLibCarriesHelpers = {
    expr = builtins.isFunction args.lib.hashedCover && args.lib.custom == "helper for dev";
    expected = true;
  };

  testMkManifestArgsStillMergesExtras = {
    expr = args.passthru;
    expected = "demo-dev";
  };

  # Manifests see the environment's view, not its internals.
  testMkManifestArgsEnvView = {
    expr = args.env;
    expected = {
      id = "dev";
      isLive = false;
    };
  };
}
