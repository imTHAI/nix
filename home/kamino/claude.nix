{ config, lib, pkgs, ... }:
let
  # Guard for publishing to third-party repos. Denies gh pr/issue create, comment,
  # edit and review unless the target is one of my repos (-R/--repo imTHAI/...) or
  # the command carries CONTRIB_CHECKED=1, which CLAUDE.md only allows after reading
  # the project's templates and AI policy and getting my approval.
  # Added after NixOS/nixpkgs#569703 was closed for ignoring the PR template.
  # Without -R the target repo can't be resolved from the command alone, so own
  # repos fall back to the prefix too; a false positive costs one retry.
  contribGuard = pkgs.writeShellScript "claude-contrib-guard" ''
    cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""')
    printf '%s' "$cmd" | grep -Eq 'gh[[:space:]]+(pr|issue)[[:space:]]+(create|comment|edit|review)' || exit 0
    printf '%s' "$cmd" | grep -q 'CONTRIB_CHECKED=1' && exit 0
    printf '%s' "$cmd" | grep -Eq '(-R|--repo)[[:space:]=]+imTHAI/' && exit 0
    ${pkgs.jq}/bin/jq -n '{hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "Publication sur un repo tiers bloquée. Avant de relancer : 1) lire CONTRIBUTING.md, le modèle de PR/issue (.github/PULL_REQUEST_TEMPLATE.md, .github/ISSUE_TEMPLATE/) et les README de contribution ; 2) utiliser le modèle tel quel, cases cochées uniquement si vraies ; 3) vérifier la politique IA du projet (trailer Assisted-by, disclosure) ; 4) montrer le texte final à l utilisateur et obtenir son accord. Ensuite seulement, relancer la commande préfixée par CONTRIB_CHECKED=1."
    }}'
  '';

  # Denies curl/wget output piped into a shell. A hook instead of deny rules because
  # their globs run on the whole command line: "Bash(*curl*|*sh*)" also matched
  # `curl … | jq …; git show` ("show" contains "sh").
  # The shell must be the command right after a pipe, optionally behind sudo/env,
  # VAR=value or a path. Newlines and backslashes become spaces so that line
  # continuations are covered, since grep matches line by line.
  pipeToShellGuard = pkgs.writeShellScript "claude-pipe-to-shell-guard" ''
    cmd=$(${pkgs.jq}/bin/jq -r '.tool_input.command // ""' | tr '\\\n' '  ')
    printf '%s' "$cmd" | grep -Eq '(curl|wget).*[|]&?[[:space:]]*(([^[:space:]"|;&]*/)?(sudo|env|command|exec|nohup)[[:space:]]+(-[^[:space:]]+[[:space:]]+([^[:space:]|;&-][^[:space:]|;&]*[[:space:]]+)?)*|[A-Za-z_][A-Za-z0-9_]*=[^[:space:]]*[[:space:]]+)*([^[:space:]"|;&]*/)?(ba|z|da|k|fi)?sh([[:space:];&|)<>]|$)' || exit 0
    ${pkgs.jq}/bin/jq -n '{hookSpecificOutput: {
      hookEventName: "PreToolUse",
      permissionDecision: "deny",
      permissionDecisionReason: "Téléchargement exécuté directement par un shell (curl|sh) bloqué par claude-pipe-to-shell-guard. Télécharger le script dans un fichier, le lire, puis demander l accord avant de l exécuter."
    }}'
  '';

  # Static settings.json, copied into place by the claudeSettings activation.
  # Materialized to a Nix store file so the activation script doesn't have to
  # heredoc the JSON inline (single quotes in hook commands broke '<<<' quoting).
  staticJsonFile = pkgs.writeText "claude-settings-base.json" (builtins.toJSON {
    env.CLAUDE_CODE_DISABLE_AUTO_MEMORY = "1";
    permissions = {
      allow = [
          "Bash(npx vite *)"
          # Explicit allow for Claude's own config dir — bypassPermissions mode doesn't
          # override the hardcoded .claude/ directory protection in the TUI.
          # Only Edit(...) is checked for file-editing tools; a Write(...) rule here
          # is never matched and just prints a startup warning.
          "Read(${config.home.homeDirectory}/.claude/**)"
          "Edit(${config.home.homeDirectory}/.claude/**)"
        ];
      deny  = [
        # Destruction fichiers système critiques
        "Bash(rm -rf /)"
        "Bash(rm -rf /*)"
        "Bash(rm -rf ~*)"
        "Bash(rm*-rf*/etc*)"
        "Bash(rm*-rf*/usr*)"
        "Bash(rm*-rf*/boot*)"
        "Bash(rm*-rf*/bin*)"
        # Écrasement de disques
        "Bash(dd*of=/dev/*)"
        # curl/wget piped into a shell: see pipeToShellGuard
        # Git push force
        "Bash(git push --force*)"
        "Bash(git push -f *)"
      ];
    };
    model       = "opus";
    effortLevel = "high";
    # Default is 30 days, after which transcripts are deleted. Tabs archived in
    # Herdr (herdr.nix) can wait longer than that and need theirs to resume.
    cleanupPeriodDays = 365;
    statusLine = {
      type    = "command";
      command = "bash /Users/pbear/.claude/statusline-command.sh";
    };
    enabledPlugins = {
      "agent-skills@addy-agent-skills"      = true;
      "context7@claude-plugins-official"    = true;
      "cloudflare@cloudflare"               = false;
      "github@claude-plugins-official"      = false;
      "superpowers@claude-plugins-official" = true;
    };
    extraKnownMarketplaces = {
      addy-agent-skills.source = { source = "github"; repo = "addyosmani/agent-skills"; };
      cloudflare.source        = { source = "github"; repo = "cloudflare/skills"; };
    };
    tui         = "fullscreen";
    # No "Co-Authored-By: Claude" trailer / GitHub co-author attribution on commits.
    includeCoAuthoredBy = false;
    defaultMode = "bypassPermissions";
    skipDangerousModePermissionPrompt = true;
    theme       = "auto";
    # No mcpServers here: Claude Code ignores that key in settings.json. nixos and
    # devonthink go through ~/.claude.json (claudeMcpServers activation), context7
    # comes from its plugin and signs in with OAuth (/mcp).
    hooks = {
      # rtk (Rust Token Killer) rewrites Bash commands transparently before
      # execution to compress output (-80% tokens on git/grep/test/etc).
      # Installed via homebrew.brews in hosts/kamino/default.nix.
      PreToolUse = [
        {
          matcher = "Bash";
          hooks = [
            {
              type    = "command";
              command = "rtk hook claude";
            }
            {
              type    = "command";
              command = "${contribGuard}";
            }
            {
              type    = "command";
              command = "${pipeToShellGuard}";
            }
          ];
        }
      ];
      # herdr-revive (see herdr.nix): records the session on its herdr-core
      # terminal at start, forgets it on a deliberate exit, so a reboot
      # resumes only what was lost. Command shape must keep "revive.mjs" and
      # "hook": that's how the Revive dialog recognizes its own hooks.
      SessionStart = [
        {
          hooks = [
            {
              type    = "command";
              command = "node \"$HOME/.config/herdr-app/mods/revive/revive.mjs\" hook";
              timeout = 10;
            }
          ];
        }
      ];
      SessionEnd = [
        {
          hooks = [
            {
              type    = "command";
              command = "node \"$HOME/.config/herdr-app/mods/revive/revive.mjs\" hook";
              timeout = 10;
            }
          ];
        }
      ];
      Stop = [
        {
          matcher = "";
          hooks = [
            {
              type    = "command";
              command = "afplay -v 0.3 $HOME/.claude/sounds/finish.mp3";
            }
          ];
        }
      ];
      PostToolUse = [
        {
          matcher = "Edit|Write";
          hooks = [
            {
              type    = "command";
              # Fires after any Edit/Write; injects a reminder into model context when the
              # edited file lives inside ~/.config/nix/ so the commit message step is never skipped.
              command = ''f=$(jq -r '.tool_input.file_path // ""'); case "$f" in */.config/nix/*) echo '{"hookSpecificOutput":{"hookEventName":"PostToolUse","additionalContext":"RAPPEL NIX: fichier modifie dans ~/.config/nix/ — fournir un message de commit Conventional Commits sans emoji. nixrb fait rebuild + push."}}' ;; esac'';
            }
          ];
        }
      ];
    };
  });
in
{
  sops = {
    age.keyFile = "${config.home.homeDirectory}/.config/sops/age/keys.txt";
    secrets."username".sopsFile    = ../../secrets/kamino/claude.yaml;
    secrets."password".sopsFile    = ../../secrets/kamino/claude.yaml;
    secrets."exa_api_key".sopsFile = ../../secrets/kamino/claude.yaml;
  };

  home.file = {
    ".claude/CLAUDE.md".source       = ./claude/CLAUDE.md;
    ".claude/RTK.md".source          = ./claude/RTK.md;
    ".claude/rules/python.md".source          = ./claude/rules/python.md;
    ".claude/sounds/finish.mp3".source        = ./claude/sounds/finish.mp3;
    ".claude/sounds/need-human.mp3".source    = ./claude/sounds/need-human.mp3;
    ".claude/statusline-command.sh".source    = ./claude/statusline-command.sh;
    ".claude/settings.local.json".source     = ./claude/settings.local.json;
    ".claude/skills/meta-prompt-creator/SKILL.md".source                                    = ./claude/skills/meta-prompt-creator/SKILL.md;
    ".claude/skills/meta-prompt-creator/references/anthropic-best-practices.md".source      = ./claude/skills/meta-prompt-creator/references/anthropic-best-practices.md;
    ".claude/skills/meta-prompt-creator/references/anti-patterns.md".source                 = ./claude/skills/meta-prompt-creator/references/anti-patterns.md;
    ".claude/skills/meta-prompt-creator/references/clarity-principles.md".source            = ./claude/skills/meta-prompt-creator/references/clarity-principles.md;
    ".claude/skills/meta-prompt-creator/references/context-management.md".source            = ./claude/skills/meta-prompt-creator/references/context-management.md;
    ".claude/skills/meta-prompt-creator/references/few-shot-patterns.md".source             = ./claude/skills/meta-prompt-creator/references/few-shot-patterns.md;
    ".claude/skills/meta-prompt-creator/references/openai-best-practices.md".source         = ./claude/skills/meta-prompt-creator/references/openai-best-practices.md;
    ".claude/skills/meta-prompt-creator/references/prompt-templates.md".source              = ./claude/skills/meta-prompt-creator/references/prompt-templates.md;
    ".claude/skills/meta-prompt-creator/references/reasoning-techniques.md".source          = ./claude/skills/meta-prompt-creator/references/reasoning-techniques.md;
    ".claude/skills/meta-prompt-creator/references/system-prompt-patterns.md".source        = ./claude/skills/meta-prompt-creator/references/system-prompt-patterns.md;
    ".claude/skills/meta-prompt-creator/references/xml-structure.md".source                 = ./claude/skills/meta-prompt-creator/references/xml-structure.md;
    ".claude/skills/meta-prompt-creator/references/gemini-best-practices.md".source         = ./claude/skills/meta-prompt-creator/references/gemini-best-practices.md;
    ".claude/skills/exa-search/SKILL.md".source = ./claude/skills/exa-search/SKILL.md;
    ".claude/skills/hand-over/SKILL.md".source  = ./claude/skills/hand-over/SKILL.md;

    # Target of the `claude` shell alias (shell.nix): always injects
    # --dangerously-skip-permissions. Calls the npm binary by absolute path, so a
    # `claude` alias or wrapper earlier in PATH can never re-enter it and loop.
    # Auto-updates triggered by other running sessions go through `npm install -g`,
    # which removes the binary for a few seconds while it swaps the package. Wait up
    # to 15s for it to come back; past that, exec fails with the usual error.
    ".local/bin/claude-bypass" = {
      executable = true;
      text = ''
        #!/usr/bin/env bash
        bin=${config.home.homeDirectory}/.npm-global/bin/claude
        if [ ! -x "$bin" ]; then
          echo "claude: binary missing, probably mid-update, waiting up to 15s..." >&2
          for _ in {1..75}; do
            sleep 0.2
            [ -x "$bin" ] && break
          done
        fi
        exec "$bin" --dangerously-skip-permissions "$@"
      '';
    };
  };

  # hasTrustDialogAccepted for $HOME doesn't always persist across runs
  # (suspected race when claude exits while another session writes). Force-set
  # it on each activation so the "Quick safety check" dialog never reappears
  # when launching claude from ~. Safe no-op if .claude.json doesn't exist yet.
  home.activation.claudeTrustHomeFolder = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    if [ -f "$HOME/.claude.json" ]; then
      ${pkgs.jq}/bin/jq \
        '.projects["${config.home.homeDirectory}"].hasTrustDialogAccepted = true' \
        "$HOME/.claude.json" > "$HOME/.claude.json.tmp" \
        && mv "$HOME/.claude.json.tmp" "$HOME/.claude.json"
    fi
  '';

  # npm global prefix outside the Nix store so claude-code can self-update
  home.sessionVariables.NPM_CONFIG_PREFIX = "$HOME/.npm-global";
  home.sessionPath = [ "$HOME/.npm-global/bin" ];

  # Bootstrap claude-code via npm on first install; auto-updates handle subsequent upgrades.
  # PATH must include the system profile (where the Nix-installed claude lives during
  # the same activation that swaps profiles) AND nodejs/bin, since npm's post-install
  # spawns `sh -c node install.cjs` and resolves `node` from PATH, not from npm's own dir.
  home.activation.installClaudeCode = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    export NPM_CONFIG_PREFIX="$HOME/.npm-global"
    export PATH="${pkgs.nodejs}/bin:/run/current-system/sw/bin:$HOME/.npm-global/bin:$PATH"
    if ! command -v claude &>/dev/null && ! [ -f "$HOME/.npm-global/bin/claude" ]; then
      ${pkgs.nodejs}/bin/npm install -g @anthropic-ai/claude-code
    fi
  '';

  # Copied rather than symlinked so settings.json stays writable: Claude Code edits it
  # at runtime. Those edits are overwritten on the next activation.
  # This step runs before linkGeneration, which is what creates ~/.claude: on a fresh
  # Mac the directory is missing, install fails and the whole activation aborts.
  home.activation.claudeSettings = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    mkdir -p "$HOME/.claude"
    install -m 0644 ${staticJsonFile} "$HOME/.claude/settings.json"
  '';

  # Merge user-level MCP servers into ~/.claude.json (the file the CLI actually reads
  # for User MCPs, as opposed to ~/.claude/settings.json which is for plugins/settings).
  # jq --argjson preserves the rest of the file (tips history, counters, etc.).
  #
  # unifi-network: pinned so a new upstream release never lands mid-session; bump the
  # version by hand. Credentials come from the sops template in unifi.nix. The three
  # UNIFI_POLICY_* gates deny every create/update/delete in the MCP itself, on top of
  # the view-only controller account: lift one per category
  # (UNIFI_POLICY_NETWORK_<CATEGORY>_<ACTION>=true) only for a deliberate change.
  # The most specific variable wins (unifi_core.policy_gate.env_var_names), so a
  # category gate overrides the global "false". Firewall zone CRUD is gated by
  # FIREWALL_POLICIES (the "firewall" category maps to it).
  #
  # sharp-search: web search + fetch that gets past bot checks (Reddit, Cloudflare).
  # Ships only as a Docker image and kamino runs no Docker daemon, so it lives on
  # coruscant (Unraid template my-sharp-search.xml, image pinned by digest) and is
  # reached over Streamable HTTP. No auth on that endpoint: LAN only, and the MCP is
  # simply unreachable off-LAN.
  home.activation.claudeMcpServers = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _claude_json="$HOME/.claude.json"
    [ -f "$_claude_json" ] || echo '{}' > "$_claude_json"
    _tmp=$(mktemp)
    ${pkgs.jq}/bin/jq '
      .mcpServers.nixos = {"type":"stdio","command":"${pkgs.mcp-nixos}/bin/mcp-nixos","args":[],"env":{}} |
      .mcpServers.devonthink = {
        "type":"stdio",
        "command":"/Applications/DEVONthink.app/Contents/Library/LoginItems/DEVONthink MCP.app/Contents/MacOS/DEVONthink MCP",
        "args":["--stdio"],"env":{}
      } |
      .mcpServers["unifi-network"] = {
        "type":"stdio",
        "command":"${pkgs.uv}/bin/uvx",
        "args":["unifi-network-mcp@0.58.0"],
        "env":{
          "UNIFI_SETTINGS_FILE":"${config.sops.templates."unifi-network.env".path}",
          "UNIFI_POLICY_CREATE":"false",
          "UNIFI_POLICY_UPDATE":"false",
          "UNIFI_POLICY_DELETE":"false"
        }
      } |
      .mcpServers["sharp-search"] = {"type":"http","url":"http://10.0.2.2:8765/mcp"}
    ' "$_claude_json" > "$_tmp" && mv "$_tmp" "$_claude_json"
  '';

  # Regenerate SMB credentials file from sops-decrypted secrets.
  # 0600 so Finder/mount_smbfs won't reject it as world-readable.
  home.activation.smbCredentials = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    _user_file="${config.sops.secrets."username".path}"
    _pass_file="${config.sops.secrets."password".path}"
    if [ -f "$_user_file" ] && [ -f "$_pass_file" ]; then
      install -m 0600 /dev/null "$HOME/.ssh/smb_credentials"
      printf 'username=%s\npassword=%s\n' \
        "$(cat "$_user_file")" "$(cat "$_pass_file")" \
        > "$HOME/.ssh/smb_credentials"
    fi
  '';

  # Write Exa API key to a 0600 file so the exa-search skill can cat it at runtime.
  home.activation.exaApiKey = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    _key_file="${config.sops.secrets."exa_api_key".path}"
    if [ -f "$_key_file" ]; then
      mkdir -p "$HOME/.config/exa"
      install -m 0600 /dev/null "$HOME/.config/exa/api-key"
      cat "$_key_file" > "$HOME/.config/exa/api-key"
    fi
  '';
}
