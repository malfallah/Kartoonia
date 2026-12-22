#!/usr/bin/env python3
"""Strip fields the app never reads from the bundled catalogs.

Run after regenerating a catalog, before building a release:

    python3 scripts/slim_catalogs.py

Removed (all unused by the app, which resolves streams at play time):
  - Arabic Toons: per-episode and per-movie `servers` (stale tokenized URLs;
    playback always fetches fresh tokens from the page URL).
  - Carateen: per-episode `thumbnail`, `video_id`, `hls`, `season`, and the
    top-level `music` album.

Wrong TMDB matches are dropped too: Arabic Toons and Stardima titles whose
TMDB match is not animated (e.g. the Inspector Gadget cartoon matched to
HBO's "True Detective", Cinderella to the 2015 live-action film) keep only
the match's id (still used to merge an Arabic Toons title with its Stardima
twin), so the app shows the source's own poster and description.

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


def _tmdb_genres(t):
    en = t.get("en") if isinstance(t.get("en"), dict) else {}
    return en.get("genres") or t.get("genres") or []


def drop_live_action_tmdb(items):
    """Strip TMDB matches that are not animated. Returns how many.

    Only the match's id is kept: when an Arabic Toons title and its Stardima
    twin carry the same id, the app still merges them into one card. The
    wrong art, text, genres, English title and popularity all go.
    """
    dropped = 0
    for it in items:
        t = it.get("tmdb")
        if not isinstance(t, dict) or set(t) <= {"tmdb_id", "match_dropped"}:
            continue
        genres = _tmdb_genres(t)
        if genres and "Animation" not in genres:
            it["tmdb"] = {"tmdb_id": t.get("tmdb_id"), "match_dropped": True}
            dropped += 1
    return dropped


def slim_arabictoons(d):
    for ep in _episodes(d.get("shows")):
        ep.pop("servers", None)
    for m in d.get("movies") or []:
        m.pop("servers", None)
    n = drop_live_action_tmdb([*(d.get("shows") or []), *(d.get("movies") or [])])
    print(f"arabictoons: dropped {n} live-action TMDB matches")


def slim_stardima(d):
    n = drop_live_action_tmdb([*(d.get("tvshows") or []), *(d.get("movies") or [])])
    print(f"stardima: dropped {n} live-action TMDB matches")


def slim_carateen(d):
    d.pop("music", None)
    for ep in _episodes(d.get("tvshows")):
        for k in ("thumbnail", "video_id", "hls", "season"):
            ep.pop(k, None)


def main():
    jobs = (
        ("arabictoons_catalog.json", slim_arabictoons),
        ("carateen_catalog.json", slim_carateen),
        ("stardima_catalog.json", slim_stardima),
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
