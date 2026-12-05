"""Offload regenerable build directories to the external Thunderbolt SSD.

Xcode -derivedDataPath outputs, SwiftPM .build and Cargo target dirs found
under the project roots are copied to DEST_ROOT and replaced in place by a
symlink, so the internal disk only keeps sources. Tools keep writing to the
same path and transparently land on the SSD.

Packaged and scheduled by home/kamino/devcache.nix; @...@ placeholders are
substituted there.

Safety invariants (a candidate is only moved when ALL hold):
  - it sits inside a git work tree and git already ignores it, so nothing
    tracked can ever be moved;
  - it is deep enough not to be a project or worktree root (min_depth);
  - no process has a file open below it (lsof snapshot), which protects
    running Debug apps launched straight from build/Build/Products;
  - nothing below it changed in the last QUIET_SECONDS, i.e. no build is in
    flight while we copy.
"""

import argparse
import fcntl
import json
import os
import shutil
import subprocess
import sys
import time
import uuid
from pathlib import Path

VOLUME = Path("@VOLUME@")
DEST_ROOT = Path("@DEST@")
GIT = "@GIT@"

HOME = Path.home()
# (root, label under DEST_ROOT, min_depth). min_depth counts path components
# below root: ~/Projects/<project>/build is depth 2, while Zeron worktrees add
# one level (<project>/<worktree>/build), hence 3.
ROOTS = [
    (HOME / "Projects", "Projects", 2),
    (HOME / ".zeron" / "worktrees", "zeron-worktrees", 3),
]
MAX_DEPTH = 6
MIN_BYTES = 50 * 1024**2
QUIET_SECONDS = 30 * 60
# Keep this much free on the SSD; it also hosts unrelated personal data.
SSD_FREE_MARGIN = 20 * 1024**3
PRUNE = {".git", "node_modules", ".venv"}
# https://bford.info/cachedir/ ; written by Cargo, SwiftPM and others.
CACHEDIR_SIG = b"Signature: 8a477f597d28d172789f06886806bc55"
MANIFEST = DEST_ROOT / ".devcache-manifest.json"
STATE_DIR = HOME / ".cache" / "devcache-offload"
# Same volume as the sources, so moving an old copy here is an atomic rename
# and an interrupted run never leaves a stray dir inside a repo.
GRAVEYARD = STATE_DIR / "graveyard"
EXCLUDE_MARK = "# devcache-offload: symlinked build dir (pattern without trailing slash matches the symlink)"


def log(msg: str) -> None:
    print(f"{time.strftime('%Y-%m-%d %H:%M:%S')} {msg}", flush=True)


def is_build_dir(path: Path) -> bool:
    # Root of an `xcodebuild -derivedDataPath` output.
    if (path / "info.plist").is_file() and (path / "Build").is_dir() and (path / "Logs").is_dir():
        return True
    try:
        with (path / "CACHEDIR.TAG").open("rb") as f:
            return f.read(len(CACHEDIR_SIG)) == CACHEDIR_SIG
    except OSError:
        return False


def find_candidates():
    for root, label, min_depth in ROOTS:
        if not root.is_dir():
            continue
        # followlinks=False (default): already offloaded dirs are symlinks and
        # are never descended into nor reported again.
        for dirpath, dirnames, _ in os.walk(root):
            path = Path(dirpath)
            depth = len(path.relative_to(root).parts)
            if depth >= min_depth and is_build_dir(path):
                dirnames.clear()
                yield root, label, path
                continue
            if depth >= MAX_DEPTH:
                dirnames.clear()
            else:
                dirnames[:] = [d for d in dirnames if d not in PRUNE]


def git(cwd: Path, *args: str) -> subprocess.CompletedProcess:
    return subprocess.run([GIT, "-C", str(cwd), *args], capture_output=True, text=True)


def repo_info(path: Path):
    top = git(path.parent, "rev-parse", "--show-toplevel")
    # Worktrees share info/exclude with the main repo through the common dir.
    common = git(path.parent, "rev-parse", "--path-format=absolute", "--git-common-dir")
    if top.returncode or common.returncode:
        return None
    return Path(top.stdout.strip()), Path(common.stdout.strip())


def dir_size(path: Path) -> int:
    out = subprocess.run(["/usr/bin/du", "-sk", str(path)], capture_output=True, text=True).stdout
    return int(out.split()[0]) * 1024 if out else 0


def modified_within(path: Path, seconds: int) -> bool:
    limit = time.time() - seconds
    for dirpath, _, filenames in os.walk(path):
        try:
            if os.lstat(dirpath).st_mtime > limit:
                return True
            for name in filenames:
                if os.lstat(os.path.join(dirpath, name)).st_mtime > limit:
                    return True
        except FileNotFoundError:
            # A file vanishing mid-walk means something is actively writing.
            return True
    return False


def open_paths() -> list:
    # One system-wide snapshot per run; `lsof +D` per candidate would be far slower.
    out = subprocess.run(["/usr/sbin/lsof", "-n", "-w", "-F", "n"], capture_output=True, text=True).stdout
    return [line[1:] for line in out.splitlines() if line.startswith("n/")]


def in_use(path: Path, opened: list) -> bool:
    prefix = str(path) + "/"
    return any(p == str(path) or p.startswith(prefix) for p in opened)


def ensure_excluded(common: Path, rel: str) -> None:
    # The repos' own .gitignore usually say `build/`, which only matches
    # directories: once replaced by a symlink the path would show up as
    # untracked. info/exclude is local to the clone, so repos stay untouched.
    exclude = common / "info" / "exclude"
    line = "/" + rel
    text = exclude.read_text() if exclude.exists() else ""
    if line in text.splitlines():
        return
    exclude.parent.mkdir(parents=True, exist_ok=True)
    with exclude.open("a") as f:
        if text and not text.endswith("\n"):
            f.write("\n")
        f.write(f"{EXCLUDE_MARK}\n{line}\n")


def load_manifest() -> dict:
    try:
        return json.loads(MANIFEST.read_text())
    except (OSError, ValueError):
        return {}


def save_manifest(manifest: dict) -> None:
    tmp = MANIFEST.with_suffix(".tmp")
    tmp.write_text(json.dumps(manifest, indent=2, sort_keys=True))
    tmp.replace(MANIFEST)


def gc(manifest: dict, dry_run: bool) -> None:
    # A source symlink disappears when a worktree is removed, a project is
    # deleted or a tool wipes its output dir (cargo clean, rm -rf build):
    # the SSD copy is then an orphan nobody points to.
    for dest, src in list(manifest.items()):
        s = Path(src)
        if s.is_symlink() and os.readlink(s) == dest:
            continue
        log(f"orphan {dest} (source {src} gone or replaced)")
        if not dry_run:
            shutil.rmtree(dest, ignore_errors=True)
            del manifest[dest]
            save_manifest(manifest)


def offload(root: Path, label: str, src: Path, manifest: dict, opened: list, dry_run: bool) -> int:
    info = repo_info(src)
    if info is None:
        log(f"skip {src}: not inside a git work tree")
        return 0
    top, common = info
    real = Path(os.path.realpath(src))
    rel = os.path.relpath(real, os.path.realpath(top))
    if rel.startswith(".."):
        return 0
    if git(top, "check-ignore", "-q", "--", rel + "/").returncode != 0:
        log(f"skip {src}: not ignored by git")
        return 0
    size = dir_size(src)
    if size < MIN_BYTES:
        return 0
    if in_use(real, opened):
        log(f"skip {src}: files open by a running process")
        return 0
    if modified_within(src, QUIET_SECONDS):
        log(f"skip {src}: modified in the last {QUIET_SECONDS // 60} min")
        return 0
    if shutil.disk_usage(VOLUME).free < size + SSD_FREE_MARGIN:
        log(f"skip {src}: not enough free space on {VOLUME}")
        return 0

    dest = DEST_ROOT / label / src.relative_to(root)
    if dry_run:
        log(f"would move {src} ({size / 1024**3:.2f} GiB) -> {dest}")
        return size

    partial = dest.with_name(dest.name + ".devcache-partial")
    shutil.rmtree(partial, ignore_errors=True)
    # A stale dest is our own leftover (its source was rebuilt as a real dir).
    shutil.rmtree(dest, ignore_errors=True)
    partial.parent.mkdir(parents=True, exist_ok=True)
    # ditto keeps xattrs, ACLs and resource forks that app bundles under
    # Build/Products rely on.
    r = subprocess.run(["/usr/bin/ditto", str(src), str(partial)], capture_output=True, text=True)
    if r.returncode:
        log(f"copy failed for {src}: {r.stderr.strip()}")
        shutil.rmtree(partial, ignore_errors=True)
        return 0
    partial.rename(dest)

    ensure_excluded(common, rel)
    old = GRAVEYARD / uuid.uuid4().hex
    src.rename(old)
    try:
        os.symlink(dest, src)
    except OSError:
        old.rename(src)
        raise
    manifest[str(dest)] = str(src)
    save_manifest(manifest)
    shutil.rmtree(old, ignore_errors=True)

    if git(top, "status", "--porcelain", "--", rel).stdout.strip():
        log(f"warning: {rel} shows up in git status of {top}")
    log(f"moved {src} ({size / 1024**3:.2f} GiB) -> {dest}")
    return size


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--dry-run", action="store_true", help="only report what would be moved")
    args = parser.parse_args()

    if not os.path.ismount(VOLUME):
        log(f"{VOLUME} not mounted, nothing to do")
        return 0

    GRAVEYARD.mkdir(parents=True, exist_ok=True)
    lock = (STATE_DIR / "lock").open("w")
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
    except BlockingIOError:
        log("another run is in progress")
        return 0
    # Leftovers of a run interrupted between the swap and the cleanup.
    for leftover in GRAVEYARD.iterdir():
        shutil.rmtree(leftover, ignore_errors=True)

    DEST_ROOT.mkdir(exist_ok=True)
    manifest = load_manifest()
    gc(manifest, args.dry_run)

    opened = open_paths()
    total = 0
    for root, label, path in list(find_candidates()):
        try:
            total += offload(root, label, path, manifest, opened, args.dry_run)
        except Exception as e:  # one bad dir must not abort the whole run
            log(f"error on {path}: {e}")
    verb = "would be moved" if args.dry_run else "moved"
    log(f"done: {total / 1024**3:.1f} GiB {verb}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
