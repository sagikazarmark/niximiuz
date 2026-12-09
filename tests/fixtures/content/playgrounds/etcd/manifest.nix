{ ... }:
{
  name = "etcd-io";
  title = "Etcd Playground";
  public = true;
  playground = {
    machines = [
      {
        name = "etcd";
        drives = [ { source = "oci://ghcr.io/example/etcd:0123abcd"; } ];
      }
    ];
  };
}
