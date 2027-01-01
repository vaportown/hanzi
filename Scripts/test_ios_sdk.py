"""Keep Hanzi's upload SDK separate from the oldest iOS it supports."""

from pathlib import Path
import plistlib
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

from ios_sdk import check_toolchain, read_build_info
from verify import EXTENSIONS, GROUP, GROUPS, check_identity


class ReleaseSDKTests(unittest.TestCase):
    def test_extension_profiles(self):
        for bundle, _ in EXTENSIONS.values():
            signed = {
                "application-identifier": "EXAMPLE123." + bundle,
                "com.apple.developer.team-identifier": "EXAMPLE123",
                "beta-reports-active": True,
                GROUPS: [GROUP],
            }
            profile = {"TeamIdentifier": ["EXAMPLE123"], "Entitlements": signed.copy()}
            check_identity(bundle, "EXAMPLE123", signed, profile)
            for change in [{GROUPS: []}, {"application-identifier": "EXAMPLE123.other"},
                           {"get-task-allow": True}, {"beta-reports-active": False},
                           {"com.apple.developer.icloud-services": ["CloudDocuments"]}]:
                with self.subTest(change=change), self.assertRaises(ValueError):
                    check_identity(bundle, "EXAMPLE123", {**signed, **change}, profile)
                different = {**profile, "Entitlements": {**signed, **change}}
                with self.subTest(change=change), self.assertRaises(ValueError):
                    check_identity(bundle, "EXAMPLE123", signed, different)

    def test_selected_tools(self):
        for xcode, sdk in [("26.6", "27.0"), ("27.0", "26.5"), ("27.0", "")]:
            output = [f"Xcode {xcode}\nBuild version 27A266a\n", sdk]
            with self.subTest(xcode=xcode, sdk=sdk), patch("subprocess.check_output", side_effect=output):
                with self.assertRaises(ValueError):
                    check_toolchain()

    def test_device_build(self):
        with TemporaryDirectory() as app:
            info = Path(app) / "Info.plist"
            for xcode, sdk in [("2700", "iphoneos27.0"), ("2730", "iphoneos27.3"), ("2800", "iphoneos28.0")]:
                product = dict(DTXcode=xcode, DTSDKName=sdk, MinimumOSVersion="17.0")
                info.write_bytes(plistlib.dumps(product))
                self.assertEqual(read_build_info(Path(app)), product)

    def test_invalid_builds(self):
        invalid = [
            {"DTXcode": "2650"}, {"DTXcode": "27"}, {"DTXcode": 2700},
            {"DTSDKName": "iphoneos26.5"}, {"DTSDKName": "iphonesimulator27.0"},
            {"DTSDKName": "iphoneos27.0beta"}, {"DTSDKName": ""},
        ]
        with TemporaryDirectory() as app:
            for change in invalid:
                product = dict(DTXcode="2700", DTSDKName="iphoneos27.0", MinimumOSVersion="17.0")
                product.update(change)
                (Path(app) / "Info.plist").write_bytes(plistlib.dumps(product))
                with self.subTest(change=change), self.assertRaisesRegex(ValueError, next(iter(change))):
                    read_build_info(Path(app))


if __name__ == "__main__":
    unittest.main()
