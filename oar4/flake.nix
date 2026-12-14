{
  description = "OAR - from master";
  inputs = {
    nixpkgs.url = "github:NixOS/nixpkgs/nixos-26.05";
    #nxc.url = "git+https://gricad-gitlab.univ-grenoble-alpes.fr/kairns/nxc/nixos-compose.git";
    nxc.url = "git+https://gricad-gitlab.univ-grenoble-alpes.fr/kairns/nxc/nixos-compose.git?ref=26.05";
    # nxc = {
    #   type = "gitlab";
    #   host = "gricad-gitlab.univ-grenoble-alpes.fr";
    #   owner = "kairns/nxc";
    #   repo = "nixos-compose";
    #   ref = "26.05"; # Optionnel (par défaut : branche principale)
    #   inputs.nixpkgs.follows = "nixpkgs";
    # };
    #nxc.url = "gitlab:kairns%2Fnxc%2Fnixos-compose?host=gricad-gitlab.univ-grenoble-alpes.fr";
    nxc.inputs.nixpkgs.follows = "nixpkgs";
    kapack.url = "git+https://gricad-gitlab.univ-grenoble-alpes.fr/kairns/kapack.git";
    # kapack.url = "git+https://gricad-gitlab.univ-grenoble-alpes.fr/kairns/kapack.git?rev=88ff70130ab34fbd9db956a7733e493308746e2a";
    kapack.inputs.nixpkgs.follows = "nixpkgs";
  };

  outputs =
    {
      nixpkgs,
      nxc,
      kapack,
      ...
    }:
    let
      pkgs = nixpkgs.legacyPackages.${system};
      system = "x86_64-linux";
    in
    {
      packages.${system} = nxc.lib.compose {
        inherit nixpkgs system;
        composition = ./composition.nix;
        setup = ./setup.toml;
        #extraConfigurations = builtins.attrValues kapack.nixosModules;
        overlays = [ kapack.overlays.default ];
      };

      #devShell.${system} = nxc.devShells.${system}.nxcShell;
      devShell.${system} = pkgs.mkShell {
        packages = with pkgs; [
          nushell
          just
          qemu_kvm
          vde2
          tmux
          nxc.defaultPackage.${system}
        ];
        #shellHook = '' '';
      };
    };
}
