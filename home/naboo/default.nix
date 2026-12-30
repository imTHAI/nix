{ lib, pkgs, vars, ... }: {
  # No common/ssh.nix (it reads nix-private) nor common/git.nix (it signs commits
  # with a key this machine does not have): naboo only ever pulls.
  imports = [
    ../common/zsh.nix
    ../common/starship.nix
    ../common/direnv.nix
    ../../desktop/kawaii/home.nix
  ];

  home.stateVersion = "27.05";
  programs.home-manager.enable = true;
  programs.git.enable = true;

  home.username      = vars.user.name;
  home.homeDirectory = "/home/${vars.user.name}";

  home.packages = pkgs.callPackage ../common/packages.nix { };

  dconf.settings = {
    "org/gnome/desktop/input-sources".sources = [ (lib.hm.gvariant.mkTuple [ "xkb" "be" ]) ];
    "org/gnome/desktop/peripherals/touchpad".tap-to-click = true;
    "org/gnome/desktop/interface".show-battery-percentage = true;
  };

  programs.zsh.shellAliases = {
    # No `nix flake archive` here, unlike the other hosts: it fetches every input,
    # nix-private included, which this machine cannot access.
    nixpull = "cd ~/.config/nix && git pull && sudo nixos-rebuild switch --flake ~/.config/nix#naboo";
  };
}
