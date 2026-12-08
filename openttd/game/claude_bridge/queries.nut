function CurrentDate() {
	local date = GSDate.GetCurrentDate();
	return { year = GSDate.GetYear(date), month = GSDate.GetMonth(date), day = GSDate.GetDayOfMonth(date) };
}

function Ping(args, state) {
	return { tick = GSController.GetTick(), date = CurrentDate() };
}

function GetCompany(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	return {
		company = company,
		name = GSCompany.GetName(company),
		cash = GSCompany.GetBankBalance(company),
		loan = GSCompany.GetLoanAmount(),
		max_loan = GSCompany.GetMaxLoanAmount(),
		loan_step = GSCompany.GetLoanInterval(),
		income_this_quarter = GSCompany.GetQuarterlyIncome(company, GSCompany.CURRENT_QUARTER),
		expenses_this_quarter = GSCompany.GetQuarterlyExpenses(company, GSCompany.CURRENT_QUARTER),
		vehicles = GSVehicleList().Count(),
		date = CurrentDate(),
	};
}

function SetLoan(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	if (!GSCompany.SetLoanAmount(args.amount)) {
		Fail("loan_refused", "The loan must be a multiple of " + GSCompany.GetLoanInterval() + " up to " + GSCompany.GetMaxLoanAmount()
			+ ", and lowering it needs the cash to repay: " + GSError.GetLastErrorString());
	}
	return GetCompany(args, state);
}

function ListTowns(args, state) {
	local towns = GSTownList();
	towns.Valuate(GSTown.GetPopulation);
	towns.Sort(GSList.SORT_BY_VALUE, GSList.SORT_DESCENDING);
	towns.KeepTop(args.limit);
	return Collect(towns, function (town) {
		return {
			id = town,
			name = GSTown.GetName(town),
			population = GSTown.GetPopulation(town),
			location = TilePoint(GSTown.GetLocation(town)),
		};
	});
}

function ListIndustries(args, state) {
	return Collect(GSIndustryList(), function (industry) {
		local industry_type = GSIndustry.GetIndustryType(industry);
		return {
			id = industry,
			name = GSIndustry.GetName(industry),
			location = TilePoint(GSIndustry.GetLocation(industry)),
			produces = Collect(GSIndustryType.GetProducedCargo(industry_type), function (cargo) : (industry) {
				return {
					cargo = GSCargo.GetCargoLabel(cargo),
					last_month_production = GSIndustry.GetLastMonthProduction(industry, cargo),
					last_month_transported = GSIndustry.GetLastMonthTransported(industry, cargo),
					percent_transported = GSIndustry.GetLastMonthTransportedPercentage(industry, cargo),
				};
			}),
			accepts = Collect(GSIndustryType.GetAcceptedCargo(industry_type), GSCargo.GetCargoLabel),
		};
	});
}

/* OpenTTD takes 1/256 off a vehicle part's value every 8 days of its age; inflation is off, so the price is what was paid. */
function AgedPrice(price, age_days) {
	local value = price;
	for (local step = 0; step < age_days / 8; step++) value -= value >> 8;
	return value;
}

/* The script API only gives the front part's value, so the other parts of a train are rebuilt from price and age. */
function VehicleWorth(vehicle) {
	local worth = GSVehicle.GetCurrentValue(vehicle);
	if (GSVehicle.GetVehicleType(vehicle) != GSVehicle.VT_RAIL) return worth;
	for (local part = 1; part < GSVehicle.GetNumWagons(vehicle); part++) {
		worth += AgedPrice(GSEngine.GetPrice(GSVehicle.GetWagonEngineType(vehicle, part)), GSVehicle.GetWagonAge(vehicle, part));
	}
	return worth;
}

function NetWorth(company) {
	local mode = GSCompanyMode(company);
	local worth = GSCompany.GetBankBalance(company) - GSCompany.GetLoanAmount();
	foreach (vehicle, _ in GSVehicleList()) worth += VehicleWorth(vehicle);
	return worth;
}

function ListCompanies(args, state) {
	local rows = [];
	for (local company = GSCompany.COMPANY_FIRST; company < GSCompany.COMPANY_LAST; company++) {
		if (GSCompany.ResolveCompanyID(company) == GSCompany.COMPANY_INVALID) continue;
		rows.append({
			net_worth = NetWorth(company),
			company = company,
			name = GSCompany.GetName(company),
			value = GSCompany.GetQuarterlyCompanyValue(company, GSCompany.CURRENT_QUARTER),
			value_last_quarter = GSCompany.GetQuarterlyCompanyValue(company, GSCompany.CURRENT_QUARTER + 1),
			performance_last_quarter = GSCompany.GetQuarterlyPerformanceRating(company, GSCompany.CURRENT_QUARTER + 1),
			cash = GSCompany.GetBankBalance(company),
		});
	}
	return rows;
}

function NameCompany(args, state) {
	local company = RequireCompany(args);
	local mode = GSCompanyMode(company);
	if (!GSCompany.SetName(args.name)) Fail("name_refused", "OpenTTD refused the company name: " + GSError.GetLastErrorString());
	state.companies[company.tostring()] <- { routes = [], next_route_id = 1 };
	return { company = args.company, name = args.name };
}
