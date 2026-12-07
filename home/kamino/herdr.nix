{ config, lib, pkgs, ... }:
let
  # Third-party layouts and mods for the Herdr desktop app (herdr.dev gallery).
  # Pinned by rev: their mods run programs (git, gh, hc, sh) and read Claude
  # session files, so a bump should be reviewed, not pulled blindly.
  #
  # herdr-kit: `my-main` layout, sidebar grouped by colored domains with
  # worktrees and open-PR badges, Files panel with a rendered Markdown viewer.
  herdrKit = pkgs.fetchFromGitHub {
    owner = "fmontes";
    repo = "herdr-kit";
    rev = "82d8b036576d6fac89d6f7a6a989c0d3f7c06567";
    hash = "sha256-LqFfy4XQIbWrWtV6HUd9WOqud0RDHgpYlxff57bcsnE=";
  };
  # herdr-mod: `spaces-agents` layout, one sidebar with per-agent model, cost,
  # context, git/CI state, Claude/Codex quota and revivable "Lost agents".
  # The layout also references `agent-radar`, shipped as a separate bundle in
  # the same repo.
  herdrMod = pkgs.fetchFromGitHub {
    owner = "enchang1017";
    repo = "herdr-mod";
    rev = "356c47090d7e8871e77d32950db3a664b5c83bee";
    hash = "sha256-GjpLbnqr1ZdomoV4oCJHskckDfdxGpgaJTIXv5t4mP0=";
  };

  # kind ("layouts" | "mods"), destination name, store source.
  # Names were checked against Herdr's shipped mods/layouts (0.1.20): no clash.
  items = [
    [ "layouts" "my-main.json"       "${herdrKit}/layouts/my-main.json" ]
    [ "mods"    "my-spaces"          "${herdrKit}/mods/my-spaces" ]
    [ "mods"    "my-space-menu"      "${herdrKit}/mods/my-space-menu" ]
    [ "mods"    "my-files"           "${herdrKit}/mods/my-files" ]
    [ "mods"    "markdown"           "${herdrKit}/mods/markdown" ]
    [ "layouts" "spaces-agents.json" "${herdrMod}/spaces-agents/layouts/spaces-agents.json" ]
    [ "mods"    "spaces-agents"      "${herdrMod}/spaces-agents/mods/spaces-agents" ]
    [ "mods"    "prompt-pane"        "${herdrMod}/spaces-agents/mods/prompt-pane" ]
    [ "mods"    "agent-radar"        "${herdrMod}/agent-radar/mods/agent-radar" ]
  ];

  installCalls = lib.concatMapStringsSep "\n"
    (i: ''_herdr_install ${lib.escapeShellArgs i}'') items;
in
{
  # Copied, not symlinked: Herdr writes into personal layout files (layout.set
  # persists saved clicks there) and hot-reloads mods from disk, so a read-only
  # store symlink would break both. The app home itself (~/.config/herdr-app)
  # is owned by Herdr: shipped layouts/mods are rewritten on every start and
  # settings.json/keys.json are edited from the UI, hence no management of
  # those beyond the one-key merge below.
  #
  # A stamp per item records the store path last installed. Re-copy happens
  # only when the pinned source changes, so local tweaks to a layout survive
  # rebuilds until the next rev bump. An existing item without a stamp was put
  # there by hand: it's left alone rather than clobbered.
  #
  # Herdr's shipped `win98` layout can't be removed: it's re-shipped on every
  # start and there's no setting to hide a layout from the switcher.
  home.activation.herdrLayouts = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    _herdr_home="$HOME/.config/herdr-app"
    _herdr_stamps="$HOME/.local/state/herdr-nix"
    mkdir -p "$_herdr_home/layouts" "$_herdr_home/mods" "$_herdr_stamps"

    _herdr_install() {
      local dst="$_herdr_home/$1/$2" stamp="$_herdr_stamps/$1-$2"
      if [ -e "$dst" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$3" ]; then
        return 0
      fi
      if [ -e "$dst" ] && ! [ -f "$stamp" ]; then
        echo "herdr: $dst exists and is not Nix-managed, skipping" >&2
        return 0
      fi
      rm -rf "$dst"
      cp -R "$3" "$dst"
      chmod -R u+w "$dst"
      echo "$3" > "$stamp"
    }

    ${installCalls}

    # spaces-agents binds cmd-alt-t to reopen the last closed tab. keys.json
    # belongs to the user (Herdr only upgrades it while untouched), so the key
    # is added only when free, never overriding an existing binding.
    _keys="$_herdr_home/keys.json"
    if [ -f "$_keys" ] && ${pkgs.jq}/bin/jq -e '(.global // {}) | has("cmd-alt-t") | not' "$_keys" >/dev/null 2>&1; then
      ${pkgs.jq}/bin/jq '.global["cmd-alt-t"] = "spaces-agents.reopen-tab"' "$_keys" > "$_keys.tmp"
      mv "$_keys.tmp" "$_keys"
    fi
  '';

  # Quota and ctx% in spaces-agents come from Claude Code's statusline payload.
  # claude.nix points statusLine at this tee, which dumps the payload under
  # ~/.claude/herdr-usage/ then pipes it to the command in next-statusline,
  # i.e. the regular statusline, so the rendered line is unchanged.
  home.file = {
    ".claude/statusline-herdr-tee.sh".source =
      "${herdrMod}/spaces-agents/statusline/statusline-herdr-tee.sh";
    ".claude/herdr-usage/next-statusline".text =
      "bash ${config.home.homeDirectory}/.claude/statusline-command.sh";
  };
}
