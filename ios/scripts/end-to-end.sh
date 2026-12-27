#!/bin/sh
# Uses the app in the simulator. sh scripts/end-to-end.sh [clean] [test1Setup ...]   (first: sh scripts/test-server.sh start)
. "$(dirname "$0")/common.sh"
A=$($S $SERVER 'sudo journalctl -u diafon-test -o cat --no-pager | grep "^KEY" | tail -1' | cut -d' ' -f2)
[ ${#A} = 48 ] || { echo "test server is not running"; exit 1; }
if [ "$1" = clean ]; then shift; $S $MAC "xcrun simctl bootstatus '$SIMULATOR' -b >/dev/null; xcrun simctl uninstall '$SIMULATOR' $BUNDLE_ID"; fi   # cannot uninstall from a simulator that is shut down
T=""; for t in "$@"; do T="$T -only-testing:DiafonUITests/EndToEnd/$t"; done
send_sources
$S $MAC "cd ~/diafon-ios; rm -rf ~/diafon-result.xcresult ~/diafon-attachments; TEST_RUNNER_DIAFON_KEY=$A xcodebuild test -project Diafon.xcodeproj -scheme Diafon -destination 'platform=iOS Simulator,name=$SIMULATOR' -derivedDataPath build -resultBundlePath ~/diafon-result.xcresult $T 2>&1 | grep -E 'error:|Test Case.*(passed|failed)|BUILD FAILED|TEST ' | sort -u | cut -c1-400 | head -30; xcrun xcresulttool export attachments --path ~/diafon-result.xcresult --output-path ~/diafon-attachments >/dev/null 2>&1; cd ~/diafon-attachments 2>/dev/null && /usr/bin/python3 -c \"
import json,os
for t in json.load(open('manifest.json')):
    for a in t['attachments']:
        n=a['suggestedHumanReadableName'].split('_')[0]; e=os.path.splitext(a['exportedFileName'])[1]
        if n and e in ('.png','.jpeg','.jpg','.heic'): os.rename(a['exportedFileName'], n+e)
\"; ls | tr '\n' ' '"
