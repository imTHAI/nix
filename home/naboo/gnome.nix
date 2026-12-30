{ pkgs, lib, config, inputs, ambiance, ... }:
let
  inherit (config.lib.stylix) colors;
  c = colors.withHashtag;
  shellTheme = pkgs.callPackage ../../hosts/naboo/theme/shell.nix { inherit inputs colors ambiance; };
in {
  # stylix.autoEnable is off (hosts/naboo/theme), so each target is opt-in.
  stylix.targets = {
    gnome.enable         = true;
    gtk.enable           = true;
    font-packages.enable = true;
    fontconfig.enable    = true;
  };

  # Same stylesheet as the login screen, in place of Stylix's plain one.
  xdg.dataFile."themes/Stylix/gnome-shell/gnome-shell.css".source =
    lib.mkForce "${shellTheme}/gnome-shell-light.css";

  programs.gnome-shell = {
    enable = true;
    # Replaces org/gnome/shell/enabled-extensions on every activation. user-themes is
    # listed although Stylix enables it, or each rebuild would drop the shell theme
    # until the next login.
    extensions = map (package: { inherit package; }) (with pkgs.gnomeExtensions; [
      user-themes
      # dash2dock-lite would add the zoom, but has no GNOME 51 release yet.
      dash-to-dock
      compiz-windows-effect
      runcat
      rounded-window-corners-reborn
    ]);
  };

  dconf.settings = {
    "org/gnome/desktop/wm/preferences".button-layout = ":close";

    "org/gnome/shell".favorite-apps = [
      "firefox.desktop"
      "org.gnome.Nautilus.desktop"
      "org.gnome.Console.desktop"
      "org.gnome.TextEditor.desktop"
      "org.gnome.Calendar.desktop"
      "org.gnome.Settings.desktop"
    ];

    "org/gnome/shell/extensions/dash-to-dock" = {
      dock-position = "BOTTOM";
      extend-height = false;
      # Always visible, except when a window needs the space.
      dock-fixed = false;
      intellihide = true;
      dash-max-icon-size = 52;
      running-indicator-style = "DOTS";
      custom-theme-running-dots-color = c.base0D;
      custom-theme-customize-running-dots = true;
      custom-background-color = true;
      background-color = c.base01;
      transparency-mode = "FIXED";
      background-opacity = 0.92;
      show-trash = false;
      show-mounts = false;
      click-action = "minimize-or-previews";
      # Land on the desktop at login, not in the overview.
      disable-overview-on-startup = true;
    };

    "org/gnome/shell/extensions/runcat".displaying-items = "character-only";
  };

  # A single round button, in the accent colour. windowcontrols is libadwaita,
  # titlebutton is GTK 3 (adw-gtk3).
  stylix.targets.gtk.extraCss = ''
    windowcontrols > button.close > image,
    button.titlebutton.close {
      background-color: ${c.base0D};
      color: ${c.base00};
      border-radius: 999px;
    }
    windowcontrols > button.close:hover > image,
    button.titlebutton.close:hover { background-color: ${c.base08}; }
  '';
}
