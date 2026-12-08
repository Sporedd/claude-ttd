const RAIL_SITE_ATTEMPTS = 120;
const RAIL_SITE_TESTS_PER_TICK = 20;
const DESTINATION_MIN_ACCEPTANCE = 8;
const TILE_LENGTH_UNITS = 16;

function AxisStep(axis) {
	return axis == GSRail.RAILTRACK_NE_SW ? 1 : GSMap.GetMapSizeX();
}

function AxisCoordinate(axis, tile) {
	return axis == GSRail.RAILTRACK_NE_SW ? GSMap.GetTileX(tile) : GSMap.GetTileY(tile);
}

function RailStationLayout(tile, axis, length, toward) {
	local step = AxisStep(axis);
	local low_end = tile;
	local high_end = tile + step * (length - 1);
	local exit_low = AxisCoordinate(axis, toward) < AxisCoordinate(axis, tile);
	return {
		station = tile,
		axis = axis,
		length = length,
		width = axis == GSRail.RAILTRACK_NE_SW ? length : 1,
		height = axis == GSRail.RAILTRACK_NE_SW ? 1 : length,
		exit = exit_low ? low_end - step : high_end + step,
		platform_end = exit_low ? low_end : high_end,
		depot = exit_low ? high_end + step : low_end - step,
		depot_front = exit_low ? high_end : low_end,
	};
}

function ServesIndustry(layout, role, cargo, radius) {
	if (role == "source") return GSTile.GetCargoProduction(layout.station, cargo, layout.width, layout.height, radius) > 0;
	return GSTile.GetCargoAcceptance(layout.station, cargo, layout.width, layout.height, radius) >= DESTINATION_MIN_ACCEPTANCE;
}

function CanBuildRailSite(layout) {
	if (!GSTile.IsBuildable(layout.exit)) return false;
	local test = GSTestMode();
	return GSRail.BuildRailStation(layout.station, layout.axis, 1, layout.length, GSStation.STATION_NEW)
		&& GSRail.BuildRailDepot(layout.depot, layout.depot_front);
}

function RailSite(industry, role, toward, cargo, length) {
	local radius = GSStation.GetCoverageRadius(GSStation.STATION_TRAIN);
	local tiles = TilesAround(GSIndustry.GetLocation(industry), radius + length + 2);
	tiles.Valuate(GSTile.IsBuildable);
	tiles.KeepValue(1);
	NearestFirst(tiles, toward);
	tiles.KeepTop(RAIL_SITE_ATTEMPTS);
	local tested = 0;
	for (local tile = tiles.Begin(); !tiles.IsEnd(); tile = tiles.Next()) {
		foreach (axis in [GSRail.RAILTRACK_NE_SW, GSRail.RAILTRACK_NW_SE]) {
			local layout = RailStationLayout(tile, axis, length, toward);
			if (!ServesIndustry(layout, role, cargo, radius)) continue;
			if (++tested % RAIL_SITE_TESTS_PER_TICK == 0) GSController.Sleep(1);
			if (CanBuildRailSite(layout)) return layout;
		}
	}
	Fail("no_station_site", "No flat free area near " + GSIndustry.GetName(industry) + " fits a " + length
		+ "-tile platform with a depot behind it. Try a shorter platform_length");
}

function FindRailPath(source, destination) {
	local pathfinder = RailPathFinder();
	local ignored = [];
	foreach (site in [source, destination]) {
		local step = AxisStep(site.axis);
		for (local offset = 0; offset < site.length; offset++) ignored.append(site.station + step * offset);
		ignored.append(site.depot);
	}
	pathfinder.InitializePath([[source.exit, source.platform_end]], [[destination.exit, destination.platform_end]], ignored);
	for (local step = 0; step < PATHFINDER_MAX_STEPS; step++) {
		local path = pathfinder.FindPath(PATHFINDER_STEP);
		if (path == null) Fail("no_path", "No rail route exists between " + PointText(source.exit) + " and " + PointText(destination.exit));
		if (path != false) return PathTiles(path);
		GSController.Sleep(1);
	}
	Fail("path_search_too_long", "Gave up searching a rail route between " + PointText(source.exit) + " and " + PointText(destination.exit) + ". Pick industries closer together");
}

function BuildRailCrossing(from, to) {
	if (GSTunnel.GetOtherTunnelEnd(from) == to) return GSTunnel.BuildTunnel(GSVehicle.VT_RAIL, from);
	local bridges = GSBridgeList_Length(GSMap.DistanceManhattan(from, to) + 1);
	bridges.Valuate(GSBridge.GetMaxSpeed);
	bridges.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
	return GSBridge.BuildBridge(GSVehicle.VT_RAIL, bridges.Begin(), from, to);
}

function BuildRailPath(path) {
	for (local index = 1; index < path.len() - 1; index++) {
		local previous = path[index - 1];
		local tile = path[index];
		local next = path[index + 1];
		if (GSMap.DistanceManhattan(tile, next) > 1) {
			Attempt("bridge or tunnel", tile, function () : (tile, next) { return BuildRailCrossing(tile, next); });
			continue;
		}
		if (GSMap.DistanceManhattan(previous, tile) > 1) continue;
		Attempt("track", tile, function () : (previous, tile, next) { return GSRail.BuildRail(previous, tile, next); });
	}
}

function BuildRailWorks(plan) {
	foreach (site in [plan.source, plan.destination]) {
		Attempt("station", site.station, function () : (site) {
			return GSRail.BuildRailStation(site.station, site.axis, 1, site.length, GSStation.STATION_NEW);
		});
	}
	Attempt("depot", plan.source.depot, function () : (plan) { return GSRail.BuildRailDepot(plan.source.depot, plan.source.depot_front); });
	BuildRailPath(plan.path);
}

function EstimateRailWorks(plan) {
	local test = GSTestMode();
	local costs = GSAccounting();
	BuildRailWorks(plan);
	return costs.GetCosts();
}

function BestRailType() {
	local rail_types = GSRailTypeList();
	rail_types.Valuate(GSRail.IsRailTypeAvailable);
	rail_types.KeepValue(1);
	if (rail_types.IsEmpty()) Fail("no_rail_type", "No rail type is available to this company yet");
	return rail_types.Begin();
}

function BestEngine(candidates, rank) {
	candidates.Valuate(rank);
	candidates.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
	return candidates.Begin();
}

function TrainEngines(rail_type, cargo) {
	local locomotives = GSEngineList(GSVehicle.VT_RAIL);
	locomotives.Valuate(GSEngine.IsBuildable);
	locomotives.KeepValue(1);
	local wagons = GSList();
	wagons.AddList(locomotives);
	locomotives.Valuate(GSEngine.IsWagon);
	locomotives.KeepValue(0);
	locomotives.Valuate(GSEngine.HasPowerOnRail, rail_type);
	locomotives.KeepValue(1);
	wagons.Valuate(GSEngine.IsWagon);
	wagons.KeepValue(1);
	wagons.Valuate(GSEngine.CanRunOnRail, rail_type);
	wagons.KeepValue(1);
	wagons.Valuate(GSEngine.CanRefitCargo, cargo);
	wagons.KeepValue(1);
	if (locomotives.IsEmpty()) Fail("no_vehicle", "No locomotive can run on the available rail yet");
	if (wagons.IsEmpty()) Fail("no_vehicle", "No wagon can carry " + GSCargo.GetCargoLabel(cargo) + " yet");
	return {
		locomotive = BestEngine(locomotives, function (engine) { return GSEngine.GetMaxSpeed(engine) * 1000 + GSEngine.GetPower(engine); }),
		wagon = BestEngine(wagons, GSEngine.GetCapacity),
	};
}

function TrainFits(train, platform_length) {
	return GSVehicle.GetLength(train) <= platform_length * TILE_LENGTH_UNITS;
}

function WagonCount(train) {
	return GSVehicle.GetNumWagons(train) - 1;
}

function FitWagons(train, route) {
	while (WagonCount(train) > route.wagons) GSVehicle.SellWagon(train, WagonCount(train));
	while (WagonCount(train) < route.wagons && TrainFits(train, route.platform_length)) {
		local wagon = RequireVehicle(GSVehicle.BuildVehicleWithRefit(route.depot, route.wagon, route.cargo), GSEngine.GetName(route.wagon));
		if (!GSVehicle.MoveWagon(wagon, 0, train, WagonCount(train))) {
			GSVehicle.SellVehicle(wagon);
			Fail("build_failed", "Could not attach a wagon to the train: " + GSError.GetLastErrorString());
		}
	}
	if (!TrainFits(train, route.platform_length)) GSVehicle.SellWagon(train, WagonCount(train));
}

function BuyTrain(route) {
	local train = RequireVehicle(GSVehicle.BuildVehicle(route.depot, route.locomotive), GSEngine.GetName(route.locomotive));
	FitWagons(train, route);
	GSOrder.AppendOrder(train, route.source_station, GSOrder.OF_NON_STOP_INTERMEDIATE | GSOrder.OF_FULL_LOAD_ANY);
	GSOrder.AppendOrder(train, route.destination_station, GSOrder.OF_NON_STOP_INTERMEDIATE);
	GSVehicle.StartStopVehicle(train);
	return train;
}

function ConnectIndustriesByRail(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	local book = CompanyBook(state, company);
	local source = RequireIndustry(args.source);
	local destination = RequireIndustry(args.destination);
	local cargo = CargoByLabel(args.cargo);
	RequireCargoFlow(source, destination, cargo, args.cargo);
	local rail_type = BestRailType();
	GSRail.SetCurrentRailType(rail_type);
	local engines = TrainEngines(rail_type, cargo);
	local source_site = RailSite(source, "source", GSIndustry.GetLocation(destination), cargo, args.platform_length);
	local destination_site = RailSite(destination, "destination", GSIndustry.GetLocation(source), cargo, args.platform_length);
	local plan = { source = source_site, destination = destination_site, path = FindRailPath(source_site, destination_site) };
	local estimate = EstimateRailWorks(plan) + GSEngine.GetPrice(engines.locomotive) + GSEngine.GetPrice(engines.wagon) * args.wagons;
	local cash = GSCompany.GetBankBalance(company);
	local summary = {
		name = GSIndustry.GetName(source) + " - " + GSIndustry.GetName(destination),
		estimated_cost = estimate,
		track_tiles = plan.path.len(),
		source_station = TilePoint(source_site.station),
		destination_station = TilePoint(destination_site.station),
		locomotive = GSEngine.GetName(engines.locomotive),
		wagon = GSEngine.GetName(engines.wagon),
		wagon_capacity = GSEngine.GetCapacity(engines.wagon),
		platform_length = args.platform_length,
		wagons_requested = args.wagons,
	};
	if (args.dry_run) {
		summary.cash <- cash;
		summary.affordable <- estimate <= cash;
		return summary;
	}
	if (estimate > cash) {
		Fail("insufficient_funds", "The line costs about " + estimate + " and the company has " + cash + ". Raise the loan with set_loan or pick industries closer together");
	}
	local route = {
		id = book.next_route_id,
		kind = "train",
		name = summary.name,
		cargo = cargo,
		source_station = source_site.station,
		destination_station = destination_site.station,
		depot = source_site.depot,
		platform_length = args.platform_length,
		wagons = args.wagons,
		locomotive = engines.locomotive,
		wagon = engines.wagon,
	};
	local costs = GSAccounting();
	try {
		BuildRailWorks(plan);
		local train = BuyTrain(route);
		summary.wagons <- WagonCount(train);
	} catch (failure) {
		if (typeof failure == "table") failure.message += ". Money spent before the failure: " + costs.GetCosts();
		throw failure;
	}
	book.next_route_id++;
	book.routes.append(route);
	summary.route <- route.id;
	summary.spent <- costs.GetCosts();
	summary.cash <- GSCompany.GetBankBalance(company);
	return summary;
}

function SetWagons(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	local route = FindRoute(CompanyBook(state, company), args.route);
	if (route.kind != "train") Fail("not_a_train_line", "Route " + route.id + " is a " + route.kind + " route");
	local trains = RouteVehicles(route);
	if (trains.IsEmpty()) Fail("no_train", "Route " + route.id + " has no train");
	local train = trains.Begin();
	route.wagons <- args.wagons;
	foreach (resize in state.resizing) {
		if (resize.route == route.id) return { route = route.id, wagons = args.wagons, status = "already going to the depot" };
	}
	if (!GSVehicle.IsStoppedInDepot(train) && !GSVehicle.SendVehicleToDepot(train)) {
		Fail("depot_unreachable", "The train cannot go to its depot: " + GSError.GetLastErrorString());
	}
	state.resizing.append({ company = company, route = route.id, train = train });
	return { route = route.id, wagons = args.wagons, wagons_now = WagonCount(train), status = "going to the depot; the wagons change there and the train restarts" };
}

function ResizeParkedTrains(state) {
	local waiting = [];
	foreach (resize in state.resizing) {
		local mode = GSCompanyMode(resize.company);
		if (!GSVehicle.IsValidVehicle(resize.train)) continue;
		if (!GSVehicle.IsStoppedInDepot(resize.train)) {
			waiting.append(resize);
			continue;
		}
		try {
			FitWagons(resize.train, FindRoute(CompanyBook(state, resize.company), resize.route));
		} catch (failure) {
			GSLog.Error("Resizing train " + resize.train + " failed: " + (typeof failure == "table" ? failure.message : failure));
		}
		GSVehicle.StartStopVehicle(resize.train);
	}
	state.resizing = waiting;
}
