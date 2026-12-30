{ config, lib, vars, ... }: {
  imports = [
    ../common/git.nix
    ../common/ssh.nix
    ../common/zsh.nix
    ../common/starship.nix
    ../common/direnv.nix
    ./shell.nix
    ./apps.nix
    ./firefox.nix
    ./claude.nix
    ./herdr.nix
    ./calibre.nix
    ./devonthink.nix
    ./devonthink-backup.nix
    ./listcrush-backup.nix
    ./torrent-watcher.nix
    ./mount-smb.nix
    ./devcache.nix
    ./canary.nix
    ./homeassistant.nix
    ./resend.nix
    ./unifi.nix
    ./vuescan.nix
    ./windows-app.nix
    ./private-state.nix
    ./macos-settings.nix
  ];

  home.stateVersion = "25.05";
  programs.home-manager.enable = true;
  # Avoids the upstream "options.json references store path without a proper
  # context" eval warning (nixpkgs#485682) — the manual's option-doc build
  # uses builtins.toFile + unsafeDiscardStringContext internally. Disabling
  # doc generation sidesteps it entirely; we don't consult these docs locally.
  manual.html.enable     = false;
  manual.manpages.enable = false;
  manual.json.enable     = false;

  # Discord webhook used by the autoUpgrade report job (and reusable for any
  # other local notification script) — decrypted at activation, age key already
  # configured in claude.nix.
  # Secrets declared here: discord_webhook_url only.
  # exa_api_key, username, password → claude.nix
  # (declared alongside the activation scripts that consume them)
  sops.secrets."discord_webhook_url" = {
    sopsFile = ../../secrets/kamino/discord.yaml;
    key = "webhook_url"; # actual key name inside discord.yaml
  };

  home.username    = vars.user.name;
  home.homeDirectory = "/Users/${vars.user.name}";

  home.sessionVariables.CLAUDE_SKIP_UPGRADE_WARNING = "1";

  home.activation.createMountPoints = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/homedir-pbear"
    mkdir -p "$HOME/downloads_unraid"
    mkdir -p "$HOME/media"
  '';

  # sops-nix LaunchAgent declares StandardErrorPath/StandardOutPath under
  # ~/Library/Logs/SopsNix/. launchd refuses to bootstrap a service whose log
  # parent dir doesn't exist (Bootstrap failed: 5: Input/output error), so the
  # dir must exist *before* setupLaunchAgents loads the agent.
  home.activation.createSopsNixLogDir =
    lib.hm.dag.entryBetween [ "setupLaunchAgents" ] [ "writeBoundary" ] ''
      mkdir -p "$HOME/Library/Logs/SopsNix"
    '';

  # Upstream restarts its LaunchAgent here (bootout + bootstrap), but the plist is
  # only installed later, by setupLaunchAgents. On a fresh Mac bootstrap therefore
  # fails with error 5, the activation aborts and the plist never gets installed,
  # so rerunning can't recover. Decrypt in the foreground instead: no launchd race,
  # and the steps ordered after sops-nix (smbCredentials, exaApiKey) find their
  # secrets on the very first run. The agent itself still handles logins.
  home.activation.sops-nix = lib.mkForce (lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    PATH="${config.sops.environment.PATH}" ${config.launchd.agents.sops-nix.config.Program} \
      || warnEcho "sops-nix: secrets not decrypted, check ~/.config/sops/age/keys.txt"
  '');

  programs.ssh.settings."*".UseKeychain = "yes";

  # macOS starts ssh-agent empty after each reboot. UseKeychain/AddKeysToAgent
  # only refill it when `ssh` itself runs; git commit signing (gpg.format ssh)
  # goes through ssh-keygen, which reads neither ~/.ssh/config nor the
  # keychain, so the first signed commit after a reboot fails on the
  # passphrase prompt. Load the keychain-stored identities at login instead.
  # /usr/bin/ssh-add on purpose: --apple-load-keychain is an Apple patch, the
  # nixpkgs openssh doesn't have it.
  launchd.agents.ssh-add-keychain = {
    enable = true;
    config = {
      ProgramArguments = [ "/usr/bin/ssh-add" "--apple-load-keychain" ];
      RunAtLoad = true;
      StandardOutPath = "/Users/${vars.user.name}/Library/Logs/ssh-add-keychain.log";
      StandardErrorPath = "/Users/${vars.user.name}/Library/Logs/ssh-add-keychain.log";
    };
  };
}
