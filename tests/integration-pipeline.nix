# Exercise discovery, cross-references and publication through the real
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
  preview = mixed.preview {
    id = "pr-6";
    include = [
      {
        kind = "tutorial";
        name = "lb";
      }
    ];
  };
  generated = explicit.tutorials.generated.live;
  playground = preview.playgrounds.etcd;
  fingerprints = flake.mkFingerprints explicit;
  collision = pipeline {
    contentOverlay = _final: prev: {
      mkGuide = args: prev.mkTutorial (args // { manifest.name = "lb-tutorial"; });
    };
  };
  wrongKind = pipeline {
    contentOverlay = _final: prev: {
      mkGuide = args: (prev.mkTutorial args) // { contentKind = "course"; };
    };
  };
in
assert !(builtins.tryEval collision.tutorials.lb.live.contentName).success;
assert !(builtins.tryEval wrongKind.tutorials.generated.live.contentName).success;
assert explicit.tutorials.lb.staging.drvPath == mixed.tutorials.lb.staging.drvPath;
assert explicit.playgrounds.etcd.live.manifest.description == "lb-tutorial";
assert playground.manifest.description == "lb-tutorial-pr-6";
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
    nativeBuildInputs = [ pkgs.jq ];
  }
  ''
    grep -q 'Play on etcd-io-staging (pr-6)' "$tutorial/content/index.md"
    grep -q 'name: etcd-io-staging' "$tutorial/content/index.md"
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
