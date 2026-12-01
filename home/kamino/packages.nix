{ pkgs }:

with pkgs;
let
  common = import ../common/packages.nix { inherit pkgs; };
in
common ++ [
  vivid      # générateur LS_COLORS dynamique
  rsyncy     # rsync avec progress bar
  aria2      # téléchargement multi-connexions
  ffmpeg     # conversion audio/vidéo
  nodejs     # requis par le plugin claude-mem (hooks Stop/PostToolUse)
  bun        # requis par le plugin claude-mem (worker bun-runner.js, depuis 13.24.x)
  zellij     # multiplexeur terminal
  ocrmypdf   # OCR de PDF scannés (couche de texte invisible, cherchable par Spotlight)
  mcp-nixos  # MCP server pour explorer/requêter nixpkgs, home-manager, NixOS options
  xcodegen   # génère les .xcodeproj depuis un project.yml (app Watermark)
  rdap       # RDAP client, covers TLDs without a WHOIS server (e.g. .app)

  # Supabase CLI, for listcrush migrations (`supabase db push --linked` from the
  # repo). Auth is the `supabase login` token in the macOS keychain, so nothing
  # goes in sops; the CLI also mints a temporary login role, so no DB password.
  # The wrapper defaults DOCKER_HOST to the colima socket: the docker config
  # points at a "colima" context whose metadata is gone, and the CLI dies on it
  # at init even for commands that never touch Docker (db push, migration list).
  (symlinkJoin {
    name = "supabase-cli-wrapped";
    paths = [ supabase-cli ];
    nativeBuildInputs = [ makeWrapper ];
    postBuild = ''
      wrapProgram $out/bin/supabase \
        --run 'export DOCKER_HOST="''${DOCKER_HOST:-unix://$HOME/.colima/default/docker.sock}"'
    '';
  })
]
