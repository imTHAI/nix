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
in
{
  sops.secrets."restic_devonthink_password" = {
    sopsFile = ../../secrets/kamino/restic.yaml;
    key = "devonthink_password";
    path = passwordFile;
  };

  home.packages = [ dtRestic ];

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
