{ pkgs }:

with pkgs;
let
  common = import ../common/packages.nix { inherit pkgs; };
in
common ++ [
  # Agent CLI driven through herdr (hc run --on jakku claude). The upstream
  # installer (curl claude.ai/install.sh) ships a generic Linux build that
  # NixOS can't run without nix-ld, same reason as on hoth.
  claude-code
  # age  # déchiffrement sops — décommenter après setup sops
]
