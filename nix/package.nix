{ lib, stdenvNoCC, makeWrapper, bash, coreutils, findutils, gnugrep, gnused, gawk
, python3, quickshell, jq, procps, util-linux, git, grim, wl-clipboard, wireplumber
}:
let
  runtime = [
    bash coreutils findutils gnugrep gnused gawk python3 quickshell jq procps
    util-linux git grim wl-clipboard wireplumber
  ];
in stdenvNoCC.mkDerivation {
  pname = "kuwai";
  version = lib.removeSuffix "\n" (builtins.readFile ../VERSION);
  src = lib.cleanSource ../.;
  nativeBuildInputs = [ makeWrapper ];
  buildInputs = runtime;
  dontBuild = true;
  installPhase = ''
    runHook preInstall
    root="$out/share/kuwai"
    mkdir -p "$root" "$out/bin"
    cp -R shell shell-auth shell-saver hypr bin lib contracts themes VERSION "$root/"
    patchShebangs "$root/bin" "$root/lib"
    makeWrapper "$root/bin/kuwai" "$out/bin/kuwai" \
      --set KUWAI_ROOT "$root" \
      --prefix PATH : "${lib.makeBinPath runtime}:$root/bin" \
      --run 'if [ "$1" = suite ]; then shift; if [ "$*" = status ]; then set -- status --json; fi; exec "$KUWAI_ROOT/bin/kuwai-suite" "$@"; fi' \
      --run 'if [ "$1" = doctor ] && [ "$2" = --json ]; then shift; exec "$KUWAI_ROOT/bin/kuwai-doctor" "$@"; fi'
    for command in kuwai-shell kuwai-suite kuwai-doctor kuwai-stack-health; do
      makeWrapper "$root/bin/$command" "$out/bin/$command" \
        --set KUWAI_ROOT "$root" \
        --prefix PATH : "${lib.makeBinPath runtime}:$root/bin"
    done
    runHook postInstall
  '';
  meta = {
    mainProgram = "kuwai";
    platforms = lib.platforms.linux;
  };
}
