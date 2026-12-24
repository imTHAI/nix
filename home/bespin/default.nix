{ pkgs, vars, ... }: {
  imports = [
    ../common/git.nix
    ../common/ssh.nix
    ../common/zsh.nix
    ../common/starship.nix
    ../common/direnv.nix
  ];

  home.stateVersion = "25.05";
  programs.home-manager.enable = true;
  # Same upstream eval warning as on kamino (nixpkgs#485682).
  manual.html.enable     = false;
  manual.manpages.enable = false;
  manual.json.enable     = false;

  home.username      = vars.user.name;
  home.homeDirectory = "/Users/${vars.user.name}";

  home.packages = import ../common/packages.nix { inherit pkgs; };

  programs.zsh = {
    # macOS path_helper puts the system dirs first in login shells.
    profileExtra = ''
      typeset -U path
      path=(/etc/profiles/per-user/$USER/bin /run/current-system/sw/bin /opt/homebrew/bin /opt/homebrew/sbin $path)
    '';
    shellAliases = {
      nixup   = "_nixupdate bespin darwin-rebuild";
      nixrb   = "_nixrebuild bespin darwin-rebuild";
      # nix flake archive prefetches inputs as the user: the sudo'd rebuild would
      # otherwise fetch git+ssh inputs (nix-private) as root, whose ssh has no key.
      nixpull = "cd ~/.config/nix && git pull && nix flake archive && sudo darwin-rebuild switch --flake ~/.config/nix#bespin";
    };
  };
}
