#!/bin/sh
# Builds, signs and publishes to PUBLISH_URL.  sh scripts/publish.sh [prebuilt]   (prebuilt: do not build again)
set -e
. "$(dirname "$0")/common.sh"
[ "$1" = prebuilt ] || sh scripts/mac.sh release | tee /dev/stderr | grep -q "BUILD SUCCEEDED"
# The signing key reaches the Mac only through ssh and is deleted there when done.
signing_files | $S $MAC 'umask 077; rm -rf ~/.diafon-signing; mkdir ~/.diafon-signing; tar xf - -C ~/.diafon-signing'
$S $MAC "T=$TEAM_ID B=$BUNDLE_ID W=$WIDGET_ID sh -s" < scripts/sign-on-mac.sh
G=$(mktemp -d); trap 'rm -rf "$G"' EXIT
scp -q $MAC:.diafon-signing/Diafon.ipa "$G/"; $S $MAC 'rm -rf ~/.diafon-signing'
cp publish/icon.png publish/icon-small.png "$G/"
for f in index.html manifest.plist; do sed "s|__PUBLISH_URL__|$PUBLISH_URL|g; s|__BUNDLE_ID__|$BUNDLE_ID|g" publish/$f > "$G/$f"; done
upload_files "$G"
for f in "" manifest.plist Diafon.ipa icon.png icon-small.png; do curl -s -o /dev/null -w "%{http_code} %{content_type} %{size_download}  $f\n" "$PUBLISH_URL/$f"; done
