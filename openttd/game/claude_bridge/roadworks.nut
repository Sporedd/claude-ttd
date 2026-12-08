const PATHFINDER_STEP = 500;
const PATHFINDER_MAX_STEPS = 800;
const BLOCKED_RETRIES = 20;
const BLOCKED_WAIT_TICKS = 20;

function PathTiles(path) {
	local tiles = [];
	for (local node = path; node != null; node = node.GetParent()) {
		tiles.append(node.GetTile());
	}
	return tiles;
}

function FindRoadPath(from, to) {
	local pathfinder = RoadPathFinder();
	pathfinder.InitializePath([from], [to]);
	for (local step = 0; step < PATHFINDER_MAX_STEPS; step++) {
		local path = pathfinder.FindPath(PATHFINDER_STEP);
		if (path == null) Fail("no_path", "No road route exists between " + PointText(from) + " and " + PointText(to));
		if (path != false) return PathTiles(path);
		GSController.Sleep(1);
	}
	Fail("path_search_too_long", "Gave up searching a road route between " + PointText(from) + " and " + PointText(to) + ". Pick places closer together");
}

function CrossesStationSideways(path, site) {
	foreach (index, tile in path) {
		if (tile != site.station) continue;
		foreach (neighbour_index in [index - 1, index + 1]) {
			if (neighbour_index < 0 || neighbour_index >= path.len()) continue;
			local neighbour = path[neighbour_index];
			if (neighbour != site.front && neighbour != site.back) return true;
		}
	}
	return false;
}

function Attempt(what, tile, action) {
	for (local attempt = 0; attempt < BLOCKED_RETRIES; attempt++) {
		if (action()) return;
		local error = GSError.GetLastError();
		if (error == GSError.ERR_ALREADY_BUILT) return;
		if (error != GSError.ERR_VEHICLE_IN_THE_WAY) break;
		GSController.Sleep(BLOCKED_WAIT_TICKS);
	}
	Fail("build_failed", "Could not build " + what + " at " + PointText(tile) + ": " + GSError.GetLastErrorString());
}

function BuildLink(from, to) {
	if (GSMap.DistanceManhattan(from, to) == 1) return GSRoad.BuildRoad(from, to);
	if (GSBridge.IsBridgeTile(from) || GSTunnel.IsTunnelTile(from)) return true;
	/* A bridge or tunnel head cannot be placed on a tile that already holds road pieces. */
	if (GSRoad.IsRoadTile(from)) GSTile.DemolishTile(from);
	if (GSTunnel.GetOtherTunnelEnd(from) == to) return GSTunnel.BuildTunnel(GSVehicle.VT_ROAD, from);
	local bridges = GSBridgeList_Length(GSMap.DistanceManhattan(from, to) + 1);
	bridges.Valuate(GSBridge.GetMaxSpeed);
	bridges.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
	return GSBridge.BuildBridge(GSVehicle.VT_ROAD, bridges.Begin(), from, to);
}

function BuildPath(path) {
	for (local index = 1; index < path.len(); index++) {
		local from = path[index - 1];
		local to = path[index];
		Attempt("road", to, function () : (from, to) { return BuildLink(from, to); });
	}
}

function PlanRoute(source, destination) {
	local path = FindRoadPath(source.front, destination.front);
	if (CrossesStationSideways(path, source) || CrossesStationSideways(path, destination)) {
		Fail("path_crosses_station", "The only road route found runs sideways through a planned stop. Pick other places");
	}
	local planned_road = {};
	foreach (tile in path) planned_road[tile] <- true;
	local reserved = {};
	foreach (site in [source, destination]) {
		reserved[site.station] <- true;
		if (!site.needs_road) continue;
		planned_road[site.front] <- true;
		planned_road[site.back] <- true;
	}
	return { source = source, destination = destination, path = path, depot = DepotSite(source.front, planned_road, reserved) };
}

function BuildRouteWorks(plan, vehicle_type) {
	local sites = [plan.source, plan.destination];
	foreach (site in sites) {
		if (!site.needs_road) continue;
		Attempt("station road", site.station, function () : (site) { return GSRoad.BuildRoad(site.front, site.back); });
	}
	BuildPath(plan.path);
	foreach (site in sites) {
		Attempt("station", site.station, function () : (site, vehicle_type) {
			return GSRoad.BuildDriveThroughRoadStation(site.station, site.front, vehicle_type, GSStation.STATION_NEW);
		});
	}
	Attempt("depot", plan.depot.depot, function () : (plan) { return GSRoad.BuildRoadDepot(plan.depot.depot, plan.depot.front); });
	Attempt("depot road", plan.depot.depot, function () : (plan) { return GSRoad.BuildRoad(plan.depot.depot, plan.depot.front); });
}

function EstimateRouteWorks(plan, vehicle_type) {
	local test = GSTestMode();
	local costs = GSAccounting();
	BuildRouteWorks(plan, vehicle_type);
	return costs.GetCosts();
}
