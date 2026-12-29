extends GutTest
## T-596: ShaderSeed (gravelight/autoload/shader_seed.gd) puts the repository's compiled shaders into the player's
## shader cache folder before anything is drawn. Checked on a made-up seed in scratch folders under user://: what
## the cache lacks is copied, what it has is left as it is, a stamp makes the next start one file check, a seed
## built for another renderer or without a manifest is left alone, a checkout that holds only Git LFS pointers
## copies nothing; and the repository's own seed, when the checkout carries one, has the files its manifest counts.

const Seed = preload("res://gravelight/autoload/shader_seed.gd")
const ROOT: String = "user://_qa_shader_seed/"
const SEED: String = "user://_qa_shader_seed/seed/"
const CACHE: String = "user://_qa_shader_seed/cache/"
const A: String = "SceneForwardClusteredShaderRD/base1/aaa.vulkan.cache"
const B: String = "SceneForwardClusteredShaderRD/base1/bbb.vulkan.cache"
const C: String = "CanvasShaderRD/base2/ccc.vulkan.cache"


func before_each() -> void:
	_wipe(ROOT)


func after_all() -> void:
	_wipe(ROOT)


func _wipe(dir: String) -> void:
	var d: DirAccess = DirAccess.open(dir)
	if d == null:
		return
	d.include_hidden = true
	for sub: String in d.get_directories():
		_wipe(dir.path_join(sub))
	for f: String in d.get_files():
		d.remove(f)
	DirAccess.remove_absolute(dir)


func _write(path: String, text: String) -> void:
	DirAccess.make_dir_recursive_absolute(path.get_base_dir())
	var f: FileAccess = FileAccess.open(path, FileAccess.WRITE)
	f.store_string(text)
	f.close()


func _read(path: String) -> String:
	return FileAccess.get_file_as_string(path)


## A seed of three compiled shaders for `api`, each file's text long enough not to pass for an LFS pointer check's
## small file with the word "version".
func _make_seed(api: String = "vulkan") -> void:
	_write(SEED + "manifest.json", JSON.stringify({"api": api, "id": "t596-test", "engine": "4.7.2", "files": 3}))
	_write(SEED + api + "/" + A.replace("vulkan", api), "compiled A")
	_write(SEED + api + "/" + B.replace("vulkan", api), "compiled B")
	_write(SEED + api + "/" + C.replace("vulkan", api), "compiled C")
	_write(SEED + api + "/CanvasShaderRD/base2/notes.txt", "not a shader")


func test_what_the_cache_lacks_is_copied_and_what_it_has_is_left() -> void:
	_make_seed()
	_write(CACHE + B, "the player's own")
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_eq(str(r["problem"]), "")
	assert_eq(int(r["copied"]), 2, "the two it lacked")
	assert_eq(int(r["present"]), 1, "the one it had")
	assert_eq(_read(CACHE + A), "compiled A")
	assert_eq(_read(CACHE + C), "compiled C")
	assert_eq(_read(CACHE + B), "the player's own", "a file already there is never overwritten")
	assert_false(FileAccess.file_exists(CACHE + "CanvasShaderRD/base2/notes.txt"), "only compiled shaders are copied")
	assert_true(FileAccess.file_exists(CACHE + Seed.stamp_name(Seed.manifest(SEED))), "the stamp is left")
	assert_gt(int(r["bytes"]), 0)


func test_the_next_start_is_one_file_check() -> void:
	_make_seed()
	Seed.install(SEED, CACHE, "vulkan")
	DirAccess.remove_absolute(CACHE + A)
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_true(bool(r["skipped"]), "the stamp says this seed is in")
	assert_eq(int(r["copied"]), 0)
	assert_false(FileAccess.file_exists(CACHE + A), "nothing is looked at again once the stamp is there")


func test_a_new_seed_is_put_in_beside_the_old() -> void:
	_make_seed()
	Seed.install(SEED, CACHE, "vulkan")
	_write(SEED + "manifest.json", JSON.stringify({"api": "vulkan", "id": "t596-next", "engine": "4.7.2", "files": 4}))
	_write(SEED + "vulkan/SkyShaderRD/base3/ddd.vulkan.cache", "compiled D")
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_false(bool(r["skipped"]))
	assert_eq(int(r["copied"]), 1, "only the new shader")
	assert_eq(int(r["present"]), 3)
	assert_eq(_read(CACHE + "SkyShaderRD/base3/ddd.vulkan.cache"), "compiled D")


func test_a_seed_for_another_renderer_is_left_alone() -> void:
	_make_seed()
	var r: Dictionary = Seed.install(SEED, CACHE, "d3d12")
	assert_eq(int(r["copied"]), 0)
	assert_eq(str(r["problem"]), "", "not a fault: its files would never be asked for")
	assert_false(DirAccess.dir_exists_absolute(CACHE), "nothing was made")


func test_no_seed_no_work() -> void:
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_eq(int(r["copied"]), 0)
	assert_eq(str(r["problem"]), "")
	assert_eq(Seed.manifest(SEED), {})


func test_a_manifest_without_its_folder_is_said_and_leaves_no_stamp() -> void:
	_write(SEED + "manifest.json", JSON.stringify({"api": "vulkan", "id": "t596-test", "files": 0}))
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_ne(str(r["problem"]), "")
	assert_false(FileAccess.file_exists(CACHE + Seed.stamp_name(Seed.manifest(SEED))))


func test_git_lfs_pointers_are_not_copied() -> void:
	_make_seed()
	_write(SEED + "vulkan/" + A, "version https://git-lfs.github.com/spec/v1\noid sha256:0000\nsize 12345\n")
	var r: Dictionary = Seed.install(SEED, CACHE, "vulkan")
	assert_string_contains(str(r["problem"]), "LFS")
	assert_false(FileAccess.file_exists(CACHE + A), "a pointer is not a compiled shader")
	assert_false(FileAccess.file_exists(CACHE + Seed.stamp_name(Seed.manifest(SEED))), "no stamp: the next start tries again")


func test_the_files_are_listed_in_order_and_only_the_compiled_ones() -> void:
	_make_seed()
	assert_eq(Seed.files_under(SEED + "vulkan"), PackedStringArray([C, A, B]))
	assert_eq(Seed.files_under(SEED + "nothing_here"), PackedStringArray())


func test_a_whole_compiled_shader_is_told_from_one_cut_short() -> void:
	var whole: PackedByteArray = "GDSC".to_ascii_buffer()
	whole.resize(12)
	whole.encode_u32(4, 4)
	whole.encode_u32(8, 2)
	for size: int in [5, 0]:
		var at: int = whole.size()
		whole.resize(at + 4 + size)
		whole.encode_u32(at, size)
	DirAccess.make_dir_recursive_absolute(ROOT)
	for kind: String in ["whole", "cut", "long", "other"]:
		var bytes: PackedByteArray = whole.duplicate()
		match kind:
			"cut": bytes.resize(bytes.size() - 3)
			"long": bytes.append(0)
			"other": bytes[0] = 0x58
		var f: FileAccess = FileAccess.open(ROOT + kind + ".cache", FileAccess.WRITE)
		f.store_buffer(bytes)
		f.close()
	assert_true(Seed.is_cache_file(ROOT + "whole.cache"))
	assert_false(Seed.is_cache_file(ROOT + "cut.cache"), "cut short")
	assert_false(Seed.is_cache_file(ROOT + "long.cache"), "bytes left over")
	assert_false(Seed.is_cache_file(ROOT + "other.cache"), "not a compiled shader")
	assert_false(Seed.is_cache_file(ROOT + "none.cache"), "no file")


func test_the_summary_says_what_was_done() -> void:
	assert_eq(Seed.summary({"copied": 3, "present": 1, "bytes": 2097152, "ms": 40, "problem": ""}), "3 compiled shaders put in place, 1 were there (2.0 MB, 40 ms)")
	assert_string_contains(Seed.summary({"problem": "the folder x is missing"}), "not used")


## The repository's own seed (absent in a checkout that has none yet): what its manifest counts is what the folder
## holds, every file is one the renderer it names would ask for, and nothing of the OpenGL renderer's is in it
## (those are compiled for one graphics card and would be of no use on another).
func test_the_repositorys_seed_is_what_its_manifest_says() -> void:
	var m: Dictionary = Seed.manifest(Seed.SEED_DIR)
	if m.is_empty():
		pass_test("this checkout carries no shader seed")
		return
	var api: String = str(m.get("api", ""))
	assert_eq(api, "vulkan")
	assert_ne(str(m.get("id", "")), "")
	var files: PackedStringArray = Seed.files_under(Seed.SEED_DIR.path_join(api))
	assert_eq(files.size(), int(m.get("files", -1)), "the manifest's count")
	var wrong: PackedStringArray = []
	for f: String in files:
		if not f.ends_with("." + api + ".cache") or f.get_slice("/", 0).ends_with("GLES3") or f.split("/").size() != 3:
			wrong.append(f)
	assert_eq(wrong, PackedStringArray(), "every file is <shader>/<version>/<material>.%s.cache of the device renderer" % api)
	if files.size() > 0 and Seed.is_pointer(Seed.SEED_DIR.path_join(api).path_join(files[0])):
		pass_test("this checkout holds Git LFS pointers for the seed")
		return
	var cut: PackedStringArray = []
	var bytes: int = 0
	for f: String in files:
		var path: String = Seed.SEED_DIR.path_join(api).path_join(f)
		if not Seed.is_cache_file(path):
			cut.append(f)
		bytes += FileAccess.open(path, FileAccess.READ).get_length()
	assert_eq(cut, PackedStringArray(), "every file is whole")
	assert_eq(bytes, int(m.get("bytes", -1)), "the manifest's size")
