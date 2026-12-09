# End-to-end course builds from source trees: the directory loader plus
# the real core builders over tests/fixtures/content/courses. Covers what
# the unit tests record instead of building: the output layout (lessons/
# and modules/ are stripped) and rendered pages landing in it.
{ pkgs, core }:
let
  inherit (core.content) environment mkEnvironment;

  collectors = (import ../lib/loaders).content.mkCollectors {
    perKind.courses = core.content.mkCourse;
    inherit core;
    manifestArgs = name: _path: env: {
      inherit name;
      env = environment.view env;
    };
    templateDirs = path: [ (path + "/templates") ];
    data = _name: _path: { };
  };

  courses =
    env:
    collectors.courses ./fixtures/content/courses (mkEnvironment {
      id = env;
    });
in
pkgs.runCommand "niximiuz-integration-course"
  {
    simpleDev = (courses "dev").simple;
    modularLive = (courses "live").modular;
  }
  ''
    fail() { echo "course-integration: $1" >&2; exit 1; }

    # Succeeds when nothing but blank lines follows the closing ---.
    headerOnly() { awk 'n >= 2 && NF { exit 1 } /^---$/ { n++ }' "$1"; }

    # =====================================================================
    # Simple course: lessons/<lesson> → content/<lesson>
    # =====================================================================

    s="$simpleDev/content"

    [ "$(cat "$simpleDev/.content-name")" = simple-dev ] \
      || fail "simple: .content-name should hold the environment's name"
    grep -q '^kind: course$' "$s/index.md" || fail "simple: root kind missing"
    grep -q '^title: .\[DEV\] Simple Course.$' "$s/index.md" \
      || fail "simple: root title should be marked"
    ! grep -q '^name:' "$s/index.md" || fail "simple: slug leaked into the root header"
    grep -q '^# \[DEV\] Simple Course$' "$s/index.md" \
      || fail "simple: root body not rendered"
    [ ! -e "$s/plan.md" ] || fail "simple: root author notes published"
    [ ! -e "$s/lessons" ] || fail "simple: lessons/ prefix not stripped"

    l="$s/01-first"
    grep -q '^kind: lesson$' "$l/00-index.md" || fail "simple: lesson kind missing"
    grep -q '^name: 01-first$' "$l/00-index.md" || fail "simple: nodeName not passed"
    grep -q '^title: First$' "$l/00-index.md" || fail "simple: lesson title should not be prefixed"
    grep -q '^description: first lesson on dev$' "$l/00-index.md" \
      || fail "simple: lesson manifest did not get the environment"
    headerOnly "$l/00-index.md" || fail "simple: lesson 00-index.md should be header-only"
    grep -q '^kind: unit$' "$l/01-overview.md" || fail "simple: page should be a unit"
    grep -q '^title: "Overview"$' "$l/01-overview.md" || fail "simple: unit title should be the page's heading"
    grep -q '^name: "overview"$' "$l/01-overview.md" || fail "simple: unit name should be the page's file name"
    grep -q '^# Overview' "$l/01-overview.md" && fail "simple: the heading should leave the unit's text"
    [ "$(tail -n 1 "$l/01-overview.md")" = "Lesson First of [DEV] Simple Course (dev)" ] \
      || fail "simple: lesson page did not get the lesson's template data: $(cat "$l/01-overview.md")"
    grep -q '^apt-get install -y foo$' "$l/02-details.md" \
      || fail "simple: readFileBlock not rendered: $(cat "$l/02-details.md")"
    grep -q '^Questions about \[DEV\] Simple Course? Ask the author.$' "$l/02-details.md" \
      || fail "simple: course partial not rendered"
    [ ! -e "$l/templates" ] || fail "simple: lesson templates/ published"
    [ -f "$l/__static__/pic.svg" ] || fail "simple: lesson static/ not copied"
    [ ! -e "$l/NOTES.md" ] || fail "simple: lesson author notes published"
    [ ! -e "$l/resources" ] || fail "simple: lesson resources/ published"
    [ -f "$l/__static__/.keep" ] || fail "simple: lesson static/ not copied"
    [ -f "$s/02-second/01-overview.md" ] || fail "simple: plain-attrset lesson missing"
    grep -q '^name: 02-second$' "$s/02-second/00-index.md" \
      || fail "simple: lesson name should default to its directory"
    grep -q '^slug: second$' "$s/02-second/00-index.md" \
      || fail "simple: lesson slug should default to its name minus the number"

    # =====================================================================
    # Modular course: modules/<module>/<lesson> → content/<module>/<lesson>
    # =====================================================================

    m="$modularLive/content"

    grep -q 'accessControl' "$m/index.md" && fail "modular: courses carry no access control in their files"
    grep -q '^kind: module$' "$m/01-intro/00-index.md" || fail "modular: module kind missing"
    grep -q '^name: 01-intro$' "$m/01-intro/00-index.md" \
      || fail "modular: module name should default to its directory"
    grep -q '^slug: intro$' "$m/01-intro/00-index.md" \
      || fail "modular: module slug should default to its name minus the number"
    grep -q '^slug: going-deeper$' "$m/02-deep/01-first/00-index.md" \
      || fail "modular: authored lesson slug should be kept"
    headerOnly "$m/01-intro/00-index.md" || fail "modular: module 00-index.md should be header-only"
    [ ! -e "$m/01-intro/OUTLINE.md" ] || fail "modular: module author notes published"
    [ ! -e "$m/modules" ] || fail "modular: modules/ prefix not stripped"
    grep -q '^title: "Welcome to Intro"$' "$m/01-intro/01-welcome/01-overview.md" \
      || fail "modular: unit title should render templates"
    [ "$(tail -n 1 "$m/01-intro/01-welcome/01-overview.md")" = "Lesson Welcome in module Intro" ] \
      || fail "modular: lesson page did not get module template data: $(cat "$m/01-intro/01-welcome/01-overview.md")"
    grep -q '^kind: lesson$' "$m/01-intro/01-welcome/00-index.md" || fail "modular: lesson kind missing"
    [ -f "$m/02-deep/__static__/.keep" ] || fail "modular: module static/ not copied"
    [ ! -e "$m/02-deep/static" ] || fail "modular: module static/ treated as a lesson"
    [ -f "$m/02-deep/01-first/__static__/.keep" ] || fail "modular: lesson static/ not copied"

    touch $out
  ''
