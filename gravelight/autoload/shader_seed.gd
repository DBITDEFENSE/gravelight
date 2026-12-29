extends Node
## T-596 (the owner's performance brief of 27 December: "identify ... asset-loading bottlenecks"): the game's shaders,
## compiled, put in place before anything needs them.
## The renderer compiles a shader the first time a material is drawn and keeps the result in the player's own
## folder (user://shader_cache). On a first start, after a graphics driver or engine update, and for every material
## an update adds, that folder has nothing: the first load of the joined map took 145 s where it takes 44, and the
## engine's compiler, which works on several threads, crashed in 7 of 12 such loads on the owner's PC (the same on
## Direct3D 12 and on the AMD chip; with one thread it hangs: docs/PERFORMANCE.md, "First loads"). What it writes
## does not depend on the graphics card: files compiled on the NVIDIA card were all taken by the AMD chip.
## So the repository carries them (assets/shader_seed/<api>/, built by tools/shader_seed/build_seed.ps1), and this
## node, the first autoload, copies the ones the player's folder lacks before any other script or scene is loaded.
## A stamp in that folder makes every later start a single file check. The launcher does the same before it starts
## the game (launcher/src/manager.js, seedShaders), which also covers the engine's own shaders, compiled before any
## script runs. Nothing here compiles, deletes or overwrites: a file already there stays.
## Not on the web build, and only for the renderer the files were built for (Vulkan today).
## (The engine also reads res://.godot/shader_cache, made for exported games whose shaders were compiled at export.
## This game is run from its project and .godot is scratch that people and tools delete, so the files live in
## assets/ and are copied.)

const SEED_DIR: String = "res://assets/shader_seed/"
const MANIFEST: String = "res://assets/shader_seed/manifest.json"

## What the last install() did (tools and tests read it).
static var last: Dictionary = {}


func _init() -> void:
	if OS.has_feature("web") or OS.get_environment("CZ_NO_SHADER_SEED") != "":
		return   # (the tool that builds the seed starts from an empty folder and must not be handed the old one)
	last = install(SEED_DIR, OS.get_user_data_dir().path_join("shader_cache"), RenderingServer.get_current_rendering_driver_name())
	if int(last.get("copied", 0)) > 0 or str(last.get("problem", "")) != "":
		print("[shader_seed] %s" % summary(last))


static func summary(r: Dictionary) -> String:
	if str(r.get("problem", "")) != "":
		return "not used: %s" % str(r["problem"])
	return "%d compiled shaders put in place, %d were there (%.1f MB, %d ms)" % [int(r.get("copied", 0)), int(r.get("present", 0)),
		float(r.get("bytes", 0)) / 1048576.0, int(r.get("ms", 0))]


## The manifest of a seed folder ({} when it has none or it does not parse).
static func manifest(seed_dir: String) -> Dictionary:
	var path: String = seed_dir.path_join("manifest.json")
	if not FileAccess.file_exists(path):
		return {}
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## The name of the stamp a seed leaves in the cache folder once all of it is there.
static func stamp_name(m: Dictionary) -> String:
	return ".seed_" + str(m.get("id", "")).validate_filename()


## Copies what `cache_dir` lacks of the seed's files for `driver`. Returns {copied, present, bytes, ms, problem}
## (`skipped` true when the stamp was already there). Never overwrites.
static func install(seed_dir: String, cache_dir: String, driver: String) -> Dictionary:
	var t0: int = Time.get_ticks_msec()
	var out: Dictionary = {"copied": 0, "present": 0, "bytes": 0, "ms": 0, "problem": "", "skipped": false}
	var m: Dictionary = manifest(seed_dir)
	if m.is_empty() or str(m.get("id", "")) == "":
		return out   # no seed in this checkout: the game runs as it always did
	if str(m.get("api", "")) != driver:
		return out   # built for another renderer: its files would never be asked for
	var src_root: String = seed_dir.path_join(driver)
	if DirAccess.open(src_root) == null:
		out["problem"] = "the folder %s is missing" % src_root
		return out
	var stamp: String = cache_dir.path_join(stamp_name(m))
	if FileAccess.file_exists(stamp):
		out["skipped"] = true
		return out
	for rel: String in files_under(src_root):
		var dst: String = cache_dir.path_join(rel)
		if FileAccess.file_exists(dst):
			out["present"] = int(out["present"]) + 1
			continue
		if is_pointer(src_root.path_join(rel)):
			out["problem"] = "the checkout holds Git LFS pointers, not the files (git lfs pull)"
			out["ms"] = Time.get_ticks_msec() - t0
			return out
		DirAccess.make_dir_recursive_absolute(dst.get_base_dir())
		if DirAccess.copy_absolute(src_root.path_join(rel), dst) != OK:
			out["problem"] = "could not write %s" % dst
			out["ms"] = Time.get_ticks_msec() - t0
			return out   # no stamp: the next start tries again
		out["copied"] = int(out["copied"]) + 1
		var f: FileAccess = FileAccess.open(dst, FileAccess.READ)
		if f != null:
			out["bytes"] = int(out["bytes"]) + f.get_length()
	var s: FileAccess = FileAccess.open(stamp, FileAccess.WRITE)
	if s != null:
		s.store_string(JSON.stringify({"id": m.get("id", ""), "engine": m.get("engine", ""), "files": int(out["copied"]) + int(out["present"])}))
	out["ms"] = Time.get_ticks_msec() - t0
	return out


## Every compiled shader file under `root`, as paths relative to it ("<shader>/<its version>/<material>.<api>.cache").
static func files_under(root: String) -> PackedStringArray:
	var out: PackedStringArray = []
	var stack: PackedStringArray = [""]
	while not stack.is_empty():
		var rel: String = stack[stack.size() - 1]
		stack.remove_at(stack.size() - 1)
		var d: DirAccess = DirAccess.open(root.path_join(rel))
		if d == null:
			continue
		for sub: String in d.get_directories():
			stack.append(rel.path_join(sub))
		for f: String in d.get_files():
			if f.ends_with(".cache"):
				out.append(rel.path_join(f))
	out.sort()
	return out


## True when `path` is laid out as the engine writes a compiled shader: "GDSC", the format's number, a count, then
## that many blocks, each a length and its bytes, ending exactly at the file's end. A file cut short (the compiler
## crashed while it was written) fails this; the tool that builds the seed and the tests use it.
static func is_cache_file(path: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() < 12:
		return false
	if f.get_buffer(4).get_string_from_ascii() != "GDSC":
		return false
	f.get_32()
	var blocks: int = f.get_32()
	for _i: int in blocks:
		if f.get_position() + 4 > f.get_length():
			return false
		var size: int = f.get_32()
		f.seek(f.get_position() + size)
	return f.get_position() == f.get_length()


## A Git LFS pointer in the place of a file it stands for (a checkout whose LFS files were not fetched).
static func is_pointer(path: String) -> bool:
	var f: FileAccess = FileAccess.open(path, FileAccess.READ)
	if f == null or f.get_length() > 1024:
		return false
	return f.get_buffer(8).get_string_from_ascii() == "version "
