{
  description = "The redwood node: serves redwoodsociety.org and runs Postgres";

  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.11";
    disko = {
      url = "github:nix-community/disko/latest";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    sops-nix = {
      url = "github:Mic92/sops-nix";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    quark = {
      url = "github:autobutler-org/quark/nix-release";
      inputs.nixpkgs.follows = "nixpkgs";
    };
    site = {
      url = "github:jamz-rws/redwoodsociety.org";
      flake = false;
    };
  };

  outputs =
    {
      self,
      nixpkgs,
      disko,
      sops-nix,
      quark,
      site,
    }:
    let
      system = "x86_64-linux";
      pkgs = nixpkgs.legacyPackages.${system};
      sitePackage = pkgs.callPackage ./pkgs/site.nix { src = site; };
      quarkPackage = quark.packages.${system}.default;
    in
    {
      nixosConfigurations.redwood = nixpkgs.lib.nixosSystem {
        specialArgs = {
          site = sitePackage;
          quark = quarkPackage;
        };
        modules = [
          disko.nixosModules.disko
          sops-nix.nixosModules.sops
          ./hosts/redwood
        ];
      };

      packages.${system}.site = sitePackage;

      checks.${system} = {
        node = import ./tests/node.nix {
          inherit pkgs;
          site = sitePackage;
          quark = quarkPackage;
        };
        lint =
          pkgs.runCommand "lint"
            {
              nativeBuildInputs = [
                pkgs.nixfmt
                pkgs.statix
                pkgs.deadnix
              ];
            }
            "cd ${self} && nixfmt --check $(find . -name '*.nix') && statix check . && deadnix --fail . && touch $out";
      };

      formatter.${system} = pkgs.nixfmt-tree;
    };
}
