extends GutTest
## T-598: the pictures on 3D surfaces are stored compressed with mipmaps (data/gravelight/texture_presets.json has
## the rule and its reasons; `python -I tools/texture_presets.py --fix` sets a picture's presets). A set added by a
## headless tool gets the engine's default, Lossless without mipmaps: a 2048 x 2048 picture then takes 16 MB of
## video memory where its neighbours take 2.7 MB, and it shimmers at a distance.

var _rules: Dictionary = {}


func before_all() -> void:
	_rules = TextureRule.rules()


func _same(have: Variant, want: Variant) -> bool:
	if (have is int or have is float) and (want is int or want is float):
		return is_equal_approx(float(have), float(want))
	return typeof(have) == typeof(want) and have == want


func test_the_rule_reads() -> void:
	assert_false(_rules.is_empty(), TextureRule.PATH)
	for key: String in ["folders", "kinds", "files", "must", "also"]:
		assert_true(_rules.has(key), key)
	for k: String in _rules.get("kinds", {}):
		assert_true((_rules["must"] as Dictionary).has(k), "must." + k)
		assert_true((_rules["also"] as Dictionary).has(k), "also." + k)


func test_a_picture_is_told_by_its_name_and_folder() -> void:
	assert_eq(TextureRule.kind(_rules, "assets/third_party/polyhaven/a/textures/a_albedo.png"), "colour")
	assert_eq(TextureRule.kind(_rules, "assets/third_party/polyhaven/a/textures/a_nor_gl.png"), "normal")
	assert_eq(TextureRule.kind(_rules, "assets/ours/weapons/armory_finish/normal.png"), "normal")
	assert_eq(TextureRule.kind(_rules, "assets/ours/weapons/m1919/textures/m1919_orm.png"), "packed")
	var listed: Dictionary = _rules.duplicate(true)
	listed["files"] = {"assets/ours/world/x/sheet.png": "colour"}
	assert_eq(TextureRule.kind(listed, "assets/ours/world/x/sheet.png"), "colour", "a picture listed by its path")
	assert_eq(TextureRule.kind(_rules, "assets/ours/world/c47_intact/model_decals.png"), "", "the decal sheets stay as they are")
	assert_eq(TextureRule.kind(_rules, "assets/ours/cards/c_albedo.png"), "", "a folder the rule does not name")
	assert_eq(TextureRule.kind(_rules, "assets/third_party/polyhaven/a/textures/paranormal.png"), "", "the word is the name or follows an underscore")


func test_a_sets_pictures_share_a_key() -> void:
	var a: String = TextureRule.set_key(_rules, "assets/third_party/polyhaven/a/textures/a_albedo.png")
	assert_eq(a, TextureRule.set_key(_rules, "assets/third_party/polyhaven/a/textures/a_nor_gl.png"))
	assert_eq(a, TextureRule.set_key(_rules, "assets/third_party/polyhaven/a/textures/a_arm.png"))
	assert_ne(a, TextureRule.set_key(_rules, "assets/third_party/polyhaven/a/textures/b_albedo.png"))
	assert_eq(TextureRule.set_key(_rules, "assets/ours/weapons/armory_finish/albedo.png"), TextureRule.set_key(_rules, "assets/ours/weapons/armory_finish/orm.png"))


func test_surface_textures_are_stored_compressed_with_mipmaps() -> void:
	var textures: Dictionary = TextureRule.surface_textures(_rules)
	var wrong: PackedStringArray = []
	var checked: int = 0
	for rel: String in textures:
		var k: String = str(textures[rel])
		if not FileAccess.file_exists("res://" + rel):
			wrong.append("%s: the rule names a picture that is not there" % rel)
			continue
		var cf: ConfigFile = ConfigFile.new()
		if cf.load("res://" + rel + ".import") != OK:
			wrong.append("%s: no .import file" % rel)
			continue
		checked += 1
		var must: Dictionary = TextureRule.must(_rules, k)
		for key: String in must:
			if not _same(cf.get_value("params", key, null), must[key]):
				wrong.append("%s (%s): %s is %s, the rule says %s" % [rel, k, key, str(cf.get_value("params", key, "not set")), str(must[key])])
	assert_gt(checked, 100, "the surface textures were found")
	assert_eq(wrong, PackedStringArray(), "python -I tools/texture_presets.py --fix, then the import")
