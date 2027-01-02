"""Check the hosted build and gesture commands without starting a simulator."""

import os
from pathlib import Path
import runpy
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

import walk


class LaunchReached(Exception):
    """Stop at the boundary before starting a simulator process."""


class WalkTests(unittest.TestCase):
    def setUp(self):
        folder = TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.derived = Path(folder.name).resolve()
        self.products = self.derived / "Build/Products"
        self.products.mkdir(parents=True)

    def test_local_walk_builds_only_the_app(self):
        with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run:
            walk.build(self.derived)
        self.assertEqual(run.call_args.args[0][-1], "build")

    def record_to_launch(self, replies, failure):
        with patch.dict(os.environ, HANZI_LARGE_TEXT="0", HANZI_CHECK_PHOTO="0"), \
                patch.object(walk, "report"), patch("subprocess.run", side_effect=replies) as run, \
                patch("subprocess.Popen", side_effect=LaunchReached) as launch:
            with self.assertRaises(failure):
                walk.record("phone", self.derived / "Hanzi.app", self.derived, fresh_device=True)
        return [(call.args[0][2:], call.kwargs["timeout"]) for call in run.call_args_list], launch

    def test_slow_container_lookup_retries_only_the_read(self):
        installed = subprocess.CompletedProcess([], 0, "")
        timeout = subprocess.TimeoutExpired("get_app_container", 80)
        found = subprocess.CompletedProcess([], 0, str(self.derived) + "\n")
        lookup = ("get_app_container", "phone", "town.vapor.hanzi", "data")
        install = ("install", "phone", self.derived / "Hanzi.app")
        for replies, expected in [([installed, found], [(install, 240), (lookup, 80)]),
                                  ([installed, timeout, found], [(install, 240), (lookup, 80), (lookup, 160)])]:
            with self.subTest(expected=expected):
                commands, launch = self.record_to_launch(replies, LaunchReached)
                self.assertEqual(commands, expected)
                launch.assert_called_once()
                self.assertEqual(launch.call_args.args[0][:5],
                                 ["xcrun", "simctl", "launch", "phone", "town.vapor.hanzi"])

    def test_failed_install_or_lookup_never_launches(self):
        installed = subprocess.CompletedProcess([], 0, "")
        timeout = subprocess.TimeoutExpired("get_app_container", 80)
        failed = subprocess.CalledProcessError(1, "get_app_container")
        cases = [([subprocess.TimeoutExpired("install", 240)], subprocess.TimeoutExpired),
                 ([installed, timeout, subprocess.TimeoutExpired("get_app_container", 160)], subprocess.TimeoutExpired),
                 ([installed, failed], subprocess.CalledProcessError),
                 ([installed, subprocess.CompletedProcess([], 0, "")], SystemExit),
                 ([installed, subprocess.CompletedProcess([], 0, "no path")], SystemExit),
                 ([installed, subprocess.CompletedProcess([], 0, str(self.derived / "missing"))], SystemExit)]
        for replies, failure in cases:
            with self.subTest(replies=replies):
                commands, launch = self.record_to_launch(replies, failure)
                self.assertEqual(len(commands), len(replies))
                launch.assert_not_called()

    def controls(self):
        with patch.dict(os.environ, GITHUB_ACTIONS="true", RUNNER_ENVIRONMENT="github-hosted"), \
                patch.object(sys, "argv", ["Scripts/controls.py", "phone", str(self.derived)]):
            runpy.run_path("Scripts/controls.py", run_name="__main__")

    def test_hosted_gestures_reuse_the_walk_build(self):
        manifest = self.products / "Hanzi.xctestrun"
        manifest.touch()
        with patch("subprocess.run", return_value=subprocess.CompletedProcess([], 0)) as run:
            walk.build(self.derived, controls=True)
            self.controls()
        build, test = (call.args[0] for call in run.call_args_list)
        self.assertEqual(build[-1], "build-for-testing")
        self.assertIn("-onlyUsePackageVersionsFromResolvedFile", build)
        self.assertIn("COMPILER_INDEX_STORE_ENABLE=NO", build)
        self.assertEqual(test[-1], "test-without-building")
        self.assertEqual(test[test.index("-xctestrun") + 1], str(manifest))
        self.assertIn("platform=iOS Simulator,id=phone", test)
        self.assertTrue(run.call_args.kwargs["check"])
        self.assertEqual(run.call_args.kwargs["timeout"], walk.GESTURE_SECONDS)

    def test_missing_or_ambiguous_test_run_stops_before_launch(self):
        with patch("subprocess.run") as run:
            for count in (0, 2):
                for index in range(count):
                    (self.products / f"{index}.xctestrun").touch()
                with self.assertRaisesRegex(SystemExit, "xctestrun"):
                    self.controls()
            run.assert_not_called()

    def test_gesture_timeout_fails_the_walk_and_releases_the_phone(self):
        timeout = subprocess.TimeoutExpired("controls.py", walk.GESTURE_SECONDS + 30)
        with patch.dict(os.environ, HANZI_CI_CONTROLS="1", HANZI_WALK_DEVICE="", HANZI_DERIVED=str(self.derived)), \
                patch.object(walk, "runtime", return_value=("model", "system")), \
                patch.object(walk, "sim", return_value="phone") as sim, \
                patch.object(walk, "build") as build, patch.object(walk, "wait_for_phone"), \
                patch.object(walk, "record"), patch.object(walk, "report"), \
                patch("subprocess.run", side_effect=timeout) as run:
            with self.assertRaises(subprocess.TimeoutExpired):
                walk.main()
        build.assert_called_once_with(self.derived, controls=True)
        self.assertEqual(run.call_args.args[0], [sys.executable, "Scripts/controls.py", "phone", self.derived])
        self.assertEqual(run.call_args.kwargs["timeout"], walk.GESTURE_SECONDS + 30)
        self.assertEqual([invocation.args for invocation in sim.call_args_list[-2:]],
                         [("shutdown", "phone"), ("delete", "phone")])


if __name__ == "__main__":
    unittest.main()
