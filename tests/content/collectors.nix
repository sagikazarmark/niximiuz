{
  mockPkgs,
  core,
  ...
}:
let
  # Recording-core captures args to every core builder.
  recordingCore = core // {
    mkPlayground = args: {
      _args = args;
      _kind = "rec-playground";
    };
    mkTutorial = args: {
      _args = args;
      _kind = "rec-tutorial";
    };
    mkChallenge = args: {
      _args = args;
      _kind = "rec-challenge";
    };
    mkTraining = args: {
      _args = args;
      _kind = "rec-training";
    };
    mkCourse = args: {
      _args = args;
      _kind = "rec-course";
    };
    mkVendor = args: {
      _args = args;
      _kind = "rec-vendor";
    };
  };

  # Templates render during evaluation, so the builders run for real
  # against the fixture tree; only the core builders are recorded.
  builderDeps = {
    core = recordingCore;
    content = import ../../lib/content {
      pkgs = mockPkgs;
      core = recordingCore;
    };
    pkgs = mockPkgs;
  };
  playgroundBuilder = import ../../lib/content/builders/playground.nix builderDeps;
  tutorialBuilder = import ../../lib/content/builders/tutorial.nix builderDeps;
  challengeBuilder = import ../../lib/content/builders/challenge.nix builderDeps;
  trainingBuilder = import ../../lib/content/builders/training.nix builderDeps;
  courseBuilder = import ../../lib/content/builders/course.nix builderDeps;
  vendorBuilder = import ../../lib/content/builders/vendor.nix builderDeps;

  presets = import ../../lib/loaders;
  inherit (builderDeps.content) environment mkEnvironment;

  live = mkEnvironment { id = "live"; };
  dev = mkEnvironment { id = "dev"; };

  # What the pipeline reads from the live manifests.
  names = {
    playground.etcd = "etcd-io";
  };

  manifestArgs = name: _path: env: {
    inherit name;
    env = environment.view env;
    lib.nameOf = environment.nameOf names env;
  };

  collectors = presets.content.mkCollectors {
    perKind = {
      playgrounds = playgroundBuilder.mkPlayground;
      tutorials = tutorialBuilder.mkTutorial;
      challenges = challengeBuilder.mkChallenge;
      trainings = trainingBuilder.mkTraining;
      courses = courseBuilder.mkCourse;
      vendors = vendorBuilder.mkVendor;
    };
    core = recordingCore;
    inherit manifestArgs;
    templateDirs = _path: [ ];
    data = _name: _path: { };
    templateFunctions = env: {
      nameOf = {
        params = [
          "string"
          "string"
        ];
        fn = a: environment.nameOf names env (builtins.elemAt a 0) (builtins.elemAt a 1);
      };
    };
    extraRootFiles =
      name: _path:
      if
        builtins.elem name [
          "etcd"
          "lb"
        ]
      then
        {
          "docker-bake.json" = mockPkgs.writeText "docker-bake-${name}.json" "{}";
        }
      else
        { };
  };

  root = ../fixtures/content;

  collect = kind: env: collectors.${kind} (root + "/${kind}") env;

  playgrounds = collect "playgrounds" dev;
  playgroundsLive = collect "playgrounds" live;
  tutorials = collect "tutorials" dev;
  tutorialsLive = collect "tutorials" live;
  challenges = collect "challenges" dev;
  trainings = collect "trainings" dev;
  courses = collect "courses" dev;
  vendors = collect "vendors" dev;
  vendorsLive = collect "vendors" live;
in
{
  # ---------- mkPlaygrounds ----------

  testMkPlaygroundsDiscoversEntries = {
    expr = builtins.sort builtins.lessThan (builtins.attrNames playgrounds);
    expected = [ "etcd" ];
  };

  testMkPlaygroundsCallsCoreBuilder = {
    expr = playgrounds.etcd._kind;
    expected = "rec-playground";
  };

  testMkPlaygroundsLivePublicAccessControl = {
    expr = playgroundsLive.etcd._args.manifest.playground.accessControl.canList;
    expected = [ "anyone" ];
  };

  testMkPlaygroundsDevDefaultAccessControl = {
    expr = playgrounds.etcd._args.manifest.playground.accessControl.canList;
    expected = [ "owner" ];
  };

  testMkPlaygroundsReadsReadme = {
    expr = playgrounds.etcd._args.manifest ? markdown;
    expected = true;
  };

  testMkPlaygroundsHasBakeRootFile = {
    expr = playgrounds.etcd._args.rootFiles ? "docker-bake.json";
    expected = true;
  };

  # ---------- mkTutorials ----------

  testMkTutorialsDiscoversEntries = {
    expr = builtins.attrNames tutorials;
    expected = [ "lb" ];
  };

  testMkTutorialsCallsCoreBuilder = {
    expr = tutorials.lb._kind;
    expected = "rec-tutorial";
  };

  # Pages are rendered for the environment, with the pipeline's
  # template functions.
  testMkTutorialsRendersBody = {
    expr = tutorials.lb._args.body;
    expected = "# Tutorial body\n\nPlay on etcd-io-dev (dev).\n";
  };

  testMkTutorialsRendersBodyLive = {
    expr = tutorialsLive.lb._args.body;
    expected = "# Tutorial body\n\nPlay on etcd-io (live).\n";
  };

  # Manifests get the environment's lib.
  testMkTutorialsManifestNameOf = {
    expr = tutorials.lb._args.manifest.playground.name;
    expected = "etcd-io-dev";
  };

  testMkTutorialsDevName = {
    expr = tutorials.lb._args.rootFiles.".content-name".text;
    expected = "lb-tutorial-dev";
  };

  # No authored name: the directory name.
  testMkChallengesNameDefaultsToDirectory = {
    expr = challenges."invisible-pod"._args.rootFiles.".content-name".text;
    expected = "invisible-pod-dev";
  };

  testMkTutorialsBodyIsString = {
    expr = builtins.isString tutorials.lb._args.body;
    expected = true;
  };

  testMkTutorialsHasContentNameRootFile = {
    expr = tutorials.lb._args.rootFiles ? ".content-name";
    expected = true;
  };

  testMkTutorialsMergesBakeRootFile = {
    expr = tutorials.lb._args.rootFiles ? "docker-bake.json";
    expected = true;
  };

  testMkTutorialsDevTitlePrefixed = {
    expr = tutorials.lb._args.manifest.title;
    expected = "[DEV] Load Balancing";
  };

  testMkTutorialsManifestStrippedOfName = {
    expr = tutorials.lb._args.manifest ? name;
    expected = false;
  };

  # ---------- mkChallenges ----------

  testMkChallengesDiscoversEntries = {
    expr = builtins.attrNames challenges;
    expected = [ "invisible-pod" ];
  };

  testMkChallengesCallsCoreBuilder = {
    expr = challenges."invisible-pod"._kind;
    expected = "rec-challenge";
  };

  testMkChallengesPassesBody = {
    expr = challenges."invisible-pod"._args.body != null;
    expected = true;
  };

  testMkChallengesPassesSolution = {
    expr = challenges."invisible-pod"._args.solution != null;
    expected = true;
  };

  testMkChallengesSolutionIsString = {
    expr = builtins.isString challenges."invisible-pod"._args.solution;
    expected = true;
  };

  testMkChallengesHasContentNameRootFile = {
    expr = challenges."invisible-pod"._args.rootFiles ? ".content-name";
    expected = true;
  };

  # ---------- mkTrainings ----------

  testMkTrainingsDiscoversEntries = {
    expr = builtins.attrNames trainings;
    expected = [ "workshop" ];
  };

  testMkTrainingsCallsCoreBuilder = {
    expr = trainings.workshop._kind;
    expected = "rec-training";
  };

  testMkTrainingsPassesBody = {
    expr = trainings.workshop._args.body != null;
    expected = true;
  };

  testMkTrainingsHasContentNameRootFile = {
    expr = trainings.workshop._args.rootFiles ? ".content-name";
    expected = true;
  };

  # ---------- mkCourses ----------
  # The collector hands each course its source tree; content.mkCourse
  # discovers lessons/ or modules/ below it.

  testMkCoursesDiscoversEntries = {
    expr = builtins.sort builtins.lessThan (builtins.attrNames courses);
    expected = [
      "modular"
      "simple"
    ];
  };

  testMkCoursesCallsCoreBuilder = {
    expr = courses.simple._kind;
    expected = "rec-course";
  };

  testMkCoursesBuildsLessonTree = {
    expr = builtins.sort builtins.lessThan (builtins.attrNames courses.simple._args.children);
    expected = [
      "01-first"
      "02-second"
    ];
  };

  # Node manifests see the same args as the course manifest (here the
  # test's manifestArgs: name, env, lib) plus nodeName.
  testMkCoursesNodeManifestArgs = {
    expr = courses.simple._args.children."01-first".manifest.description;
    expected = "first lesson on dev";
  };

  # ---------- mkVendors ----------

  testMkVendorsRendersIndex = {
    expr = vendors.acme._args.body;
    expected = "Play on etcd-io-dev (dev).\n";
  };

  testMkVendorsRendersIndexLive = {
    expr = vendorsLive.acme._args.body;
    expected = "Play on etcd-io (live).\n";
  };

  testMkVendorsRendersSubpages = {
    expr = vendors.acme._args.pages;
    expected."getting-started.md" = ''
      ---
      kind: page
      title: Getting started (dev)
      ---

      [Playground](/playgrounds/etcd-io-dev)
    '';
  };
}
