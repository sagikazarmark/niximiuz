# The niximiuz command line, for content repositories whose flake comes
# from mkFlake: `niximiuz --help`. Commands are declared in argc comments
# (https://github.com/sigoden/argc), one file per command in commands/:
# a group's in commands/<group>.sh (`<group>() { :; }`), its commands'
# in commands/<group>/<command>.sh (`<group>::<command>`). What they
# share is in lib/, the global description and options in main.sh. argc
# reads a single file: the build concatenates main.sh, lib/*.sh,
# commands/*.sh and commands/*/*.sh, in that order (help lists commands
# in it), then turns the result into a standalone script,
# so argc is not needed at runtime. It brings the tools it runs (labctl,
# jq, yq), also to the scripts it runs (solvers, tests): nix and git are
# expected on the host.
{
  pkgs,
  labctl,
  version ? "dev",
}:
pkgs.stdenvNoCC.mkDerivation {
  pname = "niximiuz";
  inherit version;
  src = pkgs.lib.fileset.toSource {
    root = ./.;
    fileset = pkgs.lib.fileset.fileFilter (file: file.hasExt "sh") ./.;
  };

  nativeBuildInputs = [
    pkgs.argc
    pkgs.makeWrapper
    pkgs.shellcheck
  ];

  buildPhase = ''
    runHook preBuild
    shopt -s nullglob
    for part in main.sh lib/*.sh commands/*.sh commands/*/*.sh; do
      # A blank line between parts, so no comment block runs into the
      # next part's.
      cat "$part"
      echo
    done > niximiuz.sh
    echo 'eval "$(argc --argc-eval "$0" "$@")"' >> niximiuz.sh

    # The fingerprints to compare are this system's.
    substituteInPlace niximiuz.sh \
      --replace-fail @version@ ${version} \
      --replace-fail @system@ ${pkgs.stdenv.hostPlatform.system}
    argc --argc-build niximiuz.sh niximiuz
    runHook postBuild
  '';

  doCheck = true;
  checkPhase = ''
    runHook preCheck
    shellcheck niximiuz.sh
    runHook postCheck
  '';

  installPhase = ''
    runHook preInstall
    install -Dm755 niximiuz $out/bin/niximiuz
    wrapProgram $out/bin/niximiuz --prefix PATH : ${
      pkgs.lib.makeBinPath [
        labctl
        pkgs.jq
        pkgs.yq-go
      ]
    }
    runHook postInstall
  '';

  meta.mainProgram = "niximiuz";
}
