function CurrentYear() {
	return GSDate.GetYear(GSDate.GetCurrentDate());
}

function StartMatch(state) {
	if ("end_year" in state) return;
	local years = GSController.GetSetting("match_years");
	state.end_year <- years > 0 ? CurrentYear() + years : 0;
}

function Standings() {
	local rows = ListCompanies({}, null);
	rows.sort(function (a, b) { return b.net_worth - a.net_worth; });
	return rows;
}

function EndMatchWhenDue(state) {
	if (state.end_year == 0 || "final_standings" in state || CurrentYear() < state.end_year) return;
	state.final_standings <- Standings();
	GSLog.Info("Match over: " + state.final_standings[0].name + " leads with net worth " + state.final_standings[0].net_worth);
	GSGame.Pause();
}

function IsReadOnly(command) {
	local read_only = {
		ping = true, get_company = true, list_companies = true, match_status = true, list_towns = true,
		list_industries = true, list_routes = true, inspect_area = true, list_engines = true, list_vehicles = true,
	};
	return command in read_only;
}

function IsAllowedAfterMatch(command) {
	return IsReadOnly(command) || command == "set_end_year";
}

function MatchStatus(args, state) {
	local finished = "final_standings" in state;
	return {
		end_year = state.end_year == 0 ? null : state.end_year,
		current_year = CurrentYear(),
		finished = finished,
		standings = finished ? state.final_standings : Standings(),
	};
}

function SetEndYear(args, state) {
	state.end_year <- args.year;
	if ("final_standings" in state) {
		delete state.final_standings;
		GSGame.Unpause();
	}
	local status = MatchStatus(args, state);
	return status;
}
