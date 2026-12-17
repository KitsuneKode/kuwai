{
  description = "kuwai desktop for Hyprland";

  inputs.nixpkgs.url = "github:NixOS/nixpkgs/nixos-unstable";

  outputs = { self, nixpkgs }:
    let
      eachLinux = nixpkgs.lib.genAttrs [ "x86_64-linux" "aarch64-linux" ];
    in {
      packages = eachLinux (system:
        let
          pkgs = nixpkgs.legacyPackages.${system};
          kuwai = pkgs.callPackage ./nix/package.nix { };
        in {
          inherit kuwai;
          default = kuwai;
        });

      checks = eachLinux (system: {
        inherit (self.packages.${system}) kuwai;
      });

      homeManagerModules = {
        kuwai = import ./nix/hm-module.nix;
        default = self.homeManagerModules.kuwai;
      };

      devShells = eachLinux (system:
        let pkgs = nixpkgs.legacyPackages.${system};
        in {
          default = pkgs.mkShell {
            packages = [
              self.packages.${system}.kuwai
              pkgs.bun pkgs.lua pkgs.shellcheck pkgs.typescript
              (pkgs.python3.withPackages (ps: [ ps.pytest ps.jsonschema ]))
            ];
          };
        });
    };
}
