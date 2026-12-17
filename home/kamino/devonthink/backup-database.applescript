(*
    DEVONthink: encrypted backup of the WHOLE current database to coruscant.

    Managed by home-manager (home/kamino/devonthink-backup.nix): edit the source in
    the nix repo, not the compiled .scpt, which is overwritten on every activation.

    1. Exports every top-level item of the current database (no selection needed)
       as files and folders with DEVONtech_storage metadata. An export is a
       consistent copy of an open database, unlike copying the live package.
    2. Sends the export to the restic repository on coruscant via `dt-restic`.
       restic encrypts on kamino, deduplicates against earlier snapshots and only
       uploads what changed.
    3. Applies retention per database (tag = database name).

    Skipped on purpose:
      - Trash: deleted items do not belong in a backup.
      - Tags group: exporting it would write a second copy of every tagged file.
      - Top-level smart groups (nested ones export as empty folders, so harmless).

    Safety: nothing is sent and no snapshot is forgotten if the export reported
    errors or produced no file.
*)

property resticBin : "/etc/profiles/per-user/pbear/bin/dt-restic"
-- Same path on every run: restic finds the previous snapshot of an identical path
-- and skips re-reading unchanged files. A random temp dir would force a full rescan.
property stagingRoot : "Library/Caches/dt-restic-export"
property retention : "--keep-daily 14 --keep-weekly 8 --keep-monthly 12"

on run
	-- Exports of large databases take far longer than the default 2-minute Apple Event timeout.
	with timeout of 7200 seconds
		tell application id "DNtp"
			set db to current database
			set dbName to name of db
			set skipUUIDs to {}
			try
				set end of skipUUIDs to uuid of (trash group of db)
			end try
			try
				set end of skipUUIDs to uuid of (tags group of db)
			end try
			set topItems to children of (root of db)
		end tell

		set exportFolder to (POSIX path of (path to home folder)) & stagingRoot & "/" & dbName
		-- Start from an empty folder: leftovers from a previous run would otherwise be
		-- backed up as if they were still in the database.
		do shell script "rm -rf " & quoted form of exportFolder & " && mkdir -p " & quoted form of exportFolder

		set okCount to 0
		set errorList to {}
		tell application id "DNtp"
			repeat with anItem in topItems
				set itemName to name of anItem
				if (uuid of anItem) is not in skipUUIDs and (type of anItem) is not smart group then
					try
						export record anItem to exportFolder
						set okCount to okCount + 1
					on error errMsg
						set end of errorList to itemName & " : " & errMsg
					end try
				end if
			end repeat
		end tell
	end timeout

	set fileCount to (do shell script "find " & quoted form of exportFolder & " -type f ! -name DEVONtech_storage | wc -l | tr -d ' '") as integer

	if (count of errorList) > 0 or fileCount = 0 then
		set AppleScript's text item delimiters to return
		display dialog "❌ Export incomplet de « " & dbName & " », rien n'a été envoyé." & return & return & "Éléments exportés : " & okCount & ", fichiers : " & fileCount & return & (errorList as text) & return & return & "Export local conservé :" & return & exportFolder buttons {"OK"} default button 1 with icon stop
		return
	end if

	try
		with timeout of 7200 seconds
			set tagArg to " --tag " & quoted form of dbName
			-- --host pins snapshots to kamino whatever the machine's current hostname,
			-- so retention groups them together across renames.
			do shell script resticBin & " backup --host kamino --no-scan" & tagArg & " " & quoted form of exportFolder
			do shell script resticBin & " forget --host kamino" & tagArg & " " & retention & " --prune"
			set summary to do shell script resticBin & " snapshots --host kamino --latest 1 --compact" & tagArg & " | tail -n 3 | head -n 1"
			set repoSize to do shell script resticBin & " stats --mode raw-data --quiet | awk '/Total Size/ {print $3, $4}'"
		end timeout
		do shell script "rm -rf " & quoted form of exportFolder

		display dialog "✅ Sauvegarde chiffrée de « " & dbName & " » terminée." & return & return & "• Groupes exportés : " & okCount & return & "• Fichiers : " & fileCount & return & "• Snapshot : " & summary & return & "• Dépôt (toutes bases) : " & repoSize buttons {"OK"} default button 1 giving up after 15
	on error resticError
		display dialog "❌ Erreur restic :" & return & resticError & return & return & "Export local conservé :" & return & exportFolder buttons {"OK"} default button 1 with icon stop
	end try
end run
