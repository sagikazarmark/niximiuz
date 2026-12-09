{ lib, ... }:
{
  name = "lb-tutorial";
  title = "Load Balancing";
  playground.name = lib.nameOf "playground" "etcd";
}
