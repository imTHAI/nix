let
  ambiance = import ../../desktop/kawaii/ambiances/yoru.nix;
in {
  # Session and login screen only: nobody sees the boot menu of a remote-only VM.
  imports = [ ../../desktop/kawaii ];
  _module.args = { inherit ambiance; };
  home-manager.extraSpecialArgs = { inherit ambiance; };
}
