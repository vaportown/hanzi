"""Build a single committed snapshot, verify its IPA locally, optionally upload to TestFlight."""

import argparse
import os
from pathlib import Path
import plistlib
import re
import subprocess
import sys

from ios_sdk import check_toolchain, read_build_info
from verify import verify, BUNDLE, EXTENSIONS

ROOT = Path(__file__).resolve().parents[1]


def run(*args, cwd=ROOT, timeout=90):
    subprocess.run(args, check=True, cwd=cwd, timeout=timeout)


def git(*args):
    return subprocess.check_output(["git", *args], cwd=ROOT, text=True, timeout=60).strip()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--team", required=True)
    parser.add_argument("--output", required=True, type=Path, help="A new private directory outside the checkout")
    parser.add_argument("--upload", action="store_true", help="Send the verified archive to App Store Connect")
    args = parser.parse_args()
    os.umask(0o077)
    os.environ.setdefault("NotificationTimeoutSeconds", "1500")
    xcode = Path("/Applications/Xcode.app/Contents/Developer")
    if xcode.exists():
        os.environ.setdefault("DEVELOPER_DIR", str(xcode))
    output = args.output.resolve()
    if ROOT == output or ROOT in output.parents or not re.fullmatch("[A-Z0-9]{10}", args.team):
        sys.exit("Use a valid Apple development team and an output directory outside the project.")
    if git("status", "--porcelain"):
        sys.exit("Commit the complete release before archiving.")
    check_toolchain()
    commit = git("rev-parse", "HEAD")
    run("bash", "Scripts/preflight.sh")
    output.mkdir(mode=0o700, parents=True)
    (output / "commit").write_text(commit + "\n")
    print(f"Archiving {commit}", flush=True)
    source = output / "source"
    source.mkdir()
    # An editor or another job can change the checkout during a long build.
    # Include the project, assets and source list from the same immutable tree.
    tar = output / "snapshot.tar"
    run("git", "archive", "--output", tar, commit)
    run("tar", "-xf", tar, "-C", source)
    run(sys.executable, "Scripts/preflight.py", cwd=source)
    run(sys.executable, "Tools/pack.py", "--check", cwd=source)
    archive = output / "Hanzi.xcarchive"
    run("xcodebuild", "-project", "Hanzi.xcodeproj", "-scheme", "Hanzi", "-configuration", "Release",
        "-destination", "generic/platform=iOS", "-onlyUsePackageVersionsFromResolvedFile",
        "-archivePath", archive, "-derivedDataPath", output / "DerivedData", "-jobs", "4", "-quiet",
        "DEVELOPMENT_TEAM=" + args.team, "CODE_SIGNING_ALLOWED=NO", "ARCHS=arm64", "archive",
        cwd=source, timeout=1400)
    app = archive / "Products/Applications/Hanzi.app"
    if read_build_info(app).get("CFBundleIdentifier") != BUNDLE:
        sys.exit("Check the archive bundle identifier.")
    # Sign from the inside out. Xcode replaces every ad hoc signature and
    # embeds each target's App Store provisioning profile during export.
    for target, (bundle, _) in EXTENSIONS.items():
        plugin = app / "PlugIns" / target
        if read_build_info(plugin).get("CFBundleIdentifier") != bundle:
            sys.exit("Check the archive extension identity.")
        run("codesign", "--force", "--sign", "-", "--entitlements", source / "Shared/Everyday.entitlements", plugin)
        run("codesign", "--verify", "--strict", plugin)
    run("codesign", "--force", "--sign", "-", "--entitlements", source / "App/Hanzi.entitlements", app)
    run("codesign", "--verify", "--deep", "--strict", app)

    def export(destination):
        options = output / (destination + ".plist")
        options.write_bytes(plistlib.dumps(dict(method="app-store-connect", teamID=args.team,
            signingStyle="automatic", destination=destination, manageAppVersionAndBuildNumber=False)))
        run("xcodebuild", "-exportArchive", "-archivePath", archive, "-exportOptionsPlist", options,
            "-exportPath", output / destination, "-allowProvisioningUpdates", cwd=source, timeout=900)

    export("export")
    verify(output / "export/Hanzi.ipa", args.team, source)
    if args.upload:
        export("upload")


if __name__ == "__main__":
    main()
