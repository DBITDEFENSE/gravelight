class_name ZombieDog
extends Zombie
## The Totenhund: a dead dog (DogRig "dead") that hunts with the horde. It chases as any Zombie does; what is its own
## is the body, its hitboxes (head, body, legs), the bite (it sinks, springs down a set line, and a side-step makes it
## miss) and a death without the human ragdoll. ZombieDirector keeps the bodies in a kennel and sends them in place
## of some of the round's dead. Numbers: enemies.json "totenhund".

const BOXES: Array = [["Head_0", &"head", Vector3(0.2, 0.2, 0.32), Vector3(0, 0.7, -0.55)], ["Body", &"torso", Vector3(0.32, 0.4, 0.42), Vector3(0, 0.47, -0.14)],
	["Hips", &"torso", Vector3(0.28, 0.34, 0.36), Vector3(0, 0.5, 0.24)], ["Body", &"legs", Vector3(0.28, 0.32, 0.6), Vector3(0, 0.16, 0.03)]]

var rig: DogRig
var _dog_boxes: Array[Hitbox] = []
var _last: Vector3 = Vector3.INF
var _last_yaw: float = 0.0
var _att_t: float = -1.0
var _bark_t: float = 1.0
var _acc: float = 0.0


func _ready() -> void:
	super._ready()
	rig = DogRig.new("dead")
	rig.scale = Vector3.ONE * 1.18
	_pivot.add_child(rig)
	for b: Array in BOXES:
		var hb: Hitbox = Hitbox.new()
		hb.setup(self, b[1], (b[2] as Vector3) * 1.18)
		hb.collision_layer = 0
		hb.position = (b[3] as Vector3) * 1.18
		_pivot.add_child(hb)
		_dog_boxes.append(hb)


## Host: sent in at `at`.
func let_loose(spec: Dictionary, at: Vector3, prey_player: Player) -> void:
	var sp: ZombieSpawn = ZombieSpawn.new()
	sp.kind = &"edge"
	director.add_child(sp)
	sp.global_position = at
	spec["enemy_id"] = &"totenhund"
	spec["tier"] = &"run"
	activate(spec, sp, prey_player)
	sp.queue_free()
	_dress()
	GLBus.enemy_spawned.emit(enemy_id, get_instance_id())


func _dress() -> void:
	_skel.hide()
	# T-606: nobody sees the human body it is built on, so its joints are not solved every frame either
	_skel.modifier_callback_mode_process = Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL
	for g: MeshInstance3D in _gear:
		g.hide()
	for hb: Hitbox in _hitboxes:
		if not _dog_boxes.has(hb):
			hb.collision_layer = 0
	_hitboxes.assign(_dog_boxes)
	for hb: Hitbox in _hitboxes:
		hb.collision_layer = Hitbox.LAYER_HITBOX
	_marke_layers(false)
	var cap: CapsuleShape3D = CapsuleShape3D.new()
	cap.radius = 0.28
	cap.height = 0.86
	_collision.shape = cap
	_collision.position = Vector3(0, 0.43, 0)
	_pivot.scale = Vector3.ONE
	_last = Vector3.INF
	_att_t = -1.0
	rig.collapse = 0.0
	rig.leap = 0.0
	rig.bite = 0.0
	rig.crouch = 0.0
	AudioDirector.play_3d("zombie_growl_low", global_position + Vector3.UP * 0.6, 2.0, 0.1)


func _update_attack(delta: float) -> void:
	var wind: float = float(_cfg["attack_windup"])
	var air: float = float(_cfg.get("spring_s", 0.32))
	if _state_t < wind:
		_halt(delta)
		if is_instance_valid(target) and _state_t < wind * 0.7:
			_lunge_dir = target.global_position - global_position
			_lunge_dir.y = 0.0
			_lunge_dir = _lunge_dir.normalized() if _lunge_dir.length() > 0.05 else -global_basis.z
		_face(global_position + _lunge_dir)
		return
	if _state_t < wind + air:
		var v: float = float(_cfg.get("spring_mps", 7.5))
		velocity.x = _lunge_dir.x * v
		velocity.z = _lunge_dir.z * v
		_apply_gravity(delta)
		move_and_slide()
		if not _attack_hit_done and is_instance_valid(target) and target.is_alive():
			var d: Vector3 = target.global_position - global_position
			if absf(d.y) < 1.3 and Vector2(d.x, d.z).length() < float(_cfg.get("bite_m", 1.15)) and _clear_to(target):
				_attack_hit_done = true
				target.take_hit(_hit_damage(), self)
				AudioDirector.play_3d("boss_hit_flesh", global_position + Vector3.UP * 0.7, -4.0, 0.1)
		return
	_halt(delta)
	if _state_t >= wind + air + 0.35:
		_attack_cd = float(_cfg["attack_interval"])
		_enter(State.CHASE)


func _process(delta: float) -> void:
	if state == State.INACTIVE:
		return
	if not _fx_q.is_empty():
		drain_death_fx()
	_acc += delta
	var cam: Camera3D = get_viewport().get_camera_3d()
	var far: float = cam.global_position.distance_squared_to(global_position) if cam != null else 0.0
	var hidden: bool = view_lod and _vl_camera() and out_of_view(global_position + Vector3.UP * 0.5 - vl_pos, vl_fwd, vl_cos)
	if (far > 1600.0 or hidden) and _acc < 0.09 or far > 225.0 and _acc < 0.032:
		return
	var dt: float = _acc
	_acc = 0.0
	if not _last.is_finite() or _last.distance_squared_to(global_position) > 9.0:
		_last = global_position
		_last_yaw = rotation.y
	var step: Vector3 = global_position - _last
	step.y = 0.0
	_last = global_position
	rig.speed = lerpf(rig.speed, step.length() / maxf(dt, 0.001), 1.0 - exp(-dt * 14.0))
	rig.turn = clampf(wrapf(_last_yaw - rotation.y, -PI, PI) / maxf(dt, 0.001) * 0.35, -1.0, 1.0)
	_last_yaw = rotation.y
	if state == State.ATTACK:
		_att_t = 0.0 if _att_t < 0.0 else _att_t + dt
	else:
		_att_t = -1.0
	var w: float = float(_cfg.get("attack_windup", 0.3))
	var up: bool = _att_t >= w and _att_t < w + 0.32
	rig.crouch = move_toward(rig.crouch, 1.0 if _att_t >= 0.0 and _att_t < w else 0.0, dt * 7.0)
	rig.leap = move_toward(rig.leap, 1.0 if up else 0.0, dt * 8.0)
	rig.bite = move_toward(rig.bite, 1.0 if up else 0.0, dt * 9.0)
	if state == State.DEAD:
		rig.collapse = minf(1.0, _state_t / 0.45)
		rig.speed = 0.0
		rig.position.y = -0.7 * clampf((_state_t - 5.0) / 1.6, 0.0, 1.0)
	else:
		rig.position.y = 0.24 * sin(PI * clampf((_att_t - w) / 0.32, 0.0, 1.0)) if up else 0.0
	rig.tick(dt)


func _update_audio(delta: float) -> void:
	_bark_t -= delta
	if _bark_t <= 0.0 and is_active():
		_bark_t = randf_range(1.6, 4.0)
		var p: AudioStreamPlayer3D = AudioDirector.play_3d("dog_snarl", global_position + Vector3.UP * 0.6, 0.0, 0.06)
		if p != null:
			p.pitch_scale = randf_range(0.72, 0.85)


func has_rig() -> bool:
	return false


func _update_senses(_delta: float) -> void:
	pass


func _start_death() -> void:
	state = State.DEAD
	_state_t = 0.0
	Effects.gore.death(self, 0.6)


func _update_dead(_delta: float) -> void:
	if _state_t > 6.8:
		deactivate()
		if director != null:
			director.call("on_zombie_returned", self)


func _queue_death_fx(what: StringName, args: Array) -> void:
	if what != &"sever" and what != &"pop":
		super._queue_death_fx(what, args)


func _pop_head() -> void:
	pass


func sever_limb(_bone: String) -> void:
	pass


func become_crawler() -> void:
	pass


func _knockdown() -> void:
	force_stagger()


func grab(_by: Player) -> bool:
	return false


func begin_takedown(_by: Player, _move_id: StringName) -> bool:
	return false


func recycle() -> void:
	kill_silently()


func puppet_activate(enemy: StringName, tier_v: StringName, variant: String, hp_max: float, pos: Vector3, yaw: float, st: int, sub: int, local_p: Player) -> void:
	super.puppet_activate(enemy, tier_v, variant, hp_max, pos, yaw, st, sub, local_p)
	_dress()
