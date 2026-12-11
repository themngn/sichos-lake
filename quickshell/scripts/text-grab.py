#!/usr/bin/env python3
"""Text grab (SUPER+SHIFT+T, keybindings.lua): drag a region, OCR it with
tesseract in every installed language, copy the text and say so in a
notification.

Why not just `tesseract -l eng+ukr`: a combined model reads a word spelled
with letters both alphabets share in whichever language it lists first, and
both orders break something (measured on Inter/Roboto 13-16px, 2x
upscaled): eng+ukr read "Підписатися" as "Nignucatuca" and "Від:" as
"Big:"; ukr+eng read "OK" and "Max" as Cyrillic. Tesseract's Cyrillic
*script* model was tried too: it outputs only Cyrillic ("Сепїге ѓог").

So each installed language runs on its own (in parallel, ~0.1s each) and
every word is settled between the runs' readings of it, in this order:

1. Dictionary (hunspell, DICTS): a reading that is a real word in its own
   language beats one that isn't -- "Усі" over "Yci", "новини" over
   "HoBuHU", "Centre" over "Сепіге". Only a reading in its language's own
   alphabet is looked up: uk_UA accepts any Latin token as correct (it
   skips words outside its alphabet), "Nignucatuca" included.
2. Look-alikes -- the same letters in two alphabets, "OK"/"ОК", "Max"/"Мах"
   (LOOKALIKE folds them) -- can't be told apart by pixels at all, so the
   language of the words around them decides: those in the same *group*,
   split at wide gaps, so a row of chips (Gmail's "Усі", "Від: Centre for
   Eastern Studies (OSW)", "Політичні новини") doesn't let one chip's
   language overrule another's.
3. Otherwise the reading more confident in the letters where the two
   differ (differing_conf): whole-word confidence can't settle "Від"/"Big"
   (both real words; eng scored "Big:" 89-96, ukr "Від:" 86-93 -- eng has no
   д, so it is overconfident in g), but д alone scores 99.5-99.6 against g
   94.0-99.5 in Roboto/Inter/Noto/DejaVu/Liberation at 13-16px. Open Sans
   14px is the measured exception (g 99.6, д 99.5): both at tesseract's
   ceiling, a coin toss no tesseract number settles.

Test set this was tuned on (scratch renders, 13-20px, light and dark): the
chip row above, single-line and stacked, in 5 fonts -- 59/60 exact (the
Open Sans case); 14 mixed eng/ukr lines in 3 fonts -- 312/336, every miss
being "OK" inside a Ukrainian sentence read as Cyrillic "ОК": identical
pixels, so the sentence's language wins, and it pastes looking the same.

Runs don't tokenize alike (ukr read "Top PC" as one word "ТорРС"), so words
are matched by on-screen overlap, not by index: overlapping words from all
runs form one cluster, emitted from its winning run as a whole.

grim captures at the output's real scale, so on a 1x monitor UI text is
~11-14px tall, small for tesseract. Upscaling 2x (grayscale) first: on a
13px sample 1x read "Illegal" as "Шедаї", 2x and 3x read it right -- so 2x.
--psm 6 ("one uniform block of text"): a grab is a snippet, not a page.
"""
import re
import subprocess
import sys
from html.parser import HTMLParser

# tesseract language -> hunspell dictionary, and the alphabet a reading must
# be in for that dictionary's verdict to count. A language missing here is
# still OCR'd; its readings just skip step 1.
DICTS = {
    "eng": ("en_US", "latin"), "ukr": ("uk_UA", "cyrillic"), "rus": ("ru_RU", "cyrillic"),
    "deu": ("de_DE", "latin"), "pol": ("pl_PL", "latin"), "fra": ("fr_FR", "latin"),
    "spa": ("es_ES", "latin"), "ita": ("it_IT", "latin"), "ces": ("cs_CZ", "latin"),
}

# Cyrillic letters drawn like a Latin one in common UI fonts, compared
# case-blind: lowercase в к м н т are small capitals (eng read "та" as "Ta",
# "новини" as "HoBuHU"), and case itself is settled by fix_case.
LOOKALIKE = str.maketrans("авекмнорстухіјѕ", "abekmhopctyxijs")

# A gap wider than this many line-heights starts a new group (chips, table
# cells, columns). Word spaces are ~0.3 line-heights at 2x; chip gaps >1.
GROUP_GAP = 0.9


def notify(summary, body=""):
    subprocess.run(["notify-send", "-a", "Text Grab", "-i", "edit-select-text", summary, body])


def languages():
    out = subprocess.run(["tesseract", "--list-langs"], capture_output=True, text=True).stdout
    langs = [l.strip() for l in out.splitlines()[1:] if l.strip() and l.strip() != "osd"]
    return langs or ["eng"]


class _Hocr(HTMLParser):
    """Words from tesseract's hOCR with hocr_char_boxes=1: each ocrx_word
    span holds one ocrx_cinfo span per letter, carrying that letter's
    confidence (x_conf)."""

    def __init__(self, lang):
        super().__init__()
        self.lang, self.words, self.word, self.char = lang, [], None, None

    def handle_starttag(self, tag, attrs):
        a = dict(attrs)
        cls, title = a.get("class"), a.get("title", "")
        if cls == "ocrx_word":
            m = re.search(r"bbox (\d+) (\d+) (\d+) (\d+); x_wconf (\d+)", title)
            x0, y0, x1, y1, conf = (int(v) for v in m.groups())
            self.word = {"lang": self.lang, "chars": [], "conf": float(conf),
                         "x0": x0, "y0": y0, "x1": x1, "y1": y1}
        elif cls == "ocrx_cinfo" and self.word is not None:
            m = re.search(r"x_conf ([\d.]+)", title)
            self.char = [float(m.group(1)) if m else 0.0, ""]

    def handle_data(self, data):
        if self.char is not None:
            self.char[1] += data

    def handle_endtag(self, tag):
        if tag != "span":
            return
        if self.char is not None:
            self.word["chars"].append(self.char)
            self.char = None
        elif self.word is not None:
            w, self.word = self.word, None
            w["text"] = "".join(t for _, t in w["chars"])
            if w["text"].strip():
                w["weakest"] = min(c for c, _ in w["chars"])
                self.words.append(w)


def words_of(hocr, lang):
    p = _Hocr(lang)
    p.feed(hocr)
    return p.words


def overlaps(a, b):
    vy = min(a["y1"], b["y1"]) - max(a["y0"], b["y0"])
    vx = min(a["x1"], b["x1"]) - max(a["x0"], b["x0"])
    return (vy > 0.5 * min(a["y1"] - a["y0"], b["y1"] - b["y0"])
            and vx > 0.33 * min(a["x1"] - a["x0"], b["x1"] - b["x0"]))


def clusters(words):
    parent = list(range(len(words)))

    def find(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    for i in range(len(words)):
        for j in range(i + 1, len(words)):
            if words[i]["lang"] != words[j]["lang"] and overlaps(words[i], words[j]):
                parent[find(i)] = find(j)
    groups = {}
    for i, w in enumerate(words):
        groups.setdefault(find(i), []).append(w)
    return list(groups.values())


def script_of(t):
    letters = [ch for ch in t if ch.isalpha()]
    if not letters:
        return None
    if all("Ѐ" <= ch <= "ӿ" for ch in letters):
        return "cyrillic"
    if all(ch.isascii() or "À" <= ch <= "ɏ" for ch in letters):
        return "latin"
    return "mixed"


def dict_token(t):
    # Strip punctuation around the word; digits or all-caps (OSW, HTTP) make
    # it a code/acronym that no dictionary should vote on.
    core = t.strip(".,:;!?()[]{}\"'«»„“”‘’—–-/\\…")
    if not core or any(ch.isdigit() for ch in core) or (len(core) > 1 and core.isupper()):
        return None
    return core


def real_words(cells):
    """Per (lang, text): True/False from hunspell, None if it can't say."""
    asks = {}
    for c in cells:
        for lang, cand in c["cands"].items():
            if lang not in DICTS:
                continue
            for w in cand["text"].split():
                tok = dict_token(w)
                if tok and script_of(tok) == DICTS[lang][1]:
                    asks.setdefault(lang, set()).add(tok)
    bad = {}
    for lang, toks in asks.items():
        r = subprocess.run(["hunspell", "-d", DICTS[lang][0], "-l"], input="\n".join(toks),
                           capture_output=True, text=True)
        bad[lang] = set(r.stdout.split()) if r.returncode == 0 else None

    def verdict(lang, text):
        if lang not in DICTS or (lang in asks and bad[lang] is None):
            return None
        votes = []
        for w in text.split():
            tok = dict_token(w)
            if tok is None:
                continue
            if script_of(tok) != DICTS[lang][1]:
                votes.append(False)  # wrong alphabet for this language
            else:
                votes.append(tok not in bad.get(lang, set()))
        return None if not votes else all(votes)

    return verdict


SAME_CASE_SHAPE = set("соухѕcoyxs")


def fold(t):
    return t.lower().translate(LOOKALIKE)


def differing_conf(a, b):
    """a's weakest letter among those where it differs from b. Whole-word
    confidence can't settle "Від"/"Big"; д vs g alone can (see header).
    Falls back to the weakest letter overall when the readings don't line
    up letter for letter."""
    if len(a["chars"]) != len(b["chars"]):
        return a["weakest"]
    diff = [ca for (ca, ta), (_, tb) in zip(a["chars"], b["chars"]) if fold(ta) != fold(tb)]
    return min(diff) if diff else a["weakest"]


def fix_case(cand, cands):
    """Letters that differ only in case between the winner and another
    reading take the case of whichever model was surer of that letter: ukr
    read a lone "Усі" as "усі" where eng had "Yci". Only for letters whose
    two cases are drawn alike in both alphabets (SAME_CASE_SHAPE) -- eng has
    no lowercase shaped like т, so its "T" for "та" says nothing about case."""
    chars = list(cand["chars"])
    for other in cands.values():
        if other is cand or len(other["chars"]) != len(chars):
            continue
        for i, ((ca, ta), (cb, tb)) in enumerate(zip(chars, other["chars"])):
            if (ta != tb and ta.lower() in SAME_CASE_SHAPE and fold(ta) == fold(tb)
                    and (ta.isupper() != tb.isupper()) and cb > ca):
                chars[i] = (cb, ta.upper() if tb.isupper() else ta.lower())
    return "".join(t for _, t in chars)


def same_line(a, b):
    return min(a["y1"], b["y1"]) - max(a["y0"], b["y0"]) > 0.5 * min(a["y1"] - a["y0"], b["y1"] - b["y0"])


def main():
    sel = subprocess.run(["slurp", "-d"], capture_output=True, text=True)
    region = sel.stdout.strip()
    if sel.returncode != 0 or not region:
        return 0  # Esc / right-click cancels: no notification

    shot = subprocess.run(["grim", "-g", region, "-t", "png", "-"], capture_output=True).stdout
    img = subprocess.run(["magick", "png:-", "-colorspace", "Gray", "-resize", "200%", "png:-"],
                         input=shot, capture_output=True).stdout

    procs = {l: subprocess.Popen(["tesseract", "stdin", "stdout", "-l", l, "--psm", "6",
                                  "-c", "hocr_char_boxes=1", "hocr"],
                                 stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
             for l in languages()}
    words = []
    for l, p in procs.items():
        out, _ = p.communicate(img)
        words += words_of(out.decode(errors="replace"), l)

    cells = []
    for c in clusters(words):
        cands = {}
        for w in sorted(c, key=lambda w: w["x0"]):
            cands.setdefault(w["lang"], []).append(w)
        cells.append({
            "x0": min(w["x0"] for w in c), "y0": min(w["y0"] for w in c),
            "x1": max(w["x1"] for w in c), "y1": max(w["y1"] for w in c),
            "cands": {l: {"text": " ".join(w["text"] for w in ws),
                          "chars": [ch for i, w in enumerate(ws)
                                    for ch in ([(100.0, " ")] if i else []) + w["chars"]],
                          "weakest": min(w["weakest"] for w in ws)} for l, ws in cands.items()},
        })
    is_word = real_words(cells)

    # Steps 1 and 3 settle a cell on its own; look-alike ties (step 2) wait
    # for their group's language.
    for c in cells:
        cands = c["cands"]
        valid = [l for l in cands if is_word(l, cands[l]["text"])]
        pool = valid if valid else list(cands)
        best = pool[0]
        for l in pool[1:]:
            if differing_conf(cands[l], cands[best]) > differing_conf(cands[best], cands[l]):
                best = l
        c["pick"], c["tied"] = best, [l for l in pool if l != best
                                      and fold(cands[l]["text"]) == fold(cands[best]["text"])]

    # Lines (top to bottom), then groups within a line split at wide gaps.
    cells.sort(key=lambda c: (c["y0"] + c["y1"]) / 2)
    lines = []
    for c in cells:
        if lines and same_line(lines[-1][0], c):
            lines[-1].append(c)
        else:
            lines.append([c])

    out_lines = []
    for line in lines:
        line.sort(key=lambda c: c["x0"])
        # The line's full height, not a word box's: a short lowercase word
        # ("та") has a box half as tall, which made plain word spaces look
        # like group gaps and split sentences.
        height = max(c["y1"] for c in line) - min(c["y0"] for c in line)
        groups, parts = [[line[0]]], []
        for prev, c in zip(line, line[1:]):
            if c["x0"] - prev["x1"] > GROUP_GAP * height:
                groups.append([c])
            else:
                groups[-1].append(c)
        for g in groups:
            votes = {}
            for c in g:
                if not c["tied"]:
                    votes[c["pick"]] = votes.get(c["pick"], 0) + len(c["cands"][c["pick"]]["text"])
            group_lang = max(votes, key=votes.get) if votes else None
            texts = []
            for c in g:
                pick = c["pick"]
                if c["tied"] and group_lang in [pick] + c["tied"]:
                    pick = group_lang
                texts.append(fix_case(c["cands"][pick], c["cands"]))
            parts.append(" ".join(texts))
        out_lines.append(" ".join(parts))

    text = "\n".join(out_lines).strip()
    if not text:
        notify("No text found", "Nothing readable in the selected area.")
        return 1

    subprocess.run(["wl-copy"], input=text.encode())
    # Body preview: the first few lines, so a misread is visible at a glance
    # without opening the clipboard picker.
    shown = [l[:120] for l in out_lines[:4]]
    if len(out_lines) > 4:
        shown.append(f"… {len(out_lines) - 4} more lines")
    notify("Text copied", "\n".join(shown))
    return 0


if __name__ == "__main__":
    sys.exit(main())
