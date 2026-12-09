{
  content,
  mockPkgs,
  core,
  ...
}:
let
  recordingCore = core // {
    mkChallenge = args: {
      _mockMkChallengeArgs = args;
      _kind = "recorded-mkChallenge";
    };
  };

  contentR = import ../../lib/content {
    pkgs = mockPkgs;
    core = recordingCore;
  };

  live = content.mkEnvironment { id = "live"; };
  dev = content.mkEnvironment { id = "dev"; };

  build =
    env:
    contentR.mkChallenge {
      name = "invisible-pod";
      inherit env;
      manifest = {
        title = "Invisible Pod";
        public = true;
      };
      body = "# Problem";
      solution = "# Answer for @env.id@";
    };

  devArgs = (build dev)._mockMkChallengeArgs;
  liveManifest = (build live)._mockMkChallengeArgs.manifest;
in
{
  testMkChallengeIsABuilderCall = {
    expr = (build dev)._kind;
    expected = "recorded-mkChallenge";
  };

  # Static mode renders nothing.
  testMkChallengeSolutionPassedThrough = {
    expr = devArgs.solution;
    expected = "# Answer for @env.id@";
  };

  testMkChallengeBodyPassedThrough = {
    expr = devArgs.body;
    expected = "# Problem";
  };

  testMkChallengeDevName = {
    expr = devArgs.manifest.name;
    expected = "invisible-pod-dev";
  };

  testMkChallengeLiveName = {
    expr = liveManifest.name;
    expected = "invisible-pod";
  };

  testMkChallengeDevTitlePrefixed = {
    expr = devArgs.manifest.title;
    expected = "[DEV] Invisible Pod";
  };

  testMkChallengeNoAccessControl = {
    expr = (liveManifest ? accessControl) || (devArgs.manifest ? accessControl);
    expected = false;
  };
}
