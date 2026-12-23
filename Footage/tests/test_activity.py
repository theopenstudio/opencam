import json

import pytest

from footage import notes, tagging
from footage.activity import activity


def test_import_activity(world, monkeypatch):
    cfg = world["cfg"]

    def records():
        return [json.loads(p.read_text()) for p in cfg.jobs_dir.glob("AI_*/run.json")]

    monkeypatch.setattr(tagging, "describe_clip", lambda *a, **kw: {"title": "Test"})
    tagging.describer(cfg)({"name": "example.mov"}, "private words", None)
    assert records()[0]["state"] == "done"
    assert "private words" not in str(records())
    cfg.whisper_python = cfg.state_dir
    monkeypatch.setattr(notes, "_transcribe", lambda *a: (1, ["failed"]))
    notes.transcribe(cfg, [{"id": "a"}])
    assert any(r["state"] == "failed" and r["tool"] == "faster-whisper" for r in records())
    with pytest.raises(KeyboardInterrupt), activity(cfg, "Footage sections", "2 clips", "model"):
        assert any(r["state"] == "working" for r in records())
        raise KeyboardInterrupt
    assert any(r["state"] == "stopped" for r in records())
