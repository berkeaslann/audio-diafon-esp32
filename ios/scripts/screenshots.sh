#!/bin/zsh
# Runs on the Mac: saves screenshots of the given scenes to ~/diafon-screenshots. [SIMULATOR=name] zsh screenshots.sh <light|dark> scene...
K=$(sed -n 's/^DIAFON_BUNDLE_ID *= *//p' ~/diafon-ios/Config/Local.xcconfig)
S=$(xcrun simctl list devices available -j | /usr/bin/python3 -c "import json,sys; d=json.load(sys.stdin)['devices']; print([x['udid'] for l in d.values() for x in l if x['name']=='${SIMULATOR:-Diafon Test}'][0])")
G=$1; shift; mkdir -p ~/diafon-screenshots
xcrun simctl ui $S appearance $G
for s in $@; do
  SIMCTL_CHILD_DIAFON_SCENE=$s xcrun simctl launch --terminate-running-process $S $K >/dev/null
  sleep 2.2; xcrun simctl io $S screenshot --type=jpeg ~/diafon-screenshots/$s-$G.jpg >/dev/null 2>&1
done
