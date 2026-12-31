{ config, pkgs, ... }:
let
  projectDir = "/Users/pbear/Projects/listcrush";
  # On coruscant, deliberately not a local path: a dump sitting on the same disk
  # as nothing else protects against exactly one failure mode (a bad DELETE) and
  # none of the others. Written over SSH because the `backups` share is not
  # exported over SMB; it also removes the dependency on the mount-smb agent,
  # whose missing mount made the 2026-12-27 run abort.
  destDir = "/mnt/user/backups/listcrush";
  keepDays = 30;
  # Declared in default.nix.
  webhookFile = config.sops.secrets."discord_webhook_url".path;

  backupScript = pkgs.writeShellApplication {
    name = "listcrush-backup";
    runtimeInputs = with pkgs; [ supabase-cli gzip coreutils xxd curl jq ];
    text = ''
      set -euo pipefail

      # Keeps the 04:28 wake (hosts/kamino/default.nix) going until the dump is done.
      # Without that wake, launchd starts the job during a maintenance wake (DarkWake)
      # of about 30 s: on 2026-12-31 the Mac went back to sleep mid-dump and the server
      # dropped the connection. macOS ignores idle-sleep assertions (-i) in DarkWake;
      # -s is the one meant to hold there, on AC power only. Both end with this script.
      /usr/bin/caffeinate -is -w $$ &

      DEST="${destDir}"
      STAMP="$(date +%Y-%m-%d)"

      # Apple's ssh, not nixpkgs': ~/.ssh/config uses UseKeychain, which the
      # latter rejects as a bad option. BatchMode fails instead of prompting,
      # since nobody is there to answer at 04:30.
      remote() { /usr/bin/ssh -o BatchMode=yes -o ConnectTimeout=20 coruscant "$@"; }

      WORK="$(mktemp -d)"
      stop_colima=false

      # Only failures are reported. An alert that cannot be sent must not change
      # the exit status nor prevent the cleanup, hence the `||`.
      notify_failure() {
        jq -n --arg d "Dump du $STAMP en échec (code $1). Détail : ~/Library/Logs/listcrush-backup.log" \
          '{embeds: [{title: "❌ Sauvegarde listcrush en échec", description: $d, color: 15158332}]}' |
          curl -fsS -m 20 --retry 3 -H "Content-Type: application/json" -d @- \
            "$(cat "${webhookFile}")" >/dev/null ||
          echo "listcrush-backup: Discord alert not sent" >&2
      }

      cleanup() {
        rc=$?
        rm -rf "$WORK"
        if [ "$rc" -ne 0 ]; then notify_failure "$rc"; fi
        if "$stop_colima"; then "$colima" stop; fi
      }
      trap cleanup EXIT

      # First, so an unreachable server fails before Colima is started. Mode 700:
      # the dumps hold user data in clear text.
      remote "mkdir -p '$DEST' && chmod 700 '$DEST'"

      # The CLI keeps its Management API token in the login keychain, which a
      # user LaunchAgent can read — so no second copy has to live in sops.
      # The stored format depends on the CLI version that ran `supabase login`:
      # older go-keyring builds base64-wrap it behind a marker prefix (handing
      # that to the CLI gets "Invalid access token format"), go-keyring >= 0.2.4
      # hex-encodes behind a different prefix, and current CLIs store it raw.
      # A re-login on 2026-09-18 silently switched to the raw form and every
      # run since died on `base64 -d`, so accept all three.
      #
      # The item's ACL only trusts the binary that created it, so the first
      # read from /usr/bin/security raises a keychain dialog; at 04:30 nobody
      # answers it and the run fails. "Always Allow" once adds security(1) to
      # the ACL for good — it's an Apple-signed path, unlike a nix store path
      # that would change on every supabase-cli bump.
      raw="$(/usr/bin/security find-generic-password -s 'Supabase CLI' -a supabase -w)"
      case "$raw" in
        go-keyring-base64:*)  SUPABASE_ACCESS_TOKEN="$(printf '%s' "''${raw#go-keyring-base64:}" | base64 -d)" ;;
        go-keyring-encoded:*) SUPABASE_ACCESS_TOKEN="$(printf '%s' "''${raw#go-keyring-encoded:}" | xxd -r -p)" ;;
        *)                    SUPABASE_ACCESS_TOKEN="$raw" ;;
      esac
      export SUPABASE_ACCESS_TOKEN

      case "$SUPABASE_ACCESS_TOKEN" in
        sbp_*) ;;
        # Guards against the keyring format changing under us: without this the
        # CLI would fail three times and the run would look like a network
        # problem rather than a credential one.
        *) echo "listcrush-backup: keychain did not yield an sbp_ token" >&2; exit 1 ;;
      esac

      # `supabase db dump` runs pg_dump inside a container, so it needs a live
      # Docker daemon. Colima has no login agent (its VM costs ~2 GB of RAM
      # kept up for nothing), so this job is what brings it up: start on demand
      # and put it back down afterwards, unless it was already running.
      # DOCKER_HOST is explicit because launchd's environment doesn't carry the
      # docker context colima registers for interactive shells.
      colima=/run/current-system/sw/bin/colima
      if ! "$colima" status >/dev/null 2>&1; then
        stop_colima=true
        "$colima" start
      fi
      export DOCKER_HOST="unix://$HOME/.colima/default/docker.sock"

      # --linked resolves the project ref from supabase/.temp, so the dump has
      # to run from inside the repo.
      cd "${projectDir}"

      # Three dumps, per Supabase's own restore procedure: roles and schema are
      # nearly free, and while the schema is reproducible from the migrations in
      # git, that only holds as long as nothing was ever applied straight from
      # the dashboard. The schema dump is what catches that drift.
      for part in roles schema data; do
        case "$part" in
          roles)  flag="--role-only"   ;;
          schema) flag=""              ;;
          data)   flag="--data-only"   ;;
        esac

        # shellcheck disable=SC2086
        supabase db dump --linked $flag -f "$WORK/$part.sql"
        gzip -c "$WORK/$part.sql" | remote "cat > '$DEST/$STAMP-$part.sql.gz.partial'"
      done

      # Moved into place only once all three arrived intact: an interrupted run
      # must never truncate a good file, nor leave an incomplete set behind.
      remote "set -e; cd '$DEST'
        for part in roles schema data; do gzip -t < \"$STAMP-\$part.sql.gz.partial\"; done
        for part in roles schema data; do mv \"$STAMP-\$part.sql.gz.partial\" \"$STAMP-\$part.sql.gz\"; done"

      # Retention. -mtime is on the file, not the name, so a day the job didn't
      # run simply leaves an older file in place rather than shifting the window.
      remote "find '$DEST' -name '*.sql.gz' -type f -mtime +${toString keepDays} -delete
        find '$DEST' -name '*.partial' -type f -mtime +1 -delete"

      echo "listcrush-backup: $STAMP written to coruscant:$DEST"
      remote "du -sh '$DEST'"
    '';
  };
in {
  launchd.agents.listcrush-backup = {
    enable = true;
    config = {
      ProgramArguments = [ "${backupScript}/bin/listcrush-backup" ];
      # 04:30 daily. Not RunAtLoad: every login would spend a dump on data that
      # almost certainly hasn't changed since the last one.
      StartCalendarInterval = [{ Hour = 4; Minute = 30; }];
      StandardOutPath = "/Users/pbear/Library/Logs/listcrush-backup.log";
      StandardErrorPath = "/Users/pbear/Library/Logs/listcrush-backup.log";
    };
  };
}
