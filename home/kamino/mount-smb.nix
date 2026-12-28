{ config, inputs, pkgs, ... }:
let
  # The server address lives in the private repo so this one can stay public.
  sshHosts = (import "${inputs.nix-private}/hosts.nix").ssh;

  # Stdlib only, so writePython3Bin rather than a uv shebang: nothing to resolve
  # at run time, and flake8 checks the script at build time.
  mountSmb = pkgs.writers.writePython3Bin "mount-smb" { flakeIgnore = [ "E501" ]; }
    (builtins.replaceStrings [ "@HOST@" ] [ sshHosts.coruscant.host ]
      (builtins.readFile ./mount_smb.py));
in
{
  # Also on PATH, to remount by hand without waiting for the next run.
  home.packages = [ mountSmb ];

  # The credentials file it reads is written by smbCredentials in claude.nix.
  launchd.agents.mount-smb = {
    enable = true;
    config = {
      ProgramArguments = [ "${mountSmb}/bin/mount-smb" ];
      # At login, then every 30 minutes. A run that starts before the network is
      # up fails, and the next one catches up.
      RunAtLoad = true;
      StartInterval = 1800;
      StandardOutPath = "${config.home.homeDirectory}/mount_smb.log";
      StandardErrorPath = "${config.home.homeDirectory}/mount_smb.log";
    };
  };
}
