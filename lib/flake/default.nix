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

  # Only the flake check compares entries. Use actual published names
  # across all named environments, including overrides and derived slugs.
  mkNameCheck =
    content:
    let
      copies = builtins.concatMap (
        { kind, name }:
        lib.mapAttrsToList (id: drv: {
          target = "${kind}/${drv.contentName}";
          origin = "${kind}/${name} (${id})";
        }) content."${kind}s".${name}
      ) (mkEntries content);
      byTarget = builtins.groupBy (copy: copy.target) copies;
      collisions = lib.filterAttrs (_: group: builtins.length group > 1) byTarget;
      describe = target: group: "${target}: ${lib.concatMapStringsSep ", " (copy: copy.origin) group}";
    in
    if collisions != { } then
      throw "Duplicate published names:\n${lib.concatStringsSep "\n" (lib.mapAttrsToList describe collisions)}"
    else
      pkgs.runCommand "niximiuz-content-names" { } "touch $out";

  # mkFingerprints: a derivation whose output is a JSON object mapping
  # every entry (`"<kind>/<entry>"`, kind singular) to two SHA-256s:
  #
  #   content  what it builds in every named environment: the files it
  #            would push, its bake file included. Two revisions'
  #            differ exactly when pushing it would change something,
  #            whatever caused it: its own files, shared files, an entry
  #            it refers to, the framework or a flake input.
  #   source   its source directory (`contentSource`): differs when any
  #            file of it does, those it doesn't push included, such as
  #            its solver and tests. Empty without one.
  #
  # Building it builds every entry.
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

      # One `<key>\t<content sha256>\t<source sha256>` line per entry. The
      # content hash covers each environment's name and output, in name
      # order; the source hash, the source directory every environment
      # shares.
      entryLine =
        { key, byEnvironment }:
        let
          parts = lib.mapAttrsToList (
            environment: drv: ''printf '%s %s\n' ${lib.escapeShellArg environment} "$(hash_path ${drv})"''
          ) byEnvironment;
          source = (lib.head (lib.attrValues byEnvironment)).contentSource or null;
        in
        ''
          printf '%s\t%s\t%s\n' ${lib.escapeShellArg key} "$({
            ${lib.concatStringsSep "\n  " parts}
          } | sha256sum | cut -d' ' -f1)" "${if source == null then "" else "$(hash_path ${source})"}"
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
      } | jq -Rn '[inputs | split("\t") | {key: .[0], value: {content: .[1], source: .[2]}}] | from_entries' > $out
    '';
in
{
  inherit
    mkNameCheck
    flatten
    flattenEnvironment
    wrapPaths
    mkPackages
    mkEntries
    mkFingerprints
    ;
}
