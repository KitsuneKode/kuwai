{ lib, stdenvNoCC, makeWrapper, bash, coreutils, findutils, gnugrep, gnused, gawk
, python3, quickshell, jq, procps, util-linux, git, grim, wl-clipboard, wireplumber
, nodejs, bun, hyprland, tesseract, playerctl, brightnessctl, cliphist, libnotify
, ripgrep, fd, slurp, glib, systemd, hyprlock
}:
let
  runtime = [
    (python3.withPackages (ps: [ ps.jsonschema ]))
    bash coreutils findutils gnugrep gnused gawk quickshell jq procps
    nodejs bun hyprland tesseract playerctl brightnessctl cliphist libnotify
    ripgrep fd slurp glib systemd hyprlock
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
    cp -R shell shell-auth shell-saver hypr bin lib greeter systemd contracts themes VERSION "$root/"
    patchShebangs "$root/bin" "$root/lib" "$root/greeter"
    makeWrapper "$root/bin/kuwai" "$out/bin/kuwai" \
      --set KUWAI_ROOT "$root" \
      --prefix PATH : "${lib.makeBinPath runtime}:$root/bin" \
      --run 'if [ "$1" = suite ]; then shift; exec "$KUWAI_ROOT/bin/kuwai-suite" "$@"; fi' \
      --run 'if [ "$1" = doctor ] && [ "$2" = --json ]; then shift; exec "$KUWAI_ROOT/bin/kuwai-doctor" "$@"; fi'
    for command in kuwai-shell kuwai-sleepguard kuwai-suite kuwai-doctor kuwai-stack-health; do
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
