(*
    DEVONthink: unattended counterpart of backup-database.applescript, run weekly by
    the dt-backup launchd agent (home/kamino/devonthink-backup.nix).

    Same export, staging path, tags and retention as the manual script, so both feed
    the same snapshot history. Differences: it covers a fixed list of databases, never
    opens a dialog, and reports failures through an external command.

    Arguments: <dt-restic> <alert command> <database UUID> <label> [<UUID> <label> ...]
    Labels only name a database in messages when it is not open.

    launchd runs /usr/bin/osascript as the job itself (home-manager's /bin/sh wrapper
    execs into it), not a script from the Nix store: macOS ties the permission to
    control DEVONthink to the job's main executable. A store path changes with updates
    and would bring the prompt back at 04:30, with nobody to answer it.
*)

property stagingRoot : "Library/Caches/dt-restic-export"
property retention : "--keep-daily 14 --keep-weekly 8 --keep-monthly 12"

on run argv
	set resticBin to quoted form of (item 1 of argv)
	set alertBin to quoted form of (item 2 of argv)

	-- Keeps the scheduled 04:28 wake going until the backup is done. If the job starts
	-- during a brief maintenance wake (DarkWake) instead, macOS ignores idle-sleep
	-- assertions (-i); -s is the one meant to hold there, on AC power only. $PPID is
	-- this osascript process, so both end with it whatever the outcome.
	do shell script "/usr/bin/caffeinate -is -w $PPID >/dev/null 2>&1 &"

	set failures to {}
	repeat with i from 3 to (count of argv) by 2
		set dbLabel to item (i + 1) of argv
		try
			logLine(dbLabel & ": " & backUp(item i of argv, resticBin))
		on error errMsg
			-- One database failing must not cost the others their backup.
			set end of failures to dbLabel & " : " & errMsg
			logLine(dbLabel & ": FAILED: " & errMsg)
		end try
	end repeat

	try
		do shell script resticBin & " prune --quiet 2>&1"
	on error errMsg
		set end of failures to "prune : " & errMsg
		logLine("prune: FAILED: " & errMsg)
	end try

	if failures is not {} then
		set AppleScript's text item delimiters to linefeed
		set report to failures as text
		set AppleScript's text item delimiters to ""
		do shell script alertBin & " " & quoted form of report
		-- Non-zero exit status, visible in `launchctl print`.
		error report number 1
	end if
end run

on backUp(dbUUID, resticBin)
	set exportFolder to missing value
	try
		-- Exports of large databases outlast the default 2-minute Apple Event timeout.
		with timeout of 7200 seconds
			tell application id "DNtp"
				set db to get database with uuid dbUUID
				if db is missing value then error "base non ouverte dans DEVONthink"
				set dbName to name of db
				set isGlobalInbox to (dbUUID is (uuid of inbox))
				set skipUUIDs to {}
				try
					set end of skipUUIDs to uuid of (trash group of db)
				end try
				try
					set end of skipUUIDs to uuid of (tags group of db)
				end try

				-- Indexed loops: `repeat with x in` yields references, and dereferencing
				-- them with `contents of` clashes with DEVONthink's own `content` class.
				set topItems to children of (root of db)
				set exportItems to {}
				repeat with n from 1 to count of topItems
					set anItem to item n of topItems
					if (uuid of anItem) is not in skipUUIDs and (type of anItem) is not smart group then set end of exportItems to anItem
				end repeat
			end tell

			if exportItems is {} then
				-- Normal for the global inbox once everything is filed, suspicious elsewhere.
				if isGlobalInbox then return "empty, skipped"
				error "aucun élément à exporter"
			end if

			set exportFolder to (POSIX path of (path to home folder)) & stagingRoot & "/" & dbName
			do shell script "rm -rf " & quoted form of exportFolder & " && mkdir -p " & quoted form of exportFolder

			tell application id "DNtp"
				repeat with n from 1 to count of exportItems
					set anItem to item n of exportItems
					-- export signals some failures by returning missing value, not by raising.
					if (export record anItem to exportFolder) is missing value then error "export impossible : " & (name of anItem)
				end repeat
			end tell

			set fileCount to (do shell script "find " & quoted form of exportFolder & " -type f ! -name DEVONtech_storage | wc -l | tr -d ' '") as integer
			if fileCount = 0 then error "export vide"

			set tagArg to " --tag " & quoted form of dbName
			do shell script resticBin & " backup --quiet --host kamino --no-scan" & tagArg & " " & quoted form of exportFolder & " 2>&1"
			do shell script resticBin & " forget --quiet --host kamino" & tagArg & " " & retention & " 2>&1"
		end timeout
		discard(exportFolder)
		return (fileCount as text) & " files sent"
	on error errMsg number errNum
		-- Personnel lives in an encrypted disk image: its export must not stay on disk
		-- in clear text, even to help debugging.
		discard(exportFolder)
		error errMsg number errNum
	end try
end backUp

on discard(exportFolder)
	if exportFolder is not missing value then do shell script "rm -rf " & quoted form of exportFolder
end discard

on logLine(message)
	log (do shell script "date '+%F %T'") & " " & message
end logLine
