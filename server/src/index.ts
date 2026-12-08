#!/usr/bin/env node
import { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StdioServerTransport } from "@modelcontextprotocol/sdk/server/stdio.js";
import { loadConfig } from "./config.js";
import { createGame } from "./game.js";
import { registerTools } from "./tools.js";

const server = new McpServer({ name: "openttd-claude", version: "0.1.0" });
registerTools(server, createGame(loadConfig(process.env)));
await server.connect(new StdioServerTransport());
