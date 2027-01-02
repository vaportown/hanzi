"""Fast, offline project, distribution and editorial checks for a clean checkout."""

from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
import plistlib
import re
import struct
import sys

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Tools"))
from forms import cues, groups
from guides import validate as validate_guides
from verify import EXTENSIONS, GROUP, GROUPS


def require(value, message):
    if not value:
        sys.exit(message)


def read(file):
    return json.loads((ROOT / file).read_text())


def project():
    project = ROOT / "Hanzi.xcodeproj"
    pbx = (project / "project.pbxproj").read_text()
    for folder in ("App", "UITests", "Shared", "Alerts", "Widgets"):
        for path in ROOT.glob(f"{folder}/**/*.swift"):
            count = 4 if folder == "Shared" else 2
            require(pbx.count(f"/* {path.name} in Sources */") == count, f"Regenerate the project for {path.name}")
            if folder in ("Shared", "Widgets", "Alerts"):
                require("import HanziKit" not in path.read_text(), "Keep the reader out of extension targets")
    for name, (identifier, _) in EXTENSIONS.items():
        require(f"{name} in Embed Foundation Extensions" in pbx and f"PRODUCT_BUNDLE_IDENTIFIER = {identifier};" in pbx,
                f"Missing embedded extension {name}")
    for name in ["App/Hanzi.entitlements", "Shared/Everyday.entitlements"]:
        content = plistlib.loads((ROOT / name).read_bytes())
        require(content.get(GROUPS) == [GROUP], f"Review app group in {name}")
        if name.startswith("Shared"):
            require(set(content) == {GROUPS}, "Keep the extension entitlements limited to the practice group")
    for name in ["Alerts", "Widgets"]:
        privacy = plistlib.loads((ROOT / name / "PrivacyInfo.xcprivacy").read_bytes())
        require(privacy["NSPrivacyTracking"] is False and privacy["NSPrivacyCollectedDataTypes"] == [],
                f"Review privacy disclosure for {name}")
    package_text = (ROOT / "Package.swift").read_text()
    for name in ["Taiwan", "Prompts.tsv", "Recall.tsv"]:
        require(f'.copy("{name}")' in package_text, f"Missing package resource {name}")
    package = project / "project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    require(read(package)["pins"] == read("Package.resolved")["pins"], "Project and Swift package pins differ")
    spec = (ROOT / "project.yml").read_text()
    for key in ["MARKETING_VERSION", "CURRENT_PROJECT_VERSION", "PRODUCT_BUNDLE_IDENTIFIER"]:
        value = re.search(rf' {key}: "?([.\w]+)', spec).group(1)
        require(f"{key} = {value};" in pbx, f"Rebuild the project after changing {key}")
    privacy = plistlib.loads((ROOT / "App/PrivacyInfo.xcprivacy").read_bytes())
    require(privacy["NSPrivacyTracking"] is False, "Review tracking disclosure")
    require("PrivacyInfo.xcprivacy in Resources" in pbx and "Library in Resources" in pbx, "Missing resources")
    info = plistlib.loads((ROOT / "App/Info.plist").read_bytes())
    require(info.get("CFBundleDisplayName") == "Hanzi", "Review app display name")
    require(info.get("UIAppFonts") == ["Library/HanziBook.otf"] and
            (ROOT / "Library/HanziBook.otf").read_bytes()[:4] == b"OTTO", "Check the bundled reading font")
    require('.copy("Passages.json")' in (ROOT / "Package.swift").read_text(), "Include the readings in HanziKit")
    icons = ROOT / "App/Assets.xcassets/AppIcon.appiconset"
    icon = (icons / read(icons / "Contents.json")["images"][0]["filename"]).read_bytes()
    require(icon.startswith(b"\x89PNG") and struct.unpack(">II", icon[16:24]) == (1024, 1024)
            and icon[25] == 2, "A 1024×1024 opaque RGB icon is required")
    notices = ROOT / "Library/Notices"
    require((ROOT / "LICENSE").read_bytes() == (notices / "Hanzi.txt").read_bytes(), "License copy is stale")
    for name in ["FSRS.txt", "MakeMeAHanzi.txt", "LGPL.txt", "GPL.txt", "ARPHICPL.TXT", "HanziBook.txt",
                 "OpenCC-license.txt", "OpenCC-authors.txt"]:
        require((notices / name).is_file(), f"Missing notice {name}")
    journey = read("ra.journeys.json")["journeys"]["follow-the-rice"]
    walk = (ROOT / "App/Walk.swift").read_text()
    for step in journey["steps"]:
        require(f'capture("{Path(step["image"]).stem}"' in walk, f"Missing checkpoint for {step['image']}")
    require(all((ROOT / path).exists() for path in journey["sources"]), "Missing journey source")
    for folder in ("Tools", "Scripts"):
        for path in (ROOT / folder).glob("*.py"):
            compile(path.read_bytes(), path.name, "exec")


def practice_pictures():
    folder = ROOT / "Docs/Practice"
    printed = read("Docs/Practice/Signs.json")
    entries = {entry["text"] for entry in read("Library/reader.json")["entries"]}
    transcripts = re.findall(r"```text\n(.*?)```", (folder / "README.md").read_text(), re.S)
    names = ("family", "menu", "shops", "metro", "airport", "rail")
    require(len(transcripts) == len(names) and tuple(s["id"] for s in printed) == names, "Review the gallery order")
    pbx = (ROOT / "Hanzi.xcodeproj/project.pbxproj").read_text()
    require("Signs.json in Resources" in pbx, "Add the sign labels to the iPhone target")
    total = 0
    for sample, original in zip(printed, transcripts):
        name = sample["id"]
        image = (folder / f"{name}.png").read_bytes()
        require(struct.unpack(">II", image[16:24]) == (1080, 1350) and f"{name}.png in Resources" in pbx,
                f"Check the dimensions and target of {name}")
        boxes = []
        texts = []
        for region in sample["regions"]:
            text = region["label"]
            spoken = region.get("spoken", text)
            require(text in spoken and len(spoken) <= 110, f"Check the spoken context for {text} in {name}")
            x, y, w, h = (region[key] for key in ("x", "y", "width", "height"))
            require(0 <= x < x+w <= 1080 and 0 <= y < y+h <= 1350, f"Clipped area in {name} for {text}")
            require(all(x+w <= l or x >= r or y+h <= t or y >= b for l, t, r, b in boxes),
                    f"Overlapping tap targets in {name} at {text}")
            require(text in original and text.split()[0] in entries, f"Check the transcription of {text} in {name}")
            boxes.append((x, y, x+w, y+h))
            texts.append(text)
        def chinese(value):
            return re.findall(r"[\u3400-\u9fff]", value)
        require(chinese("".join(texts)) == chinese(original), f"Check the reading order and words in {name}")
        total += len(boxes)
    print(f"Checked {total} tap targets on {len(names)} printed signs.")


def check_paths(boards):
    # A forward walk and a reverse walk from the same term prove that any
    # center can reach any other one. Checking only incoming counts misses cycles.
    require(boards, "Missing Atlas neighborhoods")
    start = next(iter(boards))
    incoming = {term: [] for term in boards}
    for center, board in boards.items():
        for neighbor in board:
            incoming[neighbor].append(center)
    for phrase, graph in (("unreachable from", boards), ("without a path to", incoming)):
        visited = {start}
        pending = [start]
        while pending:
            for term in graph[pending.pop()]:
                if term not in visited:
                    visited.add(term)
                    pending.append(term)
        missing = sorted(boards.keys() - visited)
        require(not missing, f"Atlas terms {phrase} {start}: {missing[:5]}")


def library():
    pack = read("Library/current.json")
    require(pack["schema"] == 2 and pack["edition"] >= 1, "Unknown schema or edition")
    for name, item in pack["files"].items():
        data = (ROOT / "Library" / (name + ".json")).read_bytes()
        require(len(data) == item["size"] <= 16_777_216
                and sha256(data).hexdigest() == item["sha256"], f"Check {name} digest or size")
    dictionary = read("Library/dictionary.json")
    validate_guides(read("Core/Taiwan/Guides.json")["guides"])
    ink = read("Library/ink.json")["strokes"]
    require(ink.keys() == dictionary["forms"].keys(), "Missing character outlines")
    overrides = groups({c: len(strokes) for c, strokes in ink.items()})
    notes = cues()
    used = set()
    for text, shape in dictionary["forms"].items():
        parts = shape["parts"]
        owners = Counter(s for part in parts for s in part["strokes"])
        require(owners == Counter(range(len(ink[text]))), f"Check stroke ownership of {text}")
        require(len(parts) > 1 or text in overrides, f"Declare whole forms in Readings/groups.txt for {text}")
        if text in overrides:
            actual = [dict(symbol=part["symbol"], strokes=part["strokes"]) for part in parts]
            require(actual == overrides[text], f"Rebuild the groupings for {text}")
        for part in parts:
            key = (text, part["symbol"])
            require(key in notes and notes[key] == (part["role"], part.get("hint")),
                    f"Check the cue for {key} and run Tools/forms.py")
            require((part["role"] == "whole") == (len(parts) == 1), f"Check the role of {key}")
            label = dictionary["labels"][part["symbol"]]
            require(label["meaning"] and (part["role"] != "sound" or label["reading"]),
                    f"Missing component gloss or sound for {key}")
            used.add(key)
    require(used == set(notes), f"Unused cues for {set(notes) - used}")
    for line in (ROOT / "Readings/components.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            symbol, reading, gloss, full = line.split("|")
            label = dictionary["labels"][symbol]
            require((label["reading"], label["meaning"], label["full"]) == (reading, gloss, full or None),
                    f"Rebuild the label for {symbol}")
    atlas = read("Library/atlas.json")
    terms = atlas["neighborhoods"].keys()
    require(Counter(t for t in atlas["cells"] if t) == Counter(terms), "Incomplete map")
    for term, group in atlas["neighborhoods"].items():
        require(len(set(group)) == len(group) == 15 and group[7] == term and set(group) <= terms,
                f"Check the neighborhood around {term}")
    check_paths(atlas["neighborhoods"])


if __name__ == "__main__":
    project()
    practice_pictures()
    library()
    print("Project, sources, licenses, stroke ownership, atlas and journey checked.")
