import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { z } from "zod";

const projectFile = (path: string): string => resolve(import.meta.dirname, "../..", path);

const envSchema = z.object({
  OPENTTD_ADMIN_HOST: z.string().default("127.0.0.1"),
  OPENTTD_ADMIN_PORT: z.coerce.number().int().positive().default(4004),
  OPENTTD_SECRETS_FILE: z.string().default(projectFile("openttd/secrets.cfg")),
  OPENTTD_REQUEST_TIMEOUT_MS: z.coerce.number().int().positive().default(300000),
  OPENTTD_TEAM_NAME: z.string().min(1).max(30).default("claude bot"),
  MCP_TRANSPORT: z.enum(["stdio", "http"]).default("stdio"),
  MCP_HOST: z.string().default("127.0.0.1"),
  MCP_PORT: z.coerce.number().int().positive().default(4010),
  TEAMS_FILE: z.string().default(projectFile("competition/teams.json")),
  COMPANIES_FILE: z.string().default(projectFile("competition/companies.json")),
});

export interface Config {
  host: string;
  port: number;
  password: string;
  requestTimeoutMs: number;
  teamName: string;
  transport: "stdio" | "http";
  mcpHost: string;
  mcpPort: number;
  teamsFile: string;
  companiesFile: string;
}

const readAdminPassword = (secretsFile: string): string => {
  const password = /^admin_password\s*=\s*(\S+)\s*$/m.exec(readFileSync(secretsFile, "utf8"))?.[1];
  if (password === undefined) throw new Error(`No admin_password in ${secretsFile}. Run bin/start-server once to create it`);
  return password;
};

export const loadConfig = (env: NodeJS.ProcessEnv): Config => {
  const parsed = envSchema.parse(env);
  return {
    host: parsed.OPENTTD_ADMIN_HOST,
    port: parsed.OPENTTD_ADMIN_PORT,
    password: readAdminPassword(parsed.OPENTTD_SECRETS_FILE),
    requestTimeoutMs: parsed.OPENTTD_REQUEST_TIMEOUT_MS,
    teamName: parsed.OPENTTD_TEAM_NAME,
    transport: parsed.MCP_TRANSPORT,
    mcpHost: parsed.MCP_HOST,
    mcpPort: parsed.MCP_PORT,
    teamsFile: parsed.TEAMS_FILE,
    companiesFile: parsed.COMPANIES_FILE,
  };
};
