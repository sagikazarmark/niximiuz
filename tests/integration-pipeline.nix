# Exercise discovery, entry isolation and publication through the real
# pipeline. Stub just the external bake library, not the content builders.
{ pkgs }:
let
  root = ./fixtures/pipeline;
  flake = import ../lib/flake { inherit pkgs; };
  pipeline =
    overrides:
    (import ../.).mkContentPipeline (
      {
        inherit root pkgs;
        registry = "example.org";
        bake = {
          mkScope =
            {
              modules,
              moduleArgs,
              lib,
            }:
            {
              modules = builtins.mapAttrs (
                _: file:
                import file (
                  moduleArgs
                  // {
                    lib = pkgs.lib.fix (final: lib final { });
                  }
                )
              ) modules;
            };
          mkBakeFile = module: pkgs.writeText "bake.json" (builtins.toJSON module);
        };
        vars = {
          imageName = "etcd";
          prefix = "shared";
        };
        extraBakeModuleArgs.prefix = "test";
        extraBakeLibExtensions = _final: _prev: { targetName = prefix: name: "${prefix}-${name}"; };
        contentOverlay = final: prev: {
          lib = prev.lib // {
            examplePlayground = "etcd-io";
            label = name: "${name}-${prev.env.id}";
          };
          manifestArgs = prev.manifestArgs // {
            repoLabel = final.lib.label prev.name;
          };
          data = {
            entry = "${prev.kind}/${baseNameOf prev.entryPath}";
            label = final.manifestArgs.repoLabel;
          };
          mkPlayground =
            args:
            prev.mkPlayground (
              args
              // {
                postResolve = env: resolved: resolved // { base = "base-${env.id}"; };
              }
            );
          mkGuide =
            args:
            prev.mkTutorial (
              args
              // {
                manifest = args.manifest // {
                  public = true;
                };
              }
            );
        };
      }
      // overrides
    );
  explicit = pipeline { };
  mixed = pipeline { tutorialsDir = ./fixtures/content/tutorials; };
  implicit = pipeline {
    playgroundsDir = ./fixtures/content/playgrounds;
    coursesDir = ./fixtures/overlay/courses;
  };
  preview = mixed.preview { id = "pr-6"; };
  workspace = (pipeline { environments = { }; }).workspace { id = "mark"; };
  generated = explicit.tutorials.generated.live;
  playground = preview.playgrounds.etcd;
  fingerprints = flake.mkFingerprints explicit;

  # Change only a non-rendered file in staging's external source tree.
  # The manifest is imported separately, so the published pages are identical.
  changedSource = pipeline {
    contentOverlay = _final: prev: {
      mkTutorial =
        args:
        prev.mkTutorial (
          args
          // {
            source =
              if prev.env.isLive then
                args.source
              else
                builtins.path {
                  path = args.source;
                  filter = path: _: baseNameOf path != "manifest.nix";
                };
          }
        );
    };
  };
  imagesOnly = pipeline {
    playgroundsDir = root + "/missing";
    extraImageRoots = [ (root + "/playgrounds") ];
  };
  invalidRoot =
    dir:
    !(builtins.tryEval (pipeline {
      extraImageRoots = [ dir ];
    })).success;
  # Live names are distinct, but both entries would push to the same
  # staging slug. Only the separate repository check should reject it.
  collision = pipeline {
    contentOverlay = _final: prev: {
      mkGuide =
        args:
        prev.mkTutorial (
          args
          // {
            manifest.name = if prev.env.isLive then "generated" else "lb-tutorial";
          }
        );
    };
  };
  wrongKind = pipeline {
    contentOverlay = _final: prev: {
      mkGuide = args: (prev.mkTutorial args) // { contentKind = "course"; };
    };
  };
  incomplete = pipeline {
    contentOverlay = _final: prev: {
      mkGuide = args: builtins.removeAttrs (prev.mkTutorial args) [ "contentTitle" ];
      mkPlayground = args: builtins.removeAttrs (prev.mkPlayground args) [ "manifest" ];
    };
  };
in
assert invalidRoot (root + "/missing");
assert invalidRoot (root + "/playgrounds/etcd/bake.nix");
assert imagesOnly.playgrounds == { };
assert builtins.attrNames imagesOnly.bakeModules == [ "etcd" ];
assert !(builtins.tryEval (flake.mkNameCheck collision)).success;
assert (builtins.tryEval (flake.mkNameCheck explicit)).success;
assert
  !(builtins.tryEval (
    flake.mkNameCheck {
      tutorials.a.staging.contentName = "foo-staging";
      tutorials.b.live.contentName = "foo-staging";
    }
  )).success;
assert
  (builtins.tryEval (
    flake.mkNameCheck {
      tutorials.a.live.contentName = "same-slug";
      playgrounds.b.live.contentName = "same-slug";
    }
  )).success;
assert !(builtins.tryEval wrongKind.tutorials.generated.live.contentName).success;
assert !(builtins.tryEval incomplete.tutorials.generated.live.contentName).success;
assert !(builtins.tryEval incomplete.playgrounds.etcd.live.contentName).success;
assert wrongKind.tutorials.lb.live.drvPath == explicit.tutorials.lb.live.drvPath;
# The same pages, but fingerprints track each entry's own directory.
assert explicit.tutorials.lb.staging.drvPath == mixed.tutorials.lb.staging.drvPath;
assert explicit.tutorials.lb.staging.contentSource == root + "/tutorials/lb";
assert mixed.tutorials.lb.staging.contentSource == ./fixtures/content/tutorials/lb;
assert workspace.tutorials.lb.contentName == "lb-tutorial-mark";
assert playground.manifest.name == "etcd-io-pr-6";
assert playground.manifest.base == "base-pr-6";
assert implicit.playgrounds.etcd.staging.manifest.base == "base-staging";
assert playground.manifest.playground.accessControl.canStart == [ "anyone" ];
assert preview.tutorials.lb.contentKind == "tutorial";
assert preview.tutorials.lb.contentBaseName == "lb-tutorial";
assert preview.tutorials.lb.contentName == "lb-tutorial-pr-6";
assert preview.tutorials.lb.contentTitle == "[PR-6] Load Balancing";
assert generated.contentSource == root + "/tutorials/generated";
pkgs.runCommand "niximiuz-integration-pipeline"
  {
    inherit generated playground fingerprints;
    changed = flake.mkFingerprints { tutorials.lb = changedSource.tutorials.lb; };
    course = implicit.courses.scoped.staging;
    tutorial = preview.tutorials.lb;
    workspaceTutorial = workspace.tutorials.lb;
    nativeBuildInputs = [ pkgs.jq ];
  }
  ''
    grep -q 'Play on etcd-io (pr-6)' "$tutorial/content/index.md"
    grep -q 'name: etcd-io$' "$tutorial/content/index.md"
    grep -q 'Play on etcd-io (mark)' "$workspaceTutorial/content/index.md"
    grep -q 'name: etcd-io$' "$workspaceTutorial/content/index.md"
    test "$(cat "$tutorial/.content-name")" = lb-tutorial-pr-6
    test "$(cat "$playground/note")" = 'keep me'
    test "$(cat "$playground/content/__static__/instructions.txt")" = 'Start etcd'
    jq -e '.targets.main == "test-etcd"' "$playground/docker-bake.json"
    grep -q 'name: test-etcd$' "$playground/content/manifest.yaml"
    grep -Fq '[STAGING] Course scoped-staging' "$course/content/index.md"
    grep -q '^description: scoped-staging lesson-staging$' "$course/content/01-intro/00-index.md"
    grep -q '^course/scoped scoped-staging$' "$course/content/01-intro/01-start.md"
    test "$(cat "$generated/content/__static__/example.txt")" = live:etcd-io:generated-live
    test "$(cat "$generated/.content-name")" = generated
    if grep -q '^name:' "$generated/content/index.md"; then
      echo "Generated tutorial leaked its slug into the header" >&2
      exit 1
    fi
    jq -e '.canRead == ["anyone"]' "$generated/.access-control.json"
    jq -e 'length == 3 and (.["tutorial/generated"].source | length == 64)' "$fingerprints"
    jq -e --slurpfile changed "$changed" '
      .["tutorial/lb"] as $before | $changed[0]["tutorial/lb"] as $after |
      $before.content == $after.content and $before.source != $after.source
    ' "$fingerprints"
    touch "$out"
  ''
