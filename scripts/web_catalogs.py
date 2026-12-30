#!/usr/bin/env python3
"""Prepare the bundled catalogs of a finished web build (used by build_site.sh).

The browser demo never contacts the source sites, so their page and image links
are left out of what gets published: page links become short opaque ids (the app
only needs them to be unique), images it can't load are blanked. TMDB images
stay. The files under assets/ in the repo are not touched.

Usage: web_catalogs.py <build>/assets/assets
"""
import hashlib
import json
import sys
from pathlib import Path

IMAGE_KEYS = ("thumb", "poster", "backdrop", "image", "cover")


def clean(node, key=""):
    if isinstance(node, dict):
        return {k: clean(v, k) for k, v in node.items()}
    if isinstance(node, list):
        return [clean(v, key) for v in node]
    if isinstance(node, str) and node.startswith(("http://", "https://", "//")):
        if "image.tmdb.org" in node:
            return node
        if key == "th" or any(k in key for k in IMAGE_KEYS):
            return ""
        return "demo:" + hashlib.sha1(node.encode()).hexdigest()[:12]
    return node


def main():
    files = sorted(Path(sys.argv[1]).glob("*.json"))
    if not files:
        sys.exit(f"no catalogs in {sys.argv[1]}")
    for f in files:
        before = f.stat().st_size
        data = clean(json.loads(f.read_text(encoding="utf-8")))
        f.write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")), encoding="utf-8")
        print(f"{f.name}: {before / 1e6:.1f} MB -> {f.stat().st_size / 1e6:.1f} MB")


main()
