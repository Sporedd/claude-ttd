import assert from "node:assert/strict";
import { test } from "node:test";
import { BridgeError, createBridge, type GameScriptLink } from "./bridge.js";

interface FakeScript extends GameScriptLink {
  sent: { id: string; cmd: string; args: Record<string, unknown> }[];
  reply(chunk: { id: string; seq: number; last: boolean; data: string }): void;
}

const fakeScript = (): FakeScript => {
  const listeners: ((json: string) => void)[] = [];
  const script: FakeScript = {
    sent: [],
    send: (json) => script.sent.push(JSON.parse(json)),
    onMessage: (listener) => listeners.push(listener),
    reply: (chunk) => listeners.forEach((listener) => listener(JSON.stringify(chunk))),
  };
  return script;
};

const sentId = (script: FakeScript): string => {
  const id = script.sent.at(-1)?.id;
  assert.ok(id !== undefined);
  return id;
};

test("a reply sent in chunks resolves with the joined result", async () => {
  const script = fakeScript();
  const result = createBridge(script, 1000).request("list_towns", { limit: 2 });
  const id = sentId(script);
  const json = JSON.stringify({ ok: true, result: [{ id: 1, name: "Sédingville" }] });

  script.reply({ id: "someone-else", seq: 0, last: true, data: "{}" });
  script.reply({ id, seq: 0, last: false, data: json.slice(0, 20) });
  script.reply({ id, seq: 1, last: true, data: json.slice(20) });

  assert.deepEqual(await result, [{ id: 1, name: "Sédingville" }]);
  assert.deepEqual(script.sent[0], { id, cmd: "list_towns", args: { limit: 2 } });
});

test("a failed command rejects with the script's error code and message", async () => {
  const script = fakeScript();
  const result = createBridge(script, 1000).request("get_company", {});
  const error = { code: "no_company", message: "Company 0 does not exist." };

  script.reply({ id: sentId(script), seq: 0, last: true, data: JSON.stringify({ ok: false, error }) });

  await assert.rejects(result, (thrown) => thrown instanceof BridgeError && thrown.code === "no_company" && thrown.message === error.message);
});

const rejections: [string, (bridge: ReturnType<typeof createBridge>) => void, string][] = [
  ["no reply arrives in time", () => undefined, "timeout"],
  ["the connection is lost", (bridge) => bridge.abort("closed"), "connection_lost"],
];

rejections.forEach(([situation, act, code]) => {
  test(`a request rejects with ${code} when ${situation}`, async () => {
    const bridge = createBridge(fakeScript(), 20);
    const result = bridge.request("ping", {});

    act(bridge);

    await assert.rejects(result, (thrown) => thrown instanceof BridgeError && thrown.code === code);
  });
});
