{ config, lib, pkgs, ... }:
let
  # Revive (github.com/dmazlum/herdr-revive): after a reboot or a herdr-core
  # restart, each Herdr terminal resumes the Claude Code session it held
  # (`claude --resume <id>`, same model/permission flags, minus anything that
  # lifts approvals). Sessions are recorded as labels on herdr-core terminals
  # by Claude SessionStart/SessionEnd hooks; a zsh rc block replays them.
  #
  # Upstream's `revive.mjs install` would edit ~/.claude/settings.json and
  # ~/.zshrc in place. Both are Nix-generated here (and .zshrc is a store
  # symlink, so the write would fail), hence the hooks live in claude.nix and
  # the rc block below. Same reason: never press "Install" in the Revive dialog.
  #
  # Pinned by rev. On bump, diff shellBlock()/withHooks() in revive.mjs against
  # what's reproduced here (the dialog detects both by the marker lines and by
  # a hook command containing "revive.mjs ... hook").
  revive = pkgs.fetchFromGitHub {
    owner = "dmazlum";
    repo = "herdr-revive";
    rev = "aa677286e2d43c979245a43a8cc51f3d7dad3af5"; # v0.14.4
    hash = "sha256-IozOh4VHa3ebZ2BRZir6BE5n9zCUH/ckbJQ2ksJkDoQ=";
  };

  # Archive (github.com/yigitkonur/herdr-archive): closes a tab for real (frees
  # its RAM), keeps a record of it in an "archived" space, and restores it with
  # `claude --resume <id>`. For threads waiting days on someone's reply.
  # Resuming needs the transcript to still exist, hence cleanupPeriodDays in
  # claude.nix. Pinned by rev, read before bumping: it kills terminals.
  #
  # Upstream's install.sh is not used: it only handles hand-made layouts and
  # binds cmd-d, already pane.split:right here.
  archiveSrc = pkgs.fetchFromGitHub {
    owner = "yigitkonur";
    repo = "herdr-archive";
    rev = "4de084f126b7f219979b28182b352c5bf8113329";
    hash = "sha256-Z5eEWbOrU0O0LBdt4KfO0c5YIsNQXeD57SmtRlMolYk=";
  };
  # The restore card hardcodes upstream's shortcuts.
  archive = pkgs.runCommand "herdr-archive-mods" { } ''
    cp -R ${archiveSrc}/mods "$out"
    chmod -R u+w "$out"
    substituteInPlace "$out/archived/main.js" --replace-fail "⌘S / ⌘D" "⇧⌘A"
  '';

  # Herdr restores its shipped layouts at start, so the controller block Archive
  # needs can't be added to "main" itself. This layout is main + that block.
  layoutName = "main-archive";

  # Engine path as the hooks and rc block see it: the writable copy in the
  # app home, not the store path, so the dialog and the hooks run the same file.
  engine = "$HOME/.config/herdr-app/mods/revive/revive.mjs";

  settingsDefaults = pkgs.writeText "herdr-settings-defaults.json" (builtins.toJSON {
    # Options are stored per layout name; the derived layout needs its own copy.
    layouts = lib.genAttrs [ "main" layoutName ] (_: {
      pane_gaps = "8";
      space_marks = "letter";
      helpers = "folded";
    });
    font_weight = 500;
    appearance = "dark";
    telemetry = false;
    # Default "auto" sends Option as Alt on US/ABC layouts, which kills dead
    # keys (option-e e -> é). "off" keeps native Option input.
    option_as_alt = "off";
  });
in
{
  # Copied, not symlinked: Herdr hot-reloads mods from disk and the dialog's
  # update flow replaces the folder in place. A stamp records the store path
  # last installed, so the copy is refreshed only on a rev bump; a folder
  # present without a stamp was added by hand and is left alone.
  home.activation.herdrMods = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _installMod() {
      _name="$1"; _src="$2"
      _dst="$HOME/.config/herdr-app/mods/$_name"
      _stamp="$HOME/.local/state/herdr-nix/mods-$_name"
      mkdir -p "$(dirname "$_dst")" "$(dirname "$_stamp")"
      if [ -e "$_dst" ] && ! [ -f "$_stamp" ]; then
        echo "herdr: $_dst exists and is not Nix-managed, skipping" >&2
      elif [ "$(cat "$_stamp" 2>/dev/null)" != "$_src" ]; then
        rm -rf "$_dst"
        cp -R "$_src" "$_dst"
        chmod -R u+w "$_dst"
        echo "$_src" > "$_stamp"
      fi
    }
    _installMod revive "${revive}/mods/revive"
    _installMod archive "${archive}/archive"
    _installMod archived "${archive}/archived"

    # Regenerated from main on every activation so it follows Herdr's updates.
    # Clicks (sizes, hidden panels) live in layouts/.state and are unaffected;
    # hand edits to this file are lost. The block is zero-size: being in the
    # layout is the only way a mod without UI gets to run.
    _main="$HOME/.config/herdr-app/layouts/main.json"
    _layout="$HOME/.config/herdr-app/layouts/${layoutName}.json"
    if [ -f "$_main" ]; then
      if ${pkgs.jq}/bin/jq -e '
        (first(paths(objects) as $p | select(getpath($p).type? == "block" and getpath($p).content?.tab? == "active") | $p)) as $host
        | setpath($host + ["floating"]; (getpath($host).floating // []) + [{
            id: "archive", content: { mod: "archive" }, edge: "bottom", align: "start"
          }])' "$_main" > "$_layout.tmp" && [ -s "$_layout.tmp" ]; then
        if cmp -s "$_layout.tmp" "$_layout"; then rm "$_layout.tmp"; else mv "$_layout.tmp" "$_layout"; fi
      else
        rm -f "$_layout.tmp"
        echo "herdr: no active-tab block in main.json, ${layoutName} not updated" >&2
      fi
    fi

    # cmd-shift-r opens the Revive dialog (manual resume, fork); cmd-shift-a
    # archives the shown tab, or restores the shown archived one. keys.json is
    # the user's (Herdr only upgrades it while untouched): add a key only when
    # free, never override an existing binding.
    _keys="$HOME/.config/herdr-app/keys.json"
    _bindKey() {
      if [ -f "$_keys" ] && ${pkgs.jq}/bin/jq -e --arg k "$1" '(.global // {}) | has($k) | not' "$_keys" >/dev/null 2>&1; then
        ${pkgs.jq}/bin/jq --arg k "$1" --arg c "$2" '.global[$k] = $c' "$_keys" > "$_keys.tmp"
        mv "$_keys.tmp" "$_keys"
      fi
    }
    _bindKey cmd-shift-r mod.open:revive
    _bindKey cmd-shift-a archive.toggle-tab

    # Like keys.json, settings.json only exists after Herdr's first launch.
    # Defaults are merged underneath it: any value chosen in Settings wins.
    _settings="$HOME/.config/herdr-app/settings.json"
    if [ -f "$_settings" ] && ${pkgs.jq}/bin/jq -e '($d[0] * .) != .' --slurpfile d ${settingsDefaults} "$_settings" >/dev/null 2>&1; then
      ${pkgs.jq}/bin/jq '$d[0] * .' --slurpfile d ${settingsDefaults} "$_settings" > "$_settings.tmp"
      mv "$_settings.tmp" "$_settings"
    fi

    # "grouped" lists agents by space instead of Needs you/Done/Working/Idle
    # sections. The sort lives in shared.json, which a running Herdr owns and
    # rewrites from memory, so it's only seeded while the app is closed.
    _shared="$HOME/.config/herdr-app/shared.json"
    if [ -f "$_shared" ] && ! /usr/bin/pgrep -f '/Herdr.app/Contents/MacOS/Herdr' >/dev/null \
      && ${pkgs.jq}/bin/jq -e 'has("agents.sort") | not' "$_shared" >/dev/null 2>&1; then
      ${pkgs.jq}/bin/jq '."agents.sort" = "grouped"' "$_shared" > "$_shared.tmp"
      mv "$_shared.tmp" "$_shared"
    fi
  '';

  # Verbatim port of shellBlock() from revive.mjs, markers included (the
  # dialog's doctor looks for them). Only acts inside herdr-core terminals
  # (HC_TERMINAL_ID) holding a recorded session; costs one `hc get` otherwise.
  # The resume itself is deferred to the first precmd so it runs after the
  # rest of the rc and owns the terminal.
  programs.zsh.initContent = lib.mkAfter ''
    # >>> herdr-revive >>>
    # Resume the coding agent a herdr terminal lost to a restart or reboot.
    # REVIVE_DEBUG=1 says why it did or didn't.
    if [ -n "$HC_TERMINAL_ID" ] && [ -f "${engine}" ] && command -v node >/dev/null 2>&1; then
      __revive_j="$("''${REVIVE_HC:-hc}" get "$HC_TERMINAL_ID" --json 2>/dev/null)"
      case "$__revive_j" in *'"revive.session"'*) __revive_has=1 ;; *) __revive_has= ;; esac
      if [ -z "$__revive_has" ]; then
        if [ -n "$REVIVE_DEBUG" ]; then echo "revive: nothing remembered on $HC_TERMINAL_ID" >&2; fi
      elif [ "$REVIVE_SHELL" = "$PPID" ]; then
        if [ -n "$REVIVE_DEBUG" ]; then echo "revive: a shell started inside the terminal's own shell" >&2; fi
      else
        if [ -n "$REVIVE_DEBUG" ]; then __revive="$(node "${engine}" check --shell $$)"
        else __revive="$(node "${engine}" check --shell $$ 2>/dev/null)"; fi
        if [ -z "$__revive" ]; then unset __revive
        else
          __revive_run() { add-zsh-hook -d precmd __revive_run; eval "$__revive"; unset __revive; unfunction __revive_run; }
          autoload -Uz add-zsh-hook && add-zsh-hook precmd __revive_run
        fi
      fi
      unset __revive_j __revive_has
      REVIVE_SHELL=$$; export REVIVE_SHELL
    fi
    # <<< herdr-revive <<<
  '';
}
