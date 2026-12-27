#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh
git diff --check
git diff --cached --check
python3 Tools/pack.py --check
python3 Scripts/preflight.py
python3 Scripts/test_ios_sdk.py
python3 Scripts/test_walk.py
python3 Scripts/check_drafts.py
for script in Scripts/*.sh; do bash -n "$script"; done
if command -v actionlint >/dev/null 2>&1; then
    actionlint .github/workflows/ci.yml
fi
