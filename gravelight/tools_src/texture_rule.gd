class_name TextureRule
extends RefCounted
## T-598: which pictures are surface textures and how they have to be imported, read from
## data/gravelight/texture_presets.json (the rule and its reasons are in that file's _doc). The GUT test
## test_texture_presets and the picture tool probe_texture_sets read it through this; tools/texture_presets.py
## reads the same file and sets the presets.

const PATH: String = "res://data/gravelight/texture_presets.json"
const PICTURES: PackedStringArray = ["png", "jpg", "jpeg", "webp", "tga"]


static func rules() -> Dictionary:
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(PATH))
	return parsed if parsed is Dictionary else {}


## The kind of surface texture ("colour", "normal", "packed") the picture at `rel` (a path under res://, without
## the res://) is, or "": listed by its path, or in one of the rule's folders with a name that is one of a kind's
## words or ends with "_" and the word.
static func kind(r: Dictionary, rel: String) -> String:
	var files: Dictionary = r.get("files", {})
	if files.has(rel):
		return str(files[rel])
	var inside: bool = false
	for folder: String in r.get("folders", []):
		if rel.begins_with(folder.trim_suffix("/") + "/"):
			inside = true
	if not inside:
		return ""
	var stem: String = rel.get_file().get_basename().to_lower()
	var kinds: Dictionary = r.get("kinds", {})
	for k: String in kinds:
		for word: String in kinds[k]:
			if stem == word or stem.ends_with("_" + word):
				return k
	return ""


## What a set's pictures share: the folder and the name without the kind's word ("" when the name is the word).
static func set_key(r: Dictionary, rel: String) -> String:
	var stem: String = rel.get_file().get_basename().to_lower()
	var kinds: Dictionary = r.get("kinds", {})
	for k: String in kinds:
		for word: String in kinds[k]:
			if stem == word:
				return rel.get_base_dir() + "|"
			if stem.ends_with("_" + word):
				return rel.get_base_dir() + "|" + stem.trim_suffix("_" + word)
	return rel.get_base_dir() + "|" + stem


## Every surface texture the rule covers that is in the checkout: {path under res:// -> kind}, in path order.
static func surface_textures(r: Dictionary) -> Dictionary:
	var found: PackedStringArray = []
	for folder: String in r.get("folders", []):
		_pictures_under(folder, found)
	for rel: String in r.get("files", {}):
		if not found.has(rel):
			found.append(rel)
	found.sort()
	var out: Dictionary = {}
	for rel: String in found:
		var k: String = kind(r, rel)
		if k != "":
			out[rel] = k
	return out


## The presets the rule demands of a picture of `kind_name`.
static func must(r: Dictionary, kind_name: String) -> Dictionary:
	var out: Dictionary = ((r.get("must", {}) as Dictionary).get("all", {}) as Dictionary).duplicate()
	out.merge((r.get("must", {}) as Dictionary).get(kind_name, {}) as Dictionary, true)
	return out


static func _pictures_under(dir: String, out: PackedStringArray) -> void:
	var d: DirAccess = DirAccess.open("res://" + dir)
	if d == null:
		return
	for sub: String in d.get_directories():
		_pictures_under(dir.path_join(sub), out)
	for f: String in d.get_files():
		if PICTURES.has(f.get_extension().to_lower()):
			out.append(dir.path_join(f))
