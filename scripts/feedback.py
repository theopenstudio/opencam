#!/usr/bin/env python3
"""Print the feedback notes saved by OpenCam on this Mac."""

import argparse
import datetime as dt
import json
import pathlib
import sys


LIBRARY = pathlib.Path.home() / "Library/Application Support/Free the Cam/Feedback.json"
FIELDS = ("id", "date", "version", "category", "text")


def parse_date(value):
    """Parse an ISO 8601 date and return UTC with second precision."""
    try:
        parsed = dt.datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError as error:
        raise ValueError(f"invalid feedback date: {value!r}") from error
    if parsed.tzinfo is None:
        raise ValueError(f"feedback date must include a timezone: {value!r}")
    return parsed.astimezone(dt.timezone.utc).replace(microsecond=0)


def notes(feedback, days=None, now=None):
    if not isinstance(feedback, list):
        raise ValueError("feedback file must contain a JSON array")
    now = now or dt.datetime.now(dt.timezone.utc)
    if now.tzinfo is None:
        raise ValueError("now must include a timezone")
    cutoff = now.astimezone(dt.timezone.utc) - dt.timedelta(days=days) if days is not None else None
    found = []
    for index, item in enumerate(feedback):
        if not isinstance(item, dict) or any(not isinstance(item.get(key), str) for key in FIELDS):
            raise ValueError(f"feedback item {index} must contain string id, date, version, category, and text fields")
        date = parse_date(item["date"])
        if cutoff is None or date >= cutoff:
            # An explicit allowlist prevents other saved fields from being printed.
            found.append({"id": item["id"], "date": date.strftime("%Y-%m-%dT%H:%M:%SZ"),
                          "version": item["version"], "category": item["category"], "text": item["text"]})
    return sorted(found, key=lambda item: item["date"], reverse=True)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--json", action="store_true", help="print data as JSON")
    parser.add_argument("--days", type=float, help="only notes from the last DAYS days")
    parser.add_argument("--library", type=pathlib.Path, default=LIBRARY, help=argparse.SUPPRESS)
    options = parser.parse_args()
    try:
        if options.days is not None and options.days < 0:
            raise ValueError("--days must be zero or greater")
        if not options.library.exists():
            found = []
        else:
            found = notes(json.loads(options.library.read_text(encoding="utf-8")), options.days)
    except (OSError, UnicodeError, json.JSONDecodeError, ValueError) as error:
        print(f"feedback: {error}", file=sys.stderr)
        return 1
    if options.json:
        print(json.dumps(found, indent=2, ensure_ascii=False))
    elif not found:
        print("No feedback notes.")
    else:
        for item in found:
            print(f"{item['category']} · {item['date']} · {item['version']}\n{item['text']}\n")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
