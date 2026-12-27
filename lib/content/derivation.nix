# The contract between content builders, explicit packages and flake outputs.
{ lib }:
{
  withMetadata =
    kind: args: resolved: drv:
    drv
    // {
      contentKind = kind;
      contentBaseName = args.manifest.name or args.name;
      contentName = resolved.name;
      contentTitle = resolved.title or resolved.name;
      contentSource = args.source or null;
    };

  # Check the shape without forcing the rendered pages or publication files.
  check =
    {
      kind,
      builder,
      file,
    }:
    drv:
    if
      !lib.isDerivation drv
      || (drv.contentKind or null) != kind
      || !(drv ? contentBaseName && drv ? contentName && drv ? contentTitle && drv ? contentSource)
      || (kind == "playground" && !(drv ? manifest))
    then
      throw "${toString file}: expected a ${kind} derivation from ${builder}"
    else
      drv;

  # Generated files take precedence. Without them, preserve all file specs
  # supported by core, including paths, lists and derivations.
  mergeRootFiles =
    context: base: extra:
    if extra == null || extra == { } then
      base
    else if base == null then
      extra
    else if
      lib.isAttrs base && !lib.isDerivation base && lib.isAttrs extra && !lib.isDerivation extra
    then
      base // extra
    else
      throw "${context}: generated rootFiles can only be merged with attrset rootFiles";
}
