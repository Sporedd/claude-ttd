const AREA_MAX_SIDE = 24;
const ORDER_LIMIT = 16;
const RAIL_TILE_LIMIT = 128;

function PointTile(point) {
	if (typeof point != "table" || !("x" in point) || !("y" in point)) Fail("bad_point", "A tile must be given as {x, y}");
	local tile = GSMap.GetTileIndex(point.x, point.y);
	if (!GSMap.IsValidTile(tile)) Fail("bad_point", "Tile " + point.x + "," + point.y + " is outside the map");
	return tile;
}

function ErrorHint(error) {
	if (error == GSError.ERR_AREA_NOT_CLEAR) return " Hint: something stands there; inspect_area shows it, demolish can clear it.";
	if (error == GSError.ERR_FLAT_LAND_REQUIRED) return " Hint: the tile is sloped; pick a flat tile or level it.";
	if (error == GSError.ERR_LAND_SLOPED_WRONG) return " Hint: the slope does not fit this piece; try another tile or direction.";
	if (error == GSError.ERR_LOCAL_AUTHORITY_REFUSES) return " Hint: the town rating is too low; build away from this town for a while.";
	if (error == GSError.ERR_NOT_ENOUGH_CASH) return " Hint: raise the loan with set_loan.";
	if (error == GSRoad.ERR_ROAD_DRIVE_THROUGH_WRONG_DIRECTION) return " Hint: a drive-through stop needs a straight road with no junction, and front must lie along that road.";
	return "";
}

/* Opens its own company mode: a caller's mode object would already be released if the caller ended in "return Act(...)". */
function Act(args, what, action) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	GSRoad.SetCurrentRoadType(GSRoad.ROADTYPE_ROAD);
	GSRail.SetCurrentRailType(BestRailType());
	local dry_run = "dry_run" in args && args.dry_run;
	local test = dry_run ? GSTestMode() : null;
	local costs = GSAccounting();
	local result = action();
	if (result == false) {
		local error = GSError.GetLastError();
		Fail("build_failed", "Could not " + what + ": " + GSError.GetLastErrorString() + "." + ErrorHint(error));
	}
	local reply = { done = what, cost = costs.GetCosts(), dry_run = dry_run, cash = GSCompany.GetBankBalance(company) };
	if (typeof result == "table") {
		foreach (key, value in result) reply[key] <- value;
	}
	return reply;
}

function RequireOwnVehicle(args) {
	local company = RequireCompany(args);
	local vehicle = args.vehicle;
	if (!GSVehicle.IsValidVehicle(vehicle) || GSVehicle.GetOwner(vehicle) != company) {
		Fail("unknown_vehicle", "Vehicle " + vehicle + " does not exist or belongs to another company. list_vehicles shows yours");
	}
	return vehicle;
}

function TileCode(tile, company) {
	if (GSTile.IsWaterTile(tile)) return "~";
	if (GSTile.IsStationTile(tile)) return "S";
	if (GSRoad.IsRoadDepotTile(tile) || GSRail.IsRailDepotTile(tile)) return "D";
	if (GSBridge.IsBridgeTile(tile) || GSTunnel.IsTunnelTile(tile)) return "B";
	if (GSRail.IsLevelCrossingTile(tile)) return "X";
	if (GSRail.IsRailTile(tile)) return "+";
	if (GSRoad.IsRoadTile(tile)) return "=";
	if (GSTile.IsHouseTile(tile)) return "#";
	if (GSIndustry.IsValidIndustry(GSIndustry.GetIndustryID(tile))) return "I";
	if (GSTile.IsBuildable(tile)) return GSTile.GetSlope(tile) == GSTile.SLOPE_FLAT ? "." : ",";
	return "^";
}

function OwnerCode(tile, company) {
	local owner = GSTile.GetOwner(tile);
	if (owner == company) return "m";
	if (owner == GSCompany.COMPANY_INVALID) return "-";
	return "o";
}

function HeightCode(tile) {
	local height = GSTile.GetMinHeight(tile);
	return height < 10 ? height.tostring() : (65 + min(height - 10, 25)).tochar();
}

function InspectArea(args, state) {
	local company = RequireCompany(args);
	local width = min(max(args.width, 1), AREA_MAX_SIDE);
	local height = min(max(args.height, 1), AREA_MAX_SIDE);
	local origin = PointTile(args.from);
	local x0 = GSMap.GetTileX(origin);
	local y0 = GSMap.GetTileY(origin);
	local rows = { terrain = [], owner = [], height = [] };
	for (local y = y0; y < y0 + height && y < GSMap.GetMapSizeY(); y++) {
		local terrain = "";
		local owner = "";
		local heights = "";
		for (local x = x0; x < x0 + width && x < GSMap.GetMapSizeX(); x++) {
			local tile = GSMap.GetTileIndex(x, y);
			terrain += TileCode(tile, company);
			owner += OwnerCode(tile, company);
			heights += HeightCode(tile);
		}
		rows.terrain.append(terrain);
		rows.owner.append(owner);
		rows.height.append(heights);
	}
	rows.from <- { x = x0, y = y0 };
	return rows;
}

function ListEngines(args, state) {
	local mode = GSCompanyMode(RequireCompany(args));
	local rail_vehicles = args.vehicle_type == "rail";
	local engines = GSEngineList(rail_vehicles ? GSVehicle.VT_RAIL : GSVehicle.VT_ROAD);
	engines.Valuate(GSEngine.IsBuildable);
	engines.KeepValue(1);
	return Collect(engines, function (engine) : (rail_vehicles) {
		local row = {
			id = engine,
			name = GSEngine.GetName(engine),
			cargo = GSCargo.GetCargoLabel(GSEngine.GetCargoType(engine)),
			capacity = GSEngine.GetCapacity(engine),
			max_speed = GSEngine.GetMaxSpeed(engine),
			price = GSEngine.GetPrice(engine),
			running_cost = GSEngine.GetRunningCost(engine),
			reliability = GSEngine.GetReliability(engine),
			max_age_days = GSEngine.GetMaxAge(engine),
		};
		if (rail_vehicles) {
			row.is_wagon <- GSEngine.IsWagon(engine);
			row.power <- GSEngine.GetPower(engine);
		}
		return row;
	});
}

function BuildRoadLine(args, state) {
	local from = PointTile(args.from);
	local to = PointTile(args.to);
	local result = Act(args, "build road from " + PointText(from) + " to " + PointText(to), function () : (from, to) { return GSRoad.BuildRoad(from, to); });
	return result;
}

/* Town roads are shared by every team, so a team may only remove road it built itself. */
function RequireOwnRoad(args, tile) {
	local company = RequireCompany(args);
	if (GSRoad.HasRoadType(tile, GSRoad.ROADTYPE_ROAD) && GSTile.GetOwner(tile) != company) {
		Fail("not_your_road", "The road at " + PointText(tile) + " belongs to a town or another company; you may only remove your own road");
	}
}

function RemoveRoadLine(args, state) {
	local from = PointTile(args.from);
	local to = PointTile(args.to);
	local dx = GSMap.GetTileX(to) - GSMap.GetTileX(from);
	local dy = GSMap.GetTileY(to) - GSMap.GetTileY(from);
	if (dx != 0 && dy != 0) Fail("bad_line", "from and to must lie on the same row or column");
	local length = abs(dx + dy);
	local step = length == 0 ? 0 : dx / length + dy / length * GSMap.GetMapSizeX();
	for (local i = 0; i <= length; i++) RequireOwnRoad(args, from + step * i);
	local result = Act(args, "remove road from " + PointText(from) + " to " + PointText(to), function () : (from, to) { return GSRoad.RemoveRoad(from, to); });
	return result;
}

function BuildRailTiles(args, state) {
	if (args.tiles.len() < 3 || args.tiles.len() > RAIL_TILE_LIMIT) Fail("bad_path", "Give 3 to " + RAIL_TILE_LIMIT + " neighbouring tiles");
	local tiles = [];
	foreach (point in args.tiles) tiles.append(PointTile(point));
	local result = Act(args, "build rail along " + tiles.len() + " tiles", function () : (tiles) {
		for (local index = 1; index < tiles.len() - 1; index++) {
			if (GSMap.DistanceManhattan(tiles[index - 1], tiles[index]) != 1 || GSMap.DistanceManhattan(tiles[index], tiles[index + 1]) != 1) {
				Fail("bad_path", "Tiles " + (index - 1) + " to " + (index + 1) + " are not neighbours; use build_bridge or build_tunnel for gaps");
			}
			if (!GSRail.BuildRail(tiles[index - 1], tiles[index], tiles[index + 1]) && GSError.GetLastError() != GSError.ERR_ALREADY_BUILT) {
				Fail("build_failed", "Could not build rail at " + PointText(tiles[index]) + ": " + GSError.GetLastErrorString() + "." + ErrorHint(GSError.GetLastError()));
			}
		}
		return true;
	});
	return result;
}

function BuildBridgeOrTunnel(args, state) {
	local from = PointTile(args.from);
	local vehicle_type = args.transport == "rail" ? GSVehicle.VT_RAIL : GSVehicle.VT_ROAD;
	if (args.kind == "tunnel") {
		local result = Act(args, "build tunnel from " + PointText(from), function () : (from, vehicle_type) {
			if (!GSTunnel.BuildTunnel(vehicle_type, from)) return false;
			return { other_end = TilePoint(GSTunnel.GetOtherTunnelEnd(from)) };
		});
		return result;
	}
	local to = PointTile(args.to);
	local result = Act(args, "build bridge from " + PointText(from) + " to " + PointText(to), function () : (from, to, vehicle_type) {
		local bridges = GSBridgeList_Length(GSMap.DistanceManhattan(from, to) + 1);
		if (bridges.IsEmpty()) Fail("no_bridge", "No bridge type spans " + (GSMap.DistanceManhattan(from, to) + 1) + " tiles");
		bridges.Valuate(GSBridge.GetMaxSpeed);
		bridges.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
		return GSBridge.BuildBridge(vehicle_type, bridges.Begin(), from, to);
	});
	return result;
}

function BuildRailStationAt(args, state) {
	local tile = PointTile(args.at);
	local axis = args.axis == "x" ? GSRail.RAILTRACK_NE_SW : GSRail.RAILTRACK_NW_SE;
	local station = args.join_adjacent ? GSStation.STATION_JOIN_ADJACENT : GSStation.STATION_NEW;
	local result = Act(args, "build rail station at " + PointText(tile), function () : (tile, axis, station, args) {
		return GSRail.BuildRailStation(tile, axis, args.platforms, args.length, station);
	});
	return result;
}

function BuildRoadStopAt(args, state) {
	local tile = PointTile(args.at);
	local front = PointTile(args.front);
	local vehicle_type = args.kind == "bus" ? GSRoad.ROADVEHTYPE_BUS : GSRoad.ROADVEHTYPE_TRUCK;
	local station = args.join_adjacent ? GSStation.STATION_JOIN_ADJACENT : GSStation.STATION_NEW;
	local result = Act(args, "build " + args.kind + " stop at " + PointText(tile), function () : (tile, front, vehicle_type, station, args) {
		if (args.drive_through) return GSRoad.BuildDriveThroughRoadStation(tile, front, vehicle_type, station);
		return GSRoad.BuildRoadStation(tile, front, vehicle_type, station);
	});
	return result;
}

function BuildDepotAt(args, state) {
	local tile = PointTile(args.at);
	local front = PointTile(args.front);
	local result = Act(args, "build " + args.transport + " depot at " + PointText(tile), function () : (tile, front, args) {
		return args.transport == "rail" ? GSRail.BuildRailDepot(tile, front) : GSRoad.BuildRoadDepot(tile, front);
	});
	return result;
}

function BuildSignalAt(args, state) {
	local tile = PointTile(args.at);
	local front = PointTile(args.front);
	local types = { normal = GSRail.SIGNALTYPE_NORMAL, normal_twoway = GSRail.SIGNALTYPE_NORMAL_TWOWAY, path = GSRail.SIGNALTYPE_PBS, path_oneway = GSRail.SIGNALTYPE_PBS_ONEWAY };
	local signal = types[args.signal];
	local result = Act(args, "build signal at " + PointText(tile), function () : (tile, front, signal) { return GSRail.BuildSignal(tile, front, signal); });
	return result;
}

function DemolishAt(args, state) {
	local tile = PointTile(args.at);
	RequireOwnRoad(args, tile);
	local result = Act(args, "demolish " + PointText(tile), function () : (tile) { return GSTile.DemolishTile(tile); });
	return result;
}

function BuyVehicleAt(args, state) {
	local depot = PointTile(args.depot);
	local mode = GSCompanyMode(RequireCompany(args));
	if (!GSEngine.IsValidEngine(args.engine) || !GSEngine.IsBuildable(args.engine)) {
		Fail("unknown_engine", "Engine " + args.engine + " cannot be bought now. list_engines shows the ones you can");
	}
	local result = Act(args, "buy vehicle " + args.engine, function () : (depot, args) {
		local cargo = "cargo" in args && args.cargo != null ? CargoByLabel(args.cargo) : null;
		local vehicle = cargo == null ? GSVehicle.BuildVehicle(depot, args.engine) : GSVehicle.BuildVehicleWithRefit(depot, args.engine, cargo);
		if (!GSVehicle.IsValidVehicle(vehicle)) return false;
		return { vehicle = vehicle };
	});
	return result;
}

function AttachWagon(args, state) {
	local wagon = RequireOwnVehicle({ company = args.company, vehicle = args.wagon });
	local train = RequireOwnVehicle({ company = args.company, vehicle = args.train });
	local result = Act(args, "attach wagon " + wagon + " to train " + train, function () : (wagon, train) {
		return GSVehicle.MoveWagon(wagon, 0, train, GSVehicle.GetNumWagons(train) - 1);
	});
	return result;
}

function SetOrders(args, state) {
	local vehicle = RequireOwnVehicle(args);
	if (args.orders.len() < 2 || args.orders.len() > ORDER_LIMIT) Fail("bad_orders", "Give 2 to " + ORDER_LIMIT + " orders");
	local stops = [];
	foreach (order in args.orders) stops.append({ tile = PointTile(order), full_load = "full_load" in order && order.full_load });
	local result = Act(args, "set orders of vehicle " + vehicle, function () : (vehicle, stops) {
		while (GSOrder.GetOrderCount(vehicle) > 0) GSOrder.RemoveOrder(vehicle, 0);
		foreach (stop in stops) {
			local flags = GSOrder.OF_NON_STOP_INTERMEDIATE | (stop.full_load ? GSOrder.OF_FULL_LOAD_ANY : GSOrder.OF_NONE);
			if (!GSOrder.AppendOrder(vehicle, stop.tile, flags)) return false;
		}
		return { orders = stops.len() };
	});
	return result;
}

function StartVehicle(args, state) {
	local vehicle = RequireOwnVehicle(args);
	local running = GSVehicle.GetState(vehicle) != GSVehicle.VS_STOPPED && GSVehicle.GetState(vehicle) != GSVehicle.VS_IN_DEPOT;
	if (running == args.running) return { vehicle = vehicle, running = running, changed = false };
	local result = Act(args, (args.running ? "start" : "stop") + " vehicle " + vehicle, function () : (vehicle) { return GSVehicle.StartStopVehicle(vehicle); });
	return result;
}

function CloneVehicleAt(args, state) {
	local vehicle = RequireOwnVehicle(args);
	local depot = PointTile(args.depot);
	local result = Act(args, "clone vehicle " + vehicle, function () : (vehicle, depot, args) {
		local copy = GSVehicle.CloneVehicle(depot, vehicle, args.share_orders);
		if (!GSVehicle.IsValidVehicle(copy)) return false;
		return { vehicle = copy };
	});
	return result;
}

function SellVehicleWhenParked(args, state) {
	local vehicle = RequireOwnVehicle(args);
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	if (!GSVehicle.IsStoppedInDepot(vehicle) && !GSVehicle.SendVehicleToDepot(vehicle)) {
		Fail("depot_unreachable", "Vehicle " + vehicle + " cannot reach a depot: " + GSError.GetLastErrorString());
	}
	if (!IsBeingSold(state, vehicle)) state.selling.append({ company = company, vehicle = vehicle });
	return { vehicle = vehicle, status = "will be sold once stopped in a depot" };
}

function DescribeVehicle(vehicle) {
	local types = {};
	types[GSVehicle.VT_RAIL] <- "train";
	types[GSVehicle.VT_ROAD] <- "road";
	types[GSVehicle.VT_WATER] <- "ship";
	types[GSVehicle.VT_AIR] <- "aircraft";
	local states = ["running", "stopped", "in_depot", "at_station", "broken", "crashed"];
	local state_index = GSVehicle.GetState(vehicle);
	local row = {
		id = vehicle,
		name = GSVehicle.GetName(vehicle),
		type = GSVehicle.IsPrimaryVehicle(vehicle) ? types[GSVehicle.GetVehicleType(vehicle)] : "loose_wagon",
		location = TilePoint(GSVehicle.GetLocation(vehicle)),
		state = state_index < states.len() ? states[state_index] : "unknown",
		profit_this_year = GSVehicle.GetProfitThisYear(vehicle),
		profit_last_year = GSVehicle.GetProfitLastYear(vehicle),
		age_days = GSVehicle.GetAge(vehicle),
		max_age_days = GSVehicle.GetMaxAge(vehicle),
		reliability = GSVehicle.GetReliability(vehicle),
		orders = GSOrder.GetOrderCount(vehicle),
	};
	if (GSVehicle.GetVehicleType(vehicle) == GSVehicle.VT_RAIL) row.parts <- GSVehicle.GetNumWagons(vehicle);
	return row;
}

function ListVehicles(args, state) {
	local mode = GSCompanyMode(RequireCompany(args));
	local rows = Collect(GSVehicleList(), DescribeVehicle);
	return rows;
}
