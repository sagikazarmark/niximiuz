# Structural builder for course-shaped content.
{
  pkgs,
  writeFrontMatter,
  resolveCover,
  makeFilesCmds,
  makeFilesCmdsMulti,
  assertNoReservedNames,
  buildTimeSubstCmd,
  check,
  ...
}:
let
  # The platform's course shape: course → module → lesson, or course →
  # lesson. Nothing nests deeper.
  maxDepth = 2;

  # courseNodeDefaults: the platform requires `name` and `slug` on every
  # module and lesson. name defaults to the node's directory name
  # ("03-metric-types"), slug to the name minus its number prefix
  # ("metric-types"). Authored values win; an authored name feeds the slug.
  courseNodeDefaults =
    dirName: manifest:
    let
      name = manifest.name or dirName;
      numbered = builtins.match "[0-9]+-(.+)" name;
    in
    {
      inherit name;
      slug = if numbered == null then name else builtins.head numbered;
    }
    // manifest;

  # Recursive assembler. Cover resolution applies at every level.
  # `label` is the node's path below the course root: for error messages,
  # and its last segment is the node's directory (see courseNodeDefaults).
  # `createdAt` is the parent's: a module or lesson without its own
  # inherits it, since the platform's lesson pages fail without one.
  buildNode =
    outPath: depth: label: createdAt: node:
    let
      isRoot = depth == 0;
      indexName = if isRoot then "index.md" else "00-index.md";

      # Module/lesson 00-index.md is header-only on the platform: text
      # there would be published but never shown.
      checkedNode =
        if depth > maxDepth then
          throw "mkCourse: ${label}: courses nest at most ${toString maxDepth} levels (course → module → lesson)"
        else if !isRoot && node ? body then
          throw "mkCourse: ${label}: body is not supported below the course root (00-index.md is header-only); put the text in a numbered page via contentFiles, e.g. \"01-overview.md\""
        else if !isRoot && !(builtins.isString (node.manifest.description or null)) then
          throw "mkCourse: ${label}: a ${
            node.manifest.kind or "module or lesson"
          } needs a description: the platform rejects one without"
        else
          node;

      # Reserved: builder-owned files at this node + every child directory
      # name (children land as subdirs and must not be shadowed).
      children = checkedNode.children or { };
      childNames = builtins.attrNames children;
      ctx = if isRoot then "mkCourse.contentFiles" else "mkCourse.children.${label}.contentFiles";
      checkedContentFiles = assertNoReservedNames ctx (
        [
          indexName
          "__static__"
        ]
        ++ childNames
      ) (checkedNode.contentFiles or null);

      # The root's name is the caller's; modules and lessons get defaults.
      nodeManifest =
        if isRoot then
          checkedNode.manifest
        else
          { inherit createdAt; } // courseNodeDefaults (baseNameOf label) checkedNode.manifest;

      coverRes = resolveCover nodeManifest;

      indexFile = writeFrontMatter {
        frontmatter = coverRes.manifest;
        body = checkedNode.body or "";
        name = indexName;
      };

      staticLine = makeFilesCmdsMulti [
        (checkedNode.static or null)
        coverRes.coverSources
      ] "${outPath}/__static__";

      contentFileLines = makeFilesCmds checkedContentFiles outPath;
      childLines = builtins.concatStringsSep "\n" (
        map (
          childName:
          let
            childPath = "${outPath}/${childName}";
            childLabel = if isRoot then childName else "${label}/${childName}";
          in
          "mkdir -p ${childPath}\n"
          + buildNode childPath (depth + 1) childLabel (
            if isRoot then createdAt else nodeManifest.createdAt
          ) children.${childName}
        ) childNames
      );
    in
    builtins.concatStringsSep "\n" [
      "mkdir -p ${outPath}"
      "cp ${indexFile} ${outPath}/${indexName}"
      staticLine
      contentFileLines
      childLines
    ];
in
{
  inherit courseNodeDefaults;

  # mkCourse: assemble a course output tree.
  #
  # Output layout (root):
  #   $out/content/index.md: YAML frontmatter (manifest+kind) + body
  #   $out/content/__static__/: root static + cover (optional)
  #   $out/content/<child-name>/: one directory per entry in `children`
  #   $out/content/<file>: from root's `contentFiles`
  #   $out/<file>: from `rootFiles`
  #
  # Children recursively accept { manifest, static?, contentFiles?,
  # children? }; each child subtree emits 00-index.md in its directory,
  # and its manifest needs a description (the platform's requirement).
  # That file is header-only (the platform shows no text there), so
  # children take no `body`: page text goes in numbered contentFiles
  # ("01-overview.md", ...). At most two levels: module → lesson. A
  # child's `name` and `slug` default from its key (see courseNodeDefaults).
  # Cover resolution applies at every node.
  #
  # File-spec params (static, contentFiles, rootFiles) accept the same
  # shapes as in mkPlayground.
  #
  # `kind = "course"` is injected at the root; children supply their own
  # (typically "module" or "lesson").
  #
  # The root manifest needs a `createdAt` ("2026-12-10"): modules and
  # lessons without their own inherit their parent's, since the platform's
  # lesson pages fail to load without one.
  mkCourse =
    {
      name,
      manifest,
      body ? "",
      static ? null,
      contentFiles ? null,
      rootFiles ? null,
      children ? { },
    }:
    let
      rootManifest = manifest // {
        kind = "course";
      };

      checkedRootFiles = assertNoReservedNames "mkCourse.rootFiles" [ "content" ] rootFiles;
      rootFileCmds = makeFilesCmds checkedRootFiles "$out";

      createdAt =
        if builtins.isString (manifest.createdAt or null) && manifest.createdAt != "" then
          manifest.createdAt
        else
          throw "mkCourse ${name}: the course needs a createdAt (e.g. \"2026-12-10\"): its modules and lessons inherit it, and the platform's lesson pages fail to load without one";

      # Forced: a course without modules or lessons would never read it.
      contentTree = builtins.seq createdAt buildNode "$out/content" 0 "" createdAt {
        manifest = rootManifest;
        inherit
          body
          static
          contentFiles
          children
          ;
      };
    in
    pkgs.runCommand name { } ''
      ${contentTree}
      ${rootFileCmds}
      ${buildTimeSubstCmd}
    '';

  # checkCourseManifest: light shape validation for the root course manifest.
  checkCourseManifest =
    let
      c = check "checkCourseManifest";
    in
    m:
    assert c.kind m "course";
    assert c.nonEmptyString m "name";
    assert c.nonEmptyString m "title";
    assert c.nonEmptyString m "createdAt";
    assert c.optionalString m "description";
    m;
}
