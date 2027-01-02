class_name GymDummies
extends Node3D
## UPDATE 25 section 8 (T-357): the Gun Feel Gym's five dummy zombies, resettable. Each child Marker3D is a mark
## (T-362 adds crippled = a crawler held at its mark, back = stands facing away along its mark; the TakedownDummies
## holder carries the takedown set) (meta `mode`: idle = stands where it is (Zombie.hold_still: a shove or a grab still works on it), walk = comes at you, stagger = kept staggered so a body shield can be
## grabbed, free = an ordinary zombie). reset_all() puts every dummy back at its mark alive (a dead or wandered one is
## returned to the director's pool and a fresh one is raised there). The dummies are real zombies made through the
## ZombieDirector, so every system that acts on zombies acts on them (shots, lunge, shove, grab, dive).

const GROUP: StringName = &"gym_dummies"
const HOLD_STATES: Array = [Zombie.State.CHASE, Zombie.State.ATTACK, Zombie.State.STAGGER]

var _dummies: Dictionary = {}    # mark name -> Zombie
var _pending: Array = []         # mark names waiting for a free zombie
var _retry_t: float = 0.0
var _frozen: Dictionary = {}     # mark name -> true once an idle dummy was frozen


func _ready() -> void:
	add_to_group(GROUP)
	GLConsole.register("gym_reset", GymDummies.console_reset, "Put the Gun Feel Gym's dummy zombies back at their marks")
	if bool(get_meta("raise_on_ready", true)):
		get_tree().create_timer(float(GymDummies.cfg().get("first_raise_s", 0.8))).timeout.connect(reset_all)   # after the navmesh's first sync


static func console_reset(_a: PackedStringArray) -> String:
	var tree: SceneTree = Engine.get_main_loop() as SceneTree
	var g: GymDummies = tree.get_first_node_in_group(GROUP) as GymDummies if tree != null else null
	if g == null:
		return "No gym dummies in this scene."
	g.reset_all()
	return "Dummies reset."


## The marks: [{id, pos: Vector3, mode: StringName, yaw: float}] in child order.
func marks() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Node in get_children():
		var m: Marker3D = c as Marker3D
		if m != null:
			out.append({"id": String(m.name), "pos": m.global_position, "mode": StringName(str(m.get_meta("mode", "free"))), "yaw": m.rotation.y})
	return out


func dummy(id: String) -> Zombie:
	var z: Zombie = (_dummies.get(id) if is_instance_valid(_dummies.get(id)) else null) as Zombie
	return z if (z != null and is_instance_valid(z)) else null


func is_pending() -> bool:
	return not _pending.is_empty()


## Every dummy back at its mark alive.
func reset_all() -> void:
	_pending.clear()
	for m: Dictionary in marks():
		_clear(str(m["id"]))
		_pending.append(str(m["id"]))
	_retry_t = 0.0
	for t: Node in get_tree().get_nodes_in_group(GymTarget.GROUP):
		(t as GymTarget).clear_hits()


func _clear(id: String) -> void:
	var z: Zombie = dummy(id)
	_dummies.erase(id)
	_frozen.erase(id)
	if z == null:
		return
	var was_active: bool = z.is_active() or z.state == Zombie.State.DEAD
	z.set_physics_process(true)
	if z.state != Zombie.State.INACTIVE:
		z.deactivate()
		if was_active and z.director != null:
			RoundManager.alive = maxi(0, RoundManager.alive - 1)
			z.director.on_zombie_returned(z)


func _director() -> ZombieDirector:
	return get_tree().get_first_node_in_group(&"director") as ZombieDirector


func _physics_process(delta: float) -> void:
	if not _pending.is_empty():
		_retry_t -= delta
		if _retry_t <= 0.0:
			_retry_t = float(GymDummies.cfg().get("respawn_retry_s", 0.5))
			_raise_next()
	for m: Dictionary in marks():
		_hold(m)


## One pending dummy: a zombie from the director's pool, raised at its mark.
func _raise_next() -> void:
	var d: ZombieDirector = _director()
	if d == null:
		return
	var by_id: Dictionary = {}
	for m: Dictionary in marks():
		by_id[str(m["id"])] = m
	while not _pending.is_empty():
		var id: String = str(_pending[0])
		if not by_id.has(id):
			_pending.pop_front()
			continue
		var at: Vector3 = (by_id[id] as Dictionary)["pos"]
		var before: Array[Zombie] = d.active_zombies()
		if d.spawn_burst([at], 1) < 1:
			return   # the pool is empty right now: try again
		for z: Zombie in d.active_zombies():
			if not before.has(z):
				_dummies[id] = z
				z.global_position = at
				z.rotation.y = float((by_id[id] as Dictionary)["yaw"])
				z.velocity = Vector3.ZERO
				if StringName((by_id[id] as Dictionary)["mode"]) == &"stagger" and not BodyShield.can_shield(z):
					z.redress(str(BodyShield.cfg().get("dummy_kit", "soldier")))   # T-355: the shield dummy is always one that may be held
				break
		_pending.pop_front()
		return


func _hold(m: Dictionary) -> void:
	var id: String = str(m["id"])
	var z: Zombie = dummy(id)
	if z == null or not HOLD_STATES.has(z.state):
		return
	match StringName(m["mode"]):
		&"idle":
			if not _frozen.has(id):
				z.global_position = m["pos"]
				z.velocity = Vector3.ZERO
				z.hold_still = true   # T-355: stands still but still takes a shove, a grab, a shot's stagger (physics stays on)
				_frozen[id] = true
		&"stagger":
			if bool(GymDummies.cfg().get("stagger_hold", true)) and (z.state == Zombie.State.CHASE or z.state == Zombie.State.ATTACK):
				z.force_stagger()
		&"crippled":   # T-362: a crawler held where it lies (open to a takedown as crippled)
			if not z.is_crawler:
				z.become_crawler()
			z.global_position = Vector3(m["pos"].x, z.global_position.y, m["pos"].z)
			z.velocity = Vector3.ZERO
			z.hold_still = true
		&"back":   # T-362: stands still facing away along its mark (open as unaware from behind)
			z.hold_still = true
			z.global_position = Vector3(m["pos"].x, z.global_position.y, m["pos"].z)
			z.velocity = Vector3.ZERO
			z.rotation.y = float(m["yaw"])


static func cfg() -> Dictionary:
	return (GLData.load_json("res://data/gravelight/test_gym.json") as Dictionary).get("hold", {})
