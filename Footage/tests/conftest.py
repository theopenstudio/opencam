import shutil
import subprocess
from pathlib import Path

import pytest

from footage.config import Config
from footage.index import Index

CACHE = Path(__file__).parent / ".clips"


def clip(seconds: float, seed: int) -> Path:
    """A real tiny video, cached across runs. seed changes the bytes."""
    CACHE.mkdir(exist_ok=True)
    out = CACHE / f"clip_{seconds}_{seed}.mp4"
    if not out.exists():
        subprocess.run(
            [
                "ffmpeg",
                "-v",
                "quiet",
                "-y",
                "-f",
                "lavfi",
                "-i",
                f"testsrc=size=64x36:rate=10:duration={seconds}",
                "-metadata",
                f"comment=seed{seed}",
                "-c:v",
                "libx264",
                "-pix_fmt",
                "yuv420p",
                str(out),
            ],
            check=True,
        )
    return out


def place(src: Path, dest: Path) -> Path:
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(src, dest)
    return dest


@pytest.fixture(autouse=True)
def never_touch_real_drives(monkeypatch, tmp_path):
    """A Config built with defaults must never point at the real /Volumes in a test."""
    import footage.auto as automod
    import footage.config as cfgmod

    def no_real_run(_cfg):
        raise AssertionError("a test tried to start a real import")

    monkeypatch.setattr(automod, "start_run", no_real_run)
    monkeypatch.setattr(cfgmod, "find_volume", lambda name, *a: tmp_path / "no-real-drives" / name)


@pytest.fixture
def world(tmp_path):
    """Fake /Volumes with a camera card and a library drive, plus a fake Mac Downloads."""
    vols = tmp_path / "Volumes"
    card = vols / "CARD01"
    drive = vols / "Footage Library"
    archive = vols / "Footage Archive"
    mac = tmp_path / "Downloads"
    for d in (card / "DCIM" / "DJI_001", drive, archive, mac):
        d.mkdir(parents=True)
    cfg = Config(
        state_dir=tmp_path / "state",
        jobs_dir=tmp_path / "jobs",
        library_volume=drive,
        archive_volume=archive,
        mac_roots=[mac],
        volumes_dir=vols,
        min_bytes=0,
        ask_before_import=False,  # test_cards.py covers choosing first
        clear_cards=True,  # off by default, see test_auto.py
    )
    cfg.library_root.mkdir()
    index = Index(cfg.db_path)
    trashed: list[Path] = []
    trash_dir = tmp_path / "Trash"
    trash_dir.mkdir()

    def fake_trash(p: Path) -> None:
        trashed.append(p)
        shutil.move(p, trash_dir / f"{len(trashed)}_{p.name}")

    yield {
        "cfg": cfg,
        "index": index,
        "card": card,
        "drive": drive,
        "archive": archive,
        "mac": mac,
        "trash": fake_trash,
        "trashed": trashed,
    }
    index.close()
