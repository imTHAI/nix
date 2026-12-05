{ pkgs, vars, inputs, ... }: {
  imports = [
    ../../system/common.nix
    ../../system/darwin.nix
    ./littlesnitch.nix
  ];

  nixpkgs.hostPlatform = "aarch64-darwin";
  networking.hostName = "kamino";

  # nixpkgs bumped python3Packages.mcp to 2.x (NixOS/nixpkgs#575004) while
  # fastmcp-slim is still marked broken against mcp >= 2, which takes
  # mcp-nixos down with it. Rebuild mcp-nixos against the mcp_1 compat
  # package, scoped to its own python set so nothing else is affected.
  # Drop once fastmcp-slim evaluates again on unstable. useGlobalPkgs makes
  # this visible to home-manager (packages.nix, claude.nix).
  nixpkgs.overlays = [
    (final: prev: {
      mcp-nixos = prev.mcp-nixos.override {
        python3Packages = prev.python3Packages.overrideScope (pyfinal: pyprev: {
          mcp = pyprev.mcp_1;
        });
      };
    })
  ];

  # Hands Nix installation/config management to Determinate Nixd instead of
  # nix-darwin (sets nix.enable = false internally). GC becomes disk-space-
  # threshold-based (5-20% free, 30GB floor) rather than the fixed weekly
  # schedule previously set via nix.gc below; nix.optimise.automatic (store
  # dedup, pure disk-space optimization, no functional impact) has no
  # equivalent here and is simply dropped.
  determinateNix.enable = true;

  system.primaryUser = vars.user.name;

  # System-scope macOS settings (firewall, sharing, power, login window...).
  # Captured via `nix run github:sushydev/nix-plist-manager#current -- <file> --scope system`
  # and re-run the same way after a manual System Settings change to update it.
  programs.nix-plist-manager.enable = true;
  programs.nix-plist-manager.options = import ./mac-settings-system.nix;

  users.users.${vars.user.name} = {
    name = vars.user.name;
    home = "/Users/${vars.user.name}";
  };

  system.activationScripts.extraActivation.text = ''
    /usr/bin/pgrep oahd >/dev/null 2>&1 || softwareupdate --install-rosetta --agree-to-license 2>/dev/null || true
    defaults write com.apple.finder WarnOnEmptyTrash -bool false
    # Whitelist unsigned/non-notarized apps so Gatekeeper doesn't block them on first launch.
    # spctl --add is idempotent and safe to run on already-approved apps.
    spctl --add "/Applications/Nix Apps/cmux.app" 2>/dev/null || true
  '';

  environment.systemPackages = with pkgs; [
    # Build keka via callPackage instead of referencing the flake's packages output:
    # the packages output uses its own pkgs instance whose allowUnfree doesn't
    # propagate from the host config, causing "Refusing to evaluate" at rebuild.
    # callPackage uses the system pkgs (allowUnfree = true from common.nix).
    (pkgs.callPackage "${inputs.nix-packages}/pkgs/keka/package.nix" {})
    (pkgs.callPackage "${inputs.nix-packages}/pkgs/hipixel/package.nix" {})
    (pkgs.callPackage "${inputs.nix-packages}/pkgs/cmux/package.nix" {})
    iina
    # Host for the "Claude in Chrome" extension, which lets Claude Code drive a real browser
    # tab (hover states, popovers, DOM) instead of reasoning from static screenshots.
    google-chrome
    nerd-fonts.hack
    docker
    colima
  ];

  launchd.user.agents.colima = {
    serviceConfig = {
      ProgramArguments = [ "/bin/sh" "-c" "/run/current-system/sw/bin/colima start" ];
      RunAtLoad = true;
      KeepAlive = false;
      StandardOutPath = "/tmp/colima-launch.log";
      StandardErrorPath = "/tmp/colima-launch-error.log";
    };
  };

  # Casks (alfred, etc.) ne sont mis à jour par nixrb que si autoUpdate=true
  # (désactivé, voir system/darwin.nix) — sans quoi ils restent figés sur le
  # cache brew local. Cet agent fait le travail une fois par semaine plutôt
  # qu'à chaque rebuild.
  #
  # Étapes séparées par ";" (pas "&&") : certains casks (ex. little-snitch,
  # extension système) utilisent un installeur pkg privilégié qui exige un
  # sudo interactif. Sans TTY (agent launchd), ce sudo échoue proprement et
  # immédiatement — pas de hang — mais un "&&" aurait annulé le cleanup final
  # à cause de ce seul échec. Chaque étape tourne donc indépendamment.
  #
  # Bitwarden is excluded from the greedy upgrade: brew replaces a cask by
  # deleting the .app and moving the new one in, which unregisters the bundled
  # Safari extension (safari.appex). Safari then drops the extension and its
  # local state, forcing a fresh login. The cask is auto_updates=true, so the
  # app's own updater keeps it current in place without that side effect.
  # The explicit cask list must not be empty: a bare `brew upgrade --cask
  # --greedy` would upgrade everything, Bitwarden included.
  launchd.user.agents.brewWeeklyUpgrade = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/sh" "-c"
        ''
          /opt/homebrew/bin/brew update
          casks=$(/opt/homebrew/bin/brew outdated --cask --greedy --quiet | grep -vxF bitwarden)
          [ -n "$casks" ] && /opt/homebrew/bin/brew upgrade --cask --greedy $casks
          /opt/homebrew/bin/brew cleanup --prune=all
        ''
      ];
      StartCalendarInterval = [{ Weekday = 6; Hour = 0; Minute = 0; }];
      StandardOutPath = "/tmp/brew-weekly-upgrade.log";
      StandardErrorPath = "/tmp/brew-weekly-upgrade-error.log";
    };
  };

  # determinateNix gère le GC (seuil d'espace disque) mais pas l'optimise du
  # store (dédup par hardlinks, pur gain de place, aucun impact fonctionnel) —
  # nix.optimise.automatic n'a pas d'équivalent côté Determinate (cf commentaire
  # sur determinateNix.enable plus haut). LaunchDaemon (root) requis : le store
  # /nix/store appartient à root, un LaunchAgent utilisateur n'a pas les droits.
  launchd.daemons.nixStoreOptimise = {
    serviceConfig = {
      ProgramArguments = [ "/nix/var/nix/profiles/default/bin/nix" "store" "optimise" ];
      StartCalendarInterval = [{ Weekday = 0; Hour = 3; Minute = 0; }];
      StandardOutPath = "/tmp/nix-store-optimise.log";
      StandardErrorPath = "/tmp/nix-store-optimise-error.log";
    };
  };

  # Determinate's threshold-based GC only collects unreferenced store paths:
  # every old system/home-manager generation stays a GC root, so the store grows
  # with each nixrb (44 system generations / 22 GB observed on 2026-10-31 with
  # the disk at 97%). Pruning generations older than 30d restores what the old
  # nix.gc.options did. Runs as root because only root can delete generations of
  # the system profile; root's nix-collect-garbage also walks per-user profiles.
  # Scheduled 1h before nixStoreOptimise so the dedup pass sees the pruned store.
  launchd.daemons.nixGenerationsGc = {
    serviceConfig = {
      ProgramArguments = [ "/nix/var/nix/profiles/default/bin/nix-collect-garbage" "--delete-older-than" "30d" ];
      StartCalendarInterval = [{ Weekday = 0; Hour = 2; Minute = 0; }];
      StandardOutPath = "/tmp/nix-generations-gc.log";
      StandardErrorPath = "/tmp/nix-generations-gc-error.log";
    };
  };

  # Watch le dossier de scans du vault Obsidian : tout PDF déposé là (scan iPhone
  # via Continuity Camera, scanner, etc.) reçoit une couche de texte OCR invisible
  # avant classement manuel. --skip-text rend le script idempotent : WatchPaths
  # se redéclenche sur sa propre écriture de sortie (mv du .tmp), mais un PDF déjà
  # OCRisé n'a plus de page image à traiter, donc le second passage est un no-op
  # rapide plutôt qu'une boucle de retraitement.
  # Sortie dans un .tmp puis mv : ocrmypdf refuse input == output.
  launchd.user.agents.ocrScans = {
    serviceConfig = {
      ProgramArguments = [
        "/bin/sh" "-c"
        ''
        for f in "$HOME/Library/Mobile Documents/iCloud~md~obsidian/Documents/Second Brain/0 Inbox/Scans"/*.pdf; do
          [ -e "$f" ] || continue
          tmp="$f.ocr.tmp"
          if /run/current-system/sw/bin/ocrmypdf --skip-text --quiet "$f" "$tmp"; then
            mv "$tmp" "$f"
          else
            rm -f "$tmp"
          fi
        done
        ''
      ];
      WatchPaths = [ "/Users/pbear/Library/Mobile Documents/iCloud~md~obsidian/Documents/Second Brain/0 Inbox/Scans" ];
      StandardOutPath = "/tmp/ocr-scans.log";
      StandardErrorPath = "/tmp/ocr-scans-error.log";
    };
  };

  homebrew.casks = [
    "flutter"
    "alfred"
    "adguard"
    "microsoft-edge"
    "filebot"
    "keybase"
    "megasync"
    "calibre"
    "deepl"
    "little-snitch"
    "visual-studio-code"
    # Retiré temporairement : le cask firefox utilise `command_wrapper`,
    # une stanza introduite dans brew 6.0.13. nix-homebrew pin brew-src
    # sur le tag 6.0.12, donc `brew bundle` plante dessus (voir historique
    # homebrew-cask : migration du 20 juillet, taguée en release le 27).
    # À réintégrer quand nix-homebrew bump son pin, ou si on override
    # brew-src localement. L'app installée n'est pas affectée (pas de
    # cleanup=zap ici), juste plus gérée par le bundle en attendant.
    # "firefox"
    "discord"
    "bitwarden"
    # nixpkgs telegram-desktop builds from source on aarch64-darwin (no Hydra
    # cache) and takes hours — the cask ships the official prebuilt app.
    "telegram"
    # nixpkgs' rustdesk sets badPlatforms = lib.platforms.darwin (GTK/Linux-only
    # build, no macOS support at all) — the cask is the only route on kamino.
    "rustdesk"
    # No nixpkgs package for the macOS desktop app (the nixpkgs claude-desktop
    # flake is Linux-only), and the app self-updates, so the cask only tracks
    # its install location; `brew upgrade` is a no-op until Anthropic ships a new build.
    "claude"
    # Terminal/agent host (hosts the Claude Code sessions). Self-updates
    # (auto_updates) and deploys its engine under ~/.local/share/herdr-core
    # on first launch, so the cask only guarantees Herdr.app gets reinstalled.
    "herdr-app"
  ];

  # CLI proxy that filters/compresses command output before it hits the LLM
  # context (~80% token savings on common ops). Wired up via PreToolUse hook
  # in ~/.claude/settings.json (see home/kamino/claude.nix).
  homebrew.brews = [
    "rtk"
    "mole" # CLI uninstall/clean (tw93/mole) — laisse ~/Library/LaunchAgents Nix-managés intacts
  ];
}
