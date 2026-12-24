{ config, lib, ... }: {
  # VueScan reads its licence (serial, customer number, email) from ~/.vuescanrc.
  # Encrypted with sops because this repo is public.
  sops.secrets."vuescanrc".sopsFile = ../../secrets/kamino/vuescan.yaml;

  # Copied rather than linked, so the app can still write to it, and only when
  # absent: a licence re-entered in the app must survive a rebuild.
  home.activation.vuescanLicence = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    _src="${config.sops.secrets."vuescanrc".path}"
    if [ -f "$_src" ] && ! [ -e "$HOME/.vuescanrc" ]; then
      install -m 0600 "$_src" "$HOME/.vuescanrc"
    fi
  '';
}
