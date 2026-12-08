class ClaudeBridgeInfo extends GSInfo {
	function GetAuthor()      { return "openttd-claude"; }
	function GetName()        { return "ClaudeBridge"; }
	function GetDescription() { return "Runs commands for one company on request of an admin port client"; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-12-08"; }
	function CreateInstance() { return "ClaudeBridge"; }
	function GetShortName()   { return "CLBR"; }
	function GetAPIVersion()  { return "16"; }

	function GetSettings() {
		AddSetting({
			name = "match_years",
			description = "Years until the match ends, the scores are frozen and the game pauses (0: no end)",
			min_value = 0,
			max_value = 100,
			default_value = 0,
			flags = CONFIG_NONE,
		});
	}
}

RegisterGS(ClaudeBridgeInfo());
