"""Where things live. Generic defaults; ~/.footage/config.toml sets this machine's own.

Example config.toml:

    library_volume_name = "MyDrive"        # prefix match: "MyDrive" or "MyDrive (2)"
    archive_volume_name = "MyArchive"
    ask_before_import = true               # false: copy every new card clip without asking
    clear_cards = false                    # true: after a clip is filed on the library drive and
                                           # its copy is checked, delete it from the camera card
    ideas_dir = "~/Notes/ideas"            # optional: folders a clip can be linked to
    ideas_dirs = ["~/Notes/ideas", "~/Notes/published"]   # or several: an idea keeps its
                                           # link when its folder moves from one to another

    [cameras.mycard]                        # key: a device slug (card volume name, folder, model)
    label = "Osmo"                          # short name on the library page
    about = "DJI Osmo, a handheld camera"   # what the camera is, for clip descriptions
    card = "Osmo card"                      # what to call its card on the page

    [sections]                              # replaces the default shelves (see sections.py)
    "B-roll" = "scenery, cutaways, nobody talking to the camera"
    "Paris" = "filmed in Paris"

    [section_aliases]                       # extra search words for a section
    paname = "Paris"
"""

from __future__ import annotations

import os
import tomllib
from dataclasses import dataclass, field
from pathlib import Path

VIDEO_EXTS = {".mp4", ".mov", ".m4v", ".mts", ".mxf", ".avi", ".mkv", ".insv", ".360"}
# Files a camera writes beside each clip, same name, different extension.
# KEEP ones (separate mic audio) are copied and checked with the clip.
# DROP ones (low-res previews, thumbnails) are cleared with the clip, never imported.
KEEP_COMPANION_EXTS = {".wav"}
DROP_COMPANION_EXTS = {".lrf", ".thm", ".srt", ".lrv"}
COMPANION_EXTS = KEEP_COMPANION_EXTS | DROP_COMPANION_EXTS
# Folders never worth walking on the Mac.
SKIP_DIRS = {
    "Library",
    "node_modules",
    ".git",
    ".venv",
    "venv",
    "__pycache__",
    ".Trash",
    "Photos Library.photoslibrary",
    ".cache",
}
TAKES_SUFFIX = ".ftc"  # a recording app's project folder: its takes are only ever read
SKIP_DIR_SUFFIXES = (
    ".app",
    ".fcpbundle",
    ".photoslibrary",
    ".imovielibrary",
    ".prproj",
    TAKES_SUFFIX,
)


def is_take_path(path: Path) -> bool:
    """Whether a file is inside a recording app's project, however the path is spelled. Asked
    right before anything is trashed, deleted or renamed, because the list of takes can be out
    of date (a project moved since, or a part of a take, which is never listed)."""
    return any(
        part.lower().endswith(TAKES_SUFFIX) for p in (path, path.resolve()) for part in p.parts[:-1]
    )


DEFAULT_LIBRARY_VOLUME = "Footage Library"
DEFAULT_ARCHIVE_VOLUME = "Footage Archive"
DEFAULT_CAMERAS: dict[str, dict] = {
    "dji": {"label": "DJI", "about": "a DJI camera"},
    "unknown": {"label": "Other", "about": "an unknown camera"},
}


def find_whisper() -> Path:
    """The Python that has faster-whisper: the one OpenCam's setup makes, else a WhisperX one."""
    made = Path.home() / ".footage" / "whisper" / "bin" / "python"
    older = Path.home() / ".cache" / "whisperx-env" / "bin" / "python"
    return older if older.exists() and not made.exists() else made


def find_volume(prefix: str, volumes: Path = Path("/Volumes")) -> Path:
    """A drive can mount as "Name" or "Name (2)" depending on how it was named: match the prefix."""
    exact = volumes / prefix
    if exact.is_dir():
        return exact
    for vol in sorted(volumes.glob(prefix + "*")):
        if vol.is_dir():
            return vol
    return exact


@dataclass
class Config:
    state_dir: Path = field(default_factory=lambda: Path.home() / ".footage")
    library_volume: Path = field(default_factory=lambda: find_volume(DEFAULT_LIBRARY_VOLUME))
    library_dirname: str = "Footage Library"
    archive_volume: Path = field(default_factory=lambda: find_volume(DEFAULT_ARCHIVE_VOLUME))
    archive_dirname: str = "Footage Archive"
    mac_roots: list[Path] = field(
        default_factory=lambda: [Path.home() / d for d in ("Downloads", "Desktop", "Movies")]
    )
    volumes_dir: Path = Path("/Volumes")
    whisper_python: Path = field(default_factory=find_whisper)
    junk_seconds: float = 4.0
    min_bytes: int = 1_000_000
    ask_before_import: bool = True  # card clips wait for Keep or Delete on the library page
    clear_cards: bool = False  # delete a card clip by itself once its library copy checks out
    cameras: dict[str, dict] = field(default_factory=lambda: dict(DEFAULT_CAMERAS))
    # When set, the drive is looked up by name again whenever its path is gone, so a long-lived
    # process (the library page) notices a drive plugged in after it started.
    library_volume_name: str | None = None
    archive_volume_name: str | None = None
    ideas_dir: Path | None = None
    ideas_dirs: list[Path] = field(default_factory=list)
    # AIActivity in OpenCam reads this even when the Footage index lives elsewhere.
    jobs_dir: Path = field(
        default_factory=lambda: Path.home() / "Library/Application Support/Free the Cam/AI Jobs"
    )

    @property
    def idea_roots(self) -> list[Path]:
        """Every folder ideas are read from: ideas_dirs, then ideas_dir, each once."""
        roots = list(self.ideas_dirs) + ([self.ideas_dir] if self.ideas_dir else [])
        roots = list(dict.fromkeys(roots))
        # a folder that holds another one in the list would show every idea twice
        return [r for r in roots if not any(r in other.parents for other in roots)]

    def refresh_volumes(self) -> None:
        """Re-resolve drives given by name whose remembered path is not mounted right now."""
        for attr in ("library_volume", "archive_volume"):
            name = getattr(self, attr + "_name")
            if name and not getattr(self, attr).is_dir():
                setattr(self, attr, find_volume(name, self.volumes_dir))

    def camera(self, device: str | None) -> dict:
        return self.cameras.get((device or "").lower(), {})

    def camera_about(self, device: str | None) -> str:
        return self.camera(device).get("about") or device or "unknown camera"

    @property
    def library_root(self) -> Path:
        return self.library_volume / self.library_dirname

    @property
    def archive_root(self) -> Path:
        return self.archive_volume / self.archive_dirname

    def root_for(self, action: str) -> Path:
        """Where a location's clips live: "library", "archive", or "card:<volume name>" for a
        clip you chose to keep on a camera card (its rel_path is relative to the card)."""
        if action.startswith("card:"):
            return self.volumes_dir / action[5:]
        return self.archive_root if action == "archive" else self.library_root

    def volume_for(self, location: str) -> Path:
        if location.startswith("card:"):
            return self.volumes_dir / location[5:]
        return self.archive_volume if location == "archive" else self.library_volume

    @property
    def db_path(self) -> Path:
        return self.state_dir / "library.db"

    @property
    def plans_dir(self) -> Path:
        return self.state_dir / "plans"

    @property
    def thumbs_dir(self) -> Path:
        return self.state_dir / "thumbs"

    @property
    def previews_dir(self) -> Path:
        """Small playable copies of every clip, on the Mac (see previews.py)."""
        return self.state_dir / "previews"


def load(path: Path | None = None) -> Config:
    cfg = Config()
    if env := os.environ.get("FOOTAGE_STATE_DIR"):
        cfg.state_dir = Path(env).expanduser()
    path = path or cfg.state_dir / "config.toml"
    cfg.library_volume_name = DEFAULT_LIBRARY_VOLUME
    cfg.archive_volume_name = DEFAULT_ARCHIVE_VOLUME
    if path.exists():
        data = tomllib.loads(path.read_text())
        for key in (
            "state_dir",
            "library_volume",
            "archive_volume",
            "volumes_dir",
            "whisper_python",
            "ideas_dir",
        ):
            if key in data:
                setattr(cfg, key, Path(data[key]).expanduser())
        if isinstance(data.get("ideas_dirs"), list):
            cfg.ideas_dirs = [Path(p).expanduser() for p in data["ideas_dirs"]]
        if "mac_roots" in data:
            cfg.mac_roots = [Path(p).expanduser() for p in data["mac_roots"]]
        for key in (
            "library_dirname",
            "archive_dirname",
            "junk_seconds",
            "min_bytes",
            "ask_before_import",
        ):
            if key in data:
                setattr(cfg, key, data[key])
        cfg.clear_cards = data.get("clear_cards") is True  # it deletes: only a plain true counts
        for role, default in (
            ("library", DEFAULT_LIBRARY_VOLUME),
            ("archive", DEFAULT_ARCHIVE_VOLUME),
        ):
            if f"{role}_volume" not in data:
                name = data.get(f"{role}_volume_name", default)
                setattr(cfg, f"{role}_volume_name", name)
                setattr(cfg, f"{role}_volume", find_volume(name, cfg.volumes_dir))
            else:  # a fixed path: never looked up again
                setattr(cfg, f"{role}_volume_name", None)
        if "sections" in data or "section_aliases" in data:
            from . import sections

            sections.configure(data.get("sections"), data.get("section_aliases"))
        for name, info in (data.get("cameras") or {}).items():
            if isinstance(info, dict):
                cfg.cameras[name.lower()] = {k: str(v) for k, v in info.items()}
    return cfg
