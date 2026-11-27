#!/usr/bin/env python3
# The launcher's words tab: is a word spelt right (hunspell, en_GB), what it means and what else
# says the same (WordNet's database, read here). Prints one line of JSON:
#   {"word", "correct", "suggestions": [...], "senses": [{pos, lemma, words, similar, broader, gloss, examples}],
#    "missing": [what isn't installed], "fix": how to install it}
# usage: dict.py <word or short phrase>      dict.py --install   (WordNet, once)
import json
import os
import re
import shutil
import subprocess
import sys

DICT = "en_GB"
POS = {"noun": "noun", "verb": "verb", "adj": "adjective", "adv": "adverb"}


def spell(text):
    """(correct, suggestions) for text; a phrase is right when each word in it is."""
    words = re.findall(r"[A-Za-z][A-Za-z'’-]*", text)
    if not words:
        return True, []
    try:
        out = subprocess.run(["hunspell", "-d", DICT, "-a"], input="".join("^" + w + "\n" for w in words),
                             capture_output=True, text=True, timeout=5).stdout
    except (OSError, subprocess.TimeoutExpired):
        return True, []
    correct, suggestions = True, []
    for line in out.splitlines()[1:]:          # the first line is hunspell's banner
        if line.startswith("&"):
            correct = False
            if len(words) == 1:
                suggestions = [s.strip() for s in line.split(":", 1)[1].split(",") if s.strip()]
        elif line.startswith("#"):
            correct = False
    return correct, suggestions


# WordNet's database (WNDB: index.<pos>, data.<pos>, <pos>.exc), read directly; no `wn` needed.
# `dict.py --install` fetches WordNet 3.0 once (NLTK's copy, 10 MB) into $XDG_DATA_HOME/wordnet;
# rune-linux ships it in /usr/share/wordnet, used when there's no copy of your own.
WORDNET = os.path.join(os.environ.get("XDG_DATA_HOME") or os.path.expanduser("~/.local/share"), "wordnet")
if not os.path.exists(os.path.join(WORDNET, "data.noun")) and os.path.exists("/usr/share/wordnet/data.noun") \
        and "--install" not in sys.argv:
    WORDNET = "/usr/share/wordnet"
WORDNET_URL = "https://raw.githubusercontent.com/nltk/nltk_data/gh-pages/packages/corpora/wordnet.zip"
FILES = {"noun": "noun", "verb": "verb", "adjective": "adj", "adverb": "adv"}
# Inflections back to the base form, tried in order (WordNet's own morphy rules).
RULES = {"noun": [("s", ""), ("ses", "s"), ("xes", "x"), ("zes", "z"), ("ches", "ch"), ("shes", "sh"),
                  ("men", "man"), ("ies", "y")],
         "verb": [("s", ""), ("ies", "y"), ("es", "e"), ("es", ""), ("ed", "e"), ("ed", ""),
                  ("ing", "e"), ("ing", "")],
         "adjective": [("er", ""), ("est", ""), ("er", "e"), ("est", "e")],
         "adverb": []}


def install():
    import io
    import urllib.request
    import zipfile
    data = urllib.request.urlopen(WORDNET_URL, timeout=60).read()
    os.makedirs(WORDNET, exist_ok=True)
    with zipfile.ZipFile(io.BytesIO(data)) as z:
        for name in z.namelist():
            base = os.path.basename(name)
            if re.fullmatch(r"(index|data)\.(noun|verb|adj|adv)|(noun|verb|adj|adv)\.exc|LICENSE", base):
                with open(os.path.join(WORDNET, base), "wb") as f:
                    f.write(z.read(name))
    print("WordNet in " + WORDNET)


def find_line(path, key):
    """The line of a sorted WNDB file that starts with `key `, by bisecting the file's bytes. The
    licence lines at the top start with spaces, so they sort before every word."""
    key = key.encode() + b" "
    with open(path, "rb") as f:
        def line_after(at):                    # the first whole line starting at or after `at`
            f.seek(at)
            if at:
                f.readline()
            return f.readline()
        lo, hi = 0, os.fstat(f.fileno()).st_size
        while lo < hi:
            mid = (lo + hi) // 2
            line = line_after(mid)
            if not line or line >= key:
                hi = mid
            else:
                lo = mid + 1
        line = line_after(lo)
        return line.decode("utf-8", "replace") if line.startswith(key) else None


def exceptions(pos, word):
    path = os.path.join(WORDNET, FILES[pos] + ".exc")
    line = find_line(path, word) if os.path.exists(path) else None
    return line.split()[1:] if line else []


def clean(w):
    # "glad(p)" → "glad"; WordNet marks where an adjective may go.
    return re.sub(r"\([a-z]+\)$", "", w.strip()).replace("_", " ")


PTR_FILES = {"n": "noun", "v": "verb", "a": "adj", "s": "adj", "r": "adv"}


def synset(file, offset):
    """(words, pointers [(symbol, file, offset, target word index or 0)], gloss text) of a synset."""
    with open(os.path.join(WORDNET, "data." + file), "rb") as data:
        data.seek(int(offset))
        record = data.readline().decode("utf-8", "replace")
    head, _, gloss = record.partition(" | ")
    fields = head.split()
    count = int(fields[3], 16)
    words = [clean(fields[4 + 2 * i]) for i in range(count)]
    at = 4 + 2 * count
    pointers = []
    for i in range(int(fields[at])):
        sym, off, pos, st = fields[at + 1 + 4 * i: at + 5 + 4 * i]
        pointers.append((sym, PTR_FILES[pos], off, int(st[2:], 16)))
    return words, pointers, gloss.strip()


def linked(pointers, symbols, limit):
    """The words of the synsets `pointers` lead to by any of `symbols` (just the one word a
    word-to-word pointer names)."""
    out = []
    for sym, file, off, target in pointers:
        if sym not in symbols:
            continue
        words = synset(file, off)[0]
        for w in ([words[target - 1]] if target else words):
            if w not in out:
                out.append(w)
    return out[:limit]


def senses(text):
    word = text.lower().replace(" ", "_")
    found = []
    for pos, file in FILES.items():
        index = os.path.join(WORDNET, "index." + file)
        tries = [word] + exceptions(pos, word) + [word[:-len(a)] + b for a, b in RULES[pos] if word.endswith(a) and len(word) > len(a)]
        line = next((l for l in (find_line(index, t) for t in tries) if l), None)
        if not line:
            continue
        parts = line.split()
        lemma = clean(parts[0])
        n_ptrs = int(parts[3])
        for off in parts[4 + n_ptrs + 2:]:
            words, pointers, gloss_text = synset(file, off)
            gloss, examples = [], []
            for part in re.split(r';\s*(?=")|;\s+', gloss_text):
                part = part.strip()
                if part.startswith('"'):
                    examples.append(part.strip('"'))
                elif part:
                    gloss.append(part)
            # The index is lower case; the synset has the word as it's written ("Paris").
            lemma = next((w for w in words if w.lower() == lemma.lower()), lemma)
            # A synset is often the word alone ("happy"); its near-synonyms are the synsets it's
            # "similar to" (adjectives: cheerful, joyful, glad…) or says "see also" of.
            similar = [w for w in linked(pointers, {"&", "^"}, 14) if w not in words]
            # And the wider word it's a kind of (walk → travel, go, move), for nouns and verbs.
            broader = linked(pointers, {"@", "@i"}, 6)
            found.append({"pos": pos, "lemma": lemma, "words": words, "similar": similar,
                          "broader": broader, "gloss": "; ".join(gloss), "examples": examples})
    return found


def main():
    if sys.argv[1:] == ["--install"]:
        install()
        return
    text = " ".join(sys.argv[1:]).strip()
    can_spell = bool(shutil.which("hunspell")) and os.path.exists("/usr/share/hunspell/" + DICT + ".dic")
    can_define = os.path.exists(os.path.join(WORDNET, "data.noun"))
    correct, suggestions = spell(text) if can_spell else (True, [])
    print(json.dumps({"word": text, "correct": correct, "suggestions": suggestions[:12],
                      "senses": senses(text) if can_define else [],
                      "missing": ([] if can_spell else ["hunspell-" + DICT.lower()])
                                 + ([] if can_define else ["WordNet"]),
                      "fix": " ; ".join(([] if can_spell else ["sudo pacman -S hunspell-en_gb"])
                                        + ([] if can_define else ["python3 " + os.path.abspath(__file__) + " --install"]))}))


if __name__ == "__main__":
    main()
