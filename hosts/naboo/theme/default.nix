let
  # The whole look follows this one line: purin, matcha, ramune, yoru or sakura.
  ambiance = import ../../../desktop/kawaii/ambiances/purin.nix;
in {
  imports = [ ../../../desktop/kawaii ./boot.nix ];
  _module.args = { inherit ambiance; };
  home-manager.extraSpecialArgs = { inherit ambiance; };
}
