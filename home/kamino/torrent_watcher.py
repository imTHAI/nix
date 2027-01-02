"""
Move the .torrent files that land in ~/Downloads to the watch folder of the torrent
client, on the Unraid `downloads` share.

Kept running by the launchd agent `torrentwatcher`, packaged by
home/kamino/torrent-watcher.nix. The share itself is mounted by mount_smb.py.
"""

import logging
import shutil
import subprocess
import sys
import threading
from collections import Counter
from collections.abc import Iterator
from pathlib import Path

from watchdog.events import FileSystemEvent, FileSystemEventHandler
from watchdog.observers import Observer

SOURCE = Path.home() / "Downloads"
SHARE = Path.home() / "downloads_unraid"
TARGET = SHARE / "torrents" / "watch"

RETRY_SECONDS = 5
# The browser may hold a lock for a few seconds after the file shows up, so only a
# failure that lasts (6 x 5 s) is worth a notification.
ATTEMPTS_BEFORE_ALERT = 6

# The texts are passed as arguments, never pasted into the script: file names come
# from the web, and a quote in one of them would let it run arbitrary AppleScript.
NOTIFY_SCRIPT = """
on run argv
    display notification (item 1 of argv) with title "Torrent Watcher" ¬
        subtitle (item 2 of argv) sound name (item 3 of argv)
end run
"""


def notify(message: str, subtitle: str, sound: str = "Glass") -> None:
    subprocess.run(
        ["/usr/bin/osascript", "-e", NOTIFY_SCRIPT, message, subtitle, sound],
        check=False,
    )


class WakeOnTorrent(FileSystemEventHandler):
    """Only wakes the main loop: moving files from a single thread avoids races."""

    def __init__(self, wake: threading.Event) -> None:
        self.wake = wake

    def on_any_event(self, event: FileSystemEvent) -> None:
        # dest_path matters too: browsers download under a temporary name, then rename.
        if any(str(p).endswith(".torrent") for p in (event.src_path, event.dest_path)):
            self.wake.set()


def pending_torrents() -> Iterator[Path]:
    # iterdir() rather than glob(): glob() silently returns nothing when macOS denies
    # access to ~/Downloads, iterdir() raises and leaves a trace in the log.
    for path in SOURCE.iterdir():
        # Firefox reserves the final name with an empty file, then renames its .part
        # over it ~100 ms later. Moving the placeholder sends an empty torrent to the
        # client, and unlink() may delete the real file if the rename lands in between.
        # The rename raises its own event, so skipping it here loses nothing.
        if path.suffix == ".torrent" and path.is_file() and path.stat().st_size > 0:
            yield path


def move(torrent: Path) -> None:
    # Without the share, the folders below would be created on the local disk and the
    # torrent would end up hidden under the next mount.
    if not SHARE.is_mount():
        raise OSError(f"{SHARE} n'est pas monté")
    TARGET.mkdir(parents=True, exist_ok=True)
    # Data only: the SMB server rejects the macOS xattrs (com.apple.macl,
    # com.apple.provenance) that shutil.move() and copy2() try to carry over.
    shutil.copyfile(torrent, TARGET / torrent.name)
    torrent.unlink()


def move_pending(failures: Counter[str]) -> bool:
    """Return True when at least one torrent has to be retried."""
    retry = False
    for torrent in list(pending_torrents()):
        name = torrent.name
        try:
            move(torrent)
        except OSError as e:
            retry = True
            failures[name] += 1
            if failures[name] == ATTEMPTS_BEFORE_ALERT:
                logging.error("%s en attente : %s", name, e)
                notify(f"{name} : {e}", "Torrent en attente", "Basso")
        else:
            del failures[name]
            logging.info("Déplacé : %s", name)
            notify(name, "Torrent déplacé")
    return retry


def main() -> None:
    # stdout, so that the agent's error log only holds tracebacks.
    logging.basicConfig(
        level=logging.INFO,
        format="%(asctime)s - %(levelname)s - %(message)s",
        stream=sys.stdout,
    )

    wake = threading.Event()
    observer = Observer()
    observer.schedule(WakeOnTorrent(wake), str(SOURCE), recursive=False)
    observer.start()
    logging.info("Surveillance de %s", SOURCE)
    notify("Surveillance démarrée", "Service actif")

    failures: Counter[str] = Counter()
    while True:
        # Cleared before the scan: a file that lands during it triggers another one.
        wake.clear()
        retry = move_pending(failures)
        wake.wait(RETRY_SECONDS if retry else None)


if __name__ == "__main__":
    try:
        main()
    except KeyboardInterrupt:
        print()
        sys.exit(0)
