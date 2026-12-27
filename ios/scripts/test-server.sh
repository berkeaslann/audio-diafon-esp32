#!/bin/sh
# Starts a test server with a fake intercom on Linux (with Apple's sandbox) and connects it to the simulator on the Mac. sh scripts/test-server.sh start|stop
. "$(dirname "$0")/common.sh"
if [ "$1" = stop ]; then $S $SERVER 'sudo systemctl stop diafon-test 2>/dev/null; sudo rm -rf /tmp/diafon-test /tmp/diafon-??????; echo stopped'; exit; fi
$S $SERVER 'sudo systemctl stop diafon-test 2>/dev/null; sudo rm -rf /tmp/diafon-test; mkdir /tmp/diafon-test'
tar czf - -C ../server --exclude=node_modules --exclude=data . | $S $SERVER 'tar xzf - -C /tmp/diafon-test'
$S $SERVER "sudo systemd-run -q --unit=diafon-test --collect --working-directory=/tmp/diafon-test -E NODE_PATH=$NODE_MODULES -E APNS_P8=$APNS_P8 -E 'APNS={\"keyId\":\"$APNS_KEY_ID\",\"teamId\":\"$TEAM_ID\",\"bundleId\":\"$BUNDLE_ID\"}' /usr/bin/env node test/server.test.js --interactive; sleep 3; sudo journalctl -u diafon-test --since '-6s' -o cat --no-pager | grep -E 'ready|Error'"
for p in 3111 3114; do
  curl -s -m 2 -o /dev/null http://127.0.0.1:$p/ || $S -f -N -L $p:127.0.0.1:$p $SERVER
  $S $MAC "curl -s -m 3 -o /dev/null http://127.0.0.1:$p/" || $S -f -N -R $p:127.0.0.1:$p $MAC
done
$S $MAC 'curl -s -m 5 -o /dev/null -w "Mac -> test server: %{http_code}\n" http://127.0.0.1:3111/api/diafon/me'
