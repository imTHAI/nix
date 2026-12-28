"""
Mount the Unraid SMB shares under $HOME.

Run by the launchd agent `mount-smb` at login, then every 30 minutes, so the shares
come back after a reboot or a network drop. Shares that are already mounted are left
alone, so reruns are harmless.

Packaged by home/kamino/mount-smb.nix, which fills in @HOST@.
"""

import logging
import re
import subprocess
import sys
import time
from pathlib import Path
from urllib.parse import quote

HOST = "@HOST@"
CREDENTIALS_FILE = Path.home() / ".ssh" / "smb_credentials"
SHARES: dict[str, Path] = {
    "downloads": Path.home() / "downloads_unraid",
    "homedir-pbear": Path.home() / "homedir-pbear",
    "media": Path.home() / "media",
}

# `mount` output: //user@host/share on /mount/point (smbfs, nodev, ...)
# The mount point runs up to the options because it may contain spaces.
SMB_MOUNT_LINE = re.compile(r"^//(?:[^@/]+@)?(?P<share>\S+) on (?P<path>.+) \(smbfs\b")


class MountError(Exception):
    """A share could not be mounted or unmounted."""


def read_credentials(path: Path) -> tuple[str, str]:
    entries: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        key, separator, value = line.strip().partition("=")
        if separator:
            entries[key] = value

    try:
        return entries["username"], entries["password"]
    except KeyError as e:
        raise ValueError(f"Identifiants incomplets dans {path} : {e} manquant") from e


def find_mount(share: str) -> Path | None:
    """Return where the share is currently mounted, whoever mounted it."""
    result = subprocess.run(["/sbin/mount"], capture_output=True, text=True, check=True)
    for line in result.stdout.splitlines():
        match = SMB_MOUNT_LINE.match(line)
        # Exact comparison: a substring test would confuse "media" with "media2".
        if match and match["share"] == f"{HOST}/{share}":
            return Path(match["path"])
    return None


def unmount(mount_point: Path) -> None:
    result = subprocess.run(
        ["/sbin/umount", str(mount_point)], capture_output=True, text=True
    )
    if result.returncode != 0:
        raise MountError(f"Démontage de {mount_point} : {result.stderr.strip()}")
    # Grace period before the same share is mounted again.
    time.sleep(1)


def ensure_mounted(share: str, mount_point: Path, username: str, password: str) -> None:
    if mount_point.is_mount():
        return

    # Two cases end up here: Finder mounted the share under /Volumes, which makes
    # mount_smbfs fail with EEXIST, or our own mount is dead (is_mount() returns
    # False when lstat fails).
    if current := find_mount(share):
        logging.info("%s déjà monté sur %s, démontage", share, current)
        unmount(current)

    mount_point.mkdir(parents=True, exist_ok=True)
    if any(mount_point.iterdir()):
        logging.warning(
            "%s contient des fichiers locaux, masqués par le montage", mount_point
        )

    logging.info("Montage de %s sur %s", share, mount_point)
    # Percent-encoding keeps a "@", "/" or ":" in the password from breaking the URL.
    secret = quote(password, safe="")
    url = f"//{quote(username, safe='')}:{secret}@{HOST}/{share}"
    # No check=True: CalledProcessError prints the whole command, password included.
    result = subprocess.run(
        ["/sbin/mount_smbfs", "-f", "0777", "-d", "0777", url, str(mount_point)],
        capture_output=True,
        text=True,
    )
    if result.returncode != 0:
        # mount_smbfs echoes the URL in its error message.
        error = result.stderr.strip().replace(secret, "****").replace(password, "****")
        raise MountError(f"Montage de {share} : {error}")
    logging.info("Montage réussi : %s", share)


def main() -> int:
    # stderr only: launchd already redirects it to ~/mount_smb.log, a FileHandler on
    # the same file would write every line twice.
    logging.basicConfig(
        level=logging.INFO, format="%(asctime)s - %(levelname)s - %(message)s"
    )

    try:
        username, password = read_credentials(CREDENTIALS_FILE)
    except (OSError, ValueError) as e:
        logging.error("%s", e)
        return 1

    exit_code = 0
    for share, mount_point in SHARES.items():
        # One unreachable share must not keep the others from being mounted.
        try:
            ensure_mounted(share, mount_point, username, password)
        except (MountError, OSError, subprocess.CalledProcessError) as e:
            logging.error("%s", e)
            exit_code = 1
    return exit_code


if __name__ == "__main__":
    try:
        sys.exit(main())
    except KeyboardInterrupt:
        print()
        sys.exit(0)
