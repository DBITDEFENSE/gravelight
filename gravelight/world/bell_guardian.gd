extends Node
## One host-controlled encounter per toll. Only the objective and health
## percentage need flags. The normal director replicates the actual enemy.
const NearSpawn := preload("res://gravelight/enemies/near_spawn.gd")
const Combat := preload("res://gravelight/world/bell_combat.gd")
const Presence := preload("res://gravelight/world/bell_presence.gd")
const DUEL := &"bell_duel"
const ACTIVE := &"deep_bell_guardian"
const HEALTH := &"deep_bell_guardian_hp"
const CLEARED := [&"deep_bell_chapel", &"deep_bell_sidings", &"deep_bell_bottom"]
static var _cfg := {}

static var _rules := {}
var combat: Node
var presence: Node
var intro_left := 0.0
var _credited := false
var _settled := false
var _serial := 0
var actor: Zombie
var stage: int
var _level: float
var _check := 0.0
var _away := 0.0


static func rules() -> Dictionary:
	if _rules.is_empty():
		_rules = GLData.load_json("res://data/gravelight/bell_ritual.json")
	return _rules


static func spec(index: int) -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json("res://data/gravelight/bell_guardians.json")
	return _cfg.guardians[index]


static func current() -> int:
	return int(GameState.flags.get(ACTIVE, 0)) - 1


static func objective() -> String:
	var row := spec(current())
	var duel: Dictionary = GameState.flags.get(DUEL, {})
	if duel.get("state", &"") == &"tell" or duel.get("state", &"") == &"open":
		return "%s   %d%%   /   %s" % [row.name, int(GameState.flags.get(HEALTH, 100)), rules().bells[current()].opening]
	return "Defeat %s   •   %s   •   %d%%" % [row.name, row.room, int(GameState.flags.get(HEALTH, 100))]


static func reset_active() -> void:
	GameState.set_flag(ACTIVE, 0)
	GameState.flags.erase(HEALTH)
	GameState.flags.erase(DUEL)


## Sparse checkpoints survive a hang inside spawn, puppet setup or audio.
static func trace(index: int, event: String) -> void:
	if Net.replicating() or Net.is_client():
		print("[bell %dms %s stage=%d] %s" % [Time.get_ticks_msec(), "guest" if Net.is_client() else "host", index, event])


func begin(index: int, p: Player, dir: ZombieDirector) -> bool:
	if not Net.is_authority() or current() >= 0 or GameState.has_flag(CLEARED[index]):
		return false
	trace(index, "find pad for player %d" % p.player_id)
	stage = index
	var row := spec(index)
	_level = p.global_position.y
	# Anchor by the actual ringer, not the host, who can be on another floor.
	# Foremen duck automatically under the 3.15 m tunnel roof.
	var at := _pad(dir, p, row) if row.has("pads") else Vector3.INF
	if not at.is_finite():
		at = NearSpawn.find(dir, row.min_m, row.max_m, 0.5, 1.95, false, true, p.global_position)
	if not at.is_finite() or absf(at.y - _level) > 1.2:
		return false
	trace(stage, "summon")
	actor = dir.summon_boss(StringName(row.kind), at) as Zombie
	if actor == null:
		return false
	trace(stage, "combat setup")
	_tune(row)
	actor.forced_target = p
	actor.set_meta(&"bell_stage",stage)
	actor.damaged.connect(_on_damage)
	intro_left = float(rules().bells[stage].intro_s)
	actor.visible = false
	combat = Combat.new()
	combat.name = "BellCombat"
	actor.add_child(combat)
	combat.setup(actor, stage, row)
	combat.set_live(false)
	presence = attach_presence(actor, stage, intro_left)
	combat.changed.connect(_publish)
	_publish({})
	GameState.flags[HEALTH] = 100
	GameState.set_flag(ACTIVE, stage + 1)
	return true


## The Bottom is only one bay. Its central ladder excludes the middle
## and roots fill the entire perimeter. Test the surveyed east rise and
## its side aisles before random sampling, taking the farthest free pad.
func _pad(dir: ZombieDirector, p: Player, row: Dictionary) -> Vector3:
	var world := dir.get_world_3d()
	var body := CapsuleShape3D.new()
	body.height = 1.95
	body.radius = 0.5
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = body
	probe.collision_mask = NearSpawn.SOLIDS | Zombie.LAYER_PLAYER | Zombie.LAYER_ZBODY
	var chosen := Vector3.INF
	var best := float(row.min_m)
	var players := dir._alive_players()
	var enemies := dir.active_zombies()
	for pad: Array in row.pads:
		var at := Vector3(pad[0], pad[1], pad[2]) + Vector3.UP * 0.04
		var d := at.distance_to(p.global_position)
		if d < best or d > row.max_m or not dir._in_open_zone(at) or dir.landing_near(at).is_finite():
			continue
		if not NearSpawn._spaced(at, row.min_m, 0.5, players, enemies):
			continue
		probe.transform = Transform3D(Basis.IDENTITY, at + Vector3.UP * (body.height * 0.5))
		if not world.direct_space_state.intersect_shape(probe, 1).is_empty():
			continue
		var path := NavigationServer3D.map_get_path(world.navigation_map, at, p.global_position, true, dir.nav_mask)
		if path.is_empty() or path[0].distance_to(at) > 0.18 or path[-1].distance_to(p.global_position) > 1.5:
			continue
		chosen = at
		best = d
	return chosen


func _tune(row: Dictionary) -> void:
	var round_bonus := minf(float(_cfg.max_round_bonus), maxi(0, RoundManager.current_round - 1) * float(_cfg.hp_per_round))
	var squad := 1.0 + maxi(0, RoundManager.players - 1) * float(_cfg.hp_per_player)
	actor.max_hp = roundf(float(row.health) * (1.0 + round_bonus) * squad)
	actor.hp = actor.max_hp
	# These are shared enemy tables. Only modify the individual guardian.



static func attach_presence(z: Zombie, index: int, arrival: float) -> Node:
	trace(index, "presence begin actor=%d" % z.net_id)
	if index == Combat.Bell.CANTOR and z.puppet:
		Combat.fit_throat(z, spec(index).combat)
	if z is Foreman:
		var size: Array = rules().iron_fit.scale
		z._pivot.scale = Vector3(size[0],size[1],size[2])
		z.set_meta(&"bell_fit",rules().iron_fit)
	var fx: Node = Presence.new()
	fx.name = "BellPresence"
	z.add_child(fx)
	fx.setup(z,index,arrival)
	trace(index, "presence ready")
	return fx


func _publish(info: Dictionary) -> void:
	if _settled or not is_instance_valid(actor):
		return
	var snapshot := info.duplicate()
	if intro_left > 0.0:
		snapshot = {"state": &"arriving","remaining": intro_left,"stage":stage}
	_serial += 1
	snapshot["actor"] = actor.net_id
	snapshot["serial"] = _serial
	GameState.flags[DUEL] = snapshot
	if intro_left <= 0.0 and is_instance_valid(presence):
		presence.apply_snapshot(snapshot)


func _on_damage(amount: float, _limb: StringName, pid: int, kind: StringName) -> void:
	if amount > 0.0 and actor.hp <= 0.0 and intro_left <= 0.0:
		_credited = pid > 0 and kind != &"world"


func _physics_process(delta: float) -> void:
	# Match this instance, even if another boss of the same type died.
	if not is_instance_valid(actor) or actor.is_queued_for_deletion() or not actor.is_inside_tree():
		_finish(false)
		return
	if actor.state == Zombie.State.DEAD:
		_finish(_credited and absf(actor.global_position.y - _level) < float(rules().max_floor_gap))
		return
	if intro_left > 0.0:
		actor.visible = false
		intro_left = maxf(0.0, intro_left - delta)
		if intro_left <= 0.0:
			actor.visible = true
			trace(stage, "fight")
			combat.set_live(true)
			_publish(combat.snapshot())
	_check -= delta
	if _check > 0.0:
		return
	_check = float(rules().sync_period_s)
	if Net.replicating() and GameState.flags.has(DUEL):
		GameState.flags[DUEL]["remaining"] = intro_left if intro_left > 0.0 else combat.remaining
	GameState.flags[HEALTH] = clampi(ceili(100.0 * actor.hp / actor.max_hp), 1, 100)
	var closest: Player = null
	var best := INF
	for player: Player in get_tree().get_nodes_in_group(&"players"):
		if not player.is_alive() or player.downed or absf(player.global_position.y - _level) > float(rules().max_floor_gap):
			continue
		var distance := player.global_position.distance_squared_to(actor.global_position)
		if distance < best:
			closest = player
			best = distance
	actor.forced_target = closest
	_away = _away + _check if closest == null else 0.0
	# A guardian can't use a shaft. Don't strand a round when the last
	# survivor leaves its level. No reward or progress for abandoning a fight.
	if _away >= float(_cfg.abandon_s) or absf(actor.global_position.y - _level) > float(rules().max_floor_gap) or not actor.is_active():
		if Net.replicating():
			Net.session.zombie_event(actor, &"gone", [])
		actor.director.on_zombie_returned(actor)
		_finish(false)


func _finish(won: bool) -> void:
	if _settled:
		return
	trace(stage, "finish won=%s" % won)
	_settled = true
	if is_instance_valid(presence):
		presence.end(won)
	if won:
		GameState.set_flag(CLEARED[stage])
		PowerupManager.spawn(StringName(rules().bells[stage].reward), actor.global_position)
	reset_active()
	queue_free()
