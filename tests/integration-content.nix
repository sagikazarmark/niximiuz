# End-to-end integration: realize the content builders with real nixpkgs,
# assert that the per-environment transforms actually land in the
# generated YAML / frontmatter.
#
# Only checks content-specific behavior (derived names, title markers,
# accessControl placement: playgrounds only). Core's own integration check already covers
# generic builder behavior.
{ pkgs, content }:
let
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

  playground =
    env:
    content.mkPlayground {
      name = "int-content-pg";
      inherit env;
      manifest = {
        name = "etcd-io";
        title = "Etcd Playground";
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
    };

  tutorial =
    env:
    content.mkTutorial {
      name = "int-content-tut";
      inherit env;
      manifest = {
        name = "lb-tutorial";
        title = "Load Balancing";
      };
      body = "# Body";
    };

  course =
    env:
    content.mkCourse {
      name = "int-content-course";
      inherit env;
      manifest = {
        name = "hard-way";
        title = "K8s the Hard Way";
        createdAt = "2026-01-01";
        public = true;
      };
      children = {
        "01-module" = {
          manifest = {
            kind = "module";
            description = "A module.";
            title = "Module One";
          };
          children = {
            "01-lesson" = {
              manifest = {
                kind = "lesson";
                description = "A lesson.";
                title = "Lesson One";
              };
            };
          };
        };
      };
    };

  vendor =
    env:
    content.mkVendor {
      name = "int-content-vendor";
      inherit env;
      manifest = {
        name = "vendor-co";
        title = "Vendor Company";
      };
      body = "# Vendor";
    };
in
pkgs.runCommand "niximiuz-integration-content"
  {
    pgLive = playground live;
    pgDev = playground dev;
    pgPreview = playground preview;
    tutLive = tutorial live;
    tutDev = tutorial dev;
    tutPreview = tutorial preview;
    courseLive = course live;
    courseDev = course dev;
    coursePreview = course preview;
    vendorLive = vendor live;
    vendorDev = vendor dev;
    nativeBuildInputs = [ pkgs.gnugrep ];
  }
  ''
    fail() { echo "content-integration: $1" >&2; exit 1; }

    # =====================================================================
    # Playground: derived names + accessControl placement
    # =====================================================================

    m="$pgLive/content/manifest.yaml"
    grep -q '^name: etcd-io$' "$m" || fail "playground live: name should be as authored"
    grep -q '^title: Etcd Playground$' "$m" || fail "playground live: title should be unprefixed"
    grep -q '^public:' "$m" && fail "playground live: public leaked into the output"
    grep -q 'anyone' "$m" || fail "playground live: public should give 'anyone' access"

    m="$pgDev/content/manifest.yaml"
    grep -q '^name: etcd-io-dev$' "$m" || fail "playground dev: name should be suffixed"
    grep -q '^title: .\[DEV\] Etcd Playground.$' "$m" || fail "playground dev: title should be marked"
    grep -q 'anyone' "$m" && fail "playground dev: public should only open up live"
    grep -q 'owner' "$m" || fail "playground dev: access should default to 'owner'"

    m="$pgPreview/content/manifest.yaml"
    grep -q '^name: etcd-io-pr-6$' "$m" || fail "playground preview: name should be suffixed"
    grep -q '^title: .\[PR-6\] Etcd Playground.$' "$m" || fail "playground preview: title should be marked"
    grep -q 'anyone' "$m" || fail "playground preview: the environment's access control is missing"

    # =====================================================================
    # Tutorial
    # =====================================================================

    grep -q '^name: lb-tutorial$' "$tutLive/content/index.md" \
      || fail "tutorial live: name should be as authored"
    grep -q '^name: lb-tutorial-dev$' "$tutDev/content/index.md" \
      || fail "tutorial dev: name should be suffixed"
    grep -q '^title: .\[DEV\] Load Balancing.$' "$tutDev/content/index.md" \
      || fail "tutorial dev: title should be marked"
    grep -q 'accessControl' "$tutPreview/content/index.md" \
      && fail "tutorial preview: tutorials carry no access control in their files"

    # =====================================================================
    # Course: root transforms, children as authored
    # =====================================================================

    grep -q '^name: hard-way$' "$courseLive/content/index.md" \
      || fail "course live: name should be as authored"
    grep -q '^title: K8s the Hard Way$' "$courseLive/content/index.md" \
      || fail "course live: title should be unprefixed"
    grep -q '^title: .\[DEV\] K8s the Hard Way.$' "$courseDev/content/index.md" \
      || fail "course dev: title should be marked"
    # The platform rejects accessControl in a course's files.
    for course in "$courseLive" "$courseDev" "$coursePreview"; do
      grep -q 'accessControl' "$course/content/index.md" \
        && fail "course: courses carry no access control in their files"
    done

    # Child titles pass through as authored.
    grep -q '^title: Module One$' "$courseDev/content/01-module/00-index.md" \
      || fail "course dev: child module title should not be marked"

    # =====================================================================
    # Vendor: content-name sidecar
    # =====================================================================

    [ -f "$vendorLive/content/index.md" ] || fail "vendor live: index.md missing"
    grep -q '^vendor-co$' "$vendorLive/.content-name" \
      || fail "vendor live: .content-name should be as authored"
    grep -q '^vendor-co-dev$' "$vendorDev/.content-name" \
      || fail "vendor dev: .content-name should be suffixed"

    echo "content-integration: all assertions passed"
    touch $out
  ''
