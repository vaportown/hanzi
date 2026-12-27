"""Verify the selected tools and the device SDK recorded by Xcode."""

import argparse
from pathlib import Path
import plistlib
import re
import subprocess

MINIMUM = 27
VERSION = r"([0-9]{2})(?:\.[0-9]+){1,2}"


def require_version(field, value, pattern):
    match = re.fullmatch(pattern, value) if isinstance(value, str) else None
    if not match or int(match[1]) < MINIMUM:
        raise ValueError(f"{field} is {value!r}. Select Xcode {MINIMUM}+ with the iOS {MINIMUM}+ SDK.")


def check_toolchain():
    xcode = subprocess.check_output(["xcodebuild", "-version"], text=True, timeout=60).partition("\n")[0]
    sdk = subprocess.check_output(["xcrun", "--sdk", "iphoneos", "--show-sdk-version"],
                                  text=True, timeout=60).strip()
    require_version("Xcode", xcode, "Xcode " + VERSION)
    require_version("iOS SDK", sdk, VERSION)
    print(f"{xcode}, iOS SDK {sdk}")


def read_build_info(app):
    info = plistlib.loads((app / "Info.plist").read_bytes())
    # Xcode 27.3 writes 2730. DTSDKName distinguishes device and simulator builds.
    require_version("DTXcode", info.get("DTXcode"), r"([0-9]{2})[0-9]{2}")
    require_version("DTSDKName", info.get("DTSDKName"), "iphoneos" + VERSION)
    return info


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", nargs="?", type=Path, help="Check this device build instead of the selected tools.")
    args = parser.parse_args()
    if args.app:
        build = read_build_info(args.app)
        print(f"{args.app.name} uses {build['DTSDKName']} and supports iOS {build['MinimumOSVersion']} and later.")
    else:
        check_toolchain()
