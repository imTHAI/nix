{ pkgs, ... }:
let
  # Claude works on SaaS projects inside the jakku VM; git (pushed to GitHub)
  # is the only backup there. jpull brings a project back to kamino on demand
  # so it can be worked on locally and lands under Time Machine again.
  jpull = pkgs.writeShellApplication {
    name = "jpull";
    runtimeInputs = with pkgs; [ git rsync coreutils gnugrep gnused ];
    text = ''
      set -euo pipefail

      remote_host="jakku"
      remote_root="Projects"            # relative to the remote $HOME
      local_root="$HOME/Projects"

      # Apple's ssh, not nixpkgs openssh: ~/.ssh/config sets UseKeychain, an
      # Apple-only option that nixpkgs ssh rejects as a fatal config error.
      # git and rsync spawn ssh themselves, so they are pinned too.
      ssh_bin="/usr/bin/ssh"
      export GIT_SSH_COMMAND="$ssh_bin"
      export RSYNC_RSH="$ssh_bin"

      if [ $# -ne 1 ]; then
        echo "Usage: jpull <project>" >&2
        exit 2
      fi
      project="$1"
      remote_path="$remote_root/$project"
      local_path="$local_root/$project"

      # Single quoting for the remote shell: project names are plain dir names,
      # but printf %q keeps a stray space from splitting the ssh command line.
      # shellcheck disable=SC2029  # client-side expansion is the point
      rgit() { "$ssh_bin" "$remote_host" "git -C $(printf '%q' "$remote_path") $*"; }

      # Lives in .git so it is never tracked nor synced.
      state_file="$local_path/.git/jpull-wip"

      # Content hash of every uncommitted path (staged, modified, deleted,
      # untracked non-ignored). Must run from the repo root.
      wip_fingerprint() {
        { git diff --cached --name-only; git ls-files -m -o --exclude-standard; } \
          | sort -u | while IFS= read -r f; do
              if [ -e "$f" ]; then sha256sum -- "$f"; else echo "deleted  $f"; fi
            done
      }

      branch="$(rgit rev-parse --abbrev-ref HEAD)"
      if [ "$branch" = "HEAD" ]; then
        echo "jpull: $project is on a detached HEAD on $remote_host, aborting" >&2
        exit 1
      fi

      if [ ! -d "$local_path/.git" ]; then
        # Clone from jakku rather than GitHub: picks up commits Claude has not
        # pushed yet. The remote is named "jakku" so "origin" stays free for
        # the GitHub URL, added right after.
        git clone -o jakku "$remote_host:$remote_path" "$local_path"
        origin_url="$(rgit remote get-url origin 2>/dev/null || true)"
        if [ -n "$origin_url" ]; then
          git -C "$local_path" remote add origin "$origin_url"
          git -C "$local_path" fetch -q origin || true
        fi
        git -C "$local_path" switch -q "$branch"
      else
        cd "$local_path"
        # A dirty tree is expected after a previous jpull: it holds the WIP
        # copied from jakku. If it still matches the fingerprint recorded at
        # that time, nothing was edited here and it can be replaced. Anything
        # else is local work that the rsync below would overwrite.
        stashed=""
        if [ -n "$(git status --porcelain)" ]; then
          if [ -f "$state_file" ] && [ "$(wip_fingerprint)" = "$(cat "$state_file")" ]; then
            # Stash rather than discard, so a failure further down (diverged
            # branch, network) leaves the previous WIP recoverable.
            git stash push -q -u -m "jpull: previous jakku WIP"
            stashed=1
          else
            echo "jpull: $local_path has local uncommitted changes, commit or stash them first" >&2
            git status --short >&2
            exit 1
          fi
        fi

        if git remote get-url jakku >/dev/null 2>&1; then
          git remote set-url jakku "$remote_host:$remote_path"
        else
          git remote add jakku "$remote_host:$remote_path"
        fi
        git fetch -q jakku

        if git show-ref --verify -q "refs/heads/$branch"; then
          git switch -q "$branch"
          # ff-only: a divergence means work was committed on both machines,
          # which needs a human decision (rebase/merge), not a sync script.
          if ! git merge -q --ff-only "jakku/$branch"; then
            echo "jpull: local $branch has diverged from jakku/$branch, resolve manually" >&2
            exit 1
          fi
        else
          git switch -q --no-track -c "$branch" "jakku/$branch"
          # Prefer tracking GitHub so a plain `git push` goes there, not to the VM.
          if git show-ref --verify -q "refs/remotes/origin/$branch"; then
            git branch -q --set-upstream-to "origin/$branch"
          fi
        fi
      fi

      # Uncommitted work on jakku: modified tracked files + untracked files not
      # covered by .gitignore. Honouring .gitignore is what keeps node_modules,
      # .venv and build outputs out of the transfer.
      wip="$(rgit ls-files -m -o --exclude-standard | sort -u)"

      # Ignored files are skipped above, so secrets (.env, .env.local, ...) are
      # picked up separately. --directory collapses ignored dirs into a single
      # entry, otherwise every file under node_modules would be listed.
      envs="$(rgit ls-files -o -i --exclude-standard --directory | grep -E '(^|/)\.env[^/]*$' || true)"

      if [ -n "$wip" ]; then
        echo "jpull: uncommitted files from $remote_host:"
        # --ignore-missing-args: `ls-files -m` also lists tracked files deleted
        # on jakku, which do not exist on the source side.
        printf '%s\n' "$wip" | rsync -a --itemize-changes --ignore-missing-args \
          --files-from=- "$remote_host:$remote_path/" "$local_path/"

        deleted="$(rgit ls-files -d)"
        if [ -n "$deleted" ]; then
          echo "jpull: deleted on $remote_host but not committed (left untouched here):"
          printf '%s\n' "$deleted" | sed 's/^/  /'
        fi
      fi

      if [ -n "$envs" ]; then
        echo "jpull: env files from $remote_host:"
        # --update: never clobber a local .env edited more recently. Not used
        # for the WIP list since a fresh checkout gives tracked files a newer
        # mtime than their jakku counterparts, which would skip them all.
        printf '%s\n' "$envs" | rsync -a --update --itemize-changes \
          --files-from=- "$remote_host:$remote_path/" "$local_path/"
      fi

      cd "$local_path"
      wip_fingerprint > "$state_file"
      if [ -n "''${stashed:-}" ]; then
        git stash drop -q
      fi

      echo "jpull: $project synced on branch $branch"
    '';
  };
in
{
  home.packages = [ jpull ];
}
