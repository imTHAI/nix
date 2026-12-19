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
      sync_calibre      = "rsync -avh --progress --exclude='.DS_Store' --delete /Volumes/TB_500Go/Librairie\\ Calibre coruscant:/mnt/user/media/books/";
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
      # OpenCanary summary over the last N hours (default 24). The honeypot (10.0.2.32,
      # reached from the WAN through the "Port ssh trapped" forward) writes JSON lines to
      # a RotatingFileHandler on the appdata share; the glob also picks up rotated files.
      # Internal sources are the real signal (lateral movement): HA already pushes those
      # live through the opencanary webhook automation, this is for the internet noise.
      # -R + fromjson? skips non-JSON lines; the cutoff is computed in jq because GNU and
      # BSD date disagree on relative dates and both can be first in PATH here.
      # Countries come from ip-api.com's batch endpoint (no key, 100 IPs per call, the
      # free tier is HTTP only). It runs between two jq passes over the same log, so the
      # prelude computing $e and $top is shared. A lookup failure only blanks the column.
      canary() {
        local hours=''${1:-24} log top geo
        log=$(ssh coruscant 'cat /mnt/user/appdata/opencanary/opencanary.log*') || return
        local prelude='
          def private: test("^(10\\.|192\\.168\\.|172\\.(1[6-9]|2[0-9]|3[01])\\.)");
          (now - $hours * 3600 | strflocaltime("%Y-%m-%d %H:%M:%S")) as $since
          | [inputs | fromjson? | select((.src_host // "") != "" and .local_time_adjusted >= $since)] as $e
          | ($e | group_by(.src_host) | map({ip: .[0].src_host, n: length}) | sort_by(-.n) | .[:10]) as $top
        '
        top=$(print -r -- "$log" | jq -ncR --argjson hours "$hours" "$prelude"' | $top | map(.ip)')
        # Without pipefail a curl failure surfaces as empty output, hence the fallback.
        geo=$(curl -sf --max-time 5 -d "$top" 'http://ip-api.com/batch?fields=query,country&lang=fr' |
          jq -c 'map({(.query): .country}) | add // {}' 2>/dev/null)
        [[ -n "$geo" ]] || geo='{}'
        print -r -- "$log" |
          jq -nrR --argjson hours "$hours" --argjson geo "$geo" "$prelude"'
            | ($e | map(select(.logdata.USERNAME))) as $auth
            | "Depuis \($since) (\($hours)h)",
              "Connexions : \($e | map(select(.logtype == 4000 or .logtype == 2000)) | length)   Tentatives de login : \($auth | length)",
              "Sources internes : \($e | map(.src_host | select(private)) | unique | join(", ") | if . == "" then "aucune" else . end)",
              "",
              "Top IP :",
              # Padding to 16 keeps the country column aligned for any IPv4 address.
              ($top[] | "  \(.n)\t\(.ip + " " * (16 - (.ip | length)))\(if .ip | private then "réseau local" else $geo[.ip] // "?" end)"),
              "",
              "Top identifiants (user / mot de passe) :",
              ($auth | group_by([.logdata.USERNAME, .logdata.PASSWORD]) | map({k: "\(.[0].logdata.USERNAME) / \(.[0].logdata.PASSWORD // "")", n: length}) | sort_by(-.n) | .[:15][] | "  \(.n)\t\(.k)")
          '
      }
    '';
  };
}
