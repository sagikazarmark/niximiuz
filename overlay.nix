# Overlay adding labctl (iximiuz/labctl), the CLI that pushes built content
# to the platform. The content lib itself needs no extra tools: templates
# render during evaluation.
final: _prev: {
  labctl = final.callPackage ./packages/labctl.nix { };
}
