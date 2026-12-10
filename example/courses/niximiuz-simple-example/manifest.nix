# No name: the course is published as its directory name.
{ ... }:
{
  title = "Niximiuz Simple Example";
  description = "A small course with lessons directly under the course.";
  # The platform needs at least one before anyone but the owner can open
  # a course.
  categories = [ "linux" ];
  # Modules and lessons inherit it: the platform's lesson pages fail to
  # load without one.
  createdAt = "2026-12-09";
}
