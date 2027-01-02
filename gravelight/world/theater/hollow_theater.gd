class_name HollowTheater
extends Node3D
## THE HOLLOW THEATER (T-639 on; the owner, 1 January 2027: a large abandoned theatre inside the map, reached on
## foot through two tunnels). The town's theatre went down whole into the salt hollow in the winter of 1926, in the
## middle of a play. docs/theater/LAYOUT.md has the plan, data/gravelight/theater.json every position and number.
##
## Built at match start on every peer from the same rows, like the Deep it opens off (InnDeep): the house is one
## model of ours (assets/ours/world/theater_house, a part per room and surface, with its own collision parts), the
## chairs are drawn in batches, the walk mesh is baked ahead (tools_src/gen_theater_nav.gd) and joined at the doors by
## links that open with them. The doors, spawns, tonics, wall guns, ammunition, bench, furnace and strongbox spots are
## the map's own kinds, so rounds, bots, co-op and the charts treat them like all the others.
##
## It costs nothing while nobody looks into it: the rooms are hidden and nothing runs until the local eye is below
## the ground near it, and then only the rooms that can be seen from where the eye is are drawn.

const DATA := "res://data/gravelight/theater.json"
const NAV := "res://gravelight/world/theater/theater_nav.res"
const HOUSE := "theater_house"
const BITS := "theater_bits"
const PICTURES := "res://assets/ours/textures/th_pictures/textures/%s.png"
const GROUP := &"hollow_theater"
const QUEST_FILE := "res://data/gravelight/quests/map00_theater.json"
const ZONES: Array[StringName] = [&"HOLLOW_HOUSE", &"HOLLOW_STAGE", &"HOLLOW_WEST", &"HOLLOW_EAST", &"HOLLOW_UNDER"]
const Lights := preload("res://gravelight/world/theater/theater_lights.gd")
const Devices := preload("res://gravelight/world/theater/theater_device.gd")
const Seats := preload("res://gravelight/world/theater/theater_seats.gd")

var map: Node3D
var cfg: Dictionary = {}
var rooms: Dictionary = {}          # name -> Node3D
var boxes: Dictionary = {}          # name -> AABB (the house's frame)
var doors: Dictionary = {}          # id -> BuyDoor
var links: Dictionary = {}          # id -> NavigationLink3D
var lights: Lights
var lever: Node3D
var near: bool = false              # the local eye is below ground by the house
var eye_room: String = ""
var _t: float = 0.0
var _bed_t: float = 6.0
var _bed_i: int = 0
var _hidden: Dictionary = {}

static var _mats: Dictionary = {}   # slot|floor -> Material (kept between matches: a dropped material's shader is compiled again)


static func table() -> Dictionary:
	return GLData.load_json(DATA)


static func current(tree: SceneTree) -> HollowTheater:
	return tree.get_first_node_in_group(GROUP) as HollowTheater if tree != null else null


static func there() -> bool:
	return bool(table().get("enabled", true)) and ResourceLoader.exists(WorldArt.glb_path(HOUSE)) and not WorldArt.disabled()


## The openings the Deep leaves for it: the Tally Room's west wall (gen_map00_deep.gd `mouths`).
static func mouths() -> Dictionary:
	return {Vector3(2, -10, 18): [Vector3.LEFT]} if there() else {}


## Every match on a map whose Deep is there (the doors open off its Tally Room and its galleries).
static func attach(root: Node3D) -> HollowTheater:
	if not there() or not root.has_node(^"TheDeep"):
		return null
	var h: HollowTheater = HollowTheater.new()
	h.name = "HollowTheater"
	h.map = root
	root.add_child(h)
	root.get_node(^"TheDeep").set(&"theater", h)
	return h


static func v3(a: Variant) -> Vector3:
	var r: Array = a
	return Vector3(float(r[0]), float(r[1]), float(r[2]))


func _ready() -> void:
	add_to_group(GROUP)
	cfg = table()
	position = v3(cfg["origin"])
	var list: Dictionary = cfg["rooms"]["list"]
	for id: String in list:
		var n: Node3D = Node3D.new()
		n.name = id
		add_child(n)
		rooms[id] = n
		boxes[id] = AABB(v3(list[id][0]), v3(list[id][1]) - v3(list[id][0]))
	for id2: String in cfg["rooms"]["hidden"]:
		_hidden[id2] = cfg["rooms"]["hidden"][id2]
	_house()
	LoadPump.tick(&"theater house")
	_zones()
	_walk()
	_doors()
	_spawns()
	Seats.build(self)
	_pictures()
	lights = Lights.new()
	lights.name = "Lights"
	add_child(lights)
	lights.build(self)
	_stock()
	Devices.install(self)
	for e: Dictionary in cfg["story"]:
		var sp: StoryProp = StoryProp.new()
		sp.intel_id = StringName(str(e["id"]))
		sp.style = str(e["style"])
		sp.add_to_group(&"story_props")
		_put(sp, "Story_" + str(e["id"]), e)
	for r: Node3D in rooms.values():
		r.visible = false
	lights.set_near(false)
	LoadPump.tick(&"theater")


# ---------------------------------------------------------------- the house

func _house() -> void:
	var whole: Node3D = (load(WorldArt.glb_path(HOUSE)) as PackedScene).instantiate() as Node3D
	for mi: MeshInstance3D in WorldArt.meshes(whole):
		var nm: String = mi.name
		if nm.begins_with("Col_"):
			_collision(mi, nm.substr(4))
			continue
		if nm.begins_with("Occ_"):
			_occluder(mi, nm.substr(4))
			continue
		var id: String = nm.get_slice("_", 0)
		if not rooms.has(id):
			push_error("[theater] no room for %s" % nm)
			continue
		var art: MeshInstance3D = MeshInstance3D.new()
		art.name = nm
		art.mesh = mi.mesh
		art.transform = mi.transform
		_dress(art, (boxes[id] as AABB).position.y)
		art.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON if nm.get_slice("_", 1) in ["Walls", "Floor", "Ceiling", "Rubble", "Curtains", "Props", "Gallery", "Boxes", "Front", "Arch", "Stair", "Columns"] else GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if nm.get_slice("_", 1) == "Brick":   # (a tunnel's vault is drawn from inside only: it must still keep the moon out)
			art.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		art.gi_mode = GeometryInstance3D.GI_MODE_DISABLED   # (built at match start: nothing to bake, and the outdoor GI ends above it)
		(rooms[id] as Node3D).add_child(art)
	whole.free()


func _dress(art: MeshInstance3D, floor_y: float) -> void:
	for s: int in art.mesh.get_surface_count():
		var cur: Material = art.mesh.surface_get_material(s)
		var m: Material = material(cur.resource_name if cur != null else "", floor_y)
		if m != null:
			art.set_surface_override_material(s, m)


## The game material of a slot of ours. Library slots as in WorldArt, with the dirt line on this room's own floor.
static func material(slot: String, floor_y: float) -> Material:
	var key: String = "%s|%d" % [slot, int(roundf(floor_y * 10.0))]
	if _mats.has(key):
		return _mats[key]
	var m: Material = null
	if slot.begins_with("th_"):
		m = _own(slot)
	elif slot.begins_with("lib_"):
		var lib: String = slot.substr(4).get_slice("__", 0)
		var ov: Dictionary = {"triplanar": false, "grime_floor_y": floor_y + 0.05, "grime_height": 0.8}
		if slot.contains("__"):
			var lt: Array = MaterialLibrary.entry(lib).get("tint", [1.0, 1.0, 1.0])
			var c: Color = Color("#" + slot.get_slice("__", 1))
			ov["tint"] = [float(lt[0]) * c.r * 1.6, float(lt[1]) * c.g * 1.6, float(lt[2]) * c.b * 1.6]
		if MaterialLibrary.has_key(lib):
			m = MaterialLibrary.build(lib, ov)
	if m == null:
		m = WorldArt.mat(slot)
	_mats[key] = m
	return m


static func _own(slot: String) -> Material:
	if _mats.has(slot):
		return _mats[slot]
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.resource_name = slot
	match slot:
		"th_sky":
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.albedo_color = Color(0.62, 0.76, 1.0) * 1.15
		"th_glass":
			m.albedo_color = Color(0.5, 0.36, 0.14)
			m.emission_enabled = true
			m.emission = Color(0.86, 0.6, 0.26)
			m.emission_energy_multiplier = 0.4
			m.roughness = 0.35
		"th_mirror":
			m.albedo_color = Color(0.34, 0.37, 0.39)
			m.metallic = 0.92
			m.roughness = 0.16
		"th_bulb", "th_shade", "th_lens":
			m.albedo_color = Color(0.72, 0.66, 0.54) if slot != "th_lens" else Color(0.5, 0.5, 0.46)
			m.roughness = 0.3
			m.emission_enabled = true
			m.emission = Color(1.0, 0.74, 0.42)
			m.emission_energy_multiplier = 0.05
		"th_star":
			m.albedo_color = Color(0.86, 0.78, 0.56)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.86, 0.55)
			m.emission_energy_multiplier = 0.0
			m.roughness = 0.5
		"th_lamp_red", "th_lamp_green":
			m.albedo_color = Color(0.5, 0.05, 0.03) if slot.ends_with("red") else Color(0.05, 0.4, 0.1)
			m.emission_enabled = true
			m.emission = Color(1.0, 0.14, 0.08) if slot.ends_with("red") else Color(0.2, 1.0, 0.35)
			m.emission_energy_multiplier = 1.0
		_:
			var path: String = PICTURES % slot
			if ResourceLoader.exists(path):
				m.albedo_texture = load(path) as Texture2D
			m.roughness = 0.62 if slot.begins_with("th_portrait") else 0.95
			if slot.begins_with("th_bill"):
				m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				m.alpha_scissor_threshold = 0.5
				m.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mats[slot] = m
	return m


func _collision(mi: MeshInstance3D, id: String) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Solid_" + id
	body.collision_layer = 1
	body.collision_mask = 0
	body.transform = mi.transform
	var cs: CollisionShape3D = CollisionShape3D.new()
	cs.shape = mi.mesh.create_trimesh_shape()
	body.add_child(cs)
	add_child(body)


func _occluder(mi: MeshInstance3D, id: String) -> void:
	if GLSettings.is_compat():
		return
	var verts: PackedVector3Array = []
	var idx: PackedInt32Array = []
	for s: int in mi.mesh.get_surface_count():
		var a: Array = mi.mesh.surface_get_arrays(s)
		var at: int = verts.size()
		verts.append_array(a[Mesh.ARRAY_VERTEX])
		for i: int in a[Mesh.ARRAY_INDEX]:
			idx.append(at + i)
	var shape: ArrayOccluder3D = ArrayOccluder3D.new()
	shape.set_arrays(verts, idx)
	var o: OccluderInstance3D = OccluderInstance3D.new()
	o.name = "Occluder_" + id
	o.occluder = shape
	o.transform = mi.transform
	if rooms.has(id):
		(rooms[id] as Node3D).add_child(o)


# ---------------------------------------------------------------- zones, walking, doors, the dead

func _zones() -> void:
	var i: int = 0
	for z: Dictionary in cfg["zones"]:
		var lo: Vector3 = v3(z["min"])
		var hi: Vector3 = v3(z["max"])
		var v: ZoneVolume = ZoneVolume.new()
		v.name = "Zone_%d" % i
		v.zone_id = StringName(str(z["id"]))
		v.size = Vector3(hi.x - lo.x, hi.y - lo.y, hi.z - lo.z)
		v.position = Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5)
		add_child(v)
		i += 1


func _walk() -> void:
	if not ResourceLoader.exists(NAV):
		push_error("[theater] no walk mesh: run gen_theater_nav")
		return
	var r: NavigationRegion3D = NavigationRegion3D.new()
	r.name = "Walk"
	r.navigation_mesh = load(NAV) as NavigationMesh
	add_child(r)


func _doors() -> void:
	for row: Dictionary in cfg["doors"]:
		var d: BuyDoor = BuyDoor.new()
		d.name = "Door_" + str(row["id"])
		d.door_id = StringName(str(row["id"]))
		d.label = str(row["name"])
		d.cost = int(row["cost"])
		d.size = v3(row["size"])
		d.opens_zone = StringName(str(row["zones"][0]))
		d.also_opens = PackedStringArray((row["zones"] as Array).slice(1))
		d.link_group = StringName(str(row.get("link", "")))
		d.position = v3(row["pos"])
		d.rotation.y = deg_to_rad(float(row["yaw"]))
		add_child(d)
		doors[str(row["id"])] = d
		var l: NavigationLink3D = NavigationLink3D.new()
		l.name = "Way_" + str(row["id"])
		var out: Vector3 = Vector3(sin(d.rotation.y), 0.0, cos(d.rotation.y)) * float(cfg.get("link_half_m", 0.95))
		var extra: Array = row.get("way", [])
		l.start_position = d.position - out if extra.is_empty() else v3(extra[0])
		l.end_position = d.position + out if extra.is_empty() else v3(extra[1])
		l.bidirectional = true
		l.enabled = false
		add_child(l)
		links[str(row["id"])] = l


func _spawns() -> void:
	var i: int = 0
	for row: Dictionary in cfg["spawns"]:
		var s: ZombieSpawn = ZombieSpawn.new()
		s.name = "Rise_%d" % i
		s.kind = &"ground"
		s.zone_id = StringName(str(row["zone"]))
		s.player_zone_only = true
		s.reach_m = float(cfg.get("spawn_reach_m", 30.0))
		s.position = v3(row["pos"])
		add_child(s)
		i += 1


# ---------------------------------------------------------------- what is for sale

func _put(n: Node3D, nm: String, row: Dictionary) -> void:
	n.name = nm
	n.position = v3(row["pos"])
	n.rotation.y = deg_to_rad(float(row.get("yaw", 0.0)))
	add_child(n)


func _stock() -> void:
	var stock: Dictionary = cfg["stock"]
	for row: Dictionary in stock["guns"]:
		var g: WallBuy = WallBuy.new()
		g.weapon_id = StringName(str(row["weapon"]))
		g.set_price = int(row.get("price", 0))
		_put(g, "WallBuy_Hollow_" + str(row["weapon"]), row)
	for row2: Dictionary in stock["ammo"]:
		var a: AmmoBox = AmmoBox.new()
		a.box_name = str(row2["name"])
		_put(a, "Ammo_" + str(row2["name"]).replace(" ", ""), row2)
	_put(ArmorersBench.new(), "WorkshopBench", stock["bench"])
	var c: Crucible = Crucible.new()
	c.needs_power = true
	c.requiem = false
	_put(c, "TheaterCrucible", stock["crucible"])
	var first: int = 0
	for n: Node in get_tree().get_nodes_in_group(&"crate_spots"):
		if map.is_ancestor_of(n):
			first = maxi(first, int(n.get(&"spot_index")) + 1)
	for row3: Dictionary in stock["crates"]:
		var box: MysteryCrate = MysteryCrate.new()
		box.spot_index = first
		box.can_start = false
		box.spot_name = str(row3["name"])
		box.outdoors = 0
		first += 1
		_put(box, "Crate_" + str(row3["name"]).replace(" ", ""), row3)


## After the map has dealt its own tonics (PerkLayout): the theatre's are second machines of four of them, on fixed
## places, as Kaltenbrunn has its own under the One Front. They never move with the deal.
func stock_tonics() -> void:
	for row: Dictionary in cfg["stock"]["perks"]:
		var m: PerkMachine = PerkMachine.new()
		m.perk_id = StringName(str(row["perk"]))
		m.add_to_group(&"theater_perks")   # (PerkLayout leaves these where they are)
		_put(m, "Perk_Hollow_" + str(row["perk"]), row)


# ---------------------------------------------------------------- bills and lettering

func _pictures() -> void:
	for b: Dictionary in cfg["bills"]:
		var q: QuadMesh = QuadMesh.new()
		var h: float = float(b["h"])
		q.size = Vector2(h * 2.0 / 3.0, h)
		q.material = material("th_bill_%d" % int(b["bill"]), 0.0)
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = q
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = v3(b["at"])
		mi.rotation = Vector3(0.0, deg_to_rad(float(b["yaw"]) + 180.0), deg_to_rad(float(hash(str(b["at"])) % 7) - 3.0) * 0.6)
		(rooms[str(b["room"])] as Node3D).add_child(mi)
	for s: Dictionary in cfg["signs"]:
		var l: Label3D = Label3D.new()
		l.text = str(s["text"])
		l.font = load("res://assets/third_party/google_fonts/old-standard-tt/OldStandard-Bold.ttf") as Font if str(s["style"]) == "gilt" else MenuKit.font("stamp")
		l.font_size = 96
		l.pixel_size = float(s["h"]) / 68.0
		l.modulate = Color(0.86, 0.66, 0.3) if str(s["style"]) == "gilt" else Color(0.74, 0.7, 0.6, 0.86)
		l.outline_size = 10 if str(s["style"]) == "gilt" else 0
		l.outline_modulate = Color(0.13, 0.07, 0.03)
		l.shaded = true
		l.double_sided = false
		l.alpha_cut = Label3D.ALPHA_CUT_OPAQUE_PREPASS
		l.position = v3(s["at"])
		l.rotation.y = deg_to_rad(float(s["yaw"]) + 180.0)
		(rooms[str(s["room"])] as Node3D).add_child(l)


# ---------------------------------------------------------------- while the match runs

## The room a point (the map's frame) is in, "" outside the house.
func room_at(p: Vector3) -> String:
	var q: Vector3 = p - global_position
	for id: String in boxes:
		if (boxes[id] as AABB).has_point(q):
			return id
	return ""


func holds(p: Vector3) -> bool:
	return room_at(p) != ""


## From the two tunnels' ends the Deep outside can still be seen.
func sees_out(p: Vector3) -> bool:
	return room_at(p) in ["TunnelA", "TunnelB"]


## What the story wants next, for the line InnDeep writes over the view ("" when it is told).
func task() -> String:
	return Devices.task()


func _process(delta: float) -> void:
	_t -= delta
	if _t > 0.0:
		return
	_t = 0.12
	for id: String in links:
		var l: NavigationLink3D = links[id]
		var open: bool = not (doors[id] as BuyDoor).blocks()
		if l.enabled != open:
			l.enabled = open
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam == null:
		return
	var eye: Vector3 = cam.global_position
	var reach: Dictionary = cfg["reach"]
	var now: bool = eye.y < float(reach["below_y"]) and eye.x > float(reach["x"][0]) and eye.x < float(reach["x"][1]) and eye.z > float(reach["z"][0]) and eye.z < float(reach["z"][1])
	if now != near:
		near = now
		lights.set_near(near)
		if not near:
			eye_room = ""
			for r: Node3D in rooms.values():
				r.visible = false
	if not near:
		return
	var here: String = room_at(eye)
	if here != eye_room or not _shown_once:
		_shown_once = true
		eye_room = here
		_show(here)
	_bed(eye, 0.12)


var _shown_once: bool = false


## From outside (the Tally Room, the galleries) only the two tunnels and what lies straight behind them can be seen.
func _show(here: String) -> void:
	var away: Array = _hidden.get(here, [])
	for id: String in rooms:
		(rooms[id] as Node3D).visible = not away.has(id) if here != "" else id in ["TunnelA", "TunnelB"]
	lights.rooms_changed()


func _bed(eye: Vector3, dt: float) -> void:
	_bed_t -= dt
	if _bed_t > 0.0 or eye_room == "":
		return
	var beds: Dictionary = cfg["beds"]
	_bed_t = randf_range(float(beds["every_s"][0]), float(beds["every_s"][1]))
	var list: Array = beds["list"]
	for i: int in list.size():
		_bed_i = (_bed_i + 1) % list.size()
		var b: Array = list[_bed_i]
		if (rooms[str(b[1])] as Node3D).visible and AudioDirector.has_sound(str(b[0])):
			AudioDirector.play_3d(str(b[0]), global_position + v3(b[2]), float(b[3]))
			return


## The pause map and the minimap (InnDeep.floor_plan, whose own copy of the chart this fills in).
func chart(md: MapData) -> void:
	preload("res://gravelight/world/theater/theater_chart.gd").paint(self, md)


## What is underfoot (SurfaceTable): boards on the stage and the balcony, carpet reads as cloth, stone below.
func surface_at(p: Vector3) -> String:
	match room_at(p):
		"Stage", "Balcony", "Booth", "Workshop", "Dressing": return "wood"
		"": return ""
		_: return "stone"
