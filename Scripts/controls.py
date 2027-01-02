"""Run gesture tests only on an isolated GitHub-hosted macOS runner."""

import os
from pathlib import Path
import subprocess
import sys

if (os.environ.get("GITHUB_ACTIONS") != "true" or os.environ.get("RUNNER_ENVIRONMENT") != "github-hosted"
        or len(sys.argv) != 3):
    raise SystemExit("XCUITest runs inside the dedicated hosted CI walk. Use a headless ra walk locally.")

from walk import GESTURE_SECONDS

# Keep package resolution and compilation outside the gesture timeout.
products = Path(sys.argv[2]) / "Build/Products"
manifests = list(products.glob("*.xctestrun"))
if len(manifests) != 1:
    raise SystemExit(f"Expected one .xctestrun in {products}, found {len(manifests)}.")
subprocess.run([
    "xcodebuild", "-xctestrun", str(manifests[0]),
    "-destination", "platform=iOS Simulator,id=" + sys.argv[1], "-parallel-testing-enabled", "NO",
    "-resultBundlePath", ".build/Controls.xcresult", "test-without-building"
], timeout=GESTURE_SECONDS, check=True)
