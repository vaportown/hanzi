"""Build the optional book face from the pinned Noto Serif SC master, offline."""

import argparse
from hashlib import sha256
import json
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = Path(__file__).resolve().parents[1] / "Library"
PIN = "f8d157532fbfaeda587e826d4cd5b21a49186f7c"
BASE = f"https://github.com/notofonts/noto-cjk/tree/{PIN}/Serif"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory", type=Path, help="Folder containing Song.otf and OFL.txt")
    source = parser.parse_args().directory
    master = source / "Song.otf"
    license_file = source / "OFL.txt"
    if sha256(master.read_bytes()).hexdigest() != "2a2eae2628df83556c54018c41e20fa532c1b862c5256ae8b3f23feb918d12ca":
        raise SystemExit("Check NotoSerifCJKsc-Regular.otf at " + BASE)
    if sha256(license_file.read_bytes()).hexdigest() != "6a73f9541c2de74158c0e7cf6b0a58ef774f5a780bf191f2d7ec9cc53efe2bf2":
        raise SystemExit("Check LICENSE at " + BASE)
    font = TTFont(master, recalcTimestamp=False)
    copyright_line = font["name"].getDebugName(0)
    letters = set(json.loads((ROOT / "dictionary.json").read_bytes())["forms"])
    letters.update("。？！，、；：“”《》…（）「」0123456789¥￥. ·")
    options = subset.Options()
    options.name_IDs = ["*"]
    options.layout_features = []
    subsetter = subset.Subsetter(options=options)
    subsetter.populate(text="".join(sorted(letters)))
    subsetter.subset(font)
    name = "Hanzi Book"
    postscript = "HanziBook-Regular"
    for key, value in {1: name, 3: postscript + "-2.003", 4: name, 6: postscript, 16: name}.items():
        font["name"].removeNames(nameID=key)
        font["name"].setName(value, key, 3, 1, 1033)
    cff = font["CFF "].cff
    cff.fontNames[0] = postscript
    top = cff.topDictIndex[0]
    top.FamilyName = name
    top.FullName = name
    for index, part in enumerate(top.FDArray):
        part.FontName = f"HanziBook-{index}"
    output = ROOT / "HanziBook.otf"
    font.save(output)
    if not set(map(ord, letters)).issubset(TTFont(output).getBestCmap()):
        raise SystemExit("Missing a character in the saved subset")
    (ROOT / "Notices" / "HanziBook.txt").write_text(
        f"{copyright_line}\n\nHanzi Book is a subset of Noto Serif CJK SC Regular 2.003.\n"
        f"{BASE}/OTF/SimplifiedChinese/NotoSerifCJKsc-Regular.otf\n"
        "The subset and renamed face remain under the SIL Open Font License.\n\n" +
        "\n".join(line.rstrip() for line in license_file.read_text().splitlines()) + "\n")
    print(len(letters), "code points in", output.name)


if __name__ == "__main__":
    main()
