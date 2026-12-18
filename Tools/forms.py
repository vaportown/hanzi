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
    et = row.get("etymology", {})
    # Overlays like 七 and 十 inside 车 or 冂 and 一 inside 口 are shape matches, not origins.
    # Keep these elemental shapes intact. Individual strokes remain selectable in stroke mode.
    whole = [dict(symbol=ch, strokes=list(range(count)), role="whole")]
    if ch in "车口日月目青王火水木山土田小大中十上下米人女白父石鱼手心马门天母雨力井牛耳羊气子":
        return whole
    if len(row["matches"]) != count:
        raise ValueError(f"Stroke count mismatch for {ch}")
    parts = []
    remaining = set(range(count))
    for path, form in mapped_symbols(row).items():
        strokes = [i for i, p in enumerate(row["matches"]) if p is not None and tuple(p) == path]
        if not strokes:
            continue
        remaining.difference_update(strokes)
        role = "shape"
        if et.get("type") == "pictophonetic":
            if form == et.get("semantic"):
                role = "meaning"
            elif form == et.get("phonetic"):
                role = "sound"
        # Withhold disputed, ambiguous and heavily simplified sound assignments.
        # Show these as visual components unless an editor supplies a specific note.
        if role == "sound" and ch in "可铁到退李登原浆有宫保拿饮量医礼家参雪炭穿觉树烦酱经设旁意联确补认树":
            role = "shape"
        if ch == "可":
            role = "shape"
        # 子 is also a sound indicator in 字. 宀 is the enclosing house.
        if ch == "字":
            role = "sound" if form == "子" else "meaning"
        parts.append(dict(symbol=form, strokes=strokes, role=role))
    if remaining and parts:
        parts.append(dict(symbol="", strokes=sorted(remaining), role="remainder"))
    return parts if len(parts) > 1 else whole


def build(src):
    chars = list(dict.fromkeys("".join(t for _, ts, _ in chapters() for t in ts)))
    d = load(src / "dictionary.txt", "744bb05d5b0742e9ee35c37791f94d56a173349b3367569e7ca11e510364d203")
    g = load(src / "graphics.txt", "a28c478b5178e98f67f510b2d52fde08a69dc664654ef43498253b9b764d46ee", set(chars))
    labels = {}
    for line in (ROOT / "Readings/components.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            form, reading, gloss, full = line.split("|")
            if form in labels:
                raise ValueError(f"Duplicate label for {form}")
            labels[form] = dict(meaning=gloss, reading=reading, full=full or None)
    notes = {}
    for line in (ROOT / "Readings/parts.txt").read_text().splitlines():
        if not line or line.startswith("#"):
            continue
        key, symbol, role, note = line.split("|")
        if (key, symbol) in notes or role not in {"meaning", "sound", "shape", "whole"}:
            raise ValueError(f"Check component note for {key} {symbol}")
        notes[key, symbol] = (role, note)
    used = set()
    shapes = {}
    for char in chars:
        raw = d[char]
        parts = divide(raw, len(g[char]["strokes"]))
        for part in parts:
            key = (char, part["symbol"])
            if key in notes:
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
    edition = "2026-12-18"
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
