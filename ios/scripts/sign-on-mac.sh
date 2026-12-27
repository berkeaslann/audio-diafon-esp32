# Runs on the Mac (sent by publish.sh; T: team, B: bundle id, W: widget bundle id). Signs the built app with a temporary keychain and produces ~/.diafon-signing/Diafon.ipa.
# The app uses the profile with push notifications, the lock screen card its own profile.
set -eu
D=~/.diafon-signing; K=$D/temp.keychain-db; P=$(uuidgen)
L=$(security list-keychains -d user | sed 's/^ *"//; s/"$//')     # codesign only looks at keychains in the search list: add ours for now, restore the old list on exit
trap 'security list-keychains -d user -s $L; security delete-keychain "$K" 2>/dev/null; rm -f $D/distribution.key' EXIT
cd $D; rm -rf Payload Diafon.ipa; mkdir Payload
cp -R ~/diafon-ios/build/Build/Products/Release-iphoneos/Diafon.app Payload/
A=Payload/Diafon.app; X=$A/PlugIns/DiafonWidget.appex
cp app.mobileprovision $A/embedded.mobileprovision; cp widget.mobileprovision $X/embedded.mobileprovision
entitlements() { # file, bundle id, extra
  cat > $1 <<P
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>application-identifier</key><string>$T.$2</string><key>com.apple.developer.team-identifier</key><string>$T</string><key>get-task-allow</key><false/><key>keychain-access-groups</key><array><string>$T.$2</string></array>$3</dict></plist>
P
}
entitlements app.plist $B '<key>aps-environment</key><string>production</string><key>com.apple.developer.usernotifications.time-sensitive</key><true/>'
entitlements widget.plist $W ''
security create-keychain -p "$P" "$K"; security set-keychain-settings "$K"; security unlock-keychain -p "$P" "$K"
security import distribution.key -k "$K" -T /usr/bin/codesign >/dev/null; rm -f distribution.key
security import distribution.cer -k "$K" -T /usr/bin/codesign >/dev/null
security import /Applications/Xcode.app/Contents/SharedFrameworks/DVTFoundation.framework/Versions/A/Resources/AppleWWDRCA-2030.cer -k "$K" >/dev/null
security set-key-partition-list -S apple-tool:,apple: -s -k "$P" "$K" >/dev/null
security list-keychains -d user -s $L "$K"
I=$(openssl x509 -inform der -in distribution.cer -noout -fingerprint -sha1 | cut -d= -f2 | tr -d :)
codesign -f -s $I --keychain "$K" --timestamp=none --generate-entitlement-der --entitlements widget.plist $X 2>&1
codesign -f -s $I --keychain "$K" --timestamp=none --generate-entitlement-der --entitlements app.plist $A 2>&1
codesign --verify --deep --strict -v $A 2>&1
for x in $A $X; do codesign -dvv $x 2>&1 | grep -E "^(Identifier|Authority|TeamIdentifier)"; codesign -d --entitlements - --xml $x 2>/dev/null | plutil -convert json -o - - ; echo; done
zip -qry Diafon.ipa Payload; ls -l Diafon.ipa
