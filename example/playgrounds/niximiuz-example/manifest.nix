{
  images,
  ...
}:
{
  title = "Niximiuz Example";
  description = "A minimal playground showcasing niximiuz features";

  name = "niximiuz-example-2c20ac05";
  # Anyone can find and start the live playground.
  public = true;

  # The playground to build on, needed to create it on the platform.
  base = "flexbox";

  categories = [ "linux" ];

  playground = {
    networks = [
      {
        name = "local";
        subnet = "172.16.0.0/24";
      }
    ];
    machines = [
      {
        name = "ubuntu";
        users = [
          { name = "root"; }
          {
            name = "laborant";
            default = true;
          }
        ];
        drives = [
          {
            source = images.default.passthru.imageRef;
            mount = "/";
          }
        ];
        network.interfaces = [
          { network = "local"; }
        ];
        resources = {
          cpuCount = 2;
          ramSize = "2GiB";
        };
      }
    ];
    tabs = [
      {
        id = "terminal";
        kind = "terminal";
        name = "ubuntu";
        machine = "ubuntu";
      }
    ];
    initTasks = { };
    initConditions = { };
  };
}
