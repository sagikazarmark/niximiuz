{
  mkPlayground,
  images,
  writeText,
}:
mkPlayground {
  source = ./.;
  manifest = {
    name = "etcd-io";
    title = "Etcd Playground";
    playground.machines = [ { name = images.main; } ];
  };
  static."instructions.txt" = writeText "instructions" "Start etcd";
  rootFiles.note = writeText "note" "keep me";
}
