{
  content,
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

  live = content.mkEnvironment { id = "live"; };
  dev = content.mkEnvironment { id = "dev"; };
  preview = content.mkEnvironment {
    id = "pr-6";
    accessControl = {
      canRead = [ "anyone" ];
    };
  };

  authored = {
    title = "Kubernetes the Hard Way";
    createdAt = "2026-01-01";
    public = true;
  };

  childrenTree = {
    "01-module" = {
      manifest = {
        kind = "module";
        title = "Module One";
        description = "# Module for @env.id@";
      };
      children = {
        "01-lesson" = {
          manifest = {
            kind = "lesson";
            title = "Lesson One";
            description = "see @env.id@ for details";
          };
          contentFiles = {
            "notes.md" = "notes for @env.id@";
          };
        };
      };
    };
  };

  build =
    env:
    contentR.mkCourse {
      name = "hard-way";
      inherit env;
      manifest = authored;
      children = childrenTree;
    };

  devArgs = (build dev)._mockMkCourseArgs;
  liveArgs = (build live)._mockMkCourseArgs;
  previewArgs = (build preview)._mockMkCourseArgs;

  # Caller-supplied postResolve: reads the access control the library
  # placed, to prove it runs after it.
  sawAccessControl =
    resolved:
    resolved
    // {
      _sawAccessControl = resolved ? accessControl;
    };

  hookedPreviewArgs =
    (contentR.mkCourse {
      name = "hard-way";
      env = preview;
      manifest = authored;
      children = childrenTree;
      postResolve = _env: sawAccessControl;
    })._mockMkCourseArgs;

  # ---------- orchestrating mode (source tree on disk) ----------

  # Pages render during evaluation; mockPkgs.writeText keeps each page's
  # text so tests can read it back.
  fromSource =
    name: dir: env:
    contentR.mkCourse {
      inherit name env;
      source = dir;
      templateDirs = [ (dir + "/templates") ];
      manifest = import (dir + "/manifest.nix") {
        inherit name;
        env = content.environment.view env;
      };
    };

  fixtures = ../fixtures/content/courses;
  simpleSrc = fixtures + "/simple";
  modularSrc = fixtures + "/modular";

  simpleDev = (fromSource "simple" simpleSrc dev)._mockMkCourseArgs;
  modularDev = (fromSource "modular" modularSrc dev)._mockMkCourseArgs;
  modularLive = (fromSource "modular" modularSrc live)._mockMkCourseArgs;

  hookedSimplePreview =
    (contentR.mkCourse {
      name = "simple";
      env = preview;
      source = simpleSrc;
      manifest = import (simpleSrc + "/manifest.nix") {
        name = "simple";
        env = content.environment.view preview;
      };
      postResolve = _env: sawAccessControl;
    })._mockMkCourseArgs;

  sorted = builtins.sort builtins.lessThan;

  invalidBuilds =
    fixture:
    let
      built = fromSource fixture (../fixtures/courses-invalid + "/${fixture}") live;
    in
    (builtins.tryEval (builtins.deepSeq built._mockMkCourseArgs true)).success;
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

  # Node manifest.nix gets the course args plus nodeName.
  testMkCourseSourceLessonManifestArgs = {
    expr = {
      inherit (simpleDev.children."01-first".manifest) name description;
    };
    expected = {
      name = "01-first";
      description = "first lesson on dev";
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

  # Lesson pages see the lesson as manifest, plus the course and env. A
  # page is a unit: its leading heading is the unit's title, its file name
  # without the number prefix the unit's name.
  testMkCourseSourceLessonPageRendered = {
    expr = simpleDev.children."01-first".contentFiles."01-overview.md".text;
    expected = ''
      ---
      kind: unit
      title: "Overview"
      name: "overview"
      ---

      Lesson First of [DEV] Simple Course (dev)
    '';
  };

  # Blocks resolve in the lesson's directory; partials
  # come from the course's templates/ and the lesson's own.
  testMkCourseSourceLessonPageFunctions = {
    expr = simpleDev.children."01-first".contentFiles."02-details.md".text;
    expected = ''
      ---
      kind: unit
      title: "Details"
      name: "details"
      ---

      ```sh
      apt-get install -y foo
      ```

      Questions about [DEV] Simple Course? Ask the author.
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
    expected = "# [DEV] Simple Course\n";
  };

  testMkCourseSourceRootStatic = {
    expr = simpleDev.static == simpleSrc + "/static";
    expected = true;
  };

  testMkCourseSourceRootTitlePrefixed = {
    expr = simpleDev.manifest.title;
    expected = "[DEV] Simple Course";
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
    expected = ''
      ---
      kind: unit
      title: "Welcome to Intro"
      name: "overview"
      ---

      Lesson Welcome in module Intro
    '';
  };

  testMkCourseSourceModularLessonKind = {
    expr = modularDev.children."01-intro".children."01-welcome".manifest.kind;
    expected = "lesson";
  };

  # The platform rejects accessControl in a course's files: it goes
  # through the API, like a tutorial's.
  testMkCourseSourceNoAccessControlInManifest = {
    expr = modularLive.manifest ? accessControl;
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

  testMkCourseSourceRejectsPageWithoutTitle = {
    expr = invalidBuilds "page-without-title";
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

  # ---------- static mode ----------

  testMkCourseIsABuilderCall = {
    expr = (build dev)._kind;
    expected = "recorded-mkCourse";
  };

  testMkCourseRootDevName = {
    expr = devArgs.manifest.name;
    expected = "hard-way-dev";
  };

  testMkCourseRootLiveName = {
    expr = liveArgs.manifest.name;
    expected = "hard-way";
  };

  testMkCourseRootDevTitlePrefixed = {
    expr = devArgs.manifest.title;
    expected = "[DEV] Kubernetes the Hard Way";
  };

  testMkCourseRootLiveTitleUnchanged = {
    expr = liveArgs.manifest.title;
    expected = "Kubernetes the Hard Way";
  };

  testMkCourseRootPublicStripped = {
    expr = liveArgs.manifest ? public;
    expected = false;
  };

  testMkCourseLivePublicNoAccessControlInManifest = {
    expr = liveArgs.manifest ? accessControl;
    expected = false;
  };

  testMkCoursePreviewNoAccessControlInManifest = {
    expr = previewArgs.manifest ? accessControl;
    expected = false;
  };

  # The children tree passes through as given: no title prefix, no
  # rendering, on any level.
  testMkCourseChildrenPassThrough = {
    expr = devArgs.children;
    expected = childrenTree;
  };

  # ---------- caller postResolve hook ----------

  # The hook sees the resolved manifest, which carries no access control.
  testMkCourseCallerPostResolveComposesAfterLib = {
    expr = hookedPreviewArgs.manifest._sawAccessControl;
    expected = false;
  };

  testMkCourseSourceCallerPostResolve = {
    expr = hookedSimplePreview.manifest._sawAccessControl;
    expected = false;
  };

  # ---------- error cases ----------

  testMkCourseRejectsShortTitle = {
    expr =
      (builtins.tryEval (
        builtins.deepSeq (contentR.mkCourse {
          name = "hard-way";
          env = dev;
          manifest = {
            title = "x";
          };
        }) null
      )).success;
    expected = false;
  };
}
