{ core, ... }:
let
  inherit (core) mkCourse checkCourseManifest courseNodeDefaults;

  sampleManifest = {
    name = "khtw";
    title = "Kubernetes the Hard Way";
    createdAt = "2026-01-01";
  };

  validFullManifest = sampleManifest // {
    kind = "course";
  };

  courseMinimal = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
  };

  courseWithChildren = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    children = {
      "01-intro" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "Intro";
        };
      };
      "02-body" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "Body";
        };
      };
    };
  };

  courseThreeDeep = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    children = {
      "03-control-plane" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "Control Plane";
        };
        children = {
          "02-kube-apiserver" = {
            manifest = {
              kind = "lesson";
              description = "A lesson.";
              title = "API Server";
            };
            contentFiles = {
              "01-overview.md" = "# Overview";
              "02-intro.md" = "# Intro";
            };
          };
        };
      };
    };
  };

  courseNestedStatic = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    static = ../fixtures/discover;
    children = {
      "01-intro" = {
        manifest = {
          kind = "lesson";
          description = "A lesson.";
          title = "Intro";
        };
        static = ../fixtures/discover;
      };
    };
  };

  courseWithRootFiles = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    rootFiles = {
      "docker-bake.json" = ../fixtures/discover/regular-file.txt;
    };
  };

  # Child uses list-form contentFiles.
  courseChildListContentFiles = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    children = {
      "01-intro" = {
        manifest = {
          kind = "lesson";
          description = "A lesson.";
          title = "Intro";
        };
        contentFiles = [ ../fixtures/discover/regular-file.txt ];
      };
    };
  };

  # Child with a Nix-path cover, the cover should land in the child's
  # own __static__/ (not the root's), and the child's manifest cover
  # rewritten accordingly.
  courseChildCoverPath = mkCourse {
    name = "khtw";
    manifest = sampleManifest;
    children = {
      "01-intro" = {
        manifest = {
          kind = "lesson";
          description = "A lesson.";
          title = "Intro";
          cover = ../fixtures/discover/regular-file.txt;
        };
      };
    };
  };

  scriptMatches = pattern: s: builtins.match pattern s != null;

  # Forces the build script, where node validation happens.
  builds = drv: (builtins.tryEval (builtins.deepSeq drv.script true)).success;

  lesson = title: {
    manifest = {
      kind = "lesson";
      description = "A lesson.";
      inherit title;
    };
  };
in
{
  # --- courseNodeDefaults: name + slug, both required by the platform ---

  testCourseNodeDefaultsFromDir = {
    expr = courseNodeDefaults "03-metric-types" { title = "T"; };
    expected = {
      name = "03-metric-types";
      slug = "metric-types";
      title = "T";
    };
  };

  testCourseNodeDefaultsUnnumberedDir = {
    expr = (courseNodeDefaults "intro" { }).slug;
    expected = "intro";
  };

  # The slug follows an authored name.
  testCourseNodeDefaultsSlugFromAuthoredName = {
    expr = courseNodeDefaults "01-x" { name = "02-custom"; };
    expected = {
      name = "02-custom";
      slug = "custom";
    };
  };

  testCourseNodeDefaultsAuthoredSlugKept = {
    expr = (courseNodeDefaults "01-x" { slug = "mine"; }).slug;
    expected = "mine";
  };

  # --- modules and lessons need a description ---

  testMkCourseChildWithoutDescriptionRejected = {
    expr = builds (mkCourse {
      name = "c";
      manifest = sampleManifest;
      children."01-lesson".manifest = {
        kind = "lesson";
        title = "L";
      };
    });
    expected = false;
  };

  # The platform's lesson pages fail to load without one.
  testMkCourseWithoutCreatedAtRejected = {
    expr = builds (mkCourse {
      name = "c";
      manifest = builtins.removeAttrs sampleManifest [ "createdAt" ];
    });
    expected = false;
  };

  testMkCourseRootDescriptionOptional = {
    expr = builds (mkCourse {
      name = "c";
      manifest = builtins.removeAttrs sampleManifest [ "description" ];
    });
    expected = true;
  };

  # --- module/lesson 00-index.md is header-only ---

  testMkCourseRootBodyAllowed = {
    expr = builds (mkCourse {
      name = "c";
      manifest = sampleManifest;
      body = "# Course text";
    });
    expected = true;
  };

  testMkCourseChildBodyRejected = {
    expr = builds (mkCourse {
      name = "c";
      manifest = sampleManifest;
      children."01-lesson" = lesson "L" // {
        body = "text";
      };
    });
    expected = false;
  };

  testMkCourseGrandchildBodyRejected = {
    expr = builds (mkCourse {
      name = "c";
      manifest = sampleManifest;
      children."01-module" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "M";
        };
        children."01-lesson" = lesson "L" // {
          body = "";
        };
      };
    });
    expected = false;
  };

  # --- course → module → lesson is as deep as it goes ---

  testMkCourseTwoLevelsAllowed = {
    expr = builds courseThreeDeep;
    expected = true;
  };

  testMkCourseThreeLevelsRejected = {
    expr = builds (mkCourse {
      name = "c";
      manifest = sampleManifest;
      children."01-module" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "M";
        };
        children."01-lesson" = lesson "L" // {
          children."01-too-deep" = lesson "X";
        };
      };
    });
    expected = false;
  };

  testMkCourseName = {
    expr = courseMinimal.name;
    expected = "khtw";
  };

  testMkCourseRootUsesIndex = {
    expr = scriptMatches ".*cp .* \\$out/content/index\\.md.*" courseMinimal.script;
    expected = true;
  };

  testMkCourseRootDoesNotUseNumberedIndex = {
    expr = scriptMatches ".*00-index\\.md.*" courseMinimal.script;
    expected = false;
  };

  testMkCourseChildDirIntro = {
    expr = scriptMatches ".*mkdir -p \\$out/content/01-intro.*" courseWithChildren.script;
    expected = true;
  };

  testMkCourseChildDirBody = {
    expr = scriptMatches ".*mkdir -p \\$out/content/02-body.*" courseWithChildren.script;
    expected = true;
  };

  testMkCourseChildIntroUsesNumberedIndex = {
    expr = scriptMatches ".*cp .* \\$out/content/01-intro/00-index\\.md.*" courseWithChildren.script;
    expected = true;
  };

  testMkCourseChildBodyUsesNumberedIndex = {
    expr = scriptMatches ".*cp .* \\$out/content/02-body/00-index\\.md.*" courseWithChildren.script;
    expected = true;
  };

  testMkCourseNestedLessonIndex = {
    expr = scriptMatches ".*cp .* \\$out/content/03-control-plane/02-kube-apiserver/00-index\\.md.*" courseThreeDeep.script;
    expected = true;
  };

  testMkCourseNestedLessonOverviewFile = {
    expr = scriptMatches ".*cp .* \\$out/content/03-control-plane/02-kube-apiserver/01-overview\\.md.*" courseThreeDeep.script;
    expected = true;
  };

  testMkCourseNestedLessonIntroFile = {
    expr = scriptMatches ".*cp .* \\$out/content/03-control-plane/02-kube-apiserver/02-intro\\.md.*" courseThreeDeep.script;
    expected = true;
  };

  testMkCourseRootStatic = {
    expr = scriptMatches ".*mkdir -p \\$out/content/__static__.*" courseNestedStatic.script;
    expected = true;
  };

  testMkCourseChildStatic = {
    expr = scriptMatches ".*mkdir -p \\$out/content/01-intro/__static__.*" courseNestedStatic.script;
    expected = true;
  };

  testMkCourseRootFile = {
    expr = scriptMatches ".*cp .* \\$out/docker-bake\\.json.*" courseWithRootFiles.script;
    expected = true;
  };

  testMkCourseRootFileNotInsideContent = {
    expr = scriptMatches ".*\\$out/content/docker-bake\\.json.*" courseWithRootFiles.script;
    expected = false;
  };

  # Child with list-form contentFiles copies with basename.
  testMkCourseChildContentFilesList = {
    expr = scriptMatches ".*cp .* \\$out/content/01-intro/regular-file\\.txt.*" courseChildListContentFiles.script;
    expected = true;
  };

  # Child cover file lands in the child's __static__/ (not the root's).
  testMkCourseChildCoverInChildStatic = {
    expr = scriptMatches ".*regular-file\\.txt.*\\$out/content/01-intro/__static__/.*" courseChildCoverPath.script;
    expected = true;
  };

  # Child cover does NOT leak into the root __static__/.
  testMkCourseChildCoverNotInRootStatic = {
    expr = scriptMatches ".*\\$out/content/__static__/regular-file\\.txt.*" courseChildCoverPath.script;
    expected = false;
  };

  # --- checkCourseManifest ---
  testCheckCourseManifestPasses = {
    expr = checkCourseManifest validFullManifest;
    expected = validFullManifest;
  };

  testCheckCourseManifestThrowsWrongKind = {
    expr =
      (builtins.tryEval (checkCourseManifest (validFullManifest // { kind = "tutorial"; }))).success;
    expected = false;
  };

  testCheckCourseManifestThrowsMissingName = {
    expr =
      (builtins.tryEval (checkCourseManifest (builtins.removeAttrs validFullManifest [ "name" ])))
      .success;
    expected = false;
  };

  testCheckCourseManifestThrowsMissingTitle = {
    expr =
      (builtins.tryEval (checkCourseManifest (builtins.removeAttrs validFullManifest [ "title" ])))
      .success;
    expected = false;
  };

  testCheckCourseManifestThrowsMissingCreatedAt = {
    expr =
      (builtins.tryEval (checkCourseManifest (builtins.removeAttrs validFullManifest [ "createdAt" ])))
      .success;
    expected = false;
  };

  testCheckCourseManifestThrowsEmptyName = {
    expr = (builtins.tryEval (checkCourseManifest (validFullManifest // { name = ""; }))).success;
    expected = false;
  };
}
