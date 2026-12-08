function PassengerCargo() {
	local cargos = GSCargoList();
	for (local cargo = cargos.Begin(); !cargos.IsEnd(); cargo = cargos.Next()) {
		if (GSCargo.HasCargoClass(cargo, GSCargo.CC_PASSENGERS)) return cargo;
	}
	Fail("no_passenger_cargo", "This game has no passenger cargo");
}

function CargoByLabel(label) {
	local cargos = GSCargoList();
	for (local cargo = cargos.Begin(); !cargos.IsEnd(); cargo = cargos.Next()) {
		if (GSCargo.GetCargoLabel(cargo) == label) return cargo;
	}
	Fail("unknown_cargo", "No cargo has the label " + label + ". list_industries shows the labels in use");
}

function BestRoadEngine(cargo) {
	local engines = GSEngineList(GSVehicle.VT_ROAD);
	engines.Valuate(GSEngine.IsBuildable);
	engines.KeepValue(1);
	engines.Valuate(GSEngine.GetRoadType);
	engines.KeepValue(GSRoad.ROADTYPE_ROAD);
	engines.Valuate(GSEngine.CanRefitCargo, cargo);
	engines.KeepValue(1);
	if (engines.IsEmpty()) Fail("no_vehicle", "No road vehicle can carry " + GSCargo.GetCargoLabel(cargo) + " yet");
	engines.Valuate(function (engine) { return GSEngine.GetCapacity(engine) * GSEngine.GetMaxSpeed(engine); });
	engines.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
	return engines.Begin();
}

function RouteVehicles(route) {
	return GSVehicleList_Station(GSStation.GetStationID(route.source_station));
}

function FindRoute(book, id) {
	foreach (route in book.routes) {
		if (route.id == id) return route;
	}
	Fail("unknown_route", "No route has id " + id + ". list_routes shows the routes");
}

function RequireVehicle(vehicle, what) {
	if (!GSVehicle.IsValidVehicle(vehicle)) Fail("vehicle_failed", "Could not buy " + what + ": " + GSError.GetLastErrorString());
	return vehicle;
}

function BuyFirstVehicle(route, engine) {
	local vehicle = RequireVehicle(GSVehicle.BuildVehicleWithRefit(route.depot, engine, route.cargo), GSEngine.GetName(engine));
	local loading = route.kind == "truck" ? GSOrder.OF_FULL_LOAD_ANY : GSOrder.OF_NONE;
	GSOrder.AppendOrder(vehicle, route.source_station, GSOrder.OF_NON_STOP_INTERMEDIATE | loading);
	GSOrder.AppendOrder(vehicle, route.destination_station, GSOrder.OF_NON_STOP_INTERMEDIATE);
	return vehicle;
}

function BuyRouteVehicles(route, count) {
	for (local bought = 0; bought < count; bought++) {
		local running = RouteVehicles(route);
		local vehicle = running.IsEmpty()
			? BuyFirstVehicle(route, BestRoadEngine(route.cargo))
			: RequireVehicle(GSVehicle.CloneVehicle(route.depot, running.Begin(), true), "a copy of a vehicle on the route");
		GSVehicle.StartStopVehicle(vehicle);
	}
}

function OpenRoute(book, args, company, draft) {
	local plan = PlanRoute(draft.source, draft.destination);
	local engine = BestRoadEngine(draft.cargo);
	local estimate = EstimateRouteWorks(plan, draft.vehicle_type) + GSEngine.GetPrice(engine) * args.vehicles;
	local cash = GSCompany.GetBankBalance(company);
	local summary = {
		name = draft.name,
		estimated_cost = estimate,
		road_tiles = plan.path.len(),
		vehicle = GSEngine.GetName(engine),
		vehicle_capacity = GSEngine.GetCapacity(engine),
		vehicles = args.vehicles,
	};
	if (args.dry_run) {
		summary.cash <- cash;
		summary.affordable <- estimate <= cash;
		return summary;
	}
	if (estimate > cash) {
		Fail("insufficient_funds", "The route costs about " + estimate + " and the company has " + cash + ". Raise the loan with set_loan or pick places closer together");
	}
	local route = {
		id = book.next_route_id,
		kind = draft.kind,
		name = draft.name,
		cargo = draft.cargo,
		source_station = plan.source.station,
		destination_station = plan.destination.station,
		depot = plan.depot.depot,
	};
	local costs = GSAccounting();
	try {
		BuildRouteWorks(plan, draft.vehicle_type);
		BuyRouteVehicles(route, args.vehicles);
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

function RequireTown(town) {
	if (!GSTown.IsValidTown(town)) Fail("unknown_town", "No town has id " + town + ". list_towns shows the towns");
	return town;
}

function RequireIndustry(industry) {
	if (!GSIndustry.IsValidIndustry(industry)) Fail("unknown_industry", "No industry has id " + industry + ". list_industries shows the industries");
	return industry;
}

function RequireCargoFlow(source, destination, cargo, label) {
	if (!GSIndustryType.GetProducedCargo(GSIndustry.GetIndustryType(source)).HasItem(cargo)) {
		Fail("cargo_not_produced", GSIndustry.GetName(source) + " does not produce " + label);
	}
	if (!GSIndustryType.GetAcceptedCargo(GSIndustry.GetIndustryType(destination)).HasItem(cargo)) {
		Fail("cargo_not_accepted", GSIndustry.GetName(destination) + " does not accept " + label);
	}
}

function ConnectTowns(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	GSRoad.SetCurrentRoadType(GSRoad.ROADTYPE_ROAD);
	local town_a = RequireTown(args.town_a);
	local town_b = RequireTown(args.town_b);
	if (town_a == town_b) Fail("same_town", "A route needs two different towns");
	/* Squirrel runs "return f()" as a tail call, which releases the company mode local before f runs. */
	local summary = OpenRoute(CompanyBook(state, company), args, company, {
		kind = "bus",
		name = GSTown.GetName(town_a) + " - " + GSTown.GetName(town_b),
		cargo = PassengerCargo(),
		vehicle_type = GSRoad.ROADVEHTYPE_BUS,
		source = TownSite(town_a, GSTown.GetLocation(town_b), GSRoad.ROADVEHTYPE_BUS),
		destination = TownSite(town_b, GSTown.GetLocation(town_a), GSRoad.ROADVEHTYPE_BUS),
	});
	return summary;
}

function ConnectIndustries(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	GSRoad.SetCurrentRoadType(GSRoad.ROADTYPE_ROAD);
	local source = RequireIndustry(args.source);
	local destination = RequireIndustry(args.destination);
	local cargo = CargoByLabel(args.cargo);
	RequireCargoFlow(source, destination, cargo, args.cargo);
	local vehicle_type = GSRoad.GetRoadVehicleTypeForCargo(cargo);
	local summary = OpenRoute(CompanyBook(state, company), args, company, {
		kind = "truck",
		name = GSIndustry.GetName(source) + " - " + GSIndustry.GetName(destination),
		cargo = cargo,
		vehicle_type = vehicle_type,
		source = IndustrySite(source, "source", GSIndustry.GetLocation(destination), vehicle_type),
		destination = IndustrySite(destination, "destination", GSIndustry.GetLocation(source), vehicle_type),
	});
	return summary;
}

function DescribeRoute(route) {
	local station = GSStation.GetStationID(route.source_station);
	local vehicles = RouteVehicles(route);
	local described = {
		id = route.id,
		kind = route.kind,
		name = route.name,
		cargo = GSCargo.GetCargoLabel(route.cargo),
		vehicles = vehicles.Count(),
		profit_this_year = SumOver(vehicles, GSVehicle.GetProfitThisYear),
		profit_last_year = SumOver(vehicles, GSVehicle.GetProfitLastYear),
		waiting_at_source = GSStation.GetCargoWaiting(station, route.cargo),
		rating_at_source = GSStation.HasCargoRating(station, route.cargo) ? GSStation.GetCargoRating(station, route.cargo) : null,
	};
	if (route.kind == "train" && !vehicles.IsEmpty()) described.wagons <- WagonCount(vehicles.Begin());
	return described;
}

function ListRoutes(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	local rows = [];
	foreach (route in CompanyBook(state, company).routes) rows.append(DescribeRoute(route));
	return rows;
}

function AddVehicles(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	local route = FindRoute(CompanyBook(state, company), args.route);
	if (route.kind == "train") Fail("single_track", "Train lines are single track without signals, so a second train would crash into the first");
	local running = RouteVehicles(route);
	local engine = running.IsEmpty() ? BestRoadEngine(route.cargo) : GSVehicle.GetEngineType(running.Begin());
	local price = GSEngine.GetPrice(engine) * args.count;
	local cash = GSCompany.GetBankBalance(company);
	if (price > cash) Fail("insufficient_funds", args.count + " vehicles cost about " + price + " and the company has " + cash);
	local costs = GSAccounting();
	BuyRouteVehicles(route, args.count);
	return { route = route.id, vehicles = RouteVehicles(route).Count(), spent = costs.GetCosts(), cash = GSCompany.GetBankBalance(company) };
}

function IsBeingSold(state, vehicle) {
	foreach (sale in state.selling) {
		if (sale.vehicle == vehicle) return true;
	}
	return false;
}

function RemoveVehicles(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	local route = FindRoute(CompanyBook(state, company), args.route);
	local running = RouteVehicles(route);
	local sent = 0;
	for (local vehicle = running.Begin(); !running.IsEnd() && sent < args.count; vehicle = running.Next()) {
		if (IsBeingSold(state, vehicle) || !GSVehicle.SendVehicleToDepot(vehicle)) continue;
		state.selling.append({ company = company, vehicle = vehicle });
		sent++;
	}
	return { route = route.id, sent_to_depot_for_sale = sent, vehicles_before = running.Count() };
}

function SellParkedVehicles(state) {
	local waiting = [];
	foreach (sale in state.selling) {
		local mode = GSCompanyMode(sale.company);
		if (!GSVehicle.IsValidVehicle(sale.vehicle)) continue;
		if (GSVehicle.IsStoppedInDepot(sale.vehicle) && GSVehicle.SellVehicle(sale.vehicle)) continue;
		waiting.append(sale);
	}
	state.selling = waiting;
}
