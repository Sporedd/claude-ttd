class ClaudeBridgeInfo extends GSInfo {
	function GetAuthor()      { return "openttd-claude"; }
	function GetName()        { return "ClaudeBridge"; }
	function GetDescription() { return "Runs commands for one company on request of an admin port client"; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-12-08"; }
	function CreateInstance() { return "ClaudeBridge"; }
	function GetShortName()   { return "CLBR"; }
	function GetAPIVersion()  { return "16"; }
}

RegisterGS(ClaudeBridgeInfo());
