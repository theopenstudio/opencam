"""The owner's own AI gateway: one address and key for all their apps, instead of Claude Code.

Off unless it is set with `footage ai --gateway=URL`, with the key on the input so it is never in a
list of running programs. The address is in ai.json, the key in the login keychain. When it is on,
it is the only way: nothing goes around it when it fails. Only the words and the contact sheet
(checked for passwords, see covers.py) are sent, as to Claude Code, and it is asked for no tools.
"""

from __future__ import annotations

import base64
import json
import re
import subprocess
import urllib.error
import urllib.parse
import urllib.request
from pathlib import Path

ITEM = ["-s", "opencam.footage.gateway", "-a", "key"]


class Stay(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *_):
        return None  # a key must not follow to another address


web = urllib.request.build_opener(urllib.request.ProxyHandler({}), Stay)


def address(text: str) -> str:
    """The address, tidied. Only https, or http on this Mac: the key and the words go there."""
    clean = text.strip().rstrip("/")
    try:
        u = urllib.parse.urlsplit(clean)
        here = u.scheme == "http" and u.hostname in ("localhost", "127.0.0.1")
        good = u.hostname and (here or u.scheme == "https")
        if good and not (u.username or u.password or u.query or u.fragment) and u.port != 0:
            return clean
    except ValueError:
        pass
    raise ValueError("The gateway's address must be https, or http on this Mac.")


def keep_key(key: str) -> None:
    key = key.strip()
    if not re.fullmatch(r"[\w.~+/=-]{8,500}", key, re.ASCII):
        raise ValueError("The gateway's key is missing or has letters a key can't have.")
    line = " ".join(["add-generic-password", "-U", *ITEM, "-w", key]) + "\n"
    subprocess.run(["security", "-i"], input=line, capture_output=True, text=True, timeout=30)
    if read_key() != key:
        raise ValueError("The gateway's key could not be put in the keychain.")


def read_key() -> str | None:
    cmd = ["security", "find-generic-password", *ITEM, "-w"]
    try:
        out = subprocess.run(cmd, capture_output=True, text=True, timeout=30)
    except (subprocess.SubprocessError, OSError):
        return None
    return out.stdout.strip() or None if out.returncode == 0 else None


def forget_key() -> None:
    subprocess.run(["security", "delete-generic-password", *ITEM], capture_output=True, timeout=30)


def ask(
    at: str, system: str, prompt: str, image: Path | None, model: str, label: str, opener=None
) -> str | None:
    """What it answered, or None."""
    key = read_key()
    if not key:
        return None
    body: dict = {"model": model, "system": system, "input": prompt, "label": label}
    if image is not None:
        data = base64.b64encode(image.read_bytes()).decode()
        body["images"] = [{"type": "image/jpeg", "base64": data}]
    head = {"Authorization": f"Bearer {key}", "Content-Type": "application/json"}
    try:
        url = address(at) + "/v1/ask"
        q = urllib.request.Request(url, json.dumps(body).encode(), head)
        with (opener or web.open)(q, timeout=330) as r:
            said = json.loads(r.read())["output"]
        return said if isinstance(said, str) else None
    except (OSError, ValueError, KeyError, TypeError):
        return None
