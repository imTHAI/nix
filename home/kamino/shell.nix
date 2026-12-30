{ ... }: {
  programs.zsh = {
    profileExtra = ''
      typeset -U path
      path=(/etc/profiles/per-user/$USER/bin /run/current-system/sw/bin $HOME/Applications/bin /opt/homebrew/bin /opt/homebrew/sbin $HOME/.local/bin $path)
    '';
    history.path = "$HOME/.zsh_history";
    shellAliases = {
      # Route all manual `claude` invocations through claude-bypass so
      # --dangerously-skip-permissions is always injected (see claude.nix).
      claude  = "$HOME/.local/bin/claude-bypass";
      nixup   = "_nixupdate kamino darwin-rebuild";
      nixrb   = "_nixrebuild kamino darwin-rebuild";
      # Pas de GC automatique configurée (nix.gc retiré lors de la migration
      # Determinate, jamais restauré) — -d supprime aussi les vieilles
      # générations système/darwin-rebuild, pas seulement le profil user.
      nixgc   = "sudo nix-collect-garbage -d && sudo nix store optimise && brew cleanup --prune=all";
      # nix flake archive prefetches inputs as the user: the sudo'd rebuild would
      # otherwise fetch git+ssh inputs (nix-private) as root, whose ssh has no key.
      nixpull = "cd ~/.config/nix && git pull && nix flake archive && sudo darwin-rebuild switch --flake ~/.config/nix#kamino";
      cdd        = "cd $HOME/Downloads";
      cdm        = "cd $HOME/media";
      cddu       = "cd $HOME/downloads_unraid";
      reloaddns  = "dscacheutil -flushcache && sudo killall -HUP mDNSResponder";
      macos_sign = "xattr -cr";
      copyssh    = "pbcopy < $HOME/.ssh/id_ed25519.pub";
      shrug      = "echo '¯\\_(ツ)_/¯' | pbcopy";
      lldot      = "ls -ld .*(D)";
      dl         = "aria2c -x4 --dir=$HOME/Downloads";
      ogg2m4a    = "audio_convert ogg";
      flac2m4a   = "audio_convert flac";
      sync_photoslib         = "rsync -avh --progress --exclude='.DS_Store' --delete $HOME/Pictures/Photos\\ Library.photoslibrary coruscant:/mnt/user/backups/";
      sync_photoslib_archive = "rsync -avh --progress --exclude='.DS_Store' --delete /Volumes/TB_500Go/Images/Archives.photoslibrary coruscant:/mnt/user/backups/";
      sync_calibre_down = "rsync -avh --progress --exclude='.DS_Store' --delete coruscant:/mnt/user/media/books/Librairie\\ Calibre /Volumes/TB_500Go/";
      sync_bin       = "rsync -avh --progress --exclude='.DS_Store' --delete $HOME/Applications/bin coruscant:/mnt/user/backups/";
      sync_homedir   = "rsync -vah -e ssh --exclude=\".git\" --exclude=\".venv\" --exclude=\".DS_Store\" --exclude=\"Survivalisme\" --exclude=\"Family_Media_Library\" --delete coruscant:/mnt/user/homedir-pbear/ \"$HOME/Library/Mobile Documents/com~apple~CloudDocs/Backups/homedir-pbear/\"";
    };
    initContent = ''
      if command -v vivid >/dev/null; then
        export LS_COLORS="$(vivid generate molokai)"
      fi
      audio_convert() {
        local ext=$1
        find . -name "*.$ext" -type f -exec sh -c '
          mkdir -p output
          basename_file=$(basename "$1" .'"$ext"')
          clean_name=$(echo "$basename_file" | sed "s/^[0-9]\{1,2\}\. //")
          ffmpeg -i "$1" -vn -c:a alac -f mp4 "output/''${clean_name}.m4a"
        ' _ {} \;
      }
      # Replaces a plain rsync alias. Bindery and CWA add books straight to coruscant, so
      # kamino is no longer the only writer and --delete would drop what it has not pulled yet.
      sync_calibre() {
        local lib="/Volumes/TB_500Go/Librairie Calibre"
        local remote="/mnt/user/media/books/Librairie Calibre"
        local sql="select uuid, last_modified, id, replace(title, char(10), ' ') from books;"
        local force=0 here there lost
        if [[ "$1" == "--force" ]]; then force=1; shift; fi

        # Not covered by --force: metadata.db may be mid-write while Calibre runs.
        if pgrep -xq calibre; then
          echo "sync_calibre : Calibre est ouvert, ferme-le d'abord." >&2
          return 1
        fi

        if (( ! force )); then
          # immutable=1 ignores the WAL, and mode=ro cannot open a WAL database once
          # Calibre has removed its -shm on exit.
          if [[ -s "$lib/metadata.db-wal" ]]; then
            echo "sync_calibre : écritures en attente dans la base, ouvre puis referme Calibre." >&2
            return 1
          fi
          here=$(sqlite3 "file:''${lib// /%20}/metadata.db?immutable=1" "$sql") || here=""
          there=$(ssh coruscant "sqlite3 -readonly 'file:''${remote// /%20}/metadata.db?mode=ro'" <<< "$sql") || there=""
          # An unreadable index must block the sync, not pass for "nothing to lose".
          if [[ -z "$here" || -z "$there" ]]; then
            echo "sync_calibre : comparaison impossible, rien n'a été envoyé." >&2
            return 1
          fi
          lost=$(awk -F'|' '
            NR == FNR { seen[$1] = $2; next }
            !($1 in seen) { print "  absent de kamino : " $4 " (" $3 ")"; next }
            ($2 "") > (seen[$1] "") { print "  plus récent sur coruscant : " $4 " (" $3 ")" }
          ' <(print -r -- "$here") <(print -r -- "$there"))
          if [[ -n "$lost" ]]; then
            echo "sync_calibre : ces livres seraient supprimés ou écrasés sur coruscant :" >&2
            print -r -- "$lost" >&2
            echo "Lance sync_calibre_down pour les récupérer, ou sync_calibre --force pour passer outre." >&2
            return 1
          fi
        fi

        rsync -avh --progress --exclude='.DS_Store' --delete "$lib" coruscant:/mnt/user/media/books/ "$@"
      }
      heic2jpg() {
        local input_path="$(realpath "$1")"
        local output_path="''${input_path%.*}.jpg"
        sips -s format jpeg "$input_path" --out "$output_path"
      }
      rdw() {
        if [[ -z "$1" ]]; then
          echo "Usage: rdw <domaine.ext>" >&2
          return 1
        fi

        local out
        if out=$(rdap "$1" 2>&1); then
          print -r -- "$out"
          return 0
        fi

        # rdap exits 1 for both "no server for this TLD" and "domain not found", only
        # the message tells them apart. A 404 is an authoritative answer, so WHOIS
        # would add nothing. Matching on the text depends on the rdap client's wording.
        if [[ "$out" == *"returned 404"* ]]; then
          echo "RDAP: domaine introuvable (probablement libre, à confirmer chez un registrar)" >&2
          return 1
        fi

        echo "RDAP indisponible, bascule sur WHOIS..." >&2
        whois "$1"
      }
    '';
  };
}
