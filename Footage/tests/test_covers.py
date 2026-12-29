"""No picture goes to Claude that was not checked for keys and passwords."""

import json
import shutil
import subprocess
from pathlib import Path

import pytest

from footage import auto, covers, notes, recorded, tagging

from .conftest import COPIES, clip, fake_app, place
from .test_auto import put_card_clip
from .test_recorded import listed, make_take
from .test_tagging import fake_run

FAILS = "exit 1\n"
SKIPPED = "its pictures could not be checked for passwords, and it has no words"


def use(monkeypatch, *apps):
    monkeypatch.setattr(covers, "APPS", list(apps))


def paints(seen: Path) -> str:
    """A checker that notes each picture it is given and paints over all of it."""
    return f"""shift
while [ $# -ge 2 ]; do
  cp "$1" "{seen}/$(basename "$1")"
  dirname "$1" >> "{seen}/folders"
  "{shutil.which("ffmpeg")}" -v error -y -i "$1" -vf drawbox=c=red:t=fill "$2" || exit 1
  shift 2
done
echo '{{"covered": 4}}'
"""


def png_size(path: Path) -> tuple[int, int]:
    head = path.read_bytes()[:24]
    return int.from_bytes(head[16:20]), int.from_bytes(head[20:24])


def pixels(path: Path) -> bytes:
    cmd = ["ffmpeg", "-v", "error", "-i", str(path), "-f", "rawvideo", "-pix_fmt", "rgb24", "-"]
    return subprocess.run(cmd, capture_output=True, check=True).stdout


def old_sheet(cfg, clip_id: str) -> Path:
    old = tagging.sheets_dir(cfg) / f"{clip_id}.jpg"
    old.parent.mkdir(parents=True, exist_ok=True)
    old.write_bytes(b"never checked")
    return old


def words(cfg, clip_id: str, text: str) -> None:
    doc = notes.transcripts_dir(cfg) / f"{clip_id}.json"
    doc.parent.mkdir(parents=True, exist_ok=True)
    doc.write_text(json.dumps({"speech": True, "text": text}))


def row(clip_id="a", **more):
    base = {"id": clip_id, "name": f"{clip_id}.mp4", "path": "/no/such/clip.mp4"}
    return {**base, "available": False, "has_transcript": True, "text": "", **more}


def preview(cfg, clip_id: str) -> None:
    place(clip(5, 4), cfg.previews_dir / f"{clip_id}.mp4")


def asked(seen):
    def describe(_clip, text, sheet):
        seen.append((text, sheet))
        return {"title": "T", "topics": ["x"]}

    return describe


# --- finding the app --------------------------------------------------------------------------


@pytest.mark.parametrize(
    "info",
    [
        {"CFBundleIdentifier": "local.other"},
        {"OpenCamCoversKeys": None},
        {"OpenCamCoversKeys": False},
        {"OpenCamCoversKeys": "true"},
        {"CFBundleExecutable": None},
        {"CFBundleExecutable": "Gone"},
    ],
)
def test_an_app_that_does_not_say_it_can_is_never_run(tmp_path, monkeypatch, info):
    ran = tmp_path / "ran"
    use(monkeypatch, fake_app(tmp_path, f'touch "{ran}"\n', **info))
    (tmp_path / "in.png").write_bytes(b"x")
    assert covers.find_app() is None
    assert covers.cover([(tmp_path / "in.png", tmp_path / "out.png")]) is None
    assert not ran.exists()


def test_the_first_app_that_can_is_used(tmp_path, monkeypatch):
    broken = fake_app(tmp_path / "broken")
    (broken / "Contents" / "Info.plist").write_text("<?xml version='1.0'?><plist><dict>")
    old = fake_app(tmp_path / "old", OpenCamCoversKeys=None)
    good = fake_app(tmp_path / "good")
    later = fake_app(tmp_path / "later")
    use(monkeypatch, tmp_path / "none" / "OpenCam.app", broken, old, good, later)
    assert covers.find_app() == good / "Contents" / "MacOS" / "OpenCam"


# --- running it -------------------------------------------------------------------------------


def one_pair(folder: Path):
    (folder / "in.png").write_bytes(b"a picture")
    return [(folder / "in.png", folder / "out.png")]


def test_a_checker_that_covers(tmp_path, monkeypatch):
    args = tmp_path / "args"
    use(monkeypatch, fake_app(tmp_path, f'echo "$@" > "{args}"\n' + COPIES))
    pairs = one_pair(tmp_path)
    assert covers.cover(pairs) == 0
    assert pairs[0][1].read_bytes() == b"a picture"
    assert args.read_text().split() == ["--cover-keys", str(pairs[0][0]), str(pairs[0][1])]


@pytest.mark.parametrize(
    "script",
    [
        FAILS,
        'cp "$2" "$3"; echo \'{"covered": 1}\'; exit 2\n',
        "echo '{\"covered\": 1}'\n",  # says so, writes nothing
        ': > "$3"; echo \'{"covered": 1}\'\n',  # writes an empty picture
        'cp "$2" "$3"\n',  # no answer
        'cp "$2" "$3"; echo done\n',
        'cp "$2" "$3"; echo \'{"covered": "1"}\'\n',
        'cp "$2" "$3"; echo \'[1]\'\n',
        "exec sleep 30\n",
    ],
)
def test_a_check_that_did_not_work_is_none(tmp_path, monkeypatch, script):
    use(monkeypatch, fake_app(tmp_path, script))
    assert covers.cover(one_pair(tmp_path), timeout=0.5) is None


def test_a_picture_left_from_before_does_not_count(tmp_path, monkeypatch):
    use(monkeypatch, fake_app(tmp_path, "echo '{\"covered\": 0}'\n"))
    pairs = one_pair(tmp_path)
    pairs[0][1].write_bytes(b"old")
    assert covers.cover(pairs) is None


# --- the sheet --------------------------------------------------------------------------------


def test_the_sheet_is_tiled_from_what_the_checker_gave_back(world, tmp_path, monkeypatch):
    cfg = world["cfg"]
    seen = tmp_path / "seen"
    seen.mkdir()
    use(monkeypatch, fake_app(tmp_path / "apps", paints(seen)))
    sheet = tagging.make_sheet(cfg, "abc", place(clip(5, 4), world["mac"] / "a.mp4"), 5)
    assert sheet == tagging.sheets_dir(cfg) / "abc.covered.jpg"
    stills = sorted(seen.glob("*.png"))
    assert len(stills) == 4 and {png_size(p) for p in stills} == {(64, 36)}  # full size
    rgb = pixels(sheet)
    assert len(rgb) == 960 * 540 * 3  # 2x2, each 480 wide
    assert min(rgb[0::3]) > 200 and max(rgb[1::3]) < 60 and max(rgb[2::3]) < 60
    (folder,) = set((seen / "folders").read_text().split("\n")) - {""}
    assert not Path(folder).exists()
    assert list(tagging.sheets_dir(cfg).iterdir()) == [sheet]


@pytest.mark.parametrize("script", [FAILS, "exec sleep 30\n"])
def test_a_failed_check_leaves_no_sheet_and_no_stills(world, tmp_path, monkeypatch, script):
    cfg = world["cfg"]
    note = tmp_path / "folder"
    use(monkeypatch, fake_app(tmp_path / "apps", f'dirname "$2" > "{note}"\n' + script))
    monkeypatch.setattr(covers, "TIMEOUT", 0.5)
    old = old_sheet(cfg, "abc")
    assert tagging.make_sheet(cfg, "abc", place(clip(5, 4), world["mac"] / "a.mp4"), 5) is None
    assert not Path(note.read_text().strip()).exists()
    assert list(tagging.sheets_dir(cfg).iterdir()) == [old]


def test_no_checker_means_no_ffmpeg(world, monkeypatch):
    src = place(clip(5, 4), world["mac"] / "a.mp4")
    use(monkeypatch)
    old = old_sheet(world["cfg"], "abc")
    monkeypatch.setattr(subprocess, "run", lambda *a, **k: pytest.fail("ran a program"))
    assert tagging.make_sheet(world["cfg"], "abc", src, 5) is None
    assert old.exists()


def test_a_covered_sheet_is_reused_and_replaces_the_unchecked_one(world, monkeypatch):
    cfg = world["cfg"]
    old = old_sheet(cfg, "abc")
    src = place(clip(5, 4), world["mac"] / "a.mp4")
    sheet = tagging.make_sheet(cfg, "abc", src, 5)
    assert sheet != old and sheet.stat().st_size > 0 and not old.exists()
    use(monkeypatch)  # it was checked, so it stays good with the app gone
    old_sheet(cfg, "abc")
    assert tagging.make_sheet(cfg, "abc", src, 5) == sheet and not old.exists()


def test_a_clip_that_cannot_be_read_has_no_sheet(world):
    broken = world["mac"] / "broken.mp4"
    broken.write_bytes(b"not a video")
    assert tagging.make_sheet(world["cfg"], "abc", broken, 5) is None
    assert list(tagging.sheets_dir(world["cfg"]).iterdir()) == []


def test_claude_is_told_the_black_boxes_are_on_purpose(tmp_path):
    sheet = tmp_path / "s.jpg"
    sheet.write_bytes(b"\xff\xd8")
    seen: dict = {}
    man = {"name": "x.mp4", "duration": 3}
    tagging.describe_clip(man, "hi", sheet, run=fake_run('{"title": "T"}', seen))
    assert "Black boxes" in json.loads(seen["input"])["message"]["content"][-1]["text"]


# --- what reaches Claude ----------------------------------------------------------------------


def test_words_only_go_to_claude_when_the_check_fails(world, tmp_path, monkeypatch):
    w = world
    put_card_clip(w)
    auto.pull(w["cfg"], w["index"], log=lambda _m: None)
    ((_folder, man),) = auto.inbox_clips(w["cfg"])
    words(w["cfg"], man["id"], "hello there")
    old_sheet(w["cfg"], man["id"])
    use(monkeypatch, fake_app(tmp_path / "apps", FAILS))
    seen: dict = {}
    claude = fake_run('{"title": "T"}', seen)

    def describe(m, text, sheet):
        return tagging.describe_clip(m, text, sheet, run=claude)

    auto.describe(w["cfg"], log=lambda _m: None, describe_fn=describe)
    (block,) = json.loads(seen["input"])["message"]["content"]
    assert block["type"] == "text" and "hello there" in block["text"]


def test_a_silent_clip_with_no_picture_waits_for_the_checker(world, monkeypatch):
    w = world
    put_card_clip(w)
    auto.pull(w["cfg"], w["index"], log=lambda _m: None)
    ((_folder, man),) = auto.inbox_clips(w["cfg"])
    apps, seen, log = covers.APPS, [], []
    use(monkeypatch)
    auto.describe(w["cfg"], log=log.append, describe_fn=asked(seen))
    assert seen == [] and notes.note(w["cfg"], man["id"]) is None
    assert f"could not describe {man['name']}: {SKIPPED}" in log
    use(monkeypatch, *apps)
    auto.describe(w["cfg"], log=log.append, describe_fn=asked(seen))
    ((_text, sheet),) = seen
    assert sheet.name.endswith(".covered.jpg") and notes.note(w["cfg"], man["id"])


def test_a_silent_take_with_no_picture_waits_too(world, monkeypatch):
    w = world
    make_take(w, "REC_1", 61)
    listed(w)
    apps, seen, log = covers.APPS, [], []

    def go():
        recorded.describe(w["cfg"], w["index"], log.append, lambda *_a, **_k: None, asked(seen))

    use(monkeypatch)
    go()
    assert seen == [] and f"could not describe REC_1.mov: {SKIPPED}" in log
    use(monkeypatch, *apps)
    go()
    ((_text, sheet),) = seen
    assert sheet.name.endswith(".covered.jpg")


def test_backfill_only_ever_sends_a_covered_sheet(world, monkeypatch):
    cfg = world["cfg"]
    apps, seen, log = covers.APPS, [], []
    old_sheet(cfg, "a")
    old_sheet(cfg, "b")
    preview(cfg, "a")

    def rows():
        return [row("a"), row("b", speech=True, text="we talk")]

    def go(rs):
        tagging.backfill(cfg, rs, log=log.append, describe=asked(seen), sort=lambda _b: {})

    use(monkeypatch)
    go(rows())
    assert seen == [("we talk", None)]
    assert f"could not describe a.mp4: {SKIPPED}" in log
    use(monkeypatch, *apps)
    seen.clear()
    go([row("a")])  # the drive is out: made from the preview
    assert seen == [("", tagging.sheets_dir(cfg) / "a.covered.jpg")]


def test_again_only_ever_sends_a_covered_sheet(world, monkeypatch):
    cfg = world["cfg"]
    apps, seen = covers.APPS, []
    old_sheet(cfg, "a")
    preview(cfg, "a")
    use(monkeypatch)
    with pytest.raises(ValueError, match="OpenCam"):
        tagging.again(cfg, row(), describe=asked(seen))
    assert seen == []
    words(cfg, "a", "we talk")
    tagging.again(cfg, row(), describe=asked(seen))
    assert seen == [("we talk", None)]
    use(monkeypatch, *apps)
    seen.clear()
    tagging.again(cfg, row(), describe=asked(seen))
    assert seen == [("we talk", tagging.sheets_dir(cfg) / "a.covered.jpg")]
