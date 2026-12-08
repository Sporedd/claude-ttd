import { createServer, type IncomingMessage, type ServerResponse } from "node:http";
import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { StreamableHTTPServerTransport } from "@modelcontextprotocol/sdk/server/streamableHttp.js";
import { bearerToken, type Teams } from "./teams.js";

const MCP_PATH = "/mcp";
const MAX_BODY_BYTES = 1_000_000;

const refuse = (res: ServerResponse, status: number, message: string): void => {
  res.writeHead(status, { "content-type": "application/json" });
  res.end(JSON.stringify({ jsonrpc: "2.0", error: { code: -32000, message }, id: null }));
};

const readBody = async (req: IncomingMessage): Promise<unknown> => {
  const chunks: Buffer[] = [];
  let size = 0;
  for await (const chunk of req) {
    const piece = Buffer.from(chunk as Uint8Array);
    size += piece.length;
    if (size > MAX_BODY_BYTES) throw new Error("Request body too large");
    chunks.push(piece);
  }
  return JSON.parse(Buffer.concat(chunks).toString("utf8"));
};

export const serveHttp = (host: string, port: number, teams: Teams, serverFor: (team: string) => McpServer): void => {
  const handle = async (req: IncomingMessage, res: ServerResponse): Promise<void> => {
    if (new URL(req.url ?? "/", "http://localhost").pathname !== MCP_PATH) return refuse(res, 404, "Not found");
    if (req.method !== "POST") return refuse(res, 405, "Method not allowed");
    const team = teams.get(bearerToken(req.headers.authorization) ?? "");
    if (team === undefined) return refuse(res, 401, "Unknown or missing bearer token");
    const server = serverFor(team);
    const transport = new StreamableHTTPServerTransport({ sessionIdGenerator: undefined });
    res.on("close", () => {
      void transport.close();
      void server.close();
    });
    await server.connect(transport);
    await transport.handleRequest(req, res, await readBody(req));
  };

  createServer((req, res) => {
    handle(req, res).catch((error: unknown) => {
      if (!res.headersSent) refuse(res, 500, error instanceof Error ? error.message : "Internal error");
    });
  }).listen(port, host, () => {
    console.error(`MCP server for ${teams.size} teams on http://${host}:${port}${MCP_PATH}`);
  });
};
