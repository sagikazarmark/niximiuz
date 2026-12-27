{ mkTutorial, manifestArgs }:
mkTutorial {
  source = ../../../content/tutorials/lb;
  manifest = import ../../../content/tutorials/lb/manifest.nix manifestArgs;
}
