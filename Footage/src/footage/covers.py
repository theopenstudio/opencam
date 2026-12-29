"""Covers keys and passwords on pictures before any picture leaves the Mac, with OpenCam.

`OpenCam --cover-keys <in> <out> [<in> <out> ...]` reads each png or jpg, writes it again at the
same size with what looks like a key or password blacked out, prints {"covered": n} and exits 0,
only when every picture was read, checked and written. It opens no window. Only an app whose
Info.plist says OpenCamCoversKeys knows this: an older one would open its window, so the plist is
read before every run. Nothing about what was on a picture is read or logged here.
"""

from __future__ import annotations

import json
import plistlib
import subprocess
from pathlib import Path
from xml.parsers.expat import ExpatError

APPS = [Path.home() / "Applications" / "OpenCam.app", Path("/Applications/OpenCam.app")]
BUNDLE_ID = "local.recorder"
TIMEOUT = 120


def find_app() -> Path | None:
    """The program of the first installed OpenCam that can check pictures, or None."""
    for app in APPS:
        try:
            with open(app / "Contents" / "Info.plist", "rb") as f:
                info = plistlib.load(f)
        except (OSError, ValueError, ExpatError):
            continue
        if not isinstance(info, dict) or info.get("CFBundleIdentifier") != BUNDLE_ID:
            continue
        name = info.get("CFBundleExecutable")
        if info.get("OpenCamCoversKeys") is not True or not isinstance(name, str):
            continue
        program = app / "Contents" / "MacOS" / name
        if program.is_file():
            return program
    return None


def cover(pairs: list[tuple[Path, Path]], timeout: float | None = None) -> int | None:
    """Write a covered copy of each (picture, out). How many places were covered, or None when
    the pictures could not be checked: then none of the outs may be used."""
    program = find_app()
    if program is None or any(out.exists() for _in, out in pairs):
        return None
    cmd = [str(program), "--cover-keys", *(str(p) for pair in pairs for p in pair)]
    try:
        done = subprocess.run(cmd, capture_output=True, timeout=timeout or TIMEOUT, check=False)
        if done.returncode != 0:
            return None
        covered = json.loads(done.stdout)["covered"]
        if type(covered) is not int or not all(o.is_file() and o.stat().st_size for _i, o in pairs):
            return None
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        return None
    return covered
