# End-to-end integration check: realizes one of each kind with real nixpkgs
# and asserts the output shape + contents. Catches things the unit suite
# can't (YAML serialization, path interpolation, cover hashing, etc.).
#
# Produces a single derivation that succeeds iff all assertions pass.
{ pkgs, core }:
let
  fixturesDir = ./fixtures/discover;

  tutorial = core.mkTutorial {
    name = "int-tutorial";
    manifest = {
      name = "int-tutorial";
      title = "Tutorial";
      description = "a tutorial for testing";
      updatedAt = core.lib.buildTime; # substituted at build time
      cover = ./fixtures/discover/regular-file.txt; # plain path: basename preserved
    };
    body = "# Hello";
    contentFiles = [ ./fixtures/discover/regular-file.txt ]; # list: basename
  };

  playground = core.mkPlayground {
    name = "int-playground";
    manifest = {
      name = "int-playground";
      title = "Playground";
      playground = {
        machines = [ ];
      };
    };
    rootFiles = {
      "docker-bake.json" = pkgs.writeText "bake.json" "{}";
    };
  };

  challenge = core.mkChallenge {
    name = "int-challenge";
    manifest = {
      name = "int-challenge";
      title = "Challenge";
    };
    body = "# Problem";
    solution = "# Answer";
  };

  hashed = core.mkTutorial {
    name = "int-hashed";
    manifest = {
      name = "int-hashed";
      title = "Hashed";
      cover = core.hashedCover ./fixtures/discover/regular-file.txt;
    };
  };

  course = core.mkCourse {
    name = "int-course";
    manifest = {
      name = "int-course";
      title = "Course";
      createdAt = "2026-01-01";
    };
    children = {
      "01-module" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "Mod";
          # Its lessons inherit this one, not the course's.
          createdAt = "2026-02-01";
        };
        children = {
          "01-lesson" = {
            manifest = {
              kind = "lesson";
              description = "A lesson.";
              title = "Lesson";
            };
            contentFiles = {
              "01-overview.md" = pkgs.writeText "overview" "# Overview";
            };
          };
        };
      };
      "02-other" = {
        manifest = {
          kind = "module";
          description = "A module.";
          title = "Mod 2";
        };
      };
    };
  };

  vendor = core.mkVendor {
    name = "int-vendor";
    manifest = {
      title = "Vendor";
    };
    body = "# Vendor";
    pages = {
      "docs.md" = "# Docs";
    };
    static = ./fixtures/assets/complete/static;
    rootFiles = {
      ".content-name" = pkgs.writeText "content-name" "int-vendor";
    };
  };
in
pkgs.runCommand "niximiuz-integration"
  {
    inherit
      tutorial
      playground
      challenge
      hashed
      course
      vendor
      ;
    nativeBuildInputs = [ pkgs.gnugrep ];
  }
  ''
    fail() { echo "integration: $1" >&2; exit 1; }

    # The frontmatter is one block: the file opens with ---, and `kind:`
    # sits before the closing ---. Guards against a YAML preamble (such as
    # remarshal's "%YAML 1.1" / "---") ending the block early.
    inFrontMatter() {
      awk -v kind="$2" '
        NR == 1 { if ($0 != "---") exit 1; next }
        /^---$/ { exit !found }
        $0 == "kind: " kind { found = 1 }
        END { if (NR < 2) exit 1 }
      ' "$1"
    }
    for f in \
      "$tutorial/content/index.md:tutorial" \
      "$challenge/content/index.md:challenge" \
      "$course/content/index.md:course" \
      "$course/content/01-module/00-index.md:module" \
      "$course/content/01-module/01-lesson/00-index.md:lesson" \
      "$vendor/content/index.md:page"; do
      inFrontMatter "''${f%:*}" "''${f##*:}" \
        || fail "''${f%:*}: kind ''${f##*:} not inside a single frontmatter block"
    done

    # --- tutorial: plain cover, list-form contentFiles ----------------------
    [ -f "$tutorial/content/index.md" ] || fail "tutorial: content/index.md missing"
    grep -q '^kind: tutorial$' "$tutorial/content/index.md" \
      || fail "tutorial: kind not injected into frontmatter"
    grep -q '^name: int-tutorial$' "$tutorial/content/index.md" \
      || fail "tutorial: name missing from frontmatter"
    grep -q '^cover: __static__/regular-file\.txt$' "$tutorial/content/index.md" \
      || fail "tutorial: plain cover path not rewritten correctly"
    [ -f "$tutorial/content/__static__/regular-file.txt" ] \
      || fail "tutorial: cover file not copied into __static__/"
    [ -f "$tutorial/content/regular-file.txt" ] \
      || fail "tutorial: list-form contentFile missing"
    # buildTime marker substituted with an ISO 8601 UTC timestamp
    grep -qE '^updatedAt: "?[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z"?$' \
      "$tutorial/content/index.md" \
      || fail "tutorial: updatedAt not substituted with a real timestamp"
    grep -q '__CONTENT_CORE_BUILD_TIME__' "$tutorial/content/index.md" \
      && fail "tutorial: buildTime marker leaked into output"
    :

    # --- playground: manifest.yaml, rootFiles sibling -----------------------
    [ -f "$playground/content/manifest.yaml" ] || fail "playground: manifest.yaml missing"
    grep -q '^kind: playground$' "$playground/content/manifest.yaml" \
      || fail "playground: kind not injected"
    [ -f "$playground/docker-bake.json" ] \
      || fail "playground: rootFiles did not land at \$out/"
    [ -e "$playground/content/docker-bake.json" ] \
      && fail "playground: rootFiles leaked into content/"
    :

    # --- challenge: solution.md present, no frontmatter --------------------
    [ -f "$challenge/content/index.md" ] || fail "challenge: index.md missing"
    [ -f "$challenge/content/solution.md" ] || fail "challenge: solution.md missing"
    head -1 "$challenge/content/solution.md" | grep -q '^# Answer$' \
      || fail "challenge: solution.md does not start with body"
    head -1 "$challenge/content/solution.md" | grep -q '^---$' \
      && fail "challenge: solution.md unexpectedly has frontmatter"
    :

    # --- hashed cover -------------------------------------------------------
    hashed_files=$(ls "$hashed/content/__static__/")
    echo "$hashed_files" | grep -qE '^regular-file\.[0-9a-f]{8}\.txt$' \
      || fail "hashed: __static__ filename not hashed (got: $hashed_files)"
    grep -qE '^cover: __static__/regular-file\.[0-9a-f]{8}\.txt$' "$hashed/content/index.md" \
      || fail "hashed: manifest cover does not reference hashed name"

    # --- course: nested tree, kind per level --------------------------------
    [ -f "$course/content/index.md" ] || fail "course: root index.md missing"
    grep -q '^kind: course$' "$course/content/index.md" \
      || fail "course: root kind not injected"
    [ -f "$course/content/01-module/00-index.md" ] \
      || fail "course: module 00-index.md missing"
    grep -q '^kind: module$' "$course/content/01-module/00-index.md" \
      || fail "course: module kind not carried through"
    grep -q '^name: 01-module$' "$course/content/01-module/00-index.md" \
      || fail "course: module name should default to its directory"
    grep -q '^name: 01-lesson$' "$course/content/01-module/01-lesson/00-index.md" \
      || fail "course: lesson name should default to its directory"
    grep -q '^slug: module$' "$course/content/01-module/00-index.md" \
      || fail "course: module slug should default to its name minus the number"
    grep -q '^slug: lesson$' "$course/content/01-module/01-lesson/00-index.md" \
      || fail "course: lesson slug should default to its name minus the number"
    [ -f "$course/content/01-module/01-lesson/00-index.md" ] \
      || fail "course: lesson 00-index.md missing"
    grep -qE '^createdAt: .?2026-01-01.?$' "$course/content/02-other/00-index.md" \
      || fail "course: a module without createdAt should inherit the course's"
    grep -qE '^createdAt: .?2026-02-01.?$' "$course/content/01-module/00-index.md" \
      || fail "course: a module's own createdAt should be kept"
    grep -qE '^createdAt: .?2026-02-01.?$' "$course/content/01-module/01-lesson/00-index.md" \
      || fail "course: a lesson without createdAt should inherit its module's"
    [ -f "$course/content/01-module/01-lesson/01-overview.md" ] \
      || fail "course: lesson contentFile missing"

    # --- vendor: flat multi-page tree ---------------------------------------
    [ -f "$vendor/content/index.md" ] || fail "vendor: index.md missing"
    [ -f "$vendor/content/docs.md" ] || fail "vendor: docs.md missing"
    [ -f "$vendor/.content-name" ] || fail "vendor: .content-name root file missing"
    [ -d "$vendor/content/__static__" ] || fail "vendor: __static__ missing"

    echo "integration: all assertions passed"
    touch $out
  ''
