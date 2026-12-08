import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import { z } from "zod";
import { answer, asCompany, type Player } from "./tools.js";

const point = z.object({ x: z.number().int().min(0), y: z.number().int().min(0) });
const tile = (what: string) => point.describe(what);
const dryRun = z.boolean().default(false).describe("Only test the action and report its cost; build nothing");
const vehicle = z.number().int().describe("Vehicle id from list_vehicles");
const joinAdjacent = z.boolean().default(false).describe("Join a station of yours right next to it instead of making a new one");

interface ToolSpec {
  name: string;
  command: string;
  description: string;
  input: z.ZodRawShape;
}

const TOOLS: ToolSpec[] = [
  {
    name: "inspect_area",
    command: "inspect_area",
    description:
      "Map of a rectangle of up to 24x24 tiles, one string per row starting at `from`. terrain: '.' flat buildable, ',' sloped buildable, '~' water, '=' road, '+' rail, 'X' level crossing, 'S' station, 'D' depot, 'B' bridge or tunnel end, '#' house, 'I' industry, '^' other. owner: 'm' yours, 'o' another company, '-' nobody or a town. height: 0-9 then A, B, ... for 10 and up. x grows to the right in each row, y grows downward.",
    input: {
      from: tile("Top-left tile of the area"),
      width: z.number().int().min(1).max(24).default(16),
      height: z.number().int().min(1).max(24).default(16),
    },
  },
  {
    name: "list_engines",
    command: "list_engines",
    description: "Vehicles you can buy now for road or rail, with id, cargo, capacity, speed, price, running cost and, for rail, power and whether it is a wagon.",
    input: { vehicle_type: z.enum(["road", "rail"]) },
  },
  {
    name: "list_vehicles",
    command: "list_vehicles",
    description: "All your vehicles with id, type, location, state, profit this and last year, age, reliability and order count. Trains also report parts, the locomotive and wagons counted together. A wagon not yet attached to a train has type loose_wagon.",
    input: {},
  },
  {
    name: "build_road",
    command: "build_road",
    description: "Build road in a straight line between two tiles on the same row or column.",
    input: { from: tile("Start tile"), to: tile("End tile, in line with the start"), dry_run: dryRun },
  },
  {
    name: "remove_road",
    command: "remove_road",
    description: "Remove your own road in a straight line between two tiles. Town roads and other teams' roads are refused.",
    input: { from: tile("Start tile"), to: tile("End tile"), dry_run: dryRun },
  },
  {
    name: "build_rail",
    command: "build_rail",
    description: "Build rail along a path of neighbouring tiles. Each inner tile gets the track piece that joins its two neighbours, so the first and last tile only set the direction. Use build_bridge_or_tunnel for gaps.",
    input: { tiles: z.array(point).min(3).max(128).describe("Path of 3 to 128 neighbouring tiles"), dry_run: dryRun },
  },
  {
    name: "build_bridge_or_tunnel",
    command: "build_bridge_or_tunnel",
    description: "Build a road or rail bridge between two tiles in line, or a tunnel that starts at a sloped tile facing a hill (the other end is found by the game).",
    input: {
      kind: z.enum(["bridge", "tunnel"]),
      transport: z.enum(["road", "rail"]),
      from: tile("Start tile; for a tunnel, the entrance on the slope"),
      to: tile("Other end, for a bridge only").optional(),
      dry_run: dryRun,
    },
  },
  {
    name: "build_rail_station",
    command: "build_rail_station",
    description: "Build a rail station. `at` is its top-left tile; axis x runs along x, axis y along y.",
    input: {
      at: tile("Top-left tile"),
      axis: z.enum(["x", "y"]),
      platforms: z.number().int().min(1).max(8),
      length: z.number().int().min(1).max(10),
      join_adjacent: joinAdjacent,
      dry_run: dryRun,
    },
  },
  {
    name: "build_road_stop",
    command: "build_road_stop",
    description: "Build a bus or truck stop. A drive-through stop sits on a straight road and `front` is a road tile it lines up with; a bay stop's entrance faces `front`.",
    input: {
      at: tile("Stop tile"),
      front: tile("Neighbouring tile the stop opens to"),
      kind: z.enum(["bus", "truck"]),
      drive_through: z.boolean().default(true),
      join_adjacent: joinAdjacent,
      dry_run: dryRun,
    },
  },
  {
    name: "build_depot",
    command: "build_depot",
    description: "Build a road or rail depot whose door faces `front`. Connect `front` to your network yourself.",
    input: { transport: z.enum(["road", "rail"]), at: tile("Depot tile"), front: tile("Neighbouring tile the door faces"), dry_run: dryRun },
  },
  {
    name: "build_signal",
    command: "build_signal",
    description: "Build a rail signal on a track tile, facing trains that come from `front`. Path signals let several trains share a line safely.",
    input: {
      at: tile("Track tile"),
      front: tile("Neighbouring track tile trains come from"),
      signal: z.enum(["normal", "normal_twoway", "path", "path_oneway"]),
      dry_run: dryRun,
    },
  },
  {
    name: "demolish",
    command: "demolish",
    description: "Clear one tile: trees, rough land, your own track or road, or buildings the town allows. Town roads are refused.",
    input: { at: tile("Tile to clear"), dry_run: dryRun },
  },
  {
    name: "buy_vehicle",
    command: "buy_vehicle",
    description: "Buy a vehicle or wagon from list_engines in one of your depots, optionally refitted to a cargo. A new vehicle starts stopped: give it orders and start it with set_running. A wagon stays loose in the depot until attach_wagon joins it to a train, or until you buy a locomotive in that depot, which takes the loose wagons along.",
    input: {
      depot: tile("Depot tile"),
      engine: z.number().int().describe("Engine id from list_engines"),
      cargo: z.string().length(4).optional().describe("Cargo label to refit to"),
      dry_run: dryRun,
    },
  },
  {
    name: "attach_wagon",
    command: "attach_wagon",
    description: "Attach a wagon bought with buy_vehicle to the end of a train in the same depot.",
    input: { wagon: vehicle, train: vehicle },
  },
  {
    name: "set_orders",
    command: "set_orders",
    description: "Replace a vehicle's orders with a list of stations to visit in turn, given as one tile of each station. full_load waits until the vehicle is full.",
    input: {
      vehicle,
      orders: z.array(point.extend({ full_load: z.boolean().optional() })).min(2).max(16),
    },
  },
  {
    name: "set_running",
    command: "set_running",
    description: "Start or stop a vehicle.",
    input: { vehicle, running: z.boolean() },
  },
  {
    name: "clone_vehicle",
    command: "clone_vehicle",
    description: "Buy a copy of one of your vehicles, wagons included, in a depot. With share_orders the copy follows the same order list. The copy starts stopped; start it with set_running.",
    input: { vehicle, depot: tile("Depot tile"), share_orders: z.boolean().default(true), dry_run: dryRun },
  },
  {
    name: "sell_vehicle",
    command: "sell_vehicle",
    description: "Send a vehicle to a depot; it is sold once it stops there.",
    input: { vehicle },
  },
];

export const registerBuildTools = (server: McpServer, player: Player): void => {
  TOOLS.forEach((spec) => {
    server.registerTool(spec.name, { description: spec.description, inputSchema: spec.input }, (args: Record<string, unknown>) =>
      answer(() => asCompany(player, spec.command, args)),
    );
  });
};
