{ content, ... }:
let
  e = content.environment;

  live = content.mkEnvironment { id = "live"; };
  dev = content.mkEnvironment { id = "dev"; };
  preview = content.mkEnvironment {
    id = "pr-6";
    accessControl = {
      canRead = [ "anyone" ];
    };
    members = [
      {
        kind = "tutorial";
        name = "lb";
      }
    ];
    fallback = dev;
  };

  fails = v: !(builtins.tryEval (builtins.deepSeq v v)).success;

  resolve =
    env: manifest:
    e.resolveManifest {
      inherit env;
      defaultName = "etcd-dir";
      where = "test";
    } manifest;

  authored = {
    name = "etcd-io";
    title = "Etcd Playground";
    public = true;
    description = "A key-value store.";
  };

  names = {
    playground = {
      etcd = "etcd-io";
      lb = "lb-play";
    };
    tutorial = {
      lb = "lb-tutorial";
    };
  };

  # 71 characters: the longest authored name.
  longestName = builtins.concatStringsSep "" (builtins.genList (_: "a") 71);
  # 109 characters: the longest authored title.
  longestTitle = builtins.concatStringsSep "" (builtins.genList (_: "T") 109);
in
{
  # ---------- mkEnvironment ----------

  testMkEnvironmentLive = {
    expr = live.isLive;
    expected = true;
  };

  testMkEnvironmentDevNotLive = {
    expr = dev.isLive;
    expected = false;
  };

  testMkEnvironmentRejectsDots = {
    expr = fails (content.mkEnvironment { id = "pr.6"; });
    expected = true;
  };

  testMkEnvironmentRejectsUppercase = {
    expr = fails (content.mkEnvironment { id = "Dev"; });
    expected = true;
  };

  testMkEnvironmentRejectsLongIds = {
    expr = fails (content.mkEnvironment { id = "pr-123456"; });
    expected = true;
  };

  testMkEnvironmentAcceptsLongestId = {
    expr = (content.mkEnvironment { id = "pr-12345"; }).id;
    expected = "pr-12345";
  };

  testMkEnvironmentMembersNeedFallback = {
    expr = fails (
      content.mkEnvironment {
        id = "pr-6";
        members = [ ];
      }
    );
    expected = true;
  };

  testView = {
    expr = e.view preview;
    expected = {
      id = "pr-6";
      isLive = false;
    };
  };

  # ---------- names and titles ----------

  testDeriveNameLive = {
    expr = e.deriveName live "foo";
    expected = "foo";
  };

  testDeriveNameDev = {
    expr = e.deriveName dev "foo";
    expected = "foo-dev";
  };

  testDeriveNamePreview = {
    expr = e.deriveName preview "foo";
    expected = "foo-pr-6";
  };

  testDeriveTitleLive = {
    expr = e.deriveTitle live "Foo";
    expected = "Foo";
  };

  testDeriveTitleDev = {
    expr = e.deriveTitle dev "Foo";
    expected = "[DEV] Foo";
  };

  testDeriveTitlePreview = {
    expr = e.deriveTitle preview "Foo";
    expected = "[PR-6] Foo";
  };

  # ---------- resolveManifest ----------

  testResolveManifestLive = {
    expr = resolve live authored;
    expected = {
      name = "etcd-io";
      title = "Etcd Playground";
      description = "A key-value store.";
    };
  };

  testResolveManifestDev = {
    expr = resolve dev authored;
    expected = {
      name = "etcd-io-dev";
      title = "[DEV] Etcd Playground";
      description = "A key-value store.";
    };
  };

  testResolveManifestNameDefaults = {
    expr = (resolve dev { title = "Etcd Playground"; }).name;
    expected = "etcd-dir-dev";
  };

  testResolveManifestNoTitle = {
    expr = resolve dev { };
    expected = {
      name = "etcd-dir-dev";
    };
  };

  testResolveManifestLongestNameFits = {
    expr = builtins.stringLength (resolve preview { name = longestName; }).name;
    expected = 76;
  };

  testResolveManifestRejectsTooLongName = {
    expr = fails (resolve live { name = longestName + "a"; });
    expected = true;
  };

  testResolveManifestRejectsTooShortName = {
    expr = fails (resolve live { name = "abcd"; });
    expected = true;
  };

  testResolveManifestRejectsDottedName = {
    expr = fails (resolve live { name = "foo-bar.dev"; });
    expected = true;
  };

  testResolveManifestRejectsTrailingDash = {
    expr = fails (resolve live { name = "foo-bar-"; });
    expected = true;
  };

  testResolveManifestLongestTitleFits = {
    expr = builtins.stringLength (resolve preview { title = longestTitle; }).title;
    expected = 116;
  };

  testResolveManifestRejectsTooLongTitle = {
    expr = fails (resolve live { title = longestTitle + "T"; });
    expected = true;
  };

  testResolveManifestRejectsTooShortTitle = {
    expr = fails (resolve live { title = "Etcd"; });
    expected = true;
  };

  testResolveManifestRejectsNonBoolPublic = {
    expr = fails (resolve live { public = "yes"; });
    expected = true;
  };

  # ---------- access control ----------

  testAccessControlLivePublic = {
    expr = e.accessControlFor live authored;
    expected = content.publicAccessControl;
  };

  testAccessControlLiveNotPublic = {
    expr = e.accessControlFor live { };
    expected = null;
  };

  # `public` only opens up live.
  testAccessControlDevPublic = {
    expr = e.accessControlFor dev authored;
    expected = null;
  };

  # An environment's own access control wins.
  testAccessControlPreview = {
    expr = e.accessControlFor preview authored;
    expected = {
      canRead = [ "anyone" ];
    };
  };

  testPublicAccessControlShape = {
    expr = content.publicAccessControl;
    expected = {
      canList = [ "anyone" ];
      canRead = [ "anyone" ];
      canStart = [ "anyone" ];
    };
  };

  # ---------- nameOf ----------

  testNameOfLive = {
    expr = e.nameOf names live "playground" "etcd";
    expected = "etcd-io";
  };

  testNameOfDev = {
    expr = e.nameOf names dev "playground" "etcd";
    expected = "etcd-io-dev";
  };

  # Preview members resolve to the preview...
  testNameOfPreviewMember = {
    expr = e.nameOf names preview "tutorial" "lb";
    expected = "lb-tutorial-pr-6";
  };

  # ... everything else to the fallback, even with the same entry name.
  testNameOfPreviewFallback = {
    expr = e.nameOf names preview "playground" "lb";
    expected = "lb-play-dev";
  };

  testNameOfUnknownEntry = {
    expr = fails (e.nameOf names dev "playground" "nope");
    expected = true;
  };

  testNameOfUnknownKind = {
    expr = fails (e.nameOf names dev "playgrounds" "etcd");
    expected = true;
  };

  # ---------- checkUnique ----------

  testCheckUniqueOk = {
    expr = e.checkUnique names dev "playground" "etcd";
    expected = true;
  };

  testCheckUniqueSameName = {
    expr = fails (
      e.checkUnique {
        tutorial = {
          a = "foo-bar";
          b = "foo-bar";
        };
      } live "tutorial" "a"
    );
    expected = true;
  };

  # foo-bar's dev copy would be foo-bar-dev, a real tutorial.
  testCheckUniqueDerivedNameTaken = {
    expr = fails (
      e.checkUnique {
        tutorial = {
          a = "foo-bar";
          b = "foo-bar-dev";
        };
      } dev "tutorial" "a"
    );
    expected = true;
  };

  # Live has no suffix to clash with.
  testCheckUniqueDerivedNameLiveOk = {
    expr = e.checkUnique {
      tutorial = {
        a = "foo-bar";
        b = "foo-bar-dev";
      };
    } live "tutorial" "a";
    expected = true;
  };

  # Kinds are separate namespaces.
  testCheckUniqueAcrossKinds = {
    expr = e.checkUnique {
      tutorial.a = "foo-bar";
      playground.a = "foo-bar";
    } live "tutorial" "a";
    expected = true;
  };
}
