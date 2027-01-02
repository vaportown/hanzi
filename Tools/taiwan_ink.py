"""Build the paired and course stroke models from the same pinned source as forms.py."""
import argparse
import json
import re
from pathlib import Path

from forms import ROOT, divide, load

GRAPHICS = "a28c478b5178e98f67f510b2d52fde08a69dc664654ef43498253b9b764d46ee"
DICTIONARY = "744bb05d5b0742e9ee35c37791f94d56a173349b3367569e7ca11e510364d203"


def fit_strokes(glyph, destination, donor, count, transform):
    """Move the outlines and center lines together, preserving the pen order."""
    # All coordinates in these pinned outlines are absolute.
    def fit_outline(path):
        tokens = iter(path.split())
        output = []
        for item in tokens:
            if item in ("M", "L", "Q", "C", "Z"):
                output.append(item)
            else:
                output.extend(map(str, transform(float(item), float(next(tokens)))))
        return " ".join(output)

    stop = destination + count
    glyph["strokes"][destination:stop] = [fit_outline(path) for path in donor["strokes"][:count]]
    glyph["medians"][destination:stop] = [
        [transform(x, y) for x, y in line] for line in donor["medians"][:count]
    ]


def writing_graphics(source, chars):
    data = load(source / "graphics.txt", GRAPHICS, set(chars) | {"入", "王", "所"})
    if "內" in data:
        # Keep the frame and fit 入, with its long final stroke above the top.
        # https://dict.variants.moe.edu.tw/dictView.jsp?ID=2683
        if len(data["入"]["strokes"]) != 2 or len(data["內"]["strokes"]) != 4:
            raise ValueError("Review the stroke order for 內")
        fit_strokes(data["內"], 2, data["入"], 2, lambda x, y: [237 + round(x * 0.51), 176 + round(y * 0.94)])
    if "戶" in data:
        # The source repeats the dot and order of 户. The left side of 所 has
        # both left-falling strokes of 戶, followed by the turn and lower bar.
        # https://dict.variants.moe.edu.tw/dictView.jsp?ID=16592
        if len(data["所"]["strokes"]) != 8 or len(data["戶"]["strokes"]) != 4:
            raise ValueError("Review the stroke order for 戶")
        fit_strokes(data["戶"], 0, data["所"], 4, lambda x, y: [55 + round(x * 1.7), round(y * 1.09) - 44])
    if "丟" in data:
        # The top of 丟 is 王. Its first stroke moves to the right.
        # https://dict.variants.moe.edu.tw/dictView.jsp?ID=144
        if len(data["王"]["strokes"]) != 4 or len(data["丟"]["strokes"]) != 6:
            raise ValueError("Review the stroke order for 丟")
        fit_strokes(data["丟"], 0, data["王"], 1, lambda x, y: [round(x) + 8, round(y) + 53])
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
                  "Hanzi adapted 入 for 內, 所 for 戶, and 王 for 丟 on 2027-01-02. "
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
