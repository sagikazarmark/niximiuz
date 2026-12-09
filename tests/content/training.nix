{
  content,
  mockPkgs,
  core,
  ...
}:
let
  recordingCore = core // {
    mkTraining = args: {
      _mockMkTrainingArgs = args;
      _kind = "recorded-mkTraining";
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
    contentR.mkTraining {
      name = "dagger-workshop";
      inherit env;
      manifest = {
        title = "Dagger Workshop";
      };
      body = "# Welcome";
      program = "# Program";
      units = {
        "unit-01.md" = "# Unit 1 for @env.id@";
      };
    };

  devArgs = (build dev)._mockMkTrainingArgs;
  liveManifest = (build live)._mockMkTrainingArgs.manifest;
in
{
  testMkTrainingIsABuilderCall = {
    expr = (build dev)._kind;
    expected = "recorded-mkTraining";
  };

  testMkTrainingProgramPassedThrough = {
    expr = devArgs.program;
    expected = "# Program";
  };

  testMkTrainingUnitsPassedThrough = {
    expr = devArgs.units."unit-01.md";
    expected = "# Unit 1 for @env.id@";
  };

  testMkTrainingBodyPassedThrough = {
    expr = devArgs.body;
    expected = "# Welcome";
  };

  testMkTrainingDevName = {
    expr = devArgs.manifest.name;
    expected = "dagger-workshop-dev";
  };

  testMkTrainingLiveName = {
    expr = liveManifest.name;
    expected = "dagger-workshop";
  };

  testMkTrainingDevTitlePrefixed = {
    expr = devArgs.manifest.title;
    expected = "[DEV] Dagger Workshop";
  };

  testMkTrainingNoAccessControl = {
    expr = (liveManifest ? accessControl) || (devArgs.manifest ? accessControl);
    expected = false;
  };
}
