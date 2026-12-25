extends RefCounted

static func arg_profile(args: PackedStringArray) -> String:
	for arg in args:
		if arg.begins_with("--qa-profile="):
			var name := arg.trim_prefix("--qa-profile=")
			if name.is_empty() or name.length() > 32:
				return ""
			for c in name:
				if not "abcdefghijklmnopqrstuvwxyz0123456789_".contains(c):
					return ""
			return name
	return ""
