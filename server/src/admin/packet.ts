export const AdminPacket = {
  Join: 0,
  UpdateFrequency: 2,
  RemoteConsoleCommand: 5,
  GameScript: 6,
} as const;

export const ServerPacket = {
  Full: 100,
  Banned: 101,
  Error: 102,
  Welcome: 104,
  RemoteConsoleCommand: 120,
  GameScript: 124,
  RemoteConsoleCommandEnd: 125,
} as const;

export const GAMESCRIPT_UPDATE_TYPE = 9;
export const AUTOMATIC_UPDATE_FREQUENCY = 1 << 6;

const HEADER_LENGTH = 3;

export interface Packet {
  type: number;
  body: Buffer;
}

export const uint16 = (value: number): Buffer => {
  const bytes = Buffer.alloc(2);
  bytes.writeUInt16LE(value);
  return bytes;
};

export const text = (value: string): Buffer => Buffer.concat([Buffer.from(value, "utf8"), Buffer.from([0])]);

export const encodePacket = (type: number, fields: readonly Buffer[]): Buffer => {
  const body = Buffer.concat(fields);
  const header = Buffer.alloc(HEADER_LENGTH);
  header.writeUInt16LE(body.length + HEADER_LENGTH, 0);
  header.writeUInt8(type, 2);
  return Buffer.concat([header, body]);
};

export const splitPackets = (received: Buffer): { packets: Packet[]; rest: Buffer } => {
  if (received.length < HEADER_LENGTH) return { packets: [], rest: received };
  const size = received.readUInt16LE(0);
  if (size < HEADER_LENGTH) throw new Error(`Admin port sent a packet of ${size} bytes`);
  if (received.length < size) return { packets: [], rest: received };
  const packet = { type: received.readUInt8(2), body: received.subarray(HEADER_LENGTH, size) };
  const following = splitPackets(received.subarray(size));
  return { packets: [packet, ...following.packets], rest: following.rest };
};

export const readText = (body: Buffer, offset = 0): string => {
  const end = body.indexOf(0, offset);
  return body.toString("utf8", offset, end === -1 ? body.length : end);
};
