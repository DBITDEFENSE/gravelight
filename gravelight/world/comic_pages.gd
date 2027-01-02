class_name ComicPages
extends Node
## T-582 (the owner: "have the players collect pages of the comic as they play"). Past its first page, a map's
## loading comic (LoadingComic) is found in matches on that map: every few rounds one page turns up not far from the
## player, somewhere the player can walk to, as a sheet with a violet glint (ComicPagePickup). Picked up, it is filed
## in the profile (ProfileSave.add_comic_page) and the next loading card of that map shows it. Pages come in reading
## order, one lies about at a time, and a match gives at most `per_match`. A page comes a few seconds into its round
## (`delay_s`), after the round's own banner. Like Intel, a page is personal: in co-op every peer has its own and
## nothing is sent. A joined match gives the pages of the district it started in.
## Tuning: data/gravelight/loading_comics.json "collect".

var map: Node3D = null
var key: String = ""
var total: int = 0
## This match: how many pages were put down, and the one that lies about now.
var placed: int = 0
var live: ComicPagePickup = null
var _first_round: int = -1
## Seconds until the page that is on its way is put down (< 0: none is).
var _wait_s: float = -1.0
var _tries: int = 0
var _room_shape: CapsuleShape3D = null


static func rules() -> Dictionary:
	return LoadingComic.cfg().get("collect", {}) as Dictionary


## Pure: is a page due at the start of this round (counted from the map's first round in the match, from 1)?
static func due(round_in_map: int, first: int, every: int) -> bool:
	return round_in_map >= first and (round_in_map - first) % maxi(1, every) == 0


## Pure: the next page to find, in reading order (-1: the comic is complete).
static func next_missing(count: int, found: Array, free: int) -> int:
	for i: int in count:
		if i >= free and not found.has(i):
			return i
	return -1


## Watches `m`'s rounds when its comic has pages to find (null otherwise: no comic, collecting off, a tool's run).
static func attach(m: Node3D) -> ComicPages:
	if m == null or LoadingComic.disabled or not LoadingComic.collecting():
		return null
	var k: String = MapCards.district_of(str(m.get("map_id")))
	var n: int = LoadingComic.pages_for(k).size()
	if n == 0:
		return null
	var c: ComicPages = ComicPages.new()
	c.name = "ComicPages"
	c.map = m
	c.key = k
	c.total = n
	m.add_child(c)
	return c


func _ready() -> void:
	set_physics_process(false)
	GLBus.round_started.connect(_on_round)


## T-638: a page built and drawn once behind the loading card (HitchWarm), too small to see: the first one of a match
## took 59 ms in the tick that put it down, and its two materials' pipelines the frame after. False: none to find here.
static func warm(map_root: Node, warmer: Node3D) -> bool:
	var me: ComicPages = null
	for n: Node in map_root.get_children():
		if n is ComicPages:
			me = n as ComicPages
	if me == null or me.to_find() < 0:
		return false
	var p: ComicPagePickup = ComicPagePickup.new()
	p.comic_key = me.key
	p.page = me.to_find()
	p.total = me.total
	warmer.add_child(p)
	p.remove_from_group(&"interactables")
	p.area.free()
	for n: Node in p.find_children("*", "", true, false):
		if n is Light3D:
			(n as Light3D).visible = false
		elif n is MeshInstance3D:   # (a billboard takes no scale from its node)
			((n as MeshInstance3D).mesh as QuadMesh).size = Vector2.ONE * RenderWarm.SCALE
	return true


func to_find() -> int:
	return next_missing(total, ProfileSave.comic_pages(key), int(rules().get("free_pages", 1)))


## Is a page on its way (due, not put down yet)?
func pending() -> bool:
	return _wait_s >= 0.0


func _on_round(n: int, _special: bool) -> void:
	if _first_round < 0:
		_first_round = n
	var r: Dictionary = rules()
	if pending() or is_instance_valid(live) or placed >= int(r.get("per_match", 3)):
		return
	if due(n - _first_round + 1, int(r.get("first_round", 2)), int(r.get("every_rounds", 2))):
		place(float(r.get("delay_s", 6.0)))


## Puts the next missing page down near the player, `delay` seconds from now (tools call it too).
func place(delay: float = 0.0) -> void:
	if to_find() < 0 or pending() or not is_inside_tree():
		return
	_wait_s = maxf(0.0, delay)
	_tries = 0
	set_physics_process(true)


func _stop() -> void:
	_wait_s = -1.0
	set_physics_process(false)


func _physics_process(delta: float) -> void:
	_wait_s = maxf(0.0, _wait_s - delta)
	if _wait_s > 0.0:
		return
	var page: int = to_find()
	var player: Node3D = (map.get("player") as Node3D) if is_instance_valid(map) else null
	if page < 0 or player == null:
		_stop()
		return
	var rid: RID = map.get_world_3d().navigation_map
	if NavigationServer3D.map_get_iteration_id(rid) == 0:
		_tries += 1   # the map's navmesh is not up yet
		if _tries > 600:
			_stop()
		return
	if not _look(player.global_position, rid):
		return   # still looking
	var spot: Vector3 = _found
	_stop()
	if spot == Vector3.INF:
		return   # nowhere good this time: the next due round tries again
	var p: ComicPagePickup = ComicPagePickup.new()
	p.name = "ComicPage%d" % (page + 1)
	p.comic_key = key
	p.page = page
	p.total = total
	map.add_child(p)
	p.global_position = spot
	live = p
	placed += 1
	print("[comic_pages] %s: page %d of %d lies at %s" % [key, page + 1, total, str(spot.snappedf(0.1))])
	var hud: Node = get_tree().get_first_node_in_group(&"hud")
	if hud != null:
		hud.call("show_banner", str(rules().get("turned_up", "A PAGE OF THE COMIC HAS TURNED UP")), 3.0)


## Pure: may a page lie at a point of zone `zone`? Not outside the map's zones; with `open_only`, only in a zone the
## squad has opened (a page is not put behind a door nobody has paid for).
static func zone_ok(zone: StringName, open_zones: Dictionary, open_only: bool) -> bool:
	return zone != &"" and (not open_only or open_zones.has(zone))


## Pure: is `p` at least `gap` from every one of `others` (the things a player can use)?
static func clear_of(p: Vector3, others: Array[Vector3], gap: float) -> bool:
	for o: Vector3 in others:
		if o.distance_to(p) < gap:
			return false
	return true


## A point on the floor the player can walk to, between `min_distance_m` and `max_distance_m` from `here`, in a zone
## that is open, `clear_m` from anything else the player can use (the key that takes the page must not open a door)
## and with room for the page to hang (not inside a crate or a barrel the navmesh runs under); failing that anywhere
## in the open zones, then anywhere in the map's zones (as Intel is placed). Vector3.INF: none found. Called from the
## physics tick (it asks the physics space where the floor is and what stands on it).
## T-638: a few tries a tick (LOOK_US) and not all at once: on One Front the whole search took 172 ms, in the seventh
## second of a round. True when it is over: `_found` is the place, or Vector3.INF.
const LOOK_US: int = 1500
var _found: Vector3 = Vector3.INF
var _look_i: int = -1
var _used: Array[Vector3] = []


func _look(here: Vector3, rid: RID) -> bool:
	var tree: SceneTree = get_tree()
	var space: PhysicsDirectSpaceState3D = map.get_world_3d().direct_space_state
	var r: Dictionary = rules()
	var near: float = float(r.get("min_distance_m", 8.0))
	var far: float = maxf(near + 1.0, float(r.get("max_distance_m", 40.0)))
	var gap: float = float(r.get("clear_m", 3.0))
	if _look_i < 0:
		_look_i = 0
		_found = Vector3.INF
		_used.clear()
		for n: Node in tree.get_nodes_in_group(&"interactables"):
			if n is Node3D and (n as Node3D).is_inside_tree():
				_used.append((n as Node3D).global_position)
		return false
	var t0: int = Time.get_ticks_usec()
	var from: Vector3 = NavigationServer3D.map_get_closest_point(rid, here)
	while _look_i < 480 and Time.get_ticks_usec() - t0 < LOOK_US:
		var i: int = _look_i
		_look_i += 1
		var at: Vector3 = Vector3.INF
		if i < 80:   # near the player, where they can walk to
			var a: float = randf() * TAU
			var d: float = randf_range(near, far)
			var q: Vector3 = here + Vector3(cos(a) * d, 0.0, sin(a) * d)
			var c: Vector3 = NavigationServer3D.map_get_closest_point(rid, q)
			if c == Vector3.ZERO or Vector2(c.x - q.x, c.z - q.z).length() > 3.0 or absf(c.y - here.y) > 12.0:
				continue
			if c.distance_to(here) < near or not clear_of(c, _used, gap) or not zone_ok(ZoneVolume.zone_at(tree, c), GameState.open_zones, true):
				continue
			var path: PackedVector3Array = NavigationServer3D.map_get_path(rid, from, c, true, 0x7FFFFFFF)
			if path.is_empty() or path[path.size() - 1].distance_to(c) > 1.0:
				continue
			at = c
		else:   # anywhere in the open zones, then anywhere in the map's
			var p: Vector3 = NavigationServer3D.map_get_random_point(rid, 0x7FFFFFFF, false)
			if p == Vector3.ZERO or p.distance_to(here) < near or not clear_of(p, _used, gap) or not zone_ok(ZoneVolume.zone_at(tree, p), GameState.open_zones, i < 280):
				continue
			at = p
		var f: Vector3 = _floor(space, at)
		if _room(space, f):
			_found = f
			_look_i = -1
			return true
	if _look_i >= 480:
		_look_i = -1
		return true
	return false


## The floor under a navmesh point (the navmesh floats a cell above the floor it was baked from).
func _floor(space: PhysicsDirectSpaceState3D, p: Vector3) -> Vector3:
	var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.2, p + Vector3.DOWN * 1.0, 1))
	return hit["position"] if not hit.is_empty() else p


## Is there room for a page to hang over a point of the floor: nothing of the world from shin to head height?
func _room(space: PhysicsDirectSpaceState3D, floor_p: Vector3) -> bool:
	if _room_shape == null:
		_room_shape = CapsuleShape3D.new()
		_room_shape.radius = 0.5
		_room_shape.height = 1.5
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = _room_shape
	q.transform = Transform3D(Basis.IDENTITY, floor_p + Vector3.UP * 1.05)
	q.collision_mask = 1
	return space.intersect_shape(q, 1).is_empty()
