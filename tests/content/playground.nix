{
  content,
  mockPkgs,
  core,
  ...
}:
let
  # Wrap core with a recording version of mkPlayground so content tests can
  # inspect exactly what the content hands down (manifest + other args),
  # without having to walk the generated shell script.
  recordingCore = core // {
    mkPlayground = args: {
      _mockMkPlaygroundArgs = args;
      _kind = "recorded-mkPlayground";
    };
  };

  contentR = import ../../lib/content {
    pkgs = mockPkgs;
    core = recordingCore;
  };

  live = content.mkEnvironment { id = "live"; };
  dev = content.mkEnvironment { id = "dev"; };
  preview = content.mkEnvironment {
    id = "pr-6";
    accessControl = {
      canList = [ "owner" ];
      canRead = [ "anyone" ];
      canStart = [ "anyone" ];
    };
  };

  authored = {
    name = "etcd-io";
    title = "Etcd Playground";
    description = "A key-value store.";
    public = true;
    playground = {
      machines = [
        {
          name = "etcd";
          drives = [ { source = "oci://ghcr.io/example/etcd:0123abcd"; } ];
        }
      ];
    };
  };

  build =
    env:
    contentR.mkPlayground {
      name = "etcd";
      inherit env;
      manifest = authored;
    };

  devArgs = (build dev)._mockMkPlaygroundArgs;
  devManifest = devArgs.manifest;
  liveManifest = (build live)._mockMkPlaygroundArgs.manifest;
  previewManifest = (build preview)._mockMkPlaygroundArgs.manifest;

  # Caller-supplied postResolve: stamps a marker on the manifest, and
  # reads a field the library wrote (access-control) to prove it runs
  # AFTER the library's own placement.
  hookLive =
    (contentR.mkPlayground {
      name = "hook";
      env = live;
      manifest = authored;
      postResolve =
        env: resolved:
        resolved
        // {
          playground = resolved.playground // {
            _hookEnv = env;
            _sawAccessControl = resolved.playground ? accessControl;
          };
        };
    })._mockMkPlaygroundArgs.manifest.playground;

  sourceFixture = ../fixtures/content/playgrounds/etcd;
  sourceManifest = import (sourceFixture + "/manifest.nix") {
    name = "etcd";
    env = content.environment.view dev;
  };

  orchestratedReadmeFallback = contentR.mkPlayground {
    name = "etcd";
    env = dev;
    source = sourceFixture;
    manifest = sourceManifest;
  };

  orchestratedExplicitMarkdown = contentR.mkPlayground {
    name = "etcd";
    env = dev;
    source = sourceFixture;
    manifest = sourceManifest // {
      markdown = "from manifest";
    };
  };
in
{
  # ---------- return shape ----------

  testMkPlaygroundIsABuilderCall = {
    expr = (build dev)._kind;
    expected = "recorded-mkPlayground";
  };

  # `name` param flows through unchanged to the core call.
  testMkPlaygroundNamePassedThrough = {
    expr = devArgs.name;
    expected = "etcd";
  };

  # ---------- environment transforms ----------

  testMkPlaygroundDevName = {
    expr = devManifest.name;
    expected = "etcd-io-dev";
  };

  testMkPlaygroundLiveName = {
    expr = liveManifest.name;
    expected = "etcd-io";
  };

  testMkPlaygroundPreviewName = {
    expr = previewManifest.name;
    expected = "etcd-io-pr-6";
  };

  testMkPlaygroundDevTitlePrefixed = {
    expr = devManifest.title;
    expected = "[DEV] Etcd Playground";
  };

  testMkPlaygroundLiveTitleUnchanged = {
    expr = liveManifest.title;
    expected = "Etcd Playground";
  };

  testMkPlaygroundPublicStripped = {
    expr = liveManifest ? public;
    expected = false;
  };

  testMkPlaygroundMachinesUntouched = {
    expr = devManifest.playground.machines;
    expected = authored.playground.machines;
  };

  # ---------- accessControl ----------

  # live and public → anyone.
  testMkPlaygroundLivePublicHasAccessControl = {
    expr = liveManifest.playground.accessControl;
    expected = content.publicAccessControl;
  };

  # dev ignores `public`; nothing authored → owner.
  testMkPlaygroundDevDefaultsToOwner = {
    expr = devManifest.playground.accessControl;
    expected = content.defaultAccessControl;
  };

  # The authored one wins outside live...
  testMkPlaygroundDevKeepsAuthoredAccessControl = {
    expr =
      (contentR.mkPlayground {
        name = "etcd";
        env = dev;
        manifest = authored // {
          playground.accessControl.canList = [ "x" ];
        };
      })._mockMkPlaygroundArgs.manifest.playground.accessControl;
    expected = {
      canList = [ "x" ];
    };
  };

  # ... and the environment's wins over everything.
  testMkPlaygroundPreviewAccessControl = {
    expr = previewManifest.playground.accessControl;
    expected = preview.accessControl;
  };

  # ---------- caller postResolve hook ----------

  testMkPlaygroundCallerPostResolveSeesEnv = {
    expr = hookLive._hookEnv;
    expected = {
      id = "live";
      isLive = true;
    };
  };

  # The library's access-control placement runs BEFORE the caller's hook.
  testMkPlaygroundCallerPostResolveComposesAfterLib = {
    expr = hookLive._sawAccessControl;
    expected = true;
  };

  # ---------- README fallback precedence ----------

  testMkPlaygroundOrchestratingFallsBackToReadmeMarkdown = {
    expr = orchestratedReadmeFallback._mockMkPlaygroundArgs.manifest.markdown;
    expected = "# Etcd on dev\n";
  };

  testMkPlaygroundExplicitMarkdownBeatsReadmeFallback = {
    expr = orchestratedExplicitMarkdown._mockMkPlaygroundArgs.manifest.markdown;
    expected = "from manifest";
  };

  # ---------- error cases ----------

  testMkPlaygroundRejectsShortTitle = {
    expr =
      (builtins.tryEval (
        builtins.deepSeq (contentR.mkPlayground {
          name = "etcd";
          env = dev;
          manifest = {
            title = "x";
            playground = { };
          };
        }) null
      )).success;
    expected = false;
  };
}
