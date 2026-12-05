{ config, pkgs, ... }:
let
  # Thunderbolt SSD, always plugged in. The internal 256 GB disk kept filling
  # up with Xcode/SwiftPM/Cargo build output (~50 GB across ~/Projects and the
  # Zeron worktrees), so all of it lives there instead.
  volume = "/Volumes/TB_500Go";
  # The .noindex suffix keeps Spotlight out of millions of build files, same
  # trick Xcode uses for its own Index.noindex / ModuleCache.noindex.
  dest = "${volume}/DevCache.noindex";

  offload = pkgs.writers.writePython3Bin "devcache-offload" { flakeIgnore = [ "E501" ]; }
    (builtins.replaceStrings
      [ "@VOLUME@" "@DEST@" "@GIT@" ]
      [ volume dest "${pkgs.git}/bin/git" ]
      (builtins.readFile ./devcache-offload.py));
in
{
  home.packages = [ offload ];

  # Builds started from the Xcode GUI (and xcodebuild without
  # -derivedDataPath). Projects that pass `-derivedDataPath build` are not
  # affected by this key; devcache-offload symlinks those instead.
  # If the SSD is unplugged, builds fail instead of silently refilling the
  # internal disk (/Volumes is root-owned, so Xcode can't create the path).
  targets.darwin.defaults."com.apple.dt.Xcode".IDECustomDerivedDataLocation = "${dest}/DerivedData";

  # Hourly: worktrees appear all the time and each one starts with a fresh
  # multi-GB build. The script skips anything built in the last 30 min, so a
  # dir created by a new build is picked up one or two runs later.
  launchd.agents.devcache-offload = {
    enable = true;
    config = {
      ProgramArguments = [ "${offload}/bin/devcache-offload" ];
      StartInterval = 3600;
      ProcessType = "Background";
      LowPriorityIO = true;
      Nice = 10;
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/devcache-offload.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/devcache-offload.log";
    };
  };
}
