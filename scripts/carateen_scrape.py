#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
Carateen catalog scraper  →  assets/carateen_catalog.json

carateen.tv is a Vue SPA whose API responses are AES-256-CBC encrypted. We do
NOT need a browser: every endpoint is plain HTTP + a single static key.

  Crypto : AES-256-CBC / PKCS7,  key = "7annaba3l_loves_crypto_safe_key!"
           iv = hex(payload.iv),  ciphertext = hex(payload.encryptedData)
  Header : X-Cartoony-Client: web-frontend-v1   (required)

Pipeline
  /api/tvshows                              -> 336 shows (id,name,cover,desc,…)
  /api/episodes?id=<show>                   -> episodes (id,title,video_id,…)
  play_url  = https://carateen.tv/watch/<show>/<episode>
              (the app's carateen_resolver decrypts /api/episode at playback)

Output schema mirrors stardima_catalog.json so the Flutter CarateenAdapter
parses it with the same normalized Show/Movie model.

Run:  python scripts/carateen_scrape.py
Then: python scripts/slim_catalogs.py
"""
import os, re, sys, json, time, binascii, argparse
import urllib.request, urllib.error
from concurrent.futures import ThreadPoolExecutor, as_completed

try:
    from Crypto.Cipher import AES
    from Crypto.Util.Padding import unpad
except ImportError:
    sys.stderr.write("pip install pycryptodome\n"); raise

KEY   = b"7annaba3l_loves_crypto_safe_key!"       # 32 bytes -> AES-256
BASE  = "https://carateen.tv"
UA    = ("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
         "(KHTML, like Gecko) Chrome/124.0.0.0 Safari/537.36")
HDRS  = {"User-Agent": UA, "X-Cartoony-Client": "web-frontend-v1",
         "Accept": "application/json", "Referer": BASE + "/"}
ROOT  = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_CATALOG = os.path.join(ROOT, "assets", "carateen_catalog.json")


# ---------------------------------------------------------------- HTTP + crypto
def _raw(path, tries=4):
    last = None
    for i in range(tries):
        try:
            req = urllib.request.Request(BASE + path, headers=HDRS)
            with urllib.request.urlopen(req, timeout=30) as r:
                return r.read().decode("utf-8")
        except Exception as e:                      # noqa: BLE001
            last = e; time.sleep(0.6 * (i + 1))
    raise last


def _decrypt(payload):
    if not (isinstance(payload, dict) and "encryptedData" in payload and "iv" in payload):
        return payload
    iv = binascii.unhexlify(payload["iv"])
    ct = binascii.unhexlify(payload["encryptedData"])
    pt = unpad(AES.new(KEY, AES.MODE_CBC, iv).decrypt(ct), AES.block_size)
    return json.loads(pt.decode("utf-8"))


def api(path):
    return _decrypt(json.loads(_raw(path)))


# --------------------------------------------------------------- normalization
_TAG = re.compile(r"<[^>]+>")
_WS  = re.compile(r"\s+")


def _clean(html):
    if not html:
        return ""
    t = _TAG.sub(" ", str(html)).replace("&nbsp;", " ").replace("&amp;", "&")
    return _WS.sub(" ", t).strip()


IMG = BASE + "/assets/img"


def _poster(show):
    c = show.get("poster_cover") or show.get("poster_cover_alt") or show.get("poster_banner")
    return f"{IMG}/posters/{c}" if c else ""


def _year(show):
    y = str(show.get("release_year") or "").strip()
    m = re.search(r"\d{4}", y)
    return int(m.group(0)) if m else None


def _is_movie(show, ep_count):
    cat = show.get("category") or ""
    return ep_count <= 1 and ("فيلم" in cat or "movie" in cat.lower())


def _episode(show_id, e):
    eid = e.get("id")
    thumb = e.get("thumbnail")
    return {
        "number": (e.get("order_id") or 0),
        "title": e.get("title") or "",
        # the app's carateen_resolver decrypts /api/episode from these ids:
        "play_url": f"{BASE}/watch/{show_id}/{eid}",
        "video_id": str(e.get("video_id") or ""),
        "thumbnail": f"{IMG}/thumbnails/{thumb}" if thumb else "",
        # tg episodes ALSO carry a `season` label (e.g. multi-season shows like
        # سلاحف النينجا); group on it so seasons aren't collapsed into one.
        "season": _season_label(e),
        "hls": bool(e.get("hls_supported", True)),
    }


def build_item(show, episodes):
    """Return (kind, dict): 'movie' for single-episode films, else 'show'."""
    sid = show["id"]
    eps = [_episode(sid, e) for e in
           sorted(episodes, key=lambda x: (x.get("order_id", 0), x.get("id", 0)))]
    base = {
        "id": str(sid),
        "title": show.get("title") or "",
        "poster_url": _poster(show),
        "description": _clean(show.get("description")),
        "category": show.get("category") or "",
        "year": _year(show),
        "views": show.get("views"),
        "rating": show.get("rating"),
        "quality": show.get("quality") or "",
    }
    if _is_movie(show, len(eps)) and eps:
        base["play_url"] = eps[0]["play_url"]
        return "movie", base
    base["seasons"] = _group_into_seasons(eps)
    return "show", base


# ------------------------------------------------------------- SpaceToon (sp)
SP_BASE_WATCH = BASE + "/watch/sp"


def _sp_int(v, default=0):
    """sp episode `number` arrives as int OR numeric string; coerce for sorting."""
    try:
        return int(v)
    except (TypeError, ValueError):
        return default


# sp `season` is an Arabic label ("الجزء الأول" …), NOT a number. Rank the common
# ordinals so seasons order correctly; fall back to first-seen order otherwise.
_AR_ORD = {
    "الاول": 1, "الأول": 1, "الثاني": 2, "الثالث": 3, "الرابع": 4, "الخامس": 5,
    "السادس": 6, "السابع": 7, "الثامن": 8, "التاسع": 9, "العاشر": 10,
    "الحادي عشر": 11, "الثاني عشر": 12,
}


def _season_rank(label):
    if not label:
        return None
    for k, v in _AR_ORD.items():
        if k in label:
            return v
    return None


def _season_label(e):
    """Normalized season label for an episode. The API returns it as an Arabic
    string, an int, null, or 0 — treat null/empty/0 as "no season" so single-
    season shows don't split on a stray 0-vs-null."""
    s = e.get("season")
    if s is None:
        return ""
    s = str(s).strip()
    return "" if s in ("", "0") else s


def _group_into_seasons(built):
    """Group episode dicts by their `season` LABEL (an Arabic string like
    "الجزء الأول") into real seasons, ordered by Arabic ordinal when every label
    is one (else first-seen order), renumbering each season's episodes 1..N.
    A single or empty label yields one season (title ""). Shared by the tg and
    sp builders — BOTH catalogs expose a per-episode `season` label that must
    not be collapsed. Episodes must arrive carrying a numeric `number` used as
    the within-season sort key before renumbering."""
    order, groups = [], {}
    for ep in built:
        key = ep.get("season") or ""
        if key not in groups:
            groups[key] = []
            order.append(key)
        groups[key].append(ep)

    ranks = [_season_rank(k) for k in order]
    if order and all(r is not None for r in ranks) and len(set(ranks)) == len(ranks):
        order = [k for _, k in sorted(zip(ranks, order))]

    seasons = []
    for i, key in enumerate(order, 1):
        eps = sorted(groups[key], key=lambda e: _sp_int(e.get("number"), 0))
        for n, ep in enumerate(eps, 1):
            ep["number"] = n  # local 1..N (source numbers can be global/gapped)
        seasons.append({"number": i, "title": key, "episodes": eps})
    return seasons


def _sp_episode(show_id, e):
    eid = e.get("id")
    num = _sp_int(e.get("number"), 0)
    return {
        "number": num,
        "title": e.get("title") or (f"الحلقة {num}" if num else ""),
        # sp episodes resolve via POST /api/sp/episode/link {episodeId}; the app's
        # carateen_resolver keys on the `/watch/sp/` marker in this URL.
        "play_url": f"{SP_BASE_WATCH}/{show_id}/{eid}",
        "video_id": str(e.get("video_id") or ""),
        "thumbnail": e.get("cover_full_path") or "",
        # raw season label (Arabic string) or "" — used for grouping below.
        "season": _season_label(e),
        "hls": True,
    }


def build_sp_item(show, episodes):
    """Normalize an sp show to the SAME schema build_item emits. Groups episodes
    by their `season` LABEL (an Arabic string like "الجزء الأول") so multi-season
    titles (e.g. أبطال الكرة → 3 seasons) render each season, and renumbers each
    season's episodes 1..N for clean display. Returns (kind, dict)."""
    sid = show["id"]
    base = {
        "id": f"sp_{sid}",
        "title": show.get("name") or "",
        "poster_url": show.get("cover_full_path") or "",
        "description": _clean(show.get("pref")),
        "category": show.get("planet_name") or "",
        "year": _year({"release_year": show.get("release_year")}),
        "views": show.get("views"),
        "rating": show.get("rating"),
        "total_votes": show.get("total_votes"),
        "quality": "",
    }
    built = [_sp_episode(sid, e) for e in episodes]
    is_movie = bool(show.get("is_movie")) or len(built) <= 1
    if is_movie and built:
        base["play_url"] = built[0]["play_url"]
        return "movie", base
    base["seasons"] = _group_into_seasons(built)
    return "show", base


def scrape_sp(progress=lambda *_: None, log=lambda *_: None,
              stop=lambda: False, workers=8):
    """Fetch /api/sp/tvshows + /api/sp/episodes. Returns (tvshows, movies)."""
    log("fetching sp show list  /api/sp/tvshows …")
    shows = api("/api/sp/tvshows")
    total = len(shows)
    log(f"sp: {total} shows")
    results = [None] * total
    idx = {s["id"]: i for i, s in enumerate(shows)}
    done = 0

    def fetch(show):
        if stop():
            return show["id"], None
        eps = api(f"/api/sp/episodes?id={show['id']}")
        return show["id"], build_sp_item(
            show, eps if isinstance(eps, list) else [])

    with ThreadPoolExecutor(max_workers=workers) as ex:
        futs = [ex.submit(fetch, s) for s in shows]
        for fut in as_completed(futs):
            if stop():
                break
            sid, built = fut.result()
            if built is not None:
                results[idx[sid]] = built
            done += 1
            if done % 10 == 0 or done == total:
                progress(done, total, "sp")
                log(f"sp [{done}/{total}]")

    tv = [r[1] for r in results if r and r[0] == "show"]
    mv = [r[1] for r in results if r and r[0] == "movie"]
    log(f"sp catalog: {len(tv)} shows / {len(mv)} movies")
    return tv, mv


# -------------------------------------------------------------------- scrape
def run(progress=lambda done, total, msg="": None, log=lambda *_: None,
        stop=lambda: False, workers=8):
    """Full scrape. `progress(done,total,msg)` + `log(msg)` drive any UI;
    `stop()` lets a UI cancel. Returns the catalog dict."""
    t0 = time.time()
    log("fetching show list  /api/tvshows …")
    shows = api("/api/tvshows")
    total = len(shows)
    log(f"{total} shows")
    progress(0, total, "shows")

    results = [None] * total
    idx = {s["id"]: i for i, s in enumerate(shows)}
    done = 0

    def fetch(show):
        if stop():
            return show["id"], None
        eps = api(f"/api/episodes?id={show['id']}")
        return show["id"], build_item(show, eps if isinstance(eps, list) else [])

    with ThreadPoolExecutor(max_workers=workers) as ex:
        futs = [ex.submit(fetch, s) for s in shows]
        for fut in as_completed(futs):
            if stop():
                break
            sid, built = fut.result()
            if built is not None:
                results[idx[sid]] = built
            done += 1
            if done % 5 == 0 or done == total:
                title = built[1]["title"] if built else ""
                progress(done, total, title)
                log(f"[{done}/{total}] {title or '(skip)'}")

    tvshows = [r[1] for r in results if r and r[0] == "show"]
    movies = [r[1] for r in results if r and r[0] == "movie"]
    n_eps = sum(len(se["episodes"]) for s in tvshows for se in s["seasons"])
    log(f"catalog: {len(tvshows)} shows / {n_eps} episodes / {len(movies)} movies")

    sp_tv, sp_mv = scrape_sp(progress, log, stop, workers)
    tvshows = tvshows + sp_tv
    movies = movies + sp_mv
    log(f"combined: {len(tvshows)} shows / {len(movies)} movies (tg + sp)")

    catalog = {
        "source": "carateen",
        "generated_at": int(time.time()),
        "tvshows": tvshows,
        "movies": movies,
    }
    log(f"done in {time.time()-t0:.0f}s")
    return catalog


def save(catalog):
    os.makedirs(os.path.dirname(OUT_CATALOG), exist_ok=True)
    with open(OUT_CATALOG, "w", encoding="utf-8") as f:
        json.dump(catalog, f, ensure_ascii=False, separators=(",", ":"))
    return os.path.getsize(OUT_CATALOG)


if __name__ == "__main__":
    ap = argparse.ArgumentParser()
    ap.add_argument("--workers", type=int, default=8)
    args = ap.parse_args()
    cat = run(
        progress=lambda d, t, m="": print(f"\r{d}/{t} {m[:40]:<40}", end="", flush=True),
        log=lambda m: print("\n" + str(m)) if not str(m).startswith("[") else None,
        workers=args.workers)
    sz = save(cat)
    print(f"\nSAVED {OUT_CATALOG} ({sz/1e6:.1f} MB)")
