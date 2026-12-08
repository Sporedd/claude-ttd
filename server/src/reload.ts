import { connectAdmin } from "./admin/client.js";
import { loadConfig } from "./config.js";

const SAVE_NAME = "claude-reload";

const config = loadConfig(process.env);
const admin = await connectAdmin({
  host: config.host,
  port: config.port,
  password: config.password,
  clientName: "openttd-claude reload",
  clientVersion: "0.1.0",
});
const run = async (command: string): Promise<void> => {
  const lines = await admin.rcon(command);
  console.log(`> ${command}${lines.length > 0 ? `\n${lines.join("\n")}` : ""}`);
};
await run("rescan_game");
await run("rescan_ai");
await run(`save ${SAVE_NAME}`);
await run(`load ${SAVE_NAME}.sav`);
admin.close();
