{ pkgs, ... }:
# Little Snitch rules for Nix binaries pin an exact /nix/store path, and the
# ad-hoc signature of those binaries gives no stable code ID either, so each
# rebuild of gh, curl, lima... orphans its rules. On every activation the
# current rule set is exported, stale store paths are rewritten to the new
# generation (see littlesnitch-remap.py), and the result is restored.
#
# It runs in preActivation, before /etc/profiles and /run/current-system are
# switched: as postActivation it left a ~30 s window where agents already ran
# the new gh/uv/node with no matching rule and each one raised an alert.
# $systemConfig already names the new generation at that point.
#
# Requires Little Snitch > Settings > Security > "Allow access via Terminal";
# without it export-model fails and the step is skipped with a warning.
let
  remap = ./littlesnitch-remap.py;
in
{
  system.activationScripts.preActivation.text = ''
    (
      lsctl="/Applications/Little Snitch.app/Contents/Components/littlesnitch"
      dir=/var/db/littlesnitch-remap

      if [ -x "$lsctl" ]; then
        mkdir -p "$dir"
        chmod 700 "$dir"
        ts=$(date +%Y%m%d-%H%M%S)
        # The export doubles as the backup to roll back with
        # `sudo littlesnitch restore-model -t <file>`.
        if timeout 60 "$lsctl" export-model "$dir/model-$ts.json" </dev/null >/dev/null 2>&1; then
          rc=0
          ${pkgs.python3}/bin/python3 -I ${remap} \
            --model "$dir/model-$ts.json" \
            --root "$systemConfig" \
            --root /nix/var/nix/profiles/default \
            --out "$dir/remapped-$ts.json" >/dev/null || rc=$?
          if [ "$rc" -eq 0 ]; then
            echo "Little Snitch: remapping rules to the new Nix store paths..." >&2
            # -t keeps Terminal access enabled even if the model says
            # otherwise, or the next activation could not export again.
            timeout 60 "$lsctl" restore-model -t "$dir/remapped-$ts.json" </dev/null >/dev/null \
              || echo "Little Snitch: restore-model failed, rules unchanged" >&2
          elif [ "$rc" -ne 3 ]; then
            echo "Little Snitch: remap script failed (exit $rc), rules unchanged" >&2
          fi
          rm -f "$dir/remapped-$ts.json"
          # Keep the 10 most recent backups. The timestamp in the name sorts
          # lexically, so no mtime lookup is needed.
          find "$dir" -name 'model-*.json' | sort -r | tail -n +11 | xargs rm -f
        else
          rm -f "$dir/model-$ts.json"
          echo "Little Snitch: export-model failed (Terminal access disabled?), rules not remapped" >&2
        fi
      fi
    ) || true
  '';
}
