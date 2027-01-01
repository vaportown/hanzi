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
GROUP = "group." + BUNDLE + ".study"
GROUPS = "com.apple.security.application-groups"
EXTENSIONS = {
    "HanziQuiz.appex": (BUNDLE + ".quiz", "com.apple.usernotifications.content-extension"),
    "HanziWidget.appex": (BUNDLE + ".widget", "com.apple.widgetkit-extension"),
}


def check(condition, message):
    if not condition:
        raise ValueError(message)


def capture(*cmd):
    return subprocess.run(cmd, check=True, stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=75).stdout


def check_identity(bundle, team, signed, profile):
    scope = team + "." + bundle
    permitted = profile["Entitlements"]
    check(profile.get("TeamIdentifier") == [team], "Unexpected provisioning team")
    check(not profile.get("ProvisionedDevices") and not profile.get("ProvisionsAllDevices"),
          "TestFlight requires an App Store distribution profile")
    for entitlements in [signed, permitted]:
        check(entitlements.get("application-identifier") == scope, "Unexpected application identifier")
        check(entitlements.get("com.apple.developer.team-identifier") == team, "Unexpected team")
        check(not entitlements.get("get-task-allow"), "Development profile in release")
        check(entitlements.get("beta-reports-active"), "An App Store Connect distribution profile is required")
        check(entitlements.get(GROUPS) == [GROUP], "Check the shared practice group")
    if bundle != BUNDLE:
        for entitlements in [signed, permitted]:
            check(not any(value for key, value in entitlements.items()
                          if key.startswith(("com.apple.developer.icloud", "com.apple.developer.ubiquity"))),
                  "An extension must not have notebook access")


def check_target(target, bundle, team, project):
    capture("codesign", "--verify", "--deep", "--strict", target)
    signed = plistlib.loads(capture("codesign", "-d", "--entitlements", "-", "--xml", target))
    profile = plistlib.loads(capture("security", "cms", "-D", "-i", target / "embedded.mobileprovision"))
    check_identity(bundle, team, signed, profile)
    check(plistlib.loads((target / "PrivacyInfo.xcprivacy").read_bytes())["NSPrivacyTracking"] is False,
          "Review tracking declaration")
    check(not list(target.glob("*.debug.dylib")), "Unexpected debug support")
    for file in ["Prompts.tsv", "Recall.tsv"]:
        prompts = target / "HanziKit_AmbientKit.bundle" / file
        check(prompts.read_bytes() == (project / "Ambient" / file).read_bytes(), "Practice material mismatch")
    return signed


def verify(package, team, project):
    with tempfile.TemporaryDirectory(prefix="verify-hanzi-") as root:
        capture("ditto", "-x", "-k", package, root)
        app = Path(root) / "Payload/Hanzi.app"
        info = read_build_info(app)
        check(info["CFBundleIdentifier"] == BUNDLE, "Unexpected bundle")
        check(info["UIDeviceFamily"] == [1, 2], "Expected an iPhone and iPad app")
        check(info.get("ITSAppUsesNonExemptEncryption") is False, "Check encryption compliance")
        check("CFBundleIcons" in info and (app / "Assets.car").is_file(), "Missing icon")
        signed = check_target(app, BUNDLE, team, project)
        plugins = app / "PlugIns"
        check({p.name for p in plugins.glob("*.appex")} == set(EXTENSIONS), "Unexpected extension list")
        for name, (identifier, point) in EXTENSIONS.items():
            plugin = plugins / name
            child = read_build_info(plugin)
            check(child["CFBundleIdentifier"] == identifier and child["NSExtension"]["NSExtensionPointIdentifier"] == point,
                  "Check the extension identity and entry point")
            for key in ["CFBundleVersion", "CFBundleShortVersionString", "MinimumOSVersion", "UIDeviceFamily"]:
                check(child[key] == info[key], f"{key} differs for {name}")
            check_target(plugin, identifier, team, project)
            check(not (plugin / "HanziKit_HanziKit.bundle").exists() and not (plugin / "Library").exists(),
                  "An extension contains the full course")
        materials = app / "HanziKit_HanziKit.bundle/Taiwan"
        for expected in (project / "Core/Taiwan").iterdir():
            if expected.is_file() and not expected.name.startswith("."):
                check((materials / expected.name).read_bytes() == expected.read_bytes(),
                      f"Course mismatch in {expected.name}")
        container = "iCloud." + BUNDLE
        check(signed.get("com.apple.developer.ubiquity-container-identifiers") == [container]
              and "CloudDocuments" in signed.get("com.apple.developer.icloud-services", []),
              "Notebook sync needs the iCloud Documents container")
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
