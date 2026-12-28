{ config, inputs, lib, pkgs, ... }:
let
  # Files no login recreates and no other module declares. Losing them means revoking and
  # re-issuing keys: a .p8 can only be downloaded once, and another of these nearly
  # disappeared with the old Mac on 2026-12-24.
  paths = [
    ".appstoreconnect"
    ".config/apple-signing" # signing.p12, exported by hand from the keychain
    ".config/enveloppes" # picked by hand once in the app's settings
    ".config/govee"
    ".config/openrouter-key"
  ];

  secret = config.sops.secrets."private-state".path;

  # Kept in nix-private although it is encrypted: a public history stays downloadable for
  # good, and these keys are long-lived. A single archive rather than one secret per
  # file, so adding a key only means adding a path above.
  archive = "secrets/kamino/private-state.tar.enc";

  privateState = pkgs.writeShellApplication {
    name = "private-state";
    runtimeInputs = [ pkgs.sops pkgs.diffutils ];
    text = ''
      paths=(${lib.escapeShellArgs paths})

      case "''${1:-}" in
        # Re-encrypts the current files into the nix-private checkout. The flake reads its pinned
        # revision, so the result has to be pushed and the input updated.
        save)
          repo="$HOME/Projects/nix-private"
          [ -d "$repo/.git" ] || { echo "private-state: $repo est absent, cloner nix-private d'abord" >&2; exit 1; }
          cd "$repo"
          file=${archive}
          mkdir -p "$(dirname "$file")"
          for p in "''${paths[@]}"; do
            [ -e "$HOME/$p" ] || { echo "private-state: ~/$p est absent, rien n'est enregistré" >&2; exit 1; }
          done
          # Through a temp file: a failed encryption must not truncate the only copy.
          tmp=$(mktemp "$file.XXXXXX")
          trap 'rm -f "$tmp"' EXIT
          /usr/bin/tar -C "$HOME" --exclude .DS_Store -cf - "''${paths[@]}" \
            | sops --config ${../../.sops.yaml} encrypt --input-type binary --output-type binary \
                --filename-override "$file" /dev/stdin > "$tmp"
          chmod 644 "$tmp"
          mv "$tmp" "$file"
          echo "private-state: $repo/$file mis à jour. Reste à commiter et pousser nix-private, puis :"
          echo "  cd ~/.config/nix && nix flake update nix-private && nixrb"
          ;;

        # Run at every activation: restores what is missing, never overwrites, and reports
        # what changed since the last save.
        sync)
          [ -s "${secret}" ] || { echo "private-state: secret non déchiffré, étape sautée" >&2; exit 0; }
          tmp=$(mktemp -d)
          trap 'rm -rf "$tmp"' EXIT
          /usr/bin/tar -C "$tmp" -xpf "${secret}"
          for p in "''${paths[@]}"; do
            if [ ! -e "$tmp/$p" ]; then
              echo "private-state: ~/$p n'est pas sauvegardé, lancer « private-state save »" >&2
            elif [ ! -e "$HOME/$p" ]; then
              mkdir -p "$(dirname "$HOME/$p")"
              cp -Rp "$tmp/$p" "$HOME/$p"
              echo "private-state: ~/$p restauré"
            elif ! diff -rq -x .DS_Store "$tmp/$p" "$HOME/$p" > /dev/null; then
              echo "private-state: ~/$p a changé, lancer « private-state save »" >&2
            fi
          done
          ;;

        *)
          echo "usage : private-state save | sync" >&2
          exit 2
          ;;
      esac
    '';
  };
in
{
  home.packages = [ privateState ];

  sops.secrets."private-state" = {
    sopsFile = "${inputs.nix-private}/${archive}";
    format = "binary";
  };

  home.activation.privateState = lib.hm.dag.entryAfter [ "writeBoundary" "sops-nix" ] ''
    run ${privateState}/bin/private-state sync
  '';
}
