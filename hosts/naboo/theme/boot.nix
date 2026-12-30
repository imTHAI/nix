{ pkgs, ambiance, ... }:
let
  p = ambiance.palette;
in {
  stylix.targets.limine = {
    enable = true;
    # The menu has its own wallpaper below; Limine picks at random among several.
    image.enable = false;
  };

  boot = {
    plymouth = {
      enable = true;
      theme = "naboo";
      themePackages = [ (pkgs.callPackage ./splash.nix { inherit ambiance; }) ];
    };

    # Loads the display driver early, so the splash starts at the native resolution.
    initrd.kernelModules = [ "i915" ];

    # This firmware logs harmless ACPI and TPM errors at every boot, printed above the
    # splash at the default level. They remain in `journalctl -b`.
    consoleLogLevel = 0;
    kernelParams = [ "quiet" "udev.log_level=3" "systemd.show_status=false" "vt.global_cursor_default=0" ];

    loader.timeout = 4;
    loader.limine = {
      # Drops the "Loading kernel..." lines between the menu and the splash.
      extraConfig = "terse: yes";
      style = {
        wallpapers = [ (pkgs.callPackage ../../../desktop/kawaii/wallpaper.nix { inherit ambiance; bootMenu = true; }) ];
        interface = {
          branding = "naboo";
          brandingColor = p.base0D;
          helpHidden = true;
          # Also the countdown at the bottom, green by default.
          helpColor = p.base05;
          helpColorBright = p.base0D;
        };
        graphicalTerminal = {
          font.scale = "2x2";
          # Leading ff: fully transparent, the wallpaper shows through.
          background = pkgs.lib.mkForce "ff${p.base00}";
          margin = 0;
          marginGradient = 0;
        };
      };
    };
  };
}
