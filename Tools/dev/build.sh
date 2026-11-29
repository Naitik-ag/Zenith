#!/bin/zsh
# Quick build that prints only errors and Zenith warnings.  Usage: Tools/dev/build.sh [Debug|Release]
cd "$(dirname "$0")/../.."
xcodebuild -project Zenith.xcodeproj -scheme Zenith -configuration ${1:-Debug} -derivedDataPath build/dd build 2>&1 \
  | grep -E "error:|warning: .*(Zenith|Packages)" | grep -v appintents | grep -v "exit code 0 but" | sort -u | head -30
echo "build exit: ${pipestatus[1]}"
