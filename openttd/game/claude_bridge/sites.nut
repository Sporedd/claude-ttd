const TOWN_SEARCH_RADIUS = 6;
const INDUSTRY_SITE_ATTEMPTS = 60;
const DEPOT_SEARCH_RADIUS = 10;

function FrontsTowards(tile, toward) {
	local fronts = AdjacentTiles(tile);
	fronts.sort(function (a, b) : (toward) {
		return GSMap.DistanceManhattan(a, toward) - GSMap.DistanceManhattan(b, toward);
	});
	return fronts;
}

function IsStraightRoadTowards(tile, front) {
	local back = tile + (tile - front);
	foreach (neighbour in AdjacentTiles(tile)) {
		if (neighbour == front || neighbour == back) continue;
		if (GSRoad.AreRoadTilesConnected(tile, neighbour)) return false;
	}
	return GSRoad.IsRoadTile(front) && GSRoad.AreRoadTilesConnected(tile, front);
}

function CanBuildStopOnRoad(tile, front, vehicle_type) {
	local test = GSTestMode();
	return GSRoad.BuildDriveThroughRoadStation(tile, front, vehicle_type, GSStation.STATION_NEW);
}

function CanBuildStopOnLand(tile, front, back, vehicle_type) {
	if (!GSTile.IsBuildable(front) || !GSTile.IsBuildable(back)) return false;
	local test = GSTestMode();
	return GSRoad.BuildRoad(front, back) && GSRoad.BuildDriveThroughRoadStation(tile, front, vehicle_type, GSStation.STATION_NEW);
}

function CanBuildDepot(tile, front) {
	local test = GSTestMode();
	return GSRoad.BuildRoadDepot(tile, front) && (GSRoad.IsRoadTile(front) || GSRoad.BuildRoad(tile, front));
}

function TownSite(town, toward, vehicle_type) {
	local centre = GSTown.GetLocation(town);
	local tiles = TilesAround(centre, TOWN_SEARCH_RADIUS);
	tiles.Valuate(GSRoad.IsRoadTile);
	tiles.KeepValue(1);
	NearestFirst(tiles, centre);
	for (local tile = tiles.Begin(); !tiles.IsEnd(); tile = tiles.Next()) {
		foreach (front in FrontsTowards(tile, toward)) {
			if (!IsStraightRoadTowards(tile, front) || !CanBuildStopOnRoad(tile, front, vehicle_type)) continue;
			return { station = tile, front = front, back = tile + (tile - front), needs_road = false };
		}
	}
	Fail("no_station_site", "No road tile near the centre of " + GSTown.GetName(town) + " can take a drive-through stop");
}

function IndustrySite(industry, role, toward, vehicle_type) {
	local stop_type = vehicle_type == GSRoad.ROADVEHTYPE_BUS ? GSStation.STATION_BUS_STOP : GSStation.STATION_TRUCK_STOP;
	local radius = GSStation.GetCoverageRadius(stop_type);
	local tiles = role == "source" ? GSTileList_IndustryProducing(industry, radius) : GSTileList_IndustryAccepting(industry, radius);
	tiles.Valuate(GSTile.IsBuildable);
	tiles.KeepValue(1);
	tiles.Valuate(GSTile.GetSlope);
	tiles.KeepValue(GSTile.SLOPE_FLAT);
	NearestFirst(tiles, toward);
	tiles.KeepTop(INDUSTRY_SITE_ATTEMPTS);
	for (local tile = tiles.Begin(); !tiles.IsEnd(); tile = tiles.Next()) {
		foreach (front in FrontsTowards(tile, toward)) {
			local back = tile + (tile - front);
			if (!CanBuildStopOnLand(tile, front, back, vehicle_type)) continue;
			return { station = tile, front = front, back = back, needs_road = true };
		}
	}
	Fail("no_station_site", "No free flat tile next to " + GSIndustry.GetName(industry) + " can take a drive-through stop");
}

function DepotSite(near, planned_road, reserved) {
	local tiles = TilesAround(near, DEPOT_SEARCH_RADIUS);
	tiles.Valuate(GSTile.IsBuildable);
	tiles.KeepValue(1);
	NearestFirst(tiles, near);
	local last_refusal = "no free tile next to the road";
	for (local tile = tiles.Begin(); !tiles.IsEnd(); tile = tiles.Next()) {
		if (tile in planned_road || tile in reserved) continue;
		foreach (road in AdjacentTiles(tile)) {
			if (road in reserved) continue;
			if (!(road in planned_road) && !GSRoad.IsRoadTile(road)) continue;
			if (CanBuildDepot(tile, road)) return { depot = tile, front = road };
			last_refusal = GSError.GetLastErrorString();
		}
	}
	Fail("no_depot_site", "No tile within " + DEPOT_SEARCH_RADIUS + " tiles of " + PointText(near) + " can take a depot. Last refusal: " + last_refusal);
}
