class ClaudeCompanyInfo extends AIInfo {
	function GetAuthor()      { return "openttd-claude"; }
	function GetName()        { return "ClaudeCompany"; }
	function GetDescription() { return "Holds a company slot and does nothing, so the Claude Bridge game script can act for it"; }
	function GetVersion()     { return 1; }
	function GetDate()        { return "2026-12-08"; }
	function CreateInstance() { return "ClaudeCompany"; }
	function GetShortName()   { return "CLCO"; }
	function GetAPIVersion()  { return "16"; }
}

RegisterAI(ClaudeCompanyInfo());
