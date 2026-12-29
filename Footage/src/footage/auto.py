"""Hands-off import, in two steps, so the card and the library drive
never have to be plugged in together.

pull  card  -> ~/.footage/inbox    every new clip and its .WAV, checked. The card is never touched.
push  inbox -> Footage Library     copied, re-read and checked there, then the inbox copy goes.

`footage auto` runs both (plus transcripts and summaries) and is started by a launchd agent
whenever any volume mounts. With ask_before_import on, pull copies only the takes a person marked
Keep on the library page (see cards.py); the rest wait on the card. With clear_cards on (it is off
unless config.toml says so) it then clears the card, but only of clips whose library copy re-reads
to the same fingerprint (see clear_cards).
"""

from __future__ import annotations

import contextlib
import errno
import fcntl
import json
import os
import shutil
import subprocess
import sys
import uuid
from collections.abc import Callable
from datetime import datetime
from pathlib import Path

from . import ai, cards, notes, photos, previews, tagging
from .config import KEEP_COMPANION_EXTS, Config, is_take_path
from .execute import companions, copy_verified
from .hashing import fingerprint
from .index import Index
from .library import make_sidecar, volume_uuid, write_sidecar
from .plan import unique_dest
from .probe import probe
from .scan import find_sources, make_thumbs, walk_videos

Log = Callable[[str], None]
MAC_HEADROOM = 10e9  # never fill the Mac's disk past this much free space
LABEL = "local.footage.auto"
CHOOSE = "Choose which to keep in the footage library. Nothing is copied until you do."


def inbox_dir(cfg: Config) -> Path:
    return cfg.state_dir / "inbox"


def inbox_clips(cfg: Config) -> list[tuple[Path, dict]]:
    """(clip folder, manifest) for every clip waiting in the inbox."""
    out = []
    root = inbox_dir(cfg)
    if not root.is_dir():
        return out
    for d in sorted(root.iterdir()):
        man = d / "clip.json"
        if d.name.startswith(".") or not man.exists():
            continue
        try:
            out.append((d, json.loads(man.read_text())))
        except (OSError, json.JSONDecodeError):
            continue
    return out


def kept_ids(cfg: Config, index: Index) -> set[str]:
    """Fingerprints that never need pulling again: kept, waiting in the inbox, or hidden.

    Leave choices from the review page don't count: the card is only a staging area.
    """
    ids = {r["id"] for r in index.clips()} | index.tombstoned()
    return ids | {m["id"] for _d, m in inbox_clips(cfg)}


def _copy_with_retry(src: Path, dest: Path, expected: str | None) -> str:
    for attempt in range(2):  # a card reader can drop one read; never more than one retry
        try:
            return copy_verified(src, dest, expected, lambda _n: None)
        except OSError as e:
            if e.errno != errno.EIO or attempt == 1:
                raise
    raise AssertionError("unreachable")


def pull(cfg: Config, index: Index, log: Log = print, everything: bool = False) -> list[dict]:
    """Copy new clips off every mounted camera card into the inbox. Returns their manifests.

    With ask_before_import on, only takes marked Keep are copied, unless everything=True."""
    sources = [s for s in find_sources(cfg) if s.kind == "camera"]
    if not sources:
        return []
    have = kept_ids(cfg, index)
    chosen = index.keep_choices()
    ask = cfg.ask_before_import and not everything
    todo: list[tuple[Path, object, os.stat_result]] = []
    picked: set[Path] = set()  # chosen by a person: never too short or too small
    for card in sources:
        for path in walk_videos(card.root, None, 0):
            st = path.stat()
            cached = index.cached_hash(path, st.st_size, st.st_mtime)
            if cached and cached in have:
                continue
            if cards.file_key(path, st) in chosen:
                picked.add(path)
            elif ask or st.st_size < cfg.min_bytes:
                continue
            todo.append((path, card, st))
    if not todo:
        return []

    need = sum(st.st_size for _p, _c, st in todo)
    free = shutil.disk_usage(cfg.state_dir if cfg.state_dir.exists() else Path.home()).free
    if need + MAC_HEADROOM > free:
        raise RuntimeError(
            f"the Mac needs {need / 1e9:.1f} GB free for the card but has {free / 1e9:.1f} GB"
        )

    pulled: list[dict] = []
    root = inbox_dir(cfg)
    for path, card, st in todo:
        info = probe(path, card.label)
        short = info.duration is not None and info.duration < cfg.junk_seconds
        if short and path not in picked:
            continue  # too short to be a real take; the review page still offers it
        tmp = root / f".incoming-{uuid.uuid4().hex[:8]}"
        try:
            digest = _copy_with_retry(path, tmp / path.name, None)
            index.cache_hash(path, st.st_size, st.st_mtime, digest)
            if digest in have:  # same bytes as something already kept
                shutil.rmtree(tmp)
                index.forget_choice(cards.file_key(path, st))
                continue
            extras = []
            for comp in companions(path, KEEP_COMPANION_EXTS):
                _copy_with_retry(comp, tmp / comp.name, None)
                extras.append(comp.name)
            manifest = {
                "id": digest,
                "name": path.name,
                "path": str(path),  # where it came from, kept in the sidecar
                "source": card.label,
                "size": st.st_size,
                "duration": info.duration,
                "captured_at": info.captured_at,
                "device": info.device,
                "width": info.width,
                "height": info.height,
                "fps": info.fps,
                "codec": info.codec,
                "companions": extras,
                "pulled_at": datetime.now().isoformat(timespec="seconds"),
            }
            (tmp / "clip.json").write_text(json.dumps(manifest, indent=1))
            final = root / digest
            if final.exists():
                shutil.rmtree(final)
            tmp.rename(final)
            # thumbnail from the Mac copy, so the page shows it before the drive is back
            make_thumbs(cfg, [{"id": digest, "path": str(final / path.name), "duration": 2}])
            have.add(digest)
            index.forget_choice(cards.file_key(path, st))  # done; a later copy asks again
            (cfg.thumbs_dir / f"{cards.file_key(path, st)}.jpg").unlink(missing_ok=True)
            pulled.append(manifest)
            log(f"pulled {path.name} ({st.st_size / 1e9:.2f} GB) from {card.label}")
        except (OSError, ValueError) as e:
            log(f"could not pull {path.name}: {e}")
            shutil.rmtree(tmp, ignore_errors=True)
    return pulled


def push(cfg: Config, index: Index, log: Log = print) -> list[dict]:
    """File inbox clips into the library on the library drive. Returns the sidecars written."""
    waiting = inbox_clips(cfg)
    if not waiting or not cfg.library_volume.is_dir():
        return []
    need = sum(m["size"] for _d, m in waiting)
    free = shutil.disk_usage(cfg.library_volume).free
    if need * 1.02 + 1e9 > free:
        raise RuntimeError(
            f"{cfg.library_volume.name} needs {need / 1e9:.1f} GB but has {free / 1e9:.1f} GB free"
        )
    in_library = {r["id"] for r in index.clips()}
    vol = volume_uuid(cfg.library_volume)
    taken: set[str] = set()
    pushed: list[dict] = []
    for folder, man in waiting:
        clip = folder / man["name"]
        if man["id"] in in_library:
            shutil.rmtree(folder)  # filed some other way since it was pulled
            continue
        try:
            rel = unique_dest(cfg, man, taken)
            dest = cfg.library_root / rel
            copy_verified(clip, dest, man["id"], lambda _n: None)
            extras = []
            for name in man.get("companions", []):
                target = dest.with_suffix(Path(name).suffix)
                copy_verified(folder / name, target, None, lambda _n: None)
                extras.append(target.name)
            side = make_sidecar(man)
            side.update(notes.for_sidecar(cfg, man["id"]))
            side["library_name"] = dest.name
            side["companions"] = extras
            write_sidecar(dest, side)
            index.upsert_clip(side, rel, vol, "library")
            shutil.rmtree(folder)  # the library copy was re-read and matched
            pushed.append(side)
            log(f"filed {man['name']} in the library as {rel}")
        except (OSError, ValueError) as e:
            log(f"could not file {man['name']}: {e}")
    return pushed


# --- transcripts and summaries for what was just pulled ---------------------------------------


@contextlib.contextmanager
def describe_lock(cfg: Config):
    """One program transcribes and describes at a time. Look again for a transcript and a note
    once inside: the other one may have just made them."""
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    with open(cfg.state_dir / "describe.lock", "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        yield


def describe(cfg: Config, log: Log = print, describe_fn=None) -> None:
    with describe_lock(cfg):
        _describe(cfg, log, describe_fn or tagging.describer(cfg))


def _describe(cfg: Config, log: Log, describe_fn) -> None:
    """Transcribe inbox clips, then give each a title, summary and sections from its
    transcript plus four frames, so silent b-roll gets described too. Either step can be off
    (see ai.py)."""
    waiting = inbox_clips(cfg)
    todo = [
        {"id": m["id"], "path": str(d / m["name"]), "duration": m.get("duration")}
        for d, m in waiting
        if not (notes.transcripts_dir(cfg) / f"{m['id']}.json").exists()
    ]
    if todo and cfg.whisper_python.exists() and ai.load(cfg).transcribe:
        log(f"transcribing {len(todo)} clips")
        notes.transcribe(cfg, todo, log=log)
    for folder, man in waiting:
        if not ai.load(cfg).describe:  # asked for each: it may be turned off meanwhile
            return
        if notes.described(cfg, man["id"]):
            continue
        heard = notes.transcript(cfg, man["id"])
        t = heard or {}
        sheet = tagging.make_sheet(cfg, man["id"], folder / man["name"], man.get("duration"))
        clip = {**man, "camera": cfg.camera_about(man.get("device")), "heard": heard is not None}
        text = t.get("text", "") if t.get("speech") else ""
        if tagging.nothing_to_go_on(man["name"], text, sheet, log):
            continue
        note = describe_fn(clip, text, sheet)
        if note:
            note = notes.keep_by_hand(notes.note(cfg, man["id"]) or {}, note)
            tagging.save_note(cfg, man["id"], note)
            shelves = ", ".join(note.get("sections", []))
            log(f"described {man['name']}: {note.get('title')} [{shelves}]")


# --- noticing a drive being plugged in, and telling the page what's happening -----------------


def mounts_file(cfg: Config) -> Path:
    return cfg.state_dir / "mounts.json"


def status_file(cfg: Config) -> Path:
    return cfg.state_dir / "auto_status.json"


def relevant_mounts(cfg: Config) -> dict[str, str]:
    """{volume name: "library" or "card"} for the drives that matter, plugged in right now."""
    out = {}
    if cfg.library_volume.is_dir():
        out[cfg.library_volume.name] = "library"
    for s in find_sources(cfg):
        if s.kind == "camera":
            out[s.label] = "card"
    return out


def read_json_file(path: Path) -> dict:
    try:
        data = json.loads(path.read_text())
        return data if isinstance(data, dict) else {}
    except (OSError, json.JSONDecodeError):
        return {}


def note_mounts(cfg: Config) -> list[str]:
    """Record which drives are plugged in. Returns the ones that weren't last time.

    The agent runs on every change to /Volumes, unplugging included, so a drive that is
    unplugged and plugged back in counts as new again."""
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    with open(cfg.state_dir / "mounts.lock", "w") as lk:
        fcntl.flock(lk, fcntl.LOCK_EX)
        before = read_json_file(mounts_file(cfg))
        now = relevant_mounts(cfg)
        seen = dict(before.get("cards_seen") or {})
        stamp = datetime.now().isoformat(timespec="seconds")
        seen.update({name: stamp for name, role in now.items() if role == "card"})
        tmp = mounts_file(cfg).with_suffix(".part")
        tmp.write_text(json.dumps({"mounted": now, "cards_seen": seen}, indent=1))
        tmp.replace(mounts_file(cfg))
    return [name for name in now if name not in (before.get("mounted") or {})]


def write_status(cfg: Config, **fields) -> None:
    data = {**read_json_file(status_file(cfg)), **fields}
    data["updated"] = datetime.now().isoformat(timespec="seconds")
    tmp = status_file(cfg).with_suffix(".part")
    tmp.write_text(json.dumps(data))
    tmp.replace(status_file(cfg))


# --- the whole thing, as launchd runs it ------------------------------------------------------


def notify(message: str) -> None:
    script = f'display notification {json.dumps(message)} with title "Footage"'
    subprocess.run(["osascript", "-e", script], capture_output=True, timeout=15, check=False)


def run(
    cfg: Config,
    log: Log = print,
    tell: Callable[[str], None] = notify,
    describe_fn=None,
    opener: Callable[[Config, list[str]], object] | None = None,
    wait: bool = False,
) -> int:
    """Pull and push until there is nothing left to do. Only one run at a time: a second one
    gives up, or with wait=True takes its turn (the page's Import button, whose new choices
    the run already going may have missed).

    opener (the library window, see room.py) is called with the names of the library drive and
    camera cards that were just plugged in."""
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    fresh = note_mounts(cfg)
    if fresh and opener is not None:
        log(f"{', '.join(fresh)} plugged in: opening the library")
        opener(cfg, fresh)
    lock = open(cfg.state_dir / "auto.lock", "w")  # noqa: SIM115 (held for the whole run)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX | (0 if wait else fcntl.LOCK_NB))
    except BlockingIOError:
        log("another footage auto run is already going")
        return 0
    plain_log, plain_tell = log, tell

    def log(msg: str) -> None:  # noqa: F811 (every step also shows on the library page)
        plain_log(msg)
        write_status(cfg, running=True, last=msg)

    def tell(msg: str) -> None:  # noqa: F811
        plain_tell(msg)
        done = list(read_json_file(status_file(cfg)).get("done") or [])
        write_status(cfg, running=True, last=msg, done=done + [msg])

    describe_fn = describe_fn or (lambda: describe(cfg, log))
    write_status(
        cfg,
        running=True,
        last="Checking the drives",
        done=[],
        started=datetime.now().isoformat(timespec="seconds"),
    )
    index = Index(cfg.db_path)
    try:
        for _round in range(5):  # a drive plugged in mid-run gets picked up on the next round
            try:
                pulled = pull(cfg, index, log)
            except RuntimeError as e:
                log(str(e))
                tell(f"Could not copy the card: {e}")
                pulled = []
            if pulled:
                gb = sum(m["size"] for m in pulled) / 1e9
                where = (
                    "Filing them on the library drive next."
                    if cfg.library_volume.is_dir()
                    else ("Plug in the library drive to file them.")
                )
                tell(f"Copied {len(pulled)} new clips ({gb:.1f} GB) to the Mac. {where}")
            if inbox_clips(cfg):
                try:
                    describe_fn()
                except Exception as e:  # transcripts are a bonus; never block filing on them
                    log(f"transcripts or summaries failed: {e}")
                previews.for_inbox(cfg, log)  # from the Mac copy, before the drive is needed
            try:
                pushed = push(cfg, index, log)
            except RuntimeError as e:
                log(str(e))
                tell(f"Could not file on the library drive: {e}")
                pushed = []
            if pushed:
                gb = sum(s["size"] for s in pushed) / 1e9
                tell(f"Filed {len(pushed)} clips ({gb:.1f} GB) in the Footage Library.")
            cleared = clear_cards(cfg, index, log)
            if cleared:
                gb = sum(c["size"] for c in cleared) / 1e9
                tell(
                    f"Cleared {len(cleared)} clips ({gb:.1f} GB) off the card. "
                    "Each was checked on the library drive first."
                )
            photo_moved = run_photos(cfg, index, log, tell)
            if not pulled and not pushed and not cleared and not photo_moved:
                break
        left = len(cards.undecided(cfg, index))
        if left and fresh:
            tell(f"{left} new take{'s' if left > 1 else ''} on the card. {CHOOSE}")
    finally:
        index.close()
        done = read_json_file(status_file(cfg)).get("done") or []
        write_status(cfg, running=False, last=" ".join(done) or "Nothing new to import.")
        lock.close()
    return 0


def start_run(cfg: Config) -> None:
    """Start an import in the background, right after takes were chosen on the page."""
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    with open(cfg.state_dir / "auto.log", "a") as log:
        subprocess.Popen(
            [sys.executable, "-m", "footage.cli", "auto", "--no-open", "--wait"],
            stdout=log,
            stderr=log,
            stdin=subprocess.DEVNULL,
            start_new_session=True,
            env={**os.environ, "FOOTAGE_STATE_DIR": str(cfg.state_dir)},
        )


def run_photos(cfg: Config, index: Index, log: Log, tell: Callable[[str], None]) -> bool:
    """Photos take the same three steps as clips. Returns whether anything moved."""
    try:
        got = photos.pull(cfg, index, log)
        filed = photos.push(cfg, index, log)
        gone = photos.clear_cards(cfg, index, log)
    except RuntimeError as e:
        log(str(e))
        tell(f"Could not file photos: {e}")
        return False
    if got:
        tell(f"Copied {len(got)} new photos to the Mac. They are in the Photos tab.")
    if filed:
        tell(f"Filed {len(filed)} photos in the Footage Library.")
    if gone:
        tell(
            f"Cleared {len(gone)} photos off the card. Each was checked on the library drive first."
        )
    return bool(got or filed or gone)


# --- clearing the card, only for clips proven safe on the library drive -----------------------


def card_delete(path: Path) -> None:
    path.unlink()


def clear_cards(cfg: Config, index: Index, log: Log = print, delete=card_delete) -> list[dict]:
    """Delete card clips whose library copy is re-read now and matches, with their files.

    A clip is cleared only if: its fingerprint is in the index, the library (or archive) copy
    exists and hashes to the same fingerprint right now, and every .WAV beside it on the card
    has a matching copy in the library too. Previews (.LRF) go with the clip. Anything else stays.
    Does nothing unless clear_cards is on in config.toml.
    """
    if not cfg.clear_cards:
        return []
    sources = [s for s in find_sources(cfg) if s.kind == "camera"]
    if not sources or not cfg.library_volume.is_dir():
        return []
    filed = {r["id"]: r for r in index.clips()}
    cleared: list[dict] = []
    for card in sources:
        for path in walk_videos(card.root, None, 0):
            if is_take_path(path):
                continue
            try:
                st = path.stat()
                cid = index.cached_hash(path, st.st_size, st.st_mtime)
                if cid is None:
                    cid = fingerprint(path)
                    index.cache_hash(path, st.st_size, st.st_mtime, cid)
                row = filed.get(cid)
                if row is None:
                    continue  # not on the library drive yet (or too short to import): leave it
                if (row["location"] or "").startswith("card:"):
                    continue  # you chose to keep this one on a card: it is the only copy
                safe = cfg.root_for(row["location"] or "library") / row["rel_path"]
                if not safe.is_file() or fingerprint(safe, nocache=True) != cid:
                    log(f"kept {path.name} on the card: its library copy did not check out")
                    continue
                keep = companions(path, KEEP_COMPANION_EXTS)
                if any(
                    not safe.with_suffix(c.suffix).is_file()
                    or fingerprint(safe.with_suffix(c.suffix), nocache=True) != fingerprint(c)
                    for c in keep
                ):
                    log(f"kept {path.name} on the card: its audio is not safely in the library")
                    continue
                extras = companions(path)
                for f in [*extras, path]:
                    delete(f)
                    ghost = f.with_name("._" + f.name)
                    if ghost.exists():
                        delete(ghost)
                index.forget_path(path)
                cleared.append({"name": path.name, "size": st.st_size, "id": cid})
                log(f"cleared {path.name} from {card.label} (safe at {row['rel_path']})")
            except OSError as e:
                log(f"could not clear {path.name}: {e}")
    return cleared


# --- the launchd agent ------------------------------------------------------------------------


# where ffmpeg and claude live: launchd and apps opened from the Finder start with neither
TOOL_DIRS = [
    str(Path.home() / ".local/bin"),
    "/opt/homebrew/bin",
    "/usr/local/bin",
    "/usr/bin",
    "/bin",
]


def ensure_tools_on_path() -> None:
    """Add ffmpeg's and claude's folders to PATH, for a process started from the Finder."""
    have = [d for d in os.environ.get("PATH", "").split(":") if d]
    os.environ["PATH"] = ":".join(have + [d for d in TOOL_DIRS if d not in have])


def agent_plist(cfg: Config, footage_bin: str) -> dict:
    path = ":".join(TOOL_DIRS)
    log = str(cfg.state_dir / "auto.log")
    return {
        "Label": LABEL,
        "ProgramArguments": [footage_bin, "auto"],
        "StartOnMount": True,
        # also on unplugging, so the next plug-in of the same drive counts as new
        "WatchPaths": ["/Volumes"],
        "RunAtLoad": False,
        "EnvironmentVariables": {"PATH": path},
        "StandardOutPath": log,
        "StandardErrorPath": log,
        # not "Background": that clamps CPU and made a 2 s transcript take 4 minutes
        "ProcessType": "Standard",
    }


def plist_path() -> Path:
    return Path.home() / "Library" / "LaunchAgents" / f"{LABEL}.plist"
