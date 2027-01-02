class_name Takedowns
extends RefCounted
## UPDATE 27 section 1 (T-361): takedowns. A takedown is a short finishing move on an OPEN zombie (staggered or knocked
## down, crippled, unaware from behind, held as a body shield, or inside a chain's window): the mover is carried to
## reach.snap_m with the knife lunge's exact-distance carry, the view is pulled on, the move plays for its seconds and
## kills at timing.impact_frac; from timing.cancel_frac on (the last third) it can be cancelled into a shove, slide,
## dive, shot, reload or the next takedown. After a kill the chain window opens: the nearest legal body within
## chain.radius_m is open by itself. While a move runs the mover takes protect.front_damage_mult from the front arc,
## cannot be grabbed, and takes hits from behind in full (one also opens the cancel at once). Rewards per link and at
## x3 / x5 / x8 are paid on the host. Pure rules + the per-player State (a meta on the Player, CloseQuarters' pattern:
## player.gd carries no fields). Every number is data/gravelight/takedowns.json (read live).
##
## The calls (frozen, docs/u27/CONTRACT.md): enabled, legal, open_reason, target_for, pick_move, try_start, tick, state,
## damage_mult, blocks_grab. The look is TakedownAnim's (T-362): begin / step / impact / finish are called on every
## machine that shows a move; until T-362 lands this file shows a plain stand-in (the knife arm's swing, a gun's flash,
## the body's stagger take, the normal kill and ragdoll).
##
## Online: the host decides. A client's press starts its own move at once (presentation) and asks the host through
## `_rpc_zfx &"takedown"` (the move's index); the host checks open / reach / flags / the claim (Zombie.begin_takedown)
## and runs the authoritative clock (the body's TAKEDOWN tick drives a remote mover's record), kills at the impact,
## pays, and tells everyone (`zev fx` takedown / takedown_end / takedown_refused). A late joiner gets the state after
## the spawn event (resync).

const SETTING: String = "takedowns"
const MODES: PackedStringArray = ["auto", "on", "off"]
const MODE_LABELS: PackedStringArray = ["Auto (on in Story, off in Classic Rules)", "On", "Off"]
## The meta that holds a player's State.
const META: StringName = &"takedowns"
## The boss takedown's move id (not a row of `moves`: the boss block holds its numbers).
const BOSS_MOVE: StringName = &"boss_takedown"
## A length or a time under this is nothing.
const EPS: float = 0.0001
## The zev fx kinds this file sends and hears.
const FX_BEGIN: StringName = &"takedown"
const FX_END: StringName = &"takedown_end"
const FX_REFUSED: StringName = &"takedown_refused"
## The _rpc_zfx effects a client sends.
const ZFX_START: StringName = &"takedown"
const ZFX_CANCEL: StringName = &"takedown_cancel"
## The player op the host sends a remote mover for a reward that runs on their machine.
const OP: StringName = &"takedown"
## A move's index sent as a float: rounded back.
const INDEX_ROUND: float = 0.5


## The per-player takedown state, kept as a meta on the Player.
class State extends RefCounted:
	var clock: float = 0.0              # seconds on this state's clock (self-ticked: the tick's own; else the wall clock)
	var self_ticked: bool = false       # Takedowns.tick runs for this player (the local human); else the body's tick drives it
	var active: bool = false
	var move_id: StringName = &""
	var move: Dictionary = {}
	var k: float = 0.0                  # 0..1 through the move
	var t: float = 0.0                  # seconds into the move (its own clock)
	var seconds: float = 0.0            # the move's length (x the perk hook)
	var target: Zombie = null
	var impacted: bool = false
	var can_cancel: bool = false
	var rear_hit: bool = false
	var hitstop_left: float = 0.0
	var pending: bool = false           # a client: asked the host, no answer yet
	var chain: int = 0                  # links so far (kills in this chain)
	var window_until: float = -1000.0   # the chain window closes then (clock)
	var window_open_after: bool = false # a kill landed in the running move: the window opens when it ends
	var cooldown_until: float = -1000.0
	var window_left: float = 0.0        # (refreshed) seconds of the chain window left
	var cooldown_left: float = 0.0      # (refreshed) seconds of the cooldown left
	var recent: Array[StringName] = []  # the last moves, newest last
	var rewards_given: Dictionary = {}  # chain length -> true (each reward once per chain)
	var melee_hold_t: float = -1.0      # seconds the melee key has been held over an open body (-1 = not deferring)
	var melee_swing_next: bool = false  # let go early: the knife swings this tick
	var last_name: String = ""          # the last move's name (the meter)
	var last_kill_clock: float = -1000.0
	var takedowns: int = 0              # moves that killed (tools, tests)
	var last_link: bool = false         # at the last impact no other legal body was inside the chain radius
	var cinematic: bool = false         # the cinematic camera is cut in for this move (TakedownCamera)
	var protect_until: float = -1000.0  # (T-362) a record the body drove ended at its kill: its protection lasts to the move's end


static func state_of(p: Object) -> State:
	if p == null:
		return null
	if not p.has_meta(META):
		var st: State = State.new()
		st.clock = now_s()
		p.set_meta(META, st)
	return p.get_meta(META) as State


## The frozen read: the player's state with its derived numbers refreshed.
static func state(p: Object) -> State:
	var st: State = state_of(p)
	if st != null:
		_refresh(p, st)
	return st


static func cfg() -> Dictionary:
	return GLData.table("takedowns")


static func sec(name: String) -> Dictionary:
	return cfg().get(name, {}) as Dictionary


static func moves() -> Dictionary:
	return sec("moves")


static func move_row(id: StringName) -> Dictionary:
	if id == BOSS_MOVE:
		var B: Dictionary = sec("boss")
		return {"kind": "boss", "name": "Boss takedown", "seconds": float(B.get("seconds", 1.4)), "needs": [], "weight": 0.0}
	return moves().get(String(id), {}) as Dictionary


## The wall clock in seconds (the states nobody ticks, boss cooldowns).
static func now_s() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


static func _now(st: State) -> float:
	return st.clock if st.self_ticked else now_s()


# ================================================================== the switch

static func mode_of(values: Dictionary) -> String:
	var m: String = str(values.get(SETTING, str(cfg().get("enabled_default", "auto"))))
	return m if MODES.has(m) else "auto"


## Pure: on / off are the player's call; auto follows the rules mode (on in Story, off under Classic Rules).
static func enabled_for(values: Dictionary) -> bool:
	match mode_of(values):
		"on":
			return true
		"off":
			return false
	return not bool(values.get("classic_rules", false))


## The setting (BodyShield.enabled's pattern): online the host's own decides every request (a client always asks).
static func enabled() -> bool:
	return enabled_for(GLSettings.values)


# ================================================================== who may be taken down

## The flag row for a body (by CloseQuarters.flag_id: the tagged kinds keep enemy_id ganger).
static func flag_row(z: Zombie) -> Dictionary:
	var rows: Dictionary = sec("enemy_flags")
	var id: String = CloseQuarters.flag_id(z)
	for m: Variant in rows.get("_meta_rows", []) as Array:
		if z != null and z.has_meta(str(m)):
			id = str(m)   # a tag the shove's flag_id does not know (the wing walk's climbers)
	if rows.has(id) and rows[id] is Dictionary:
		return rows[id]
	return rows.get("default", {"flag": str(cfg().get("default_flag", "full"))}) as Dictionary


static func flag_of(z: Zombie) -> String:
	return str(flag_row(z).get("flag", str(cfg().get("default_flag", "full"))))


## A boss's row in boss.bosses ({} = none).
static func boss_row(z: Zombie) -> Dictionary:
	var rows: Dictionary = sec("boss").get("bosses", {}) as Dictionary
	var id: String = CloseQuarters.flag_id(z)
	return rows.get(id, {}) as Dictionary


## The respect rule (what the body carries, never its state): a Zombie, not a person's identity (the metas `person`,
## `hard_truth_pid`), not a scripted or story body, not dormant. Companions, named characters, civilians, survivors
## and Jakub are never Zombie instances (a test keeps it so); the bosses on a real person's likeness are refused by
## their boss row.
static func respects(z: Object) -> bool:
	if not (z is Zombie):
		return false
	var zz: Zombie = z as Zombie
	for m: Variant in sec("respect").get("metas", ["person", "hard_truth_pid"]) as Array:
		if zz.has_meta(str(m)):
			return false
	if zz.is_dormant() or zz.forced_target != null or zz.prey != null:
		return false
	return true


## The frozen read: may this body ever be taken down (flags, respect)? A boss only through its boss row.
static func legal(z: Object) -> bool:
	if not respects(z):
		return false
	var zz: Zombie = (z if is_instance_valid(z) else null) as Zombie
	if not is_instance_valid(zz) or not zz.is_active():
		return false
	if CloseQuarters.is_boss(zz):
		return bool(boss_row(zz).get("ok", false)) and zz.has_method(&"takedown_open")
	return flag_of(zz) != "immune"


static func _state_name(z: Zombie) -> String:
	return str(Zombie.State.keys()[z.state])


## Flat angle (degrees) between the body's facing and the line from it to `from`.
static func angle_from_facing(z: Node3D, from: Vector3) -> float:
	var f: Vector3 = -z.global_basis.z
	var to: Vector3 = from - z.global_position
	var f2: Vector2 = Vector2(f.x, f.z)
	var t2: Vector2 = Vector2(to.x, to.z)
	if f2.length_squared() < EPS or t2.length_squared() < EPS:
		return 0.0
	return rad_to_deg(f2.normalized().angle_to(t2.normalized()))


static func _abs_angle(z: Node3D, from: Vector3) -> float:
	return absf(angle_from_facing(z, from))


## The body's own reasons to be open (no chain): &"held" (in the mover's arm), &"stagger" (staggered or knocked down),
## &"crippled", &"unaware" (the mover inside its rear arc and it is not attacking the mover), else &"".
static func own_reason(z: Zombie, p: Player) -> StringName:
	var O: Dictionary = sec("open")
	if z == null or not is_instance_valid(z) or not z.is_active():
		return &""
	if (O.get("never_states", []) as Array).has(_state_name(z)) or z.is_pushed():
		return &""
	if z.state == Zombie.State.HELD:
		return &"held" if bool(O.get("held", true)) and p != null and z.holder() == p else &""
	if CloseQuarters.is_boss(z):
		return &"stagger" if z.has_method(&"takedown_open") and bool(z.call(&"takedown_open")) else &""
	if bool(O.get("stagger", true)) and z.state == Zombie.State.STAGGER:
		return &"stagger"
	if bool(O.get("knockdown", true)) and (O.get("knockdown_states", ["KNOCKDOWN", "GETUP"]) as Array).has(_state_name(z)):
		return &"stagger"
	if bool(O.get("crippled", true)) and z.is_crawler:
		return &"crippled"
	if bool(O.get("unaware", true)) and p != null:
		var rear_half: float = float(O.get("unaware_rear_arc_deg", 110.0)) * 0.5
		var attacking: bool = z.state == Zombie.State.ATTACK and z.target == p
		if not attacking and _abs_angle(z, p.global_position) >= 180.0 - rear_half:
			return &"unaware"
	return &""


## The frozen read: why `z` is open to `p` now: &"stagger", &"crippled", &"unaware", &"held", &"chain" or &"".
static func open_reason(z: Object, p: Player) -> StringName:
	if not legal(z):
		return &""
	var zz: Zombie = z as Zombie
	if zz.taken_by != null and is_instance_valid(zz.taken_by) and zz.taken_by != p:
		return &""
	var r: StringName = own_reason(zz, p)
	if r != &"":
		return r
	if p != null and chain_open(p) and chain_target(p) == zz:
		return &"chain"
	return &""


## True while `p`'s chain window is open (or a kill in the running move will open it).
static func chain_open(p: Player) -> bool:
	var st: State = state_of(p)
	_refresh(p, st)
	return st.window_left > 0.0 or (st.active and st.impacted)


static func _director_zombies(p: Node) -> Array:
	if p == null or not p.is_inside_tree():
		return []
	var dir: Node = p.get_tree().get_first_node_in_group(&"director")
	if dir == null or not dir.has_method(&"active_zombies"):
		return []
	return dir.call(&"active_zombies")


## The nearest takedown-legal body within chain.radius_m of `p` (on the flat, inside chain.cone_deg, within
## reach.max_dy_m) that nobody else has: the one the chain window opens. Null when none.
static func chain_target(p: Player) -> Zombie:
	var C: Dictionary = sec("chain")
	var R: Dictionary = sec("reach")
	var st: State = state_of(p)
	var best: Zombie = null
	var best_d: float = float(C.get("radius_m", 4.0))
	var cos_c: float = cos(deg_to_rad(float(C.get("cone_deg", 100.0))))
	var fwd: Vector3 = _flat_fwd(p)
	for o: Variant in _director_zombies(p):
		var z: Zombie = o as Zombie
		if z == null or not legal(z) or z == st.target and st.active:
			continue
		if (sec("open").get("never_states", []) as Array).has(_state_name(z)):
			continue
		if z.taken_by != null and is_instance_valid(z.taken_by) and z.taken_by != p:
			continue
		var to: Vector3 = z.global_position - p.global_position
		if absf(to.y) > float(R.get("max_dy_m", 1.4)):
			continue
		var flat: Vector3 = Vector3(to.x, 0.0, to.z)
		var d: float = flat.length()
		if d > best_d or (d > EPS and fwd.dot(flat / d) < cos_c):
			continue
		best_d = d
		best = z
	return best


static func _flat_fwd(p: Node3D) -> Vector3:
	var f: Vector3 = -p.global_basis.z
	f.y = 0.0
	return f.normalized() if f.length_squared() > EPS else Vector3.FORWARD


## Where the reach is measured from: the eye (the camera) for a player with one, else the chest.
static func _eye(p: Player) -> Vector3:
	if p.camera != null and p.camera.is_inside_tree():
		return p.camera.global_position
	return p.global_position + Vector3.UP * float(CloseQuarters.shove_cfg().get("chest_h_m", 1.2))


## True when nothing of the world lies between the mover's eye and the body's chest (reach.needs_line_of_sight).
static func _sees(p: Player, z: Zombie) -> bool:
	if not bool(sec("reach").get("needs_line_of_sight", true)) or not p.is_inside_tree():
		return true
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state
	var aim: Vector3 = z.global_position + Vector3.UP * float(sec("reach").get("aim_h_m", 1.0))
	return CloseQuarters.clear_line(space, _eye(p), aim, [p.get_rid(), z.get_rid()])


## The reach for this body: the boss row's, else reach.range_m; a chained body: chain.radius_m.
static func reach_for(z: Zombie, reason: StringName) -> float:
	if CloseQuarters.is_boss(z):
		return float(boss_row(z).get("reach_m", sec("boss").get("reach_m", 4.0)))
	if reason == &"chain":
		return float(sec("chain").get("radius_m", 4.0))
	return float(sec("reach").get("range_m", 2.5))


static func snap_for(z: Zombie) -> float:
	if CloseQuarters.is_boss(z):
		return float(boss_row(z).get("snap_m", sec("boss").get("snap_m", 2.2)))
	return float(sec("reach").get("snap_m", 1.05))


## T-362: how many other live zombies stand within `radius_m` of `z` (the bots' safety rule).
static func others_near(p: Node, z: Zombie, radius_m: float) -> int:
	var n: int = 0
	for o: Variant in _director_zombies(p):
		var e: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if e == null or e == z or not is_instance_valid(e) or not e.is_active() or e.state == Zombie.State.DEAD:
			continue
		if e.global_position.distance_to(z.global_position) <= radius_m:
			n += 1
	return n


## The frozen read: what the key would take now, or null. The held body first (the shield finish), then the nearest
## open body within its reach, inside reach.cone_deg of the view (a chained body: chain.cone_deg), with a line of sight.
static func target_for(p: Player) -> Zombie:
	if p == null or not is_instance_valid(p):
		return null
	var held: Zombie = CloseQuarters.state_of(p).held if p.has_meta(CloseQuarters.META) else null
	if held != null and is_instance_valid(held) and open_reason(held, p) == &"held":
		return held
	var R: Dictionary = sec("reach")
	var fwd: Vector3 = _flat_fwd(p)
	var best: Zombie = null
	var best_d: float = INF
	var cand: Array = _director_zombies(p)
	var ct: Zombie = chain_target(p) if chain_open(p) else null
	if ct != null and not cand.has(ct):
		cand.append(ct)
	for o: Variant in cand:
		var z: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if z == null or not is_instance_valid(z):
			continue
		var why: StringName = open_reason(z, p)
		if why == &"" or why == &"held":
			continue
		if z == ct:
			why = &"chain"   # the chain's body is in reach by the chain's radius and cone, whatever else opened it
		var to: Vector3 = z.global_position - p.global_position
		if absf(to.y) > float(R.get("max_dy_m", 1.4)):
			continue
		var flat: Vector3 = Vector3(to.x, 0.0, to.z)
		var d: float = flat.length()
		if d > reach_for(z, why) or d >= best_d:
			continue
		var cone: float = float(sec("chain").get("cone_deg", 100.0)) if why == &"chain" else float(R.get("cone_deg", 40.0))
		if d > EPS and fwd.dot(flat / d) < cos(deg_to_rad(cone)):
			continue
		if not _sees(p, z):
			continue
		best_d = d
		best = z
	return best


# ================================================================== picking the move

## The spots near a body (kinds), cached per tick per body: mapNN.json takedown_spots, the map's shove ledges, walls by
## a ray, live barricades and the live hazard traps.
static func spots_near(z: Zombie, reach_m: float) -> Dictionary:
	var out: Dictionary = {}
	if z == null or not is_instance_valid(z):
		return out
	var here: Vector3 = z.global_position
	for row: Variant in map_spots(GameState.map_id):
		var r: Dictionary = row as Dictionary
		var at: Vector3 = _v3(r.get("at", [0, 0, 0]))
		if absf(at.y - here.y) <= float(sec("reach").get("max_dy_m", 1.4)) + float(r.get("r", 0.8)) \
				and Vector2(at.x - here.x, at.z - here.z).length() <= reach_m + float(r.get("r", sec("spots").get("default_r_m", 0.8))):
			out[str(r.get("kind", ""))] = at
	var led: Dictionary = ledge_near(z, reach_m)
	if not led.is_empty():
		out["ledge"] = _ledge_point(led, here)
	if z.is_inside_tree():
		var w: Variant = wall_near(z, reach_m)
		if w != null:
			out["wall"] = w
		var S: Dictionary = sec("spots")
		if bool(S.get("barricades_are_windows", true)):
			for b: Node in z.get_tree().get_nodes_in_group(&"barricades"):
				var n3: Node3D = b as Node3D
				if n3 != null and Vector2(n3.global_position.x - here.x, n3.global_position.z - here.z).length() <= reach_m + float(S.get("default_r_m", 0.8)) \
						and absf(n3.global_position.y - here.y) <= float(sec("reach").get("max_dy_m", 1.4)) + 1.0:
					out["window"] = n3.global_position
					break
		var traps: Array = S.get("traps_are_hazards", []) as Array
		for tn: Node in z.get_tree().get_nodes_in_group(&"traps"):
			var t3: Node3D = tn as Node3D
			if t3 == null or not traps.has(_class_of(t3)):
				continue
			if Vector2(t3.global_position.x - here.x, t3.global_position.z - here.z).length() <= reach_m + float(S.get("default_r_m", 0.8)):
				out["hazard"] = t3.global_position
				break
	return out


static func _class_of(n: Node) -> String:
	var s: Script = n.get_script() as Script
	return str(s.get_global_name()) if s != null else n.get_class()


static func _v3(v: Variant) -> Vector3:
	var a: Array = v as Array if v is Array else []
	return Vector3(float(a[0]), float(a[1]), float(a[2])) if a.size() >= 3 else Vector3.ZERO


static var _spot_cache: Dictionary = {}


## The map's tagged takedown spots (mapNN.json takedown_spots).
static func map_spots(map_id: StringName) -> Array:
	var key: String = CloseQuarters.map_json_name(map_id)
	if key == "":
		return []
	if not _spot_cache.has(key):
		var path: String = "res://data/gravelight/%s.json" % key
		if not FileAccess.file_exists(path):
			path = "res://data/gravelight/%s.json" % String(map_id)   # T-362: a map named whole (test_gym.json)
		var rows: Array = []
		if FileAccess.file_exists(path):
			rows = GLData.load_json(path).get("takedown_spots", []) as Array
		_spot_cache[key] = rows
	return _spot_cache[key] as Array


## Tests: a map's spots in place of its file (and clear the cache with {}).
static func set_map_spots(map_id: StringName, rows: Variant) -> void:
	if rows == null:
		_spot_cache.clear()
	else:
		_spot_cache[CloseQuarters.map_json_name(map_id)] = rows


## The shove ledge within reach of the body (UPDATE 25's map rows), or {}.
static func ledge_near(z: Zombie, reach_m: float) -> Dictionary:
	var here: Vector3 = z.global_position
	for o: Variant in CloseQuarters.ledges_for(GameState.map_id):
		var row: Dictionary = o as Dictionary
		if absf(here.y - float(row.get("y", 0.0))) > float(CloseQuarters.ledge_cfg().get("y_band_m", 1.0)):
			continue
		var p: Vector3 = _ledge_point(row, here)
		if Vector2(p.x - here.x, p.z - here.z).length() <= reach_m:
			return row
	return {}


static func _ledge_point(row: Dictionary, here: Vector3) -> Vector3:
	var a: Vector2 = CloseQuarters._v2(row.get("a", [0, 0]))
	var b: Vector2 = CloseQuarters._v2(row.get("b", [0, 0]))
	var c: Vector2 = Geometry2D.get_closest_point_to_segment(Vector2(here.x, here.z), a, b)
	return Vector3(c.x, float(row.get("y", here.y)), c.y)


## A wall within reach of the body (pick.wall_rays flat rays at wall_ray_h_m on wall_mask, a near-vertical surface),
## or null: the hit point.
static func wall_near(z: Zombie, reach_m: float) -> Variant:
	var P: Dictionary = sec("pick")
	var space: PhysicsDirectSpaceState3D = z.get_world_3d().direct_space_state
	var from: Vector3 = z.global_position + Vector3.UP * float(P.get("wall_ray_h_m", 1.1))
	var n: int = maxi(1, int(P.get("wall_rays", 8)))
	var best: Variant = null
	var best_d: float = INF
	for i: int in n:
		var a: float = TAU * float(i) / float(n)
		var dir: Vector3 = Vector3(sin(a), 0.0, cos(a))
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + dir * reach_m, int(P.get("wall_mask", 1)), [z.get_rid()])
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			continue
		var nrm: Vector3 = hit["normal"] as Vector3
		if absf(nrm.y) > float(P.get("wall_normal_max_y", 0.35)):
			continue
		var d: float = from.distance_to(hit["position"] as Vector3)
		if d < best_d:
			best_d = d
			best = hit["position"]
	return best


## Where the mover stands by the body's facing: &"front", &"behind" or &"side".
static func side_of(z: Zombie, p: Player) -> StringName:
	var P: Dictionary = sec("pick")
	var a: float = _abs_angle(z, p.global_position)
	if a <= float(P.get("front_half_deg", 90.0)) and a < 180.0 - float(P.get("behind_half_deg", 55.0)):
		return &"front"
	if a >= 180.0 - float(P.get("behind_half_deg", 55.0)):
		return &"behind"
	return &"side"


## A low body: a crawler, knocked down or getting up.
static func is_low(z: Zombie) -> bool:
	return z.is_crawler or (sec("open").get("knockdown_states", ["KNOCKDOWN", "GETUP"]) as Array).has(_state_name(z))


## A tall body: its flag row says so, or one body in 1 / tall_chance (picked from its id, so it stays the same body).
static func is_tall(z: Zombie) -> bool:
	if bool(flag_row(z).get("tall", false)):
		return true
	var id: int = z.net_id if z.net_id >= 0 else int(z.get_instance_id() % 1000003)
	var chance: float = float(cfg().get("tall_chance", 0.25))
	return float(posmod(hash(id), 1000)) / 1000.0 < chance


static func held_gun(p: Player) -> WeaponInstance:
	return p.weapons.current() if p != null and p.weapons != null else null


static func gun_class(p: Player) -> String:
	var w: WeaponInstance = held_gun(p)
	return String(w.weapon_class()) if w != null else ""


## True when every need of `row` holds for `p` on `z` (`spots`: spots_near's answer).
static func needs_hold(row: Dictionary, p: Player, z: Zombie, spots: Dictionary) -> bool:
	var P: Dictionary = sec("pick")
	var side: StringName = side_of(z, p)
	var cls: String = gun_class(p)
	var w: WeaponInstance = held_gun(p)
	for n: Variant in (row.get("needs", []) as Array):
		var s: String = str(n)
		if s == "front":
			if side != &"front":
				return false
		elif s == "behind":
			if side != &"behind":
				return false
		elif s == "behind_or_side":
			if side == &"front":
				return false
		elif s == "low":
			if not is_low(z):
				return false
		elif s == "standing":
			if is_low(z):
				return false
		elif s == "tall":
			if not is_tall(z):
				return false
		elif s.begins_with("class:"):
			var grp: Array = (P.get("class_groups", {}) as Dictionary).get(s.substr(6), [s.substr(6)]) as Array
			if not grp.has(cls):
				return false
		elif s == "round":
			if w == null or w.mag < maxi(1, int(row.get("uses_rounds", 1))):
				return false
		elif s == "long_gun":
			if not (P.get("long_guns", []) as Array).has(cls):
				return false
		elif s == "bayonet":
			var up: Dictionary = CloseQuarters.sec("upgrade")
			if w == null or not bool(w.data.get("bayonet_lug", false)) or not bool((up.get("bayonet", {}) as Dictionary).get("enabled", false)):
				return false
		elif s.begins_with("spot:"):
			if not spots.has(s.substr(5)):
				return false
		elif s == "held":
			if not (z.state == Zombie.State.HELD and z.holder() == p):
				return false
		elif s == "wonder_weapon":
			if not ((P.get("wonder_classes", ["wonder"]) as Array).has(cls) or (w != null and w.data.has("finisher"))):
				return false
		elif s.begins_with("enemy:"):
			if CloseQuarters.flag_id(z) != s.substr(6):
				return false
		else:
			return false   # an unknown need never holds (a typo in the table must not open a move everywhere)
	return true


## Every legal move for `p` on `z` (by the flags: a special body only its special move, an immune one none).
static func legal_moves(p: Player, z: Zombie) -> Array[StringName]:
	var out: Array[StringName] = []
	if p == null or z == null or not legal(z):
		return out
	if CloseQuarters.is_boss(z):
		out.append(BOSS_MOVE)
		return out
	var flag: String = flag_of(z)
	var only: String = str(flag_row(z).get("special_move", "")) if flag == "special" else ""
	var spots: Dictionary = spots_near(z, float(sec("pick").get("world_reach_m", 1.6)))
	var held_now: bool = z.state == Zombie.State.HELD
	for id: Variant in moves().keys():
		var key: String = str(id)
		if key.begins_with("_"):
			continue
		var row: Dictionary = moves()[key] as Dictionary
		if only != "" and key != only:
			continue
		if only == "" and str(row.get("kind", "")) == "special":
			continue   # a special move only for its own body
		if held_now and not (row.get("needs", []) as Array).has("held"):
			continue   # a held body takes only the shield's own finish
		if needs_hold(row, p, z, spots):
			out.append(StringName(key))
	return out


## The style a held direction asks for (pick.dir_*): &"knife", &"throw", &"world" or &"" (none / inside the dead zone).
## `dir`: the move stick / keys (x right, y back, as Input.get_vector gives it).
static func dir_style(dir: Vector2) -> StringName:
	var P: Dictionary = sec("pick")
	var dz: float = float(P.get("dir_deadzone", 0.5))
	if dir.length() < dz:
		return &""
	if absf(dir.y) >= absf(dir.x):
		return StringName(str(P.get("dir_forward", "knife"))) if dir.y < 0.0 else StringName(str(P.get("dir_back", "throw")))
	return StringName(str(P.get("dir_side", "world")))


static func _style_ok(style: StringName, row: Dictionary) -> bool:
	match style:
		&"throw":
			return bool(row.get("throw", false))
		&"":
			return true
	return str(row.get("kind", "")) == String(style)


## The frozen read: the move `p` would play on `z` with the held direction `dir`. Not one of the last
## chain.no_repeat_last moves (unless nothing else is legal: then the least recent); a held direction picks the style
## (side with no world move in reach: a hands move); with no direction the heaviest legal move wins, world moves first
## when one is in reach. &"" = none.
static func pick_move(p: Player, z: Zombie, dir: Vector2 = Vector2.ZERO) -> StringName:
	var all: Array[StringName] = legal_moves(p, z)
	if all.is_empty():
		return &""
	if all.has(BOSS_MOVE):
		return BOSS_MOVE
	var st: State = state_of(p)
	var n_rec: int = int(sec("chain").get("no_repeat_last", 3))
	var recent: Array[StringName] = st.recent.slice(maxi(0, st.recent.size() - n_rec)) if n_rec > 0 else ([] as Array[StringName])
	var fresh: Array[StringName] = all.filter(func(m: StringName) -> bool: return not recent.has(m))
	if fresh.is_empty():
		# everything legal was played lately: the least recent of them
		for m: StringName in recent:
			if all.has(m):
				fresh = [m] as Array[StringName]
				break
	var style: StringName = dir_style(dir)
	var pool: Array[StringName] = fresh
	if style != &"":
		var styled: Array[StringName] = fresh.filter(func(m: StringName) -> bool: return _style_ok(style, move_row(m)))
		if styled.is_empty() and style == &"world":
			styled = fresh.filter(func(m: StringName) -> bool: return str(move_row(m).get("kind", "")) == "hands")
		if not styled.is_empty():
			pool = styled
	else:
		var world: Array[StringName] = fresh.filter(func(m: StringName) -> bool: return str(move_row(m).get("kind", "")) == "world")
		if not world.is_empty():
			pool = world
	var best: StringName = &""
	var best_w: float = -INF
	for m: StringName in pool:
		var wgt: float = float(move_row(m).get("weight", 1.0))
		if wgt > best_w:
			best_w = wgt
			best = m
	return best


## The move's index in the table (sent online as a float), and back.
static func move_index(id: StringName) -> int:
	if id == BOSS_MOVE:
		return -1
	return moves().keys().find(String(id))


static func move_at(i: int) -> StringName:
	if i < 0:
		return BOSS_MOVE
	var keys: Array = moves().keys()
	return StringName(str(keys[i])) if i < keys.size() else &""


## A move's length for this player: its seconds x the perk hook (PerkManager.stat takedown_time_mult, 1.0 = none).
static func move_seconds(p: Player, id: StringName) -> float:
	var row: Dictionary = move_row(id)
	var stat: String = str(sec("perk_hooks").get("time_mult_stat", "takedown_time_mult"))
	var mult: float = float(PerkManager.stat(p.player_id, stat, 1.0)) if p != null else 1.0
	return maxf(EPS, float(row.get("seconds", 0.8)) * clampf(mult, EPS, INF))


# ================================================================== starting

## The frozen call: the key, the held melee and the bots all go through this. Starts a takedown on target_for(p)
## (cancelling a running move in its last third: the next link). True when a move started (on a client: asked).
static func try_start(p: Player, dir: Vector2 = Vector2.ZERO) -> bool:
	if p == null or not is_instance_valid(p) or not p.is_alive() or p.carry != null or p.spectating:
		return false
	if not (enabled() or Net.is_client()):
		return false
	var st: State = state_of(p)
	_refresh(p, st)
	if st.active and not st.can_cancel:
		return false
	if st.cooldown_left > 0.0:
		return false
	var z: Zombie = target_for(p)
	if z == null:
		return false
	var mv: StringName = pick_move(p, z, dir)
	if mv == &"":
		return false
	if CloseQuarters.is_boss(z) and not boss_ready(z):
		return false
	if st.active:
		_end(p, st, true)   # the last third: straight into the next link
		_refresh(p, st)
	if z.puppet:
		if Net.session == null:
			return false
		Net.session.send_zombie_effect(z, ZFX_START, float(move_index(mv)), 0.0)
		st.pending = true
		z.begin_takedown(p, mv)   # (a puppet: the look of the claim; the host's answer decides)
	elif not z.begin_takedown(p, mv):
		return false
	_begin(p, st, z, mv)
	return true


## A boss's own cooldown since its last boss takedown (boss.cooldown_s, wall clock).
static func boss_ready(z: Zombie) -> bool:
	return now_s() - z.takedown_boss_at >= float(sec("boss").get("cooldown_s", 20.0)) - EPS


## The move begins on the mover's machine (and on the host for a remote mover's record).
static func _begin(p: Player, st: State, z: Zombie, mv: StringName) -> void:
	_refresh(p, st)
	var linking: bool = st.window_left > 0.0 and st.chain > 0
	if not linking and st.chain > 0:
		_end_chain(p, st)
	st.window_until = -1000.0
	st.window_open_after = false
	st.active = true
	st.move_id = mv
	st.move = move_row(mv).duplicate()
	var w: WeaponInstance = held_gun(p)
	if w != null and w.data.has("finisher"):
		st.move["finisher"] = w.data["finisher"]   # a wonder weapon's own finisher (flavour_wonder plays it)
	if mv == BOSS_MOVE:
		st.move["name"] = str(boss_row(z).get("move", st.move.get("name", "")))
	st.seconds = move_seconds(p, mv)
	st.t = 0.0
	st.k = 0.0
	st.target = z
	st.impacted = false
	st.can_cancel = false
	st.rear_hit = false
	st.hitstop_left = 0.0
	st.last_name = str(st.move.get("name", String(mv)))
	st.recent.append(mv)
	var keep: int = maxi(1, int(sec("chain").get("no_repeat_last", 3)))
	while st.recent.size() > keep:
		st.recent.pop_front()
	if CloseQuarters.holding(p) and z.state != Zombie.State.HELD and p.has_meta(CloseQuarters.META):
		CloseQuarters.end_hold_local(p)
	_protect(p, true)
	if p.is_local or p.is_bot:
		_snap(p, z)
	if p.is_local and not p.is_bot:
		p.set_move_mult(&"takedown", float(sec("protect").get("move_mult", 0.3)))
		_stand_in_begin(p, st)
		TakedownCamera.begin(p, st)
	TakedownAnim.begin(p, z, mv, st.move)
	GLBus.takedown_started.emit(p.player_id, z, mv)


## The carry and the view pull (the knife lunge's exact-distance carry, CloseQuarters.lunge_plan; the magnet on the
## CloseQuarters State, stepped by close_quarters_tick with the knife's smoothstep).
static func _snap(p: Player, z: Zombie) -> void:
	var d: float = Vector2(z.global_position.x - p.global_position.x, z.global_position.z - p.global_position.z).length()
	var snap: float = snap_for(z)
	if d > snap + EPS and p.has_method(&"lunge_toward"):
		p.lunge_toward(z.global_position, d - snap)
	if p.is_local and not p.is_bot and p.camera != null and p.camera.is_inside_tree():
		var R: Dictionary = sec("reach")
		var cst: CloseQuarters.State = CloseQuarters.state_of(p)
		var chained: bool = state_of(p).chain > 0
		var turn: Vector2 = magnet_turn(p.camera.global_basis, p.camera.global_position,
			z.global_position + Vector3.UP * float(R.get("aim_h_m", 1.0)),
			float(sec("chain").get("magnet_turn_deg", 90.0)) if chained else float(R.get("magnet_turn_deg", 30.0)), float(R.get("magnet_pitch_deg", 12.0)))
		cst.magnet_yaw = turn.x
		cst.magnet_pitch = turn.y
		cst.magnet_s = maxf(EPS, float(R.get("magnet_s", 0.12)))
		cst.magnet_t = 0.0


## The view pull's whole turn (pure): the yaw and pitch from the eye's forward to `target`, capped (degrees).
static func magnet_turn(eye_basis: Basis, eye: Vector3, target: Vector3, max_yaw_deg: float, max_pitch_deg: float) -> Vector2:
	var to: Vector3 = target - eye
	if to.length_squared() < EPS:
		return Vector2.ZERO
	var local: Vector3 = eye_basis.inverse() * to.normalized()
	var yaw: float = atan2(-local.x, -local.z)
	var pitch: float = atan2(local.y, Vector2(local.x, local.z).length())
	var my: float = deg_to_rad(max_yaw_deg)
	var mp: float = deg_to_rad(max_pitch_deg)
	return Vector2(clampf(yaw, -my, my), clampf(pitch, -mp, mp))


# ================================================================== the clock

## The frozen call, once a tick from Player.close_quarters_tick (the local human): the key, the held-melee fallback,
## the move's clock, the cancels, the chain window and the cooldown. Edits `intent` (the move holds the gun; a cancel
## lets its press through).
static func tick(p: Player, delta: float, intent: Dictionary) -> void:
	if p == null:
		return
	var st: State = state_of(p)
	if not st.self_ticked:
		st.self_ticked = true
		st.clock = now_s()
	st.clock += delta
	_refresh(p, st)
	if st.active:
		_tick_move(p, st, delta, intent)
	elif st.chain > 0 and st.window_left <= 0.0:
		_end_chain(p, st)
	_refresh(p, st)
	_tick_keys(p, st, delta, intent)
	TakedownCamera.tick(p, st, delta)


## The moves's own clock for one tick (the mover's machine, or the body's tick for a remote / bot mover's record).
static func _tick_move(p: Player, st: State, delta: float, intent: Dictionary) -> void:
	var z: Zombie = st.target
	if z == null or not is_instance_valid(z) or (not st.impacted and not z.is_active()):
		_end(p, st, true)   # someone else killed it first, or it left: no kill, no link
		return
	if not st.impacted and z.taken_by != p and not z.puppet:
		_end(p, st, true)   # (the host gave the body to nobody: let it go)
		return
	var d: float = delta
	if st.hitstop_left > 0.0:
		var use: float = minf(d, st.hitstop_left)
		st.hitstop_left -= use
		d -= use
	st.t = minf(st.t + d, st.seconds)
	st.k = clampf(st.t / maxf(EPS, st.seconds), 0.0, 1.0)
	TakedownAnim.step(p, z, st.move_id, st.k, delta)
	var T: Dictionary = sec("timing")
	if not st.impacted and st.k >= float(T.get("impact_frac", 0.55)) - EPS:
		_impact(p, st)
		if not st.self_ticked and (z == null or not is_instance_valid(z) or not z.is_active() or z.taken_by != p):
			_end(p, st, false)   # the body was this record's clock (a remote mover on the host): it ends at the kill
			return
	if st.k >= float(T.get("cancel_frac", 0.667)) - EPS:
		st.can_cancel = true
	if not intent.is_empty():
		var sliding: bool = bool(p.get(&"sliding")) or bool(p.get(&"diving"))
		if sliding:
			_end(p, st, true)   # a slide or a dive always takes the body out of the move
			return
		if st.can_cancel and _cancel_press(intent):
			_end(p, st, true)
			return
		_hold_intent(intent)
	if st.active and st.k >= 1.0 - EPS:
		_end(p, st, false)


## A press that cancels a move in its cancel window: a shove, a shot, a reload, a takedown (the key or the melee key).
static func _cancel_press(intent: Dictionary) -> bool:
	for k: String in ["shove", "fire_pressed", "reload", "takedown", "melee"]:
		if bool(intent.get(k, false)):
			return true
	return false


## The gun is busy with the move: no shot, aim, knife, grenade, reload, swap or shove (a press is dropped).
static func _hold_intent(intent: Dictionary) -> void:
	for k: String in ["fire_pressed", "fire_held", "ads", "melee", "reload", "tactical", "alt_fire", "swap", "lethal_held", "shove", "takedown"]:
		if intent.has(k):
			intent[k] = false
	intent["slot"] = -1
	intent["action_block"] = true


## The keys: the takedown key (takedown) and the held-melee fallback (reach.hold_melee_s on an open body; let go sooner
## and the knife swings as before). With no open body the melee press passes untouched (the knife's timing is the same).
static func _tick_keys(p: Player, st: State, delta: float, intent: Dictionary) -> void:
	if intent.is_empty():
		return
	var key: bool = bool(intent.get("takedown", InputMap.has_action(&"takedown") and Input.is_action_just_pressed(&"takedown")))
	var dir: Vector2 = intent.get("move_dir", _move_input()) as Vector2
	if st.melee_swing_next:
		st.melee_swing_next = false
		intent["melee"] = true   # the early release: the knife swings now
	if key and (not bool(intent.get("action_block", false)) or (st.active and st.can_cancel)):
		if try_start(p, dir):
			intent["takedown"] = false
			_hold_intent(intent)
			return
	var held: bool = bool(intent.get("melee_held", InputMap.has_action(&"melee") and Input.is_action_pressed(&"melee")))
	if st.melee_hold_t >= 0.0:
		if not held:
			st.melee_hold_t = -1.0
			intent["melee"] = true   # let go before the hold: the knife swings as it would have
			return
		st.melee_hold_t += delta
		intent["melee"] = false
		if st.melee_hold_t >= float(sec("reach").get("hold_melee_s", 0.22)) - EPS:
			st.melee_hold_t = -1.0
			if try_start(p, dir):
				_hold_intent(intent)
		return
	if bool(intent.get("melee", false)) and not st.active and not bool(intent.get("action_block", false)) \
			and (enabled() or Net.is_client()) and st.cooldown_left <= 0.0 and target_for(p) != null:
		st.melee_hold_t = 0.0   # an open body in reach: the knife waits to see whether the key is held
		intent["melee"] = false


static func _move_input() -> Vector2:
	if not InputMap.has_action(&"move_left"):
		return Vector2.ZERO
	return Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back")


## The derived numbers (window and cooldown left) from the state's clock.
static func _refresh(_p: Object, st: State) -> void:
	var now: float = _now(st)
	st.window_left = maxf(0.0, st.window_until - now)
	st.cooldown_left = maxf(0.0, st.cooldown_until - now)
	if st.protect_until > -999.0 and not st.active and now >= st.protect_until:
		st.protect_until = -1000.0
		if _p is Player:
			_protect(_p as Player, false)
	if not st.self_ticked and not st.active and st.chain > 0 and st.window_left <= 0.0 and st.window_until > -999.0:
		_end_chain_quiet(st, now)


## The body's tick drives the record of a mover nobody ticks (a remote player on the host, a bot): the move's clock.
## On a puppet it drives the look of another player's move on this machine. Called from Zombie's TAKEDOWN state.
static func body_tick(z: Zombie, delta: float) -> void:
	var p: Player = z.taken_by
	if p == null or not is_instance_valid(p):
		return
	var st: State = state_of(p)
	if z.puppet:
		if not (p.is_local and not p.is_bot):
			_tick_remote_look(z, p, delta)
		return
	if st.self_ticked or not st.active or st.target != z:
		return
	_tick_move(p, st, delta, {})


## Another player's move seen on this machine (a client watching a client or the host): the look's clock on the body.
static func _tick_remote_look(z: Zombie, p: Player, delta: float) -> void:
	var row: Dictionary = move_row(z.taken_move)
	var secs: float = maxf(EPS, float(row.get("seconds", 0.8)))
	var t0: float = z.taken_t
	z.taken_t = minf(z.taken_t + delta, secs)
	TakedownAnim.step(p, z, z.taken_move, z.taken_t / secs, delta)
	var imp: float = float(sec("timing").get("impact_frac", 0.55)) * secs
	if t0 < imp and z.taken_t >= imp:
		TakedownAnim.impact(p, z, z.taken_move)
		GLBus.takedown_impact.emit(p.player_id, z, z.taken_move)


# ================================================================== the impact

## The kill lands (the authority: the kill, its pay, the throw, the rewards; every machine: the look and the events).
static func _impact(p: Player, st: State) -> void:
	st.impacted = true
	st.hitstop_left = float(sec("timing").get("hit_stop_s", 0.06))
	st.window_open_after = true
	var z: Zombie = st.target
	st.last_link = chain_target(p) == null
	if p.is_local and not p.is_bot:
		_stand_in_impact(p, st)
	TakedownAnim.impact(p, z, st.move_id)
	GLBus.takedown_impact.emit(p.player_id, z, st.move_id)
	st.chain += 1
	st.takedowns += 1
	st.last_kill_clock = _now(st)
	if z != null and is_instance_valid(z) and not z.puppet:
		_kill(p, st, z)
		_pay(p, st)
	GLBus.takedown_chain.emit(p.player_id, st.chain)


## The authority's kill: a boss loses boss.health_frac of its full health; any other body dies as a melee kill (the
## kill's pay is today's melee pay), a throw move's body leaves as a ragdoll and knocks down the ones in its line.
static func _kill(p: Player, st: State, z: Zombie) -> void:
	if CloseQuarters.is_boss(z):
		z.takedown_boss_at = now_s()
		var dmg: float = z.max_hp * float(sec("boss").get("health_frac", 0.12))
		if z is HomageBoss:
			# exactly that chunk: the boss's own terms (its state window, Death's Door) are taken back out
			var hb: HomageBoss = z as HomageBoss
			var unit: float = HomageBoss.boss_damage(1.0, &"torso", &"takedown", hb.limb_mult(&"torso"), hb.damage_taken_mult(), GameState.has_flag(&"deaths_door"))
			dmg /= maxf(EPS, unit)
		z.take_damage(dmg, &"torso", &"takedown", p.player_id, &"takedown")
		z.end_takedown(false)
		return
	var throw_v: Vector3 = Vector3.ZERO
	var ledge: Dictionary = {}
	if bool(st.move.get("throw", false)) or st.move.has("fling_mps"):
		var dir: Vector3 = throw_dir(p, z, st.move_id)
		var spd: float = float(st.move.get("fling_mps", sec("throw").get("speed_mps", 6.0)))
		throw_v = dir * spd
		if st.move_id == &"world_ledge":
			ledge = ledge_near(z, float(sec("pick").get("world_reach_m", 1.6)))
	z.takedown_kill(p, st.move_id, throw_v, ledge)
	if throw_v != Vector3.ZERO and bool(st.move.get("throw", false)):
		throw_knock(z, throw_v)


## Which way a thrown body goes: toward its world spot (ledge, window, hazard), else along the mover's facing.
static func throw_dir(p: Player, z: Zombie, mv: StringName) -> Vector3:
	var row: Dictionary = move_row(mv)
	var needs: Array = row.get("needs", []) as Array
	for n: Variant in needs:
		var s: String = str(n)
		if s.begins_with("spot:"):
			var spots: Dictionary = spots_near(z, float(sec("pick").get("world_reach_m", 1.6)))
			if spots.has(s.substr(5)):
				var to: Vector3 = (spots[s.substr(5)] as Vector3) - z.global_position
				to.y = 0.0
				if to.length_squared() > EPS:
					return to.normalized()
	return _flat_fwd(p)


## The body shield throw's rule for a thrown body: up to throw.knock_max others within knock_radius_m of its line over
## reach_m are knocked down.
static func throw_knock(z: Zombie, v: Vector3) -> int:
	var T: Dictionary = sec("throw")
	var dir: Vector3 = Vector3(v.x, 0.0, v.z)
	if dir.length_squared() < EPS or not z.is_inside_tree():
		return 0
	dir = dir.normalized()
	var a: Vector3 = z.global_position
	var b: Vector3 = a + dir * float(T.get("reach_m", 3.0))
	var r: float = float(T.get("knock_radius_m", 1.3))
	var n: int = 0
	for o: Variant in _director_zombies(z):
		var other: Zombie = o as Zombie
		if other == null or other == z or not other.is_active():
			continue
		var c: Vector3 = Geometry3D.get_closest_point_to_segment(other.global_position, a, b)
		if Vector2(c.x - other.global_position.x, c.z - other.global_position.z).length() <= r and other.knock_down(a):
			n += 1
			if n >= int(T.get("knock_max", 4)):
				break
	return n


## The chain's pay on the authority: the link bonus from the second link, the rewards at x3 / x5 / x8 (the shockwave
## again every 8 past 8).
static func _pay(p: Player, st: State) -> void:
	var R: Dictionary = sec("rewards")
	var pid: int = p.player_id
	if st.chain >= 2:
		var bonus: int = mini(int(R.get("link_bonus", 20)) * (st.chain - 1), int(R.get("link_bonus_max", 100)))
		if bonus > 0 and pid > 0:
			Economy.award(pid, bonus)
	var at: Dictionary = R.get("at", {}) as Dictionary
	var key: String = str(st.chain)
	var cyc: int = 0
	for k: Variant in at.keys():
		cyc = maxi(cyc, int(str(k)))
	if not at.has(key) and cyc > 0 and st.chain > cyc and st.chain % cyc == 0:
		key = str(cyc)   # past the longest, its reward repeats every that many links
	if not at.has(key) or (st.rewards_given.has(st.chain)):
		return
	st.rewards_given[st.chain] = true
	var rw: Dictionary = at[key] as Dictionary
	if rw.has("heal"):
		reward(p, &"heal", float(rw["heal"]))
	if bool(rw.get("instant_reload", false)):
		reward(p, &"instant_reload", 0.0)
	if rw.has("shockwave"):
		var sw: Dictionary = rw["shockwave"] as Dictionary
		shockwave(p, float(sw.get("radius_m", 6.0)), float(sw.get("stagger_s", 1.6)))
		reward(p, &"shockwave", 0.0)


## A reward on the mover: a local or bot mover's own machine applies it now; a remote mover's goes to them (a player op).
static func reward(p: Player, kind: StringName, value: float) -> void:
	if p.is_local or p.is_bot or not Net.is_host() or Net.session == null:
		apply_reward(p, kind, value)
	else:
		Net.session.send_player_op(p.player_id, OP, [String(kind), value])


## The owner's machine: the heal, the instant reload of the held gun, the shockwave's note; the event.
static func apply_reward(p: Player, kind: StringName, value: float) -> void:
	match kind:
		&"heal":
			p.hp = minf(p.max_hp, p.hp + value)
		&"instant_reload":
			instant_reload(p)
	GLBus.takedown_reward.emit(p.player_id, kind)


## A remote mover hears its reward from the host (NetMatch._apply_op &"takedown").
static func on_owner_op(p: Player, args: Array) -> void:
	if p == null or args.size() < 2:
		return
	apply_reward(p, StringName(str(args[0])), float(args[1]))


## The held gun's magazine filled from its reserve at once (a reload's end, without its time).
static func instant_reload(p: Player) -> void:
	var w: WeaponInstance = held_gun(p)
	if w == null:
		return
	var take: int = mini(w.mag_size() - w.mag, w.reserve)
	if take > 0:
		w.mag += take
		w.reserve -= take
	if p.weapons.has_method(&"_cancel_reload"):
		p.weapons.call(&"_cancel_reload")


## Staggers every body within `radius` of the mover for `stagger_s` (no damage; a boss through its own force_stagger).
static func shockwave(p: Player, radius: float, stagger_s: float) -> int:
	var n: int = 0
	for o: Variant in _director_zombies(p):
		var z: Zombie = o as Zombie
		if z == null or not z.is_active() or z.global_position.distance_to(p.global_position) > radius:
			continue
		if z.takedown_stagger(stagger_s):
			n += 1
	return n


# ================================================================== the end

## The move ends (or is cancelled): a body not yet killed is let go staggered; the window opens if a kill landed;
## the look and the arms are given back.
static func _end(p: Player, st: State, cancelled: bool) -> void:
	if not st.active:
		return
	var z: Zombie = st.target
	st.active = false
	if not st.impacted and z != null and is_instance_valid(z):
		if z.puppet:
			if Net.session != null and not Net.applying and p.is_local:
				Net.session.send_zombie_effect(z, ZFX_CANCEL, 0.0, 0.0)
			z.puppet_takedown_clear()
		elif z.taken_by == p:
			z.end_takedown(false)
	elif z != null and is_instance_valid(z) and z.taken_by == p and not z.puppet and z.is_active():
		z.end_takedown(false)
	# T-362: a record the body drove (a remote mover on the host) ends at its kill; the mover's own move runs on to
	# its end, and so does its protection here (front hits x protect.front_damage_mult, no grabs)
	var tail: float = 0.0 if st.self_ticked or cancelled or not st.impacted else maxf(0.0, st.seconds - st.t)
	st.protect_until = _now(st) + tail if tail > 0.0 else -1000.0
	if tail <= 0.0:
		_protect(p, false)
	if p.is_local and not p.is_bot:
		p.set_move_mult(&"takedown", 1.0)
		_stand_in_end(p, st)
		TakedownCamera.finish(p, st)
	TakedownAnim.finish(p, z, st.move_id, cancelled)
	GLBus.takedown_ended.emit(p.player_id, st.move_id, cancelled)
	var now: float = _now(st)
	if st.window_open_after:
		# a record the body drove ends at its kill: the rest of the move is added, so its window closes with the mover's
		var rest: float = 0.0 if st.self_ticked or cancelled else maxf(0.0, st.seconds - st.t)
		st.window_until = now + rest + float(sec("chain").get("window_s", 1.2)) + (0.0 if st.self_ticked else float(sec("chain").get("host_window_slack_s", 0.3)))
	elif st.chain > 0:
		_end_chain(p, st)   # cancelled before its kill: the chain ends here
	st.window_open_after = false
	st.pending = false
	st.target = null
	_refresh(p, st)


## The chain ends: its cooldown (chain.cooldown_s + cooldown_per_link_s per link, at most cooldown_max_s), the event.
static func _end_chain(p: Player, st: State) -> void:
	var n: int = st.chain
	if n <= 0:
		return
	_end_chain_quiet(st, _now(st))
	GLBus.takedown_chain_ended.emit(p.player_id, n)


static func _end_chain_quiet(st: State, now: float) -> void:
	st.cooldown_until = now + cooldown_for(st.chain)
	st.chain = 0
	st.rewards_given.clear()
	st.window_until = -1000.0


## Pure: the cooldown after a chain of `links`.
static func cooldown_for(links: int) -> float:
	var C: Dictionary = sec("chain")
	return minf(float(C.get("cooldown_s", 2.5)) + float(C.get("cooldown_per_link_s", 0.5)) * float(maxi(0, links)), float(C.get("cooldown_max_s", 6.0)))


# ================================================================== protection

static var _icpt: Callable = Callable()
static var _reentry: bool = false


static func interceptor() -> Callable:
	if not _icpt.is_valid():
		_icpt = Callable(Takedowns, &"intercept")
	return _icpt


static func _protect(p: Player, on: bool) -> void:
	var c: Callable = interceptor()
	if on and not p.hit_interceptors.has(c):
		p.hit_interceptors.append(c)
	elif not on:
		p.hit_interceptors.erase(c)


## The frozen read: the multiplier on a hit from `source` while `p`'s move runs: protect.front_damage_mult inside the
## front arc, 1.0 from behind (and with no move, or a hit with no place).
static func damage_mult(p: Player, source: Node) -> float:
	var st: State = state_of(p)
	if not protected(st):
		return 1.0
	var s3: Node3D = (source if is_instance_valid(source) else null) as Node3D
	if s3 == null or not is_instance_valid(s3) or s3 == p:
		return 1.0
	var Pr: Dictionary = sec("protect")
	if BodyShield.in_front(p.global_position, -p.global_basis.z, s3.global_position, float(Pr.get("front_arc_deg", 140.0))):
		return float(Pr.get("front_damage_mult", 0.2))
	return 1.0


## Player.hit_interceptors: a hit from the front arc is taken again at damage_mult (the reentry passes it); one from
## behind lands in full and opens the cancel (protect.rear_hit_opens_cancel). Where the hits are decided (offline, the
## host: a remote mover's mirror there).
static func intercept(p: Player, amount: float, source: Node) -> bool:
	if _reentry or source == null:
		return false
	var st: State = state_of(p)
	if not protected(st):
		return false
	var m: float = damage_mult(p, source)
	if m >= 1.0 - EPS:
		if bool(sec("protect").get("rear_hit_opens_cancel", true)) and source is Node3D and source != p:
			st.rear_hit = true
			st.can_cancel = true
		return false
	_reentry = true
	p.take_hit(amount * m, source)
	_reentry = false
	return true


## The frozen read: grabs (the Cousins, the Kielholer, PAUL, the Testpilot, the sprinter's grab) ask this first.
static func blocks_grab(p: Object) -> bool:
	if p == null or not is_instance_valid(p) or not p.has_meta(META):
		return false
	return protected(state_of(p)) and bool(sec("protect").get("no_grab", true))


## T-362: the move protects its mover: while it runs, and for a record the body drove (a remote mover on the host)
## until the mover's own move ends (protect_until, the wall clock).
static func protected(st: State) -> bool:
	return st != null and (st.active or (st.protect_until > -999.0 and _now(st) < st.protect_until))


## Tests, the last player-facing read: the last impact found nobody else in the chain radius (T-362's slow beat).
static func last_link(p: Player) -> bool:
	return state_of(p).last_link


# ================================================================== the stand-in look (until T-362)
# T-362: a move TakedownAnim plays (takedown_fx.json has its row) skips the stand-in's look; the rounds a gun move
# spends stay here (they are the rules').

static func _stand_in_begin(p: Player, st: State) -> void:
	var S: Dictionary = sec("stand_in")
	if TakedownAnim.plays(st.move_id):
		return
	if p.weapons == null or not (S.get("knife_kinds", []) as Array).has(str(st.move.get("kind", ""))):
		return
	var md: Dictionary = (GLData.table("weapons")["melee"] as Dictionary).get(String(p.weapons.melee_id), {}) as Dictionary
	var swing: float = float(md.get("swing", 0.55))
	# the knife arm's swing pose (no strike), timed to end at the cancel point so a shot or a shove there is not held
	p.weapons.set(&"_melee_t", minf(swing, st.seconds * float(sec("timing").get("cancel_frac", 0.667))))
	p.weapons.set(&"_melee_hit_pending", false)


static func _stand_in_impact(p: Player, st: State) -> void:
	if str(st.move.get("kind", "")) != "gun" or p.weapons == null:
		return
	var w: WeaponInstance = held_gun(p)
	if w != null and st.move.has("uses_rounds"):
		w.mag = maxi(0, w.mag - int(st.move["uses_rounds"]))
	if TakedownAnim.plays(st.move_id):
		return
	if w != null and p.weapons.has_method(&"_fire_key"):
		AudioDirector.play_2d(str(p.weapons.call(&"_fire_key", w)), float(sec("stand_in").get("gun_db", -2.0)))
	if p.weapons.has_method(&"_on_shot_fx"):
		p.weapons.call(&"_on_shot_fx", float(sec("stand_in").get("gun_flash_s", 0.05)))


static func _stand_in_end(p: Player, st: State) -> void:
	if TakedownAnim.plays(st.move_id):
		return
	if p.weapons != null and float(p.weapons.get(&"_melee_t")) > 0.0 and not bool(p.weapons.get(&"_melee_hit_pending")):
		p.weapons.set(&"_melee_t", 0.0)


# ================================================================== online

## The host: a client's takedown or cancel (`_rpc_zfx`), checked here, never trusted: the switch, the mover free, the
## cooldown (a share, for lag), the body legal and open to them (the chain within its radius + slack), in reach (+
## slack), the claim. Refused: the client hears takedown_refused and lets go of its own move.
static func host_request(p: Player, z: Zombie, effect: StringName, a: float) -> void:
	if p == null or z == null:
		return
	var st: State = state_of(p)
	_refresh(p, st)
	if effect == ZFX_CANCEL:
		if st.active and st.target == z and not st.impacted:
			_end(p, st, true)
		return
	var mv: StringName = move_at(int(floor(a + INDEX_ROUND)))
	var ok: bool = enabled() and mv != &"" and p.is_alive() and not p.spectating and not p.away
	if ok and st.active:
		# the host's record of this mover runs a little behind the client's own move (the request's trip): a next link
		# asked within chain.host_window_slack_s of the record's impact lands that impact now
		var slack_s: float = float(sec("chain").get("host_window_slack_s", 0.3))
		if not st.impacted and st.seconds * float(sec("timing").get("impact_frac", 0.55)) - st.t <= slack_s:
			_impact(p, st)
		if st.can_cancel or st.impacted:
			_end(p, st, true)
			_refresh(p, st)
		else:
			ok = false
	if ok:
		var R: Dictionary = sec("reach")
		var slack: float = float(R.get("host_range_slack_m", 1.5))
		var why: StringName = open_reason(z, p)
		var chain_ok: bool = st.window_left > 0.0 and legal(z) and (z.taken_by == null or z.taken_by == p)
		var to: Vector3 = z.global_position - p.global_position
		var flat: float = Vector2(to.x, to.z).length()
		var rng: float = reach_for(z, &"chain" if (why == &"" and chain_ok) else why) + slack
		ok = (why != &"" or chain_ok) and flat <= rng and absf(to.y) <= float(R.get("max_dy_m", 1.4)) + slack
		ok = ok and st.cooldown_left <= float(sec("chain").get("cooldown_s", 2.5)) * float(R.get("host_cooldown_share", 0.2))
		ok = ok and (not CloseQuarters.is_boss(z) or (mv == BOSS_MOVE and boss_ready(z)))
		ok = ok and (CloseQuarters.is_boss(z) or mv != BOSS_MOVE)
		if ok and flag_of(z) == "special" and not CloseQuarters.is_boss(z):
			ok = String(mv) == str(flag_row(z).get("special_move", ""))
	if not ok or not z.begin_takedown(p, mv):
		if Net.replicating():
			Net.session.zombie_event(z, &"fx", [FX_REFUSED, p.player_id])
		return
	_begin(p, st, z, mv)


## Any machine: the host said `pid` takes `z` down with `mv` (zev fx takedown). The asking client's own move is
## confirmed; another player's move starts its look here.
static func on_net_begin(z: Zombie, pid: int, mv: StringName) -> void:
	if Net.session == null:
		return
	var p: Player = Net.session.players.get(pid) as Player
	if p == null:
		return
	if p.is_local and not p.is_bot:
		state_of(p).pending = false
		return
	z.taken_t = 0.0
	TakedownAnim.begin(p, z, mv, move_row(mv))
	GLBus.takedown_started.emit(pid, z, mv)


## A client: the host refused `pid`'s takedown of `z`: the local move lets go (if it was ours).
static func on_net_refused(z: Zombie, pid: int) -> void:
	if Net.session == null or pid != Net.local_player_id():
		return
	var p: Player = Net.session.local_player
	if p == null:
		return
	var st: State = state_of(p)
	if st.active and st.target == z:
		Net.applying = true
		_end(p, st, true)
		Net.applying = false
		st.recent.erase(st.move_id)
		st.melee_swing_next = true   # T-362: the refused press falls through to the knife (it swings next tick)
		st.cooldown_until = -1000.0   # (no cooldown for a move the host never let start)


## Any machine: another player's move on `z` ended (its look is given back).
static func on_net_end(z: Zombie, p: Player, killed: bool) -> void:
	if p == null or not is_instance_valid(p) or (p.is_local and not p.is_bot):
		return
	TakedownAnim.finish(p, z, z.taken_move, not killed)
	GLBus.takedown_ended.emit(p.player_id, z.taken_move, not killed)


## The host, after a spawn event (a late joiner): a body in someone's takedown says so.
## T-362: `peer` > 0 sends it to that peer only (NetMatch.resync_peer, a late joiner mid-match).
static func resync(z: Zombie, peer: int = 0) -> void:
	if z == null or z.state != Zombie.State.TAKEDOWN or z.taken_by == null or not is_instance_valid(z.taken_by):
		return
	if peer > 0 and Net.is_host() and z.net_id >= 0:
		Net._rpc_zev.rpc_id(peer, z.net_id, &"fx", [FX_BEGIN, z.taken_by.player_id, String(z.taken_move)])
	elif Net.replicating():
		Net.session.zombie_event(z, &"fx", [FX_BEGIN, z.taken_by.player_id, String(z.taken_move)])


## Tests and tools: every player's state forgotten.
static func reset(p: Object) -> void:
	if p != null and p.has_meta(META):
		var st: State = state_of(p)
		if st.active and p is Player:
			_end(p as Player, st, true)
		p.remove_meta(META)
