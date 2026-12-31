{ pkgs, vars, inputs, ... }: {
  imports = [
    ../../system/common.nix
    ../../system/darwin.nix
    ./littlesnitch.nix
  ];

  nixpkgs.hostPlatform = "aarch64-darwin";
  networking.hostName = "kamino";

  # Build workarounds for the current unstable pin. useGlobalPkgs makes them
  # visible to home-manager (packages.nix, claude.nix).
  nixpkgs.overlays = [
    (final: prev: {
      # Two dependencies of mcp-nixos fail a single test each. Overridden in a
      # python set scoped to mcp-nixos so nothing else gets rebuilt. Drop each
      # entry once nixpkgs disables or fixes the test.
      mcp-nixos = prev.mcp-nixos.override {
        python3Packages = prev.python3Packages.overrideScope (pyfinal: pyprev: {
          # Connects to a bound but non-listening port and expects a refusal;
          # macOS drops the SYN instead, so the connection times out.
          anthropic = pyprev.anthropic.overridePythonAttrs (old: {
            disabledTests = (old.disabledTests or [ ]) ++ [
              "test_aiohttp_refused_connection_is_not_a_timeout"
            ];
          });
          # Exact dict comparison that predates the "issuer" field present in
          # the stored client data (issuer = None).
          fastmcp = pyprev.fastmcp.overridePythonAttrs (old: {
            disabledTests = (old.disabledTests or [ ]) ++ [
              "test_storage_data_structure"
            ];
          });
        });
      };

      # clang 23 (new darwin default) turns gfxstream's IOSurfaceRef* typo into
      # a hard error: IOSurfaceRef is already a pointer type. Breaks colima via
      # krunkit -> libkrun-efi -> rutabaga_gfx. Same fix as NixOS/nixpkgs#607718;
      # --replace-fail makes the build fail once that PR lands, drop this then.
      gfxstream = prev.gfxstream.overrideAttrs (old: {
        postPatch = (old.postPatch or "") + ''
          substituteInPlace host/gl/glestranslator/EGL/MacNative.m \
            --replace-fail 'IOSurfaceRef* surface = (IOSurfaceRef*)iosurface;' 'IOSurfaceRef surface = (IOSurfaceRef)iosurface;'
        '';
      });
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
    # xcodebuild refuses to run while the active developer dir is the Command Line
    # Tools (the default on a fresh Mac, and after `xcode-select --install`). Only
    # switches away from the CLT, so a beta Xcode picked by hand is left alone.
    if [ -d /Applications/Xcode.app ] && [ "$(/usr/bin/xcode-select -p)" = /Library/Developer/CommandLineTools ]; then
      /usr/bin/xcode-select -s /Applications/Xcode.app/Contents/Developer
      /usr/bin/xcodebuild -license accept 2>/dev/null || true
      /usr/bin/xcodebuild -runFirstLaunch 2>/dev/null || true
    fi
    # Real wake for the 04:30 backups (listcrush-backup, dt-backup). Without it launchd
    # starts them during a maintenance wake, which can end mid-dump (2026-12-31). macOS
    # keeps a single repeating wake: any other nightly job has to share this one.
    /usr/bin/pmset repeat wake MTWRFSU 04:28:00 || echo "pmset: nightly wake not scheduled" >&2
  '';

  environment.systemPackages = with pkgs; [
    # Build keka via callPackage instead of referencing the flake's packages output:
    # the packages output uses its own pkgs instance whose allowUnfree doesn't
    # propagate from the host config, causing "Refusing to evaluate" at rebuild.
    # callPackage uses the system pkgs (allowUnfree = true from common.nix).
    (pkgs.callPackage "${inputs.nix-packages}/pkgs/keka/package.nix" {})
    (pkgs.callPackage "${inputs.nix-packages}/pkgs/hipixel/package.nix" {})
    iina
    # Host for the "Claude in Chrome" extension, which lets Claude Code drive a real browser
    # tab (hover states, popovers, DOM) instead of reasoning from static screenshots.
    google-chrome
    nerd-fonts.hack
    docker
    colima
  ];

  # No login agent for colima: its VM pins ~2 GB of the 8 GB RAM for days and
  # pushed kamino into heavy swap. Docker is only needed by listcrush-backup,
  # which starts and stops colima itself; run `colima start` by hand otherwise.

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

  # Must stay declared: cleanup = "zap" untaps anything missing from the Brewfile.
  homebrew.taps = [ "crmne/tap" ];

  homebrew.casks = [
    "flutter"
    "alfred"
    "adguard"
    "filebot"
    "megasync"
    "calibre"
    "deepl"
    # Pinned to the 6.x line: the license does not cover 7.x (paid upgrade).
    # The unversioned cask moved to 7.0, and the weekly greedy upgrade would
    # follow it. 6.5 is the first release compatible with macOS 27.
    # The two casks conflict, and brew bundle installs before it cleans up:
    # uninstall the other one by hand before switching.
    "little-snitch@6"
    "visual-studio-code"
    # Not nixpkgs: AdGuard stops filtering it, see home/kamino/firefox.nix. The cask needs
    # brew >= 6.0.13 (`command_wrapper` stanza). Do not just drop this line: cleanup = "zap"
    # then runs the cask's zap stanza, which can trash the Firefox profile. Uninstall it by
    # hand with `brew uninstall --cask firefox` first.
    "firefox"
    "discord"
    "bitwarden"
    # nixpkgs telegram-desktop builds from source on aarch64-darwin (no Hydra
    # cache) and takes hours — the cask ships the official prebuilt app.
    "telegram"
    # RDP client for hoth, not packaged in nixpkgs. hoth's FreeRDP pin exists for
    # this client (see hosts/hoth/rdp.nix).
    "windows-app"
    # nixpkgs' anydesk is Linux-only. Its zap stanza trashes ~/.anydesk, and cleanup =
    # "zap" runs it as soon as this line goes away: the addresses and login tokens then
    # only survive in the private-state archive (home/kamino/private-state.nix).
    "anydesk"
    # No nixpkgs package for the macOS desktop app (the nixpkgs claude-desktop
    # flake is Linux-only), and the app self-updates, so the cask only tracks
    # its install location; `brew upgrade` is a no-op until Anthropic ships a new build.
    "claude"
    # Terminal/agent host (hosts the Claude Code sessions). Self-updates
    # (auto_updates) and deploys its engine under ~/.local/share/herdr-core
    # on first launch, so the cask only guarantees Herdr.app gets reinstalled.
    "herdr-app"
    # Unofficial WhatsApp client, from the author's own tap. nixpkgs has it too
    # but lags by days and skips releases; a protocol change on WhatsApp's side
    # can break the client, so fast updates matter more than usual here.
    "crmne/tap/zapfast"
  ];

  # Xcode only ships through the App Store (id 497799835). Needed by the Swift app
  # projects (xcodebuild, signing with the iCloud entitlement); a new Mac came up
  # without it on 2026-12-27. mas needs the App Store signed in; an Xcode already
  # installed from the store is left as is. Selected as developer dir in
  # extraActivation above.
  #
  # Every App Store app must be listed here: cleanup = "zap" also uninstalls the
  # undeclared ones on rebuild (News Explorer vanished that way on 2026-12-31).
  homebrew.masApps = {
    Xcode = 497799835;
    "News Explorer" = 1032670789;
    # Safari extensions
    DeArrow = 6451469297;
    Knockoff = 6788401939;
    Skipwatch = 6826577123;
    SponsorBlock = 1573461917;
  };

  # CLI proxy that filters/compresses command output before it hits the LLM
  # context (~80% token savings on common ops). Wired up via PreToolUse hook
  # in ~/.claude/settings.json (see home/kamino/claude.nix).
  homebrew.brews = [
    "rtk"
    "mole" # CLI uninstall/clean (tw93/mole) — laisse ~/Library/LaunchAgents Nix-managés intacts
  ];
}
