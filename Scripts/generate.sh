#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh
xcodegen generate
cache=Hanzi.xcodeproj/project.xcworkspace/xcshareddata/swiftpm
mkdir -p "$cache"
cp Package.resolved "$cache/"
