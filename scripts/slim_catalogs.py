#!/usr/bin/env python3
"""Strip fields the app never reads from the bundled catalogs.

Run after regenerating a catalog, before building a release:

    python3 scripts/slim_catalogs.py

Removed (all unused by the app, which resolves streams at play time):
  - Arabic Toons: per-episode and per-movie `servers` (stale tokenized URLs;
    playback always fetches fresh tokens from the page URL).
  - Carateen: per-episode `thumbnail`, `video_id`, `hls`, `season`, and the
    top-level `music` album.

Every bundled catalog is also re-written as compact JSON (no indentation),
which is smaller in the APK and faster to parse on a TV box.

TMDB blocks are left intact so the enrichment scripts can still re-run on the
assets. The output stays valid input for every parser, and running the script
twice is harmless.
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS = os.path.join(ROOT, "assets")


def _episodes(shows):
    for show in shows or []:
        for season in show.get("seasons") or []:
            yield from season.get("episodes") or []


def slim_arabictoons(d):
    for ep in _episodes(d.get("shows")):
        ep.pop("servers", None)
    for m in d.get("movies") or []:
        m.pop("servers", None)


def slim_carateen(d):
    d.pop("music", None)
    for ep in _episodes(d.get("tvshows")):
        for k in ("thumbnail", "video_id", "hls", "season"):
            ep.pop(k, None)


def main():
    jobs = (
        ("arabictoons_catalog.json", slim_arabictoons),
        ("carateen_catalog.json", slim_carateen),
        ("stardima_catalog.json", None),
        ("wcoflix_catalog.json", None),
        ("wcoflix_snapshot.json", None),
    )
    for name, fn in jobs:
        path = os.path.join(ASSETS, name)
        before = os.path.getsize(path)
        with open(path, encoding="utf-8") as f:
            d = json.load(f)
        if fn:
            fn(d)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False, separators=(",", ":"))
        os.replace(tmp, path)
        print(f"{name}: {before // 1024} KB -> {os.path.getsize(path) // 1024} KB")


if __name__ == "__main__":
    main()
