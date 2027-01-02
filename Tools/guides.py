"""Pair the bundled outlines with pen trajectories from the same graphics file."""
import argparse
from base64 import b64encode
from hashlib import sha256
import json
from pathlib import Path

from forms import ROOT
from taiwan_ink import writing_graphics


def outlines():
    original = json.loads((ROOT / "Library/ink.json").read_text())["strokes"]
    extra = json.loads((ROOT / "Core/Taiwan/Models.json").read_text())["glyphs"]
    return {**original, **{key: value["strokes"] for key, value in extra.items()}}


def fingerprint(strokes):
    return b64encode(sha256("\n".join(strokes).encode()).digest()).decode()


def validate(guides):
    expected = outlines()
    if guides.keys() != {fingerprint(v) for v in expected.values()}:
        raise ValueError("Rebuild writing guides for the bundled outlines")
    for key, strokes in expected.items():
        lines = guides[fingerprint(strokes)]
        if len(strokes) != len(lines) or not all(
            4 <= len(line) <= 512 and len(line) % 2 == 0 and
            all(type(v) is int and -512 <= v <= 1536 for v in line) and
            len(set(zip(line[::2], line[1::2]))) >= 2 for line in lines
        ):
            raise ValueError(f"Review the pen paths for {key}")


def build(source):
    expected = outlines()
    data = writing_graphics(source, expected)
    guides = {}
    for key, strokes in sorted(expected.items()):
        if data[key]["strokes"] != strokes:
            raise ValueError(f"Different outline for {key}")
        # Round fractional coordinates to the nearest unit on the 1,024-unit grid.
        guides[fingerprint(strokes)] = [[round(v) for point in line for v in point] for line in data[key]["medians"]]
    validate(guides)
    output = {
        "notice": "Arphic Technology Co., Ltd. © 1999. Arphic Public License. "
                  "Make Me a Hanzi stroke medians subset reformatted by Hanzi on 2027-01-02. "
                  "Hanzi adapted the pen paths of 入 for 內, 所 for 戶, and 王 for 丟 on the same date. "
                  "No warranty. See Library/Notices/ARPHICPL.TXT.",
        "guides": guides,
    }
    (ROOT / "Core/Taiwan/Guides.json").write_text(
        json.dumps(output, ensure_ascii=False, separators=(",", ":")) + "\n")
    print(f"Prepared {len(guides)} guides covering {sum(map(len, guides.values()))} strokes.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path)
    build(parser.parse_args().source)
