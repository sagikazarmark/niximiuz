{ lib }:
{
  # Keep the order used by the flake's entries output.
  names = [
    "playground"
    "tutorial"
    "challenge"
    "training"
    "course"
    "vendor"
  ];

  builderName =
    kind: "mk${lib.toUpper (builtins.substring 0 1 kind)}${builtins.substring 1 (-1) kind}";
}
