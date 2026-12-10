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

  contentKinds = [
    "playgrounds"
    "tutorials"
    "challenges"
    "trainings"
    "courses"
    "vendors"
  ];

  # mkPackages: project an `mkContentPipeline` output into the flat
  # attrset `packages.<system>` wants: `<kind>-<entry>-<environment>` for
  # the named environments, `bake-<module>` for bake files. Kind names
  # are singularized (playgrounds → playground, courses → course), bake
  # files wrapped into symlink derivations.
  mkPackages =
    content:
    builtins.foldl' (
      acc: kind: acc // flatten (lib.removeSuffix "s" kind) (content.${kind} or { })
    ) { } contentKinds
    // wrapPaths (prefixed "bake" (content.bakeFiles or { }));

  # mkEntries: every entry, as a list of `{ kind; name; }` (kind
  # singular), by kind then name. Evaluates only: nothing is built.
  # `niximiuz entries` and `niximiuz tests` list entries from it.
  mkEntries =
    content:
    builtins.concatMap (
      kind:
      map (name: {
        kind = lib.removeSuffix "s" kind;
        inherit name;
      }) (builtins.attrNames (content.${kind} or { }))
    ) contentKinds;

  # mkFingerprints: a derivation whose output is a JSON object mapping
  # every entry (`"<kind>/<entry>"`, kind singular) to a SHA-256 of what
  # it builds in every named environment: the files it would push,
  # its bake file included. Two revisions' fingerprints differ for an
  # entry exactly when pushing it would change something, whatever
  # caused it: its own files, shared files, an entry it refers to, the
  # framework or a flake input. Building it builds every entry.
  mkFingerprints =
    content:
    let
      entries = builtins.concatMap (
        kind:
        lib.mapAttrsToList (entry: byEnvironment: {
          key = "${lib.removeSuffix "s" kind}/${entry}";
          inherit byEnvironment;
        }) (content.${kind} or { })
      ) contentKinds;

      # One `<key>\t<sha256>` line per entry. An entry's hash covers each
      # environment's name and output, in name order.
      entryLine =
        { key, byEnvironment }:
        let
          parts = lib.mapAttrsToList (
            environment: drv: ''printf '%s %s\n' ${lib.escapeShellArg environment} "$(hash_path ${drv})"''
          ) byEnvironment;
        in
        ''
          printf '%s\t%s\n' ${lib.escapeShellArg key} "$({
            ${lib.concatStringsSep "\n  " parts}
          } | sha256sum | cut -d' ' -f1)"
        '';
    in
    pkgs.runCommand "niximiuz-fingerprints" { nativeBuildInputs = [ pkgs.jq ]; } ''
      # A store path's contents, not its name: the name changes with every
      # input of its derivation even when the contents stay the same.
      hash_path() {
        if [[ -d "$1" ]]; then
          tar --format=gnu --sort=name --mtime=@0 --owner=0 --group=0 --numeric-owner \
            -C "$1" -cf - .
        else
          cat "$1"
        fi | sha256sum | cut -d' ' -f1
      }

      {
        ${lib.concatMapStrings entryLine entries}
      } | jq -Rn '[inputs | split("\t") | {key: .[0], value: .[1]}] | from_entries' > $out
    '';
in
{
  inherit
    flatten
    flattenEnvironment
    wrapPaths
    mkPackages
    mkEntries
    mkFingerprints
    ;
}
