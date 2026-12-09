# Environments: where content is published. `live` is the real thing;
# any other environment (staging, a pull request preview, ...) publishes a
# copy whose name and title are derived from the authored ones:
#
#   name   foo            → foo-staging, foo-pr-6
#   title  Foo Bar Baz    → [STAGING] Foo Bar Baz, [PR-6] Foo Bar Baz
#
# Authored names and titles are checked against the platform's limits
# minus the room the longest environment id needs, so every environment
# fits as soon as the live one does. All pure: no IO, no derivations.
{ lib }:
let
  inherit (builtins)
    attrNames
    concatStringsSep
    isBool
    isString
    stringLength
    ;

  # Platform limits, and the longest environment id ("pr-99999").
  limits = {
    name = {
      min = 5;
      max = 80;
    };
    title = {
      min = 10;
      max = 120;
    };
    id = 8;
  };

  # What a non-live environment adds: "-<id>" to names, "[<ID>] " to titles.
  reserve = {
    name = 1 + limits.id;
    title = 3 + limits.id;
  };

  isSlug = s: builtins.match "[a-z0-9]([a-z0-9-]*[a-z0-9])?" s != null;

  # mkEnvironment: an environment.
  #
  #   id             "live", "staging", "pr-6", ...: lowercase letters, digits
  #                  and dashes, at most `limits.id` characters
  #   accessControl  access control the environment imposes on the kinds
  #                  that carry it in their files (playgrounds, courses);
  #                  null leaves it as authored
  #   members        [ { kind; name; } ] entries published in this
  #                  environment, null for all of them. References to
  #                  other entries (`nameOf`) resolve to `fallback`.
  #   fallback       the environment non-members are published in
  mkEnvironment =
    {
      id,
      accessControl ? null,
      members ? null,
      fallback ? null,
    }:
    let
      where = "mkEnvironment \"${toString id}\"";
    in
    if !(isString id) || !(isSlug id) then
      throw "${where}: the id must be lowercase letters, digits and dashes"
    else if stringLength id > limits.id then
      throw "${where}: the id is longer than ${toString limits.id} characters"
    else if members != null && fallback == null then
      throw "${where}: members need a fallback environment for everything else"
    else
      {
        inherit
          id
          accessControl
          members
          fallback
          ;
        isLive = id == "live";
      };

  # What manifests and templates see of an environment.
  view = env: { inherit (env) id isLive; };

  deriveName = env: name: if env.isLive then name else "${name}-${env.id}";

  deriveTitle = env: title: if env.isLive then title else "[${lib.toUpper env.id}] ${title}";

  checkLength =
    where: what: value: min: max: hint:
    let
      n = stringLength value;
    in
    if n < min then
      throw "${where}: ${what} \"${value}\" is ${toString n} characters; the platform needs at least ${toString min}"
    else if n > max then
      throw "${where}: ${what} \"${value}\" is ${toString n} characters; at most ${toString max} ${hint}"
    else
      value;

  checkName =
    where: name:
    if !(isString name) then
      throw "${where}: name must be a string"
    else if !(isSlug name) then
      throw "${where}: name \"${name}\" must be lowercase letters, digits and dashes, starting and ending with a letter or digit"
    else
      checkLength where "name" name limits.name.min (limits.name.max - reserve.name)
        "leave room for an environment suffix such as \"-pr-1234\" (the platform allows ${toString limits.name.max})";

  checkTitle =
    where: title:
    if !(isString title) then
      throw "${where}: title must be a string"
    else
      checkLength where "title" title limits.title.min (limits.title.max - reserve.title)
        "leave room for an environment marker such as \"[PR-1234] \" (the platform allows ${toString limits.title.max})";

  # resolveManifest: an authored manifest as published in `env`. `name`
  # (the slug) defaults to `defaultName`; `public` is an authoring field
  # (see accessControlFor) and is dropped.
  resolveManifest =
    {
      env,
      defaultName,
      where,
    }:
    manifest:
    let
      name = checkName where (manifest.name or defaultName);
    in
    if manifest ? public && !(isBool manifest.public) then
      throw "${where}: public must be a boolean"
    else
      builtins.removeAttrs manifest [ "public" ]
      // {
        name = deriveName env name;
      }
      // lib.optionalAttrs (manifest ? title) {
        title = deriveTitle env (checkTitle where manifest.title);
      };

  publicAccessControl = {
    canList = [ "anyone" ];
    canRead = [ "anyone" ];
    canStart = [ "anyone" ];
  };

  defaultAccessControl = {
    canList = [ "owner" ];
    canRead = [ "owner" ];
    canStart = [ "owner" ];
  };

  # accessControlFor: the access control `env` gives an authored manifest,
  # or null to leave it as authored. The environment's own wins; otherwise
  # `public = true` opens up the live copy.
  accessControlFor =
    env: manifest:
    if env.accessControl != null then
      env.accessControl
    else if env.isLive && (manifest.public or false) then
      publicAccessControl
    else
      null;

  # apiAccessControl: the access control to set through the platform's
  # API for a `kind` that doesn't keep it in its files (all but
  # playgrounds), from the one `accessControlFor` gives. Setting it
  # replaces all of it, so every dimension the kind has gets a value:
  # `canPreview` (the intro before the full body) defaults to `canRead`,
  # and a challenge's `canReadSolution` to the owner alone, so that
  # opening a challenge up doesn't give its solution away. Vendors have
  # nothing to start, so they drop `canStart`.
  apiAccessControl =
    kind: accessControl:
    let
      withPreview =
        lib.optionalAttrs (accessControl ? canRead) { canPreview = accessControl.canRead; }
        // lib.optionalAttrs (kind == "challenge") { canReadSolution = [ "owner" ]; }
        // accessControl;
    in
    if kind == "vendor" then builtins.removeAttrs withPreview [ "canStart" ] else withPreview;

  # The environment `kind`/`entry` is published in, seen from `env`.
  environmentOf =
    env: kind: entry:
    if env.members == null || builtins.any (m: m.kind == kind && m.name == entry) env.members then
      env
    else
      env.fallback;

  # nameOf: the published name of another entry, seen from `env`. `names`
  # is the authored name of every entry: { <kind> = { <entry> = name; }; }.
  nameOf =
    names: env: kind: entry:
    let
      byKind =
        names.${kind}
          or (throw "nameOf: unknown kind \"${kind}\" (have: ${concatStringsSep ", " (attrNames names)})");
      name =
        byKind.${entry}
          or (throw "nameOf: no ${kind} \"${entry}\" (have: ${concatStringsSep ", " (attrNames byKind)})");
    in
    deriveName (environmentOf env kind entry) name;

  # checkUnique: whether `entry`'s name in `env` is its own among the
  # `kind` entries of `names`: no other entry has the same authored name,
  # and no other entry's authored name is what `env` turns this one into
  # (foo-staging, published from foo, against a real foo-staging).
  checkUnique =
    names: env: kind: entry:
    let
      byKind = names.${kind};
      own = byKind.${entry};
      published = deriveName env own;
      others = builtins.filter (e: e != entry) (attrNames byKind);
      sameName = lib.findFirst (e: byKind.${e} == own) null others;
      takenName = lib.findFirst (e: byKind.${e} == published) null others;
    in
    if sameName != null then
      throw "${kind} ${entry}: ${kind} ${sameName} has the same name, \"${own}\""
    else if takenName != null then
      throw "${kind} ${entry}: its ${env.id} name \"${published}\" is the name of ${kind} ${takenName}"
    else
      true;
in
{
  inherit
    limits
    mkEnvironment
    view
    deriveName
    deriveTitle
    resolveManifest
    publicAccessControl
    defaultAccessControl
    accessControlFor
    apiAccessControl
    environmentOf
    nameOf
    checkUnique
    ;
}
