{ pkgs, ... }: {
  programs.git = {
    enable = true;
    lfs.enable = true;
    ignores = [ "**/.claude/settings.local.json" ];
    settings = {
      user = {
        name  = "imTHAI";
        email = "36070606+imTHAI@users.noreply.github.com";
        signingkey = "~/.ssh/id_ed25519.pub";
      };
      gpg.format = "ssh";
      commit.gpgsign = true;
      tag.gpgsign = true;
      push.autoSetupRemote = true;  # plus jamais "no upstream branch"
      # No credential helper was ever configured, so HTTPS remotes (git.leet.la
      # projects) had nowhere to cache a PAT: an interactive TTY can still type
      # one when prompted, but a non-interactive process (agent tool calls,
      # scripts) gets "could not read Username" and fails outright. After one
      # manual push per machine (see SETUP_NEW_MAC.md in nix-private), the PAT sits in the
      # login keychain, no secret stored in this repo.
      #
      # Darwin uses Apple's helper by absolute path, not the one bundled with
      # nixpkgs' git: that one is ad-hoc signed, so the keychain pins "Always
      # Allow" to its cdhash and asks again after every git rebuild. Apple's
      # is trusted by identifier, which survives updates. The empty first entry
      # clears the "osxkeychain" set by nixpkgs' system-wide gitconfig, which
      # would otherwise run first.
      credential.helper =
        if pkgs.stdenv.hostPlatform.isDarwin then [
          ""
          "/Library/Developer/CommandLineTools/usr/libexec/git-core/git-credential-osxkeychain"
        ] else "osxkeychain";
    };
  };
}
