import assert from "node:assert/strict";
import { test } from "node:test";
import { AdminPacket, encodePacket, readText, splitPackets, text } from "./packet.js";

test("a packet starts with its total size and its type", () => {
  const packet = encodePacket(AdminPacket.GameScript, [text("{}")]);

  assert.deepEqual([...packet], [6, 0, AdminPacket.GameScript, 0x7b, 0x7d, 0]);
});

test("packets split across reads are held back until complete", () => {
  const stream = Buffer.concat([encodePacket(124, [text("first")]), encodePacket(124, [text("sécond")])]);
  const cut = stream.length - 3;

  const early = splitPackets(stream.subarray(0, cut));
  const late = splitPackets(Buffer.concat([early.rest, stream.subarray(cut)]));

  assert.deepEqual(early.packets.map((packet) => readText(packet.body)), ["first"]);
  assert.deepEqual(late.packets.map((packet) => readText(packet.body)), ["sécond"]);
  assert.equal(late.rest.length, 0);
});
