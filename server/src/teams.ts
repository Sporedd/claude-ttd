import { readFileSync } from "node:fs";
import { z } from "zod";

const teamsSchema = z.array(z.object({ name: z.string().min(1).max(30), token: z.string().min(16) }));

export type Teams = ReadonlyMap<string, string>;

export const loadTeams = (file: string): Teams => {
  const teams = teamsSchema.parse(JSON.parse(readFileSync(file, "utf8")));
  return new Map(teams.map((team) => [team.token, team.name]));
};

export const bearerToken = (header: string | undefined): string | undefined => /^Bearer\s+(\S+)$/i.exec(header ?? "")?.[1];
