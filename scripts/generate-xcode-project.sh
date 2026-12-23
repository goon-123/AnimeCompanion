#!/usr/bin/env bash
# Generates AnimeCompanion.xcodeproj with a pinned XcodeGen. Homebrew compiles
# it from source on Intel runners, which took five to nine minutes per job.
set -euo pipefail
cd "$(dirname "$0")/.."
version=2.49.1
sha=85a9fc411a8d0c1679093b9cd56f6cc4d6b360758eb8a0819cc730e10730f63b
tools="$PWD/build/tools/xcodegen-$version"
if [[ ! -x "$tools/xcodegen/bin/xcodegen" ]]; then
  mkdir -p "$tools"
  curl --proto '=https' --tlsv1.2 -fsSL --retry 4 --retry-all-errors --max-time 120 \
    "https://github.com/yonaskolb/XcodeGen/releases/download/$version/xcodegen.zip" -o "$tools/xcodegen.zip"
  echo "$sha  $tools/xcodegen.zip" | shasum -a 256 -c -
  unzip -qo "$tools/xcodegen.zip" -d "$tools"
fi
"$tools/xcodegen/bin/xcodegen" generate
