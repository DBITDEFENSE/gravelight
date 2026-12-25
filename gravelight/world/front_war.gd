extends Node3D
## One Front's forward batteries. One spotter flare marks the entire salvo.
## Authority alone chooses a target and resolves the blast against live actors.
const WORLD := Zombie.LAYER_WORLD | Zombie.LAYER_DOOR
const FX := preload("res://gravelight/world/front_war_fx.gd")
var cfg: Dictionary
var sky: FX
var target := Vector3.INF
var warning_left := 0.0
var next_salvo := 0.0
var strikes := 0
var kills := 0
var _rng := RandomNumberGenerator.new()
var _cursor := 0
var _round := 0


static func attach(root: Node3D) -> void:
	var settings := GLData.load_json("res://data/gravelight/front_war.json")
	if not settings.get("enabled", false):
		return
	var node = new()
	node.name = "FrontWar"
	node.cfg = settings
	root.add_child(node)


static func stage(number: int, table: Array) -> int:
	for i in range(table.size()-1, -1, -1):
		if number >= int(table[i].round):
			return i
	return -1


func _ready() -> void:
	_rng.randomize()
	next_salvo = cfg.first_after_s
	sky = FX.new()
	sky.name = "Battery"
	add_child(sky)
	sky.setup(cfg)
	if get_parent() is MapRoot and cfg.has("far_battles"):
		_install_battles.call_deferred()


func _install_battles() -> void:
	var battles := preload("res://gravelight/world/front_battles.gd").new()
	battles.name = "FarBattles"
	add_child(battles)
	battles.setup(get_parent(), cfg.far_battles)


func _physics_process(delta: float) -> void:
	# The round is in snapshots too, so a late joiner sees the same wrecks.
	if RoundManager.current_round != _round:
		_round = RoundManager.current_round
		sky.advance(_round)
	if not Net.is_authority():
		return
	if target.is_finite():
		warning_left -= delta
		if warning_left <= 0.0:
			var point := target
			target = Vector3.INF
			net_impact(point)
			Net.mirror(self, &"net_impact", [point])
			kills += _resolve(point)
		return
	if RoundManager.state != RoundManager.State.ROUND or RoundManager.is_special_round:
		return
	next_salvo -= delta
	if next_salvo > 0.0:
		return
	var index := stage(_round, cfg.stages)
	next_salvo = cfg.retry_s
	if index < 0:
		return
	# Leave the incoming-shell cues to the enemy tank during its encounter.
	var armour := get_tree().get_first_node_in_group(&"hostile_armour")
	if armour != null and (armour.pending or armour.state in [&"warning", &"live"]):
		return
	var row: Dictionary = cfg.stages[index]
	var at := _choose(row)
	if at.is_finite():
		var seed_v := _rng.randi()
		next_salvo = _rng.randf_range(row.interval[0], row.interval[1])
		net_warning(at, index, seed_v)
		Net.mirror(self, &"net_warning", [at, index, seed_v])


func net_warning(at: Vector3, index: int, seed_v: int) -> void:
	target = at
	warning_left = cfg.warning_s
	sky.warn(at, cfg.stages[index], seed_v)


func net_impact(at: Vector3) -> void:
	target = Vector3.INF
	warning_left = 0.0
	strikes += 1
	sky.land(at)


func _choose(row: Dictionary) -> Vector3:
	var people: Array[Player] = []
	for p: Player in get_tree().get_nodes_in_group(&"players"):
		if p.is_alive() and not p.downed and p.carry == null and absf(p.global_position.y) < 3.0:
			people.append(p)
	if people.is_empty():
		return Vector3.INF
	var anchor := people[_cursor % people.size()].global_position
	_cursor += 1
	var dir := get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir:
		for z in dir.active_zombies():
			if not _ordinary(z) or absf(z.global_position.y) > 1.0:
				continue
			var lead := (z.velocity * float(cfg.warning_s)).limit_length(cfg.max_lead_m)
			var predicted := z.global_position + lead
			var d := anchor.distance_to(predicted)
			if d >= row.range[0] and d <= row.range[1]:
				var pos := _open_air(predicted)
				if pos.is_finite():
					return pos
	# Keep pressure outside the buildings even if all walkers are under cover.
	var theta := _rng.randf_range(0.0, TAU)
	for i in 12:
		var ray := Vector3.RIGHT.rotated(Vector3.UP, theta + i * TAU / 12.0)
		var pos := _open_air(anchor + ray * _rng.randf_range(row.range[0], row.range[1]))
		if pos.is_finite():
			return pos
	return Vector3.INF


func _open_air(point: Vector3) -> Vector3:
	# Cast down from the sky, so a roof, wall top or canopy rejects the shot.
	var top := Vector3(point.x, 60.0, point.z)
	var hit := get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(top, Vector3(point.x,-0.6,point.z), WORLD))
	if hit.is_empty() or hit.position.y > 0.35 or hit.normal.y < 0.92:
		return Vector3.INF
	for p: Player in get_tree().get_nodes_in_group(&"players"):
		if p.global_position.distance_to(hit.position) < cfg.safe_m:
			return Vector3.INF
	return hit.position


func _ordinary(z: Zombie) -> bool:
	return is_instance_valid(z) and z.is_active() and z.enemy_id == &"ganger" \
		and z.reserved_for == null and not z.has_meta(&"bell_stage") and not z.is_turned() \
		and z.state in [Zombie.State.CHASE, Zombie.State.ATTACK, Zombie.State.STAGGER,
			Zombie.State.KNOCKDOWN, Zombie.State.GETUP]


func _resolve(at: Vector3) -> int:
	var dir := get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if not Net.is_authority() or not dir:
		return 0
	var space := get_world_3d().direct_space_state
	var total := 0
	for z in dir.active_zombies():
		if not _ordinary(z) or at.distance_to(z.global_position) > cfg.radius_m:
			continue
		var chest := z.global_position + Vector3.UP
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(at + Vector3.UP, chest, WORLD)).is_empty():
			continue
		if not space.intersect_ray(PhysicsRayQueryParameters3D.create(chest, chest + Vector3.UP*32, WORLD)).is_empty():
			continue
		# Use world damage, so neither players nor their perks get kill credit.
		z.take_damage(z.hp + 1.0, &"torso", &"field_battery", 0, &"world")
		if not z.is_active():
			total += 1
	return total
