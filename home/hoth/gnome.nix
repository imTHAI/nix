{ pkgs, lib, config, ... }:
let
  inherit (lib.hm.gvariant) mkTuple mkUint32;
  # Written on first start by the RDP service (hosts/hoth/rdp.nix).
  tls = "${config.xdg.dataHome}/gnome-remote-desktop";
in {
  imports = [ ../../desktop/kawaii/home.nix ];

  # Plasma's GTK sync left a regular ~/.gtkrc-2.0 behind, and its .before-hm backup may
  # already exist, which fails the whole activation. Both come from the old theme.
  gtk.gtk2.force = true;

  # Added to the shared list, only for the screen sharing indicator below.
  programs.gnome-shell.extensions = [ { package = pkgs.gnomeExtensions.just-perfection; } ];

  dconf.settings = {
    "org/gnome/desktop/input-sources".sources = [ (mkTuple [ "xkb" "us+mac" ]) ];

    # Remote-only VM: locking adds a password prompt and suspending cuts the connection.
    "org/gnome/desktop/screensaver".lock-enabled = false;
    "org/gnome/desktop/session".idle-delay = mkUint32 0;
    "org/gnome/settings-daemon/plugins/power".sleep-inactive-ac-type = "nothing";

    "org/gnome/desktop/remote-desktop/rdp" = {
      tls-cert = "${tls}/tls.crt";
      tls-key  = "${tls}/tls.key";
    };
    "org/gnome/desktop/remote-desktop/rdp/headless" = {
      enable = true;
      # Fail rather than move to another port, which the firewall would block silently.
      negotiate-port = false;
    };

    "org/gnome/shell/extensions/just-perfection" = {
      # The orange pill is lit for the whole RDP connection, and a click on it drops the
      # client. GNOME Shell has no setting for it.
      screen-sharing-indicator = false;
      # The default (1) forces the overview at login, against dash-to-dock's
      # disable-overview-on-startup.
      startup-status = 0;
      # No donation notification.
      support-notifier-type = 0;
    };
  };
}
