# Course content builder.
#
# Static mode (no `source`): the caller supplies the `children` tree,
# which passes through as given. The root manifest is resolved for the
# environment. Access control is set through the platform's API, like a
# tutorial's (common.accessControlFile): course files can't carry it.
#
# Orchestrating mode (`source` given, as the directory loader does): the
# course is read from disk,
#
#   <course>/
#     manifest.nix  index.md  static/  templates/
#     lessons/<lesson>/             a simple course, or
#     modules/<module>/<lesson>/    a modular course (not both)
#
# and its pages are rendered with content.template. Every module and
# lesson directory has a manifest.nix: a plain attrset, or a function of
# the course manifest's args (`nodeManifestArgs`) plus `nodeName` (its
# directory name). `kind`
# is set from the node's position; `name` and `slug`, which the platform
# requires, default to the directory name with and without its number
# prefix; modules and lessons need a description. A lesson publishes its
# numbered pages (`01-overview.md`, ...) as units and its static/;
# anything else (author notes, resources/, templates/) stays behind. A
# page starts with its title as a `# Heading`, which becomes the unit's
# title; the unit's name is the file name without its number prefix. Module and lesson 00-index.md files are header-only, so
# `index.md` is rejected below the course root, as are pages directly in a
# module.
#
# Templates see `@env.*@`, `@course.*@` (the root manifest), `@data.*@`,
# `@manifest.*@` (the page's own node: the course on index.md, the lesson
# on lesson pages) and, in a modular course, `@module.*@`. A lesson's
# `templates/` adds to (and overrides) the course's partials, and its
# readFile* paths are relative to the lesson directory.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };

  isNumberedPage = n: builtins.match "[0-9]+-.*\\.md" n != null;

  # splitTitle: a page's leading `# Title` line (after blank lines) and
  # the rest, or null without one. Line by line: what `.` matches across
  # newlines differs between Nix's regex engines on Linux and macOS.
  splitTitle =
    text:
    let
      blank = l: builtins.match "[[:space:]]*" l != null;
      dropBlank = ls: if ls != [ ] && blank (builtins.head ls) then dropBlank (builtins.tail ls) else ls;
      rest = dropBlank (pkgs.lib.splitString "\n" text);
      heading =
        if rest == [ ] then
          null
        else
          builtins.match "#[[:space:]]+(.*[^[:space:]])[[:space:]]*" (builtins.head rest);
    in
    if heading == null then
      null
    else
      {
        title = builtins.head heading;
        body = builtins.concatStringsSep "\n" (dropBlank (builtins.tail rest));
      };

  namesWhere =
    pred: dir:
    let
      entries = builtins.readDir dir;
    in
    builtins.filter (n: pred entries.${n}) (builtins.attrNames entries);
  dirNames = namesWhere (t: t == "directory");
  fileNames = namesWhere (t: t != "directory");

  isDirAt = p: builtins.pathExists p && builtins.readFileType p == "directory";

  # A node's static/ as a path inside the course's own store copy rather
  # than a store path of its own, so relative symlinks into the rest of the
  # course (e.g. ../../../../static/x.svg) still resolve when copied.
  optionalSourceDir =
    source: rel: if isDirAt (source + "/${rel}") then [ "${source}/${rel}" ] else null;

  # discoverCourse: read the module/lesson tree under `source` at eval
  # time. Returns { <dir-name> = node; } where node is
  #   { rel, kind, pages, children }
  #   rel: source dir below the course root ("modules/01-a/01-b")
  #   pages: numbered page filenames to publish (lessons only)
  discoverCourse =
    fail: source:
    let
      nodesFrom =
        mkNode: rel: names:
        builtins.listToAttrs (
          map (n: {
            name = n;
            value = mkNode "${rel}/${n}";
          }) names
        );

      requireManifest =
        rel: node:
        if builtins.pathExists (source + "/${rel}/manifest.nix") then
          node
        else
          fail "${rel}: missing manifest.nix";

      lessonNode =
        rel:
        let
          files = fileNames (source + "/${rel}");
        in
        requireManifest rel (
          if builtins.elem "index.md" files then
            fail "${rel}/index.md: a lesson's 00-index.md is header-only; move the text into a numbered page such as 01-overview.md"
          else
            {
              inherit rel;
              kind = "lesson";
              pages = builtins.filter isNumberedPage files;
              children = { };
            }
        );

      moduleNode =
        rel:
        let
          dir = source + "/${rel}";
          strayPages = builtins.filter (n: n == "index.md" || isNumberedPage n) (fileNames dir);
          lessonDirs = builtins.filter (
            n:
            !(builtins.elem n [
              "static"
              "templates"
            ])
          ) (dirNames dir);
        in
        requireManifest rel (
          if strayPages != [ ] then
            fail "${rel}: modules hold lessons, not pages (found ${builtins.concatStringsSep ", " strayPages}); move the text into a lesson"
          else
            {
              inherit rel;
              kind = "module";
              pages = [ ];
              children = nodesFrom lessonNode rel lessonDirs;
            }
        );

      hasLessons = isDirAt (source + "/lessons");
      hasModules = isDirAt (source + "/modules");
    in
    if hasLessons && hasModules then
      fail "a course has lessons/ or modules/, not both"
    else if hasLessons then
      nodesFrom lessonNode "lessons" (dirNames (source + "/lessons"))
    else if hasModules then
      nodesFrom moduleNode "modules" (dirNames (source + "/modules"))
    else
      { };

  flattenTree =
    nodes: builtins.concatMap (n: [ n ] ++ flattenTree n.children) (builtins.attrValues nodes);

  # builderArgs for orchestrating mode: the course tree read from `source`.
  # Besides the common args, takes `nodeManifestArgs`: the args for module
  # and lesson manifest.nix functions (the collector passes the same args
  # the course's own manifest.nix gets).
  sourceArgs =
    {
      name,
      env,
      source,
      templateDirs,
      templateFunctions,
      data,
      resolved,
      staticDir,
      args,
      ...
    }:
    let
      fail = msg: throw "content.mkCourse ${name}: ${msg}";

      nodeManifestArgs =
        args.nodeManifestArgs or {
          inherit name;
          env = content.environment.view env;
        };

      tree = discoverCourse fail source;
      treeNodes = flattenTree tree;

      loadNodeManifest =
        node:
        let
          imported = import (source + "/${node.rel}/manifest.nix");
          raw =
            if builtins.isFunction imported then
              imported (nodeManifestArgs // { nodeName = baseNameOf node.rel; })
            else
              imported;
          authoredKind = raw.kind or node.kind;
        in
        if authoredKind != node.kind then
          fail "${node.rel}/manifest.nix: kind is \"${authoredKind}\", but this directory holds a ${node.kind}"
        else
          # Defaulted here as well as in core so templates see them.
          core.courseNodeDefaults (baseNameOf node.rel) raw // { inherit (node) kind; };

      coursePartials = content.template.partialsFrom templateDirs;

      manifests = builtins.listToAttrs (
        map (node: {
          name = node.rel;
          value = loadNodeManifest node;
        }) treeNodes
      );

      baseVars = {
        env = content.environment.view env;
        course = common.templateManifest (resolved // { kind = "course"; });
        inherit data;
      };

      renderIn =
        dir: partials: vars: path:
        content.template.renderFile {
          inherit dir partials vars;
          functions = templateFunctions;
        } path;

      # A lesson page, rendered in the lesson's directory with the lesson
      # as `manifest` (and its module, if any, as `module`), as a unit: its
      # leading `# Title` line becomes the unit's title.
      renderPage =
        node: moduleVars: page:
        let
          dir = source + "/${node.rel}";
          rendered = renderIn dir (coursePartials // content.template.partialsFrom [ (dir + "/templates") ]) (
            baseVars
            // moduleVars
            // {
              manifest = common.templateManifest manifests.${node.rel};
            }
          ) (dir + "/${page}");
          unit = splitTitle rendered;
        in
        if unit == null then
          fail "${node.rel}/${page}: a page starts with its title, as a \"# Heading\" line"
        else
          # JSON strings are YAML scalars: the title needs no escaping of
          # its own.
          pkgs.writeText page ''
            ---
            kind: unit
            title: ${builtins.toJSON unit.title}
            name: ${builtins.toJSON (builtins.head (builtins.match "[0-9]+-(.+)[.]md" page))}
            ---

            ${unit.body}'';

      toCoreNodes =
        moduleVars: nodes:
        builtins.mapAttrs (
          _: node:
          let
            childModuleVars =
              if node.kind == "module" then
                { module = common.templateManifest manifests.${node.rel}; }
              else
                moduleVars;
          in
          {
            manifest = manifests.${node.rel};
            static = optionalSourceDir source "${node.rel}/static";
            contentFiles = builtins.listToAttrs (
              map (page: {
                name = page;
                value = renderPage node moduleVars page;
              }) node.pages
            );
            children = toCoreNodes childModuleVars node.children;
          }
        ) nodes;
    in
    {
      inherit name;
      # Like other kinds: the slug goes to .content-name, not the header.
      manifest = builtins.removeAttrs resolved [ "name" ];
      body =
        if builtins.pathExists (source + "/index.md") then
          renderIn source coursePartials (baseVars // { manifest = baseVars.course; }) (source + "/index.md")
        else
          "";
      static = staticDir;
      children = toCoreNodes { } tree;
      rootFiles = common.contentNameFile resolved.name;
    };
in
{
  mkCourse = common.mkBuilder {
    kind = "course";
    coreBuilder = core.mkCourse;
    builderArgs = sourceArgs;
  };
}
