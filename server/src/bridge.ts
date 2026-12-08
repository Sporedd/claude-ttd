import { z } from "zod";

export class BridgeError extends Error {
  constructor(
    readonly code: string,
    message: string,
  ) {
    super(message);
  }
}

export interface GameScriptLink {
  send(json: string): void;
  onMessage(listener: (json: string) => void): void;
}

export interface Bridge {
  request(cmd: string, args: Record<string, unknown>): Promise<unknown>;
  abort(reason: string): void;
}

interface PendingRequest {
  chunks: string[];
  resolve: (result: unknown) => void;
  reject: (reason: BridgeError) => void;
  timer: NodeJS.Timeout;
}

const chunkSchema = z.object({ id: z.string(), seq: z.number(), last: z.boolean(), data: z.string() });

const replySchema = z.union([
  z.object({ ok: z.literal(true), result: z.unknown() }),
  z.object({ ok: z.literal(false), error: z.object({ code: z.string(), message: z.string() }) }),
]);

export const createBridge = (link: GameScriptLink, timeoutMs: number): Bridge => {
  const pending = new Map<string, PendingRequest>();
  let sent = 0;

  const settle = (id: string): PendingRequest | undefined => {
    const request = pending.get(id);
    if (request === undefined) return undefined;
    clearTimeout(request.timer);
    pending.delete(id);
    return request;
  };

  link.onMessage((json) => {
    const chunk = chunkSchema.safeParse(JSON.parse(json));
    if (!chunk.success) return;
    const request = pending.get(chunk.data.id);
    if (request === undefined) return;
    request.chunks.push(chunk.data.data);
    if (!chunk.data.last) return;
    settle(chunk.data.id);
    const reply = replySchema.safeParse(JSON.parse(request.chunks.join("")));
    if (!reply.success) {
      request.reject(new BridgeError("malformed_reply", "The game script sent a reply this server cannot read"));
      return;
    }
    if (reply.data.ok) {
      request.resolve(reply.data.result);
      return;
    }
    request.reject(new BridgeError(reply.data.error.code, reply.data.error.message));
  });

  return {
    request: (cmd, args) =>
      new Promise((resolve, reject) => {
        sent += 1;
        const id = `${Date.now().toString(36)}-${sent}`;
        const timer = setTimeout(() => {
          settle(id)?.reject(
            new BridgeError("timeout", `No reply to ${cmd} within ${timeoutMs} ms. Is the ClaudeBridge game script running?`),
          );
        }, timeoutMs);
        pending.set(id, { chunks: [], resolve, reject, timer });
        link.send(JSON.stringify({ id, cmd, args }));
      }),
    abort: (reason) => {
      [...pending.keys()].forEach((id) => settle(id)?.reject(new BridgeError("connection_lost", reason)));
    },
  };
};
