# Render every top-level Markdown page. Only index.md gets its
# frontmatter from the manifest; subpages carry their own.
{
  core,
  content,
  pkgs,
}:
let
  common = import ./common.nix { inherit core content pkgs; };

  subpageNames =
    dir:
    let
      entries = builtins.readDir dir;
    in
    builtins.filter (
      name: name != "index.md" && entries.${name} == "regular" && pkgs.lib.hasSuffix ".md" name
    ) (builtins.attrNames entries);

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

      inherit (common.templatePages "page" resolved args) render;
      sourceBody = if source != null then render "index.md" else body;
      sourcePages =
        if source != null then
          pkgs.lib.genAttrs (subpageNames source) render
        else if pages == null then
          { }
        else
          pages;
      sourceStatic = if source != null && static == null then staticFrom source else static;
      sourceRootFiles = if rootFiles == null then { } else rootFiles;
    in
    common.withContent "vendor" args resolved (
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
