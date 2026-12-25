extends RefCounted
## Local sidecar. Never read another profile's reports or include them in export.

static func path_for(path: String) -> String:
	if path == "user://gravelight_profile.json" and DisplayServer.get_name() == "headless":
		return ""
	return path.get_basename()+".history.json" if path.begins_with("user://") and path.ends_with(".json") else ""


static func read(path: String) -> Array:
	var file := path_for(path)
	var out := []
	if file == "" or not FileAccess.file_exists(file):
		return out
	var data: Variant = JSON.parse_string(FileAccess.get_file_as_string(file))
	if data is Dictionary and data.get("matches") is Array:
		for row in data.matches:
			if row is Dictionary and row.get("id") is String:
				out.append(row)
	return out


static func write_own(path: String,rec: Dictionary) -> bool:
	var file := path_for(path)
	if file == "" or rec.get("id","") == "":
		return false
	var cfg: Dictionary = GLData.load_json("res://data/gravelight/service_record.json").history
	var item := rec.duplicate(true)
	for key in ["summaries","players","ledger","awards","news"]:
		if JSON.stringify(item).to_utf8_buffer().size() <= int(cfg.record_max_bytes):
			break
		item.erase(key)
	if JSON.stringify(item).to_utf8_buffer().size() > int(cfg.record_max_bytes):
		return false
	var matches := [item]
	for old in read(path):
		if old.id != item.id and matches.size() < int(cfg.keep):
			matches.append(old)
	var tmp := file+".tmp"
	var handle := FileAccess.open(tmp,FileAccess.WRITE)
	if handle == null:
		return false
	handle.store_string(JSON.stringify({"v":1,"matches":matches}))
	handle.flush()
	var ok := handle.get_error() == OK
	handle.close()
	return ok and DirAccess.rename_absolute(ProjectSettings.globalize_path(tmp), ProjectSettings.globalize_path(file)) == OK
