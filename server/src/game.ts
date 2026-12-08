import { type AdminConnection, connectAdmin } from "./admin/client.js";
import { type Bridge, createBridge } from "./bridge.js";
import type { Config } from "./config.js";

export interface Game {
  request(cmd: string, args?: Record<string, unknown>): Promise<unknown>;
  rcon(command: string): Promise<string[]>;
}

interface Session {
  admin: AdminConnection;
  bridge: Bridge;
}

export const createGame = (config: Config): Game => {
  let session: Promise<Session> | undefined;

  const open = async (): Promise<Session> => {
    const admin = await connectAdmin({
      host: config.host,
      port: config.port,
      password: config.password,
      clientName: "openttd-claude",
      clientVersion: "0.1.0",
    });
    const bridge = createBridge({ send: admin.sendGameScript, onMessage: admin.onGameScript }, config.requestTimeoutMs);
    admin.onClose(() => {
      session = undefined;
      bridge.abort("The connection to the OpenTTD admin port closed");
    });
    return { admin, bridge };
  };

  const connected = (): Promise<Session> => {
    session ??= open().catch((error: unknown) => {
      session = undefined;
      throw error;
    });
    return session;
  };

  return {
    request: async (cmd, args = {}) => (await connected()).bridge.request(cmd, { company: config.company, ...args }),
    rcon: async (command) => (await connected()).admin.rcon(command),
  };
};
