# Access control set through the platform's API: kinds that don't keep it
# in their files carry it as an `.access-control.json` root file, which
# publishing applies. Playgrounds keep it in their manifest only.
{
  content,
  mockPkgs,
  core,
  ...
}:
let
  e = content.environment;

  record = kind: args: {
    _args = args;
    _kind = "recorded-${kind}";
  };

  contentR = import ../../lib/content {
    pkgs = mockPkgs;
    core = core // {
      mkTutorial = record "tutorial";
      mkChallenge = record "challenge";
      mkVendor = record "vendor";
      mkCourse = record "course";
      mkPlayground = record "playground";
    };
  };

  team = [
    "owner"
    "github:alice"
  ];

  teamAccess = {
    canList = [ "owner" ];
    canRead = team;
    canStart = team;
  };

  live = content.mkEnvironment { id = "live"; };
  staging = content.mkEnvironment { id = "staging"; };
  stagingForTeam = content.mkEnvironment {
    id = "staging";
    accessControl = teamAccess;
  };

  authored = {
    title = "Load Balancing 101";
    createdAt = "2026-01-01";
  };

  # The access control file a build hands to the core builder, decoded;
  # null when there is none.
  fileOf =
    built:
    let
      rootFiles = built._args.rootFiles or { };
    in
    if rootFiles ? ".access-control.json" then
      builtins.fromJSON rootFiles.".access-control.json".text
    else
      null;

  tutorial =
    env: manifest:
    contentR.mkTutorial {
      name = "lb-101";
      inherit env manifest;
      body = "";
    };
in
{
  # ---------- apiAccessControl ----------

  testApiAccessControlPreviewDefaultsToRead = {
    expr = e.apiAccessControl "tutorial" teamAccess;
    expected = teamAccess // {
      canPreview = team;
    };
  };

  testApiAccessControlKeepsExplicitPreview = {
    expr =
      (e.apiAccessControl "tutorial" (
        teamAccess
        // {
          canPreview = [ "anyone" ];
        }
      )).canPreview;
    expected = [ "anyone" ];
  };

  testApiAccessControlNoReadNoPreview = {
    expr = e.apiAccessControl "tutorial" { canList = [ "owner" ]; };
    expected = {
      canList = [ "owner" ];
    };
  };

  # Vendors have nothing to start.
  testApiAccessControlVendorDropsStart = {
    expr = e.apiAccessControl "vendor" teamAccess;
    expected = {
      canList = [ "owner" ];
      canPreview = team;
      canRead = team;
    };
  };

  # ---------- the root file ----------

  testTutorialCarriesEnvironmentAccessControl = {
    expr = fileOf (tutorial stagingForTeam authored);
    expected = teamAccess // {
      canPreview = team;
    };
  };

  # An environment without access control leaves the platform's as is.
  testTutorialNoFileWithoutAccessControl = {
    expr = fileOf (tutorial staging authored);
    expected = null;
  };

  testTutorialNoFileLiveByDefault = {
    expr = fileOf (tutorial live authored);
    expected = null;
  };

  # `public = true` opens up the live copy.
  testTutorialLivePublic = {
    expr = fileOf (tutorial live (authored // { public = true; }));
    expected = e.publicAccessControl // {
      canPreview = [ "anyone" ];
    };
  };

  testTutorialPublicOnlyLive = {
    expr = fileOf (tutorial staging (authored // { public = true; }));
    expected = null;
  };

  # The file sits next to the root files the builder adds itself.
  testTutorialKeepsContentName = {
    expr =
      (contentR.mkTutorial {
        name = "lb-101";
        env = stagingForTeam;
        manifest = authored;
        body = "";
        rootFiles = {
          extra = "x";
        };
      })._args.rootFiles
        ? extra;
    expected = true;
  };

  # Setting access control replaces all of it, and a challenge must say
  # who reads its solution: the owner, unless the environment says.
  testChallengeCarriesAccessControl = {
    expr = fileOf (
      contentR.mkChallenge {
        name = "lb-101";
        env = stagingForTeam;
        manifest = authored;
        body = "";
      }
    );
    expected = teamAccess // {
      canPreview = team;
      canReadSolution = [ "owner" ];
    };
  };

  testApiAccessControlChallengeKeepsExplicitSolution = {
    expr =
      (e.apiAccessControl "challenge" (
        teamAccess
        // {
          canReadSolution = team;
        }
      )).canReadSolution;
    expected = team;
  };

  testApiAccessControlSolutionOnlyForChallenges = {
    expr = (e.apiAccessControl "tutorial" teamAccess) ? canReadSolution;
    expected = false;
  };

  # Courses carry it through the API too: their files can't.
  testCourseCarriesAccessControl = {
    expr = fileOf (
      contentR.mkCourse {
        name = "hard-way";
        env = stagingForTeam;
        manifest = authored;
      }
    );
    expected = teamAccess // {
      canPreview = team;
    };
  };

  testVendorCarriesAccessControlWithoutStart = {
    expr = fileOf (
      contentR.mkVendor {
        name = "acme";
        env = stagingForTeam;
        manifest = authored;
      }
    );
    expected = {
      canList = [ "owner" ];
      canPreview = team;
      canRead = team;
    };
  };

  # Playgrounds keep access control in their manifest, nowhere else.
  testPlaygroundNoFile = {
    expr = fileOf (
      contentR.mkPlayground {
        name = "etcd";
        env = stagingForTeam;
        manifest = authored // {
          playground = { };
        };
      }
    );
    expected = null;
  };

  testPlaygroundManifestCarriesAccessControl = {
    expr =
      (contentR.mkPlayground {
        name = "etcd";
        env = stagingForTeam;
        manifest = authored // {
          playground = { };
        };
      })._args.manifest.playground.accessControl;
    expected = teamAccess;
  };
}
