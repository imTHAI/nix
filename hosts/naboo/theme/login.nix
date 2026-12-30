{ pkgs, lib, config, inputs, ambiance, ... }:
let
  inherit (config.stylix) cursor fonts icons;
  shellTheme = pkgs.callPackage ./shell.nix {
    inherit inputs ambiance;
    inherit (config.lib.stylix) colors;
  };
in {
  # The login screen only reads the stylesheet built into gnome-shell. GLib can swap
  # built-in resources for files at run time, which themes it without recompiling
  # gnome-shell. Files missing from the overlay still come from the original.
  environment.sessionVariables.G_RESOURCE_OVERLAYS = "/org/gnome/shell/theme=${shellTheme}";

  environment.systemPackages = [ cursor.package icons.package ];
  programs.dconf.profiles.gdm.databases = lib.mkBefore [{
    settings = {
      # No NixOS logo: the mascot sits there.
      "org/gnome/login-screen".logo = "";
      "org/gnome/desktop/interface" = {
        cursor-theme = cursor.name;
        cursor-size = lib.gvariant.mkInt32 cursor.size;
        icon-theme = icons.${ambiance.polarity};
        font-name = "${fonts.sansSerif.name} ${toString fonts.sizes.applications}";
      };
    };
  }];
}
