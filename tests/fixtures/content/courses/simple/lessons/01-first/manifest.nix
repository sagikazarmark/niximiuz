# Node manifests receive the course manifest args plus `nodeName`.
{ nodeName, env, ... }:
{
  name = nodeName;
  title = "First";
  description = "first lesson on ${env.id}";
}
