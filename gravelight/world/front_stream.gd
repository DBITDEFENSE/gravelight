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
	# Do not detach gameplay. Remove far render instances from the active
	# scenario using the parent visibility flag and Godot's visibility tree.
	_refresh()

# Detaching static leaves unregisters their rendering instances. Keep reusable
# meshes and materials warm, restore the same instance references for ViewCells.
# Never take a collider, script, net target or navigation region out of the world.
func _stream_step() -> void:
	for i in _containers.size():
		var budget := int(cfg.stream.batch_per_frame)
		while budget > 0 and _cursor[i] < _static[i].size():
			var item: Node = _static[i][_cursor[i]]
			_cursor[i] += 1
			if not is_instance_valid(item):
				continue
			if _resident[i] and not item.get_parent():
				_containers[i].add_child(item)
			elif not _resident[i] and item.get_parent() == _containers[i]:
				_containers[i].remove_child(item)
			budget -= 1

func _exit_tree() -> void:
	for cache: Array in _static:
		for item: Variant in cache:
			if is_instance_valid(item) and not item.get_parent():
				item.free()

func _process(dt: float) -> void:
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
		var active := rect(cfg.inn_rect if i == INN else cfg.valley_rect).grow(margin).has_point(at)
		if active != _resident[i]:
			_resident[i] = active
			_cursor[i] = 0
			for item: Node3D in _batches[i]:
				if is_instance_valid(item):
					item.visible = active
	var area := district(p.global_position,cfg)
	if area == ROAD or not p.is_alive():
		return
	if _first == -1:
		_first = area
	if _first != area and not _heard and map.get("hud") != null:
		_heard = true
		GLVO.play_local(StringName(cfg.crossing_vo[area]))
		map.get("hud").show_banner(str(cfg.crossing[area]),float(cfg.crossing_hold_s))
