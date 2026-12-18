"""Run gesture tests only on an isolated GitHub-hosted macOS runner."""

import os
from pathlib import Path
import subprocess
from walk import sim, runtime

if os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted":
    raise SystemExit("XCUITest belongs on a dedicated hosted CI runner. Use the headless ra walk locally.")

model, system = runtime()
device = sim("create", "Hanzi CI controls", model, system)
try:
    sim("bootstatus", device, "-b", timeout=540)
    subprocess.run([
        "xcodebuild", "-project", "Hanzi.xcodeproj", "-scheme", "Hanzi", "-configuration", "Debug",
        "-derivedDataPath", Path(".build/Walk").resolve(), "-destination", "platform=iOS Simulator,id=" + device,
        "-onlyUsePackageVersionsFromResolvedFile", "-parallel-testing-enabled", "NO",
        "-resultBundlePath", ".build/Controls.xcresult", "-jobs", "4", "-quiet", "test"
    ], timeout=680, check=True)
finally:
    try:
        sim("shutdown", device, timeout=90)
    finally:
        sim("delete", device, timeout=90)
