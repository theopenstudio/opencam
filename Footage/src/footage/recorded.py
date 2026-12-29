"""Takes a recording app keeps on this Mac, listed where they are: `footage takes <folder>`.

A take is never copied here: it belongs to the app that recorded it. Footage only reads it, and
keeps beside its other notes a thumbnail, a small preview, the transcript and a description, so a
take can be found like any clip. It is copied only when a person files it on a drive, and the
take stays where it was even then (see actions.move).

Takes have their own table in the index, and their paths and fingerprints stay out of the clips
table and the hash cache on purpose: Delete on the library page sends every cached path of a clip
to the Trash, and a take must never go that way.

Layout read (the recording app's documented format): <folder>/<project>.ftc/takes/<name>.json,
with the video in <folder>/<project>.ftc/media/.
"""

from __future__ import annotations

import fcntl
import json
import sqlite3
import subprocess
from collections.abc import Callable
from pathlib import Path

from . import ai, auto, notes, previews, tagging
from .config import Config
from .hashing import fingerprint
from .index import Index
from .ingest import device_label
from .probe import local_iso, probe
from .scan import make_thumbs

Log = Callable[[str], None]
WHERE = "recorder"  # the `where` of a take in the catalog and in `footage clips --json`


def find_takes(folder: Path) -> list[dict]:
    """Every finished take under a recordings folder: its video, its record and its title. Parts
    recorded into another take are left out, as the recording app leaves them out of its list."""
    out = []
    for doc in sorted(folder.glob("*.ftc/takes/*.json")):
        if doc.name.startswith("."):
            continue
        try:
            data = json.loads(doc.read_text(encoding="utf-8"))
        except (OSError, ValueError, RecursionError):
            continue
        if not isinstance(data, dict):
            continue
        edit = data.get("edit") if isinstance(data.get("edit"), dict) else {}
        record = data.get("recording") if isinstance(data.get("recording"), dict) else {}
        host = edit.get("partOf")
        if isinstance(host, str) and host != doc.stem and doc.with_name(f"{host}.json").is_file():
            continue
        video = doc.parent.parent / "media" / f"{doc.stem}.mov"
        if not video.is_file():
            continue
        title = edit.get("title")
        out.append(
            {
                "path": video,
                "record": record,
                "title": title.strip()[:200] if isinstance(title, str) else "",
            }
        )
    return out


def _set_title(cfg: Config, clip_id: str, title: str, last: str | None) -> None:
    """Carry a rename in the app over to the note. last: the app's title when it was listed
    before, None if it never was. With nothing renamed, the note's own title stays: a person or
    a description may have given it."""
    note = notes.note(cfg, clip_id)
    if note is None or title == last:
        return
    if title and (last is not None or not note.get("title")):
        tagging.save_note(cfg, clip_id, {**note, "title": title})
    elif not title and note.get("title") == last:  # its name was taken away in the app
        tagging.save_note(cfg, clip_id, {k: v for k, v in note.items() if k != "title"})


def list_takes(cfg: Config, index: Index, folder: Path, log: Log = print) -> int:
    """Bring the list of takes in line with the folder: new ones in, moved and renamed ones
    updated, gone ones out. Quick: a video is only read when it is new or changed. Returns how
    many are listed. A folder that isn't there (its disk is out) changes nothing."""
    folder = folder.expanduser().absolute()
    if not folder.is_dir():
        log(f"{folder} isn't there, so its takes were left as they are")
        return 0
    before = {r["path"]: r for r in index.takes()}
    titles = {r["id"]: r["title"] for r in before.values()}  # by id: a take can move
    seen: set[str] = set()
    for t in find_takes(folder):
        path, record = t["path"], t["record"]
        try:
            st = path.stat()
            old = before.get(str(path))
            if old and (old["size"], old["mtime"]) == (st.st_size, st.st_mtime):
                seen.add(str(path))
                if old["title"] != t["title"]:  # renamed in the recording app since
                    index.upsert_take({**dict(old), "title": t["title"]})
                    _set_title(cfg, old["id"], t["title"], old["title"])
                continue
            info = probe(path)
            clip_id = fingerprint(path)
            if path.stat().st_size != st.st_size:
                continue  # still being written: next time
        except (OSError, ValueError) as e:
            log(f"could not read {path.name}: {e}")
            continue
        started = None if info.captured_known else local_iso(record.get("started_at"))
        index.upsert_take(
            {
                "path": str(path),
                "id": clip_id,
                "root": str(folder),
                "size": st.st_size,
                "mtime": st.st_mtime,
                "duration": info.duration,
                "captured_at": started or info.captured_at,
                "device": device_label(info.device, record, "recorder"),
                "title": t["title"],
            }
        )
        seen.add(str(path))
        if record:
            notes.save_take(cfg, clip_id, {**record, "id": clip_id, "listed_as": path.stem})
        _set_title(cfg, clip_id, t["title"], titles.get(clip_id))
        log(f"listed {path.name}")
    for path, row in before.items():
        if row["root"] == str(folder) and path not in seen and not Path(path).is_file():
            index.remove_take(path)
            log(f"{Path(path).name} is gone, so it is off the list")
    _drop_unused_previews(cfg, index, {r["id"] for r in before.values()})
    return len(seen)


def _drop_unused_previews(cfg: Config, index: Index, ids: set[str]) -> None:
    """A take that is gone and was never filed leaves no preview behind. Its notes stay, small,
    in case it comes back out of the Trash."""
    known = {r["id"] for r in index.clips()} | {r["id"] for r in index.takes()}
    known |= {m["id"] for _d, m in auto.inbox_clips(cfg)}
    for clip_id in ids - known:
        previews.remove_preview(cfg, clip_id)


def rows(index: Index, known: set[str]) -> list[dict]:
    """Listed takes that are still there and not in `known` (a filed copy speaks for both)."""
    out: dict[str, dict] = {}
    for r in index.takes():
        if r["id"] not in known and Path(r["path"]).is_file():
            out.setdefault(r["id"], dict(r))
    return list(out.values())


def describe(
    cfg: Config,
    index: Index,
    log: Log = print,
    transcribe=notes.transcribe,
    describe_fn=None,
) -> None:
    """Thumbnail, preview, transcript and description for each listed take that lacks them. One
    take at a time, so a drive plugged in meanwhile waits for one take at most, and one that
    fails doesn't hold up the others."""
    describe_fn = describe_fn or tagging.describer(cfg)
    for r in rows(index, set()):
        try:
            _describe_one(cfg, index, r, log, transcribe, describe_fn)
        except (OSError, ValueError, subprocess.SubprocessError) as e:
            log(f"could not describe {Path(r['path']).name}: {e}")


def _describe_one(cfg: Config, index: Index, r: dict, log: Log, transcribe, describe_fn) -> None:
    cid, path = r["id"], Path(r["path"])

    def needs_words() -> bool:
        return (
            notes.transcript(cfg, cid) is None
            and cfg.whisper_python.exists()
            and ai.load(cfg).transcribe
        )

    def complete() -> bool:
        return (
            not needs_words()
            and (cfg.thumbs_dir / f"{cid}.jpg").exists()
            and (previews.has_preview(cfg, cid) or previews.failed_path(cfg, cid).exists())
            and (notes.described(cfg, cid) or not ai.load(cfg).describe)
        )

    if complete() or not path.is_file():
        return
    with auto.describe_lock(cfg):
        try:
            make_thumbs(cfg, [r])
        except subprocess.SubprocessError as e:
            log(f"no thumbnail of {path.name}: {e}")
        if not previews.has_preview(cfg, cid) and not previews.failed_path(cfg, cid).exists():
            log(f"making a preview of {path.name}")
            previews.make_preview(cfg, cid, path, r["duration"])
        if needs_words():
            log(f"transcribing {path.name}")
            transcribe(cfg, [{"id": cid, "path": str(path), "duration": r["duration"]}], log=log)
        if notes.described(cfg, cid) or not ai.load(cfg).describe:
            return
        heard = notes.transcript(cfg, cid)
        t = heard or {}
        sheet = tagging.make_sheet(cfg, cid, path, r["duration"])
        clip = {**r, "name": path.name, "camera": cfg.camera_about(r["device"])}
        clip["heard"] = heard is not None
        text = t.get("text", "") if t.get("speech") else ""
        if tagging.nothing_to_go_on(path.name, text, sheet, log):
            return
        note = describe_fn(clip, text, sheet)
        if note:
            # the name the person gave it wins, also one given while this was going on
            title = next((x["title"] for x in index.takes() if x["id"] == cid), r["title"])
            if title:
                note["title"] = title
            note = notes.keep_by_hand(notes.note(cfg, cid) or {}, note)
            tagging.save_note(cfg, cid, note)
            log(f"described {path.name}: {note.get('title')}")


def sync(
    cfg: Config, folder: Path, log: Log = print, describe_fn=describe, only_list: bool = False
) -> int:
    """list_takes, then describe unless only_list. Listing is quick and takes turns; describing
    can take minutes, so it never holds up the next listing."""
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    index = Index(cfg.db_path)
    try:
        with open(cfg.state_dir / "takes.lock", "w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            count = list_takes(cfg, index, folder, log)
        if not only_list:
            try:
                describe_fn(cfg, index, log)
            except (OSError, ValueError, sqlite3.Error) as e:  # a bonus: the takes are listed
                log(f"previews, transcripts or descriptions failed: {e}")
        return count
    finally:
        index.close()
