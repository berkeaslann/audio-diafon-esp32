#!/bin/sh
# Copies the sources to the Mac and builds them. Usage: sh scripts/mac.sh debug|release
set -e
. "$(dirname "$0")/common.sh"
send_sources
if [ "$1" = release ]; then A='-configuration Release -sdk iphoneos -destination generic/platform=iOS CODE_SIGNING_ALLOWED=NO'
else A='-configuration Debug -sdk iphonesimulator ARCHS=arm64'; fi
$S $MAC "cd ~/diafon-ios && xcodebuild -project Diafon.xcodeproj -scheme Diafon $A -derivedDataPath build build 2>&1 | grep -E 'error|warning: |BUILD' | sort -u | head -40"
