import { loadConfig } from "./config.js";
import { createGame } from "./game.js";

const USAGE = `Usage: bin/match <command>
  status          standings and the year the match ends
  end-year <year> end the match on 1 January of <year>; 0 removes the end and reopens a finished match
  pause           pause the game
  unpause         unpause the game`;

const game = createGame(loadConfig(process.env));
const [command, value] = process.argv.slice(2);

const run = async (): Promise<unknown> => {
  if (command === "status") return game.request("match_status");
  if (command === "end-year" && value !== undefined && /^\d+$/.test(value)) return game.request("set_end_year", { year: Number(value) });
  if (command === "pause" || command === "unpause") return game.rcon(command);
  console.error(USAGE);
  process.exit(2);
};

console.log(JSON.stringify(await run(), null, 2));
process.exit(0);
