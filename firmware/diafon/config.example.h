// Copy this file to config.h and fill it in. config.h is not in git.
// "npm run setup" (in the server folder) creates config.h with DIAFON_KEY and OTA_PASS already generated.
#pragma once
#define WIFI_SSID "your-wifi"                    // 2.4 GHz only
#define WIFI_PASS "your-wifi-password"
#define OTA_PASS "long-random-password"          // password for wireless uploads
#define DIAFON_KEY "long-random-key"             // same as server/data/key
#define SERVER_URL "http://192.168.1.10:3000/api/diafon/esp"   // the server's direct address, not the https reverse proxy
#define FLAT "212"                               // your flat code as seen on the line
#define PANEL "1=1"                              // code of the street door panel
