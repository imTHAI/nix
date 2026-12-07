{ lib, pkgs, ... }:
let
  # kamino's LAN address (DHCP reservation on the UDM-SE, VLAN 1).
  kaminoLan = "192.168.12.3";
  # coruscant (VLAN Servers). The OpenBot container is bridged, so its traffic
  # leaves with the host IP.
  coruscant = "10.0.2.2";
  relayPort = 8421;
in
{
  # Rendu Markdown de DEVONthink. L'app ne lit pas un dossier de config :
  # les deux chemins sont saisis à la main dans
  # Réglages ▸ Files ▸ Markdown ▸ Style Sheet / JavaScript.
  # Ces symlinks fixent donc juste l'emplacement attendu par ces réglages ;
  # changer le chemin ici impose de re-pointer les champs dans l'app.
  home.file = {
    ".config/devonthink/markdown.css".source = ./devonthink/markdown.css;
    ".config/devonthink/markdown.js".source  = ./devonthink/markdown.js;
  };

  # Choix de moteur IA (pas les modèles précis : leurs identifiants changent
  # trop souvent chez OpenRouter pour valoir la peine d'être figés ici).
  # `OpenRouterKey` lui-même n'est PAS gérable par nix : DEVONthink le stocke
  # chiffré dans ce même plist avec une clé liée au Keychain de la machine —
  # un fresh reinstall le rend illisible même si le blob survit (vécu le
  # 18/09/26). La clé en clair va dans Bitwarden, à recoller à la main dans
  # Réglages ▸ AI après chaque reinstall.
  home.activation.devonthinkAIEngine = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
    /usr/bin/defaults write com.devon-technologies.think ChatEngine -int 9
    /usr/bin/defaults write com.devon-technologies.think ChatSummaryEngine -int 9
  '';

  # Relay that lets OpenBot on coruscant reach DEVONthink's HTTP MCP server
  # (Settings ▸ AI ▸ MCP, port 8420, access "From the local network").
  #
  # DT's "local network" mode only accepts peers on kamino's own subnet: it
  # rejects 10.0.2.2 with `peer outside server.access="local-network"`
  # (MCP/stderr.log). "Any device" would need a CA-signed TLS certificate,
  # self-signed ones are refused. Connecting to the LAN IP rather than
  # 127.0.0.1 makes DT see kamino as the peer, which it accepts, and the bearer
  # token is still enforced (verified: 401 without token, even on localhost).
  #
  # Do not switch DT back to "From this Mac only": that mode serves localhost
  # without authentication, so this relay would expose the databases openly.
  #
  # range= drops any peer other than coruscant before the connection is even
  # forwarded. Network side: UDM rule "Allow unraid OpenBot to DT"
  # (10.0.2.2 → 192.168.12.3, TCP dst ${toString relayPort}).
  launchd.agents.devonthink-mcp-relay = {
    enable = true;
    config = {
      ProgramArguments = [
        "${pkgs.socat}/bin/socat"
        "TCP-LISTEN:${toString relayPort},fork,reuseaddr,range=${coruscant}/32"
        "TCP:${kaminoLan}:8420"
      ];
      RunAtLoad = true;
      KeepAlive = true;
      StandardOutPath = "/Users/pbear/Library/Logs/devonthink-mcp-relay.log";
      StandardErrorPath = "/Users/pbear/Library/Logs/devonthink-mcp-relay.log";
    };
  };
}
