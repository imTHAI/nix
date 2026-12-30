{ pkgs, config, ... }:
let
  # The whole look follows this one line: purin, matcha, ramune, yoru or sakura.
  ambiance = import ./ambiances/purin.nix;

  # catppuccin-cursors is only used for its shapes and accents: latte draws dark
  # outlines for light desktops, mocha the opposite.
  flavour = if ambiance.polarity == "dark" then "mocha" else "latte";
  papirus = pkgs.papirus-icon-theme.override { color = ambiance.folders; };
in {
  imports = [ ./boot.nix ./login.nix ];
  _module.args = { inherit ambiance; };
  home-manager.extraSpecialArgs = { inherit ambiance; };

  stylix = {
    enable = true;
    # Opt-in targets only: autoEnable also themes apps configured by hand, such as
    # starship. The home-manager side has its own list in home/naboo/gnome.nix.
    autoEnable = false;
    targets = {
      font-packages.enable = true;
      fontconfig.enable    = true;
      gtk.enable           = true;
      limine.enable        = true;
      # boot.nix has its own wallpaper for the menu; Limine picks at random among several.
      limine.image.enable  = false;
    };
    inherit (ambiance) polarity;
    base16Scheme = ambiance.palette;
    image = pkgs.callPackage ./wallpaper.nix { inherit ambiance; };

    # The gnome target overlays gnome-shell to restyle GDM, which would make this
    # laptop compile gnome-shell instead of fetching it. login.nix does it otherwise.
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
