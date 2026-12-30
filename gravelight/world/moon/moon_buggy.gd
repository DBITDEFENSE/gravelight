class_name MoonBuggy
extends Motorcycle
## T-620: the rover. The Krad's machine (Motorcycle: who may get on, the host's word, the zones it keeps to, the ram,
## the damage, the way home when it is left) on four wheels: wide, slower to turn, no lean. It lies on the ground it
## stands on, comes off a crater's rim and floats, and whoever drives it breathes from its bottle, so a drive across the
## plain costs no air. Where they stand: MoonPlaces.ROVERS; the numbers: data/gravelight/moon_buggy.json.

const PATH: String = "res://data/gravelight/moon_buggy.json"
const SEAT_AT: Vector3 = Vector3(-0.46, 0.78, 0.28)
const WHEELS: Array = [Vector3(-1.02, 0.46, -1.22), Vector3(1.02, 0.46, -1.22), Vector3(-1.02, 0.46, 1.22), Vector3(1.02, 0.46, 1.22)]
const WHEEL_RADIUS: float = 0.46
const BAR: Vector3 = Vector3(-0.46, 1.02, -0.36)

static var _own: Dictionary = {}

var tilt: Basis = Basis.IDENTITY                 # how it lies on the ground, in its own heading
var _wheels: Array[Node3D] = []
var _turners: Array[Node3D] = []
var _spin: float = 0.0
var _bar: Node3D


static func numbers() -> Dictionary:
	if _own.is_empty():
		_own = GLData.load_json(PATH)
	return _own


func _blk(key: String) -> Dictionary:
	return numbers().get(key, MotorcycleRules.block(key))


func _ready() -> void:
	super._ready()
	add_to_group(&"moon_buggies")
	# a ball that rolls over the ground, a hull above it that stops at rocks (a long flat box would ride on every crest)
	for n: Node in get_children():
		var cs: CollisionShape3D = n as CollisionShape3D
		if cs != null:
			var ball: SphereShape3D = SphereShape3D.new()
			ball.radius = 0.75
			cs.shape = ball
			cs.position = Vector3(0, 0.75, 0)
	var hull: CollisionShape3D = CollisionShape3D.new()
	var sz: Array = _blk("body").get("size", [1.8, 0.7, 2.9])
	var box: BoxShape3D = BoxShape3D.new()
	box.size = Vector3(float(sz[0]), float(sz[1]), float(sz[2]))
	hull.shape = box
	hull.position = Vector3(0, 1.2, 0)
	add_child(hull)


## Whoever sits in it breathes from its bottles (Player._update_air asks what carries it).
func gives_air() -> bool:
	return health > 0.0


func prompt_for(p: Player) -> String:
	if p == null or rider != null:
		return ""
	if health <= 0.0:
		return "Rover disabled   Hold [%s] to repair (%ds)" % [Interactable.prompt_key(&"interact"), int(_blk("crash")["repair_s"])]
	return "Hold [%s] to drive the rover" % Interactable.prompt_key(&"interact")


# ---------------------------------------------------------------- the ground under it

func _physics_process(delta: float) -> void:
	floor_snap_length = 0.35 if absf(speed) < 9.0 else 0.1   # (over a rim at speed it flies)
	super._physics_process(delta)
	var up: Vector3 = Vector3.UP
	if is_on_floor() or mode == Mode.PARKED:
		var f: Vector3 = Basis(Vector3.UP, rotation.y) * Vector3(0, 0, 1.2)
		var r: Vector3 = Basis(Vector3.UP, rotation.y) * Vector3(1.0, 0, 0)
		var p: Vector3 = global_position
		var ahead: Vector3 = Vector3(f.x, MoonGround.at(p + f, p.y) - MoonGround.at(p - f, p.y), f.z) - Vector3(-f.x, 0, -f.z)
		var side: Vector3 = Vector3(r.x, MoonGround.at(p + r, p.y) - MoonGround.at(p - r, p.y), r.z) - Vector3(-r.x, 0, -r.z)
		up = ahead.cross(side).normalized()
		if up.y < 0.4:
			up = Vector3.UP
	var want: Basis = Basis(Quaternion(Vector3.UP, (Basis(Vector3.UP, -rotation.y) * up).normalized()))
	tilt = tilt.orthonormalized().slerp(want.orthonormalized(), 1.0 - exp(-delta * (9.0 if is_on_floor() else 1.2)))


func _lean_basis(_l: float) -> Basis:
	return tilt


func seat_feet() -> Vector3:
	return global_transform * (tilt * (SEAT_AT + Vector3.UP * float(_r.get("eye", 0.78)))) - Vector3.UP * Player.EYE_STAND


func grips() -> Array[Vector3]:
	var xf: Transform3D = global_transform * Transform3D(tilt, Vector3.ZERO) * Transform3D(Basis(Vector3.UP, -steer * 0.5), BAR)
	return [xf * Vector3(-0.17, 0.0, 0.0), xf * Vector3(0.17, 0.0, 0.0)]


func dismount_spot() -> Vector3:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var flat: Transform3D = Transform3D(Basis(Vector3.UP, rotation.y), global_position)
	for off: Vector3 in [Vector3(-1.95, 0, 0.2), Vector3(1.95, 0, 0.2), Vector3(-1.95, 0, 1.4), Vector3(1.95, 0, 1.4), Vector3(0, 0, 2.7), Vector3(0, 0, -2.8)]:
		var w: Vector3 = flat * off
		var ex: Array[RID] = [get_rid()]
		if rider != null:
			ex.append(rider.get_rid())
		var hit: Dictionary = space.intersect_ray(PhysicsRayQueryParameters3D.create(w + Vector3.UP * 2.0, w + Vector3.DOWN * 2.5, 1, ex))
		if hit.is_empty() or (hit["normal"] as Vector3).y < 0.7 or not _may_stand(hit["position"]):
			continue
		var cap: CapsuleShape3D = CapsuleShape3D.new()
		cap.radius = 0.34
		cap.height = 1.6
		var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
		q.shape = cap
		q.transform = Transform3D(Basis.IDENTITY, (hit["position"] as Vector3) + Vector3.UP * 1.0)
		q.collision_mask = 1 | (1 << 5) | (1 << 8) | (1 << 10)
		q.exclude = ex
		if space.intersect_shape(q, 1).is_empty():
			return hit["position"]
	return super.dismount_spot()


# ---------------------------------------------------------------- the picture

func _build_picture() -> void:
	vis = Node3D.new()
	vis.name = "Visual"
	add_child(vis)
	var g: Node3D = Props.group(vis, "Frame", Vector3.ZERO)
	# the frame, the floor, the nose and the box behind, in white, orange and foil
	for s: float in [-1.0, 1.0]:
		MoonKit.strut(g, Vector3(s * 0.62, 0.52, -1.5), Vector3(s * 0.62, 0.52, 1.5), 0.11, "white")
		MoonKit.strut(g, Vector3(s * 0.78, 0.6, -0.55), Vector3(s * 0.78, 0.6, 0.75), 0.07, "orange")
		MoonKit.strut(g, Vector3(s * 0.78, 0.6, 0.75), Vector3(s * 0.7, 1.72, 0.78), 0.07, "orange")    # the hoop over the seats
		MoonKit.strut(g, Vector3(s * 0.7, 1.72, 0.78), Vector3(s * 0.62, 0.7, 1.5), 0.06, "orange")
		MoonKit.strut(g, Vector3(s * 0.62, 0.52, -1.5), Vector3(s * 0.45, 0.86, -1.62), 0.08, "white")
	MoonKit.strut(g, Vector3(-0.7, 1.72, 0.78), Vector3(0.7, 1.72, 0.78), 0.07, "orange")
	for z: float in [-1.22, -0.4, 0.5, 1.22]:
		MoonKit.strut(g, Vector3(-0.72, 0.5, z), Vector3(0.72, 0.5, z), 0.09, "steel")
	MoonKit.block(g, Vector3(-0.64, 0.54, -0.95), Vector3(0.64, 0.58, 0.85), "dark")
	MoonKit.obox(g, Vector3(0, 0.72, -1.42), Vector3(1.05, 0.34, 0.5), "white", Vector3(-14, 0, 0))
	MoonKit.obox(g, Vector3(0, 0.9, -1.4), Vector3(0.5, 0.03, 0.42), "orange", Vector3(-14, 0, 0))
	MoonKit.block(g, Vector3(-0.62, 0.6, 0.98), Vector3(0.62, 1.1, 1.52), "gold")
	MoonKit.block(g, Vector3(-0.66, 1.1, 0.94), Vector3(0.66, 1.14, 1.56), "white")
	for x: float in [-0.36, 0.0, 0.36]:   # the bottles
		MoonKit.cyl(g, Vector3(x, 1.36, 1.25), 0.14, 0.44, "teal" if x == 0.0 else "white")
		MoonKit.ball(g, Vector3(x, 1.6, 1.25), Vector3(0.26, 0.14, 0.26), "chrome")
	for x: float in [-0.46, 0.46]:        # two seats
		MoonKit.block(g, Vector3(x - 0.25, 0.66, 0.08), Vector3(x + 0.25, 0.76, 0.58), "leather")
		MoonKit.obox(g, Vector3(x, 1.06, 0.64), Vector3(0.5, 0.62, 0.08), "leather", Vector3(12, 0, 0))
		MoonKit.block(g, Vector3(x - 0.2, 0.58, 0.14), Vector3(x + 0.2, 0.66, 0.5), "dark")
	MoonKit.strut(g, Vector3(-0.46, 0.58, -0.74), BAR + Vector3(0, -0.06, -0.02), 0.06, "steel")
	MoonKit.obox(g, Vector3(0.1, 0.94, -0.72), Vector3(0.62, 0.22, 0.06), "dark", Vector3(-28, 0, 0))
	MoonKit.obox(g, Vector3(0.1, 0.96, -0.68), Vector3(0.5, 0.13, 0.03), "glow_teal", Vector3(-28, 0, 0))
	# the dish on its mast, the whip, the lamps
	MoonKit.strut(g, Vector3(0.62, 1.1, 1.5), Vector3(0.62, 2.3, 1.5), 0.045, "steel")   # (behind the seats, out of the driver's sight)
	MoonKit.cone(g, Vector3(0.62, 2.45, 1.5), 0.4, 0.2, "gold", Vector3(150, 0, 0))
	MoonKit.strut(g, Vector3(-0.6, 1.1, 1.5), Vector3(-0.75, 2.9, 1.62), 0.018, "orange")
	MoonKit.ball(g, Vector3(-0.75, 2.92, 1.62), Vector3.ONE * 0.07, "glow_orange")
	for x: float in [-0.36, 0.36]:
		MoonKit.cyl(g, Vector3(x, 0.78, -1.7), 0.12, 0.1, "chrome", Vector3(90, 0, 0))
		MoonKit.cyl(g, Vector3(x, 0.78, -1.76), 0.1, 0.03, "glow_white", Vector3(90, 0, 0))
		MoonKit.block(g, Vector3(x - 0.1, 0.7, 1.56), Vector3(x + 0.1, 0.78, 1.6), "glow_red")
	Props.settle(g)
	Props.bake(g)
	_bar = Props.group(vis, "Bar", BAR)
	MoonKit.strut(_bar, Vector3(-0.2, 0, 0), Vector3(0.2, 0, 0), 0.05, "rubber")
	MoonKit.ball(_bar, Vector3.ZERO, Vector3.ONE * 0.09, "orange")
	for i: int in 4:
		var turn: Node3D = Node3D.new()
		turn.position = WHEELS[i]
		vis.add_child(turn)
		var w: Node3D = _wheel(turn, signf((WHEELS[i] as Vector3).x))
		_turners.append(turn)
		_wheels.append(w)
		var arch: Node3D = Props.group(turn, "Arch", Vector3.ZERO)
		for k: int in 5:
			var a: float = deg_to_rad(20.0 + k * 35.0)
			MoonKit.obox(arch, Vector3(0, sin(a) * 0.6, -cos(a) * 0.6), Vector3(0.44, 0.03, 0.4), "orange", Vector3(rad_to_deg(a) - 90.0, 0, 0))
		Props.settle(arch)
		Props.bake(arch)
	var lc: Dictionary = _blk("light")
	headlight = SpotLight3D.new()
	headlight.name = "Headlamp"
	headlight.position = Vector3(0, 0.95, -1.8)
	headlight.rotation_degrees.x = -5.0
	headlight.spot_range = float(lc.get("range", 38.0))
	headlight.spot_angle = float(lc.get("angle_deg", 36.0))
	headlight.light_energy = float(lc.get("energy", 5.0))
	headlight.light_color = Color(0.95, 0.97, 1.0)
	headlight.shadow_enabled = false
	headlight.visible = false
	vis.add_child(headlight)


## A tyre of wire mesh with chevrons on it, an orange hub.
func _wheel(parent: Node3D, out: float) -> Node3D:
	var w: Node3D = Props.group(parent, "Wheel", Vector3.ZERO)
	MoonKit.cyl(w, Vector3.ZERO, WHEEL_RADIUS - 0.03, 0.3, "grey", Vector3(0, 0, 90))
	MoonKit.cyl(w, Vector3(out * 0.02, 0, 0), 0.3, 0.32, "dark", Vector3(0, 0, 90))
	MoonKit.cyl(w, Vector3(out * 0.04, 0, 0), 0.17, 0.34, "orange", Vector3(0, 0, 90))
	for i: int in 14:
		var a: float = TAU * i / 14.0
		var p: Vector3 = Vector3(0, sin(a), cos(a)) * (WHEEL_RADIUS - 0.015)
		for s: float in [-1.0, 1.0]:
			MoonKit.obox(w, p + Vector3(s * 0.075, 0, 0), Vector3(0.17, 0.035, 0.05), "steel", Vector3(-rad_to_deg(a) + 90.0, s * 24.0, 0))
	Props.settle(w)
	Props.bake(w)
	return w


func _place_picture(delta: float) -> void:
	if vis == null:
		return
	var f: float = Engine.get_physics_interpolation_fraction()
	var yaw: float = rotation.y
	var pos: Vector3 = global_position
	if _prev_pos.distance_to(global_position) < 3.0:
		pos = _prev_pos.lerp(global_position, f)
		yaw = lerp_angle(_prev_yaw, rotation.y, f)
	vis.global_transform = Transform3D(Basis(Vector3.UP, yaw) * tilt, pos)
	_spin = wrapf(_spin - MotorcycleRules.wheel_turn(speed, WHEEL_RADIUS, delta), -PI, PI)
	var turn: float = -steer * deg_to_rad(lerpf(28.0, 9.0, clampf(absf(speed) / 14.0, 0.0, 1.0)))
	for i: int in _wheels.size():
		_wheels[i].rotation.x = _spin
		_turners[i].rotation.y = turn if i < 2 else -turn * 0.5   # (all four steer, as the real one's did)
	if _bar != null:
		_bar.rotation.y = -steer * 0.5


## Dust from all the wheels at speed, in long slow arcs.
func _spray(delta: float) -> void:
	_spray_t -= delta
	if _spray_t > 0.0 or absf(speed) < 4.0 or not is_on_floor():
		return
	_spray_t = 0.1
	Effects.dust_puff(global_transform * (tilt * Vector3(0.95 if randf() < 0.5 else -0.95, 0.05, 1.5)), "earth", 3 if absf(speed) < 9.0 else 5)
