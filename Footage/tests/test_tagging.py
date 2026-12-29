import json
from pathlib import Path

import pytest

from footage import auto, config, search, sections, tagging

from .conftest import clip, place
from .test_auto import put_card_clip

TEST_SECTIONS = {
    "B-roll": "scenery, nobody talking",
    "Talking head": "someone speaking to the camera",
    "Cooking": "in the kitchen",
    "Paris": "filmed in Paris",
}


@pytest.fixture(autouse=True)
def test_sections():
    sections.configure(TEST_SECTIONS, {"paname": "Paris"})
    yield
    sections.configure()


def test_config_sets_sections_and_cameras(tmp_path):
    toml = tmp_path / "config.toml"
    toml.write_text(
        '[sections]\n"Docs" = "documentaries"\n[section_aliases]\ndoc = "Docs"\n'
        '[cameras.card9]\nlabel = "Cam"\nabout = "a test camera"\ncard = "Cam card"\n'
    )
    cfg = config.load(toml)
    assert list(sections.SECTIONS) == ["Docs"] and sections.match("doc") == "Docs"
    assert cfg.camera_about("CARD9") == "a test camera"
    assert cfg.camera("card9")["card"] == "Cam card"
    assert cfg.camera_about("other") == "other"


class Out:
    def __init__(self, result, rc=0):
        self.returncode = rc
        self.stdout = json.dumps({"type": "result", "result": result}) + "\n"


def fake_run(result, seen=None):
    def run(cmd, **k):
        if seen is not None:
            seen["cmd"], seen["input"] = cmd, k["input"]
        return Out(result)

    return run


def test_sections_are_cleaned_to_known_names():
    assert sections.clean(["broll", "PARIS", "Space aliens", "B-roll"]) == ["B-roll", "Paris"]
    assert sections.match("paname") == "Paris" and sections.match("talkinghead") == "Talking head"


def test_describe_sends_frames_inline_with_no_tools_and_names_the_camera(tmp_path):
    sheet = tmp_path / "s.jpg"
    sheet.write_bytes(b"\xff\xd8 fake jpeg")
    seen: dict = {}
    reply = 'Here: {"title": "Bridge walk — dusk", "sections": ["broll", "Paris", "Nope"]}'
    man = {"name": "x.mp4", "captured_at": "2026-11-19", "device": "card01", "duration": 20}
    man["camera"] = "a handheld camera"
    note = tagging.describe_clip(man, "", sheet, run=fake_run(reply, seen))
    assert note == {
        "title": "Bridge walk, dusk",
        "sections": ["B-roll", "Paris"],
        "speech": False,
    }
    cmd = seen["cmd"]
    assert cmd[cmd.index("--tools") + 1] == "" and "--strict-mcp-config" in cmd
    msg = json.loads(seen["input"])["message"]["content"]
    assert msg[0]["type"] == "image" and "handheld" in msg[1]["text"]
    assert "card01" not in msg[1]["text"] and "(nobody talks in this clip)" in msg[1]["text"]


def test_make_sheet_tiles_four_frames(world):
    src = place(clip(5, 4), world["mac"] / "a.mp4")
    sheet = tagging.make_sheet(world["cfg"], "abc", src, 5)
    assert sheet and sheet.stat().st_size > 0


def test_auto_describe_gives_silent_clips_a_note_with_sections(world):
    w = world
    put_card_clip(w)
    auto.pull(w["cfg"], w["index"], log=lambda _m: None)
    got = []

    def describe(man, text, sheet):
        got.append((text, sheet))
        return {"title": "Street b-roll", "sections": ["B-roll"], "speech": False}

    auto.describe(w["cfg"], log=lambda _m: None, describe_fn=describe)
    assert got and got[0][0] == "" and got[0][1] and got[0][1].exists()
    ((folder, man),) = auto.inbox_clips(w["cfg"])
    note = json.loads((w["cfg"].state_dir / "notes" / f"{man['id']}.json").read_text())
    assert note["sections"] == ["B-roll"]


def rows():
    base = {"available": False, "has_transcript": True, "path": "/x", "where": "library"}
    return [
        {
            **base,
            "id": "a",
            "name": "a.mp4",
            "title": "Seine bridge at dusk",
            "summary": "Handheld walk.",
            "sections": ["B-roll", "Paris"],
            "text": "",
            "captured_at": "2026-11-19",
        },
        {
            **base,
            "id": "b",
            "name": "b.mp4",
            "title": "Soup on a slow flame",
            "summary": "How to keep it low.",
            "sections": ["Talking head", "Cooking"],
            "text": "you have to keep the flame low",
            "captured_at": "2026-10-15",
        },
        {
            **base,
            "id": "c",
            "name": "c.mp4",
            "title": None,
            "summary": None,
            "text": "",
            "captured_at": "2026-01-01",
        },
    ]


def test_search_by_section_words_and_spoken_words():
    assert [r["id"] for r in search.search(rows(), "talking head cooking")] == ["b"]
    assert [r["id"] for r in search.search(rows(), "paris b-roll")] == ["a"]
    assert [r["id"] for r in search.search(rows(), "paname")] == ["a"]
    assert [r["id"] for r in search.search(rows(), "flame low")] == ["b"]
    assert [r["id"] for r in search.search(rows(), "cooking")] == ["b"]
    assert search.search(rows(), "drone") == []
    assert [r["id"] for r in search.search(rows(), "", section="Talking head")] == ["b"]


def test_backfill_describes_untitled_and_sorts_the_rest(world):
    w = world
    rs = rows()
    rs[2].update(speech=True, text="the old farm")  # with no picture, words are needed
    sorted_batches = []

    def describe(row, text, sheet):
        return {"title": "Old farm", "sections": ["Nature and travel"]}

    def sort(batch):
        sorted_batches.append([r["id"] for r in batch])
        return {"a": ["B-roll", "Paris"], "b": ["Cooking"]}

    done = tagging.backfill(w["cfg"], rs, log=lambda _m: None, describe=describe, sort=sort)
    assert done == {"described": 1, "sorted": 0}  # a and b already had sections
    assert sorted_batches == []
    done = tagging.backfill(
        w["cfg"], rs, log=lambda _m: None, resort=True, describe=describe, sort=sort
    )
    assert done["sorted"] == 2 and sorted_batches == [["a", "b", "c"]]
    saved = json.loads((w["cfg"].state_dir / "notes" / "c.json").read_text())
    assert saved["title"] == "Old farm"
    assert Path(w["cfg"].state_dir / "notes" / "b.json").exists()
