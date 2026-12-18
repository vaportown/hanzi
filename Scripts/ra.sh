#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
source Scripts/env.sh
# The 0.4.1 runner ships its CLI as standalone JS. Validate before unpacking.
cache=.build/ra-0.4.1
mkdir -p "$cache"
archive="$cache/ra.tgz"
if [[ ! -f "$archive" ]]; then
  if ! curl -fsSL --retry 2 --max-time 45 https://github.com/vaportown/vlint/releases/download/v0.4.1/hraness-ra-0.4.1.tgz -o "$archive.part"; then
    gh release download v0.4.1 --repo vaportown/vlint --pattern hraness-ra-0.4.1.tgz --output "$archive.part" --clobber
  fi
  mv "$archive.part" "$archive"
fi
echo "5d23bdf118cf096ee50385b57cb604e733c153d55ff36320db9d0b3cd864e3f7  $archive" | shasum -a 256 -c - >/dev/null
tar -xzf "$archive" -C "$cache" package/dist package/package.json
exec node "$cache/package/dist/cli.js" "$@"
