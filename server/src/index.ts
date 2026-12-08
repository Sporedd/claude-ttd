#!/usr/bin/env node
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { createCompanies } from "./companies.js";
import { loadConfig } from "./config.js";
import { createGame } from "./game.js";
import { serveHttp } from "./http.js";
import { loadTeams } from "./teams.js";
import { registerBuildTools } from "./buildTools.js";
import { registerLeaderboard, registerTools } from "./tools.js";

const config = loadConfig(process.env);
const game = createGame(config);
const companies = createCompanies(game, config.companiesFile);

const serverFor = (team: string): McpServer => {
  const server = new McpServer({ name: "openttd-claude", version: "0.2.0" });
  const player = { team, game, companies };
  registerTools(server, player);
  registerLeaderboard(server, player);
  registerBuildTools(server, player);
  return server;
};

if (config.transport === "http") {
  serveHttp(config.mcpHost, config.mcpPort, loadTeams(config.teamsFile), serverFor);
} else {
  await serverFor(config.teamName).connect(new StdioServerTransport());
}
