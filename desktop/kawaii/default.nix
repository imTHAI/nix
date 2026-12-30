# GNOME look shared by naboo and hoth, system side: Stylix and the login screen. The host
# passes `ambiance`, one of ./ambiances, to both NixOS and home-manager modules; home.nix
# is the matching home-manager side.
{ pkgs, config, ambiance, ... }:
let
  # catppuccin-cursors is only used for its shapes and accents: latte draws dark
  # outlines for light desktops, mocha the opposite.
  flavour = if ambiance.polarity == "dark" then "mocha" else "latte";
  papirus = pkgs.papirus-icon-theme.override { color = ambiance.folders; };
in {
  imports = [ ./login.nix ];

  stylix = {
    enable = true;
    # Opt-in targets only: autoEnable also themes apps configured by hand, such as
    # starship. The home-manager side has its own list in home.nix.
    autoEnable = false;
    targets = {
      font-packages.enable = true;
      fontconfig.enable    = true;
      gtk.enable           = true;
    };
    inherit (ambiance) polarity;
    base16Scheme = ambiance.palette;
    image = pkgs.callPackage ./wallpaper.nix { inherit ambiance; };

    # The gnome target overlays gnome-shell to restyle GDM, which would make each host
    # compile gnome-shell instead of fetching it. login.nix does it otherwise.
    overlays.enable = false;

    cursor = {
      package = pkgs.catppuccin-cursors."${flavour}${ambiance.cursor}";
      name    = "catppuccin-${flavour}-${pkgs.lib.toLower ambiance.cursor}-cursors";
      size    = 32;
    };

    icons = {
      enable  = true;
      package = papirus;
      light   = "Papirus-Light";
      dark    = "Papirus-Dark";
    };

    fonts = {
      sansSerif = { package = pkgs.nunito; name = "Nunito"; };
      serif     = config.stylix.fonts.sansSerif;
      # Nerd Font glyphs are required by the starship prompt.
      monospace = { package = pkgs.nerd-fonts.jetbrains-mono; name = "JetBrainsMono Nerd Font"; };
      emoji     = { package = pkgs.noto-fonts-color-emoji; name = "Noto Color Emoji"; };
      sizes = { applications = 11; desktop = 11; };
    };
  };
}
