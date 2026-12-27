# A matching module supplies targets. Only the entry that owns its bake.nix
# ships the build file: another kind may use the same directory name.
pipeline: _final: prev:
let
  inherit (prev) name entryPath;
  args = {
    images = pipeline.scope.modules.${name}.targets or { };
    bakeScope = pipeline.scope;
  };
  modulePath = pipeline.modules.${name} or null;
  ownsModule = modulePath != null && toString modulePath == toString (entryPath + "/bake.nix");
in
args
// {
  manifestArgs = prev.manifestArgs // args;
  rootFiles =
    prev.rootFiles
    // (
      if ownsModule then
        {
          "docker-bake.json" = pipeline.files.${name};
        }
      else
        { }
    );
}
