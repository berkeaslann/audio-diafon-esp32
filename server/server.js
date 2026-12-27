// Standalone intercom server. To plug into an existing Express app, diafon.js alone is enough (rehber/2-sunucu.md).
const path = require("path"), express = require("express");
const env = process.env, port = +env.PORT || 3000;
const app = express();
app.use(express.json());
app.get("/", (req, res) => res.redirect("/diafon/"));
require("./diafon")(app, {
  dataDir: env.DIAFON_DATA || path.join(__dirname, "data"),
  pageUrl: env.DIAFON_URL || `http://localhost:${port}/diafon/`,   // opened when a notification is tapped
  haUrl: env.HA_URL, haToken: env.HA_TOKEN,                         // empty: Home Assistant is not used
  winUrl: env.WIN_URL,                                              // empty: no PC notifications
});
app.listen(port, () => console.log(`Diafon server: http://localhost:${port}/diafon/`));
