"""List independent pronunciation disagreements for editorial review, without auto-fixing tones."""
import json
import re
import sys
from pathlib import Path
from pypinyin import lazy_pinyin, pinyin, Style

rows = []
for path in sorted(Path(sys.argv[1]).glob("*.tsv")):
    if path.name.startswith(("check", "history", "examples")):
        continue
    for line in path.read_text().splitlines():
        if line.strip():
            rows.append(line.split("\t"))
terms = {}
singles = {}
for text, reading, meaning, clue in rows:
    readings = reading.split()
    if len(text) != len(readings):
        print("length", text, reading)
    if len(text) == 1:
        singles[text] = reading
    else:
        terms[text] = reading
    for c, value in zip(text, readings):
        alts = pinyin(c, style=Style.TONE, heteronym=True, strict=False)[0]
        if value not in alts:
            print("check", text, c, value, "/".join(alts))
print("Phrase dictionary disagreements")
for key, value in terms.items():
    other = " ".join(lazy_pinyin(key, style=Style.TONE, strict=False))
    if other != value:
        print(key, value, "/", other)
print("Multiple readings across contexts")
# Repeated characters can have different readings in one sentence (我还没还书).
samples = {key: {} for key in singles}
for term, reading in terms.items():
    for index, (letter, sound) in enumerate(zip(term, reading.split())):
        if letter in samples:
            if term.count(letter) > 1:
                samples[letter][sound] = f"{term}[{index + 1}]"
            else:
                samples[letter].setdefault(sound, term)
for key, value in singles.items():
    sample = samples[key]
    if set(sample) != {value}:
        print(key, value, " ".join(f"{k} {v}" for k, v in sample.items()))

# Compare the labels independently of the readings in the word list. Editors
# should check ambiguous and contracted forms against the intended example.
dictionary = Path(sys.argv[1]).parent / "Library" / "dictionary.json"
if dictionary.exists():
    print("Component labels and sound comparisons")
    data = json.loads(dictionary.read_text())
    for key, label in data["labels"].items():
        sound = label["reading"]
        if not sound:
            continue
        choices = pinyin(key, style=Style.TONE, heteronym=True, strict=False)[0]
        if key not in choices and sound not in choices:
            print("component", key, sound, "/", " ".join(choices))
    for key, form in data["forms"].items():
        for part in form["parts"]:
            if part["role"] != "sound" or not part.get("hint"):
                continue
            symbol = part["symbol"]
            a, b = data["labels"][symbol]["reading"], singles.get(key)
            if not b or a == b:
                continue
            if re.search(r"\b(?:both (?:read|say|sound|are)|exact(?:ly)? (?:the )?same|same (?:sound|tone))\b",
                         part["hint"], re.IGNORECASE):
                print("compare", symbol, a, key, b, "/", part["hint"])
