{ config, inputs, lib, ... }:
let
  # Windows App (cask, hosts/kamino/default.nix) keeps its connections in a private
  # database and their passwords in the keychain: a reinstall loses both.
  connections = (import "${inputs.nix-private}/hosts.nix").rdp;
  secretName = key: "windows-app-${key}";
in {
  # One password per connection, under the same key as in hosts.nix.
  sops.secrets = lib.mapAttrs' (key: _: lib.nameValuePair (secretName key) {
    sopsFile = "${inputs.nix-private}/secrets/kamino/windows-app.yaml";
    inherit key;
  }) connections;

  # Creates the missing connections only, so whatever is changed in the app survives a
  # rebuild. The app offers no other way in than --password: the password shows up in the
  # process list for the second or two each creation takes.
  home.activation.windowsAppConnections = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    _rdp_app="/Applications/Windows App.app/Contents/MacOS/Windows App"
    # The app was seen hanging once while storing a new password, then worked on retry.
    # The braces around the subshell hide bash's own "Alarm clock" message.
    _rdp() {
      local try
      for try in 1 2 3; do
        { ( exec /usr/bin/perl -e 'alarm 8; exec @ARGV' "$_rdp_app" --script bookmark "$@" 2>/dev/null ); } 2>/dev/null && return 0
      done
      return 1
    }

    # $1 id, $2 name, $3 host, $4 user, $5 password file
    _rdp_ensure() {
      case "$_rdp_known" in *"$1"*) return 0 ;; esac
      # Not through `run`, which would print the password in a dry run.
      if [[ -v DRY_RUN ]]; then echo "windows-app: créerait « $2 »"; return 0; fi
      local pass=""
      [ -r "$5" ] && pass="$(cat "$5")"
      [ -n "$pass" ] || warnEcho "windows-app: pas de mot de passe pour « $2 », à saisir dans l'app"
      if _rdp write "$1" --friendlyname "$2" --hostname "$3" --username "$4" \
        --fullscreen false --scaling true --dynamicdisplay true \
        ''${pass:+--password "$pass"}; then
        noteEcho "windows-app: « $2 » créée"
      else
        warnEcho "windows-app: échec de la création de « $2 »"
      fi
    }

    if [ ! -x "$_rdp_app" ]; then
      warnEcho "windows-app: application absente, étape sautée"
    elif _rdp_known="$(_rdp list)"; then
      ${lib.concatStringsSep "\n      " (lib.mapAttrsToList (key: c:
        "_rdp_ensure ${lib.escapeShellArgs [ c.id c.name c.host c.user config.sops.secrets.${secretName key}.path ]}"
      ) connections)}
    else
      warnEcho "windows-app: liste illisible, ouvrir l'app une fois puis relancer nixrb"
    fi
  '';
}
