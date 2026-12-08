import { connect } from "node:net";
import {
  AdminPacket,
  AUTOMATIC_UPDATE_FREQUENCY,
  encodePacket,
  GAMESCRIPT_UPDATE_TYPE,
  type Packet,
  readText,
  ServerPacket,
  splitPackets,
  text,
  uint16,
} from "./packet.js";

export interface AdminOptions {
  host: string;
  port: number;
  password: string;
  clientName: string;
  clientVersion: string;
}

export interface AdminConnection {
  rcon(command: string): Promise<string[]>;
  sendGameScript(json: string): void;
  onGameScript(listener: (json: string) => void): void;
  onClose(listener: () => void): void;
  close(): void;
}

interface RconCall {
  lines: string[];
  resolve: (lines: string[]) => void;
  reject: (reason: Error) => void;
}

const REFUSALS: Record<number, string> = {
  [ServerPacket.Full]: "The server accepts no more admin connections",
  [ServerPacket.Banned]: "The server banned this admin client",
  [ServerPacket.Error]: "The server refused the admin login. Check the admin password and allow_insecure_admin_login",
};

const RCON_COLOUR_LENGTH = 2;

export const connectAdmin = (options: AdminOptions): Promise<AdminConnection> =>
  new Promise((resolve, reject) => {
    const socket = connect({ host: options.host, port: options.port });
    const gameScriptListeners: ((json: string) => void)[] = [];
    const closeListeners: (() => void)[] = [];
    const rconCalls: RconCall[] = [];
    let unread: Buffer = Buffer.alloc(0);
    let welcomed = false;

    const send = (type: number, fields: readonly Buffer[]): void => {
      socket.write(encodePacket(type, fields));
    };

    const connection: AdminConnection = {
      rcon: (command) =>
        new Promise((resolveRcon, rejectRcon) => {
          rconCalls.push({ lines: [], resolve: resolveRcon, reject: rejectRcon });
          send(AdminPacket.RemoteConsoleCommand, [text(command)]);
        }),
      sendGameScript: (json) => send(AdminPacket.GameScript, [text(json)]),
      onGameScript: (listener) => gameScriptListeners.push(listener),
      onClose: (listener) => closeListeners.push(listener),
      close: () => socket.destroy(),
    };

    const handle = (packet: Packet): void => {
      const refusal = REFUSALS[packet.type];
      if (refusal !== undefined && !welcomed) {
        reject(new Error(refusal));
        socket.destroy();
        return;
      }
      if (packet.type === ServerPacket.Welcome && !welcomed) {
        welcomed = true;
        send(AdminPacket.UpdateFrequency, [uint16(GAMESCRIPT_UPDATE_TYPE), uint16(AUTOMATIC_UPDATE_FREQUENCY)]);
        resolve(connection);
        return;
      }
      if (packet.type === ServerPacket.GameScript) {
        const json = readText(packet.body);
        gameScriptListeners.forEach((listener) => listener(json));
        return;
      }
      if (packet.type === ServerPacket.RemoteConsoleCommand) {
        rconCalls[0]?.lines.push(readText(packet.body, RCON_COLOUR_LENGTH));
        return;
      }
      if (packet.type === ServerPacket.RemoteConsoleCommandEnd) {
        const finished = rconCalls.shift();
        finished?.resolve(finished.lines);
      }
    };

    socket.on("connect", () => {
      send(AdminPacket.Join, [text(options.password), text(options.clientName), text(options.clientVersion)]);
    });
    socket.on("data", (received) => {
      const { packets, rest } = splitPackets(Buffer.concat([unread, received]));
      unread = rest;
      packets.forEach(handle);
    });
    socket.on("error", (error) => {
      reject(new Error(`Cannot reach the OpenTTD admin port at ${options.host}:${options.port}: ${error.message}`));
    });
    socket.on("close", () => {
      const lost = new Error("The connection to the OpenTTD admin port closed");
      reject(lost);
      rconCalls.splice(0).forEach((call) => call.reject(lost));
      closeListeners.forEach((listener) => listener());
    });
  });
