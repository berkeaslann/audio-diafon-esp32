# Copy to local.sh and fill in. local.sh is not in git.
# A Mac with Xcode. If you work on the Mac itself you do not need these scripts, open the project in Xcode.
MAC=me@192.168.1.20

# --- only for the simulator tests (test-server.sh, end-to-end.sh) ---
# A Linux machine with systemd and Node 20+. NODE_MODULES: the node_modules folder that has express and axios.
SERVER=me@192.168.1.10
NODE_MODULES=/opt/diafon/server/node_modules
APNS_P8=/opt/diafon/server/data/apns.p8
APNS_KEY_ID=KEYID12345
# Name of the iOS simulator on the Mac.
SIMULATOR="Diafon Test"

# --- only for publishing (publish.sh) ---
# The https address the app is installed from, without a trailing /.
PUBLISH_URL=https://ios.example.com/diafon
# Writes distribution.key, distribution.cer, app.mobileprovision and widget.mobileprovision as a tar stream.
signing_files() { tar cf - -C "$HOME/ios-signing" distribution.key distribution.cer app.mobileprovision widget.mobileprovision; }
# $1: folder with the files to publish.
upload_files() { scp -q "$1"/* me@192.168.1.10:/var/www/ios/diafon/; }
