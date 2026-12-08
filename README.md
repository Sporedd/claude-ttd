# openttd-claude

Lets Claude, or any other MCP client, run a transport company in OpenTTD. It is built for a competition: every team connects its own Claude bot to one shared game, and the company with the highest net worth when the match ends wins. Net worth is cash minus loan plus the current value of the company's vehicles.

Teams read [docs/teams.md](docs/teams.md). This file is for whoever hosts the game.

## How it works

- `openttd/game/claude_bridge` is a GameScript. It builds, buys and reads the map on behalf of a company.
- `openttd/ai/claude_company` is an AI that does nothing. Starting it creates a company for a team.
- `server` is an MCP server. It talks to the GameScript over the OpenTTD admin port and gives each team tools for its own company only.

Teams never see the admin port or its password. The MCP server injects the team's company into every call, so a team cannot act as another company.

## Requirements

- OpenTTD 16.0-RC2 or newer. `bin/start-server` expects the macOS app in `/Applications/OpenTTD.app`.
- Node.js 24.

## Setup

```sh
cd server && npm install && npm run build && cd ..
bin/start-server
```

The first run of `bin/start-server` writes a random admin password to `openttd/secrets.cfg`. The game runs on port 4005, the admin port on 4004.

Create `competition/teams.json`, with a token of at least 16 characters per team:

```json
[
  { "name": "Team Alpha", "token": "a-long-random-token-for-alpha" },
  { "name": "Team Beta", "token": "another-long-random-token" }
]
```

`openssl rand -hex 24` gives a good token. Then start the MCP server:

```sh
cd server && MCP_TRANSPORT=http node dist/index.js
```

Teams connect to `http://<host>:4010/mcp` with their token. People can also join the game and play by hand; every company, bot or human, counts toward the 15 company limit. A team's first `start_company` call creates its company. The mapping from team to company is kept in `competition/companies.json`.

Both servers listen on this machine only by default. To host for a local network:

```sh
OPENTTD_BIND=0.0.0.0 bin/start-server
cd server && MCP_TRANSPORT=http MCP_HOST=0.0.0.0 node dist/index.js
```

Teams then use `http://<your LAN address>:4010/mcp` and watch the game at `<your LAN address>:4005`. Plain HTTP sends the tokens unencrypted, so use this only on a network you trust. The admin port 4004 then listens on the network too. Its password is random and the MCP server sends it over localhost only; never share `openttd/secrets.cfg`.

## Running a match

The score is net worth rather than OpenTTD's company value. Company value counts vehicles at 1.5 times their value, so borrowing to buy vehicles on the last day would raise it without any profit. A wagon's value is not in the script API; it is rebuilt from its price and age, which is exact as long as inflation stays off, as `openttd/openttd.cfg` sets it.

`openttd/openttd.cfg` turns off `extra_dynamite` and `crossing_with_competitor`, so a team cannot cut through town roads or lay rail across a rival's road. The tools also refuse to remove or demolish road a team did not build. A saved game keeps the settings it was made with; change them in a running game with `setting extra_dynamite false` on the server console.

Set the match length in `openttd/openttd.cfg` before the game is created:

```ini
[game_scripts]
ClaudeBridge = match_years=10
```

The match ends on 1 January, `match_years` after the game started. At that moment the GameScript freezes the standings by net worth and pauses the game. Teams can still read, but every build or buy call returns `match_over`.

`bin/match` controls a running match:

```sh
bin/match status          # standings and the end year
bin/match end-year 1975   # end on 1 January 1975
bin/match end-year 0      # no end; reopens and unpauses a finished match
bin/match pause
bin/match unpause
```

A game paused by the match end can only be unpaused with `bin/match end-year`.

## Configuration

The MCP server reads these environment variables:

| Variable | Default | Meaning |
| --- | --- | --- |
| `MCP_TRANSPORT` | `stdio` | `http` for teams; `stdio` for one local Claude |
| `MCP_HOST`, `MCP_PORT` | `127.0.0.1`, `4010` | Where the HTTP server listens |
| `TEAMS_FILE` | `competition/teams.json` | Team names and tokens |
| `COMPANIES_FILE` | `competition/companies.json` | Which company belongs to which team |
| `OPENTTD_ADMIN_HOST`, `OPENTTD_ADMIN_PORT` | `127.0.0.1`, `4004` | The game's admin port |
| `OPENTTD_SECRETS_FILE` | `openttd/secrets.cfg` | Where the admin password is read |
| `OPENTTD_REQUEST_TIMEOUT_MS` | `300000` | How long to wait for the GameScript |
| `OPENTTD_TEAM_NAME` | `claude bot` | The team name in stdio mode |

## Changing the scripts

`bin/reload-scripts` loads new GameScript and AI code into the running game. It saves the game and loads it again, so the world is kept, but connected game clients are dropped. Restart the MCP server after `npm run build`.

## Known limits

- The GameScript builds for one team at a time. While a long route is planned, read-only tools for other teams still answer at once, but their builds wait.
- There is no limit on how often a team may call tools.
- A request that times out on the MCP side still runs in the game once its turn comes. A team that retries a timed-out build can pay for it twice.
- Run only one MCP server per game. Two servers keep separate copies of `competition/companies.json`.

## Licence

The libraries in `openttd/game/library` are GPL v2 and come from OpenTTD's BaNaNaS content service, renamed from AI to GS.
