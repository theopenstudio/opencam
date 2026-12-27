"""footage: scan, review, status, reindex, and the hands-off pull / push / auto import."""

from __future__ import annotations

import argparse
import json
import sys
from collections import Counter
from pathlib import Path

from . import config
from . import plan as planlib
from . import scan as scanlib
from .index import Index
from .library import read_sidecars, volume_uuid
from .notes import STATUSES as STATUS_LABELS


def cmd_scan(args, cfg) -> int:
    index = Index(cfg.db_path)
    try:
        result = scanlib.scan(cfg, index, log=lambda m: print(m, flush=True))
        plan = planlib.build(result, cfg, index.tombstoned())
    finally:
        index.close()
    print("Making thumbnails…", flush=True)
    scanlib.make_thumbs(cfg, [i for i in plan["items"] if i["category"] != "duplicate"])
    path = planlib.save(plan, cfg)
    cats = Counter(i["category"] for i in plan["items"])
    print(f"Plan {plan['id']} saved to {path}")
    for cat, n in cats.most_common():
        print(f"  {planlib.GROUP_TITLES[cat]}: {n}")
    if args.json:
        print(json.dumps({"plan": plan["id"], "counts": cats, **planlib.summarize(plan)}))
    if args.no_review:
        return 0
    return serve(plan, cfg, args.port)


def serve(plan, cfg, port) -> int:
    from .server import serve as run_server

    def ready(url: str) -> None:
        print(f"REVIEW_URL {url}", flush=True)
        print("Open that link to review. The server stops by itself when idle.", flush=True)

    run_server(cfg, plan, port=port, on_ready=ready)
    return 0


def cmd_review(args, cfg) -> int:
    plan = planlib.load(cfg, args.plan)
    return serve(plan, cfg, args.port)


def cmd_library(args, cfg) -> int:
    from .libview import serve as serve_library

    if args.open:
        from .libview import open_library

        return open_library(cfg)

    from .auto import ensure_tools_on_path

    ensure_tools_on_path()  # thumbnails need ffmpeg, and so does an import started from the page

    def ready(url: str) -> None:
        print(f"LIBRARY_URL {url}", flush=True)
        print("Open that link to browse. The server stops after an idle hour.", flush=True)

    serve_library(cfg, port=args.port, on_ready=ready)
    return 0


APP_PATH = Path.home() / "Applications" / "Footage.app"


def cmd_app(args, cfg) -> int:
    """Make ~/Applications/Footage.app: double-click (or Dock) opens the library (see room.py)."""
    import shutil
    import subprocess

    exe = shutil.which("footage") or str(Path.home() / ".local/bin/footage")
    script = f'do shell script quoted form of "{exe}" & " open > /dev/null 2>&1"'
    if APP_PATH.exists():
        shutil.rmtree(APP_PATH)
    APP_PATH.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(["osacompile", "-o", str(APP_PATH), "-e", script], check=True)
    print(f"Made {APP_PATH}. Drag it to the Dock to keep it one click away.")
    return 0


def cmd_open(args, cfg) -> int:
    from .room import open_room

    return open_room(cfg)


def _answer(read) -> int:
    """Print what read() gives as JSON, or {"error": why}, for another app."""
    from .actions import NotPossible

    try:
        print(json.dumps(read(), default=str))
    except (NotPossible, ValueError, KeyError, TypeError, OSError) as e:
        print(json.dumps({"error": str(e)}))
        return 1
    return 0


def _change(cfg, what: str, body: dict, confirmed: bool = False) -> int:
    """A change asked for by another app: the same code as a click on the library page."""
    from . import auto, changes

    auto.ensure_tools_on_path()
    cfg.refresh_volumes()
    return _answer(lambda: changes.act(cfg, _catalog(cfg), what, body, confirmed=confirmed))


def cmd_edit(args, cfg) -> int:
    fields = {k: getattr(args, k) for k in ("title", "summary", "status", "idea")}
    return _change(
        cfg,
        "edit",
        {
            "ids": args.ids,
            "set": {k: v for k, v in fields.items() if v is not None},
            "add_tags": args.add_tag,
            "remove_tags": args.remove_tag,
            "add_sections": args.add_section,
            "remove_sections": args.remove_section,
        },
    )


def cmd_describe(args, cfg) -> int:
    return _change(cfg, "describe", {"ids": args.ids})


def cmd_ai(args, cfg) -> int:
    """Read, and change, what the AI does by itself and what it is told (see ai.py)."""
    from . import ai, gateway

    on = {"on": True, "off": False, None: None}
    new = {
        "transcribe": on[args.transcribe],
        "describe": on[args.describe],
        "model": args.model,
        "instructions": args.instructions,
        "gateway": {"off": ""}.get(args.gateway, args.gateway),
    }

    def answer() -> dict:
        if new["gateway"]:
            gateway.address(new["gateway"])  # before the key is kept
            gateway.keep_key(sys.stdin.read())
        elif new["gateway"] == "":
            gateway.forget_key()
        if any(v is not None for v in new.values()):
            ai.change(cfg, **new)
        return ai.published(cfg)

    return _answer(answer)


def cmd_used(args, cfg) -> int:
    body = {"ids": args.ids, "video": args.video, "title": args.title, "on": args.on}
    return _change(cfg, "used", body)


def cmd_transcript(args, cfg) -> int:
    from . import changes

    if args.line:
        if len(args.ids) != 1:
            return _answer(lambda: _no("Lines are changed in one clip at a time."))
        parts = [line.partition(":") for line in args.line]
        if not all(colon and number.strip().isdecimal() for number, colon, _ in parts):
            return _answer(lambda: _no("Write a line as --line=N:TEXT."))
        lines = {number.strip(): text for number, _, text in parts}
        return _change(cfg, "transcript", {"id": args.ids[0], "lines": lines})
    return _answer(lambda: {"transcripts": changes.transcripts(cfg, args.ids)})


def _no(why: str):
    raise ValueError(why)


def cmd_move(args, cfg) -> int:
    return _change(cfg, "move", {"ids": args.ids, "to": args.to}, args.confirmed)


def cmd_delete(args, cfg) -> int:
    return _change(cfg, "delete", {"ids": args.ids}, args.confirmed)


def cmd_card(args, cfg) -> int:
    return _change(cfg, "card", {"keep": args.keep, "delete": args.delete}, args.confirmed)


def cmd_photos(args, cfg) -> int:
    from . import published

    if args.save:
        return _change(cfg, "photos-save", {"ids": args.save, "folder": args.folder})
    if args.delete:
        return _change(cfg, "photos-delete", {"ids": args.delete}, args.confirmed)
    cfg.refresh_volumes()
    return _answer(lambda: _with_index(cfg, published.photo_list))


def cmd_drives(args, cfg) -> int:
    from . import auto, published

    auto.ensure_tools_on_path()  # lengths and thumbnails need ffmpeg
    if args.quick:
        return _answer(lambda: published.progress(cfg))
    return _answer(lambda: _with_index(cfg, lambda c, i: published.drive_list(c, i, args.thumbs)))


def cmd_ideas(args, cfg) -> int:
    from . import clipmeta

    return _answer(lambda: {"ideas": clipmeta.ideas(cfg)})


def _with_index(cfg, read):
    index = Index(cfg.db_path)
    try:
        return read(cfg, index)
    finally:
        index.close()


def _catalog(cfg):
    from .index import Index
    from .libview import catalog

    index = Index(cfg.db_path)
    try:
        return catalog(cfg, index)
    finally:
        index.close()


def cmd_tag(args, cfg) -> int:
    """Describe untitled clips from frames and transcript, and sort clips into sections."""
    from . import tagging

    done = tagging.backfill(cfg, _catalog(cfg), log=stamped, resort=args.resort)
    print(f"Described {done['described']} clips, sorted {done['sorted']} into sections.")
    return 0


def cmd_search(args, cfg) -> int:
    from . import search as searchlib

    query = " ".join(args.query)
    rows = searchlib.search(
        _catalog(cfg),
        query,
        section=args.section,
        limit=args.limit,
        tags=args.tag,
        status=args.status,
        idea=args.idea,
    )
    found = [searchlib.result(cfg, r, query) for r in rows]
    if args.json:
        print(json.dumps({"query": query, "count": len(found), "clips": found}, default=str))
        return 0
    if not found:
        print("No clips match. Try fewer words, or `footage search --json` to see fields.")
        return 1
    for n, c in enumerate(found, 1):
        mins = f"{int((c['duration'] or 0) // 60)}:{int((c['duration'] or 0) % 60):02d}"
        day = (c["captured_at"] or "")[:10]
        print(f"{n}. {c['title'] or c['name']}  ({day}, {mins}, {c['where']})")
        if c["sections"]:
            print(f"   sections: {', '.join(c['sections'])}")
        extra = [
            f"tags: {', '.join(c['tags'])}" if c.get("tags") else "",
            f"status: {STATUS_LABELS.get(c['status'], c['status'])}" if c.get("status") else "",
            f"idea: {c['idea']}" if c.get("idea") else "",
        ]
        if any(extra):
            print("   " + " · ".join(e for e in extra if e))
        if c["summary"]:
            print(f"   {c['summary']}")
        for m in c["moments"]:
            print(f"   {int(m['start'] // 60)}:{int(m['start'] % 60):02d}  {m['text']}")
        print(f"   {c['path']}{'' if c['available'] else '  (drive unplugged)'}")
        if c["preview"] and not c["available"]:
            print(f"   preview on this Mac: {c['preview']}")
    return 0


def cmd_transcribe(args, cfg) -> int:
    from . import notes

    plan = planlib.load(cfg, args.plan)
    clips = notes.clips_to_transcribe(plan, cfg, include_projects=args.projects)
    if not clips:
        print("Every clip in the plan already has a transcript.")
        return 0
    mins = sum(c["duration"] or 0 for c in clips) / 60
    print(
        f"Transcribing {len(clips)} clips ({mins:.0f} min) with faster-whisper {args.model}…",
        flush=True,
    )
    done, errors = notes.transcribe(cfg, clips, args.model, log=lambda m: print(m, flush=True))
    print(f"Done: {done - len(errors)} transcribed, {len(errors)} failed.")
    return 1 if errors else 0


def cmd_notes_todo(args, cfg) -> int:
    """Clips in the plan that have a transcript but no summary yet, for the summary agents."""
    from . import notes

    plan = planlib.load(cfg, args.plan)
    todo, seen = [], set()
    for i in plan["items"]:
        if i["id"] in seen or (i["category"] == "project" and not args.projects):
            continue
        seen.add(i["id"])
        t = notes.transcripts_dir(cfg) / f"{i['id']}.json"
        if not t.exists() or (notes.notes_dir(cfg) / f"{i['id']}.json").exists():
            continue
        todo.append(
            {
                "id": i["id"],
                "name": i["path"].split("/")[-1],
                "path": i["path"],
                "duration_s": i["duration"],
                "captured_at": i["captured_at"],
                "device": i["device"],
                "transcript": str(t),
                "thumbnail": str(cfg.thumbs_dir / f"{i['id']}.jpg"),
                "note_out": str(notes.notes_dir(cfg) / f"{i['id']}.json"),
            }
        )
    print(json.dumps(todo, indent=1))
    return 0


def cmd_status(args, cfg) -> int:
    srcs = scanlib.find_sources(cfg)
    mounted = "plugged in" if cfg.library_volume.is_dir() else "not plugged in"
    print(f"Library: {cfg.library_root} ({mounted})")
    for s in srcs:
        print(f"  source: {s.kind:7} {s.root}")
    index = Index(cfg.db_path)
    clips = index.clips()
    index.close()
    size = sum(c["size"] or 0 for c in clips)
    print(f"Indexed clips: {len(clips)} ({size / 1e9:.1f} GB)")
    from . import auto, cards

    index = Index(cfg.db_path)
    left = len(cards.undecided(cfg, index))
    index.close()
    if left:
        print(f"On the card, waiting for you to choose: {left} clips")
    waiting = auto.inbox_clips(cfg)
    gb = sum(m["size"] for _d, m in waiting) / 1e9
    print(f"Waiting in the Mac inbox: {len(waiting)} clips ({gb:.1f} GB)")
    print(f"Auto import on plug-in: {'on' if auto.plist_path().exists() else 'off'}")
    try:
        p = planlib.load(cfg)
        print(f"Last plan: {p['id']} ({p['status']})")
    except FileNotFoundError:
        print("Last plan: none")
    return 0


def cmd_takes(args, cfg) -> int:
    """List a recording app's takes where they are, never copied (see recorded.py)."""
    from . import recorded

    folder = args.folder.expanduser()
    if not folder.is_dir():
        print(f"{folder} is not a folder that is here now.", file=sys.stderr)
        return 1
    count = recorded.sync(cfg, folder, log=stamped, only_list=args.only_list)
    print(f"Takes: {count} listed where they are.")
    return 0


def cmd_previews(args, cfg) -> int:
    """Make the small Mac copy of every clip that has none and can be read right now."""
    from . import previews

    c = previews.catch_up_alone(cfg, log=stamped, wait=True)  # waits for a run already going
    print(f"Previews: {c['have'] + c['made']} ready ({c['made']} made now), {c['failed']} failed.")
    if c["waiting"]:
        print(f"{c['waiting']} clips are on a drive that is not plugged in. Plug it in, run again.")
    return 1 if c["failed"] else 0


def cmd_clips(args, cfg) -> int:
    """The list of clips for other apps (see published.py). Only ever reads."""
    from . import published

    cfg.refresh_volumes()
    index = Index(cfg.db_path)
    try:
        data = published.clips(cfg, index)
    finally:
        index.close()
    if args.json:
        print(json.dumps(data, default=str))
        return 0
    for c in data["clips"]:
        here = "plays here" if c["file"] or c["preview"] else "drive unplugged, no preview"
        print(f"{c['id'][:8]}  {(c['captured_at'] or '')[:10]}  {c['name']}  ({here})")
    return 0


def cmd_reindex(args, cfg) -> int:
    """Rebuild the clip index from the sidecars on the library and archive drives. A Mac note
    that went missing is restored from its sidecar (title, sections, tags, status, idea)."""
    from . import notes

    if not cfg.library_root.is_dir():
        print(f"{cfg.library_root} is not available.", file=sys.stderr)
        return 1
    roots = [("library", cfg.library_root, cfg.library_volume)]
    if cfg.archive_root.is_dir():
        roots.append(("archive", cfg.archive_root, cfg.archive_volume))
    else:
        print(f"{cfg.archive_root} is not available; archive clips keep their old rows.")
    index = Index(cfg.db_path)
    old_archive = [dict(r) for r in index.clips() if r["location"] == "archive"]
    on_cards = [dict(r) for r in index.clips() if (r["location"] or "").startswith("card:")]
    gone = index.tombstoned()
    index.clear_clips()
    n = restored = 0
    for where, root, volume in roots:
        vol = volume_uuid(volume)
        for clip, side in read_sidecars(root):
            if side.get("id") in gone:
                continue
            index.upsert_clip(side, str(clip.relative_to(root)), vol, where)
            n += 1
            cid = side.get("id")
            if cid and notes.note(cfg, cid) is None and (note := notes.note_from_sidecar(side)):
                notes.save_note(cfg, cid, note)
                restored += 1
    # rows with no sidecar to rebuild from: clips kept on a card, and the archive if unplugged
    for r in (old_archive if len(roots) == 1 else []) + on_cards:
        index.db.execute(
            "INSERT OR REPLACE INTO clips VALUES (?,?,?,?,?,?,?,?,?,?,?,?)",
            tuple(r[k] for k in r),
        )
    index.db.commit()
    index.close()
    print(f"Rebuilt the index from {n} sidecar notes; restored {restored} Mac notes.")
    return 0


def stamped(msg: str) -> None:
    from datetime import datetime

    print(f"{datetime.now():%Y-%m-%d %H:%M:%S} {msg}", flush=True)


def cmd_pull(args, cfg) -> int:
    from . import auto, cards

    index = Index(cfg.db_path)
    try:
        got = auto.pull(cfg, index, stamped, everything=args.all)
        left = 0 if args.all else len(cards.undecided(cfg, index))
    finally:
        index.close()
    print(f"Pulled {len(got)} new clips into {auto.inbox_dir(cfg)}.")
    if left:
        print(f"{left} new on the card. {auto.CHOOSE}")
    return 0


def cmd_ingest(args, cfg) -> int:
    """Save one video from the Mac. Exits nonzero only if it did not get into the inbox."""
    from . import auto
    from .ingest import IngestError, ingest

    auto.ensure_tools_on_path()
    try:
        saved = ingest(cfg, args.video, args.wav, args.take, args.source, log=stamped)
    except IngestError as e:
        print(" ".join(str(e).split()), file=sys.stderr)
        return 1
    if saved.already:
        print(f"{saved.name} is already in Footage as {saved.id}", flush=True)
    else:
        print(f"Saved {saved.name} as {saved.id}", flush=True)
    return 0


def cmd_push(args, cfg) -> int:
    from . import auto

    index = Index(cfg.db_path)
    try:
        done = auto.push(cfg, index, stamped)
    finally:
        index.close()
    left = len(auto.inbox_clips(cfg))
    print(f"Filed {len(done)} clips in the library; {left} still waiting in the inbox.")
    return 0


def cmd_auto(args, cfg) -> int:
    from . import auto
    from .room import open_room

    return auto.run(cfg, stamped, opener=None if args.no_open else open_room, wait=args.wait)


def cmd_agent(args, cfg) -> int:
    """Install or remove the launchd agent that runs `footage auto` whenever a drive mounts."""
    import os
    import plistlib
    import shutil
    import subprocess

    from . import auto

    target = f"gui/{os.getuid()}"
    path = auto.plist_path()
    subprocess.run(["launchctl", "bootout", f"{target}/{auto.LABEL}"], capture_output=True)
    if args.action == "off":
        path.unlink(missing_ok=True)
        print("Auto import is off.")
        return 0
    exe = shutil.which("footage") or str(Path.home() / ".local/bin/footage")
    path.parent.mkdir(parents=True, exist_ok=True)
    cfg.state_dir.mkdir(parents=True, exist_ok=True)
    path.write_bytes(plistlib.dumps(auto.agent_plist(cfg, exe)))
    auto.note_mounts(cfg)  # drives already plugged in now don't pop the page open later
    cmd = ["launchctl", "bootstrap", target, str(path)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0:
        print(f"launchctl bootstrap failed: {r.stderr.strip()}", file=sys.stderr)
        return 1
    print(f"Auto import is on: {path}. Log: {cfg.state_dir / 'auto.log'}")
    return 0


def main(argv=None) -> int:
    ap = argparse.ArgumentParser(prog="footage", description=__doc__)
    sub = ap.add_subparsers(dest="cmd", required=True)
    s = sub.add_parser("scan", help="find clips, build a plan, open the review page")
    s.add_argument("--no-review", action="store_true", help="build the plan only")
    s.add_argument("--json", action="store_true")
    s.add_argument("--port", type=int, default=8765)
    r = sub.add_parser("review", help="serve the latest (or a given) plan")
    r.add_argument("--plan")
    r.add_argument("--port", type=int, default=8765)
    lb = sub.add_parser("library", help="browse, search and play every clip (read only)")
    lb.add_argument("--port", type=int, default=8770)
    lb.add_argument(
        "--open", action="store_true", help="open it in the browser (reuses a running one)"
    )
    sub.add_parser("app", help="make ~/Applications/Footage.app, which opens the library")
    sub.add_parser("open", help="open the library: in OpenCam if it is here, else the page")
    tg = sub.add_parser("tag", help="describe untitled clips and sort clips into sections")
    tg.add_argument("--resort", action="store_true", help="re-sort every clip into sections")
    se = sub.add_parser("search", help="find clips by what was said, shown or sectioned")
    se.add_argument("query", nargs="*", default=[])
    se.add_argument("--section", help="only clips in this section")
    se.add_argument("--tag", action="append", help="only clips with this tag (repeatable)")
    se.add_argument(
        "--status",
        choices=[*STATUS_LABELS, "none"],
        help="edit = Need to edit, later = For later, storage = For storage, none = unset",
    )
    se.add_argument("--idea", help='only clips linked to this idea slug ("none" for unlinked)')
    se.add_argument("--limit", type=int, default=20)
    se.add_argument("--json", action="store_true", help="machine-readable, for AI agents")
    tr = sub.add_parser("transcribe", help="transcribe the clips in the latest plan, locally")
    tr.add_argument("--plan")
    tr.add_argument("--model", default="small")
    tr.add_argument("--projects", action="store_true", help="include editing-project files")
    nt = sub.add_parser("notes-todo", help="JSON list of transcribed clips with no summary yet")
    nt.add_argument("--plan")
    nt.add_argument("--projects", action="store_true")
    sub.add_parser("status", help="what's plugged in and what's indexed")
    sub.add_parser("reindex", help="rebuild the Mac index from the sidecar notes")
    tk = sub.add_parser("takes", help="list a recording app's takes where they are, no copies")
    tk.add_argument("folder", type=Path, help="its recordings folder")
    tk.add_argument(
        "--only-list", action="store_true", help="no previews, transcripts or descriptions"
    )
    cl = sub.add_parser("clips", help="every clip, for other apps to read (use --json)")
    cl.add_argument("--json", action="store_true")
    # For the app that shows the library. All print JSON, {"error": why} when nothing was done.
    ed = sub.add_parser("edit", help="change what clips are called and how they are sorted")
    ed.add_argument("ids", nargs="+")
    for name in ("title", "summary", "status", "idea"):
        ed.add_argument(f"--{name}", help='"" clears it')
    for name in ("add-tag", "remove-tag", "add-section", "remove-section"):
        ed.add_argument(f"--{name}", action="append")
    ds = sub.add_parser("describe", help="write clips' title, summary and sections again")
    ds.add_argument("ids", nargs="+")
    ai = sub.add_parser("ai", help="what the AI does by itself, and what it is told")
    ai.add_argument("--transcribe", choices=["on", "off"], help="write down what is said")
    ai.add_argument("--describe", choices=["on", "off"], help="write titles and summaries")
    ai.add_argument("--model", help="the Claude model that describes: haiku, sonnet or opus")
    ai.add_argument("--instructions", metavar="TEXT", help='"" goes back to the default')
    ai.add_argument(
        "--gateway",
        metavar="URL",
        help="describe through your own AI gateway, its key on the input, or off",
    )
    us = sub.add_parser("used", help="say which video uses clips, or no longer does")
    us.add_argument("ids", nargs="+")
    us.add_argument("--video", required=True, help="the video's own id, like a take's name")
    us.add_argument("--title", help="what the video is called")
    where = us.add_mutually_exclusive_group(required=True)
    where.add_argument("--on", action="store_true", help="the clips are in this video")
    where.add_argument("--off", action="store_true", help="they are not in it any more")
    ts = sub.add_parser("transcript", help="what is said in clips (every clip if none is named)")
    ts.add_argument("ids", nargs="*")
    ts.add_argument(
        # One value, with =, so words that start with a dash are never read as an option.
        "--line",
        action="append",
        metavar="N:TEXT",
        help='correct line N, written as --line=3:"what was said"',
    )
    confirm = "a person clicked and confirmed this. Never pass it on your own"
    mv = sub.add_parser("move", help="move clips to another drive, each copy checked first")
    mv.add_argument("ids", nargs="+")
    mv.add_argument("--to", required=True, help="library, archive or card:<name>")
    mv.add_argument("--confirmed", action="store_true", help=confirm)
    de = sub.add_parser("delete", help="move every copy of clips to the Trash")
    de.add_argument("ids", nargs="+")
    de.add_argument("--confirmed", action="store_true", help=confirm)
    cd = sub.add_parser("card", help="choose takes on a plugged-in card, by key (footage drives)")
    cd.add_argument("--keep", action="append", default=[])
    cd.add_argument("--delete", action="append", default=[])
    cd.add_argument("--confirmed", action="store_true", help=confirm)
    ph = sub.add_parser("photos", help="every photo, or save or delete some")
    one = ph.add_mutually_exclusive_group()
    one.add_argument("--save", nargs="+", metavar="ID", help="copy originals to ~/Downloads")
    one.add_argument("--delete", nargs="+", metavar="ID", help="move photos to the Trash")
    ph.add_argument("--folder", default="Photos", help="the folder --save makes")
    ph.add_argument("--confirmed", action="store_true", help=confirm)
    dr = sub.add_parser("drives", help="the drives and cards, and what an import is doing")
    dr.add_argument("--quick", action="store_true", help="only what is plugged in and the import")
    dr.add_argument("--thumbs", action="store_true", help="also make card takes' thumbnails")
    sub.add_parser("ideas", help="the ideas a clip can be linked to")
    for p in (ed, ds, ai, us, ts, mv, de, cd, ph, dr, *(sub.choices[n] for n in ("ideas",))):
        p.add_argument("--json", action="store_true", help="always on: the output is JSON")
    sub.add_parser("previews", help="make the small Mac copy of every clip that has none")
    pu = sub.add_parser("pull", help="copy chosen clips off the card into the Mac inbox, checked")
    pu.add_argument("--all", action="store_true", help="every new clip, without choosing first")
    sub.add_parser("push", help="file inbox clips into the library, checked")
    ig = sub.add_parser("ingest", help="save one video from the Mac (an OpenCam take), checked")
    ig.add_argument("video", type=Path)
    ig.add_argument("--wav", type=Path, help="its separate mic audio")
    ig.add_argument("--take", type=Path, help="its take record (take.json)")
    ig.add_argument("--source", default="Recorder", help="where it came from")
    au = sub.add_parser("auto", help="pull, describe, push, clear (what launchd runs)")
    au.add_argument("--no-open", action="store_true", help="never open the library")
    au.add_argument("--wait", action="store_true", help="wait for a run already going")
    ag = sub.add_parser("agent", help="turn auto import on plug-in on or off")
    ag.add_argument("action", choices=["on", "off"])
    args = ap.parse_args(argv)
    cfg = config.load()
    return {
        "scan": cmd_scan,
        "review": cmd_review,
        "library": cmd_library,
        "tag": cmd_tag,
        "app": cmd_app,
        "search": cmd_search,
        "status": cmd_status,
        "transcribe": cmd_transcribe,
        "notes-todo": cmd_notes_todo,
        "reindex": cmd_reindex,
        "previews": cmd_previews,
        "takes": cmd_takes,
        "clips": cmd_clips,
        "open": cmd_open,
        "edit": cmd_edit,
        "describe": cmd_describe,
        "ai": cmd_ai,
        "used": cmd_used,
        "transcript": cmd_transcript,
        "move": cmd_move,
        "delete": cmd_delete,
        "card": cmd_card,
        "photos": cmd_photos,
        "drives": cmd_drives,
        "ideas": cmd_ideas,
        "pull": cmd_pull,
        "push": cmd_push,
        "ingest": cmd_ingest,
        "auto": cmd_auto,
        "agent": cmd_agent,
    }[args.cmd](args, cfg)


if __name__ == "__main__":
    raise SystemExit(main())
