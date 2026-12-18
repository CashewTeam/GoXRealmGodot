extends RefCounted

## External test fixtures are local to the VRMLanServer checkout.
static func path(relative: String) -> String:
	var server := OS.get_environment("VRMLAN_SERVER_DIR")
	if server.is_empty():
		server = ProjectSettings.globalize_path("res://").path_join("../VRMLanServer")
	return server.path_join("assets").path_join(relative).simplify_path()
