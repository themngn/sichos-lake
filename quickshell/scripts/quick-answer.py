#!/usr/bin/env python3
"""The launcher's online quick answers (Launcher.qml + the QuickAnswers singleton).

  quick-answer.py rates                  refresh the exchange-rate cache if it's
                                         older than MAX_AGE, then print it
  quick-answer.py translate <src> <dst> <text>
                                         one JSON line: {text, detected}
  quick-answer.py define <word>          one JSON line: {word, phonetic, lang,
                                         meanings: [{pos, defs}]}

Only ever run for a query the launcher recognised as one of these (a currency
pair, "tr ...", "xx>yy ...", "define ..."), and only while Settings > Apps >
Search & Launcher's online answers are on -- a plain search never gets here.
Every error is printed as {"error": "..."} so the row can say what went wrong.

Sources (all free, no account; each sees the text it's asked about plus this
machine's IP):
  - rates: open.er-api.com (ExchangeRate-API's open endpoint), USD base, 166
    currencies, updated daily. Chosen over ECB/frankfurter because the ECB
    set has no UAH. Cached in ~/.cache/sichos/fx-rates.json with its date; the
    launcher converts from that file locally, so it works offline.
  - translate: MyMemory (api.mymemory.translated.net), anonymous quota of
    about 5000 characters a day. No email is sent (the `de=` parameter).
  - define: dictionaryapi.dev for English; Ukrainian (Cyrillic) words go to
    en.wiktionary's REST definitions, whose Ukrainian section has English
    glosses -- uk.wiktionary has no REST definition endpoint (501).
"""
import html
import json
import os
import re
import sys
import time
import urllib.error
import urllib.parse
import urllib.request

UA = "Mozilla/5.0 (X11; Linux x86_64)"
TIMEOUT = 8
MAX_AGE = 8 * 3600
CACHE = os.path.join(os.environ.get("XDG_CACHE_HOME") or os.path.expanduser("~/.cache"), "sichos", "fx-rates.json")


def fetch(url):
    req = urllib.request.Request(url, headers={"User-Agent": UA, "Accept": "application/json"})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        return json.load(r)


def why(e):
    """'Network is unreachable', not '<urlopen error [Errno 101] ...>'."""
    r = getattr(e, "reason", e)
    return getattr(r, "strerror", None) or str(r)


def out(obj):
    print(json.dumps(obj, ensure_ascii=False))


def rates():
    cached = None
    try:
        with open(CACHE) as f:
            cached = json.load(f)
    except (OSError, ValueError):
        pass
    if cached and time.time() - cached.get("fetched", 0) < MAX_AGE:
        return out(cached)
    try:
        d = fetch("https://open.er-api.com/v6/latest/USD")
        if d.get("result") != "success" or not d.get("rates"):
            raise ValueError(d.get("error-type") or "bad answer")
        fresh = {"base": "USD", "date": d.get("time_last_update_unix", 0), "fetched": int(time.time()),
                 "source": "open.er-api.com", "rates": d["rates"]}
        os.makedirs(os.path.dirname(CACHE), exist_ok=True)
        tmp = CACHE + ".tmp"
        with open(tmp, "w") as f:
            json.dump(fresh, f)
        os.replace(tmp, CACHE)
        out(fresh)
    except (OSError, ValueError, urllib.error.URLError) as e:
        # Offline: the old file is still the answer (the launcher shows its date).
        out(cached if cached else {"error": "Couldn't fetch exchange rates (%s)" % why(e)})


def translate(src, dst, text):
    pair = ("autodetect" if src == "auto" else src) + "|" + dst
    try:
        d = fetch("https://api.mymemory.translated.net/get?" + urllib.parse.urlencode({"q": text, "langpair": pair}))
    except (OSError, ValueError, urllib.error.URLError) as e:
        return out({"error": "Translation failed (%s)" % why(e)})
    rd = d.get("responseData") or {}
    status = d.get("responseStatus")
    t = rd.get("translatedText") or ""
    if str(status) != "200" or not t:
        return out({"error": d.get("responseDetails") or "No translation"})
    if d.get("quotaFinished"):
        return out({"error": "MyMemory's daily free quota is used up"})
    out({"text": html.unescape(t), "detected": rd.get("detectedLanguage") or (src if src != "auto" else "")})


def strip_tags(s):
    return re.sub(r"\s+", " ", html.unescape(re.sub(r"<[^>]+>", "", s))).strip()


def define(word):
    w = word.strip()
    if re.search(r"[Ѐ-ӿ]", w):
        try:
            d = fetch("https://en.wiktionary.org/api/rest_v1/page/definition/" + urllib.parse.quote(w))
        except urllib.error.HTTPError as e:
            return out({"error": "No entry for “%s”" % w if e.code == 404 else "Wiktionary failed (%s)" % why(e)})
        except (OSError, ValueError, urllib.error.URLError) as e:
            return out({"error": "Wiktionary failed (%s)" % why(e)})
        entries = d.get("uk") or []
        meanings = []
        for e in entries:
            defs = [strip_tags(x.get("definition", "")) for x in e.get("definitions", [])]
            defs = [x for x in defs if x]
            if defs:
                meanings.append({"pos": e.get("partOfSpeech", "").lower(), "defs": defs[:4]})
        if not meanings:
            return out({"error": "No Ukrainian entry for “%s”" % w})
        return out({"word": w, "phonetic": "", "lang": "uk", "source": "en.wiktionary.org", "meanings": meanings[:3]})
    try:
        d = fetch("https://api.dictionaryapi.dev/api/v2/entries/en/" + urllib.parse.quote(w.lower()))
    except urllib.error.HTTPError as e:
        return out({"error": "No entry for “%s”" % w if e.code == 404 else "Dictionary failed (%s)" % why(e)})
    except (OSError, ValueError, urllib.error.URLError) as e:
        return out({"error": "Dictionary failed (%s)" % why(e)})
    if not isinstance(d, list) or not d:
        return out({"error": "No entry for “%s”" % w})
    phon = next((p.get("text") for e in d for p in [{"text": e.get("phonetic")}] + e.get("phonetics", []) if p.get("text")), "")
    meanings = []
    for e in d:
        for m in e.get("meanings", []):
            defs = [x.get("definition", "") for x in m.get("definitions", []) if x.get("definition")]
            if defs:
                meanings.append({"pos": m.get("partOfSpeech", ""), "defs": defs[:4]})
    out({"word": d[0].get("word", w), "phonetic": phon, "lang": "en", "source": "dictionaryapi.dev", "meanings": meanings[:3]})


def main():
    a = sys.argv[1:]
    if a[:1] == ["rates"]:
        rates()
    elif a[:1] == ["translate"] and len(a) >= 4:
        translate(a[1], a[2], " ".join(a[3:]))
    elif a[:1] == ["define"] and len(a) >= 2:
        define(" ".join(a[1:]))
    else:
        sys.exit(__doc__)


if __name__ == "__main__":
    main()
