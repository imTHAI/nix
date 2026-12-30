{ pkgs, vars, ... }:
let
  # Without a certificate RDP stays off. One long-lived self-signed pair, kept across
  # restarts, so that clients do not see a new fingerprint each time.
  ensureCert = pkgs.writeShellScript "grd-ensure-cert" ''
    dir="$HOME/.local/share/gnome-remote-desktop"
    [ -s "$dir/tls.crt" ] && [ -s "$dir/tls.key" ] && exit 0
    ${pkgs.coreutils}/bin/mkdir -p "$dir"
    umask 077
    ${pkgs.openssl}/bin/openssl req -x509 -newkey rsa:3072 -nodes -days 3650 \
      -subj "/CN=hoth" -keyout "$dir/tls.key" -out "$dir/tls.crt"
  '';
in {
  # RDP straight into a GNOME session that has no screen of its own: the client brings a
  # virtual one, sized and scaled like its window. Remote Login, the other mode, asks for
  # a second password on the GDM screen at every connection.
  #
  # The credentials are set once by hand, as the user, and live in ~/.local/share:
  #   grdctl --headless rdp set-credentials
  #   systemctl --user restart gnome-remote-desktop-headless
  # Only once this configuration has booted: grdctl crashes as long as the
  # gnome-remote-desktop account is missing. The restart is needed because the daemon
  # reads the file at startup only.
  services.gnome.gnome-remote-desktop.enable = true;

  # Opens the session at boot, no password asked. A full unit rather than an instance of
  # GDM's template, which requires gdm.service: NixOS masks that one and runs GDM as
  # display-manager.service. The name has to stay: GDM's polkit rule only lets
  # gnome-headless-session@<user> open a session, for that same user.
  systemd.services."gnome-headless-session@${vars.user.name}" = {
    description = "Headless GNOME session of ${vars.user.name}";
    wantedBy = [ "graphical.target" ];
    requires = [ "display-manager.service" ];
    after    = [ "display-manager.service" ];
    serviceConfig = {
      ExecStart   = "${pkgs.gdm}/libexec/gdm-new-session ${vars.user.name} --headless";
      # Also checked by the polkit rule.
      Group       = "gdm";
      DynamicUser = true;
      Restart     = "on-failure";
      RestartSec  = 5;
    };
  };

  systemd.user.services.gnome-remote-desktop-headless = {
    wantedBy = [ "gnome-session.target" ];
    # The login screen runs a GNOME session too, under its own user.
    unitConfig.ConditionUser = vars.user.name;
    serviceConfig.ExecStartPre = "${ensureCert}";
  };

  networking.firewall.allowedTCPPorts = [ 3389 ];

  # FreeRDP 3.32.x server regression: Windows App (macOS) stalls at "Securing
  # connection" after NLA (HYBRID_EX path), see FreeRDP/FreeRDP#13583. Pin only
  # gnome-remote-desktop's FreeRDP to 3.31.1; drop once nixpkgs ships a fix.
  nixpkgs.overlays = [
    (final: prev: {
      gnome-remote-desktop = prev.gnome-remote-desktop.override {
        freerdp = prev.freerdp.overrideAttrs (old: {
          version = "3.31.1";
          src = prev.fetchFromGitHub {
            owner = "FreeRDP";
            repo = "FreeRDP";
            tag = "3.31.1";
            hash = "sha256-6/YMQLcgOogoXu3Lhwl+g3+Ov59t4x7oOFlVLCa8+RU=";
          };
        });
      };
    })
  ];
}
