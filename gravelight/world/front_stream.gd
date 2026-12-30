extends Node
## Cosmetic residency belongs to the viewer. A host on the other side of
## the world must continue to simulate the valley's doors, AI and quests.
var map: Node3D
var cfg: Dictionary
var _left := 0.0
var _static: Array[Array] = [[],[]]
var _containers: Array[Node] = []
var _cursor := [0,0]
var _resident := [true,true]
var _batches: Array[Array] = [[],[]]
var _first := -1
var _heard := false
## T-565: the places past the first two stream by the same two means, each with its own rectangle and margins:
## {rect, warm, release, resident, cursor, leaves: [[mesh, its holder]], branches, view}.
var _sets: Array[Dictionary] = []
## T-610 (the owner, 29 December: "When in the air the map is glitched out and it doesn't load some parts"): the margins
## are a walker's. From the air every district can be seen from every other, so while a flight camera looks, or any eye
## is this high, none is put away, and what comes back is drawn for the air (FlightView.take_in).
const HIGH_M := 22.0
var _aloft := false
const INN := 0
const MINE := 1
const ROAD := 2
const World := preload("res://gravelight/world/front_world.gd")

static func attach(root: Node3D, links: Dictionary) -> void:
	var driver = new()
	driver.name = "FrontStream"
	driver.map = root
	driver.cfg = links
	root.add_child(driver)
	# Wait for the material, shadow and ViewCells passes to collect the baked hierarchy.
	root.get_tree().process_frame.connect(driver._prepare,CONNECT_ONE_SHOT)

static func rect(a: Array) -> Rect2:
	return Rect2(a[0],a[1],a[2],a[3])

static func district(p: Vector3, links: Dictionary) -> int:
	var pos := Vector2(p.x,p.z)
	var path: Array = links.road.points
	if p.y >= float(links.mine_depth) and rect(links.road_rect).has_point(pos) \
			and pos.x >= float(path[3][0]) and pos.y >= float(path[2][2]) and pos.y < float(path[-1][2]):
		return ROAD
	if rect(links.valley_rect).has_point(pos) or rect(links.strip_rect).has_point(pos):
		return MINE
	# T-565: a third place and its road bring their own numbers (world_links.json "districts").
	if links.has("districts"):
		var more := World.extra_region(links, pos)
		if more >= 0:
			return more
	return INN

func _prepare() -> void:
	for i in 2:
		var root: Node = map if i == INN else map.get_node("Kaltenbrunn")
		var holder := root.get_node_or_null("StaticBatches")
		_containers.append(holder)
		if holder:
			for child: Node in holder.get_children():
				if child is MeshInstance3D and child.get_child_count() == 0 and child.get_script() == null:
					_static[i].append(child)
		for key in ["Dressing","Decals","StaticBatches","LibraryProps","Snowfall","DustMotes","AirfieldLights"]:
			var obj := root.get_node_or_null(key) as Node3D
			if obj != null and obj.visible:
				_batches[i].append(obj)
	_more()
	# Do not detach gameplay. Remove far render instances from the active
	# scenario using the parent visibility flag and Godot's visibility tree.
	_refresh()


## T-565: a further district (the harbour). Its static batches sit in visibility groups that its own ViewCells
## shows and hides, so the groups' holders are left alone: the leaves under them stream. The groups the district's
## data names as its shell stay until the far margin (a bunker is seen from further than a mine yard).
func _more() -> void:
	for row: Dictionary in World.rows(cfg):
		if int(row.region) <= 2 or str(row.get("adapter", "")) == "":
			continue
		var mount := map.get_node_or_null(str(row.node)) as Node3D
		if mount == null:
			continue
		var spec: Dictionary = ((load(str(row.adapter)) as GDScript).call(&"cfg") as Dictionary).get("stream", {})
		var shell: Array = spec.get("shell", [])
		var near := {"rect": row.rects[0], "warm": float(cfg.stream.warm_m), "release": float(cfg.stream.release_m),
			"resident": true, "cursor": 0, "leaves": [], "branches": [], "view": mount.get_node_or_null("ViewCells")}
		var far := {"rect": row.rects[0], "warm": float(spec.get("far_warm_m", cfg.stream.warm_m)),
			"release": float(spec.get("far_release_m", cfg.stream.release_m)),
			"resident": true, "cursor": 0, "leaves": [], "branches": [], "view": null}
		var holder := mount.get_node_or_null("StaticBatches")
		if holder:
			for group: Node in holder.get_children():
				var into: Dictionary = far if shell.has(String(group.name)) else near
				for child: Node in group.get_children():
					if child is MeshInstance3D and child.get_child_count() == 0 and child.get_script() == null:
						(into.leaves as Array).append([child, group])
		var keys: Array = ["Dressing", "Decals", "LibraryProps", "Snowfall", "DustMotes", "AirfieldLights"]
		keys.append_array(spec.get("more", []))
		for key: String in keys:
			var obj := mount.get_node_or_null(key) as Node3D
			if obj != null and obj.visible:
				(near.branches as Array).append(obj)
		for key: String in spec.get("far", []):
			var obj := mount.get_node_or_null(key) as Node3D
			if obj != null and obj.visible:
				(far.branches as Array).append(obj)
		_sets.append(near)
		_sets.append(far)

# Detaching static leaves unregisters their rendering instances. Keep reusable
# meshes and materials warm, restore the same instance references for ViewCells.
# Never take a collider, script, net target or navigation region out of the world.
func _stream_step() -> void:
	var fv: FlightView = FlightView.of(get_tree()) if _aloft else null
	for i in _containers.size():
		var budget := int(cfg.stream.batch_per_frame) * (3 if _aloft else 1)
		while budget > 0 and _cursor[i] < _static[i].size():
			var item: Node = _static[i][_cursor[i]]
			_cursor[i] += 1
			if not is_instance_valid(item):
				continue
			if _resident[i] and not item.get_parent():
				_containers[i].add_child(item)
				if fv != null:
					fv.take_in(item)
			elif not _resident[i] and item.get_parent() == _containers[i]:
				_containers[i].remove_child(item)
			budget -= 1
	for s: Dictionary in _sets:
		var budget := int(cfg.stream.batch_per_frame) * (3 if _aloft else 1)
		var leaves: Array = s.leaves
		while budget > 0 and int(s.cursor) < leaves.size():
			var pair: Array = leaves[s.cursor]
			s.cursor = int(s.cursor) + 1
			var item: Node = pair[0]
			var home: Node = pair[1]
			if not is_instance_valid(item) or not is_instance_valid(home):
				continue
			if s.resident and not item.get_parent():
				home.add_child(item)
				if fv != null:
					fv.take_in(item)
			elif not s.resident and item.get_parent() == home:
				home.remove_child(item)
			budget -= 1

func _exit_tree() -> void:
	for cache: Array in _static:
		for item: Variant in cache:
			if is_instance_valid(item) and not item.get_parent():
				item.free()
	for s: Dictionary in _sets:
		for pair: Array in s.leaves:
			if is_instance_valid(pair[0]) and not (pair[0] as Node).get_parent():
				(pair[0] as Node).free()

## Whether this eye looks at the map from above (pure but for the group).
static func aloft(camera: Camera3D) -> bool:
	return camera != null and (camera.is_in_group(&"flight_camera") or camera.global_position.y > HIGH_M)


func _process(dt: float) -> void:
	var up := aloft(get_viewport().get_camera_3d())
	if up != _aloft:   # (at once: a jet is off the ground before the next look round)
		_aloft = up
		_left = 0.0
	_stream_step()
	_left -= dt
	if _left <= 0.0:
		_left = float(cfg.stream.check_s)
		_refresh()

func _refresh() -> void:
	var camera := get_viewport().get_camera_3d()
	var p: Player = map.get("player")
	if not is_instance_valid(p):
		return
	var eye: Vector3 = camera.global_position if camera else p.global_position
	var at := Vector2(eye.x,eye.z)
	for i in 2:
		var margin := float(cfg.stream.release_m if _resident[i] else cfg.stream.warm_m)
		var active := _aloft or rect(cfg.inn_rect if i == INN else cfg.valley_rect).grow(margin).has_point(at)
		if active != _resident[i]:
			_resident[i] = active
			_cursor[i] = 0
			for item: Node3D in _batches[i]:
				if is_instance_valid(item):
					item.visible = active
	for s: Dictionary in _sets:
		var margin := float(s.release if s.resident else s.warm)
		var active := _aloft or (s.rect as Rect2).grow(margin).has_point(at)
		if active != bool(s.resident):
			s.resident = active
			s.cursor = 0
			for item: Node3D in s.branches:
				if is_instance_valid(item):
					item.visible = active
			if active and s.view != null and is_instance_valid(s.view):
				(s.view as Node).call(&"resync")   # (a branch the cells also switch goes back to what the cell says)
	var area := district(p.global_position,cfg)
	if area == ROAD or World.is_road(cfg, area) or not p.is_alive():
		return
	if _first == -1:
		_first = area
	if _first != area and not _heard and map.get("hud") != null:
		_heard = true
		if area < (cfg.crossing as Array).size():
			GLVO.play_local(StringName(cfg.crossing_vo[area]))
			map.get("hud").show_banner(str(cfg.crossing[area]),float(cfg.crossing_hold_s))
		else:   # T-565: a place past the first two words its own crossing (world_links.json crossing_more)
			var more: Dictionary = (cfg.get("crossing_more", {}) as Dictionary).get(str(area), {})
			if not more.is_empty():
				GLVO.play_local(StringName(str(more.vo)))
				map.get("hud").show_banner(str(more.text),float(cfg.crossing_hold_s))
