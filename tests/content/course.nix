{
  mockPkgs,
  core,
  ...
}:
let
  recordingCore = core // {
    mkCourse = args: {
      _mockMkCourseArgs = args;
      _kind = "recorded-mkCourse";
    };
  };

  contentR = import ../../lib/content {
    pkgs = mockPkgs;
    core = recordingCore;
  };

  authored = {
    name = "";
    title = "Kubernetes the Hard Way";
    channels = {
      live = {
        name = "khtw";
        public = true;
      };
      dev = {
        name = "khtw.dev";
      };
    };
  };

  childrenTree = {
    "01-module" = {
      manifest = {
        kind = "module";
        title = "Module One";
        description = "# Module for __CHANNEL__";
      };
      children = {
        "01-lesson" = {
          manifest = {
            kind = "lesson";
            title = "Lesson One";
            description = "see oci://x:__CHANNEL__ for details";
          };
          contentFiles = {
            "notes.md" = "notes for __CHANNEL__ channel";
          };
        };
      };
    };
  };

  built = contentR.mkCourse {
    name = "khtw";
    manifest = authored;
    children = childrenTree;
  };

  devArgs = built.dev._mockMkCourseArgs;
  liveArgs = built.live._mockMkCourseArgs;

  # ---------- orchestrating mode (source tree on disk) ----------

  # Pages render during evaluation; mockPkgs.writeText keeps each page's
  # text so tests can read it back.
  fromSource =
    name: dir:
    contentR.mkCourse {
      inherit name;
      source = dir;
      templateDirs = [ (dir + "/templates") ];
      loadManifest = channel: import (dir + "/manifest.nix") { inherit name channel; };
    };

  fixtures = ../fixtures/content/courses;
  simpleSrc = fixtures + "/simple";
  modularSrc = fixtures + "/modular";

  simpleDev = (fromSource "simple" simpleSrc).dev._mockMkCourseArgs;
  modularDev = (fromSource "modular" modularSrc).dev._mockMkCourseArgs;
  modularLive = (fromSource "modular" modularSrc).live._mockMkCourseArgs;

  sorted = builtins.sort builtins.lessThan;

  invalidBuilds =
    fixture:
    let
      built = fromSource fixture (../fixtures/courses-invalid + "/${fixture}");
    in
    (builtins.tryEval (builtins.deepSeq built.live._mockMkCourseArgs true)).success;
in
{
  # ---------- orchestrating: simple course (lessons/) ----------

  testMkCourseSourceSimpleLessons = {
    expr = sorted (builtins.attrNames simpleDev.children);
    expected = [
      "01-first"
      "02-second"
    ];
  };

  testMkCourseSourceLessonKindInjected = {
    expr = simpleDev.children."02-second".manifest.kind;
    expected = "lesson";
  };

  # Node manifest.nix gets the course args plus nodeName; __CHANNEL__ is
  # substituted like everywhere else.
  testMkCourseSourceLessonManifestArgs = {
    expr = {
      inherit (simpleDev.children."01-first".manifest) name description;
    };
    expected = {
      name = "01-first";
      description = "first lesson on dev (dev)";
    };
  };

  # The platform requires a name on every module and lesson; it defaults
  # to the directory name.
  testMkCourseSourceLessonNameDefaultsToDir = {
    expr = simpleDev.children."02-second".manifest.name;
    expected = "02-second";
  };

  testMkCourseSourceModuleNameDefaultsToDir = {
    expr = modularDev.children."01-intro".manifest.name;
    expected = "01-intro";
  };

  # slug (also required) defaults to the name minus its number prefix.
  testMkCourseSourceLessonSlugDefault = {
    expr = simpleDev.children."02-second".manifest.slug;
    expected = "second";
  };

  testMkCourseSourceModuleSlugDefault = {
    expr = modularDev.children."01-intro".manifest.slug;
    expected = "intro";
  };

  testMkCourseSourceAuthoredSlugKept = {
    expr = {
      inherit (modularDev.children."02-deep".children."01-first".manifest) name slug;
    };
    expected = {
      name = "01-first";
      slug = "going-deeper";
    };
  };

  # Plain-attrset node manifests work too.
  testMkCourseSourceLessonPlainManifest = {
    expr = simpleDev.children."02-second".manifest.title;
    expected = "Second";
  };

  testMkCourseSourceLessonTitleNotPrefixed = {
    expr = simpleDev.children."01-first".manifest.title;
    expected = "First";
  };

  # Only numbered pages are published; NOTES.md stays behind.
  testMkCourseSourceLessonPages = {
    expr = sorted (builtins.attrNames simpleDev.children."01-first".contentFiles);
    expected = [
      "01-overview.md"
      "02-details.md"
    ];
  };

  # Lesson pages see the lesson as manifest, plus the course and channel.
  testMkCourseSourceLessonPageRendered = {
    expr = simpleDev.children."01-first".contentFiles."01-overview.md".text;
    expected = "Lesson First of DEV: Simple Course (dev)\n";
  };

  # Blocks resolve in the lesson's directory; partials
  # come from the course's templates/ and the lesson's own.
  testMkCourseSourceLessonPageFunctions = {
    expr = simpleDev.children."01-first".contentFiles."02-details.md".text;
    expected = ''
      # Details

      ```sh
      apt-get install -y foo
      ```

      Questions about DEV: Simple Course? Ask the author.
      Lesson-level partial for First
    '';
  };

  # A lesson's templates/ is not a page and does not leak to siblings.
  testMkCourseSourceLessonPartialsAreLessonLocal = {
    expr =
      (builtins.tryEval (
        contentR.template.render {
          partials = contentR.template.partialsFrom [ (simpleSrc + "/templates") ];
        } ''{% include "note" %}''
      )).success;
    expected = false;
  };

  testMkCourseSourceLessonStatic = {
    expr = simpleDev.children."01-first".static == [ "${simpleSrc}/lessons/01-first/static" ];
    expected = true;
  };

  testMkCourseSourceLessonNoStatic = {
    expr = simpleDev.children."02-second".static;
    expected = null;
  };

  testMkCourseSourceLessonHasNoBody = {
    expr = simpleDev.children."01-first" ? body;
    expected = false;
  };

  testMkCourseSourceRootBody = {
    expr = simpleDev.body;
    expected = "# DEV: Simple Course\n";
  };

  testMkCourseSourceRootStatic = {
    expr = simpleDev.static == simpleSrc + "/static";
    expected = true;
  };

  testMkCourseSourceRootTitlePrefixed = {
    expr = simpleDev.manifest.title;
    expected = "DEV: Simple Course";
  };

  # Like tutorials: the slug moves to .content-name, out of the header.
  testMkCourseSourceRootNameNotInHeader = {
    expr = simpleDev.manifest ? name;
    expected = false;
  };

  testMkCourseSourceRootContentName = {
    expr = simpleDev.rootFiles ? ".content-name";
    expected = true;
  };

  # ---------- orchestrating: modular course (modules/) ----------

  testMkCourseSourceModules = {
    expr = sorted (builtins.attrNames modularDev.children);
    expected = [
      "01-intro"
      "02-deep"
    ];
  };

  testMkCourseSourceModuleKind = {
    expr = modularDev.children."01-intro".manifest.kind;
    expected = "module";
  };

  # An authored kind that matches its position is fine.
  testMkCourseSourceModuleAuthoredKind = {
    expr = modularDev.children."02-deep".manifest.kind;
    expected = "module";
  };

  testMkCourseSourceModuleLessons = {
    expr = sorted (builtins.attrNames modularDev.children."02-deep".children);
    expected = [ "01-first" ];
  };

  # Module dirs hold lessons; static/ is not one.
  testMkCourseSourceModuleStaticIsNotALesson = {
    expr = modularDev.children."02-deep".static == [ "${modularSrc}/modules/02-deep/static" ];
    expected = true;
  };

  testMkCourseSourceModuleHasNoPages = {
    expr = modularDev.children."01-intro".contentFiles or { };
    expected = { };
  };

  testMkCourseSourceModularLessonPageRendered = {
    expr = modularDev.children."01-intro".children."01-welcome".contentFiles."01-overview.md".text;
    expected = "Lesson Welcome in module Intro\n";
  };

  testMkCourseSourceModularLessonKind = {
    expr = modularDev.children."01-intro".children."01-welcome".manifest.kind;
    expected = "lesson";
  };

  testMkCourseSourcePublicAccessControl = {
    expr = modularLive.manifest ? accessControl;
    expected = true;
  };

  testMkCourseSourcePublicAccessControlRootOnly = {
    expr = modularLive.children."01-intro".manifest ? accessControl;
    expected = false;
  };

  # ---------- orchestrating: invalid layouts ----------

  testMkCourseSourceValidLayoutBuilds = {
    expr = (builtins.tryEval (builtins.deepSeq simpleDev true)).success;
    expected = true;
  };

  testMkCourseSourceRejectsLessonsAndModules = {
    expr = invalidBuilds "both";
    expected = false;
  };

  testMkCourseSourceRejectsLessonIndex = {
    expr = invalidBuilds "lesson-index";
    expected = false;
  };

  testMkCourseSourceRejectsModuleIndex = {
    expr = invalidBuilds "module-index";
    expected = false;
  };

  testMkCourseSourceRejectsModulePage = {
    expr = invalidBuilds "module-page";
    expected = false;
  };

  testMkCourseSourceRejectsMissingNodeManifest = {
    expr = invalidBuilds "missing-manifest";
    expected = false;
  };

  testMkCourseSourceRejectsWrongKind = {
    expr = invalidBuilds "wrong-kind";
    expected = false;
  };

  # ---------- return shape ----------

  testMkCourseReturnsAttrsetKeyedByChannel = {
    expr = builtins.sort builtins.lessThan (builtins.attrNames built);
    expected = [
      "dev"
      "live"
    ];
  };

  testMkCourseEachEntryIsABuilderCall = {
    expr = built.dev._kind;
    expected = "recorded-mkCourse";
  };

  # ---------- root manifest: standard channel transforms ----------

  testMkCourseRootDevNameLifted = {
    expr = devArgs.manifest.name;
    expected = "khtw.dev";
  };

  testMkCourseRootLiveNameLifted = {
    expr = liveArgs.manifest.name;
    expected = "khtw";
  };

  testMkCourseRootDevTitlePrefixed = {
    expr = devArgs.manifest.title;
    expected = "DEV: Kubernetes the Hard Way";
  };

  testMkCourseRootLiveTitleUnchanged = {
    expr = liveArgs.manifest.title;
    expected = "Kubernetes the Hard Way";
  };

  testMkCourseRootChannelsStripped = {
    expr = devArgs.manifest ? channels;
    expected = false;
  };

  testMkCourseLivePublicHasTopLevelAccessControl = {
    expr = liveArgs.manifest.accessControl;
    expected = {
      canList = [ "anyone" ];
      canRead = [ "anyone" ];
      canStart = [ "anyone" ];
    };
  };

  testMkCourseDevNoAccessControl = {
    expr = devArgs.manifest ? accessControl;
    expected = false;
  };

  # ---------- children: __CHANNEL__ substitution throughout ----------

  # Module manifest (one level deep).
  testMkCourseChildModuleManifestSubstituted = {
    expr = devArgs.children."01-module".manifest.description;
    expected = "# Module for dev";
  };

  # Lesson manifest (two levels deep).
  testMkCourseChildLessonManifestSubstituted = {
    expr = devArgs.children."01-module".children."01-lesson".manifest.description;
    expected = "see oci://x:dev for details";
  };

  # Lesson contentFiles attrset values also walked.
  testMkCourseChildLessonContentFilesSubstituted = {
    expr = devArgs.children."01-module".children."01-lesson".contentFiles."notes.md";
    expected = "notes for dev channel";
  };

  # Children's titles pass through as-authored, the platform doesn't prefix
  # module/lesson titles for non-live, only the root course title.
  testMkCourseChildTitleNotPrefixed = {
    expr = devArgs.children."01-module".manifest.title;
    expected = "Module One";
  };

  testMkCourseGrandchildTitleNotPrefixed = {
    expr = devArgs.children."01-module".children."01-lesson".manifest.title;
    expected = "Lesson One";
  };

  # Kind on children is preserved (they author their own; root gets
  # injected by core).
  testMkCourseChildKindPreserved = {
    expr = devArgs.children."01-module".manifest.kind;
    expected = "module";
  };

  # ---------- error cases ----------

  testMkCourseMissingChannelsThrows = {
    expr =
      (builtins.tryEval (
        builtins.deepSeq (contentR.mkCourse {
          name = "c";
          manifest = {
            title = "x";
          };
        }) null
      )).success;
    expected = false;
  };
}
