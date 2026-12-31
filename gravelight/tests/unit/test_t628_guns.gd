extends GutTest
## T-628 (the owner, 30 December: "Need more guns added to the game as well"): eight more, each complete: its rows and
## its Crucible row, recoil, a crate slot, the bots' tier, its own shot, brass, a model of our own with the holder's
## contract, a picture for the weapon bar, and somewhere to buy it.

const NEW: Dictionary = {
	"schnellfeuer": ["pistol", "pistol"], "auto5": ["shotgun", "shell"], "drilling": ["shotgun", "break"], "owen": ["smg", "mag"],
	"grease_gun": ["smg", "mag"], "svt40": ["rifle", "mag"], "dp28": ["lmg", "mag"], "bazooka": ["launcher", "rocket"],
}

var _w: Dictionary


func before_all() -> void:
	_w = GLData.table("weapons")
	GLSettings.values["greybox_guns"] = false


func test_rows_crucible_rows_and_what_goes_with_them() -> void:
	var pool: Array = (GLData.load_json("res://data/gravelight/crate.json")["pool"] as Array).map(func(e: Dictionary) -> String: return str(e["id"]))
	var tiers: Dictionary = GLData.load_json("res://data/gravelight/ai/economy.json")["weapon_tiers"]
	var brass: Dictionary = GLData.load_json("res://data/gravelight/gunfeel.json")["brass"]["weapons"]
	var names: Dictionary = {}
	for id: String in (_w["weapons"] as Dictionary):
		names[str(_w["weapons"][id]["name"])] = names.get(str(_w["weapons"][id]["name"]), 0) + 1
	for id: String in (_w["upgraded"] as Dictionary):
		names[str(_w["upgraded"][id]["name"])] = names.get(str(_w["upgraded"][id]["name"]), 0) + 1
	for id: String in NEW:
		var r: Dictionary = _w["weapons"].get(id, {})
		assert_false(r.is_empty(), id + " has a row")
		assert_eq(str(r["class"]), str(NEW[id][0]), id)
		assert_ne(str(r.get("flavor", "")), "", id + " says something about itself")
		var u: Dictionary = _w["upgraded"].get(str(r["upgraded"]), {})
		assert_eq(str(u.get("base", "")), id, id + "'s Crucible row points back")
		assert_eq(str(u["class"]), str(r["class"]))
		assert_gt(float(u["damage"]), float(r["damage"]) * 1.5, id + " comes out of the Crucible stronger")
		assert_gt(int(u["mag"]), int(r["mag"]))
		assert_false((u["properties"] as Dictionary).is_empty(), id + "_up has its property")
		assert_eq(names[str(r["name"])], 1, "no two guns are called " + str(r["name"]))
		assert_eq(names[str(u["name"])], 1, "... or " + str(u["name"]))
		assert_true((_w["recoil"]["weapons"] as Dictionary).has(id), id + " has a recoil pattern")
		assert_not_null(WeaponInstance.create(StringName(id)))
		assert_not_null(WeaponInstance.create(StringName(id + "_up")))
		assert_true(pool.has(id), id + " can come out of the crate")
		assert_true(tiers.has(id), id + " is known to the bots")
		assert_true(brass.has(id), id + " has its brass")
		assert_true(AudioDirector.has_sound("fire_" + id), id + " has a shot of its own")
		assert_true(ResourceLoader.exists("res://assets/ours/ui/weapon_bar/%s.png" % id), id + " has its picture")
		for bad: String in ["mauser", "browning", "remington", "sauer", "tokarev", "degtyarev", "walther"]:
			assert_false(str(r["name"]).to_lower().contains(bad), "no maker's name on the " + id)


func test_the_models_have_the_contract() -> void:
	for id: String in NEW:
		assert_true(WeaponGLB.wants(StringName(id)), id + " is built from its model")
		assert_eq(str(WeaponGLB.entry(StringName(id))["source"]), "ours")
		assert_gt(int(WeaponGLB.entry(StringName(id))["native"]["tris"]), 10000, id + " is modelled, not sketched")
		for world: bool in [false, true]:
			var m: Node3D = WeaponModels.build(StringName(id), false, &"", {}, world)
			for n: String in ["Muzzle", "SightPoint", "FrontSight", "LeftHand"]:
				assert_not_null(m.find_child(n, true, false), "%s has %s" % [id, n])
			assert_eq(str(m.get_meta("reload")), str(NEW[id][1]), id + " reloads its own way")
			var part: String = {"pistol": "Slide", "shell": "Mag", "break": "Barrels", "mag": "Mag", "rocket": "Rocket"}[NEW[id][1]]
			assert_not_null(m.get_node_or_null(part), "%s has the part its reload moves (%s)" % [id, part])
			m.free()
		var g: Node3D = WeaponModels.build_greybox(StringName(id))
		assert_not_null(g.find_child("SightPoint", true, false), id + "'s twin has sights")
		g.free()
	for id2: String in ["owen", "dp28"]:
		var top: Node3D = WeaponModels.build(StringName(id2))
		assert_gt((top.get_meta("mag_dir", Vector3.DOWN) as Vector3).normalized().y, 0.9, id2 + "'s magazine comes off the top")
		top.free()


## Somewhere to buy each: the maps' own rows (WallBuy.spawn_all) and the gunsmith's rack in the town.
func test_each_is_for_sale_somewhere() -> void:
	var seen: Dictionary = {}
	for key: String in ["map00", "map01", "map02", "map04a", "map04b", "map04c"]:
		var j: Dictionary = GLData.load_json("res://data/gravelight/%s.json" % key)
		for r: Dictionary in j.get("wall_buy_spawns", []):
			seen[str(r["weapon"])] = key
	for r2: Dictionary in GLData.load_json("res://data/gravelight/inn_town.json")["guns"]:
		seen[str(r2["weapon"])] = "town"
	for id: String in NEW:
		assert_true(seen.has(id), id + " is for sale")
		assert_gt(int(_w["weapons"][id]["wall_price"]), 0, id + " has a price")


## A rocket is a rocket: the V2s come down for this tube as they do for the other one (T-611).
func test_the_bazooka_fires_what_the_panzerschreck_fires() -> void:
	var b: Dictionary = _w["weapons"]["bazooka"]["projectile"]
	var p: Dictionary = _w["weapons"]["panzerschreck"]["projectile"]
	assert_eq(str(b["kind"]), str(p["kind"]))
	assert_gt(float(b["speed"]), float(p["speed"]), "a lighter, faster one")
	assert_lt(float(b["radius"]), float(p["radius"]), "with less in it")
