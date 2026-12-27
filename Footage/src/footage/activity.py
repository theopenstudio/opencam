"""Publish the same local run metadata as OpenCam's AIActivity, even during auto-import."""

import json
import os
import time
import uuid
from collections.abc import Iterator
from contextlib import contextmanager

from .config import Config


@contextmanager
def activity(
    cfg: Config,
    process: str,
    item: str,
    model: str,
    *,
    local: bool = False,
    gateway: bool = False,
) -> Iterator[dict]:
    folder = cfg.jobs_dir / ("AI_" + str(uuid.uuid4()))
    record = {
        "process": process,
        "title": f"{process} · {item[:160]}",
        "tool": "faster-whisper" if local else "AI gateway" if gateway else "Claude Code",
        "location": "On this Mac" if local else "Third party · Anthropic",
        "model": model,
        "started": time.time(),
        "pid": os.getpid(),
        "state": "working",
    }

    def write() -> None:
        # A logging error must never interrupt an import.
        try:
            folder.mkdir(parents=True, exist_ok=True)
            tmp = folder / "run.tmp"
            tmp.write_text(json.dumps(record))
            tmp.replace(folder / "run.json")
        except OSError:
            pass

    write()
    try:
        yield record
    except BaseException as exc:
        record["state"] = "stopped" if isinstance(exc, KeyboardInterrupt) else "failed"
        record["result"] = type(exc).__name__
        raise
    finally:
        if record["state"] == "working":
            record["state"] = "done" if record.get("result") else "failed"
            record.setdefault("result", "No result returned")
        record["ended"] = time.time()
        write()
