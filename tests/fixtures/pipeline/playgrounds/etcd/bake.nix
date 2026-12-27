{
  lib,
  imageName,
  prefix,
  ...
}:
{
  targets.main = lib.targetName prefix imageName;
}
