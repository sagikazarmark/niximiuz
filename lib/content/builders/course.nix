# Course content builder.
#
# Static mode (no `source`): the caller supplies the `children` tree.
# Channels are iterated, __CHANNEL__ is substituted throughout the tree,
# and top-level accessControl is injected for public channels.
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
# the course manifest's args plus `nodeName` (its directory name). `kind`
# is set from the node's position; `name` and `slug`, which the platform
# requires, default to the directory name with and without its number
# prefix. A lesson publishes its numbered pages (`01-overview.md`, ...)
# and static/; anything else (author notes, resources/, templates/) stays
# behind. Module and lesson 00-index.md files are header-only, so
# `index.md` is rejected below the course root, as are pages directly in a
# module.
#
# Templates see `@channel@`, `@course.*@` (the root manifest), `@data.*@`,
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

  namesWhere =
    pred: dir:
    let
      entries = builtins.readDir dir;
    in
    builtins.filter (n: pred entries.${n}) (builtins.attrNames entries);
  dirNames = namesWhere (t: t == "directory");
  fileNames = namesWhere (t: t != "directory");

  isDirAt = p: builtins.pathExists p && builtins.readFileType p == "directory";
  optionalDir = p: if isDirAt p then p else null;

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

  # Top-level accessControl for public channels (playgrounds nest it under
  # manifest.playground instead).
  withAccessControl =
    channelConfig: resolved:
    if content.isChannelPublic channelConfig then
      resolved // { accessControl = content.publicAccessControl; }
    else
      resolved;
in
{
  mkCourse =
    args@{
      name,
      manifest ? null,
      loadManifest ? null,
      children ? { },
      rootFiles ? null,
      # Orchestrating-mode args.
      source ? null,
      templateDirs ? [ ],
      data ? { },
      rootFilesFor ? _channel: { },
      # Args for module/lesson manifest.nix functions (the collector passes
      # the same args the course's own manifest.nix gets).
      manifestArgsFor ? channel: { inherit name channel; },
      ...
    }:
    let
      # Drop builder-only args so they don't leak to core.mkCourse.
      restArgs = builtins.removeAttrs args [
        "loadManifest"
        "source"
        "templateDirs"
        "data"
        "rootFilesFor"
        "manifestArgsFor"
      ];

      fail = msg: throw "content.mkCourse ${name}: ${msg}";

      getManifest =
        if loadManifest != null then
          loadManifest
        else if manifest != null then
          _: manifest
        else
          fail "manifest or loadManifest is required";

      probe = getManifest null;
      channels = probe.channels or (fail "manifest.channels is required");

      resolveRoot =
        channelName:
        withAccessControl channels.${channelName} (
          content.resolveChannelFields channelName (getManifest channelName)
        );

      # ---------- static mode ----------

      forChannelStatic =
        channelName:
        core.mkCourse (
          restArgs
          // {
            inherit name;
            manifest = resolveRoot channelName;
            children = content.substituteChannel channelName children;
          }
        );

      # ---------- orchestrating mode ----------

      tree = discoverCourse fail source;
      treeNodes = flattenTree tree;

      loadNodeManifest =
        channelName: node:
        let
          imported = import (source + "/${node.rel}/manifest.nix");
          raw =
            if builtins.isFunction imported then
              imported (manifestArgsFor channelName // { nodeName = baseNameOf node.rel; })
            else
              imported;
          authoredKind = raw.kind or node.kind;
        in
        if authoredKind != node.kind then
          fail "${node.rel}/manifest.nix: kind is \"${authoredKind}\", but this directory holds a ${node.kind}"
        else
          # Defaulted here as well as in core so templates see them.
          content.substituteChannel channelName (
            core.courseNodeDefaults (baseNameOf node.rel) raw // { inherit (node) kind; }
          );

      coursePartials = content.template.partialsFrom templateDirs;

      forChannelSource =
        channelName:
        let
          resolved = resolveRoot channelName;
          rootManifest = resolved // {
            kind = "course";
          };

          manifests = builtins.listToAttrs (
            map (node: {
              name = node.rel;
              value = loadNodeManifest channelName node;
            }) treeNodes
          );

          baseVars = {
            channel = channelName;
            course = common.templateManifest rootManifest;
            inherit data;
          };

          # A lesson page, rendered in the lesson's directory with the
          # lesson as `manifest` (and its module, if any, as `module`).
          renderPage =
            node: moduleVars: page:
            let
              dir = source + "/${node.rel}";
            in
            pkgs.writeText page (
              content.template.renderFile {
                inherit dir;
                partials = coursePartials // content.template.partialsFrom [ (dir + "/templates") ];
                vars =
                  baseVars
                  // moduleVars
                  // {
                    manifest = common.templateManifest manifests.${node.rel};
                  };
              } (dir + "/${page}")
            );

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

          rootStatic = optionalDir (source + "/static");

          baseArgs = {
            inherit name;
            # Like other kinds: the slug goes to .content-name, not the header.
            manifest = builtins.removeAttrs resolved [ "name" ];
            body =
              if builtins.pathExists (source + "/index.md") then
                content.template.renderFile {
                  dir = source;
                  partials = coursePartials;
                  vars = baseVars // {
                    manifest = baseVars.course;
                  };
                } (source + "/index.md")
              else
                "";
            static = rootStatic;
            children = toCoreNodes { } tree;
            rootFiles = {
              ".content-name" = pkgs.writeText "content-name" resolved.name;
            };
          };

          withCallerRootFiles = common.applyRootFiles "content.mkCourse.rootFiles" baseArgs rootFiles;
        in
        core.mkCourse (
          common.applyRootFiles "content.mkCourse.rootFilesFor" withCallerRootFiles (rootFilesFor channelName)
        );

      forChannel = if source == null then forChannelStatic else forChannelSource;
    in
    builtins.listToAttrs (
      map (c: {
        name = c;
        value = forChannel c;
      }) (builtins.attrNames channels)
    );
}
