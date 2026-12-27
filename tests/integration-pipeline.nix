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
          mkScope = { modules, ... }: {
            modules = builtins.mapAttrs (_: file: import file { }) modules;
          };
          mkBakeFile = module: pkgs.writeText "bake.json" (builtins.toJSON module);
        };
        extraManifestLibExtensions = _name: _path: _env: _final: _prev: {
          examplePlayground = "etcd-io";
        };
        contentOverlay = _final: prev: {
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
        extraPostResolve.playgrounds = env: resolved: resolved // { base = "base-${env.id}"; };
      }
      // overrides
    );
  explicit = pipeline { };
  mixed = pipeline { tutorialsDir = ./fixtures/content/tutorials; };
  preview = mixed.preview { id = "pr-6"; };
  workspace = (pipeline { environments = { }; }).workspace { id = "mark"; };
  generated = explicit.tutorials.generated.live;
  playground = preview.playgrounds.etcd;
  fingerprints = flake.mkFingerprints explicit;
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
assert playground.manifest.playground.accessControl.canStart == [ "anyone" ];
assert preview.tutorials.lb.contentKind == "tutorial";
assert preview.tutorials.lb.contentBaseName == "lb-tutorial";
assert preview.tutorials.lb.contentName == "lb-tutorial-pr-6";
assert preview.tutorials.lb.contentTitle == "[PR-6] Load Balancing";
assert generated.contentSource == root + "/tutorials/generated";
pkgs.runCommand "niximiuz-integration-pipeline"
  {
    inherit generated playground fingerprints;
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
    jq -e '.targets.main == "etcd"' "$playground/docker-bake.json"
    grep -q 'name: etcd$' "$playground/content/manifest.yaml"
    test "$(cat "$generated/content/__static__/example.txt")" = live:etcd-io
    test "$(cat "$generated/.content-name")" = generated
    if grep -q '^name:' "$generated/content/index.md"; then
      echo "Generated tutorial leaked its slug into the header" >&2
      exit 1
    fi
    jq -e '.canRead == ["anyone"]' "$generated/.access-control.json"
    jq -e 'length == 3 and (.["tutorial/generated"].source | length == 64)' "$fingerprints"
    touch "$out"
  ''
