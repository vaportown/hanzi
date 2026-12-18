"""Run gesture tests only on an isolated GitHub-hosted macOS runner."""

import os
from pathlib import Path
import subprocess
import sys

if (os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted"
        or len(sys.argv) != 2):
    raise SystemExit("XCUITest runs inside the dedicated hosted CI walk. Use a headless ra walk locally.")

# Reuse the walk's already booted, disposable simulator. The test app creates
# a new synthetic notebook, then verifies it across two launches.
subprocess.run([
    "xcodebuild", "-project", "Hanzi.xcodeproj", "-scheme", "Hanzi", "-configuration", "Debug",
    "-derivedDataPath", Path(".build/Walk").resolve(), "-destination", "platform=iOS Simulator,id=" + sys.argv[1],
    "-onlyUsePackageVersionsFromResolvedFile", "-parallel-testing-enabled", "NO",
    "-resultBundlePath", ".build/Controls.xcresult", "-jobs", "4", "-quiet", "test"
], timeout=680, check=True)
