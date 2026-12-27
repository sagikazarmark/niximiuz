{
  mkPlayground,
  lib,
  images,
  writeText,
}:
mkPlayground {
  source = ./.;
  manifest = {
    name = "etcd-io";
    title = "Etcd Playground";
    description = lib.nameOf "tutorial" "lb";
    playground.machines = [ { name = images.main; } ];
  };
  static."instructions.txt" = writeText "instructions" "Start etcd";
  rootFiles.note = writeText "note" "keep me";
}
