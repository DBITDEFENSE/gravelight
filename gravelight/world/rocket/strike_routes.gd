extends RefCounted
const Chart := preload("res://gravelight/world/rocket/strike_chart.gd")
const World := preload("res://gravelight/world/front_world.gd")
static var tuning := {}

static func config() -> Dictionary:
	if tuning.is_empty():
		tuning = GLData.load_json("res://data/gravelight/strike_routes.json")
	return tuning

static func district(id: StringName, at: Vector3) -> String:
	var pos := Vector2(at.x, at.z)
	if id == Chart.HOME and Chart.INN.has_point(pos):
		return ""
	var nearest := ""
	var best := INF
	var sites: Dictionary = Chart.LANDMARKS.get(id, {})
	for label: String in sites:
		if label == "INN":
			continue
		var d := pos.distance_squared_to(sites[label])
		if d < best:
			best = d
			nearest = label
	return nearest

## T-568: which place a point of the world belongs to. A separate map is its own place. On the joined map it is the
## district whose rectangle holds the point (its own map id, its row's name, where it stands), the Inn inside the
## Crossroads sheet, and nobody's (id "") in the country between them.
static func place_at(links: Dictionary, home: StringName, at: Vector3) -> Dictionary:
	var pos := Vector2(at.x, at.z)
	var inn := {"id": home, "name": "Crossroads", "origin": Vector3.ZERO, "node": ""}
	if links.is_empty():
		return inn
	for row: Dictionary in World.rows(links):
		if int(row.region) != 0 and World.in_rects(row, pos):
			return {"id": StringName(str(row.place)), "name": str(row.get("name", row.id)), "origin": row.origin, "node": str(row.node)}
	var sheet := MapData.for_map(home)
	if sheet == null or sheet.world_rect.has_point(pos):
		return inn
	return {"id": &"", "name": str(config().front.open_name), "origin": Vector3.ZERO, "node": ""}


## The same for a running match, with the node that place's own things hang under (the map itself for the Inn, the
## country and every separate map).
static func place(map: MapRoot, at: Vector3) -> Dictionary:
	var out := place_at(map.links if map.one_front else {}, map.map_id, at)
	var mount: Node = map.get_node_or_null(str(out.node)) if str(out.node) != "" else null
	out["root"] = mount if mount != null else map
	return out


static func reveal(map: MapRoot, at: Vector3) -> String:
	var where := place(map, at)
	var id: StringName = where.id
	var shift: Vector3 = where.origin   # a mounted district's passage is surveyed in its own metres
	var holder: Node = where.root
	if id == &"":
		return ""
	var site := district(id, at - shift)
	if site.is_empty():
		return ""
	var name := "Strike_" + site.replace(" ","_")
	if holder.has_node(name):
		return ""
	var spec: Dictionary = config().sites[id][site]
	# Surveyed pairs give late joiners the same interaction paths and
	# positions, even when a player or a moving vehicle occupies a pad.
	var group := Node3D.new()
	group.name = name
	holder.add_child(group)
	var points := [Vector3(spec.a[0],spec.a[1],spec.a[2]), Vector3(spec.b[0],spec.b[1],spec.b[2])]
	for i in 2:
		var hatch := preload("res://gravelight/world/rocket/strike_passage.gd").new()
		hatch.map = map
		hatch.site = site
		hatch.name = "Entry" if i == 0 else "Return"
		hatch.position = points[i]
		hatch.destination = points[1-i] + shift
		hatch.zone = StringName(spec.zones[1-i])
		hatch.exit_name = spec.exit if i == 0 else site.capitalize()
		group.add_child(hatch)
		Minimap.add_marker({"pos": points[i] + shift, "kind":"note", "label": "Passage to " + hatch.exit_name, "color":Color("ffb74f"), "owner":0, "target":"any"})
	return site
