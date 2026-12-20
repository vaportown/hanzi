"""Subset Make Me a Hanzi. Retain actual stroke ownership, including interleaved enclosures."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import re
from draft import ROOT, chapters


def load(path, digest, keys=None):
    if sha256(path.read_bytes()).hexdigest() != digest:
        raise ValueError(f"Check the pin for {path.name}")
    return {row["character"]: row for row in map(json.loads, path.open())
            if keys is None or row["character"] in keys}


def mapped_symbols(row):
    symbols = iter(row["decomposition"])
    leaves = {}

    def collect(path):
        symbol = next(symbols)
        if "⿰" <= symbol <= "⿻":
            for i in range(3 if symbol in "⿲⿳" else 2):
                collect(path + (i,))
        elif symbol != "？":
            leaves[path] = symbol
    collect(())
    return leaves


def divide(row, count):
    ch = row["character"]
    if len(row["matches"]) != count:
        raise ValueError(f"Stroke count mismatch for {ch}")
    parts = []
    remaining = set(range(count))
    for path, form in mapped_symbols(row).items():
        strokes = [i for i, p in enumerate(row["matches"]) if p is not None and tuple(p) == path]
        if not strokes:
            continue
        remaining.difference_update(strokes)
        parts.append(dict(symbol=form, strokes=strokes))
    if remaining or len(parts) < 2:
        raise ValueError(f"Assign the strokes of {ch} or mark it as a whole in Readings/groups.txt")
    return parts


def groups(counts):
    """Read the editorial overrides in pen order, including strokes inside a frame."""
    result = {}
    for line_no, line in enumerate((ROOT / "Readings/groups.txt").read_text().splitlines(), 1):
        if not line or line.startswith("#"):
            continue
        char, symbols, owners = line.split("|")
        if (char in result or char not in counts or not 1 <= len(symbols) <= 5
                or len(owners) != counts[char] or set(owners) != set("12345"[:len(symbols)])
                or (len(symbols) == 1 and symbols != char) or (len(symbols) > 1 and char in symbols)):
            raise ValueError(f"Check Readings/groups.txt line {line_no} for {char}")
        result[char] = [
            dict(symbol=symbol, strokes=[j for j, owner in enumerate(owners) if owner == str(i)])
            for i, symbol in enumerate(symbols, 1)
        ]
    return result


def cues():
    """A role describes this part here. Its meaning on its own may differ."""
    notes = {}
    for line in (ROOT / "Readings/parts.txt").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        key, symbol, role, note = line.split("|")
        if ((key, symbol) in notes or not symbol or not 1 <= len(note.strip()) <= 240
                or role not in {"meaning", "sound", "shape", "whole"}):
            raise ValueError(f"Check component note for {key} {symbol}")
        notes[key, symbol] = (role, note)
    return notes


def build(src):
    chars = list(dict.fromkeys("".join(t for _, ts, _ in chapters() for t in ts)))
    d = load(src / "dictionary.txt", "744bb05d5b0742e9ee35c37791f94d56a173349b3367569e7ca11e510364d203")
    g = load(src / "graphics.txt", "a28c478b5178e98f67f510b2d52fde08a69dc664654ef43498253b9b764d46ee", set(chars))
    edited = groups({c: len(g[c]["strokes"]) for c in chars})
    labels = {}
    for line in (ROOT / "Readings/components.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            form, reading, gloss, full = line.split("|")
            if form in labels:
                raise ValueError(f"Duplicate label for {form}")
            labels[form] = dict(meaning=gloss, reading=reading, full=full or None)
    notes = cues()
    used = set()
    shapes = {}
    for char in chars:
        raw = d[char]
        parts = edited.get(char) or divide(raw, len(g[char]["strokes"]))
        for part in parts:
            key = (char, part["symbol"])
            if key not in notes or (notes[key][0] == "whole") != (len(parts) == 1):
                raise ValueError(f"Supply a cue and the appropriate role for {key} in Readings/parts.txt")
            part["role"], part["hint"] = notes[key]
            used.add(key)
        shapes[char] = dict(parts=parts, radical=raw["radical"])
        for symbol in {p["symbol"] for p in parts} | {raw["radical"]}:
            if not symbol or symbol in labels:
                continue
            origin = d[symbol]
            meaning = re.split("[,;(]", origin.get("definition", ""))[0].strip()
            if not meaning:
                raise ValueError(f"Needs an editorial component label for {symbol}")
            labels[symbol] = dict(meaning=meaning, reading=next(iter(origin.get("pinyin", [])), ""))
    if set(notes) != used:
        raise ValueError(f"Missing shape for {set(notes) - used}")
    edition = "2026-12-20"
    dictionary = {"notice": f"Make Me a Hanzi dictionary, LGPL-3.0-or-later. Selected, edited and regrouped {edition}. See Notices.",
                  "labels": labels, "forms": shapes}
    strokes = {"notice": f"Arphic Technology Co., Ltd. © 1999. Arphic Public License. Make Me a Hanzi graphics subset reformatted by Hanzi on {edition}. No warranty. See Notices/ARPHICPL.TXT.",
               "strokes": {ch: g[ch]["strokes"] for ch in chars}}
    for key, data in [("dictionary", dictionary), ("ink", strokes)]:
        (ROOT / f"Library/{key}.json").write_text(json.dumps(data, ensure_ascii=False, sort_keys=True,
                                                           separators=(",", ":")) + "\n")
    print(len(chars), "characters,", len(labels), "component labels,",
          sum(len(form["parts"]) > 1 for form in shapes.values()), "multi-part forms")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    build(parser.parse_args().source)
