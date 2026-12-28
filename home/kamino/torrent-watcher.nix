{ config, pkgs, ... }:
let
  # Same packaging as mount-smb.nix: flake8 checks the script at build time, and
  # watchdog comes from nixpkgs instead of being downloaded by uv at run time.
  torrentWatcher = pkgs.writers.writePython3Bin "torrent-watcher"
    {
      libraries = [ pkgs.python3Packages.watchdog ];
      flakeIgnore = [ "E501" ];
    }
    (builtins.readFile ./torrent_watcher.py);
in
{
  launchd.agents.torrentwatcher = {
    enable = true;
    config = {
      ProgramArguments = [ "${torrentWatcher}/bin/torrent-watcher" ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/com.user.torrentwatcher.out.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/com.user.torrentwatcher.err.log";
    };
  };
}
