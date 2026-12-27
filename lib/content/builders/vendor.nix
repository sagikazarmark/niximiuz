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

  build = common.mkBuilder {
    kind = "vendor";
    templateKind = "page";
    coreBuilder = core.mkVendor;
    builderArgs =
      context@{
        source,
        pages,
        args,
        ...
      }:
      common.defaultBuilderArgs context
      // {
        pages = pkgs.lib.genAttrs (subpageNames source) pages.render;
        contentFiles = args.contentFiles or null;
      };
  };
in
{
  mkVendor =
    args@{
      manifest,
      pages ? null,
      static ? null,
      source ? null,
      ...
    }:
    build (
      args
      // {
        manifest = manifest // autoStyle manifest source;
        # Vendor slugs always live outside the page frontmatter.
        useNameFile = true;
        pages = if pages == null then { } else pages;
        static = if source != null && static == null then (core.discoverAssets source).static else static;
      }
    );
}
