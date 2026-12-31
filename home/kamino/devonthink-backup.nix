{ config, lib, pkgs, ... }:
let
  # Encrypted restic repository on coruscant. Encryption happens on kamino, so a
  # compromised Unraid only ever sees ciphertext; the password never leaves kamino
  # (sops-nix decrypts it with kamino's age key). It is also stored in Vaultwarden:
  # losing it makes every snapshot unreadable, and kamino's disk is not a backup.
  repository = "sftp:coruscant:/mnt/user/backups/restic-devonthink";
  passwordFile = "${config.home.homeDirectory}/.config/restic/devonthink-password";

  # Thin wrapper so the AppleScript and an interactive shell hit the same repo with
  # the same credentials: `dt-restic snapshots`, `dt-restic check`, `dt-restic restore …`.
  # sftp.command pins Apple's /usr/bin/ssh: ~/.ssh/config uses `UseKeychain`, which
  # nixpkgs' openssh rejects as a bad option, and restic otherwise runs whichever
  # `ssh` comes first in PATH (seen failing that way on 2026-12-17).
  dtRestic = pkgs.writeShellApplication {
    name = "dt-restic";
    runtimeInputs = [ pkgs.restic ];
    text = ''
      export RESTIC_REPOSITORY="${repository}"
      export RESTIC_PASSWORD_FILE="${passwordFile}"
      exec restic -o sftp.command="/usr/bin/ssh coruscant -s sftp" "$@"
    '';
  };

  # The Scripts menu (the scroll icon in DT's menu bar) only lists the Menu/
  # subfolder; files at the top of com.devon-technologies.think never show up.
  scriptsDir = "${config.home.homeDirectory}/Library/Application Scripts/com.devon-technologies.think/Menu";

  # Same Discord channel as listcrush-backup. A failed alert exits non-zero and
  # ends up in the job's log.
  alert = pkgs.writeShellApplication {
    name = "dt-backup-alert";
    runtimeInputs = with pkgs; [ curl jq ];
    text = ''
      jq -n --arg d "$1

      Détail : ~/Library/Logs/dt-backup.log" \
        '{embeds: [{title: "❌ Sauvegarde DEVONthink en échec", description: $d[0:4000], color: 15158332}]}' |
        curl -fsS -m 20 --retry 3 -H "Content-Type: application/json" -d @- \
          "$(cat "${config.sops.secrets."discord_webhook_url".path}")" >/dev/null
    '';
  };
in
{
  sops.secrets."restic_devonthink_password" = {
    sopsFile = ../../secrets/kamino/restic.yaml;
    key = "devonthink_password";
    path = passwordFile;
  };

  home.packages = [ dtRestic ];

  # Runs on kamino only, although bespin holds the same databases: they are synced,
  # so this copy already includes what OpenBot writes there, and bespin's disk is not
  # encrypted, which makes it a poor place for the repository password.
  launchd.agents.dt-backup = {
    enable = true;
    config = {
      ProgramArguments = [
        "/usr/bin/osascript"
        "${./devonthink/scheduled-backup.applescript}"
        "${dtRestic}/bin/dt-restic"
        "${alert}/bin/dt-backup-alert"
        "845E9060-1705-445C-9E0B-84529F5EF51D" "RAG"
        "B4BDB683-ED67-44A7-B140-1F3BCC573A66" "Personnel"
        "397DCE16-2207-486F-B33B-B3FA9D070F45" "Global Inbox"
      ];
      # Sunday 04:30, alongside listcrush-backup: both rely on the only repeating wake
      # macOS allows (04:28, hosts/kamino/default.nix). Weekly is enough on top of Time
      # Machine, which already covers the databases. launchd catches up on wake if
      # the Mac was asleep, but not if it was powered off.
      StartCalendarInterval = [{ Weekday = 0; Hour = 4; Minute = 30; }];
      StandardOutPath = "${config.home.homeDirectory}/Library/Logs/dt-backup.log";
      StandardErrorPath = "${config.home.homeDirectory}/Library/Logs/dt-backup.log";
    };
  };

  # DEVONthink's Scripts menu lists compiled .scpt files from its Application
  # Scripts folder. A .scpt is binary and undiffable, so the plain-text source is
  # what lives in the repo and the compiled file is regenerated on each activation.
  # osacompile needs the app's scripting dictionary: without DEVONthink (installed by
  # hand after the first build of a fresh Mac) it fails and aborts the activation.
  home.activation.devonthinkBackupScript = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -d /Applications/DEVONthink.app ]; then
      run mkdir -p "${scriptsDir}"
      run /usr/bin/osacompile -o "${scriptsDir}/Backup database.scpt" ${./devonthink/backup-database.applescript}
    else
      echo "DEVONthink not installed, skipping its backup script (rebuild once it is)" >&2
    fi
  '';
}
