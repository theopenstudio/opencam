#!/usr/bin/env python3
"""The How to card's metadata: which feature each how-to is about, and when it changed.

docs/FEATURES.md is the list of features. Sources/App/UI/HelpCatalog.swift has the words.
This writes Resources/HowTo/features.json and keeps Resources/HowTo/howto.json in step.

    howto.py features                 features.json from docs/FEATURES.md
    howto.py sync                     features, then howto.json from the catalog
    howto.py list [--feature ID] [--section TITLE] [--since VERSION] [--no-film]
    howto.py tag ID FEATURE...        say which features a how-to is about
    howto.py film ID NAME             Resources/HowTo/Films/NAME.mp4 shows it
    howto.py no-tour ID WHY...        why a new feature needs no stop in a tour
    howto.py check                    one line for each problem, exit 1 if any
"""
import argparse
import hashlib
import json
import os
import plistlib
import re
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CATALOG = os.path.join(ROOT, "Sources/App/UI/HelpCatalog.swift")
FEATURES_MD = os.path.join(ROOT, "docs/FEATURES.md")
PLIST = os.path.join(ROOT, "scripts/Info.plist")
FEATURES = os.path.join(ROOT, "Resources/HowTo/features.json")
HOWTO = os.path.join(ROOT, "Resources/HowTo/howto.json")
FILMS = os.path.join(ROOT, "Resources/HowTo/Films")
# Signposts and release notes, not how-tos.
NOT_HOWTOS = ("What you can do", "What's new")
# A feature that is new since this version has a stop in a tour, or says why not.
TOUR_SINCE = "1.132"


def read(path):
    with open(path, encoding="utf-8") as f:
        return f.read()


def write(path, text):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "w", encoding="utf-8") as f:
        f.write(text)


def records_json(key, records):
    """One record on a line, so a diff shows what changed."""
    lines = ",\n".join(json.dumps(r, ensure_ascii=False, separators=(",", ":")) for r in records)
    return '{"%s":[\n%s\n]}\n' % (key, lines)


def slug(text):
    return re.sub(r"[^a-z0-9]+", "-", text.lower()).strip("-")


# The Swift catalog

# A string, a comment, or one bracket or comma. Strings and comments are matched whole,
# so a bracket inside them never counts.
TOKEN = re.compile(r'"""[\s\S]*?"""|"(?:\\.|[^"\\\n])*"|//[^\n]*|/\*[\s\S]*?\*/|[\[\](){},]')
ESCAPES = {"n": "\n", "t": "\t", "r": "\r", "0": "\0", '"': '"', "'": "'", "\\": "\\"}


def split(source, start):
    """The parts between the commas of the bracket that opens at source[start]."""
    depth, parts, last = 0, [], start + 1
    for token in TOKEN.finditer(source, start):
        t = token.group()
        if t in ("(", "[", "{"):
            depth += 1
        elif t in (")", "]", "}"):
            depth -= 1
            if depth == 0:
                parts.append(source[last:token.start()])
                return [p.strip() for p in parts if p.strip()]
        elif t == "," and depth == 1:
            parts.append(source[last:token.start()])
            last = token.end()
    raise ValueError("a bracket is never closed")


def arguments(call):
    """`.init(name: "a", keys: ["X"])` as {"name": '"a"', "keys": '["X"]'}."""
    pairs = (part.split(":", 1) for part in split(call, call.index("(")))
    return {label.strip(): value.strip() for label, value in pairs}


def unescape(literal):
    def one(m):
        if m.group(1):
            return chr(int(m.group(1), 16))
        return ESCAPES.get(m.group(2), m.group(0))
    return re.sub(r"\\(?:u\{([0-9A-Fa-f]+)\}|(.))", one, literal)


def value(expression, constants):
    """The words of a string expression: literals and constants joined by +.
    Anything else comes back as its own source, so a change to it still shows."""
    words, rest = [], expression.strip()
    piece = re.compile(r'("(?:\\.|[^"\\\n])*"|[A-Za-z_][\w.]*)\s*(\+\s*|$)')
    while rest:
        m = piece.match(rest)
        if not m:
            return expression
        part = m.group(1)
        if part.startswith('"') and "\\(" not in part:
            words.append(unescape(part[1:-1]))
        elif part in constants:
            words.append(constants[part])
        else:
            return expression
        rest = rest[m.end():]
    return "".join(words)


def catalog(source):
    """Every section of the card: [(title, [{"name", "keys", "text"}])]."""
    constants = {}
    string = r'"(?:\\.|[^"\\\n])*"'
    for m in re.finditer(r"static let (\w+) = (%s(?:\s*\+\s*%s)*)" % (string, string), source):
        constants[m.group(1)] = value(m.group(2), {})
    opening = re.search(r"static let sections\b[^=]*=\s*\[", source)
    if not opening:
        raise ValueError("no sections in the catalog")
    sections = []
    for block in split(source, opening.end() - 1):
        section = arguments(block)
        entries = []
        for call in split(section["entries"], 0):
            a = arguments(call)
            keys = [value(k, constants) for k in split(a["keys"], 0)] if "keys" in a else []
            entries.append({"name": value(a["name"], constants), "keys": keys,
                            "text": value(a["text"], constants)})
        sections.append((value(section["title"], constants), entries))
    return sections


def tour_links(source):
    """What the stops of the tours lead to: names of how-tos or of sections."""
    opening = re.search(r"static let tourStops\b[^=]*=\s*\[", source)
    if not opening:
        return set()
    return {value(arguments(stop)["learn"], {}) for stop in split(source, opening.end() - 1)}


def without_tour(records, links):
    """Features that are new, have no stop in a tour, and don't say why. With the how-to to say it on."""
    first, covered = {}, set()
    for r in records:
        for name in r["features"]:
            first.setdefault(name, []).append(r)
            if r["entry"] in links or r["section"] in links or r.get("tour"):
                covered.add(name)
    return [(name, rs[0]["id"]) for name, rs in first.items()
            if name not in covered and all(numbers(r["added"]) >= numbers(TOUR_SINCE) for r in rs)]


def words_hash(entry):
    words = json.dumps([entry["keys"], entry["text"]], ensure_ascii=False)
    return hashlib.sha256(words.encode("utf-8")).hexdigest()[:8]


def howtos_in(source):
    """(section, entry) for every how-to, in the card's order."""
    return [(title, e) for title, entries in catalog(source)
            if title not in NOT_HOWTOS for e in entries]


def new_id(section, name, shared, taken):
    """A how-to's id. It is given once and never changes."""
    base = slug(name)
    if name in shared or base in taken or not base:
        base = slug(section) + "-" + base
    result, n = base, 2
    while result in taken:
        result, n = "%s-%d" % (base, n), n + 1
    return result


def shared_names(howtos):
    seen = {}
    for section, e in howtos:
        seen.setdefault(e["name"], set()).add(section)
    return {name for name, sections in seen.items() if len(sections) > 1}


# docs/FEATURES.md

def plain(markdown):
    text = re.sub(r"\[([^\]]*)\]\([^)]*\)", r"\1", markdown)
    text = re.sub(r"\*\*|__|`|(?<![\w*])\*(?=\S)|(?<=\S)\*(?![\w*])", "", text)
    return text.replace("\\|", "|").strip()


def features():
    rows, area = [], None
    for line in read(FEATURES_MD).splitlines():
        if line.startswith("## "):
            area = line[3:].strip()
        cells = [c.strip() for c in re.split(r"(?<!\\)\|", line.strip())[1:-1]]
        link = re.match(r"\[(.+)\]\(([^)]+)\)$", cells[0]) if len(cells) == 3 else None
        if area and link:
            rows.append((plain(link.group(1)), area, plain(cells[1]), plain(cells[2]), link.group(2)))
    areas = {}
    for name, area, *_ in rows:
        areas.setdefault(slug(name), set()).add(area)
    result = []
    for name, area, what, status, page in rows:
        ident = slug(name)
        if len(areas[ident]) > 1:
            ident = slug(area) + "-" + ident
        result.append({"id": ident, "name": name, "area": area, "what": what,
                       "status": status, "page": page})
    return result


def write_features():
    found = features()
    write(FEATURES, records_json("features", found))
    print("features.json: %d features" % len(found))


# howto.json

def load():
    return json.loads(read(HOWTO))["howtos"] if os.path.exists(HOWTO) else []


def save(records):
    write(HOWTO, records_json("howtos", records))


def app_version():
    with open(PLIST, "rb") as f:
        return plistlib.load(f)["CFBundleShortVersionString"]


def sync():
    write_features()
    howtos = howtos_in(read(CATALOG))
    version = app_version()
    left = load()
    found = [None] * len(howtos)
    # The same section and name first, then the same name in another section.
    for i, (section, e) in enumerate(howtos):
        for r in left:
            if r["section"] == section and r["entry"] == e["name"]:
                found[i] = r
                left.remove(r)
                break
    for i, (section, e) in enumerate(howtos):
        same = [r for r in left if r["entry"] == e["name"]]
        if found[i] is None and len(same) == 1:
            found[i] = same[0]
            left.remove(same[0])
            print("moved: %s is now in %s" % (same[0]["id"], section))
    taken = {r["id"] for r in found if r}
    shared = shared_names(howtos)
    records, added, changed = [], [], 0
    for (section, e), old in zip(howtos, found):
        words = words_hash(e)
        if old is None:
            ident = new_id(section, e["name"], shared, taken)
            taken.add(ident)
            record = {"id": ident, "section": section, "entry": e["name"], "features": [],
                      "added": version, "updated": version, "words": words}
            added.append(record)
        else:
            record = dict(old, section=section)
            if record["words"] != words:
                record.update(updated=version, words=words)
                changed += 1
        records.append(record)
    save(records)
    print("howto.json: %d how-tos, %d changed, %d new, %d removed"
          % (len(records), changed, len(added), len(left)))
    for r in left:
        print("removed: %s (%s, features: %s)" % (r["id"], r["entry"], " ".join(r["features"])))
    for r in added:
        print("new: %s (%s) needs a feature tag" % (r["id"], r["entry"]))
    if left and added:
        print("Was one only renamed? Then put the old id, features and added on its new line in howto.json.")


def pick(records, ident):
    for r in records:
        if r["id"] == ident:
            return r
    sys.exit("no how-to with the id %s" % ident)


def tag(ident, names):
    records = load()
    record = pick(records, ident)
    known = {f["id"] for f in features()}
    unknown = [n for n in names if n not in known]
    if unknown:
        sys.exit("unknown feature: %s" % " ".join(unknown))
    record["features"] = names
    save(records)


def film(ident, name):
    records = load()
    pick(records, ident)["film"] = name
    save(records)


def no_tour(ident, why):
    records = load()
    pick(records, ident)["tour"] = why
    save(records)


def numbers(version):
    return tuple(int(n) for n in version.split("."))


def listing(args):
    rows = [("ID", "SECTION", "UPDATED", "FILM", "FEATURES")]
    for r in load():
        if args.feature and args.feature not in r["features"]:
            continue
        if args.section and args.section.lower() != r["section"].lower():
            continue
        if args.since and numbers(r["updated"]) < numbers(args.since):
            continue
        if args.no_film and r.get("film"):
            continue
        rows.append((r["id"], r["section"], r["updated"], r.get("film", ""), " ".join(r["features"])))
    widths = [max(len(row[i]) for row in rows) for i in range(4)]
    for row in rows:
        print("  ".join([c.ljust(w) for c, w in zip(row, widths)] + [row[4]]).rstrip())
    print("%d how-tos" % (len(rows) - 1))


def problems():
    found = []
    known = {f["id"] for f in features()}
    if not os.path.exists(FEATURES) or read(FEATURES) != records_json("features", features()):
        found.append("features.json does not match docs/FEATURES.md: run howto.py features")
    wanted = {(section, e["name"]): e for section, e in howtos_in(read(CATALOG))}
    ids, places, films = set(), set(), set()
    for r in load():
        ident, place = r["id"], (r["section"], r["entry"])
        if ident in ids or place in places:
            found.append("duplicate record: %s" % ident)
        ids.add(ident)
        places.add(place)
        if place not in wanted:
            found.append("unknown record, not in the catalog: %s" % ident)
        elif r["words"] != words_hash(wanted[place]):
            found.append("words changed since the last sync: %s" % ident)
        if not r["features"]:
            found.append("no feature: %s" % ident)
        for name in r["features"]:
            if name not in known:
                found.append("unknown feature %s on %s" % (name, ident))
        for key in ("added", "updated"):
            if not re.match(r"\d+(\.\d+)+$", r.get(key, "")):
                found.append("bad %s version on %s" % (key, ident))
        if "film" in r:
            films.add(r["film"] + ".mp4")
            if not os.path.isfile(os.path.join(FILMS, r["film"] + ".mp4")):
                found.append("film missing for %s: Resources/HowTo/Films/%s.mp4" % (ident, r["film"]))
    if not found:
        for name, ident in without_tour(load(), tour_links(read(CATALOG))):
            found.append("new, but in no tour: %s. Add a stop to tourStops in HelpCatalog.swift, or say why not: "
                         "howto.py no-tour %s WHY" % (name, ident))
    for place in wanted:
        if place not in places:
            found.append("missing record: %s in %s" % (place[1], place[0]))
    if os.path.isdir(FILMS):
        for name in sorted(os.listdir(FILMS)):
            if not name.startswith(".") and name not in films:
                found.append("film nobody uses: Resources/HowTo/Films/%s" % name)
    return found


def main():
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    commands = parser.add_subparsers(dest="command", required=True)
    for name in ("features", "sync", "check"):
        commands.add_parser(name)
    p = commands.add_parser("list")
    p.add_argument("--feature")
    p.add_argument("--section")
    p.add_argument("--since")
    p.add_argument("--no-film", action="store_true")
    p = commands.add_parser("tag")
    p.add_argument("id")
    p.add_argument("features", nargs="+")
    p = commands.add_parser("no-tour")
    p.add_argument("id")
    p.add_argument("why", nargs="+")
    p = commands.add_parser("film")
    p.add_argument("id")
    p.add_argument("name")
    args = parser.parse_args()
    if args.command == "features":
        write_features()
    elif args.command == "sync":
        sync()
    elif args.command == "list":
        listing(args)
    elif args.command == "tag":
        tag(args.id, args.features)
    elif args.command == "no-tour":
        no_tour(args.id, " ".join(args.why))
    elif args.command == "film":
        film(args.id, args.name)
    else:
        found = problems()
        print("\n".join(found) if found else "all good")
        sys.exit(1 if found else 0)


if __name__ == "__main__":
    main()
