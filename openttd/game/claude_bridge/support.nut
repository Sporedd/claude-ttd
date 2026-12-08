function Fail(code, message) {
	throw { code = code, message = message };
}

function Collect(list, describe) {
	local rows = [];
	for (local item = list.Begin(); !list.IsEnd(); item = list.Next()) {
		rows.append(describe(item));
	}
	return rows;
}

function SumOver(list, measure) {
	local total = 0;
	for (local item = list.Begin(); !list.IsEnd(); item = list.Next()) {
		total += measure(item);
	}
	return total;
}

function TilePoint(tile) {
	return { x = GSMap.GetTileX(tile), y = GSMap.GetTileY(tile) };
}

function PointText(tile) {
	return GSMap.GetTileX(tile) + "," + GSMap.GetTileY(tile);
}

function AdjacentTiles(tile) {
	local row = GSMap.GetMapSizeX();
	return [tile + 1, tile - 1, tile + row, tile - row];
}

function TilesAround(centre, radius) {
	local x = GSMap.GetTileX(centre);
	local y = GSMap.GetTileY(centre);
	local tiles = GSTileList();
	tiles.AddRectangle(
		GSMap.GetTileIndex(max(1, x - radius), max(1, y - radius)),
		GSMap.GetTileIndex(min(GSMap.GetMapSizeX() - 2, x + radius), min(GSMap.GetMapSizeY() - 2, y + radius))
	);
	return tiles;
}

function NearestFirst(tiles, target) {
	tiles.Valuate(GSMap.DistanceManhattan, target);
	tiles.Sort(GSList.SORT_BY_VALUE, GSList.SORT_ASCENDING);
	return tiles;
}

/* Keys are strings because the save game only stores tables with string keys. */
function CompanyBook(state, company) {
	local key = company.tostring();
	if (!(key in state.companies)) state.companies[key] <- { routes = [], next_route_id = 1 };
	return state.companies[key];
}

function RequireCompany(args) {
	local company = GSCompany.ResolveCompanyID(args.company);
	if (company == GSCompany.COMPANY_INVALID) {
		Fail("no_company", "Company " + args.company + " does not exist. Call start_company first.");
	}
	if ("team" in args && GSCompany.GetName(company) != args.team) {
		Fail("company_lost", "Your company no longer exists: it went bankrupt, or a new game started. Call start_company for a new one.");
	}
	return company;
}

/* Sleeps in the middle of a long command and answers the reads that arrived meanwhile. */
function Yield(ticks) {
	GSController.Sleep(ticks);
	::BRIDGE.ServeReads();
	EndMatchWhenDue(::BRIDGE.state);
}
