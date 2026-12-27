# Read at the start of the other scripts: moves to the ios folder and loads the local settings.
cd "$(dirname "$0")/.."
[ -f scripts/local.sh ] && [ -f Config/Local.xcconfig ] || { echo "First copy scripts/local.example.sh to local.sh and Config/Local.example.xcconfig to Local.xcconfig, and fill them in."; exit 1; }
. scripts/local.sh
setting() { sed -n "s/^$1 *= *//p" Config/Local.xcconfig | tr -d '\r'; }
BUNDLE_ID=$(setting DIAFON_BUNDLE_ID); TEAM_ID=$(setting DEVELOPMENT_TEAM); S="ssh -o BatchMode=yes"; SIMULATOR=${SIMULATOR:-Diafon Test}
WIDGET_ID=$(setting DIAFON_WIDGET_BUNDLE_ID | sed "s/\$(DIAFON_BUNDLE_ID)/$BUNDLE_ID/"); WIDGET_ID=${WIDGET_ID:-$BUNDLE_ID.widget}
send_sources() { tar czf - --exclude=build --exclude=screenshots --exclude=scripts/local.sh . | $S $MAC 'mkdir -p ~/diafon-ios && cd ~/diafon-ios && find . -mindepth 1 -maxdepth 1 ! -name build -exec rm -rf {} + ; tar xzf - 2>/dev/null'; }
