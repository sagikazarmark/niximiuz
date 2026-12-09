# Flake-output shaping helpers. Turn the nested
# `content.<kind>.<entry>.<environment>` surface of `mkContentPipeline` into
# the flat attrsets `packages.<system>.*` expects.
#
# Naming is a convention, not a mandate: if your repo wants a different
# scheme (dots, slashes, kind-last), compose `flatten` with your own
# projection instead of using `mkPackages`.
{ pkgs }:
let
  inherit (pkgs) lib;

  # flatten: `{ <entry> = { <environment> = v; }; }` →
  # `{ "<prefix>-<entry>-<environment>" = v; }`. Pure; works on any nested
  # attrset, not just derivations.
  flatten =
    prefix: byEntry:
    builtins.listToAttrs (
      builtins.concatLists (
        lib.mapAttrsToList (
          entry: byEnvironment:
          lib.mapAttrsToList (environment: value: {
            name = "${prefix}-${entry}-${environment}";
            value = value;
          }) byEnvironment
        ) byEntry
      )
    );

  # wrapPaths: convert `{ name = <store-path>; ... }` into
  # `{ name = <derivation symlinking that path>; ... }`. Bake files come
  # out of nix-docker-bake as raw store paths; `packages.<system>.*`
  # requires derivations, so this wraps them into trivial symlink drvs.
  wrapPaths =
    byName: builtins.mapAttrs (name: path: pkgs.runCommand name { } "ln -s ${path} $out") byName;

  prefixed =
    prefix: byName: lib.mapAttrs' (name: value: lib.nameValuePair "${prefix}-${name}" value) byName;

  # flattenEnvironment: one environment's content
  # (`{ playgrounds = { <entry> = drv; }; ... }`, as `forEnvironment` and
  # `preview` return it) → `{ "<kind>-<entry>" = drv; }`, kinds singular.
  flattenEnvironment =
    built:
    builtins.foldl' (acc: kind: acc // prefixed (lib.removeSuffix "s" kind) built.${kind}) { } (
      builtins.attrNames built
    );

  # mkPackages: project an `mkContentPipeline` output into the flat
  # attrset `packages.<system>` wants: `<kind>-<entry>-<environment>` for
  # the named environments, `bake-<module>` for bake files. Kind names
  # are singularized (playgrounds → playground, courses → course), bake
  # files wrapped into symlink derivations.
  mkPackages =
    content:
    flatten "playground" (content.playgrounds or { })
    // flatten "tutorial" (content.tutorials or { })
    // flatten "challenge" (content.challenges or { })
    // flatten "training" (content.trainings or { })
    // flatten "course" (content.courses or { })
    // flatten "vendor" (content.vendors or { })
    // wrapPaths (prefixed "bake" (content.bakeFiles or { }));
in
{
  inherit
    flatten
    flattenEnvironment
    wrapPaths
    mkPackages
    ;
}
