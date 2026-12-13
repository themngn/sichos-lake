#!/usr/bin/env python3
"""Lyrics for the Now playing card (Lyrics.qml), from LRCLIB (lrclib.net,
free, no key).

    lyrics.py --artist A --title T [--album B] [--length SECONDS]

Emits one JSON line:
  {"status": "synced", "lines": [{"t": seconds, "text": str}, ...]}
  {"status": "plain", "text": str}
  {"status": "instrumental"} | {"status": "none"} | {"status": "error"}

Only what the lookup needs leaves the machine: artist, title, album and
duration, to lrclib.net, with a User-Agent naming this client and nothing
else. Every answer except "error" (offline, timeout, 5xx) is cached under
~/.cache/sichos/lyrics/, so a track is looked up once; a "none" is retried
after a week, in case someone has added it since.
"""
import argparse
import hashlib
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

API = "https://lrclib.net/api"
# LRCLIB asks clients to identify themselves; the client, never the user.
USER_AGENT = "SichOS-lyrics/1.0 (quickshell Now playing; +https://lrclib.net)"
CACHE_DIR = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"),
                         "sichos", "lyrics")
NONE_RETRY_SECS = 7 * 24 * 3600
# How far a search hit's duration may be from the player's and still be this
# recording (radio edits and remasters differ by a few seconds; a live or
# extended version by far more).
DURATION_SLACK = 8

# What browsers and YouTube add around a song's title -- "(Official Video)",
# "[Lyrics]", "| 4K" -- which LRCLIB's titles never carry.
_NOISE = re.compile(
    r"\s*[\(\[][^\)\]]*\b(official|video|audio|lyrics?|lyric video|visuali[sz]er|music video|mv|hd|4k|"
    r"remaster(ed)?|explicit|clip|премьера|кліп|прем'єра)\b[^\)\]]*[\)\]]",
    re.IGNORECASE)


def clean_title(title):
    title = _NOISE.sub("", title)
    title = re.sub(r"\s*\|.*$", "", title)
    # Spotify's "Song - 2011 Remaster" / "Song - Live at ..." / "- Radio Edit".
    title = re.sub(r"\s+-\s+(\d{4}\s+)?(remaster(ed)?|live|radio edit|mono|stereo|single version|bonus track)\b.*$",
                   "", title, flags=re.IGNORECASE)
    return title.strip()


def clean_artist(artist):
    # YouTube's auto-generated music channels: "Artist - Topic".
    artist = re.sub(r"\s*-\s*Topic$", "", artist)
    # Multiple artists as one string; LRCLIB lists the first.
    return artist.strip()


def get_json(path, params, timeout=8):
    url = API + path + "?" + urllib.parse.urlencode(params)
    req = urllib.request.Request(url, headers={"User-Agent": USER_AGENT})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.load(resp)


_TAG = re.compile(r"\[(\d+):(\d+(?:[.:]\d+)?)\]")


def parse_lrc(lrc):
    """[mm:ss.xx]text lines -> sorted [{"t", "text"}]. A line may carry several
    timestamps (a repeated chorus); [offset:+ms] shifts them all."""
    offset = 0.0
    m = re.search(r"\[offset:\s*([+-]?\d+)\]", lrc, re.IGNORECASE)
    if m:
        offset = int(m.group(1)) / 1000.0
    out = []
    for raw in lrc.splitlines():
        stamps = []
        rest = raw
        while True:
            m = _TAG.match(rest.strip())
            if not m:
                break
            secs = int(m.group(1)) * 60 + float(m.group(2).replace(":", "."))
            stamps.append(secs)
            rest = rest.strip()[m.end():]
        if not stamps:
            continue
        text = rest.strip()
        for s in stamps:
            out.append({"t": round(max(0.0, s - offset), 3), "text": text})
    out.sort(key=lambda x: x["t"])
    return out


def to_result(rec):
    if not rec:
        return {"status": "none"}
    if rec.get("instrumental"):
        return {"status": "instrumental"}
    synced = rec.get("syncedLyrics") or ""
    if synced.strip():
        lines = parse_lrc(synced)
        if lines:
            return {"status": "synced", "lines": lines}
    plain = (rec.get("plainLyrics") or "").strip()
    if plain:
        return {"status": "plain", "text": plain}
    return {"status": "none"}


def pick(results, length, artist, title):
    """The best search hit: this recording's duration if we know it, synced
    over plain. Failing the duration, a hit with exactly this artist and
    title: a player's length can be off (VLC guessed half of an MP3's at
    first), and a near-miss timing beats no lyrics."""
    def has(r):
        return r.get("syncedLyrics") or r.get("plainLyrics") or r.get("instrumental")

    def ok(r):
        return not length or abs((r.get("duration") or 0) - length) <= DURATION_SLACK

    def same(r):
        return ((r.get("artistName") or "").casefold() == artist.casefold()
                and (r.get("trackName") or "").casefold() == title.casefold())
    usable = [r for r in results if has(r) and ok(r)] or [r for r in results if has(r) and same(r)]
    if not usable:
        return None
    usable.sort(key=lambda r: (not r.get("syncedLyrics"),
                               abs((r.get("duration") or 0) - length) if length else 0))
    return usable[0]


def lookup(artist, title, album, length):
    # The exact match first: LRCLIB's /get wants all four, the duration
    # within 2 s. Without a duration only /search can answer.
    if length:
        params = {"artist_name": artist, "track_name": title, "album_name": album,
                  "duration": int(round(length))}
        try:
            rec = get_json("/get", params)
            res = to_result(rec)
            if res["status"] == "synced" or res["status"] == "instrumental":
                return res
            fallback = res
        except urllib.error.HTTPError as e:
            if e.code != 404:
                raise
            fallback = {"status": "none"}
    else:
        fallback = {"status": "none"}
    # Fuzzy: another album or a slightly different duration may have synced
    # lines where the exact record only has plain ones (or doesn't exist).
    params = {"track_name": title}
    if artist:
        params["artist_name"] = artist
    hit = pick(get_json("/search", params), length, artist, title)
    res = to_result(hit)
    if res["status"] == "none" or (res["status"] == "plain" and fallback["status"] == "plain"):
        return fallback if fallback["status"] != "none" else res
    return res


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--artist", default="")
    ap.add_argument("--title", default="")
    ap.add_argument("--album", default="")
    ap.add_argument("--length", type=float, default=0)
    a = ap.parse_args()

    artist = clean_artist(a.artist)
    title = clean_title(a.title)
    # A browser tab with no artist: "Artist - Title" in the title.
    if not artist and " - " in title:
        artist, title = (s.strip() for s in title.split(" - ", 1))
    # No artist: a title alone matches whatever song shares it (a YouTube
    # video named like one would get a stranger's lyrics), so don't guess.
    if not title or not artist:
        print(json.dumps({"status": "none"}))
        return
    # Over 20 minutes is a video, a mix or a podcast, not a song: don't send
    # its name off to be looked up.
    if a.length > 1200:
        print(json.dumps({"status": "none"}))
        return
    length = a.length if a.length > 0 else 0

    key = hashlib.sha1("\n".join([artist.lower(), title.lower(), a.album.lower(),
                                  str(int(round(length)))]).encode()).hexdigest()
    path = os.path.join(CACHE_DIR, key + ".json")
    try:
        with open(path, encoding="utf-8") as f:
            cached = json.load(f)
        if cached.get("status") != "none" or time.time() - os.path.getmtime(path) < NONE_RETRY_SECS:
            print(json.dumps(cached, ensure_ascii=False))
            return
    except (OSError, ValueError):
        pass

    try:
        res = lookup(artist, title, a.album, length)
    except (urllib.error.URLError, OSError, ValueError) as e:
        print("lyrics.py: " + str(e), file=sys.stderr)
        print(json.dumps({"status": "error"}))
        return

    try:
        os.makedirs(CACHE_DIR, exist_ok=True)
        tmp = path + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(res, f, ensure_ascii=False)
        os.replace(tmp, path)
    except OSError:
        pass
    print(json.dumps(res, ensure_ascii=False))


if __name__ == "__main__":
    main()
