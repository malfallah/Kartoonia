#!/usr/bin/env python3
"""Find the official YouTube trailer of every catalog title, for the browser demo.

Writes web/demo/trailers.json: {"tv/<tmdb id>" | "movie/<tmdb id>": "<youtube id>"}.
Only videos TMDB marks as official are kept. Safe to stop and re-run: finished
lookups are kept in build/trailers_cache.json.

Key: TMDB_TOKEN (v4 read access token) or TMDB_API_KEY (v3), as for the enrichers.
"""
import json
import os
import sys
import time
import urllib.error
import urllib.request
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT = ROOT / "web/demo/trailers.json"
CACHE = ROOT / "build/trailers_cache.json"
LANG_ORDER = {"en": 0, "ar": 1}


def titles():
    """Every (kind, id) the app could ask for."""
    found = set()

    def walk(node, kind):
        if isinstance(node, list):
            for v in node:
                walk(v, kind)
        elif isinstance(node, dict):
            if node.get("tmdb_id") and not node.get("match_dropped"):
                found.add((node.get("type") or kind, node["tmdb_id"]))
            for v in node.values():
                walk(v, kind)

    for f in ("arabictoons", "stardima", "wcoflix"):
        data = json.loads((ROOT / f"assets/{f}_catalog.json").read_text(encoding="utf-8"))
        for section, items in data.items():
            walk(items, "movie" if section == "movies" else "tv")
    return sorted(f"{k}/{i}" for k, i in found if k in ("tv", "movie"))


def best(videos):
    ok = [v for v in videos
          if v.get("site") == "YouTube" and v.get("official") and v.get("type") in ("Trailer", "Teaser")]
    ok.sort(key=lambda v: (v["type"] != "Trailer", LANG_ORDER.get(v.get("iso_639_1"), 2), -(v.get("size") or 0)))
    return ok[0]["key"] if ok else None


def lookup(key):
    url = f"https://api.themoviedb.org/3/{key}/videos?include_video_language=en,ar,ja,null"
    headers = {"Accept": "application/json"}
    if os.environ.get("TMDB_TOKEN"):
        headers["Authorization"] = "Bearer " + os.environ["TMDB_TOKEN"]
    elif os.environ.get("TMDB_API_KEY"):
        url += "&api_key=" + os.environ["TMDB_API_KEY"]
    for attempt in range(5):
        try:
            with urllib.request.urlopen(urllib.request.Request(url, headers=headers), timeout=15) as r:
                return key, best(json.load(r).get("results", [])), True
        except urllib.error.HTTPError as e:
            if e.code == 404:
                return key, None, True
            if e.code in (401, 403):
                sys.exit(f"TMDB refused the key (HTTP {e.code})")
            time.sleep(float(e.headers.get("Retry-After") or 2 ** attempt))
        except OSError:
            time.sleep(2 ** attempt)
    return key, None, False


def main():
    cache = json.loads(CACHE.read_text()) if CACHE.exists() else {}
    keys = titles()
    todo = [k for k in keys if k not in cache]
    print(f"{len(keys)} titles, {len(todo)} to look up", flush=True)
    if todo:
        lookup(todo[0])  # a bad key stops here, not 8 threads deep
    failed = 0
    CACHE.parent.mkdir(exist_ok=True)
    with ThreadPoolExecutor(8) as pool:
        for n, (key, video, done) in enumerate(pool.map(lookup, todo), 1):
            if done:
                cache[key] = video
            else:
                failed += 1
            if n % 500 == 0 or n == len(todo):
                CACHE.write_text(json.dumps(cache))
                print(f"{n}/{len(todo)}", flush=True)
    result = {k: cache[k] for k in keys if cache.get(k)}
    OUT.write_text(json.dumps(result, separators=(",", ":")) + "\n")
    print(f"{len(result)} trailers, {failed} lookups failed")


main()
