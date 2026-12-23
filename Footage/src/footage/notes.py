"""What a clip says and is about. Transcripts come from local faster-whisper; titles, summaries
and topics are written by Claude agents (the footage skill dispatches them) into notes files.

Both live on the Mac under ~/.footage, keyed by clip ID, and are copied into the sidecar when
the clip is imported or archived.
"""

from __future__ import annotations

import json
import os
import subprocess
from collections.abc import Callable
from importlib import resources
from pathlib import Path

from . import sections
from .activity import activity
from .config import Config

NOTE_FIELDS = (
    "title",
    "summary",
    "topics",
    "people",
    "places",
    "shot",
    "speech",
    "sections",
    "tags",
    "status",
    "idea",
)
# What you set by hand on the library page. Never written by the describing agents.
STATUSES = {"edit": "Need to edit", "later": "For later", "storage": "For storage"}
# Note field -> sidecar key. The sidecar already has a "status" (inbox/archive) of its own.
SIDECAR_KEYS = {
    "title": "title",
    "summary": "summary",
    "topics": "topics",
    "people": "people",
    "places": "places",
    "shot": "shot",
    "sections": "sections",
    "tags": "tags",
    "status": "clip_status",
    "idea": "idea",
}


def clean_tags(raw) -> list[str]:
    """Free-form tags: trimmed, one space between words, no duplicates (case-blind), capped."""
    if not isinstance(raw, list):
        return []
    out: dict[str, str] = {}
    for t in raw:
        t = " ".join(str(t).split())[:40]
        if t and t.lower() not in out:
            out[t.lower()] = t
    return list(out.values())[:30]


def transcripts_dir(cfg: Config) -> Path:
    return cfg.state_dir / "transcripts"


def notes_dir(cfg: Config) -> Path:
    return cfg.state_dir / "notes"


def takes_dir(cfg: Config) -> Path:
    return cfg.state_dir / "takes"


def read_json(path: Path) -> dict | None:
    try:
        return json.loads(path.read_text())
    except (OSError, json.JSONDecodeError):
        return None


def transcript(cfg: Config, clip_id: str) -> dict | None:
    return read_json(transcripts_dir(cfg) / f"{clip_id}.json")


def note(cfg: Config, clip_id: str) -> dict | None:
    return read_json(notes_dir(cfg) / f"{clip_id}.json")


def clips_to_transcribe(plan: dict, cfg: Config, include_projects=False) -> list[dict]:
    """One entry per distinct fingerprint, longest first, skipping ones already done."""
    out: dict[str, dict] = {}
    for i in plan["items"]:
        if i["category"] == "project" and not include_projects:
            continue
        if (transcripts_dir(cfg) / f"{i['id']}.json").exists():
            continue
        if Path(i["path"]).exists():
            out.setdefault(i["id"], {"id": i["id"], "path": i["path"], "duration": i["duration"]})
    return sorted(out.values(), key=lambda c: -(c["duration"] or 0))


def transcribe(
    cfg: Config, clips: list[dict], model: str = "small", log: Callable[[str], None] = print
) -> tuple[int, list[str]]:
    """Run the worker in the WhisperX env. Returns (done, errors)."""
    python = cfg.whisper_python
    if not python.exists():
        raise FileNotFoundError(f"no WhisperX env at {python}")
    if not clips:
        return 0, []
    with activity(cfg, "Footage transcript", f"{len(clips)} clips", model, local=True) as job:
        done, errors = _transcribe(cfg, clips, model, log)
        job["result"] = f"{done - len(errors)} of {len(clips)} clips transcribed"
        if errors or done != len(clips):
            job["state"] = "failed"
        return done, errors


def _transcribe(cfg: Config, clips: list[dict], model: str, log: Callable[[str], None]):
    python = cfg.whisper_python
    worker = resources.files("footage").joinpath("transcribe_worker.py")
    job = {"model": model, "out_dir": str(transcripts_dir(cfg)), "clips": clips}
    proc = subprocess.Popen(
        [str(python), str(worker)], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True
    )
    assert proc.stdin and proc.stdout
    proc.stdin.write(json.dumps(job))
    proc.stdin.close()
    done, errors = 0, []
    names = {c["id"]: Path(c["path"]).name for c in clips}
    try:
        for line in proc.stdout:
            try:
                evt = json.loads(line)
            except json.JSONDecodeError:
                continue
            done += 1
            name = names.get(evt.get("id"), evt.get("id"))
            if evt.get("ok"):
                log(f"  transcribed {done}/{len(clips)}: {name} ({evt['seconds']} s)")
            else:
                errors.append(f"{name}: {evt.get('error')}")
                log(f"  failed {done}/{len(clips)}: {name}: {evt.get('error')}")
    except BaseException:  # stopped by the person: the worker stops too
        proc.kill()
        raise
    finally:
        proc.wait()
    return done, errors


def validate_note(data: dict) -> dict:
    """Keep only known fields with the right shapes, so a sloppy agent can't break the page."""
    out: dict = {}
    for key in ("title", "summary", "shot"):
        if isinstance(data.get(key), str):
            out[key] = data[key].strip()[:2000]
    for key in ("topics", "people", "places"):
        if isinstance(data.get(key), list):
            out[key] = [str(x).strip()[:80] for x in data[key] if str(x).strip()][:12]
    if isinstance(data.get("speech"), bool):
        out["speech"] = data["speech"]
    if picked := sections.clean(data.get("sections")):
        out["sections"] = picked
    if tags := clean_tags(data.get("tags")):
        out["tags"] = tags
    if data.get("status") in STATUSES:
        out["status"] = data["status"]
    if isinstance(data.get("idea"), str) and data["idea"].strip():
        out["idea"] = data["idea"].strip()[:200]
    return out


def others(note: dict) -> dict:
    """What a note holds besides the fields above: which were set by hand, where it is used."""
    return {k: v for k, v in note.items() if k not in NOTE_FIELDS}


def keep_by_hand(old: dict, described: dict) -> dict:
    """A fresh description, without losing what a person set on the clip before it was made."""
    hand = {"tags", "status", "idea", *(old.get("by_hand") or [])}
    return {**described, **others(old), **{k: old[k] for k in hand if k in old}}


def described(cfg: Config, clip_id: str) -> bool:
    """Whether a description was made. A clip tagged or titled by hand before it was described
    has a note too, and still gets one."""
    n = note(cfg, clip_id)
    if n is None:
        return False
    hand = {"tags", "status", "idea", "used_in", "by_hand", *(n.get("by_hand") or [])}
    return bool(set(n) - hand)


def save_note(cfg: Config, clip_id: str, note: dict) -> None:
    d = notes_dir(cfg)
    d.mkdir(parents=True, exist_ok=True)
    tmp = d / f"{clip_id}.{os.getpid()}.part"
    tmp.write_text(json.dumps(note, indent=1, ensure_ascii=False))
    tmp.replace(d / f"{clip_id}.json")


def save_take(cfg: Config, clip_id: str, take: dict) -> None:
    d = takes_dir(cfg)
    d.mkdir(parents=True, exist_ok=True)
    tmp = d / f"{clip_id}.{os.getpid()}.part"
    tmp.write_text(json.dumps(take, indent=1))
    tmp.replace(d / f"{clip_id}.json")


def update_sidecar(clip_path: Path, note: dict, transcript: dict | None = None) -> bool:
    """Copy note fields (and an edited transcript) into the clip's sidecar, if its drive is
    plugged in. A field missing from the note is cleared in the sidecar too, so removing the
    last tag, the last section or the status sticks."""
    side = clip_path.with_suffix(".json")
    if not side.is_file():
        return False
    try:
        data = json.loads(side.read_text())
    except (OSError, json.JSONDecodeError):
        return False
    for field, key in SIDECAR_KEYS.items():
        if field in note:
            data[key] = note[field]
        elif field in ("tags", "status", "idea", "sections"):
            data.pop(key, None)
    if transcript is not None:
        data["transcript"] = {
            "model": transcript.get("model"),
            "language": transcript.get("language"),
            "segments": transcript.get("segments", []),
        }
    tmp = side.with_suffix(".json.part")
    tmp.write_text(json.dumps(data, indent=2))
    tmp.replace(side)
    return True


def used_in(note: dict | None) -> list:
    """The videos a clip is in: {"id", "title"} each, or plain names from before."""
    raw = (note or {}).get("used_in")
    return raw if isinstance(raw, list) else []


def update_used_in(clip_path: Path, videos: list) -> None:
    """Copy the list into the clip's sidecar, if its drive is plugged in."""
    side = clip_path.with_suffix(".json")
    data = read_json(side) if side.is_file() else None
    if not isinstance(data, dict) or used_in(data) == videos:
        return
    data["used_in"] = videos
    tmp = side.with_suffix(".json.part")
    tmp.write_text(json.dumps(data, indent=2))
    tmp.replace(side)


def note_from_sidecar(side: dict) -> dict:
    """The note a sidecar carries, for rebuilding a Mac note that went missing."""
    note = validate_note({f: side.get(k) for f, k in SIDECAR_KEYS.items() if side.get(k)})
    return {**note, **({"used_in": used_in(side)} if used_in(side) else {})}


def for_sidecar(cfg: Config, clip_id: str) -> dict:
    """Fields merged into a clip's sidecar when it is copied."""
    extra: dict = {}
    t = transcript(cfg, clip_id)
    if t:
        extra["transcript"] = {
            "model": t.get("model"),
            "language": t.get("language"),
            "segments": t.get("segments", []),
        }
    n = note(cfg, clip_id)
    if n:
        clean = validate_note(n)
        extra.update({SIDECAR_KEYS[k]: v for k, v in clean.items() if k in SIDECAR_KEYS})
        if used_in(n):
            extra["used_in"] = used_in(n)
    # so a take moved onto a card (no sidecar there) gets its record back when it returns
    if take := read_json(takes_dir(cfg) / f"{clip_id}.json"):
        extra["take"] = take
    return extra
