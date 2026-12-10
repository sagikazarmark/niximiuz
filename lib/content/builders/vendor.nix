# Vendor content builder. Vendor pages are multi-page Markdown directories:
# every top-level .md file is copied as a page, and __static__/ is copied as
# the vendor static directory. Pages are copied as written, not rendered
# as templates.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };

  markdownFilesFrom =
    dir:
    let
      entries = builtins.readDir dir;
      names = builtins.filter (
        name: entries.${name} == "regular" && builtins.match ".*\\.md" name != null
      ) (builtins.attrNames entries);
    in
    builtins.listToAttrs (
      map (name: {
        inherit name;
        value = dir + "/${name}";
      }) names
    );

  autoStyle =
    manifest: source:
    if manifest ? style || source == null || !(builtins.pathExists (source + "/style.css")) then
      { }
    else
      { style = builtins.readFile (source + "/style.css"); };

  staticFrom = dir: if builtins.pathExists (dir + "/static") then dir + "/static" else null;
in
{
  mkVendor =
    args@{
      name,
      env,
      manifest,
      body ? "",
      pages ? null,
      static ? null,
      rootFiles ? null,
      # Collector/orchestrating-mode args.
      source ? null,
      postResolve ? (_env: resolved: resolved),
      ...
    }:
    let
      restArgs = builtins.removeAttrs args (
        common.builderOnlyArgs
        ++ [
          "manifest"
          "body"
          "pages"
          "static"
          "rootFiles"
        ]
      );

      resolved = common.resolve {
        kind = "vendor";
        inherit name env postResolve;
        manifest = manifest // autoStyle manifest source;
      };

      sourceBody = if source != null then builtins.readFile (source + "/index.md") else body;
      sourcePages =
        if source != null then
          builtins.removeAttrs (markdownFilesFrom source) [ "index.md" ]
        else if pages == null then
          { }
        else
          pages;
      sourceStatic = if source != null && static == null then staticFrom source else static;
      sourceRootFiles = if rootFiles == null then { } else rootFiles;
    in
    common.withContent resolved source (
      core.mkVendor (
        restArgs
        // {
          inherit name;
          body = sourceBody;
          manifest = builtins.removeAttrs resolved [ "name" ];
          pages = sourcePages;
          static = sourceStatic;
          rootFiles =
            sourceRootFiles
            // common.contentNameFile resolved.name
            // common.accessControlFile "vendor" env manifest;
        }
      )
    );
}
