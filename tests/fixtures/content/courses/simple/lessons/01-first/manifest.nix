# Node manifests receive the course manifest args plus `nodeName`.
{ nodeName, channel, ... }:
{
  name = nodeName;
  title = "First";
  description = "first lesson on __CHANNEL__ (${channel})";
}
