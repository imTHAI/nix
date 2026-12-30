{
  description = "Mon flake personnel — nix-darwin + nixos";

  inputs = {
    nixpkgs.url      = "github:NixOS/nixpkgs/nixpkgs-unstable";
    nix-darwin.url   = "github:nix-darwin/nix-darwin/master";
    nix-darwin.inputs.nixpkgs.follows = "nixpkgs";
    # mac-app-util disabled — its SBCL/Common Lisp build chain fails on this
    # machine with "failed to allocate ... at 0x300100000" (nix store rebuilt
    # from scratch after the Determinate Nix migration hit this every time).
    # Confirmed still-open upstream bug: github.com/hraban/mac-app-util/issues/42.
    # mac-app-util.url = "github:hraban/mac-app-util";
    nix-homebrew.url = "github:zhaofengli/nix-homebrew";
    home-manager.url = "github:nix-community/home-manager/master";
    home-manager.inputs.nixpkgs.follows = "nixpkgs";
    sops-nix.url     = "github:Mic92/sops-nix";
    sops-nix.inputs.nixpkgs.follows = "nixpkgs";
    nur.url          = "github:nix-community/NUR";
    nur.inputs.nixpkgs.follows = "nixpkgs";
    nix-packages.url = "github:imTHAI/nix-packages";
    nix-packages.inputs.nixpkgs.follows = "nixpkgs";
    determinate.url  = "https://flakehub.com/f/DeterminateSystems/determinate/3";
    determinate.inputs.nixpkgs.follows = "nixpkgs";
    nix-plist-manager.url = "github:sushydev/nix-plist-manager";
    nix-plist-manager.inputs.nixpkgs.follows = "nixpkgs";
    # hoth desktop theming: one base16 palette pushed to GTK, GNOME Shell,
    # cursor, icons and fonts.
    stylix.url = "github:nix-community/stylix";
    stylix.inputs.nixpkgs.follows = "nixpkgs";
    # Declarative KDE Plasma config (panels, kwin, theme) for hoth's home.
    plasma-manager.url = "github:nix-community/plasma-manager";
    plasma-manager.inputs.nixpkgs.follows = "nixpkgs";
    plasma-manager.inputs.home-manager.follows = "home-manager";
    # Private repo holding network-sensitive data (IPs, SSH hosts) so this
    # repo can stay public. flake = false → plain file tree, no flake.nix needed.
    # git+ssh (not github:) so Nix fetches with the SSH key, no API token.
    nix-private = {
      url   = "git+ssh://git@github.com/imTHAI/nix-private";
      flake = false;
    };
  };

  outputs = inputs@{ nix-darwin, nixpkgs, home-manager, sops-nix, determinate, nix-plist-manager, stylix, plasma-manager, ... }:
    let
      vars        = import ./vars.nix;
      specialArgs = { inherit inputs vars; };
    in
    {
      templates.python = {
        path        = ./templates/python;
        description = "Python + uv + ruff + pyright";
      };

      darwinConfigurations."kamino" = nix-darwin.lib.darwinSystem {
        specialArgs = specialArgs;
        modules = [
          ./hosts/kamino
          determinate.darwinModules.default
          nix-plist-manager.darwinModules.default
          home-manager.darwinModules.home-manager
          {
            home-manager = {
              useGlobalPkgs        = true;
              useUserPackages      = true;
              backupFileExtension  = "before-hm";
              extraSpecialArgs     = specialArgs;
              sharedModules        = [ sops-nix.homeManagerModules.sops nix-plist-manager.homeManagerModules.default ];
              users.${vars.user.name} = import ./home/kamino;
            };
          }
        ];
      };

      # Former kamino hardware, headless. No sops module: no secret is encrypted
      # for this host yet.
      darwinConfigurations."bespin" = nix-darwin.lib.darwinSystem {
        specialArgs = specialArgs;
        modules = [
          ./hosts/bespin
          determinate.darwinModules.default
          home-manager.darwinModules.home-manager
          {
            home-manager = {
              useGlobalPkgs        = true;
              useUserPackages      = true;
              backupFileExtension  = "before-hm";
              extraSpecialArgs     = specialArgs;
              users.${vars.user.name} = import ./home/bespin;
            };
          }
        ];
      };

      nixosConfigurations."jakku" = nixpkgs.lib.nixosSystem {
        specialArgs = specialArgs;
        modules = [
          ./hosts/jakku
          home-manager.nixosModules.home-manager
          sops-nix.nixosModules.sops
          {
            home-manager = {
              useGlobalPkgs        = true;
              useUserPackages      = true;
              backupFileExtension  = "before-hm";
              extraSpecialArgs     = specialArgs;
              users.${vars.user.name} = import ./home/jakku;
            };
          }
        ];
      };

      nixosConfigurations."hoth" = nixpkgs.lib.nixosSystem {
        specialArgs = specialArgs;
        modules = [
          ./hosts/hoth
          stylix.nixosModules.stylix
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs        = true;
              useUserPackages      = true;
              backupFileExtension  = "before-hm";
              extraSpecialArgs     = specialArgs;
              sharedModules        = [ plasma-manager.homeModules.plasma-manager ];
              users.${vars.user.name} = import ./home/hoth;
            };
          }
        ];
      };

      # Physical laptop. No sops module and nothing from nix-private, on purpose:
      # see hosts/naboo.
      nixosConfigurations."naboo" = nixpkgs.lib.nixosSystem {
        specialArgs = specialArgs;
        modules = [
          ./hosts/naboo
          stylix.nixosModules.stylix
          home-manager.nixosModules.home-manager
          {
            home-manager = {
              useGlobalPkgs        = true;
              useUserPackages      = true;
              backupFileExtension  = "before-hm";
              extraSpecialArgs     = specialArgs;
              users.${vars.user.name} = import ./home/naboo;
            };
          }
        ];
      };
    };
}
