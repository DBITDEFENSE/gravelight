extends RefCounted
## T-566: in the joined map a district keeps the air it was made with. Mounting one strips its WorldEnvironment (one
## sky, one moon), and with it went the district's own fill light, exposure, fog colour and night table: Totenhafen's
## halls and Kaltenbrunn's rooms were graded as the Inn's yard, a quarter and a half as bright as they were built.
## `read` takes those values off the district before the strip; DayCycle blends them in as the camera comes near
## (data/gravelight/front_air.json). Presentation only.

const CONFIG := "res://data/gravelight/front_air.json"
const META := &"front_air"


## The district's own air, kept on it as a meta: the place's rect (its own frame), its day-cycle table, and the
## night values of each of its levels (one, or Kaltenbrunn's three by the camera's height).
static func read(district: Node3D, map_id: String, key: String) -> void:
	district.set_meta(LookGrade.PLACE_META, map_id)   # its lamps take its own look file's rules (LookGrade.attach_scene)
	var file: Dictionary = GLData.load_json(CONFIG)
	var c: Dictionary = (file.get("places", {}) as Dictionary).get(key, {})
	var we := district.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if c.is_empty() or we == null or we.environment == null:
		return
	var env := we.environment.duplicate() as Environment
	if not LookGrade.disabled():
		LookGrade.apply_dict(env, LookGrade.resolved(map_id))
	var levels: Array[Dictionary] = []
	var steps: Array = []
	if we.has_method("look_zones"):
		if not LookGrade.disabled():
			we.call("look_zones", LookGrade.data(map_id).get("zones", {}))
		for prefix: String in ["surface_", "depth_", "core_"]:
			levels.append({"ambient_light_color": we.get(prefix + "ambient"), "ambient_light_energy": float(we.get(prefix + "ambient_energy")),
				"tonemap_exposure": float(we.get(prefix + "exposure")), "fog_light_color": we.get(prefix + "fog")})
		steps = [[we.get("depth_top"), we.get("depth_full")], [we.get("core_top"), we.get("core_full")]]
	else:
		levels.append({"ambient_light_color": env.ambient_light_color, "ambient_light_energy": env.ambient_light_energy,
			"tonemap_exposure": env.tonemap_exposure, "fog_light_color": env.fog_light_color})
	var table: Dictionary = DayCycle.config_for(map_id)
	if table.get("night") is Dictionary:
		table["night"] = (table["night"] as Dictionary).merged(c.get("night", {}), true)
	var r: Array = c.rect
	var d: Array = c.get("deep_rect", r)   # what lies under the ground reaches further than the yard does
	district.set_meta(META, {"rect": Rect2(r[0], r[1], float(r[2]) - float(r[0]), float(r[3]) - float(r[1])),
		"deep_rect": Rect2(d[0], d[1], float(d[2]) - float(d[0]), float(d[3]) - float(d[1])), "deep_y": float(c.get("deep_y", -2.5)),
		"margin": float(c.get("margin_m", file.get("margin_m", 30.0))), "fog_share": float(c.get("fog_share", 1.0)),
		"ceiling": float(c.get("ceiling_m", file.get("ceiling_m", 45.0))),
		"cfg": table, "levels": levels, "steps": steps})


## Hands every mounted district's air to the map's DayCycle.
static func attach(cycle: DayCycle, districts: Dictionary) -> void:
	if cycle == null:
		return
	for key: Variant in districts.keys():
		var district := districts[key] as Node3D
		if district == null or not district.has_meta(META):
			continue
		var place: Dictionary = (district.get_meta(META) as Dictionary).duplicate()
		place["origin"] = district.position
		cycle.places.append(place)
