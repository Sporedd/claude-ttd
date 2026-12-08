import("pathfinder.road", "RoadPathFinder", 4);
import("pathfinder.rail", "RailPathFinder", 1);

require("json.nut");
require("support.nut");
require("queries.nut");
require("sites.nut");
require("roadworks.nut");
require("routes.nut");
require("railworks.nut");
require("lowlevel.nut");
require("match.nut");

/* GSAdmin.Send drops a message whose JSON exceeds 1450 bytes. A chunk is sent as a JSON string
 * inside an envelope, so every quote in it doubles in size. */
const REPLY_CHUNK_LENGTH = 600;
const SALE_CHECK_TICKS = 50;

class ClaudeBridge extends GSController {
	commands = null;
	state = null;
	queue = null;

	constructor() {
		this.state = { companies = {}, selling = [], resizing = [] };
		this.queue = [];
		this.commands = {
			ping = Ping,
			get_company = GetCompany,
			list_companies = ListCompanies,
			match_status = MatchStatus,
			set_end_year = SetEndYear,
			name_company = NameCompany,
			set_loan = SetLoan,
			list_towns = ListTowns,
			list_industries = ListIndustries,
			list_routes = ListRoutes,
			connect_towns = ConnectTowns,
			connect_industries = ConnectIndustries,
			connect_industries_by_rail = ConnectIndustriesByRail,
			set_wagons = SetWagons,
			inspect_area = InspectArea,
			list_engines = ListEngines,
			list_vehicles = ListVehicles,
			build_road = BuildRoadLine,
			remove_road = RemoveRoadLine,
			build_rail = BuildRailTiles,
			build_bridge_or_tunnel = BuildBridgeOrTunnel,
			build_rail_station = BuildRailStationAt,
			build_road_stop = BuildRoadStopAt,
			build_depot = BuildDepotAt,
			build_signal = BuildSignalAt,
			demolish = DemolishAt,
			buy_vehicle = BuyVehicleAt,
			attach_wagon = AttachWagon,
			set_orders = SetOrders,
			set_running = StartVehicle,
			clone_vehicle = CloneVehicleAt,
			sell_vehicle = SellVehicleWhenParked,
			add_vehicles = AddVehicles,
			remove_vehicles = RemoveVehicles,
		};
	}
}

function ClaudeBridge::Save() {
	return this.state;
}

function ClaudeBridge::Load(version, data) {
	this.state = data;
	if (!("resizing" in this.state)) this.state.resizing <- [];
	if ("routes" in this.state) {
		local companies = {};
		companies["0"] <- { routes = this.state.routes, next_route_id = this.state.next_route_id };
		this.state.companies <- companies;
		delete this.state.routes;
		delete this.state.next_route_id;
	}
}

function ClaudeBridge::Start() {
	StartMatch(this.state);
	::BRIDGE <- this;
	local last_sale_check = GSController.GetTick();
	while (true) {
		this.ServeReads();
		if (this.queue.len() > 0) this.Answer(this.queue.remove(0));
		EndMatchWhenDue(this.state);
		if (GSController.GetTick() - last_sale_check >= SALE_CHECK_TICKS) {
			last_sale_check = GSController.GetTick();
			SellParkedVehicles(this.state);
			ResizeParkedTrains(this.state);
		}
		if (this.queue.len() == 0) this.Sleep(1);
	}
}

/* Answers read-only requests at once and queues the rest, so reads never wait behind a long build. */
function ClaudeBridge::ServeReads() {
	while (GSEventController.IsEventWaiting()) {
		local event = GSEventController.GetNextEvent();
		if (event.GetEventType() != GSEvent.ET_ADMIN_PORT) continue;
		local request = GSEventAdminPort.Convert(event).GetObject();
		if (typeof request == "table" && "cmd" in request && IsReadOnly(request.cmd)) {
			this.Answer(request);
		} else {
			this.queue.append(request);
		}
	}
}

function ClaudeBridge::Answer(request) {
	if (typeof request != "table" || !("id" in request) || !("cmd" in request)) {
		GSLog.Warning("Ignored an admin port message without id and cmd");
		return;
	}
	this.Reply(request.id, this.Run(request));
}

function ClaudeBridge::Run(request) {
	if (!(request.cmd in this.commands)) {
		return { ok = false, error = { code = "unknown_command", message = "Unknown command " + request.cmd } };
	}
	if ("final_standings" in this.state && !IsAllowedAfterMatch(request.cmd)) {
		return { ok = false, error = { code = "match_over", message = "The match is over; only reading is allowed. match_status shows the final standings" } };
	}
	try {
		return { ok = true, result = this.commands[request.cmd]("args" in request ? request.args : {}, this.state) };
	} catch (failure) {
		local error = typeof failure == "table" ? failure : { code = "script_error", message = failure.tostring() };
		return { ok = false, error = error };
	}
}

function ClaudeBridge::Reply(id, reply) {
	local json = JsonEncode(reply);
	local chunk_count = (json.len() + REPLY_CHUNK_LENGTH - 1) / REPLY_CHUNK_LENGTH;
	for (local seq = 0; seq < chunk_count; seq++) {
		local start = seq * REPLY_CHUNK_LENGTH;
		local end = start + REPLY_CHUNK_LENGTH < json.len() ? start + REPLY_CHUNK_LENGTH : json.len();
		local sent = GSAdmin.Send({ id = id, seq = seq, last = seq == chunk_count - 1, data = json.slice(start, end) });
		if (!sent) GSLog.Error("Could not send chunk " + seq + " of reply " + id);
	}
}
