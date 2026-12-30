"""
Edit the Calibre library on kamino while coruscant stays the reference copy.

CWA and Bindery add books straight to coruscant, and metadata.db is a single file that
cannot be merged. So only one side may change at a time: CWA is stopped, the library is
pulled, Calibre runs, the library is pushed back, CWA starts again. Books dropped in the
ingest folder meanwhile are imported by CWA when it starts.

The Reading List plugin (in metadata.db) and a CWA shelf (in app.db) hold the same list.
Both are readable at each end of a session, so changes made on either side are merged.

Packaged by home/kamino/calibre.nix, which fills in @RSYNC@.
"""

import argparse
import hashlib
import json
import shlex
import signal
import sqlite3
import subprocess
import sys
import time
from collections.abc import Iterator
from contextlib import closing, contextmanager
from dataclasses import asdict, dataclass
from pathlib import Path
from types import FrameType

RSYNC = "@RSYNC@"
HOST = "coruscant"
CONTAINER = "calibre-web-automated"
CALIBRE_APP = "/Applications/calibre.app"
LOCAL = Path("/Volumes/TB_500Go/Librairie Calibre")
REMOTE = "/mnt/user/media/books/Librairie Calibre"
CWA_CONFIG = "/mnt/cache_docker/appdata/calibre-web-automated"
STATE_FILE = Path.home() / ".local/state/calibre_session/state.json"

PLUGIN_KEY = "namespaced:ReadingListPlugin:settings"
PLUGIN_LIST = "Want_to_read"
SHELF_NAME = "Want to read"
SHELF_USER = 1

INGEST_TIMEOUT = 120
# "Restart calibre" quits before the new process shows up.
RESTART_GRACE = 4

# What a user edits. Left out on purpose: preferences, dirtied markers and page counts,
# which Calibre rewrites on its own just by being opened.
CONTENT_TABLES = (
    "books", "data", "comments", "identifiers", "authors", "tags", "series",
    "publishers", "ratings", "languages", "books_authors_link", "books_tags_link",
    "books_series_link", "books_publishers_link", "books_ratings_link",
    "books_languages_link",
)
CONTENT_FILTER = (
    f"type='table' and (name in ({','.join(repr(t) for t in CONTENT_TABLES)})"
    " or name like 'custom_column%' or name like 'books_custom_column%')"
)
BOOKS_SQL = "select uuid, last_modified, id, title from books"


class SessionError(Exception):
    """The session cannot go on; the message says what to do."""


class ConflictError(SessionError):
    """Both copies changed, the user has to pick one."""


@dataclass
class State:
    # idle, pulling, editing or pushing. Anything but idle at startup means that a
    # previous run was cut short.
    phase: str = "idle"
    # Fingerprints at the last sync. They differ from each other by construction (not
    # computed the same way), each one is only compared to its own later value.
    mac: str | None = None
    coruscant: str | None = None
    # Shelf content the plugin list was last merged with: the base of the next merge.
    base_list: list[int] | None = None
    # Plugin list as it was before a pull overwrites metadata.db.
    saved_list: list[int] | None = None

    @classmethod
    def load(cls) -> "State":
        try:
            return cls(**json.loads(STATE_FILE.read_text(encoding="utf-8")))
        except FileNotFoundError:
            return cls()
        except (TypeError, ValueError) as e:
            raise SessionError(f"état illisible ({STATE_FILE}) : {e}") from e

    def save(self) -> None:
        STATE_FILE.parent.mkdir(parents=True, exist_ok=True)
        temporary = STATE_FILE.with_suffix(".tmp")
        temporary.write_text(json.dumps(asdict(self)), encoding="utf-8")
        temporary.replace(STATE_FILE)


def say(message: str) -> None:
    print(f"==> {message}", flush=True)


# --- coruscant ---------------------------------------------------------------


def ssh(command: str, stdin: str = "") -> str:
    result = subprocess.run(
        ["ssh", HOST, command], input=stdin, capture_output=True, text=True
    )
    if result.returncode != 0:
        raise SessionError(f"coruscant : {result.stderr.strip() or command}")
    return result.stdout


def remote_sql(database: str, sql: str) -> list[dict]:
    output = ssh(f"sqlite3 -bail -json {shlex.quote(database)}", sql)
    return json.loads(output) if output.strip() else []


def cwa_running() -> bool:
    return ssh(f"docker inspect -f '{{{{.State.Running}}}}' {CONTAINER}").strip() == "true"


def stop_cwa() -> None:
    if cwa_running():
        deadline = time.monotonic() + INGEST_TIMEOUT
        while (status := ssh(f"cat {CWA_CONFIG}/cwa_ingest_status").strip()) != "idle":
            if time.monotonic() > deadline:
                raise SessionError(f"CWA importe encore des livres ({status}), réessaie plus tard.")
            time.sleep(2)
        say("Arrêt de CWA")
        ssh(f"docker stop -t 60 {CONTAINER}")
    # A killed container leaves its last writes in the WAL. rsync must see one
    # self-contained file.
    for database in (f"{REMOTE}/metadata.db", f"{CWA_CONFIG}/app.db"):
        remote_sql(database, "pragma wal_checkpoint(truncate);")
        if ssh(f"test -s {shlex.quote(database + '-wal')} && echo busy || true").strip():
            raise SessionError(f"{database} est encore utilisée par un autre programme.")


def start_cwa() -> None:
    say("Démarrage de CWA")
    ssh(f"docker start {CONTAINER}")


def coruscant_fingerprint() -> str:
    database = shlex.quote(f"{REMOTE}/metadata.db")
    names = remote_sql(f"{REMOTE}/metadata.db", f"select name from sqlite_master where {CONTENT_FILTER} order by name;")
    dump = "".join(f"select * from {row['name']} order by 1;\n" for row in names)
    # pipefail, or a failed read would pass for the hash of an empty library.
    script = f"set -o pipefail; sqlite3 -bail -quote {database} | sha256sum"
    return ssh(f"bash -c {shlex.quote(script)}", dump).split()[0]


def read_shelf() -> tuple[int, list[int]] | None:
    app_db = f"{CWA_CONFIG}/app.db"
    shelves = remote_sql(app_db, f"select id from shelf where name='{SHELF_NAME}' and user_id={SHELF_USER};")
    if len(shelves) != 1:
        return None
    shelf = shelves[0]["id"]
    rows = remote_sql(app_db, f'select book_id from book_shelf_link where shelf={shelf} order by "order", id;')
    return shelf, list(dict.fromkeys(row["book_id"] for row in rows))


def write_shelf(shelf: int, books: list[int]) -> None:
    # Rows that stay are updated in place to keep their date_added.
    remote_sql(f"{CWA_CONFIG}/app.db", f"""
        begin immediate;
        create temp table want (book_id integer primary key, position integer);
        insert into want select value, key + 1 from json_each('{json.dumps(books)}');
        delete from book_shelf_link where shelf={shelf} and book_id not in (select book_id from want);
        update book_shelf_link set "order"=(select position from want where want.book_id=book_shelf_link.book_id)
            where shelf={shelf};
        insert into book_shelf_link (book_id, "order", shelf, date_added)
            select book_id, position, {shelf}, strftime('%Y-%m-%d %H:%M:%f', 'now') || '000' from want
            where book_id not in (select book_id from book_shelf_link where shelf={shelf});
        update shelf set last_modified=strftime('%Y-%m-%d %H:%M:%f', 'now') || '000' where id={shelf};
        commit;
    """)


# --- kamino ------------------------------------------------------------------


@contextmanager
def local_db() -> Iterator[sqlite3.Connection]:
    # mode=rw: without it, a missing library would be created empty.
    uri = (LOCAL / "metadata.db").as_uri() + "?mode=rw"
    with closing(sqlite3.connect(uri, uri=True)) as connection, connection:
        yield connection


def mac_fingerprint() -> str:
    digest = hashlib.sha256()
    with local_db() as db:
        names = [row[0] for row in db.execute(f"select name from sqlite_master where {CONTENT_FILTER} order by name")]
        for name in names:
            digest.update(name.encode())
            for row in db.execute(f"select * from {name} order by 1"):
                digest.update(repr(row).encode())
    return digest.hexdigest()


def read_plugin_list() -> list[int] | None:
    with local_db() as db:
        row = db.execute("select val from preferences where key=?", (PLUGIN_KEY,)).fetchone()
    lists = json.loads(row[0])["lists"] if row else {}
    return lists[PLUGIN_LIST]["content"] if PLUGIN_LIST in lists else None


def write_plugin_list(books: list[int]) -> None:
    with local_db() as db:
        row = db.execute("select val from preferences where key=?", (PLUGIN_KEY,)).fetchone()
        settings = json.loads(row[0])
        if settings["lists"][PLUGIN_LIST]["content"] == books:
            return
        settings["lists"][PLUGIN_LIST]["content"] = books
        db.execute("update preferences set val=? where key=?", (json.dumps(settings, indent=2), PLUGIN_KEY))


def calibre_running() -> bool:
    return subprocess.run(["pgrep", "-xq", "calibre"]).returncode == 0


def wait_for_calibre() -> None:
    while True:
        while calibre_running():
            time.sleep(2)
        time.sleep(RESTART_GRACE)
        if not calibre_running():
            return


def check_local_database() -> None:
    with local_db() as db:
        # Folds in what a crashed Calibre may have left in the WAL.
        db.execute("pragma wal_checkpoint(truncate)").fetchall()
        result = db.execute("pragma quick_check").fetchone()[0]
    if result != "ok":
        raise SessionError(f"base Calibre du Mac abîmée, rien n'a été envoyé : {result}")


def rsync(*arguments: str) -> None:
    # Nanosecond comparison: by default, a metadata.db of the same size rewritten within the
    # same second is taken for unchanged and silently skipped.
    command = [RSYNC, "-ahv", "--delete", "--modify-window=-1", "--exclude=.DS_Store", *arguments]
    if (code := subprocess.run(command).returncode) != 0:
        raise SessionError(f"rsync a échoué (code {code}).")


# --- session -----------------------------------------------------------------


def merge_lists(base: list[int] | None, mac: list[int], shelf: list[int]) -> list[int]:
    if base is None:
        return shelf + [book for book in mac if book not in set(shelf)]
    # Taken as is, so that a reordering survives too.
    if shelf == base:
        return mac
    removed = set(base) - set(mac)
    known = set(base) | set(shelf)
    return [book for book in shelf if book not in removed] + [book for book in mac if book not in known]


def sync_lists(state: State, mac: list[int] | None) -> tuple[int, list[int], list[int]] | None:
    """Merge into the plugin list. Returns the shelf id, its current content and the result."""
    shelf = read_shelf()
    # A missing list is not an empty one: treating it as such would wipe the other side.
    if shelf is None or mac is None or read_plugin_list() is None:
        missing = f"étagère « {SHELF_NAME} » de CWA" if shelf is None else f"liste « {PLUGIN_LIST} » du plugin"
        say(f"Attention : {missing} introuvable, listes non synchronisées")
        return None
    with local_db() as db:
        present = {row[0] for row in db.execute("select id from books")}
    merged = [book for book in merge_lists(state.base_list, mac, shelf[1]) if book in present]
    write_plugin_list(merged)
    return shelf[0], shelf[1], merged


def differences() -> tuple[list[str], list[str]]:
    """Books that are missing or older on the other side: (only on kamino, only on coruscant)."""
    with local_db() as db:
        mac = {row[0]: row[1:] for row in db.execute(BOOKS_SQL)}
    coruscant = {
        row["uuid"]: (row["last_modified"], row["id"], row["title"])
        for row in remote_sql(f"{REMOTE}/metadata.db", BOOKS_SQL + ";")
    }

    def newer(one: dict, other: dict) -> list[str]:
        return [
            f"{title} ({book})"
            for uuid, (modified, book, title) in one.items()
            if uuid not in other or str(modified) > str(other[uuid][0])
        ]

    return newer(mac, coruscant), newer(coruscant, mac)


def conflict(only_mac: list[str], only_coruscant: list[str], keep_mac: str) -> ConflictError:
    def section(title: str, books: list[str]) -> str:
        shown = books[:20] + ([f"… et {len(books) - 20} autres"] if len(books) > 20 else [])
        return f"\n{title} :\n" + "\n".join(f"  {book}" for book in shown or ["(aucun livre, autre changement)"])

    return ConflictError(
        "la bibliothèque a changé des deux côtés, rien n'a été copié."
        + section("Nouveau ou plus récent sur le Mac", only_mac)
        + section("Nouveau ou plus récent sur coruscant", only_coruscant)
        + f"\n\n{keep_mac} : garde la version du Mac"
        + "\ncalibre_session --keep-coruscant : garde celle de coruscant"
    )


def must_pull(state: State, options: argparse.Namespace) -> bool:
    if options.keep_coruscant or state.phase == "pulling":
        return True
    if options.keep_mac:
        return False
    if state.mac is None:
        only_mac, only_coruscant = differences()
        mac_changed, coruscant_changed = bool(only_mac), bool(only_coruscant)
    else:
        mac_changed = mac_fingerprint() != state.mac
        coruscant_changed = coruscant_fingerprint() != state.coruscant
    if mac_changed and coruscant_changed:
        raise conflict(*differences(), "calibre_session --keep-mac")
    return not mac_changed


def prepare(state: State, options: argparse.Namespace) -> bool:
    """Bring kamino up to date. Returns False when kamino is ahead and was left alone."""
    pull = must_pull(state, options)
    if options.keep_coruscant:
        mac_list = state.base_list or []
    elif state.phase == "pulling":
        mac_list = state.saved_list
    else:
        mac_list = read_plugin_list()

    if pull:
        say("Copie de coruscant vers le Mac")
        state.saved_list = mac_list
        state.phase = "pulling"
        state.save()
        # The disk is mounted noowners: ownership cannot be kept there, and comparing it
        # would list every file of the library.
        rsync("--no-owner", "--no-group", f"{HOST}:{REMOTE}/", f"{LOCAL}/")
        state.mac = mac_fingerprint()
    else:
        say("Le Mac a des changements pas encore envoyés, pas de copie depuis coruscant")
    state.coruscant = coruscant_fingerprint()

    if lists := sync_lists(state, mac_list):
        state.base_list = lists[1]
    return pull


def push(state: State, options: argparse.Namespace) -> None:
    check_local_database()
    # CWA may have been started by hand since the pull.
    stop_cwa()
    # Once pushing has begun, coruscant differs because of us. --keep-mac only counts here
    # with --resume: given at the start, it was about the changes known at that time.
    forced = options.resume and options.keep_mac
    if state.phase == "editing" and not forced and coruscant_fingerprint() != state.coruscant:
        start_cwa()
        raise conflict(*differences(), "calibre_session --resume --keep-mac")

    lists = sync_lists(state, read_plugin_list())
    state.phase = "pushing"
    state.save()
    say("Copie du Mac vers coruscant")
    # Files arriving from kamino would otherwise belong to a uid unknown to CWA.
    rsync("--chown=nobody:users", f"{LOCAL}/", f"{HOST}:{REMOTE}/")
    if lists:
        shelf, _, merged = lists
        write_shelf(shelf, merged)
        state.base_list = merged
        say(f"Liste de lecture : {len(merged)} livres des deux côtés")

    state.mac, state.coruscant = mac_fingerprint(), coruscant_fingerprint()
    state.phase, state.saved_list = "idle", None
    start_cwa()
    state.save()
    say("Terminé")


def run(options: argparse.Namespace) -> None:
    if not (LOCAL / "metadata.db").is_file():
        raise SessionError(f"{LOCAL} introuvable, le disque est-il branché ?")
    state = State.load()
    interrupted = state.phase in ("editing", "pushing")

    if options.resume:
        if not interrupted:
            raise SessionError("aucune session interrompue.")
        if calibre_running():
            say("En attente de la fermeture de Calibre")
        wait_for_calibre()
        push(state, options)
        return

    if calibre_running():
        raise SessionError("Calibre est ouvert, ferme-le d'abord.")
    if interrupted and not options.keep_coruscant:
        raise SessionError(
            "la session précédente n'est pas terminée.\n"
            "calibre_session --resume : envoie les changements du Mac\n"
            "calibre_session --keep-coruscant : les abandonne"
        )

    try:
        stop_cwa()
        pulled = prepare(state, options)
        if options.pull:
            if pulled:
                state.phase, state.saved_list = "idle", None
                state.save()
        else:
            state.phase, state.saved_list = "editing", None
            state.save()
    except BaseException:
        # Nothing has been written to the coruscant library yet, so CWA can run again.
        start_cwa()
        raise
    if options.pull:
        start_cwa()
        say("Terminé")
        return

    say("Calibre est ouvert, ferme-le pour envoyer les changements")
    subprocess.run(["open", "-W", "-a", CALIBRE_APP, "--args", "--with-library", str(LOCAL)], check=True)
    wait_for_calibre()
    push(state, options)


def parse_options() -> argparse.Namespace:
    parser = argparse.ArgumentParser(
        prog="calibre_session",
        description="Ouvre Calibre sur une copie à jour de la bibliothèque de coruscant, puis renvoie les changements.",
    )
    action = parser.add_mutually_exclusive_group()
    action.add_argument("--resume", action="store_true", help="termine une session interrompue")
    action.add_argument("--pull", action="store_true", help="met à jour la copie du Mac sans ouvrir Calibre")
    keep = parser.add_mutually_exclusive_group()
    keep.add_argument("--keep-mac", action="store_true", help="en cas de conflit, garde la version du Mac")
    keep.add_argument("--keep-coruscant", action="store_true", help="en cas de conflit, garde la version de coruscant")
    options = parser.parse_args()
    if options.resume and options.keep_coruscant:
        parser.error("--resume envoie le Mac : incompatible avec --keep-coruscant")
    if options.pull and options.keep_mac:
        parser.error("--pull copie coruscant : incompatible avec --keep-mac")
    return options


def interrupt(_signal: int, _frame: FrameType | None) -> None:
    raise KeyboardInterrupt


def main() -> int:
    options = parse_options()
    # Closing the terminal window must go through the same cleanup as Ctrl+C.
    signal.signal(signal.SIGHUP, interrupt)
    signal.signal(signal.SIGTERM, interrupt)
    try:
        run(options)
    except (SessionError, OSError, sqlite3.Error, subprocess.CalledProcessError, KeyboardInterrupt) as e:
        print(f"\ncalibre_session : {str(e) or 'interrompu'}", file=sys.stderr)
        phase = State.load().phase
        if phase == "pulling":
            print("Copie du Mac incomplète : relance calibre_session avant d'ouvrir Calibre.", file=sys.stderr)
        elif phase != "idle" and not isinstance(e, ConflictError):
            print("Session non terminée, CWA peut être arrêté. Pour finir : calibre_session --resume", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
