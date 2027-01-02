"""Build the paired and course stroke models from the same pinned source as forms.py."""
import argparse
import json
import re
from pathlib import Path

from forms import ROOT, divide, load

GRAPHICS = "a28c478b5178e98f67f510b2d52fde08a69dc664654ef43498253b9b764d46ee"
DICTIONARY = "744bb05d5b0742e9ee35c37791f94d56a173349b3367569e7ca11e510364d203"


def writing_graphics(source, chars):
    data = load(source / "graphics.txt", GRAPHICS, set(chars) | {"入"})
    if "內" in data:
        # Both source glyphs use the short final mark of 内. In the Taiwan
        # form the long, right-falling stroke of 入 rises above the frame.
        # Keep the frame. Fit the two paths and medians of the same typeface's
        # 入 together. See https://dict.variants.moe.edu.tw/dictView.jsp?ID=2683
        def fit(x, y):
            return [237 + round(float(x) * 0.51), 176 + round(float(y) * 0.94)]

        def inset(path):
            # The pinned outlines contain absolute M, L, Q, and C coordinates.
            tokens = iter(path.split())
            output = []
            for item in tokens:
                if item in ("M", "L", "Q", "C", "Z"):
                    output.append(item)
                else:
                    output.extend(map(str, fit(item, next(tokens))))
            return " ".join(output)

        entry = data["入"]
        frame = data["內"]
        if len(entry["strokes"]) != 2 or len(frame["strokes"]) != 4:
            raise ValueError("Review the stroke order for 內")
        frame["strokes"][2:] = [inset(path) for path in entry["strokes"]]
        frame["medians"][2:] = [[fit(x, y) for x, y in line] for line in entry["medians"]]
    return data


def build(source):
    folder = ROOT / "Core/Taiwan"
    corpus = (folder / "Forms.tsv").read_text().splitlines()[1:]
    chars = set("".join(row.split("\t")[1] for row in corpus))
    for name in ["Words.tsv", "Examples.tsv", "Variants.tsv", "Help.tsv", "Conversations.json", "Stories.tsv", "Scenes.tsv", "Cues.tsv",
                 "Sentences.tsv", "PhraseSections.tsv", "Phrases.tsv", "../../Ambient/Prompts.tsv"]:
        chars.update(re.findall(r"[\u3400-\u9fff]", (folder / name).read_text()))
    chars -= set(json.loads((ROOT / "Library/ink.json").read_text())["strokes"])
    graphics = writing_graphics(source, chars)
    dictionary = load(source / "dictionary.txt", DICTIONARY, chars)
    missing = chars - graphics.keys()
    if missing:
        raise ValueError(f"Review missing script or course glyphs {sorted(missing)}")
    glyphs = {}
    for char in sorted(chars):
        strokes = graphics[char]["strokes"]
        try:
            parts = divide(dictionary[char], len(strokes))
        except ValueError:
            # A whole glyph is safer than assigning a stray stroke to a clue.
            parts = [dict(symbol=char, strokes=list(range(len(strokes))))]
        for piece in parts:
            piece["role"] = "whole" if len(parts) == 1 else "shape"
        glyphs[char] = dict(strokes=strokes, parts=parts)
    data = {
        "notice": "Arphic Technology Co., Ltd. © 1999. Arphic Public License. "
                  "Make Me a Hanzi graphics subset reformatted by Hanzi on 2027-01-01. "
                  "Hanzi fitted 入 to the frame of 內 for Taiwan on 2027-01-02. "
                  "No warranty. See Library/Notices/ARPHICPL.TXT. Grouping from Make Me a Hanzi "
                  "dictionary under LGPL 3 or later. See Library/Notices/MakeMeAHanzi.txt.",
        "glyphs": glyphs,
    }
    (folder / "Models.json").write_text(json.dumps(data, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"Prepared {len(glyphs)} additional models, "
          f"{sum(len(g['parts']) > 1 for g in glyphs.values())} with complete shape groups.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    build(parser.parse_args().source)
