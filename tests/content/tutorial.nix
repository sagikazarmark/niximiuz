{
  content,
  mockPkgs,
  core,
  ...
}:
let
  recordingCore = core // {
    mkTutorial = args: {
      _mockMkTutorialArgs = args;
      _kind = "recorded-mkTutorial";
    };
  };

  contentR = import ../../lib/content {
    pkgs = mockPkgs;
    core = recordingCore;
  };

  live = content.mkEnvironment { id = "live"; };
  dev = content.mkEnvironment { id = "dev"; };

  authored = {
    title = "Load Balancing 101";
    public = true;
  };

  build =
    env:
    contentR.mkTutorial {
      name = "lb-101";
      inherit env;
      manifest = authored;
      body = "# Intro for @env.id@";
    };

  devArgs = (build dev)._mockMkTutorialArgs;
  devManifest = devArgs.manifest;
  liveManifest = (build live)._mockMkTutorialArgs.manifest;

  # Caller-supplied postResolve: records what it saw.
  hookedArgs =
    (contentR.mkTutorial {
      name = "lb-101";
      env = dev;
      manifest = authored;
      body = "";
      postResolve =
        env: resolved:
        resolved
        // {
          _hookEnv = env;
          _sawName = resolved.name;
        };
    })._mockMkTutorialArgs;
in
{
  testMkTutorialIsABuilderCall = {
    expr = (build dev)._kind;
    expected = "recorded-mkTutorial";
  };

  testAuthoredNameDoesNotForcePublication = {
    expr =
      (contentR.mkTutorial {
        name = "directory";
        env = live;
        manifest = {
          name = "authored-name";
          public = throw "access control evaluated during name lookup";
        };
        postResolve = throw "manifest resolved during name lookup";
        body = throw "body evaluated during name lookup";
      }).contentBaseName;
    expected = "authored-name";
  };

  # ---------- passthrough to core ----------

  # `name` and `body` pass through unchanged: static mode renders nothing.
  testMkTutorialNamePassedThrough = {
    expr = devArgs.name;
    expected = "lb-101";
  };

  testMkTutorialBodyPassedThroughUnrendered = {
    expr = devArgs.body;
    expected = "# Intro for @env.id@";
  };

  # ---------- environment transforms ----------

  # The name defaults to the builder's `name`.
  testMkTutorialDevName = {
    expr = devManifest.name;
    expected = "lb-101-dev";
  };

  testMkTutorialLiveName = {
    expr = liveManifest.name;
    expected = "lb-101";
  };

  testMkTutorialDevTitlePrefixed = {
    expr = devManifest.title;
    expected = "[DEV] Load Balancing 101";
  };

  testMkTutorialLiveTitleUnchanged = {
    expr = liveManifest.title;
    expected = "Load Balancing 101";
  };

  # accessControl is not in a tutorial's files, public or not.
  testMkTutorialNoAccessControl = {
    expr = (liveManifest ? accessControl) || (liveManifest ? public) || (devManifest ? accessControl);
    expected = false;
  };

  # ---------- caller postResolve hook ----------

  testMkTutorialCallerPostResolveSeesEnv = {
    expr = hookedArgs.manifest._hookEnv;
    expected = {
      id = "dev";
      isLive = false;
    };
  };

  # The hook runs on the manifest as published in the environment.
  testMkTutorialCallerPostResolveSeesDerivedName = {
    expr = hookedArgs.manifest._sawName;
    expected = "lb-101-dev";
  };

  # The hook is the builder's, not the core builder's.
  testMkTutorialPostResolveNotForwarded = {
    expr = hookedArgs ? postResolve;
    expected = false;
  };

  # ---------- error cases ----------

  testMkTutorialRejectsBadName = {
    expr =
      (builtins.tryEval (
        builtins.deepSeq (contentR.mkTutorial {
          name = "t";
          env = dev;
          manifest = authored;
        }) null
      )).success;
    expected = false;
  };
}
