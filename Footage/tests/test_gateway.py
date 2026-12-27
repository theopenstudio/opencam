"""Descriptions use the owner's own AI gateway only when it is set, and then never go around it."""

import io
import json
import threading
from http.server import BaseHTTPRequestHandler, HTTPServer

import pytest

from footage import ai, gateway, tagging

from .test_ai import MAN
from .test_commands import quiet, run  # noqa: F401
from .test_tagging import fake_run


@pytest.fixture
def key(monkeypatch):
    """A stand-in for the keychain."""
    kept = {}
    monkeypatch.setattr(gateway, "read_key", lambda: kept.get("key"))
    monkeypatch.setattr(gateway, "keep_key", lambda k: kept.update(key=k.strip()))
    monkeypatch.setattr(gateway, "forget_key", kept.clear)
    return kept


@pytest.fixture
def door():
    class Door(BaseHTTPRequestHandler):
        heard: list = []
        code = 200

        def do_POST(self):
            size = int(self.headers["Content-Length"])
            Door.heard.append((self.path, dict(self.headers), json.loads(self.rfile.read(size))))
            said = json.dumps({"output": '{"title": "By the gateway", "summary": "S."}'}).encode()
            self.send_response(Door.code)
            if Door.code == 302:
                self.send_header("Location", "/elsewhere")
            self.send_header("Content-Length", str(len(said)))
            self.end_headers()
            self.wfile.write(said)

        def log_message(self, *_):
            pass

    s = HTTPServer(("127.0.0.1", 0), Door)
    threading.Thread(target=s.serve_forever, args=(0.02,), daemon=True).start()
    Door.at = f"http://127.0.0.1:{s.server_address[1]}"
    yield Door
    s.shutdown()
    s.server_close()


def never(*_a, **_k):
    raise AssertionError("went around the gateway")


def test_off_by_default(world, run):  # noqa: F811
    assert run("ai")[1]["gateway"] == ""
    seen: dict = {}
    assert tagging.describe_clip(MAN, "hi", None, run=fake_run('{"title": "T"}', seen))
    assert seen["cmd"]


def test_set_and_off_again(world, run, key, monkeypatch):  # noqa: F811
    monkeypatch.setattr("sys.stdin", io.StringIO("a-long-key\n"))
    code, got = run("ai", "--gateway=http://localhost:4000/")
    assert code == 0 and got["gateway"] == "http://localhost:4000" and got["ready"]["describe"]
    assert key == {"key": "a-long-key"}
    assert "a-long-key" not in ai.path(world["cfg"]).read_text() + json.dumps(got)
    assert run("ai", "--model=opus")[1]["gateway"] == "http://localhost:4000"
    assert run("ai", "--gateway=off")[1]["gateway"] == "" and not key


@pytest.mark.parametrize(
    "bad",
    ["http://example.com", "example.com", "https://a:b@example.com", "https://x.com?k=1", "x"],
)
def test_a_bad_address_changes_nothing(world, run, key, monkeypatch, bad):  # noqa: F811
    monkeypatch.setattr("sys.stdin", io.StringIO("a-long-key"))
    code, got = run("ai", f"--gateway={bad}")
    assert code == 1 and "https" in got["error"] and not key
    assert ai.load(world["cfg"]).gateway == ""


@pytest.mark.parametrize("bad", ["", "short", 'a-long-key" -T x', "a-long\nkey-here"])
def test_a_key_that_could_break_the_command_is_refused(bad):
    with pytest.raises(ValueError):
        gateway.keep_key(bad)


def test_a_clip_goes_through_it(tmp_path, key, door):
    key["key"] = "a-long-key"
    sheet = tmp_path / "s.jpg"
    sheet.write_bytes(b"jpg")
    told = ai.Settings(gateway=door.at, model="opus")
    note = tagging.describe_clip(MAN, "hello", sheet, run=never, told=told)
    assert note["title"] == "By the gateway"
    path, head, body = door.heard.pop()
    assert path == "/v1/ask" and head["Authorization"] == "Bearer a-long-key"
    assert body["model"] == "opus" and body["label"] == "Footage description: x.mp4"
    assert body["images"] == [{"type": "image/jpeg", "base64": "anBn"}]
    assert "hello" in body["input"] and body["system"] == tagging.WHO and "tools" not in body
    clip = {"id": "1", "title": "T"}
    assert tagging.sort_into_sections([clip], run=never, through=door.at) == {}
    assert door.heard.pop()[2]["label"] == "Footage sections: 1 clips"


@pytest.mark.parametrize("code", [302, 401, 429, 502])
def test_it_is_never_gone_around(key, door, code):
    told = ai.Settings(gateway=door.at)
    assert tagging.describe_clip(MAN, "x", None, run=never, told=told) is None  # no key
    key["key"] = "a-long-key"
    door.code = code
    assert tagging.describe_clip(MAN, "x", None, run=never, told=told) is None
    assert len(door.heard) == 1  # nor followed to another address
    door.heard.clear()
    broken = ai.Settings(gateway="http://example.com")
    assert tagging.describe_clip(MAN, "x", None, run=never, told=broken) is None
