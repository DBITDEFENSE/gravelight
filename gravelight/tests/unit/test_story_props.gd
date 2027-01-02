extends GutTest
## Map 0 fixed story items (docs/gravelight/LORE.md section 13.1): the intel rows exist and are fixed-placement,
## nothing duplicates an id, every story_props.json placement points at a fixed row (and every fixed row has
## one), the text is subtitle-safe, and StoryProp.spawn_all puts them where the table says.

## INT_MARKE_POSTER (UPDATE 09 section 1, T-137): the recruiting poster on the taproom's notice wall.
const FIXED_IDS: PackedStringArray = ["INT_M0_09", "INT_M0_10", "INT_M0_11", "INT_M0_12", "INT_M0_13", "INT_M0_14", "INT_MARKE_POSTER"]
## Map 2 (LORE.md section 13.2, T-036): the same rules, map "2". INT_MARKE_MEDIC (T-137): the surgeon's notes.
const MAP2_IDS: PackedStringArray = ["INT_M2_01", "INT_M2_02", "INT_M2_03", "INT_M2_04", "INT_MARKE_MEDIC",
	# UPDATE 10 (T-154, LORE.md 13.6): Totenhafen's living-world props
	"INT_M2_SAILOR_LETTER", "INT_M2_HALE_TELEGRAM", "INT_M2_PAYSLIP", "INT_M2_DRAWING", "INT_M2_RATION_BOOK"]
## Map 4 Act IV (LORE.md section 13, the Mondlicht list, UPDATE 07 T-113): the same rules, map "4d". INT_MARKE_TERMS (T-137).
const MAP4D_IDS: PackedStringArray = ["INT_M4_RELAY", "INT_M4_CREWTAGS", "INT_M4_SMILE", "INT_M4_PILCH", "INT_MARKE_TERMS", "INT_M4D_DELIVERY_LOG", "INT_M4D_HAAS_TAG", "INT_M4D_RELAY_CARD", "INT_M4D_FLIGHT_CARD"]
## Map 4 Act III (UPDATE 07, docs/MAP4_FERNFLUG.md 13.1): the British crate's manifest and Hale's program log, in the hangar.
const MAP4C_IDS: PackedStringArray = ["INT_M4_MANIFEST", "INT_M4_PROGRAM",
	"INT_M4C_RANGELOG", "INT_M4C_FUELCARD", "INT_M4C_SPECIMENTAG", "INT_M4C_WATCHLOG"]   # (T-171: THE_BAR row 6)
const MAP4B_IDS: PackedStringArray = ["INT_M4B_BORDBUCH", "INT_M4B_CREWPHOTO", "INT_M4B_AIMERCARD", "INT_M4B_AUTOPILOT"]   # T-156
const MAP4A_IDS: PackedStringArray = ["INT_M4A_WORKSPASS", "INT_M4A_RIVETLOG", "INT_M4A_WINDOWLETTER", "INT_M4A_LOADSHEET"]   # (T-155)
## Map 1 (LORE.md section 13.5, T-137): Jakub's refusal on the Maintenance Stairs' second landing.
const MAP1_IDS: PackedStringArray = ["INT_MARKE_JAKUB", "INT_M1_FENSKE_LEDGER"]   # (T-141: Fenske's second ledger)
## UPDATE 36 (T-421): the Deep's two documents, placed by TheDeep (inn_deep.gd STORY), not story_props.json (the Deep
## is built at runtime, so the baked scene's mount survey does not see its walls).
const DEEP_IDS: PackedStringArray = ["INT_M0_DEEP_LETTER", "INT_M0_DEEP_DRAWING",
	"INT_M0_HOLLOW_BOOK", "INT_M0_HOLLOW_LETTER", "INT_M0_HOLLOW_LOG"]   # (T-641: the theatre's three)


const Mount: GDScript = preload("res://gravelight/tools_src/story_prop_mount.gd")


func _intel() -> Array:
	return GLData.load_json(StoryProp.INTEL_PATH).get("intel", [])


func _props() -> Array:
	return GLData.load_json(StoryProp.DATA_PATH).get("props", [])


func _by_id() -> Dictionary:
	var out: Dictionary = {}
	for r: Dictionary in _intel():
		out[str(r["id"])] = r
	for a: Dictionary in StoryProp.archive_rows():   # UPDATE 11 (T-200): the Lazarus documents (test_archive_lazarus.gd)
		out[str(a["id"])] = a
	return out


func test_new_ids_exist_fixed_on_map_0() -> void:
	var rows: Dictionary = _by_id()
	for id: String in FIXED_IDS:
		assert_true(rows.has(id), "%s is in intel.json" % id)
		if not rows.has(id):
			continue
		var r: Dictionary = rows[id]
		assert_eq(str(r.get("placement", "")), "fixed", "%s is fixed-placement" % id)
		assert_eq(str(r.get("map", "")), "0", "%s is on Map 0" % id)
		assert_eq(str(r.get("type", "")), "DOC", "%s is a document" % id)
		assert_true(str(r.get("title", "")).length() > 3, "%s has a title" % id)
		var parts: PackedStringArray = StoryReader.split_caption(str(r.get("text", "")))
		assert_true(parts[0].length() > 20, "%s: the first paragraph describes the object (caption)" % id)
		assert_true(parts[1].length() > 40, "%s: there is text after the caption" % id)


func test_no_duplicate_intel_ids() -> void:
	var seen: Dictionary = {}
	for r: Dictionary in _intel():
		var id: String = str(r["id"])
		assert_false(seen.has(id), "duplicate intel id " + id)
		seen[id] = true
	assert_gt(seen.size(), 20, "the archive is not empty")


func test_only_these_rows_are_fixed() -> void:
	var fixed: PackedStringArray = []
	for r: Dictionary in _intel():
		if str(r.get("placement", "")) == "fixed":
			fixed.append(str(r["id"]))
	fixed.sort()
	var want: PackedStringArray = FIXED_IDS.duplicate()
	want.append_array(MAP2_IDS)
	want.append_array(MAP4D_IDS)
	want.append_array(MAP4C_IDS)
	want.append_array(MAP4B_IDS)
	want.append_array(MAP1_IDS)
	want.append_array(MAP4A_IDS)
	want.append_array(DEEP_IDS)
	want.sort()
	assert_eq(fixed, want, "exactly the section 13.1, 13.2, 13.5 and Mondlicht rows are fixed")


func test_placements_point_at_fixed_rows() -> void:
	var rows: Dictionary = _by_id()
	var placed: Dictionary = {}
	for e: Dictionary in _props():
		var id: String = str(e.get("id", ""))
		assert_true(rows.has(id), "placement %s has an intel row" % id)
		if rows.has(id) and not id.begins_with("ARC_LZ_"):
			assert_eq(str((rows[id] as Dictionary).get("placement", "")), "fixed", "placement %s points at a fixed row" % id)
			assert_eq(str((rows[id] as Dictionary).get("map", "")), str(e.get("map", "")), "placement %s is on the row's map" % id)
		assert_false(placed.has(id), "placement %s is not duplicated" % id)
		placed[id] = true
		assert_true(StoryProp.STYLES.has(str(e.get("style", ""))), "placement %s has a known prop style (%s)" % [id, e.get("style", "")])
		var pos: Array = e.get("position", [])
		assert_eq(pos.size(), 3, "placement %s has an xyz position" % id)
		assert_typeof(e.get("yaw", 0.0), TYPE_FLOAT, "placement %s yaw is a number" % id)
	for id: String in FIXED_IDS:
		assert_true(placed.has(id), "fixed row %s has a placement" % id)
	for id2: String in MAP2_IDS:
		assert_true(placed.has(id2), "fixed row %s has a placement" % id2)
		assert_eq(str((rows[id2] as Dictionary).get("map", "")), "2", "%s is on Map 2" % id2)


func test_the_deeps_documents_are_placed_by_the_deep() -> void:
	var rows: Dictionary = _by_id()
	var placed: Dictionary = {}
	for e: Dictionary in load("res://gravelight/world/inn_deep.gd").STORY:
		placed[str(e.id)] = true
		assert_true(StoryProp.STYLES.has(str(e.style)), "%s has a known prop style" % e.id)
	for e2: Dictionary in HollowTheater.table()["story"]:   # T-641
		placed[str(e2.id)] = true
		assert_true(StoryProp.STYLES.has(str(e2.style)), "%s has a known prop style" % e2.id)
	for id: String in DEEP_IDS:
		assert_true(rows.has(id) and str((rows[id] as Dictionary).get("map", "")) == "0", "%s is a Map 0 row" % id)
		assert_true(placed.has(id), "%s is placed by the Deep" % id)


func test_text_is_subtitle_safe() -> void:
	var rows: Dictionary = _by_id()
	var ids: PackedStringArray = FIXED_IDS.duplicate()
	ids.append_array(MAP2_IDS)
	ids.append_array(DEEP_IDS)
	for id: String in ids:
		if not rows.has(id):
			continue
		var t: String = str((rows[id] as Dictionary).get("text", "")) + str((rows[id] as Dictionary).get("title", ""))
		assert_false(t.contains("<br>"), "%s: <br> converted to newlines" % id)
		assert_false(t.contains("[") or t.contains("]"), "%s: no BBCode-looking brackets" % id)
		assert_false(t.contains("*"), "%s: no markdown emphasis" % id)


## T-255 (the owner's screenshot: "Käthe's Drawing" hanging in the hall's air; T-241 had moved the guest rooms' wall a
## metre north and the bed with it, and the placements are plain coordinates): every Map 0 item is still on its wall
## or its table in the scene as generated (story_prop_mount.gd reads the scene's colliders).
func test_map_0_items_are_on_their_surfaces() -> void:
	var map: Node = (load("res://gravelight/maps/map00_crossroads/map00.tscn") as PackedScene).instantiate()
	var rows: Array = Mount.survey(map, "0")
	map.free()
	assert_gt(rows.size(), 12, "the story items and the paper dressing were found (%d)" % rows.size())
	var by_name: Dictionary = {}
	for r: Dictionary in rows:
		by_name[str(r["name"])] = r
		assert_true(str(r["verdict"]) == "OK" or str(r["verdict"]) == "UNSURE", "%s (%s) at %s: %s %s" % [r["name"], r["kind"], str(r["pos"]), r["verdict"], r["why"]])
	var drawing: Dictionary = by_name.get("story:INT_M0_11", {})
	assert_false(drawing.is_empty(), "Käthe's drawing is placed")
	if not drawing.is_empty():
		assert_eq(str(drawing["verdict"]), "OK", "Käthe's drawing hangs on a wall")
		assert_lt(float(drawing["gap"]), 0.04, "its back is on the wall's face")
		var p: Vector3 = drawing["pos"]
		assert_between(p.y - 3.8, 1.25, 1.6, "at a child's height over the hall floor, clear of the wainscot's rail (1.13 m)")
		assert_gt(p.x, 1.0, "clear of the hall's north-west corner")
	# the checker itself: a sheet in the air, a sheet inside a wall
	var geo: Dictionary = {"polys": [], "boxes": [[Transform3D.IDENTITY.translated(Vector3(0, 1, 0.5)).affine_inverse(), Vector3(2, 1, 0.5), AABB(Vector3(-2, 0, 0), Vector3(4, 2, 1)), "Wall"]]}
	assert_eq(str(Mount.check_one(geo, "on", Transform3D(Basis.IDENTITY, Vector3(0, 1, -0.01)), true)["verdict"]), "OK")
	assert_eq(str(Mount.check_one(geo, "air", Transform3D(Basis.IDENTITY, Vector3(0, 1, -1.0)), true)["verdict"]), "OFF", "a metre off the wall")
	assert_eq(str(Mount.check_one(geo, "in", Transform3D(Basis.IDENTITY, Vector3(0, 1, 0.3)), true)["verdict"]), "BURIED")
	assert_eq(str(Mount.check_one(geo, "end", Transform3D(Basis.IDENTITY, Vector3(1.95, 1, -0.01)), true)["verdict"]), "OFF", "half past the wall's end")
	assert_eq(str(Mount.check_one(geo, "top", Transform3D(Basis.IDENTITY, Vector3(0, 2.01, 0.5)), false)["verdict"]), "OK", "flat on the wall's top")
	assert_eq(str(Mount.check_one(geo, "edge", Transform3D(Basis.IDENTITY, Vector3(0, 2.01, 0.98)), false)["verdict"]), "OFF", "half over the edge")


func test_spawn_all_places_the_map_0_items() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	assert_eq(StoryProp.spawn_all(root, "0"), 9, "nine Map 0 items (six plus the T-137 poster, plus T-200's diary page 1 and the front report)")
	var other: Node3D = Node3D.new()
	add_child_autofree(other)
	assert_eq(StoryProp.spawn_all(other, "1"), 7, "Jakub's refusal (T-137), Fenske's second ledger (T-141), and T-200's five Map 1 documents (diary page 2, lab report 1, three STAUB memos)")
	var none: Node3D = Node3D.new()
	add_child_autofree(none)
	assert_eq(StoryProp.spawn_all(none, "3"), 0, "none on a map without fixed props")
	var m2: Node3D = Node3D.new()
	add_child_autofree(m2)
	assert_eq(StoryProp.spawn_all(m2, "2"), MAP2_IDS.size() + 2, "the Map 2 items (four, the T-137 surgeon's notes, T-154's five; T-200's diary page 3 and the Laboratory inventory)")
	var m4d: Node3D = Node3D.new()
	add_child_autofree(m4d)
	assert_eq(StoryProp.spawn_all(m4d, "4d"), 11, "eleven Mondlicht items (four, the T-137 Terms of the Mark, the four U10 props of T-158; T-200's diary page 7 and the order of last resort)")
	var m4c: Node3D = Node3D.new()
	add_child_autofree(m4c)
	assert_eq(StoryProp.spawn_all(m4c, "4c"), 9, "nine Groom Lake items (the manifest, the program log; T-171's shift sheet, fuelling card, specimen tag, watch log; T-200's diary page 6, the culture log, Hale's order)")
	var m4b: Node3D = Node3D.new()
	add_child_autofree(m4b)
	assert_eq(StoryProp.spawn_all(m4b, "4b"), 5, "five Kranich items (T-156: the Bordbuch, the crew photo, the aimer's card, the autopilot page; T-200's diary page 5)")
	var m4a: Node3D = Node3D.new()
	add_child_autofree(m4a)
	assert_eq(StoryProp.spawn_all(m4a, "4a"), 6, "six Werk Thalbach items (T-155; T-200's diary page 4 and the transfer list)")
	var by_name: Dictionary = {}
	for c: Node in root.get_children() + other.get_children():
		by_name[c.name] = c
	for c2: Node in m2.get_children():
		by_name[c2.name] = c2
	for c3: Node in m4d.get_children() + m4c.get_children() + m4b.get_children() + m4a.get_children():
		by_name[c3.name] = c3
	for e: Dictionary in _props():
		var n: String = "Story_" + str(e["id"])
		assert_true(by_name.has(n), n + " spawned")
		if not by_name.has(n):
			continue
		var p: StoryProp = by_name[n] as StoryProp
		var pos: Array = e["position"]
		assert_almost_eq(p.position, Vector3(float(pos[0]), float(pos[1]), float(pos[2])), Vector3(0.001, 0.001, 0.001), n + " at its position")
		assert_almost_eq(rad_to_deg(p.rotation.y), float(e.get("yaw", 0.0)), 0.01, n + " yaw")
		assert_true(p.is_in_group(&"story_props"), n + " in the story_props group")
		assert_eq(p.title, str((_by_id()[str(e["id"])] as Dictionary)["title"]), n + " knows its title")
		if p.hidden_until_flag != &"":
			# T-154: hidden until its flag (the sailor's letter under the cutter): no prompt, not readable, invisible
			GameState.flags.erase(p.hidden_until_flag)
			assert_false(p.revealed(), n + " hidden until " + String(p.hidden_until_flag))
			assert_eq(p.get_prompt(null), "", n + " has no prompt while hidden")
			GameState.set_flag(p.hidden_until_flag, true)
			assert_true(p.visible and p.revealed(), n + " shows once " + String(p.hidden_until_flag) + " is set")
			GameState.flags.erase(p.hidden_until_flag)
		assert_true(p.hidden_until_flag != &"" or p.get_prompt(null).contains(p.title), n + " prompt names the item")
		if p.hidden_until_flag != &"":
			GameState.set_flag(p.hidden_until_flag, true)
			assert_true(p.get_prompt(null).contains(p.title), n + " prompt names the item once revealed")
			GameState.flags.erase(p.hidden_until_flag)
		assert_true(p.net_local(), n + " reading is personal")
