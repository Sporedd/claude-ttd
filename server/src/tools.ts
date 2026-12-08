import { setTimeout as delay } from "node:timers/promises";
import type { McpServer } from "@modelcontextprotocol/sdk/server/mcp.js";
import type { CallToolResult } from "@modelcontextprotocol/sdk/types.js";
import { z } from "zod";
import { BridgeError } from "./bridge.js";
import type { Game } from "./game.js";

const COMPANY_START_POLLS = 20;
const COMPANY_START_POLL_MS = 500;

const describeFailure = (error: unknown): string => {
  if (error instanceof BridgeError) return `${error.code}: ${error.message}`;
  return error instanceof Error ? error.message : String(error);
};

const answer = async (work: () => Promise<unknown>): Promise<CallToolResult> => {
  try {
    return { content: [{ type: "text", text: JSON.stringify(await work()) }] };
  } catch (error) {
    return { isError: true, content: [{ type: "text", text: describeFailure(error) }] };
  }
};

const findCompany = async (game: Game): Promise<unknown> => {
  try {
    return await game.request("get_company");
  } catch (error) {
    if (error instanceof BridgeError && error.code === "no_company") return undefined;
    throw error;
  }
};

const waitForCompany = async (game: Game, pollsLeft: number): Promise<unknown> => {
  const company = await findCompany(game);
  if (company !== undefined) return company;
  if (pollsLeft === 0) throw new Error("The company did not appear. Is the ClaudeCompany AI installed in openttd/ai?");
  await delay(COMPANY_START_POLL_MS);
  return waitForCompany(game, pollsLeft - 1);
};

const startCompany = async (game: Game): Promise<unknown> => {
  const existing = await findCompany(game);
  if (existing !== undefined) return existing;
  await game.rcon("start_ai ClaudeCompany");
  return waitForCompany(game, COMPANY_START_POLLS);
};

const vehicleCount = z.number().int().min(1).max(20).describe("How many vehicles");

const routeOptions = {
  vehicles: z.number().int().min(1).max(20).default(2).describe("How many vehicles to buy for the route"),
  dry_run: z.boolean().default(false).describe("Only plan and estimate the cost; build nothing"),
};

export const registerTools = (server: McpServer, game: Game): void => {
  server.registerTool(
    "start_company",
    { description: "Create the company this server controls, or return it when it already exists. Call this first in a new game." },
    () => answer(() => startCompany(game)),
  );

  server.registerTool(
    "get_company",
    { description: "Cash, loan, income and expenses this quarter, vehicle count and the game date of the controlled company." },
    () => answer(() => game.request("get_company")),
  );

  server.registerTool(
    "list_towns",
    {
      description: "Towns with id, name, population and tile location, largest first.",
      inputSchema: { limit: z.number().int().min(1).max(200).default(30).describe("How many towns to return") },
    },
    ({ limit }) => answer(() => game.request("list_towns", { limit })),
  );

  server.registerTool(
    "list_industries",
    {
      description:
        "Industries with id, name, tile location, the cargo each accepts, and per produced cargo last month's production, tons transported and percent_transported. A cargo with a high percent_transported is already served, by this company or another; a new line there competes for the same cargo, so prefer cargo with a low percentage.",
    },
    () => answer(() => game.request("list_industries")),
  );

  server.registerTool(
    "list_routes",
    { description: "Routes built by this company with vehicle count, profit this year and last year, and cargo waiting and rating at the source stop." },
    () => answer(() => game.request("list_routes")),
  );

  server.registerTool(
    "connect_towns",
    {
      description:
        "Build a bus route between two towns: a stop in each centre, the road between them, a depot and buses. Fails before spending when the estimate exceeds the cash. Use dry_run to get the estimate only.",
      inputSchema: {
        town_a: z.number().int().describe("Town id from list_towns"),
        town_b: z.number().int().describe("Town id from list_towns"),
        ...routeOptions,
      },
    },
    (args) => answer(() => game.request("connect_towns", args)),
  );

  server.registerTool(
    "connect_industries",
    {
      description:
        "Build a truck route that carries one cargo from an industry that produces it to one that accepts it: two stops, the road, a depot and trucks. Fails before spending when the estimate exceeds the cash. Use dry_run to get the estimate only.",
      inputSchema: {
        source: z.number().int().describe("Id of the producing industry from list_industries"),
        destination: z.number().int().describe("Id of the accepting industry from list_industries"),
        cargo: z.string().length(4).describe("Cargo label such as COAL, as shown by list_industries"),
        ...routeOptions,
      },
    },
    (args) => answer(() => game.request("connect_industries", args)),
  );

  server.registerTool(
    "connect_industries_by_rail",
    {
      description:
        "Build a train line that carries one cargo between two industries: a one-platform end station at each, single track between them, a depot behind the source platform, and one train with the chosen number of wagons. One train per line, because the track has no signals. Fails before spending when the estimate exceeds the cash. Use dry_run to get the estimate only.",
      inputSchema: {
        source: z.number().int().describe("Id of the producing industry from list_industries"),
        destination: z.number().int().describe("Id of the accepting industry from list_industries"),
        cargo: z.string().length(4).describe("Cargo label such as COAL, as shown by list_industries"),
        platform_length: z.number().int().min(2).max(7).default(4).describe("Platform length in tiles. It caps the train length: about two wagons per tile"),
        wagons: z
          .number()
          .int()
          .min(1)
          .max(14)
          .default(4)
          .describe("Wagons on the train, cut to what fits the platform. The train waits at the source until every wagon is full, so size it to the monthly production from list_industries"),
        dry_run: routeOptions.dry_run,
      },
    },
    (args) => answer(() => game.request("connect_industries_by_rail", args)),
  );

  server.registerTool(
    "set_wagons",
    {
      description:
        "Change how many wagons the train of a train line pulls. The train drives to its depot, gets the new length there and starts again. The platform still caps the length.",
      inputSchema: {
        route: z.number().int().describe("Train route id from list_routes"),
        wagons: z.number().int().min(1).max(14).describe("New number of wagons"),
      },
    },
    (args) => answer(() => game.request("set_wagons", args)),
  );

  server.registerTool(
    "add_vehicles",
    {
      description: "Buy more vehicles for a route. They copy the orders of the vehicles already on it.",
      inputSchema: { route: z.number().int().describe("Route id from list_routes"), count: vehicleCount },
    },
    (args) => answer(() => game.request("add_vehicles", args)),
  );

  server.registerTool(
    "remove_vehicles",
    {
      description: "Send vehicles of a route to the depot. They are sold once they arrive there.",
      inputSchema: { route: z.number().int().describe("Route id from list_routes"), count: vehicleCount },
    },
    (args) => answer(() => game.request("remove_vehicles", args)),
  );

  server.registerTool(
    "set_loan",
    {
      description: "Set the company loan to an amount. It must be a multiple of loan_step and at most max_loan, both shown by get_company.",
      inputSchema: { amount: z.number().int().min(0).describe("New total loan") },
    },
    (args) => answer(() => game.request("set_loan", args)),
  );
};
