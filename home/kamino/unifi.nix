{ config, ... }:
{
  # Credentials for the UniFi Network MCP server (sirkirby/unifi-mcp), wired into
  # Claude Code in claude.nix. The account is a dedicated local admin on the UDM SE
  # with the "View Only" Network role: writes are refused by the controller itself,
  # the MCP policy gates in claude.nix are only a second layer.
  #
  # The host lives in sops alongside the credentials: LAN addresses are kept out of
  # the public repo (same convention as homeassistant.nix and the private ssh input).
  sops.secrets."unifi_host"     = { sopsFile = ../../secrets/kamino/unifi.yaml; key = "host"; };
  sops.secrets."unifi_username" = { sopsFile = ../../secrets/kamino/unifi.yaml; key = "username"; };
  sops.secrets."unifi_password" = { sopsFile = ../../secrets/kamino/unifi.yaml; key = "password"; };

  # Read by the server through UNIFI_SETTINGS_FILE. It accepts KEY=VALUE lines with
  # UNIFI_* keys only, and refuses a file that is group- or world-writable, which the
  # 0400 template default satisfies. The password stays out of ~/.claude.json, so it
  # never reaches the environment of the other processes Claude Code spawns.
  sops.templates."unifi-network.env".content = ''
    UNIFI_NETWORK_HOST=${config.sops.placeholder."unifi_host"}
    UNIFI_NETWORK_USERNAME=${config.sops.placeholder."unifi_username"}
    UNIFI_NETWORK_PASSWORD=${config.sops.placeholder."unifi_password"}
  '';
}
