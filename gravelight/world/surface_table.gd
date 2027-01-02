class_name SurfaceTable
extends RefCounted
## UPDATE 25 (T-354): the ONE floor-surface table of the player's footsteps and the ejected brass. Everything it
## knows is data (data/gravelight/gunfeel.json move_sound.surfaces): the declared surfaces, the aliases (an impact
## surface such as "plaster" or "sand" answers with a declared one), the ordered name rules the old Player constants
## held (METAL_HINTS, HAY_HINTS, STONE_HINTS, WOOD_HINTS), what open and roofed "Ground" is on each map, and the map's
## default floor. Impacts (vfx.json surfaces) and the zombies' steps (anim.json footsteps) keep their own tables;
## their names are all declared here or aliased, which test_u25_move_sound pins.
##
## classify(node)            the node's surface by meta, body type and name rules ("ground" = decide by the sky)
## resolve(collider, at, ..) the final answer: a declared surface, "ground" settled by a ray up
## footstep_key / brass_key  the audio.json key that surface plays (footstep_<s>, brass_tink_<s>, ...)

const GROUND: String = "ground"


## Position-dependent finishes for the shared mine floor. Remote actors
## can sample them without another physics ray or an extra network field.
static func gallery_under(body: Node3D) -> String:
	# Skip surface actors cheaply. The gallery owns its exact vertical limits.
	if not body.is_inside_tree() or body.global_position.y >= 0.0:
		return ""
	var theater: HollowTheater = HollowTheater.current(body.get_tree())
	if theater != null and theater.holds(body.global_position):
		return theater.surface_at(body.global_position)
	var line := body.get_tree().get_first_node_in_group(&"gallery_surfaces")
	return line.surface_at(body.global_position) if line != null else ""


static func cfg() -> Dictionary:
	return (GLData.table("gunfeel")["move_sound"] as Dictionary)["surfaces"]


static func declared() -> Array:
	return cfg()["declared"] as Array


static func is_declared(surface: String) -> bool:
	return declared().has(surface)


## A surface name through the alias table; "" when it is neither declared nor aliased to a declared one.
static func canonical(surface: String) -> String:
	var c: Dictionary = cfg()
	if is_declared(surface):
		return surface
	var a: String = str((c["alias"] as Dictionary).get(surface, ""))
	return a if is_declared(a) else ""


## What a map's floors are when nothing else says (the map's default).
static func default_for_map(map_id: StringName) -> String:
	var d: Dictionary = cfg()["default"]
	return str(d.get(String(map_id), d["default"]))


## The node's surface from its (or its parent's) "surface" meta, a moving body (metal), then the ordered name rules.
## "ground" = an open-air floor still to settle (see resolve); otherwise a declared surface.
static func classify(n: Node, map_id: StringName = GameState.map_id) -> String:
	if n == null:
		return default_for_map(map_id)
	var c: Dictionary = cfg()
	for m: Node in [n, n.get_parent()]:
		if m != null and m.has_meta("surface"):
			var s: String = canonical(str(m.get_meta("surface")))
			if s != "":
				return s
	if n is AnimatableBody3D:
		return str(c["animatable"])
	return classify_name(String(n.name).to_lower(), map_id)


static func classify_name(lname: String, map_id: StringName = GameState.map_id) -> String:
	var rules: Array = (cfg()["map_rules"] as Dictionary).get(String(map_id), []) as Array
	rules = rules + (cfg()["rules"] as Array)
	for r: Variant in rules:
		var rule: Dictionary = r
		for h: Variant in rule.get("contains", []):
			if lname.contains(str(h)):
				return str(rule["surface"])
		for b: Variant in rule.get("begins", []):
			if lname.begins_with(str(b)):
				return str(rule["surface"])
	return default_for_map(map_id)


## The surface under `at` for a collider: classify(), and "ground" settled by one ray up (open sky = the map's open
## ground, a roof = the map's roofed floor, a straw roof = hay). `exclude` keeps the caller's own body out of the ray.
static func resolve(collider: Object, at: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID] = [], map_id: StringName = GameState.map_id) -> String:
	var n: Node = collider as Node
	if n == null:
		return default_for_map(map_id)
	var s: String = classify(n, map_id)
	if s != GROUND:
		return s
	return settle_ground(at, space, exclude, map_id)


static func settle_ground(at: Vector3, space: PhysicsDirectSpaceState3D, exclude: Array[RID], map_id: StringName) -> String:
	var g: Dictionary = cfg()["ground"]
	var open_s: String = str((g["open"] as Dictionary).get(String(map_id), (g["open"] as Dictionary)["default"]))
	var roofed: String = str((g["roofed"] as Dictionary).get(String(map_id), (g["roofed"] as Dictionary)["default"]))
	if space == null:
		return roofed
	var probe: Dictionary = g["probe"]
	var from: Vector3 = at + Vector3.UP * float(probe["from_m"])
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * float(probe["len_m"]), 1, exclude)
	var roof: Dictionary = space.intersect_ray(q)
	if roof.is_empty():
		return open_s
	var rn: Node = roof.get("collider") as Node
	if rn != null:
		var lname: String = String(rn.name).to_lower()
		for h: Variant in (g["straw_roofs"] as Array):
			if lname.contains(str(h)):
				return str(g["straw"])
	return roofed


## The footstep key of a surface (footstep_<surface>); a surface with no sound falls back to the map default's.
static func footstep_key(surface: String) -> String:
	var k: String = "footstep_" + surface
	if AudioDirector.has_sound(k):
		return k
	return "footstep_" + default_for_map(GameState.map_id)


## The landing sound of `kind` (&"brass", &"hull", &"clip") on a surface: its own key, else the surface's brass key,
## else the kind's stone key, else the legacy single tink.
static func brass_key(kind: String, surface: String) -> String:
	var keys: Dictionary = (cfg()["brass_keys"] as Dictionary)
	var prefix: String = str(keys.get(kind, keys["brass"]))
	for k: String in [prefix + surface, str(keys["brass"]) + surface, prefix + "stone", str(keys["legacy"])]:
		if AudioDirector.has_sound(k):
			return k
	return ""
