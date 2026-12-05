{ pkgs, inputs, ... }:
let
  # SCP bookmarks reuse the private SSH host data (IPs kept out of this repo).
  sshHosts = (import "${inputs.nix-private}/hosts.nix").ssh;
in {

  home.packages = pkgs.callPackage ./packages.nix { } ++ [
    # Upstream flake build (see the herdr input in flake.nix), not pkgs.herdr.
    inputs.herdr.packages.${pkgs.stdenv.hostPlatform.system}.herdr
  ];

  xdg.configFile."mc/ini".source       = ./mc-ini;
  xdg.configFile."mc/panels.ini".source = ./mc-panels.ini;
  xdg.configFile."mc/hotlist".text = ''
    ENTRY "Kindle"             URL "/Volumes/Kindle"
    ENTRY "downloads"          URL "/Users/pbear/downloads"
    ENTRY "media"              URL "/Volumes/media"
    ENTRY "downloads-UNRAID"   URL "/Users/pbear/downloads_unraid"
    ENTRY "dl-unraid via SCP"  URL "sh://${sshHosts.coruscant.user}@${sshHosts.coruscant.host}/mnt/user/downloads"
    ENTRY "iCloudDrive"        URL "/Users/pbear/Library/Mobile Documents/com~apple~CloudDocs/"
    ENTRY "UDM via SCP"        URL "sh://${sshHosts.udm.user}@${sshHosts.udm.host}/root"
  '';

  xdg.configFile."nano/nanorc".text = ''
    include "${pkgs.nano}/share/nano/*.nanorc"
    include "${pkgs.nano}/share/nano/extra/*.nanorc"
  '';

  programs.gh = {
    enable = true;
    settings = {
      version      = 1;
      git_protocol = "https";
      prompt       = "enabled";
      aliases.co   = "pr checkout";
      spinner      = "enabled";
    };
  };

  xdg.configFile."gh-dash/config.yml".source = ./gh-dash-config.yml;

  # No launchd agent for Alfred: its macOS login item already starts it. Having both
  # spawns two instances at login, and the loser shows "Alfred is already running".

  launchd.agents.mount-smb = {
    enable = true;
    config = {
      ProgramArguments = [ "/etc/profiles/per-user/pbear/bin/uv" "run" "/Users/pbear/Applications/bin/mount_smb.py" ];
      # Run immediately at login, then every 30 minutes.
      # launchd starts after network services, so no sleep delay needed.
      RunAtLoad = true;
      StartInterval = 1800;
      StandardOutPath = "/Users/pbear/mount_smb.log";
      StandardErrorPath = "/Users/pbear/mount_smb.log";
    };
  };
}
