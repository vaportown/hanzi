#!/usr/bin/env bash
# Source this before calling xcodebuild or simctl. Leave the system toolchain selection alone.
if [[ -z "${DEVELOPER_DIR:-}" && -d /Applications/Xcode.app/Contents/Developer ]]; then
  export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer
fi
export NotificationTimeoutSeconds="${NotificationTimeoutSeconds:-900}"
