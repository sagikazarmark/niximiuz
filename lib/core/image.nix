# OCI image ref tooling: content-addressed tags. A short SHA-256 of a bake
# target's build-relevant fields becomes its tag, so a ref changes exactly
# when the image's content does. `tagTarget` stamps both the hashed tag and
# a `passthru.imageRef` on the target so manifests can consume the ref
# directly off the target attrset.
#
# `tagTarget` writes to `target.passthru.imageRef`. `passthru` is a documented
# extension point on nix-docker-bake targets (v0.2.0+); the library serializer
# strips it from the final bake JSON. See the upstream README for details.
let
  # ---------- content-addressed tagging ----------

  hashContextValue =
    value:
    if builtins.isAttrs value then
      hashTarget value
    else if builtins.isPath value then
      toString value
    else if builtins.isString value then
      value
    else
      throw "hashContextValue: unsupported type (got ${builtins.typeOf value})";

  # Compute a stable content hash for a target attrset. Lowercase hex
  # SHA-256. Excludes `tags` and `passthru` (both would create self-reference
  # cycles with content-addressed tagging).
  hashTarget =
    target:
    let
      normalized = {
        context = if builtins.isPath target.context then toString target.context else target.context;
        dockerfile = target.dockerfile or "Dockerfile";
        target = target.target or null;
        args = target.args or { };
        contexts = builtins.mapAttrs (_: hashContextValue) (target.contexts or { });
        platforms = target.platforms or [ ];
      };
    in
    builtins.hashString "sha256" (builtins.toJSON normalized);

  shortHash = target: builtins.substring 0 12 (hashTarget target);

  # Attach a content-addressed tag and a matching `passthru.imageRef` to a
  # target. Purely content-addressed: this helper does NOT emit a moving tag
  # or any environment-specific string. Projects that want to combine this with
  # a moving-tag strategy wrap this helper in their scope config.
  #
  # Usage:
  #   tagTarget { repository = "ghcr.io/..."; path = "playgrounds/foo"; target = base; }
  #
  # Produces a target with:
  #   - `tags` extended with `${repository}/${path}:${hash}`
  #   - `passthru.imageRef` set to `oci://${repository}/${path}:${hash}`
  tagTarget =
    {
      repository,
      path,
      target,
    }:
    let
      h = shortHash target;
      ref = "oci://${repository}/${path}:${h}";
    in
    target
    // {
      tags = (target.tags or [ ]) ++ [ "${repository}/${path}:${h}" ];
      passthru = (target.passthru or { }) // {
        imageRef = ref;
      };
    };

  # Produce a content-addressed `oci://` ref for a target without mutating
  # the target. Useful when composing refs outside a `tagTarget` call.
  mkRef =
    {
      repository,
      path,
      target,
    }:
    "oci://${repository}/${path}:${shortHash target}";
in
{
  inherit
    hashTarget
    shortHash
    tagTarget
    mkRef
    ;
}
