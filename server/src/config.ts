import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { z } from "zod";

const envSchema = z.object({
  OPENTTD_ADMIN_HOST: z.string().default("127.0.0.1"),
  OPENTTD_ADMIN_PORT: z.coerce.number().int().positive().default(4004),
  OPENTTD_SECRETS_FILE: z.string().default(resolve(import.meta.dirname, "../../openttd/secrets.cfg")),
  OPENTTD_COMPANY: z.coerce.number().int().min(0).max(14).default(0),
  OPENTTD_REQUEST_TIMEOUT_MS: z.coerce.number().int().positive().default(300000),
});

export interface Config {
  host: string;
  port: number;
  password: string;
  company: number;
  requestTimeoutMs: number;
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
    company: parsed.OPENTTD_COMPANY,
    requestTimeoutMs: parsed.OPENTTD_REQUEST_TIMEOUT_MS,
  };
};
