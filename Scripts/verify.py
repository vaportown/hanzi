"""Inspect a TestFlight export locally. Report checks, never the signing identity."""

import argparse
from hashlib import sha256
import json
from pathlib import Path
import plistlib
import subprocess
import tempfile

from ios_sdk import read_build_info

BUNDLE = "town.vapor.hanzi"


def check(condition, message):
    if not condition:
        raise ValueError(message)


def capture(*cmd):
    return subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=75).stdout


def verify(package, team, project):
    with tempfile.TemporaryDirectory(prefix="verify-hanzi-") as root:
        capture("ditto", "-x", "-k", package, root)
        app = Path(root) / "Payload/Hanzi.app"
        info = read_build_info(app)
        check(info["CFBundleIdentifier"] == BUNDLE, "Unexpected bundle")
        check(info["UIDeviceFamily"] == [1, 2], "Expected an iPhone and iPad app")
        check(info.get("ITSAppUsesNonExemptEncryption") is False, "Check encryption compliance")
        check("CFBundleIcons" in info and (app / "Assets.car").is_file(), "Missing icon")
        check(not list(app.glob("*.debug.dylib")), "Unexpected debug support")
        capture("codesign", "--verify", "--deep", "--strict", app)
        signed = plistlib.loads(capture("codesign", "-d", "--entitlements", "-", "--xml", app))
        check(signed.get("application-identifier") == team + "." + BUNDLE, "Check signing team")
        check(not signed.get("get-task-allow"), "Development profile in release")
        container = "iCloud." + BUNDLE
        check(signed.get("com.apple.developer.ubiquity-container-identifiers") == [container]
              and "CloudDocuments" in signed.get("com.apple.developer.icloud-services", []),
              "Notebook sync needs the iCloud Documents container")
        check(signed.get("beta-reports-active"), "An App Store Connect distribution profile is required")
        check(not plistlib.loads((app / "PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"],
              "Review tracking declaration")
        check(info.get("UIAppFonts") == ["Library/HanziBook.otf"], "Book lettering is unavailable")
        passages = (app / "HanziKit_HanziKit.bundle/Passages.json").read_bytes()
        check(passages == (project / "Core/Passages.json").read_bytes(), "Reading material mismatch")
        sheets = (project / "Docs/Practice/Signs.json").read_bytes()
        check((app / "Signs.json").read_bytes() == sheets, "Gallery metadata mismatch")
        for sign in json.loads(sheets):
            printed = app / (sign["id"] + ".png")
            check(printed.is_file() and printed.stat().st_size > 16000, "Missing practice sheet " + sign["id"])
        source = project / "Library"
        for expected in source.rglob("*"):
            if expected.is_file() and not expected.name.startswith("."):
                packaged = app / "Library" / expected.relative_to(source)
                check(packaged.read_bytes() == expected.read_bytes(), f"Library mismatch in {expected.name}")
        manifest = json.loads((app / "Library/current.json").read_bytes())
        for name, spec in manifest["files"].items():
            part = (app / "Library" / (name + ".json")).read_bytes()
            check(sha256(part).hexdigest() == spec["sha256"] and len(part) == spec["size"], f"Corrupt {name}")
        print(f"Verified {BUNDLE} {info['CFBundleShortVersionString']} ({info['CFBundleVersion']}) "
              f"for TestFlight. Edition {manifest['edition']}, {package.stat().st_size} bytes.")
        print("SHA256", sha256(package.read_bytes()).hexdigest())


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("ipa", type=Path)
    p.add_argument("--team", required=True)
    p.add_argument("--source", type=Path, default=Path(__file__).resolve().parents[1])
    args = p.parse_args()
    verify(args.ipa, args.team, args.source)
