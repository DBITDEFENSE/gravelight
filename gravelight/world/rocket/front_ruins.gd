class_name FrontRuins
extends Node3D
## T-615: how a building of One Front comes down, and what stays of it. The buildings are not models of their own: they
## are part of merged meshes, some of them 60 m long. So each piece of a building (barrage.json: a rectangle of ground,
## how high its broken walls stay) gets a jagged surface over its ground, and everything of the map's own art that
## stands in the rectangle is cut along it: what is under it stays, what is over it falls (four quarters that drop and
## lean, or one that topples) and is gone. The cutting runs on a worker thread, rounds ahead and a little a frame, so
## the moment itself only swaps meshes.
## The solid shapes follow the same surface at once on every peer (it is seeded by the building's name): roofs, lintels
## and upper floors go, walls are shortened. The walk mesh lies on the ground floors and is not touched; an upper floor
## that has one stays ("floors"). Doors, windows, wall guns and tonics keep the wall they hang on.

const Cuts := preload("res://gravelight/world/rocket/surface_damage.gd")
const CELL: float = 1.1
const G: float = 8.6
## The map's own children that hold parts of buildings (and the districts' mounts).
const ROOTS: PackedStringArray = ["Navigation", "NavigationAirfield", "Dressing", "DressBatches", "LibraryProps", "StaticBatches", "Landscape",
	"MapAmbience", "Gameplay", "AirfieldLights", "Reactive", "HangarRefit", "EvacFront", "ControlTower", "InnTown", "Kaltenbrunn", "Totenhafen",
	"StartYardKaltenbrunn", "StartYardTotenhafen", "WorldMarks", "Ladders", "WallBuys", "ClimbLinks"]
const NEVER: PackedStringArray = ["Plot_wait", "ViewCells", "SiloField", "ZombieDirector", "Snowfall"]


class Job:
	var building: int = 0
	var row: Dictionary = {}
	var rect: Rect2
	var nx: int = 0
	var nz: int = 0
	var h: PackedFloat32Array = PackedFloat32Array()   # the cut's height over the lattice's corners
	var planes: Array[Plane] = []
	var lowest: float = 0.0
	var highest: float = 0.0
	var anchors: PackedVector3Array = PackedVector3Array()
	var entries: Array[Dictionary] = []
	var solids: Array[Array] = []      # [shape node, its shorter box or null, how far it moves]
	var stubs: Array[AABB] = []
	var multis: Array[Array] = []
	var scatters: Array[Node] = []
	var hides: Array[Node3D] = []
	var lamps: Array[Light3D] = []
	var gates: Array[Node3D] = []
	var links: Array[NavigationLink3D] = []
	var spawns: Array[Node3D] = []
	var rubble: Dictionary = {}
	var seats: PackedVector3Array = PackedVector3Array()   # where its fires stand

	func top_at(x: float, z: float) -> float:
		var i: int = clampi(int((x - rect.position.x) / CELL), 0, nx - 2)
		var k: int = clampi(int((z - rect.position.y) / CELL), 0, nz - 2)
		var a: int = k * nx + i
		return (h[a] + h[a + 1] + h[a + nx] + h[a + nx + 1]) * 0.25

	func holds(p: Vector3, margin: float = 0.0) -> bool:
		return rect.grow(margin).has_point(Vector2(p.x, p.z))


var map: MapRoot
var jobs: Array[Job] = []
var fallen: Dictionary = {}          # building index -> true
var gathered: bool = false
var _raised: bool = false
var stats: Dictionary = {"nodes": 0, "meshes": 0, "cut": 0, "recut": 0, "worker_ms": 0.0}
var _begun: bool = false
var _stack: Array[Node] = []
var _seen: Dictionary = {}
var _queue: Array[Array] = []        # [job, entry] still to be cut
var _batch: Array[Array] = []
var _work: Array[Dictionary] = []
var _task: int = -1
var _pieces: Array[Dictionary] = []
var _draws: bool = true
var _land: Node


static func attach(root: MapRoot, rows: Array) -> FrontRuins:
	var r: FrontRuins = FrontRuins.new()
	r.name = "FrontRuins"
	r.map = root
	r._draws = DisplayServer.get_name() != "headless"
	for i: int in rows.size():
		for p: Dictionary in (rows[i] as Dictionary).get("pieces", []):
			r.jobs.append(make_job(i, rows[i], p))
	root.add_child(r)
	r.set_process(false)
	return r


## The lattice of one piece: seeded by the building's name, so every peer cuts the same walls.
static func make_job(building: int, row: Dictionary, piece: Dictionary) -> Job:
	var j: Job = Job.new()
	j.building = building
	j.row = piece.merged(row)
	var a: Array = piece["rect"]
	j.rect = Rect2(float(a[0]), float(a[1]), float(a[2]), float(a[3]))
	j.nx = ceili(j.rect.size.x / CELL) + 1
	j.nz = ceili(j.rect.size.y / CELL) + 1
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(str(row["id"]) + str(a))
	var low: float = float(piece["low"])
	var high: float = float(piece["high"])
	for k: int in j.nz:
		for i: int in j.nx:
			var x: float = j.rect.position.x + i * CELL
			var z: float = j.rect.position.y + k * CELL
			# long swells with broken courses on them: a wall that lost its middle, not a saw
			var swell: float = 0.5 + 0.5 * sin(x * 0.61 + float(building) * 1.7) * cos(z * 0.53 - float(building))
			var y: float = lerpf(low, high, clampf(pow(swell, 1.6) * 0.75 + rng.randf() * 0.32, 0.0, 1.0))
			for f: Array in piece.get("floors", []):
				if Rect2(float(f[0]), float(f[1]), float(f[2]), float(f[3])).has_point(Vector2(x, z)):
					y += float(f[4])
			j.h.append(y)
	_level(j)
	return j


## The slanted top of every cell, and the two heights nothing is cut outside of.
static func _level(j: Job) -> void:
	j.planes.clear()
	j.lowest = INF
	j.highest = -INF
	for y: float in j.h:
		j.lowest = minf(j.lowest, y)
		j.highest = maxf(j.highest, y)
	for k: int in j.nz - 1:
		for i: int in j.nx - 1:
			var a: int = k * j.nx + i
			var x: float = j.rect.position.x + i * CELL
			var z: float = j.rect.position.y + k * CELL
			var p: Vector3 = Vector3(x, j.h[a], z)
			var n: Vector3 = (Vector3(x, j.h[a + j.nx], z + CELL) - p).cross(Vector3(x + CELL, j.h[a + 1], z) - p).normalized()
			j.planes.append(Plane(n, p))


# ---------------------------------------------------------------- ahead of time

func prepare() -> void:
	if _begun:
		return
	_begun = true
	_land = map.get_node_or_null("Landscape")
	for n: String in ROOTS:
		var c: Node = map.get_node_or_null(n)
		if c != null:
			_stack.append(c)
	for c: Node in map.get_children():
		if c is Light3D:
			_stack.append(c)
	set_process(true)


func ready_all() -> bool:
	return gathered and _queue.is_empty() and _task == -1 and (not _draws or jobs.all(func(j: Job) -> bool: return not j.rubble.is_empty() or fallen.has(j.building)))


func left() -> int:
	return _queue.size() + _batch.size()


func _process(delta: float) -> void:
	if _begun and not gathered:
		_walk(900)
	elif gathered:
		for j: Job in jobs:   # one piece's rubble a frame
			if _draws and j.rubble.is_empty() and not fallen.has(j.building):
				_rubble(j)
				break
		_cutting()
	if not _pieces.is_empty():
		_fall_on(delta)
	if ready_all() and _pieces.is_empty():
		set_process(false)


## Some nodes further through the map; at its end the walls' surfaces settle and the solid shapes are measured.
func _walk(budget: int) -> void:
	while budget > 0 and not _stack.is_empty():
		var n: Node = _stack.pop_back()
		budget -= 1
		if is_instance_valid(n) and _take(n):
			for c: Node in n.get_children():
				_stack.append(c)
	if not _stack.is_empty():
		return
	if not _raised:
		_raised = true
		_leaves()
		for j: Job in jobs:
			for p: Vector3 in j.anchors:
				_raise(j, p)
			_level(j)
		return
	_measure(budget)
	if not _shapes.is_empty():
		return
	for j: Job in jobs:
		_sift(j)
	_seen.clear()
	gathered = true


## The static meshes a streamed district has put away just now (FrontStream keeps them out of the tree).
func _leaves() -> void:
	var fs: Node = map.get_node_or_null("FrontStream")
	if fs == null or not _draws:
		return
	for i: int in (fs.get("_static") as Array).size():
		var home: Node3D = ((fs.get("_containers") as Array)[i]) as Node3D if i < (fs.get("_containers") as Array).size() else null
		for m: Variant in (fs.get("_static") as Array)[i]:
			if home != null and is_instance_valid(m) and not (m as Node).is_inside_tree():
				_mesh(m as MeshInstance3D, home.global_transform * (m as Node3D).transform)
	for s: Dictionary in fs.get("_sets"):
		for pair: Array in s["leaves"]:
			if is_instance_valid(pair[0]) and is_instance_valid(pair[1]) and not (pair[0] as Node).is_inside_tree():
				_mesh(pair[0] as MeshInstance3D, (pair[1] as Node3D).global_transform * (pair[0] as Node3D).transform)


## One node of the map; true to look at its children too.
func _take(n: Node) -> bool:
	stats["nodes"] += 1
	if NEVER.has(String(n.name)) or n.has_meta(&"ruin_keep"):
		return false
	if n is Interactable or n is PerkSpot:
		_anchor(n as Node3D)
		return false
	if n is CharacterBody3D or n is RigidBody3D or n is Skeleton3D or n is Area3D or n is ZoneVolume:
		return false
	if n is ZombieSpawn:
		for j: Job in jobs:
			if j.holds((n as Node3D).global_position):
				j.spawns.append(n as Node3D)
		return false
	if n is ShatterSet or n is PropScatter:
		for j: Job in jobs:
			j.scatters.append(n)
		return false
	if n is CollisionShape3D:
		_solid(n as CollisionShape3D)
		return false
	if n is NavigationLink3D:
		var l: NavigationLink3D = n as NavigationLink3D
		for j: Job in jobs:
			if j.holds(l.global_transform * l.start_position, 0.6) or j.holds(l.global_transform * l.end_position, 0.6):
				j.links.append(l)
		return false
	if n is Light3D:
		for j: Job in jobs:
			if j.holds((n as Node3D).global_position, 0.6) and (n as Node3D).global_position.y > 1.2:
				j.lamps.append(n as Light3D)
		return true
	if not _draws:
		return true
	if n is MeshInstance3D:
		_mesh(n as MeshInstance3D, (n as Node3D).global_transform)
	elif n is MultiMeshInstance3D:
		_multi(n as MultiMeshInstance3D)
	elif n is OccluderInstance3D:
		var by: MeshInstance3D = n.get_parent() as MeshInstance3D
		var box: AABB = by.global_transform * by.get_aabb() if by != null else AABB((n as Node3D).global_position, Vector3.ZERO)
		for j: Job in jobs:
			if box.end.y > j.lowest and j.rect.intersects(Rect2(box.position.x, box.position.z, maxf(box.size.x, 0.01), maxf(box.size.z, 0.01))):
				j.hides.append(n as Node3D)
	elif n is Label3D or n is Decal or n is SpriteBase3D or n is GPUParticles3D:
		for j: Job in jobs:
			if j.holds((n as Node3D).global_position, 0.3) and (n as Node3D).global_position.y > j.lowest:
				j.hides.append(n as Node3D)
	return true


## A door, a window, a gun on the wall, a tonic: its wall stays up to its height. One that hangs above the ruin goes.
func _anchor(n: Node3D) -> void:
	var p: Vector3 = n.global_position
	for j: Job in jobs:
		if not j.holds(p, 0.9):
			continue
		if n is LadderClimb or n is ZipLineFoot:
			j.gates.append(n)
		elif n is Barricade or n is BuyDoor or n is WallBuy or n is PerkSpot:
			j.anchors.append(p)
			j.gates.append(n)


func _raise(j: Job, p: Vector3) -> void:
	var c: float = j.top_at(p.x, p.z)
	if p.y > c - 0.4 and p.y > 2.2:
		return
	for k: int in j.nz:
		for i: int in j.nx:
			var d: float = Vector2(j.rect.position.x + i * CELL - p.x, j.rect.position.y + k * CELL - p.z).length()
			if d < 2.2:
				var a: int = k * j.nx + i
				j.h[a] = maxf(j.h[a], p.y + lerpf(2.95, 2.2, clampf((d - 1.3) / 0.9, 0.0, 1.0)))


func _mesh(mi: MeshInstance3D, xf: Transform3D) -> void:
	if mi == null or mi.mesh == null or mi.skin != null or _seen.has(mi.get_instance_id()):
		return
	_seen[mi.get_instance_id()] = true
	var box: AABB = xf * mi.get_aabb()
	var flat: Rect2 = Rect2(box.position.x, box.position.z, maxf(box.size.x, 0.02), maxf(box.size.z, 0.02))
	if maxf(flat.size.x, flat.size.y) > (150.0 if _land != null and _land.is_ancestor_of(mi) else 900.0):   # (the ground, the hills)
		return
	for j: Job in jobs:
		if box.end.y <= j.lowest or not j.rect.intersects(flat):
			continue
		var small: bool = flat.size.x < 1.0 and flat.size.y < 1.0
		var c: Vector3 = box.get_center()
		if small or not mi.mesh is ArrayMesh:
			if j.holds(c) and c.y > j.top_at(c.x, c.z):
				j.hides.append(mi)
			continue
		if box.position.y > j.highest and j.rect.encloses(flat) and mi.mesh.get_surface_count() > 1:
			j.hides.append(mi)
			continue
		var e: Dictionary = {"mi": mi, "xf": xf, "base": mi.mesh, "done": false, "kept": null, "gone": [], "touched": false}
		j.entries.append(e)
		_queue.append([j, e])
		stats["meshes"] += 1


func _multi(mmi: MultiMeshInstance3D) -> void:
	var mm: MultiMesh = mmi.multimesh
	if mm == null or mm.transform_format != MultiMesh.TRANSFORM_3D:
		return
	var xf: Transform3D = mmi.global_transform
	var box: AABB = xf * mmi.get_aabb()
	for j: Job in jobs:
		if box.end.y <= j.lowest or not j.rect.intersects(Rect2(box.position.x, box.position.z, maxf(box.size.x, 0.02), maxf(box.size.z, 0.02))):
			continue
		var which: PackedInt32Array = PackedInt32Array()
		for i: int in mm.instance_count:
			var p: Vector3 = xf * mm.get_instance_transform(i).origin
			if j.holds(p) and p.y > j.top_at(p.x, p.z):
				which.append(i)
		if not which.is_empty():
			j.multis.append([mmi, which])


var _shapes: Array[CollisionShape3D] = []


func _solid(cs: CollisionShape3D) -> void:
	var body: StaticBody3D = cs.get_parent() as StaticBody3D
	if body != null and body.collision_layer & 1 != 0 and cs.shape != null:
		_shapes.append(cs)


## What each solid shape in a piece becomes (after the anchors have raised their walls).
func _measure(budget: int) -> void:
	for n: int in mini(budget, _shapes.size()):
		var cs: CollisionShape3D = _shapes.pop_back()
		if not is_instance_valid(cs):
			continue
		var bs: BoxShape3D = cs.shape as BoxShape3D
		var box: AABB = cs.global_transform * AABB(-bs.size * 0.5, bs.size) if bs != null else AABB(cs.global_position, Vector3.ZERO)
		var c: Vector3 = box.get_center()
		for j: Job in jobs:
			if box.end.y <= j.lowest or not j.rect.intersects(Rect2(box.position.x, box.position.z, maxf(box.size.x, 0.02), maxf(box.size.z, 0.02))):
				continue
			if not j.holds(c):
				continue
			var top: float = _mean_top(j, box)
			if box.position.y >= top - 0.2:
				j.solids.append([cs, null, 0.0])
			elif bs == null or box.end.y <= top + 0.15:
				pass
			elif cs.global_basis.y.normalized().y > 0.97:
				var short: BoxShape3D = BoxShape3D.new()
				var high: float = top - box.position.y
				short.size = Vector3(bs.size.x, high / maxf(cs.global_basis.y.length(), 0.01), bs.size.z)
				j.solids.append([cs, short, (box.end.y - top) * 0.5])
				if minf(box.size.x, box.size.z) < 0.95 and maxf(box.size.x, box.size.z) > 0.7 and box.position.y < 5.0:
					j.stubs.append(AABB(box.position, Vector3(box.size.x, high, box.size.z)))
			elif box.end.y > top + 1.0:
				j.solids.append([cs, null, 0.0])   # a ramp to a floor that is gone
			break


## Of what was found in a piece, only what hangs over the ruin has to go with it.
func _sift(j: Job) -> void:
	j.gates = j.gates.filter(func(n: Node3D) -> bool:
		if not is_instance_valid(n):
			return false
		if n is LadderClimb or n is ZipLineFoot:
			return _ladder_top(n) > j.top_at(n.global_position.x, n.global_position.z) + 0.6
		return n.global_position.y > j.top_at(n.global_position.x, n.global_position.z) - 0.4 and n.global_position.y > 2.2)
	j.links = j.links.filter(func(l: NavigationLink3D) -> bool:
		var a: Vector3 = l.global_transform * l.start_position
		var b: Vector3 = l.global_transform * l.end_position
		var up: Vector3 = a if a.y > b.y else b
		return up.y > j.top_at(up.x, up.z) - 0.3)
	j.spawns = j.spawns.filter(func(s: Node3D) -> bool: return s.global_position.y > j.top_at(s.global_position.x, s.global_position.z) - 0.4)


func _ladder_top(n: Node3D) -> float:
	var y: float = n.global_position.y
	for k: String in ["top_y", "head_y", "exit_y"]:
		if n.get(k) != null:
			y = maxf(y, float(n.get(k)))
	return y


static func _mean_top(j: Job, box: AABB) -> float:
	var n: int = maxi(1, int(maxf(box.size.x, box.size.z) / CELL))
	var s: float = 0.0
	for i: int in n:
		var u: float = (i + 0.5) / n
		s += j.top_at(clampf(box.position.x + box.size.x * (u if box.size.x >= box.size.z else 0.5), j.rect.position.x, j.rect.end.x),
			clampf(box.position.z + box.size.z * (u if box.size.z > box.size.x else 0.5), j.rect.position.y, j.rect.end.y))
	return s / n


# ---------------------------------------------------------------- the cut (worker)

func _cutting() -> void:
	if _task >= 0:
		if not WorkerThreadPool.is_task_completed(_task):
			return
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -2
	if _task == -2:   # the new meshes go to the graphics card a few a frame
		var t0: int = Time.get_ticks_usec()
		while not _batch.is_empty() and Time.get_ticks_usec() - t0 < 1600:
			var pair: Array = _batch.pop_back()
			var w: Dictionary = _work.pop_back()
			_finish(pair[0], pair[1], w)
		if not _batch.is_empty():
			return
		_task = -1
	var t1: int = Time.get_ticks_usec()
	while not _queue.is_empty() and _batch.size() < 6 and Time.get_ticks_usec() - t1 < 1200:
		var pair: Array = _queue.pop_front()
		var e: Dictionary = pair[1]
		var mi: MeshInstance3D = e["mi"] as MeshInstance3D if is_instance_valid(e["mi"]) else null
		if mi == null or mi.mesh == null:
			e["done"] = true
			continue
		if e["done"]:
			continue
		e["base"] = mi.mesh
		var surfaces: Array = []
		for s: int in mi.mesh.get_surface_count():
			if (mi.mesh as ArrayMesh).surface_get_primitive_type(s) != Mesh.PRIMITIVE_TRIANGLES:
				surfaces.clear()
				break
			surfaces.append({"arrays": mi.mesh.surface_get_arrays(s), "mat": mi.mesh.surface_get_material(s)})
		if surfaces.is_empty():
			e["done"] = true
			continue
		_batch.append(pair)
		_work.append({"surfaces": surfaces, "xf": e["xf"], "job": pair[0], "ms": 0.0})
	if not _work.is_empty():
		_task = WorkerThreadPool.add_task(_cut_all.bind(_work), false, "FrontRuins cut")


func _exit_tree() -> void:
	if _task >= 0:
		WorkerThreadPool.wait_for_task_completion(_task)
		_task = -1
	_tongue = null
	_tongues = null


static func _cut_all(work: Array[Dictionary]) -> void:
	for w: Dictionary in work:
		var t0: int = Time.get_ticks_usec()
		for s: Dictionary in w["surfaces"]:
			var r: Array = split(s["arrays"], w["xf"], w["job"])
			s["touched"] = r[2]
			if not r[2]:
				continue
			s["kept"] = pack(s["arrays"], r[0])
			s["gone"] = []
			for q: int in 4:
				(s["gone"] as Array).append(pack(s["arrays"], r[1][q]))
			s.erase("arrays")
		w["ms"] = (Time.get_ticks_usec() - t0) / 1000.0


## The triangles of `a` against a piece's surface: [indices that stay, the four quarters' indices that go, was anything
## cut]. New points are appended to the arrays.
static func split(a: Array, xf: Transform3D, j: Job) -> Array:
	var kept: PackedInt32Array = PackedInt32Array()
	var gone: Array[PackedInt32Array] = [PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), PackedInt32Array()]
	var w: PackedVector3Array = xf * (a[Mesh.ARRAY_VERTEX] as PackedVector3Array)
	var f: PackedInt32Array = a[Mesh.ARRAY_INDEX] if a[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	if f.is_empty():
		f = PackedInt32Array(range(w.size()))
	var simple: bool = a[Mesh.ARRAY_BONES] != null or a[Mesh.ARRAY_CUSTOM0] != null   # (never clipped: whole triangles only)
	var rx0: float = j.rect.position.x
	var rx1: float = j.rect.end.x
	var rz0: float = j.rect.position.y
	var rz1: float = j.rect.end.y
	var mid: Vector2 = j.rect.get_center()
	var start: int = 0
	for o: int in range(0, f.size() - 2, 3):
		var ia: int = f[o]
		var ib: int = f[o + 1]
		var ic: int = f[o + 2]
		var pa: Vector3 = w[ia]
		var pb: Vector3 = w[ib]
		var pc: Vector3 = w[ic]
		if pa.y <= j.lowest and pb.y <= j.lowest and pc.y <= j.lowest:
			continue
		var x0: float = minf(pa.x, minf(pb.x, pc.x))
		var x1: float = maxf(pa.x, maxf(pb.x, pc.x))
		if x1 <= rx0 or x0 >= rx1:
			continue
		var z0: float = minf(pa.z, minf(pb.z, pc.z))
		var z1: float = maxf(pa.z, maxf(pb.z, pc.z))
		if z1 <= rz0 or z0 >= rz1:
			continue
		if o > start:
			kept.append_array(f.slice(start, o))
		start = o + 3
		var inside: bool = x0 >= rx0 and x1 <= rx1 and z0 >= rz0 and z1 <= rz1
		var c: Vector3 = (pa + pb + pc) / 3.0
		if inside and minf(pa.y, minf(pb.y, pc.y)) >= j.highest and x1 - x0 < 9.0 and z1 - z0 < 9.0:
			gone[int(c.x > mid.x) + 2 * int(c.z > mid.y)].append_array(PackedInt32Array([ia, ib, ic]))
			continue
		if simple:
			if inside and c.y > j.top_at(c.x, c.z):
				gone[int(c.x > mid.x) + 2 * int(c.z > mid.y)].append_array(PackedInt32Array([ia, ib, ic]))
			else:
				kept.append_array(PackedInt32Array([ia, ib, ic]))
			continue
		var tri: PackedVector3Array = PackedVector3Array([pa, pb, pc])
		if inside and x1 - x0 < 1.3 and z1 - z0 < 1.3:
			var pl: Plane = j.planes[clampi(int((c.z - rz0) / CELL), 0, j.nz - 2) * (j.nx - 1) + clampi(int((c.x - rx0) / CELL), 0, j.nx - 2)]
			var da: float = pl.distance_to(pa)
			var db: float = pl.distance_to(pb)
			var dc: float = pl.distance_to(pc)
			if da <= 0.0 and db <= 0.0 and dc <= 0.0:
				kept.append_array(PackedInt32Array([ia, ib, ic]))
				continue
			var q: int = int(c.x > mid.x) + 2 * int(c.z > mid.y)
			if da >= 0.0 and db >= 0.0 and dc >= 0.0:
				gone[q].append_array(PackedInt32Array([ia, ib, ic]))
				continue
			_two(a, kept, gone[q], tri, tri, pl, ia, ib, ic)
			continue
		var poly: PackedVector3Array = tri
		if not inside:
			for side: Plane in [Plane(Vector3.LEFT, -rx0), Plane(Vector3.RIGHT, rx1), Plane(Vector3.FORWARD, -rz0), Plane(Vector3.BACK, rz1)]:
				var out: PackedVector3Array = Geometry3D.clip_polygon(poly, -side)
				if out.size() >= 3:
					Cuts._append_polygon(a, kept, out, tri, ia, ib, ic)
				poly = Geometry3D.clip_polygon(poly, side)
				if poly.size() < 3:
					break
			if poly.size() < 3:
				continue
		var i0: int = clampi(int((x0 - rx0) / CELL), 0, j.nx - 2)
		var i1: int = clampi(int((x1 - rx0) / CELL), 0, j.nx - 2)
		var k0: int = clampi(int((z0 - rz0) / CELL), 0, j.nz - 2)
		var k1: int = clampi(int((z1 - rz0) / CELL), 0, j.nz - 2)
		for i: int in range(i0, i1 + 1):
			var strip: PackedVector3Array = poly
			if i < i1:
				var right: Plane = Plane(Vector3.RIGHT, rx0 + (i + 1) * CELL)
				strip = Geometry3D.clip_polygon(poly, right)
				poly = Geometry3D.clip_polygon(poly, -right)
			if strip.size() < 3:
				continue
			for k: int in range(k0, k1 + 1):
				var cell: PackedVector3Array = strip
				if k < k1:
					var back: Plane = Plane(Vector3.BACK, rz0 + (k + 1) * CELL)
					cell = Geometry3D.clip_polygon(strip, back)
					strip = Geometry3D.clip_polygon(strip, -back)
				if cell.size() >= 3:
					var at: Vector2 = Vector2(rx0 + (i + 0.5) * CELL, rz0 + (k + 0.5) * CELL)
					_two(a, kept, gone[int(at.x > mid.x) + 2 * int(at.y > mid.y)], cell, tri, j.planes[k * (j.nx - 1) + i], ia, ib, ic)
				if strip.size() < 3:
					break
			if poly.size() < 3:
				break
	if start == 0:
		return [f, gone, false]
	kept.append_array(f.slice(start))
	return [kept, gone, true]


static func _two(a: Array, kept: PackedInt32Array, gone: PackedInt32Array, poly: PackedVector3Array, tri: PackedVector3Array, pl: Plane, ia: int, ib: int, ic: int) -> void:
	var under: PackedVector3Array = Geometry3D.clip_polygon(poly, pl)
	if under.size() >= 3:
		Cuts._append_polygon(a, kept, under, tri, ia, ib, ic)
	var over: PackedVector3Array = Geometry3D.clip_polygon(poly, -pl)
	if over.size() >= 3:
		Cuts._append_polygon(a, gone, over, tri, ia, ib, ic)


## The arrays with only the points `idx` uses (empty when it uses none).
static func pack(a: Array, idx: PackedInt32Array) -> Array:
	if idx.is_empty():
		return []
	var out: Array = []
	out.resize(Mesh.ARRAY_MAX)
	var n: int = (a[Mesh.ARRAY_VERTEX] as PackedVector3Array).size()
	var at: PackedInt32Array = PackedInt32Array()
	at.resize(n)
	at.fill(-1)
	var use: PackedInt32Array = PackedInt32Array()
	var ids: PackedInt32Array = PackedInt32Array()
	ids.resize(idx.size())
	for i: int in idx.size():
		var v: int = idx[i]
		if at[v] < 0:
			at[v] = use.size()
			use.append(v)
		ids[i] = at[v]
	var m: int = use.size()
	for ch: int in [Mesh.ARRAY_VERTEX, Mesh.ARRAY_NORMAL]:
		if a[ch] != null:
			var src: PackedVector3Array = a[ch]
			var dst: PackedVector3Array = PackedVector3Array()
			dst.resize(m)
			for i: int in m:
				dst[i] = src[use[i]]
			out[ch] = dst
	for ch: int in [Mesh.ARRAY_TEX_UV, Mesh.ARRAY_TEX_UV2]:
		if a[ch] != null:
			var src: PackedVector2Array = a[ch]
			var dst: PackedVector2Array = PackedVector2Array()
			dst.resize(m)
			for i: int in m:
				dst[i] = src[use[i]]
			out[ch] = dst
	if a[Mesh.ARRAY_COLOR] != null:
		var src: PackedColorArray = a[Mesh.ARRAY_COLOR]
		var dst: PackedColorArray = PackedColorArray()
		dst.resize(m)
		for i: int in m:
			dst[i] = src[use[i]]
		out[Mesh.ARRAY_COLOR] = dst
	if a[Mesh.ARRAY_TANGENT] != null:
		var src: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
		var dst: PackedFloat32Array = PackedFloat32Array()
		dst.resize(m * 4)
		for i: int in m:
			for t: int in 4:
				dst[i * 4 + t] = src[use[i] * 4 + t]
		out[Mesh.ARRAY_TANGENT] = dst
	out[Mesh.ARRAY_INDEX] = ids
	return out


func _finish(j: Job, e: Dictionary, w: Dictionary) -> void:
	stats["worker_ms"] += float(w["ms"])
	e["done"] = true
	var touched: bool = false
	for s: Dictionary in w["surfaces"]:
		touched = touched or bool(s["touched"])
	e["touched"] = touched
	if not touched:
		return
	stats["cut"] += 1
	var kept: ArrayMesh = ArrayMesh.new()
	var gone: Array = [null, null, null, null]
	for s: Dictionary in w["surfaces"]:
		_surface(kept, s["kept"] if s["touched"] else s["arrays"], s["mat"])
		if s["touched"]:
			for q: int in 4:
				if not (s["gone"][q] as Array).is_empty():
					if gone[q] == null:
						gone[q] = ArrayMesh.new()
					_surface(gone[q], s["gone"][q], s["mat"])
	e["kept"] = kept if kept.get_surface_count() > 0 else null
	e["gone"] = gone
	if fallen.has(j.building):
		_swap(j, e, false)


static func _surface(m: ArrayMesh, arrays: Array, mat: Material) -> void:
	if arrays.is_empty():
		return
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	m.surface_set_material(m.get_surface_count() - 1, Mats.get_mat("window_dark") if mat != null and mat == Mats.get_mat("window_lit") else mat)


# ---------------------------------------------------------------- the moment

## Building `b` comes down. `live`: seen (the quarters fall, dust); false: how a player who joins later finds it.
func fall(b: int, live: bool = true) -> void:
	if fallen.has(b):
		return
	if not gathered:
		if not _begun:
			prepare()
		while not gathered:
			_walk(1 << 30)
	fallen[b] = true
	for j: Job in jobs:
		if j.building == b:
			_down(j, live and _draws)
	set_process(true)


func _down(j: Job, live: bool) -> void:
	for s: Array in j.solids:
		var cs: CollisionShape3D = s[0] as CollisionShape3D if is_instance_valid(s[0]) else null
		if cs == null:
			continue
		if s[1] == null:
			cs.position.y -= 260.0   # (moved, not switched off: the hangar's front switches its own shapes)
		else:
			cs.shape = s[1]
			cs.position -= cs.transform.basis.y.normalized() * float(s[2])
	for l: Light3D in j.lamps:
		if is_instance_valid(l) and l.global_position.y > j.top_at(l.global_position.x, l.global_position.z) - 0.3:
			l.light_cull_mask = 0
			l.hide()
	for n: Node3D in j.hides:
		if is_instance_valid(n):
			n.hide()
			if n is GPUParticles3D:
				(n as GPUParticles3D).emitting = false
	for m: Array in j.multis:
		if is_instance_valid(m[0]) and (m[0] as MultiMeshInstance3D).multimesh != null:
			var mm: MultiMesh = (m[0] as MultiMeshInstance3D).multimesh
			for i: int in m[1]:
				if i < mm.instance_count:
					mm.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3.ONE * 0.0001), Vector3(0, -180, 0)))
	for s: Node in j.scatters:
		if s is PropScatter:
			(s as PropScatter).retire_where(func(p: Vector3) -> bool: return j.holds(p) and p.y > j.top_at(p.x, p.z) - 0.3)
		elif s is ShatterSet:
			for i: int in (s as ShatterSet).items.size():
				var p: Vector3 = (s as ShatterSet).to_global((s as ShatterSet).items[i][0])
				if j.holds(p) and p.y > j.top_at(p.x, p.z) - 0.2:
					(s as ShatterSet).retire_item(i)
	for g: Node3D in j.gates:
		if is_instance_valid(g):
			_retire(g)
	for l: NavigationLink3D in j.links:
		if is_instance_valid(l):
			l.enabled = false
	for s: Node3D in j.spawns:
		if is_instance_valid(s):
			(s as ZombieSpawn).enabled = false
	if not _draws:
		return
	var pivots: Array[Node3D] = []
	if live:
		pivots = _quarters(j)
	for e: Dictionary in j.entries:
		if e["done"]:
			_swap(j, e, live, pivots)
		else:   # not cut yet: to the front
			_queue.push_front([j, e])
	if j.rubble.is_empty():
		_rubble(j)
	_lay_rubble(j)
	_burn(j)


## Something to use that hung above the ruin: out of every list, and whoever is on the ladder lets go.
func _retire(n: Node3D) -> void:
	if n is LadderClimb:
		for p: Player in map.players.values():
			if (n as LadderClimb).is_climbing(p):
				(n as LadderClimb).abort_climb(p)
	for g: StringName in [&"interactables", &"ammo_boxes", &"perk_machines", &"perk_spots", &"wall_buys", &"barricades", &"doors", &"ladders", &"zip_lines"]:
		if n.is_in_group(g):
			n.remove_from_group(g)
	n.hide()
	n.process_mode = Node.PROCESS_MODE_DISABLED
	for c: Node in n.find_children("*", "CollisionObject3D", true, false):
		(c as CollisionObject3D).collision_layer = 0
	if n is CollisionObject3D:
		(n as CollisionObject3D).collision_layer = 0


func _swap(j: Job, e: Dictionary, live: bool, pivots: Array[Node3D] = []) -> void:
	var mi: MeshInstance3D = e["mi"] as MeshInstance3D if is_instance_valid(e["mi"]) else null
	if mi == null or not e["touched"]:
		return
	if mi.mesh != e["base"]:   # another building's fall changed this mesh first: cut what it is now
		e["done"] = false
		stats["recut"] += 1
		_queue.push_front([j, e])
		return
	if live and mi.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY:
		for q: int in 4:
			if e["gone"][q] != null:
				var g: MeshInstance3D = MeshInstance3D.new()
				g.mesh = e["gone"][q]
				g.material_override = mi.material_override
				g.layers = mi.layers
				g.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
				var pivot: Node3D = pivots[q % pivots.size()]
				pivot.add_child(g)
				g.global_transform = e["xf"]
	mi.mesh = e["kept"]
	e["gone"] = []


## The nodes the falling art hangs from: one a quarter, each with its own lean, or a single one that topples.
func _quarters(j: Job) -> Array[Node3D]:
	var out: Array[Node3D] = []
	var c: Vector2 = j.rect.get_center()
	var topple: bool = str(j.row.get("fall", "")) == "topple"
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(j.building) + 7
	for q: int in (1 if topple else 4):
		var n: Node3D = Node3D.new()
		n.name = "Falling%d_%d" % [j.building, q]
		add_child(n)
		var way: Vector3 = Vector3(1 if q & 1 else -1, 0, 1 if q & 2 else -1)
		var at: Vector3 = Vector3(c.x, j.lowest, c.y) + way * Vector3(j.rect.size.x, 0, j.rect.size.y) * 0.25
		if topple:
			var t: Array = j.row.get("toward", [0, 1])
			way = Vector3(float(t[0]), 0, float(t[1])).normalized()
			at = Vector3(c.x, (j.lowest + j.highest) * 0.5, c.y) + way * Vector3(j.rect.size.x, 0, j.rect.size.y) * 0.36
		n.global_position = at
		_pieces.append({"node": n, "t": 0.0, "at": at, "axis": Vector3.UP.cross(way).normalized() if topple else Vector3(way.z, 0, -way.x).normalized() * (-1.0 if rng.randf() < 0.65 else 1.0),
			"lean": rng.randf_range(9.0, 24.0), "wait": 0.0 if topple else rng.randf_range(0.0, 0.42), "topple": topple, "way": way, "high": float(j.row.get("tall", (j.row["aim"] as Array)[1])), "hit": false})
		out.append(n)
	return out


func _fall_on(delta: float) -> void:
	for p: Dictionary in _pieces:
		p["t"] = float(p["t"]) + delta
		var t: float = float(p["t"]) - float(p["wait"])
		var n: Node3D = p["node"]
		if t <= 0.0:
			continue
		if p["topple"]:
			# a tower leans slowly, then all at once; on the ground it breaks up and sinks into its own dust
			var k: float = clampf(t / 3.1, 0.0, 1.0)
			var deg: float = 96.0 * pow(k, 3.1)
			n.global_transform = Transform3D(Basis(p["axis"], deg_to_rad(deg)), p["at"])
			if k >= 0.93 and not p["hit"]:
				p["hit"] = true
				_landed(p)
			if t > 3.1:
				n.global_position.y -= (t - 3.1) * 2.6
				if t > 4.4:
					n.queue_free()
					p["node"] = null
		else:
			var drop: float = 0.5 * G * t * t
			n.global_transform = Transform3D(Basis(p["axis"], deg_to_rad(float(p["lean"])) * minf(1.0, t * t * 0.9)), (p["at"] as Vector3) + Vector3.DOWN * drop)
			if drop > float(p["high"]) + 2.5:
				n.queue_free()
				p["node"] = null
	_pieces = _pieces.filter(func(p: Dictionary) -> bool: return p["node"] != null)


func _landed(p: Dictionary) -> void:
	var way: Vector3 = p["way"]
	for i: int in 4:
		var at: Vector3 = (p["at"] as Vector3) * Vector3(1, 0, 1) + way * (3.0 + i * float(p["high"]) * 0.24) + Vector3.UP * 0.8
		Effects.explosion(at, 11.0, "crossroads_rubble")
	AudioDirector.play_3d("a1_collapse", (p["at"] as Vector3) + way * float(p["high"]) * 0.5, 7.0)
	ShermanEvent.shake_players(get_tree(), (p["at"] as Vector3) + way * float(p["high"]) * 0.5, 1.5, 90.0)


# ---------------------------------------------------------------- what is left

## Broken courses along the shortened walls, stones and burnt timber inside: places first, meshes when it falls.
func _rubble(j: Job) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = hash(str(j.row["id"])) + 31
	var wall: String = str(j.row.get("wall", "brick"))
	var caps: Array[Transform3D] = []
	var stones: Array[Transform3D] = []
	var burnt: Array[Transform3D] = []
	var budget: int = 420
	for b: AABB in j.stubs:
		var along_x: bool = b.size.x >= b.size.z
		var run: float = maxf(b.size.x, b.size.z)
		var thick: float = maxf(minf(b.size.x, b.size.z), 0.12)
		var n: int = maxi(1, int(run / 0.52))
		for i: int in n:
			if budget <= 0:
				break
			budget -= 1
			var u: float = (i + 0.5) / n
			var p: Vector3 = Vector3(b.position.x + b.size.x * (u if along_x else 0.5), 0, b.position.z + b.size.z * (0.5 if along_x else u))
			p.y = j.top_at(clampf(p.x, j.rect.position.x, j.rect.end.x), clampf(p.z, j.rect.position.y, j.rect.end.y))
			if p.y < b.position.y:
				continue
			var long: float = rng.randf_range(0.34, 0.66)
			var tall: float = rng.randf_range(0.14, 0.42)
			var size: Vector3 = Vector3(long, tall, thick * 1.04) if along_x else Vector3(thick * 1.04, tall, long)
			caps.append(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.12, 0.12), rng.randf_range(-0.1, 0.1), rng.randf_range(-0.16, 0.16))).scaled_local(size), p + Vector3.DOWN * tall * 0.22))
			if rng.randf() < 0.55:   # what fell off it lies at its foot
				var side: float = (thick * 0.5 + rng.randf_range(0.12, 0.6)) * (1.0 if rng.randf() < 0.5 else -1.0)
				if b.position.y > 1.0:   # (an upper floor's lies inside, there is nothing under it outside)
					side = absf(side) * signf(j.rect.get_center().y - p.z if along_x else j.rect.get_center().x - p.x)
				var foot: Vector3 = p + (Vector3(0, 0, side) if along_x else Vector3(side, 0, 0))
				var s: float = rng.randf_range(0.14, 0.44)
				foot.y = b.position.y + s * 0.24 if b.position.y > 1.0 else s * 0.24
				stones.append(Transform3D(Basis.from_euler(Vector3(rng.randf(), rng.randf() * 6.0, rng.randf())).scaled_local(Vector3(s * 1.4, s * 0.8, s)), foot))
			if rng.randf() < 0.05 and j.seats.size() < 24:
				j.seats.append(Vector3(p.x, maxf(b.position.y, 0.0), p.z))
			if rng.randf() < 0.045:   # a post still standing, or a rafter that slid down the wall
				var up: float = rng.randf_range(0.7, 2.3)
				burnt.append(Transform3D(Basis.from_euler(Vector3(rng.randf_range(-0.14, 0.14), rng.randf(), rng.randf_range(-0.14, 0.14))).scaled_local(Vector3(0.17, up, 0.17)), p + Vector3.UP * up * 0.42))
			elif rng.randf() < 0.05:
				var inward: Vector3 = (Vector3(j.rect.get_center().x, 0, j.rect.get_center().y) - p) * (Vector3(0, 0, 1) if along_x else Vector3(1, 0, 0))
				var end: Vector3 = p + inward.normalized() * rng.randf_range(1.5, 2.8)
				end.y = maxf(b.position.y, 0.0) + 0.06
				var top: Vector3 = p + Vector3.UP * 0.12
				burnt.append(Transform3D(Basis.looking_at((end - top).normalized(), Vector3.UP).scaled_local(Vector3(0.15, 0.19, top.distance_to(end))), (top + end) * 0.5))
	var area: float = j.rect.get_area()
	for i: int in mini(int(area * 0.42), 230):
		var p: Vector3 = Vector3(rng.randf_range(j.rect.position.x + 1.0, j.rect.end.x - 1.0), 0, rng.randf_range(j.rect.position.y + 1.0, j.rect.end.y - 1.0))
		var s: float = rng.randf_range(0.16, 0.62)
		var turn: Basis = Basis.from_euler(Vector3(rng.randf_range(-0.2, 0.2), rng.randf() * TAU, rng.randf_range(-0.2, 0.2)))
		if i % 3 == 0:
			burnt.append(Transform3D(turn.scaled_local(Vector3(rng.randf_range(0.7, 2.4), 0.07, 0.14)), p + Vector3.UP * 0.05))
		else:
			stones.append(Transform3D(turn.scaled_local(Vector3(s * 1.3, s * 0.34, s)), p + Vector3.UP * s * 0.1))
	j.rubble = {wall: caps, "rock_dark": stones, "char": burnt}
	if j.seats.is_empty():
		j.seats.append(Vector3(j.rect.get_center().x, 0, j.rect.get_center().y))


## What belongs to a district hangs under its dressing, so it comes and goes with the walls it lies on.
func _home(j: Job) -> Node3D:
	var d: Node3D = map.get_node_or_null(str(j.row.get("district", "")) + "/Dressing") as Node3D if j.row.has("district") else null
	return d if d != null else self


func _lay_rubble(j: Job) -> void:
	for key: String in j.rubble:
		var list: Array[Transform3D] = j.rubble[key]
		if list.is_empty():
			continue
		var mm: MultiMesh = MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = Props.unit_box()
		mm.instance_count = list.size()
		for i: int in list.size():
			mm.set_instance_transform(i, list[i])
		var mmi: MultiMeshInstance3D = MultiMeshInstance3D.new()
		mmi.multimesh = mm
		mmi.material_override = Mats.get_mat(key)
		mmi.visibility_range_end = 210.0
		if key != str(j.row.get("wall", "brick")):
			mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_home(j).add_child(mmi)
		mmi.global_transform = Transform3D.IDENTITY
	j.rubble.clear()


## Fires in the ruin, one light for all of them, and a column of black smoke that stands over the map for the rest of
## the match. (Its own few big particles: the ordinary smoke has a budget of ten plumes.)
func _burn(j: Job) -> void:
	var area: float = j.rect.get_area()
	var n: int = clampi(int(area / 95.0) + 1, 2, 7)
	var mid: Vector3 = Vector3.ZERO
	for i: int in n:
		var at: Vector3 = j.seats[(i * 5 + 1) % j.seats.size()] + Vector3(0.35, 0.1, 0.35)
		mid += at / n
		_fire(j, at, 1.0 + 0.3 * (i % 3))
	var l: OmniLight3D = OmniLight3D.new()
	l.position = mid + Vector3.UP * 2.6
	l.light_color = Color(1.0, 0.45, 0.16)
	l.light_energy = 5.0
	l.omni_range = clampf(sqrt(area) * 0.9, 11.0, 26.0)
	l.omni_attenuation = 1.1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 120.0
	l.distance_fade_length = 40.0
	_home(j).add_child(l)
	l.global_position = mid + Vector3.UP * 2.6
	var c: GPUParticles3D = GPUParticles3D.new()
	c.name = "Column"
	c.amount = 40
	c.lifetime = 13.0
	c.preprocess = 0.0
	c.visibility_aabb = AABB(Vector3(-30, -2, -30), Vector3(95, 95, 75))
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(minf(j.rect.size.x, 16.0) * 0.28, 0.3, minf(j.rect.size.y, 16.0) * 0.28)
	pm.direction = Vector3(0.2, 1, 0.1)
	pm.spread = 7.0
	pm.initial_velocity_min = 3.6
	pm.initial_velocity_max = 5.4
	pm.gravity = Vector3(0.42, 0.05, 0.2)
	pm.angle_min = -180.0
	pm.angle_max = 180.0
	pm.scale_min = 0.8
	pm.scale_max = 1.35
	pm.scale_curve = Props._curve_tex([[0.0, 0.35], [0.35, 1.0], [1.0, 2.3]])
	pm.color_ramp = Props._ramp_tex([[0.0, Color(0.9, 0.36, 0.1, 0.0)], [0.04, Color(0.4, 0.13, 0.035, 0.6)], [0.14, Color(0.13, 0.085, 0.075, 0.74)], [0.45, Color(0.13, 0.125, 0.135, 0.6)], [0.8, Color(0.17, 0.17, 0.19, 0.3)], [1.0, Color(0.2, 0.2, 0.23, 0.0)]])
	c.process_material = pm
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(6.5, 6.5)
	var m: StandardMaterial3D = Props._particle_mat(Color(0, 0, 0), Color(0, 0, 0), 0.0, false)
	m.distance_fade_mode = BaseMaterial3D.DISTANCE_FADE_PIXEL_ALPHA
	m.distance_fade_min_distance = 5.0
	m.distance_fade_max_distance = 16.0
	q.material = m
	c.draw_pass_1 = q
	c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	c.position = Vector3(j.rect.get_center().x, 1.8, j.rect.get_center().y)
	add_child(c)


## The fire and the column once, where nobody sees them (Barrage._warm).
func warm(at: Vector3) -> void:
	var j: Job = Job.new()
	j.rect = Rect2(at.x, at.z, 4, 4)
	j.seats = PackedVector3Array([at])
	j.row = {}
	var before: int = get_child_count()
	_burn(j)
	for i: int in range(before, get_child_count()):
		var n: Node3D = get_child(i) as Node3D
		n.global_position.y = at.y
		get_tree().create_timer(1.0, false).timeout.connect(n.queue_free)


static var _tongue: QuadMesh
static var _tongues: ParticleProcessMaterial


## Flames as high as a man and more: one material and one process for every fire on the map.
func _fire(j: Job, at: Vector3, big: float) -> void:
	if _tongue == null:
		_tongue = QuadMesh.new()
		_tongue.size = Vector2(1.25, 1.7)
		_tongue.material = Props._particle_mat(Color(1.0, 0.34, 0.04), Color(1.0, 0.16, 0.01), 0.35, true)
		_tongues = ParticleProcessMaterial.new()
		_tongues.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
		_tongues.emission_box_extents = Vector3(0.8, 0.08, 0.8)
		_tongues.direction = Vector3(0.12, 1, 0.05)
		_tongues.spread = 12.0
		_tongues.initial_velocity_min = 1.3
		_tongues.initial_velocity_max = 3.1
		_tongues.gravity = Vector3(0.5, 0.9, 0.2)
		_tongues.angle_min = -28.0
		_tongues.angle_max = 28.0
		_tongues.scale_min = 0.6
		_tongues.scale_max = 1.25
		_tongues.scale_curve = Props._curve_tex([[0.0, 0.45], [0.2, 1.0], [1.0, 0.2]])
		_tongues.color_ramp = Props._ramp_tex([[0.0, Color(1.0, 0.62, 0.22, 0.0)], [0.12, Color(1.0, 0.44, 0.09, 0.5)], [0.5, Color(0.88, 0.17, 0.015, 0.36)], [1.0, Color(0.4, 0.03, 0.0, 0.0)]])
	var f: GPUParticles3D = GPUParticles3D.new()
	f.amount = 26
	f.lifetime = 1.15
	f.process_material = _tongues
	f.draw_pass_1 = _tongue
	f.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	f.visibility_aabb = AABB(Vector3(-4, -1, -4), Vector3(9, 9, 9))
	f.visibility_range_end = 190.0
	_home(j).add_child(f)
	f.global_position = at
	f.scale = Vector3.ONE * big
