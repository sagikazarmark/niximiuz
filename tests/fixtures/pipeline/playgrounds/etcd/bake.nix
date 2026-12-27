{
  lib,
  imageName,
  prefix ? (import ./vars.nix).prefix,
  ...
}:
{
  targets.main = lib.targetName prefix imageName;
  passthru.vars = { inherit prefix; };
}
