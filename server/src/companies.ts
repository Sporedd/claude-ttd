import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { dirname } from "node:path";
import { setTimeout as delay } from "node:timers/promises";
import { z } from "zod";
import { BridgeError } from "./bridge.js";
import type { Game } from "./game.js";

const START_POLLS = 40;
const START_POLL_MS = 250;
const COMPANY_AI = "ClaudeCompany";

const listedCompanySchema = z.array(z.object({ company: z.number(), name: z.string() }));
const matchSchema = z.object({ finished: z.boolean() });
const assignmentsSchema = z.record(z.string(), z.number());

export interface Companies {
  companyOf(team: string): number | undefined;
  start(team: string): Promise<number>;
}

const readAssignments = (file: string): Record<string, number> =>
  existsSync(file) ? assignmentsSchema.parse(JSON.parse(readFileSync(file, "utf8"))) : {};

const listCompanies = async (game: Game): Promise<z.infer<typeof listedCompanySchema>> =>
  listedCompanySchema.parse(await game.request("list_companies"));

const companyIds = async (game: Game): Promise<Set<number>> => new Set((await listCompanies(game)).map((row) => row.company));

const waitForNewCompany = async (game: Game, before: Set<number>, pollsLeft: number): Promise<number> => {
  const appeared = [...(await companyIds(game))].find((company) => !before.has(company));
  if (appeared !== undefined) return appeared;
  if (pollsLeft === 0) throw new Error(`No company appeared. Is the ${COMPANY_AI} AI installed in openttd/ai, and is a company slot free?`);
  await delay(START_POLL_MS);
  return waitForNewCompany(game, before, pollsLeft - 1);
};

export const createCompanies = (game: Game, file: string): Companies => {
  const assignments = readAssignments(file);
  let starting: Promise<unknown> = Promise.resolve();

  const save = (): void => {
    mkdirSync(dirname(file), { recursive: true });
    writeFileSync(file, `${JSON.stringify(assignments, null, 2)}\n`);
  };

  const startNew = async (team: string): Promise<number> => {
    const companies = await listCompanies(game);
    const existing = companies.find((row) => row.name === team)?.company;
    if (existing !== undefined) {
      assignments[team] = existing;
      save();
      return existing;
    }
    if (matchSchema.parse(await game.request("match_status")).finished) {
      throw new BridgeError("match_over", "The match is over; no new companies can start");
    }
    const before = new Set(companies.map((row) => row.company));
    await game.rcon(`start_ai ${COMPANY_AI}`);
    const company = await waitForNewCompany(game, before, START_POLLS);
    await game.request("name_company", { company, name: team });
    assignments[team] = company;
    save();
    return company;
  };

  return {
    companyOf: (team) => assignments[team],
    start: (team) => {
      const result = starting.then(() => startNew(team));
      starting = result.catch(() => undefined);
      return result;
    },
  };
};
