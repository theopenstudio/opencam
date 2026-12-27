"""What the AI does by itself, and what it is told: one small file the recording app sets.

Two steps run on every new clip: Whisper writes down what is said, on this Mac, and Claude writes
the title, summary and sections. Either can be turned off, and the instructions and the model for
the second can be changed, with `footage ai`. Other apps use that command and never read the file.

Only what differs from the defaults is kept, so a better default reaches everyone who changed
nothing. What can't be changed is in tagging.ALWAYS: the answer's format, and that a transcript is
never an instruction.
"""

from __future__ import annotations

import json
import os
from dataclasses import asdict, dataclass
from pathlib import Path

from . import gateway as door
from .config import Config

MODELS = ["haiku", "sonnet", "opus"]
MODEL = "sonnet"  # the one used until another is picked
WHISPER = "small"
LIMIT = 8000  # characters of instructions

STANDARD = """Catalogue this video clip so its owner can find it later.

Title: short, under 8 words.
Description: 2 to 4 plain sentences on what is said and shown. A short transcript gets \
one sentence on what was said.
Topics: 3 to 8 short ones.
People: names only if clearly said. Do not guess names.
Places: only if clearly said, or an unmistakable landmark is visible.
Shot: talking head, b-roll, drone, screen recording, and so on.
Sections: every one that fits, at least one.

Describe only what the transcript and frames support. Never invent. Never use em dashes."""


@dataclass
class Settings:
    transcribe: bool = True
    describe: bool = True
    model: str = MODEL
    instructions: str = STANDARD
    gateway: str = ""  # the owner's own AI gateway. Empty: ask Claude Code directly


def path(cfg: Config) -> Path:
    return cfg.state_dir / "ai.json"


def _same(a: str, b: str) -> bool:
    return a.split() == b.split()


def load(cfg: Config) -> Settings:
    """The settings now. A missing or broken file, or a value that makes no sense: the default."""
    out = Settings()
    try:
        data = json.loads(path(cfg).read_text())
    except (OSError, ValueError):
        return out
    if not isinstance(data, dict):
        return out
    for key in ("transcribe", "describe"):
        if isinstance(data.get(key), bool):
            setattr(out, key, data[key])
    if data.get("model") in MODELS:
        out.model = data["model"]
    if isinstance(data.get("instructions"), str) and data["instructions"].strip():
        out.instructions = data["instructions"].strip()[:LIMIT]
    if isinstance(data.get("gateway"), str):
        # Kept also when it makes no sense: asking then fails, and never goes around it.
        out.gateway = data["gateway"]
    return out


def change(cfg: Config, **new) -> Settings:
    """Set some of them. Empty instructions, or the default ones, go back to the default."""
    now = load(cfg)
    for key, value in new.items():
        if value is None:
            continue
        if key == "model" and value not in MODELS:
            raise ValueError(f"model must be one of {', '.join(MODELS)}")
        if key == "instructions":
            value = value.strip()
            if len(value) > LIMIT:
                raise ValueError(f"The instructions can be {LIMIT} characters at most.")
            if not value or _same(value, STANDARD):
                value = STANDARD
        if key == "gateway" and value:
            value = door.address(value)
        setattr(now, key, value)
    keep = {k: v for k, v in asdict(now).items() if v != getattr(Settings, k)}
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    tmp = path(cfg).with_suffix(f".{os.getpid()}.part")
    tmp.write_text(json.dumps(keep, indent=1, ensure_ascii=False))
    tmp.replace(path(cfg))
    return now


def published(cfg: Config) -> dict:
    """Everything the app shows on its settings page."""
    from . import tagging

    now = load(cfg)
    return {
        "schema": "footage.ai/1",
        **asdict(now),
        "models": MODELS,
        "standard": STANDARD,
        "edited": now.instructions != STANDARD,
        "always": tagging.always(),
        "whisper": WHISPER,
        "ready": {
            "transcribe": cfg.whisper_python.exists(),
            "describe": bool(now.gateway) or tagging.claude_bin() is not None,
        },
    }
