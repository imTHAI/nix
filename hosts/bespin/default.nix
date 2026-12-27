{ lib, vars, ... }: {
  # Headless Mac mini M1 (the former kamino), racked as a server. Deliberately
  # not a copy of hosts/kamino: that host's launchd agents (DEVONthink relay,
  # torrentwatcher, listcrush backup...) must only ever run on one machine.
  imports = [
    ../../system/common.nix
    ../../system/darwin.nix
  ];

  nixpkgs.hostPlatform = "aarch64-darwin";
  # VLAN Servers, DHCP reservation on the UDM-SE (address in nix-private).
  networking.hostName = "bespin";
  # Bonjour/Finder name. Set explicitly because macOS gives every Mac mini of
  # the same Apple ID the same default, which would clash with kamino's.
  networking.computerName = "bespin";

  determinateNix.enable = true;

  system.primaryUser = vars.user.name;

  users.users.${vars.user.name} = {
    name = vars.user.name;
    home = "/Users/${vars.user.name}";
    # kamino's public key.
    openssh.authorizedKeys.keys = [
      # Being replaced by the key below; drop once kamino logs in with it.
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOqJ/NVlMqd+b4mlwQgWJiYP8XyAs5lvuuo6QpFMnC8b"
      "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFsK1AGoL7+f6GjpRFEJE+OIdU1W6o+ZR1GXk+XybnSK pbear@kamino"
    ];
  };

  # No screen or keyboard in the rack: SSH is the only way in.
  services.openssh.enable = true;

  # macOS defaults to sleeping after 1 min of inactivity on this machine.
  power.sleep.computer = "never";
  # Only useful with FileVault off and automatic login on (both set by hand, see
  # SETUP_NEW_MAC.md): DEVONthink is a GUI app, so its web server needs an open
  # session, not just a booted machine.
  power.restartAfterPowerFailure = true;

  # system/darwin.nix sets "zap", and no cask is declared here: the first
  # activation would uninstall every app left over from kamino and delete its
  # data. Remove this override once the old apps are confirmed disposable.
  homebrew.onActivation.cleanup = lib.mkForce "none";

  # Sync server for kamino's copy of the databases, and the MCP endpoint OpenBot
  # talks to. The cask self-updates, so brew only handles the first install.
  homebrew.casks = [ "devonthink" ];

  # Same rationale as on kamino: Determinate's GC never drops old generations,
  # which stay GC roots, and this machine only has a 256 GB disk.
  launchd.daemons.nixGenerationsGc = {
    serviceConfig = {
      ProgramArguments = [ "/nix/var/nix/profiles/default/bin/nix-collect-garbage" "--delete-older-than" "30d" ];
      StartCalendarInterval = [{ Weekday = 0; Hour = 2; Minute = 0; }];
      StandardOutPath = "/tmp/nix-generations-gc.log";
      StandardErrorPath = "/tmp/nix-generations-gc-error.log";
    };
  };
}
