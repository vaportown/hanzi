"""List independent pronunciation disagreements for editorial review, without auto-fixing tones."""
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
for key, value in singles.items():
    alts = {term: reading.split()[term.index(key)] for term, reading in terms.items() if key in term}
    if set(alts.values()) != {value}:
        sample = {p: w for w, p in alts.items()}
        print(key, value, " ".join(f"{k} {v}" for k, v in sample.items()))
