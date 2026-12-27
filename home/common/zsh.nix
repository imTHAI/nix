{ pkgs, lib, ... }: {
  programs.zsh = {
    enable = true;
    history = {
      size   = 10000;
      save   = 10000;
      share  = true;
    };
    plugins = [
      { name = "zsh-autosuggestions";     src = pkgs.zsh-autosuggestions;     file = "share/zsh-autosuggestions/zsh-autosuggestions.zsh"; }
      { name = "zsh-syntax-highlighting"; src = pkgs.zsh-syntax-highlighting; file = "share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh"; }
    ];
    initContent = lib.mkMerge [
      ''
        export LANG="fr_FR.UTF-8"
        export LC_ALL="fr_FR.UTF-8"
        export SOPS_AGE_KEY_FILE="$HOME/.config/sops/age/keys.txt"
        autoload -Uz up-line-or-beginning-search
        autoload -Uz down-line-or-beginning-search
        zle -N up-line-or-beginning-search
        zle -N down-line-or-beginning-search
        bindkey '^[[A' up-line-or-beginning-search
        bindkey '^[[B' down-line-or-beginning-search
        autoload -Uz compinit && compinit
        zstyle ':completion:*' menu select
        gitsync() {
          local branch=$(git rev-parse --abbrev-ref HEAD)
          echo "🚀 Forçage du local vers origin/$branch..."
          git add -A
          git commit -m "sync: manual force"
          git push origin "$branch" --force
        }
        gitrestore() {
          local branch=$(git rev-parse --abbrev-ref HEAD)
          echo "📥 Récupération forcée de origin/$branch..."
          git fetch origin
          git reset --hard origin/"$branch"
          git clean -fd
        }
        # Rebuild Nix avec prompt de commit
        # Usage: _nixrebuild <host> <darwin-rebuild|nixos-rebuild>
        _nixrebuild() {
          local host=$1
          local cmd=$2
          cd ~/.config/nix || return 1
          git add -A
          if ! git diff --cached --quiet; then
            local msg
            read "msg?Message de commit [chore: rebuild]: "
            : ''${msg:=chore: rebuild}
            # Abort on a failed commit (e.g. SSH signing key missing): rebuilding
            # anyway leaves a dirty tree and the final push silently sends nothing.
            git commit -m "$msg" || return 1
          fi
          # Another host may have pushed in the meantime (nixup on jakku commits
          # flake.lock): rebase first so the build uses that lock and the final
          # push is not rejected after a successful switch. Abort on conflict.
          # fetch and rebase are split because only the conflict is fatal: when
          # GitHub is unreachable, the locked inputs are usually in the store
          # already and the rebuild can run on the local lock. ConnectTimeout
          # avoids waiting for the much longer TCP timeout in that case.
          if GIT_SSH_COMMAND="ssh -o ConnectTimeout=10" git fetch; then
            git rebase || return 1
          else
            echo "git fetch en échec : rebuild sur le lock local, push à refaire au prochain nixrb" >&2
          fi
          # Prefetch flake inputs as the user: the sudo'd rebuild would otherwise
          # fetch git+ssh inputs (nix-private) as root, whose ssh has no key.
          nix flake archive || return 1
          sudo $cmd switch --flake ~/.config/nix#$host || return 1
          git push
        }
        # Update flake puis rebuild
        _nixupdate() {
          local host=$1
          local cmd=$2
          cd ~/.config/nix || return 1
          # Pull before updating: a lock pushed by another host would otherwise
          # conflict with the fresh one. --autostash because uncommitted edits
          # are allowed here (only flake.lock gets committed).
          git pull --rebase --autostash || return 1
          nix flake update
          git add flake.lock
          # Skip when the lock didn't change (git commit would exit 1 on an
          # empty commit); abort when the commit itself fails, same rationale
          # as _nixrebuild.
          if ! git diff --cached --quiet; then
            git commit -m "chore: flake update" || return 1
          fi
          # Same prefetch rationale as _nixrebuild above.
          nix flake archive || return 1
          sudo $cmd switch --flake ~/.config/nix#$host || return 1
          git push
        }
      ''
      # mkAfter ensures this runs after programs.direnv injects `eval "$(direnv hook zsh)"`,
      # overriding _direnv_hook to suppress the verbose "export +AR +AS..." stderr.
      (lib.mkAfter ''
        _direnv_hook() {
          trap -- "" SIGINT
          eval "$("${pkgs.direnv}/bin/direnv" export zsh 2>/dev/null)"
          trap - SIGINT
        }
      '')
    ];
    shellAliases = {
      reloadshell = "source $HOME/.zshrc";
      mkpy        = "nix flake init --template ~/.config/nix#python && direnv allow";
      ytdl        = ''yt-dlp -f "bv*[height=1080][ext=mp4][vcodec^=avc1]+ba[ext=m4a]/bestvideo[height=1080][vcodec^=avc1]+bestaudio[ext=m4a]/best[ext=mp4]"'';
      # Claude without permission prompts, for heavy work sessions
      claudex     = "claude --dangerously-skip-permissions";
    };
  };
}
