class_name ZombieDirector
extends Node3D
## Owns the zombie pool and turns the RoundManager queue into spawns at active spawn points.
##
## Spawn rules: a spawn point is usable when its zone is open. If the map defines zone adjacency
## (Map 1), only spawns in a zone a player is in, or one adjacent to it, are used ("active zones").
## Navigation: maps can bake one NavigationRegion3D per zone, each on its own navigation layer.
## `nav_mask` = always-on layers (outside areas) + layers of open zones, so paths never cross closed doors.
##
## M4 specials: Glasshides roll from ground spawns (Map 1, r15+); Bellringer rounds spawn packs from fog
## portals (reachable points near players); the Foreman and Screamer are created here (not pooled) and
## live in `_extras` until they die. The director also runs the special-round atmosphere (fog, bell, flicker).
##
## Co-op (M7): on a client the director is in `puppet_mode`: the pool holds puppets the host drives (NetMatch),
## nothing spawns here, and only the special-round atmosphere runs locally. Pool index = zombie net id.

var nav_mask: int = 0x7FFFFFFF
## Co-op client: zombies are puppets (set by the map before add_child).
var puppet_mode: bool = false
var zone_bits: Dictionary = {}     # zone_id -> layer bit index (1-based, like the editor)
var always_bits: int = 0           # layers that are always walkable (outside, closets)
var plain_bits: Array = []         # T-565: zone layer bits with no climb partner (the joined map's harbour zones)
var adjacency: Dictionary = {}     # zone_id -> Array[StringName]

var _front := preload("res://gravelight/world/front_pressure.gd").new()
var _pool: Array[Zombie] = []
var _free: Array[Zombie] = []
var _spawn_t: float = 0.0
var _last_t: float = 0.0
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _boost: Dictionary = {}        # zone_id -> spawn-rate multiplier (pylon holdouts)
var _temp_spawns: Dictionary = {}  # key -> Array[ZombieSpawn]
var _kennel: Array[Zombie] = []    # T-602: dead dogs waiting to be sent in again
var _extras: Array[Zombie] = []    # bosses and screamers (not pooled)
var _pack_t: float = 0.0
var _last_bell_pos: Vector3 = Vector3.INF
## A map's own special round (UPDATE 07: Map 4's Fliegeralarm): when set, it runs the special round's spawning
## instead of the Bellringer packs (`tick_special(delta)`), and leaves `_last_bell_pos` where the Resupply drops.
var special_handler: Node = null
var _boss_pending: float = -1.0    # seconds until a scheduled Foreman bursts out
var _screamer_at: float = -1.0     # fraction of the round spawned at which a Screamer appears
var _special_fx: bool = false
var terror: ZombieTerror = null
var _env: Environment = null
var _fog := preload("res://gravelight/world/look/combat_fog.gd").new()
var _lights: Array = []            # [OmniLight3D, base energy, uses_base_energy_prop]
var _flicker_t: float = 0.0
## The homage-boss encounter on its map (HB1: the Cousins Round on Map 0); null elsewhere and on co-op clients.
var cousins: CousinsRound = null
## UPDATE 10 C5 (T-159, T-160): the single homage boss on this map (PAUL on map01, THE SLENDER on map02); null
## elsewhere and on co-op clients.
var homage: HomageEncounter = null
## T-142: relief-squad soldiers alive right now (ReliefSquad keeps it): each holds one actor slot.
var soldiers_alive: int = 0


func _ready() -> void:
	if not puppet_mode:
		RoundManager.director = self
	ZombieBody.warm_up(map_kits())
	_rng.randomize()
	var n: int = int(GLData.table("enemies")["pool_size"])
	for i: int in n:
		var z: Zombie = Zombie.new()
		z.name = "Zombie%02d" % i
		z.director = self
		z.net_id = i
		add_child(z)
		if puppet_mode:
			z.make_puppet()
		z.tree_exiting.connect(_pool_exit.bind(z))
		_pool.append(z)
		_free.append(z)
	GLBus.round_started.connect(_on_round_started)
	GLBus.round_ended.connect(_on_round_ended)
	GLBus.special_round_warning.connect(_on_special_warning)
	GLBus.enemy_killed_at.connect(_on_enemy_killed_at)
	GLBus.enemy_damaged.connect(_on_enemy_damage)
	GLBus.zone_opened.connect(func(_z: StringName) -> void: recompute_nav_mask())
	terror = ZombieTerror.new()   # T-284: the horde-level scare (presentation only, every peer its own)
	terror.name = "ZombieTerror"
	terror.director = self
	add_child(terror)
	if not puppet_mode and CousinsRound.applies(GameState.map_id, HomageBoss.cfg()):
		cousins = CousinsRound.new()
		cousins.director = self
		add_child(cousins)
	if not puppet_mode:
		homage = HomageEncounter.make_for(GameState.map_id if GameState.world_links.is_empty() else &"map01_kaltenbrunn")
		if homage != null:
			homage.director = self
			add_child(homage)


## T-281: the ragdoll rigs kept for the next death are freed with the map.
func _exit_tree() -> void:
	if _env != null:
		_fog.transition(self, _env, Vector2.ONE, 0.0)
	if RoundManager.director == self:
		RoundManager.director = null
	ZombieRagdoll.clear_parked()


## Called by the map: zone -> nav layer bit, always-on bits, and the adjacency graph.
func configure_navigation(bits: Dictionary, always: Array, adj: Dictionary, plain: Array = []) -> void:
	zone_bits = bits
	plain_bits = plain
	always_bits = 0
	for b: Variant in always:
		always_bits |= 1 << (int(b) - 1)
	adjacency = adj
	recompute_nav_mask()


func recompute_nav_mask() -> void:
	if zone_bits.is_empty():
		nav_mask = 0x7FFFFFFF
		return
	var m: int = always_bits
	for z: Variant in zone_bits.keys():
		if GameState.is_zone_open(StringName(z)):
			m |= 1 << (int(zone_bits[z]) - 1)
			if not plain_bits.has(int(zone_bits[z])):   # T-565: a plain zone has no ladder and no climb layer
				m |= ClimbLink.climb_bit(int(zone_bits[z]))   # T-153: the zone's ladders open with it
	nav_mask = m


# Shared once per tick, including dynamically generated mine passages.
var _exit_frame: int = -1
var _exits := PackedVector3Array()
var _blockers_frame := -1
var _doors: Array[Node] = []
var _windows: Array[Node] = []
var _roam_frame := -1


## Reserve one optional outdoor route search per tick. A search can cost
## a route to the target plus four different window approaches. This is
## independent of the normal agent budget so a missed turn can't block pursuit.
func take_roam_turn() -> bool:
	var frame := Engine.get_physics_frames()
	if frame == _roam_frame:
		return false
	_roam_frame = frame
	return true


## Share the group lists across agents and spawn attempts. Door state is
## still checked live so a purchase immediately unblocks its path.
func _refresh_blockers() -> void:
	var frame := Engine.get_physics_frames()
	if _blockers_frame != frame:
		_blockers_frame = frame
		_doors = get_tree().get_nodes_in_group(&"doors")
		_windows = get_tree().get_nodes_in_group(&"barricades")


func nav_windows() -> Array[Node]:
	_refresh_blockers()
	return _windows


func landing_near(feet: Vector3) -> Vector3:
	var frame := Engine.get_physics_frames()
	if frame != _exit_frame:
		_exit_frame = frame
		_exits.clear()
		for ladder: LadderClimb in get_tree().get_nodes_in_group(&"ladder_exits"):
			_exits.append(ladder.to_pos)
		for zip: ZipLine in get_tree().get_nodes_in_group(&"ziplines"):
			_exits.append(zip.to_pos)
			_exits.append(zip.top_landing())
	var best := Vector3.INF
	var distance := 1.65 * 1.65
	for point: Vector3 in _exits:
		var d := feet.distance_squared_to(point)
		if d < distance and absf(point.y - feet.y) < 0.65:
			best = point
			distance = d
	return best


func _physics_process(delta: float) -> void:
	Zombie.repath_budget = int(GLData.table("enemies")["repath"]["budget_per_frame"])
	_update_flicker(delta)
	if puppet_mode:
		return
	if RoundManager.state != RoundManager.State.ROUND:
		if RoundManager.state == RoundManager.State.BREAK and living_count() > 0:
			_update_stranded(delta)
		return
	if not GameState.world_links.is_empty():
		_front.tick(self,delta,_pool,GameState.world_links)
	if _boss_pending >= 0.0:
		_boss_pending -= delta
		if _boss_pending < 0.0:
			_spawn_scheduled_boss()
	if RoundManager.is_special_round:
		_update_special(delta)
	else:
		_spawn_t -= delta
		if _spawn_t <= 0.0 and RoundManager.can_spawn() and not _free.is_empty():
			var pt: int = BotProf.t()   # T-385: a measured site (hitch_probe)
			var spawned: bool = _spawn_one()
			BotProf.add(&"dir.spawn_one", pt)
			if spawned:
				_spawn_t = RoundManager.current_interval() / _current_boost()
			else:
				_spawn_t = 0.5
				no_spawn_t += 0.5
		_update_screamer(delta)
	_update_last_zombie(delta)
	_update_stranded(delta)


# ---------------------------------------------------------------- stranded zombies (UPDATE 07 QA, T-107)

var _quiet_s := 0.0
var _stranded_check_t: float = 0.0
var stranded_relocations: int = 0    # this match (the soak's STALL report and the tests read it)
var _pending_stalls: Array[Zombie] = []


## Last group, no combat contact since the queue ran dry.
static func stranded_due(far_seconds: float, to_spawn: int, cfg: Dictionary) -> bool:
	return to_spawn <= 0 and far_seconds >= float(cfg.get("seconds", 30.0))


## Pure rule: the path end `end` is far from every living player position in `players` (flat distance, or more
## than 3 m of height) beyond `far_m`.
static func far_from_all(end: Vector3, players: Array, far_m: float) -> bool:
	for q: Variant in players:
		var p: Vector3 = q
		if Vector2(end.x - p.x, end.z - p.z).length() <= far_m and absf(end.y - p.y) <= 3.0:
			return false
	return true


const NearSpawn = preload("res://gravelight/enemies/near_spawn.gd")


func _on_enemy_damage(_id: StringName, _limb: StringName, amount: float, pid: int) -> void:
	if pid > 0 and amount > 0.0:
		_quiet_s = 0.0


func _update_stranded(delta: float) -> void:
	_stranded_check_t -= delta
	if _stranded_check_t > 0.0:
		_resume_stalls()
		return
	var cfg: Dictionary = GLData.table("rounds").get("stranded", {})
	var every := maxf(0.25, float(cfg.get("check_every_s", 1.0)))
	_stranded_check_t = every
	var players := _alive_players()
	if players.is_empty():
		return
	var living := active_zombies()
	var bounds := get_tree().get_first_node_in_group(&"bounds_guard") as BoundsGuard
	var last := RoundManager.to_spawn <= 0 and living.size() <= int(cfg.get("last_count", 3))
	var quiet := last and not living.is_empty() and not RoundManager.is_held()
	var candidates: Array[Zombie] = []
	for z: Zombie in living:
		if z is ShieldCell:
			continue
		var at := z.global_position
		var outside := at.y < -30.0
		if bounds != null and bounds.ready_done and bounds.has_nav:
			outside = at.y < bounds.kill_y or at.y > bounds.ceiling_y or not bounds.rect.has_point(Vector2(at.x, at.z))
		if outside:
			_relocate_stranded(z)
			continue
		var nearest: Player = players[0]
		for p: Player in players:
			if at.distance_squared_to(p.global_position) < at.distance_squared_to(nearest.global_position):
				nearest = p
		if z.state == Zombie.State.ATTACK or (at.distance_to(nearest.global_position) < 2.0 and z._clear_to(nearest)):
			quiet = false
			z.reset_progress()
			continue
		# Scripted bosses have their own windups, retreats and ranged stances.
		if z is HomageBoss or z is Foreman or z is Screamer or z.state not in [Zombie.State.CHASE, Zombie.State.TO_WINDOW, Zombie.State.WAIT_WINDOW]:
			z.reset_progress()
			continue
		candidates.append(z)
		if z.state == Zombie.State.WAIT_WINDOW or z._ladder_wait != null or z._active_lure() != null or is_instance_valid(z.prey):
			z.reset_progress()
			continue
		var goal := nearest.global_position
		if z.state == Zombie.State.TO_WINDOW and is_instance_valid(z.window):
			goal = z.window.outside_point()
		if z.needs_recovery(goal, every, cfg):
			if not _pending_stalls.has(z):
				_pending_stalls.append(z)
			candidates.pop_back()
	_resume_stalls()
	_quiet_s = _quiet_s + every if quiet else 0.0
	if stranded_due(_quiet_s, RoundManager.to_spawn, cfg) and not candidates.is_empty():
		for z: Zombie in candidates:
			_relocate_stranded(z)
		_quiet_s = 0.0


## A blocked wave can hit the timeout together. Search for one new spawn
## per tick, skipping anyone killed, reused or engaged since the check.
## Bounds and last-group recoveries stay immediate.
func _resume_stalls() -> void:
	while not _pending_stalls.is_empty():
		var pending: Variant = _pending_stalls.pop_front()
		if not is_instance_valid(pending):
			continue
		var z := pending as Zombie
		if not _living(z) or not z._retried or z.state not in [Zombie.State.CHASE, Zombie.State.TO_WINDOW]:
			continue
		if z._ladder_wait != null or z._active_lure() != null or is_instance_valid(z.prey):
			continue
		if is_instance_valid(z.target) and z.global_position.distance_to(z.target.global_position) < 2.0 and z._clear_to(z.target):
			z.reset_progress()
			continue
		_relocate_stranded(z)
		return


func _relocate_stranded(z: Zombie) -> bool:
	var cap := z._collision.shape as CapsuleShape3D
	var radius := cap.radius if cap != null else 0.5
	var height := cap.height if cap != null else 2.0
	var at: Vector3 = NearSpawn.find(self, 5.0, 14.0, radius, height)
	if at == Vector3.INF:
		at = NearSpawn.find(self, 2.5, 8.0, radius, height, false)
	if at == Vector3.INF:
		return false # No valid ground yet, retry on the next check.
	z.recover_at(at)
	stranded_relocations += 1
	return true


func _on_round_started(round_number: int, special: bool) -> void:
	_pending_stalls.clear()
	# A warning can be cancelled before the actual round starts.
	_set_special_fx(special)
	if puppet_mode:
		return
	_quiet_s = 0.0
	_spawn_t = 1.5
	no_spawn_t = 0.0
	_last_t = 0.0
	_pack_t = 2.0
	_last_bell_pos = Vector3.INF
	_screamer_at = -1.0
	if special:
		return
	if EggMode.on():
		return   # T-181 Easter Egg Mode: no scheduled Foreman (boss_due is false too) and no Screamer
	if not _map_allows(&"foreman"):
		return
	if RoundManager.boss_due() and _count(&"foreman") < int(_ecfg(&"foreman")["max_active"]):
		RoundManager.consume_boss()
		_boss_pending = 2.0
		RoundManager.stage(self, true)
	var sc: Dictionary = _ecfg(&"screamer")
	if _rng.randf() < RoundManager.screamer_chance(round_number, sc):
		_screamer_at = _rng.randf_range(float(sc["spawn_progress_min"]), float(sc["spawn_progress_max"]))


func _on_round_ended(_round: int) -> void:
	if not puppet_mode and RoundManager.is_special_round and _last_bell_pos != Vector3.INF:
		PowerupManager.spawn(&"resupply", _last_bell_pos + Vector3.UP * 0.3)
	_set_special_fx(false)


func _on_enemy_killed_at(enemy_id: StringName, pos: Vector3, _by: int) -> void:
	if enemy_id == &"bellringer":
		_last_bell_pos = pos


func _ecfg(enemy_id: StringName) -> Dictionary:
	return GLData.table("enemies")["enemies"].get(String(enemy_id), {})


func _map_allows(enemy_id: StringName) -> bool:
	var maps: Array = _ecfg(enemy_id).get("maps", [])
	return maps.is_empty() or maps.has(String(GameState.map_id)) or (not GameState.world_links.is_empty() and maps.has("map01_kaltenbrunn"))


func _count(enemy_id: StringName) -> int:
	var n: int = 0
	for z: Zombie in active_zombies():
		if z.enemy_id == enemy_id:
			n += 1
	return n


## Ganger health/tier spec adjusted for a kind (health mult/min, kind tiers).
func _spec_for(enemy_id: StringName, spec: Dictionary) -> Dictionary:
	var e: Dictionary = _ecfg(enemy_id)
	spec["enemy_id"] = enemy_id
	if e.has("health_mult"):
		spec["health"] = maxf(float(spec.get("health", 150)) * float(e["health_mult"]), float(e.get("health_min", 0.0)))
	if e.has("tiers"):
		spec["tier"] = RoundManager.pick_tier(e["tiers"], _rng.randf(), 0, 3)
	if enemy_id == &"bellringer":
		spec["tier"] = &"run"
	return spec


# ---------------------------------------------------------------- Bellringer rounds

func _update_special(delta: float) -> void:
	if special_handler != null and is_instance_valid(special_handler):
		special_handler.call("tick_special", delta)
		return
	_pack_t -= delta
	if _pack_t > 0.0 or not RoundManager.can_spawn() or _free.is_empty():
		return
	var e: Dictionary = _ecfg(&"bellringer")
	var active: int = _count(&"bellringer")
	if active >= int(e.get("max_active", 18)):
		return
	var sr: Dictionary = GLData.table("rounds")["special_round"]
	var pack: int = int(sr["pack_small"]) if GameState.is_solo() and RoundManager.current_round <= int(sr["pack_small_until_round"]) \
		else _rng.randi_range(int(sr["pack_min"]), int(sr["pack_max"]))
	pack = mini(pack, mini(RoundManager.to_spawn, int(e.get("max_active", 18)) - active))
	pack = mini(pack, _free.size())
	var center: Vector3 = _portal_point()
	if center == Vector3.INF:
		_pack_t = 1.0
		return
	# Each member takes its own free slot round the portal (T-057): the old random offset fell back to the portal
	# point itself, so a pack could rise inside each other, stack, and shove the top one up through the ceiling onto
	# the roof; and an offset could snap through a window to the outside, where a chasing zombie can't get in.
	for i: int in pack:
		if not RoundManager.can_spawn():
			break
		var at: Vector3 = _scatter(center, i, true)
		if at == Vector3.INF:
			break   # no free, open spot left round this portal: the rest come with the next pack
		_activate_at(_spec_for(&"bellringer", RoundManager.take_spawn()), at)
	_pack_t = float(e.get("pack_gap_seconds", 3.5))


## A reachable point near a player but never within `portal_min_dist` of any player. INF if none found.
func _portal_point() -> Vector3:
	var e: Dictionary = _ecfg(&"bellringer")
	var lo: float = float(e.get("portal_min_dist", 8.0))
	var hi: float = float(e.get("portal_max_dist", 18.0))
	var players: Array[Player] = _alive_players()
	if players.is_empty():
		return Vector3.INF
	var map_rid: RID = get_world_3d().navigation_map
	for relax: float in [1.0, 0.5]:
		for attempt: int in 24:
			var p: Player = players[_rng.randi_range(0, players.size() - 1)]
			var a: float = _rng.randf() * TAU
			var r: float = _rng.randf_range(lo * relax, hi)
			var want: Vector3 = p.global_position + Vector3(cos(a), 0, sin(a)) * r
			var path: PackedVector3Array = NavigationServer3D.map_get_path(map_rid, p.global_position, want, true, nav_mask)
			if path.is_empty():
				continue
			var pt: Vector3 = path[path.size() - 1]
			var ok: bool = absf(pt.y - p.global_position.y) < 2.5 and spawn_spot_ok(pt) and not _crosses_closed_door(path) \
				and not _crosses_window(path)
			for q: Player in players:
				if q.global_position.distance_to(pt) < lo * relax:
					ok = false
			if ok:
				return pt
	# fallback: the active ground spawn in an open zone nearest a player (never one in a shut zone or off the map)
	var best: Vector3 = Vector3.INF
	var best_d: float = INF
	for n: Node in get_tree().get_nodes_in_group(&"zombie_spawns"):
		var sp: ZombieSpawn = n as ZombieSpawn
		if sp == null or sp.kind != &"ground" or not sp.is_active(maxi(1, RoundManager.current_round)) \
				or not _in_open_zone(sp.global_position):
			continue
		for q: Player in players:
			var d: float = q.global_position.distance_to(sp.global_position)
			if d < best_d:
				best_d = d
				best = sp.global_position
	return best


## True when a zombie may rise at a navmesh point (T-057): it's in a zone the players have opened, and there's
## room for a body there: nothing solid (furniture, a wall, a beam) inside a 0.45 m column from a hand's breadth
## above the floor to head height. Fog portals and their packs only use spots that pass.
func spawn_spot_ok(pt: Vector3) -> bool:
	if not _in_open_zone(pt):
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var down: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(pt + Vector3.UP * 0.3, pt + Vector3.DOWN * 1.2, 1)
	var hit: Dictionary = space.intersect_ray(down)
	if hit.is_empty():
		return false   # nothing under it: a navmesh scrap over a hole
	var floor_y: float = (hit["position"] as Vector3).y
	var col: CylinderShape3D = CylinderShape3D.new()
	col.radius = 0.45
	col.height = 1.4
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = col
	q.transform = Transform3D(Basis.IDENTITY, Vector3(pt.x, floor_y + 0.3 + col.height * 0.5, pt.z))
	q.collision_mask = 1 | (1 << 8)
	return space.intersect_shape(q, 1).is_empty()


## True when a nav path runs through a window (zombies only come in by tearing the boards: a chasing one can't
## climb through, T-057). Windows are planes like doors: a segment that crosses one between its jambs.
func _crosses_window(path: PackedVector3Array) -> bool:
	for n: Variant in nav_windows():
		if not is_instance_valid(n):
			continue
		var b: Barricade = n as Barricade
		if b != null and window_crossed(b, path):
			return true
	return false


static func window_crossed(b: Barricade, path: PackedVector3Array) -> bool:
	var bp: Vector3 = b.global_position
	var nrm: Vector3 = b.global_basis.z
	nrm.y = 0.0
	nrm = nrm.normalized()
	var along: Vector3 = b.global_basis.x
	along.y = 0.0
	along = along.normalized()
	var half: float = b.width * 0.5 + 0.2
	for k: int in range(1, path.size()):
		var a: Vector3 = path[k - 1]
		var c: Vector3 = path[k]
		if absf(a.y - bp.y) > 2.5 and absf(c.y - bp.y) > 2.5:
			continue
		var da: float = nrm.dot(a - bp)
		var dc: float = nrm.dot(c - bp)
		if signf(da) == signf(dc) or da == dc:
			continue
		var hit: Vector3 = a.lerp(c, da / (da - dc))
		if absf(along.dot(hit - bp)) <= half:
			return true
	return false


## Fog portals only open in zones the players have bought into. Map 0 has one navmesh across closed doors
## (doors aren't baked), so a reachable-looking point can be behind a locked door: a pack spawned there
## would chase into the door and stall the round (playtest fix, T-026). Maps without zone volumes allow all.
func _in_open_zone(pt: Vector3) -> bool:
	if get_tree().get_first_node_in_group(&"zone_volumes") == null:
		return true
	var zone: StringName = ZoneVolume.zone_at(get_tree(), pt)
	return zone != &"" and GameState.is_zone_open(zone)


## True when a nav path runs through a door that's still shut (doors are colliders, not navmesh cuts): some
## segment crosses the door's plane between its jambs.
func _crosses_closed_door(path: PackedVector3Array) -> bool:
	_refresh_blockers()
	for n: Variant in _doors:
		if not is_instance_valid(n):
			continue
		var d: BuyDoor = n as BuyDoor
		if d != null and not d.is_open and door_crossed(d, path):
			return true
	return false


static func door_crossed(d: BuyDoor, path: PackedVector3Array) -> bool:
	var dp: Vector3 = d.global_position
	var nrm: Vector3 = d.global_basis.z
	nrm.y = 0.0
	nrm = nrm.normalized()
	var along: Vector3 = d.global_basis.x
	along.y = 0.0
	along = along.normalized()
	var half: float = d.size.x * 0.5 + 0.3
	# walk the path keeping the last point that was clearly on one side; a corner exactly in the doorway
	# (string-pulled paths love those) must not hide the crossing
	var last_side: float = 0.0
	var last_p: Vector3 = Vector3.ZERO
	for p: Vector3 in path:
		if absf(p.y - dp.y) > 2.2:
			last_side = 0.0
			continue
		var dist: float = nrm.dot(p - dp)
		if absf(dist) < 0.02:
			if absf(along.dot(p - dp)) <= half and last_side != 0.0:
				return true   # standing in the doorway, having come from one side
			continue
		var side: float = signf(dist)
		if last_side != 0.0 and side != last_side:
			var dl: float = nrm.dot(last_p - dp)
			var t: float = dl / (dl - dist)
			var hit: Vector3 = last_p.lerp(p, t)
			if absf(along.dot(hit - dp)) <= half:
				return true
		last_side = side
		last_p = p
	return false


## Ground emergences fan out around their point (ring slot i, 0.9 m apart) so two zombies never rise inside each
## other and end up one standing on the other's head (playtest fix, T-027). Snapped to the navmesh, same level.
## strict (fog-portal packs, T-057): every slot must also pass spawn_spot_ok, and when no slot is free the answer
## is Vector3.INF instead of the point itself (a pack never rises inside itself).
func _scatter(p: Vector3, i: int, strict: bool = false) -> Vector3:
	# the first free slot on a golden-angle ring: at least 0.9 m from every active zombie
	var base: Vector3 = _snap(p)
	var occupied := active_zombies()
	var zone := ZoneVolume.zone_at(get_tree(), p) if strict else &""   # the navmesh floats a little above the floor: compare like with like
	for k: int in (12 if strict else 8):
		var slot: int = i + k
		var q: Vector3 = p
		if slot > 0:
			var a: float = float(slot) * 2.399 + _rng.randf() * 0.4
			var r: float = 0.9 + 0.35 * float(slot / 6)
			q = _snap(p + Vector3(cos(a) * r, 0, sin(a) * r))
			if absf(q.y - base.y) > 0.4 or not _same_room(p, q):
				continue   # a different level (furniture, a step) or the far side of a wall: not here
			if strict and (not spawn_spot_ok(q) or ZoneVolume.zone_at(get_tree(), q) != zone):
				continue   # in a shut zone, outside (through a window), or with no room for a body
			q.y = p.y
		var free: bool = true
		for z: Zombie in occupied:
			if Vector2(z.global_position.x - q.x, z.global_position.z - q.z).length_squared() < 0.81 and absf(z.global_position.y - q.y) < 2.0:
				free = false
				break
		if free:
			return q
	return Vector3.INF if strict else p



func _same_room(a: Vector3, b: Vector3) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(a + Vector3.UP * 0.9, b + Vector3.UP * 0.9, 1 | (1 << 8))
	return get_world_3d().direct_space_state.intersect_ray(q).is_empty()


func _snap(p: Vector3) -> Vector3:
	var c: Vector3 = NavigationServer3D.map_get_closest_point(get_world_3d().navigation_map, p)
	return c if c.distance_to(p) < 3.0 else p


func _alive_players() -> Array[Player]:
	var out: Array[Player] = []
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.is_alive():
			out.append(p)
	return out


## Activates a pooled zombie at a point (emerging from the ground / a fog portal).
func _activate_at(spec: Dictionary, at: Vector3) -> Zombie:
	if _free.is_empty():
		return null
	var sp: ZombieSpawn = ZombieSpawn.new()
	sp.kind = &"ground"
	add_child(sp)
	sp.global_position = at
	var z: Zombie = _free.pop_back()
	z.activate(spec, sp, _any_player())
	sp.queue_free()
	GLBus.enemy_spawned.emit(z.enemy_id, z.get_instance_id())
	return z


# ---------------------------------------------------------------- special-round atmosphere

## Fog and lighting only: the toll is AudioDirector's stinger_special (round start) plus the VO warning.
func _on_special_warning(_kind: StringName) -> void:
	_set_special_fx(true)


func _find_env() -> Environment:
	var root: Node = get_parent()
	if root == null:
		return null
	for n: Node in root.find_children("*", "WorldEnvironment", true, false):
		return (n as WorldEnvironment).environment
	return null


func update_combat_fog(seconds: float) -> void:
	if _env == null:
		_env = _find_env()
		if _env == null:
			return
		var zones := get_parent().get_node_or_null("LookZones") as LookZones
		if zones != null and zones.env == _env:
			_fog = zones.combat
	var scale := Vector2.ONE
	if _special_fx:
		scale *= float(GLData.table("rounds")["special_round"].get("fog_mult", 1.25))
	elif terror != null and terror.in_horde():
		scale.x = float(ZombieTerror.sec("horde").get("fog_mult", 1.1))
	_fog.transition(self, _env, scale, seconds)


func _set_special_fx(on: bool) -> void:
	if on == _special_fx:
		return
	_special_fx = on
	update_combat_fog(2.0 if on else 1.0)
	if on:
		_lights.clear()
		var root: Node = get_parent()
		if root != null:
			for n: Node in root.find_children("*", "OmniLight3D", true, false):
				if is_ancestor_of(n) or n.get_parent() is Player or _under_player(n):
					continue
				var l: OmniLight3D = n as OmniLight3D
				var has_base: bool = l.get("base_energy") != null
				_lights.append([l, float(l.get("base_energy")) if has_base else l.light_energy, has_base])
	else:
		for e: Array in _lights:
			if not is_instance_valid(e[0]):
				continue   # freed during the round (a muzzle flash, a dropped prop): a typed read of it would error
			var l2: OmniLight3D = e[0]
			var base: float = float(e[1])
			if l2.has_meta("energy") and GameState.power_on:
				base = float(l2.get_meta("energy"))
			if bool(e[2]):
				l2.set("base_energy", base)
			else:
				l2.light_energy = base
		_lights.clear()


func _under_player(n: Node) -> bool:
	var p: Node = n.get_parent()
	while p != null:
		if p is Player:
			return true
		p = p.get_parent()
	return false


## Lights dim to ~40% and stutter during a Bellringer round.
func _update_flicker(delta: float) -> void:
	if not _special_fx or _lights.is_empty():
		return
	_flicker_t -= delta
	if _flicker_t > 0.0:
		return
	_flicker_t = 0.08
	for e: Array in _lights:
		if not is_instance_valid(e[0]):
			continue
		var l: OmniLight3D = e[0] as OmniLight3D
		var base: float = float(e[1])
		if l.has_meta("energy") and GameState.power_on:
			base = float(l.get_meta("energy"))
		var k: float = 0.4 if _rng.randf() > 0.08 else _rng.randf_range(0.05, 0.25)
		if bool(e[2]):
			l.set("base_energy", base * k)
		else:
			l.light_energy = base * k


# ---------------------------------------------------------------- bosses / screamer

func boss_spawn_point(radius: float = 0.5, height: float = 2.3, anchor: Vector3 = Vector3.INF) -> Vector3:
	var cfg: Dictionary = GLData.table("rounds").get("boss_spawn", {})
	var near := maxf(radius + 1.0, float(cfg.get("min_m", 5.0)))
	var far := maxf(near + 0.5, float(cfg.get("max_m", 11.0)))
	return NearSpawn.find(self, near, far, radius, height, bool(cfg.get("prefer_hidden", true)), true, anchor)


func _mobile_point(id: StringName, anchor: Vector3 = Vector3.INF) -> Vector3:
	if id == &"screamer":
		return boss_spawn_point(0.4, 1.9, anchor)
	if id == &"der_kielholer" and anchor.is_finite():   # T-565: the joined map brings him up where the harbour is
		return boss_spawn_point(0.5, 2.3, anchor)
	if id != &"foreman":
		return boss_spawn_point()
	var at := boss_spawn_point(0.48, 3.2, anchor)
	if at == Vector3.INF:
		# The Foreman can duck under lintels and low mine ceilings.
		at = boss_spawn_point(0.48, 1.9, anchor)
	return at


# Quest and act triggers can fire before navigation has synced. Avoid
# consuming an encounter or placing a boss inside a wall on that frame.
func summon_mobile(id: StringName, owner_node: Node, spawned: Callable = Callable(), anchor: Vector3 = Vector3.INF) -> void:
	var at := _mobile_point(id,anchor)
	if at == Vector3.INF:
		RoundManager.stage(owner_node, true)
		while at == Vector3.INF:
			await get_tree().create_timer(0.5, false, true).timeout
			if not is_inside_tree() or not is_instance_valid(owner_node):
				return
			# A player may have moved since the quest signal. Keep the retry
			# near the same district when possible, and never hold a deserted room.
			if anchor.is_finite():
				var best := INF
				var next := Vector3.INF
				for p: Player in _alive_players():
					var gap := p.global_position.distance_squared_to(anchor)
					if gap < best:
						next = p.global_position
						best = gap
				anchor = next
			at = _mobile_point(id,anchor)
		RoundManager.stage(owner_node, false)
	var actor := summon_boss(id, at)
	if spawned.is_valid():
		spawned.call(actor)


func _spawn_scheduled_boss() -> void:
	var at := _mobile_point(&"foreman")
	if at == Vector3.INF:
		_boss_pending = 0.5
		return
	summon_boss(&"foreman", at)
	RoundManager.stage(self, false)


var _screamer_retry := 0.0


func _update_screamer(delta: float) -> void:
	if _screamer_at < 0.0 or RoundManager.round_total <= 0:
		return
	var spawned: float = 1.0 - float(RoundManager.to_spawn) / float(RoundManager.round_total)
	if spawned < _screamer_at or _count(&"screamer") > 0:
		return
	_screamer_retry -= delta
	if _screamer_retry > 0.0:
		return
	var at := boss_spawn_point(0.4, 1.9)
	if at == Vector3.INF:
		_screamer_retry = 0.5
		return
	_screamer_at = -1.0
	summon_boss(&"screamer", at)


## A boss made elsewhere (the homage bosses): joins the extras (not pooled; freed when it is returned).
# ---------------------------------------------------------------- the dead dogs (T-602, enemies.json "totenhund")

func _dogs_due() -> bool:
	var e: Dictionary = _ecfg(&"totenhund")
	if e.is_empty() or RoundManager.current_round < int(e.get("from_round", 4)) or EggMode.on() or ZoneVolume.vacuum_at(get_tree(), Vector3.ZERO):
		return false
	var c: float = minf(float(e.get("chance_max", 0.3)), float(e.get("chance", 0.1)) + float(e.get("chance_per_round", 0.01)) * float(RoundManager.current_round))
	return _count(&"totenhund") < int(e.get("max_active", 8)) and _rng.randf() < c


## A pack out of the round's own queue, at a ground spawn nobody is watching.
func _send_pack(at: Vector3) -> void:
	var e: Dictionary = _ecfg(&"totenhund")
	var n: int = _rng.randi_range(int(e.get("pack_min", 1)), int(e.get("pack_max", 3)))
	for i: int in n:
		if i > 0 and not RoundManager.can_spawn():
			break
		var p: Vector3 = _scatter(at, i)
		_loose(RoundManager.take_spawn(), p if p.is_finite() else at)


func _loose(spec: Dictionary, at: Vector3) -> void:
	var d: ZombieDog = _kennel.pop_back() as ZombieDog
	if d == null or not is_instance_valid(d):
		d = ZombieDog.new()
		add_extra(d)
	d.let_loose(_spec_for(&"totenhund", spec), at, _any_player())


## Extra dogs on top of the round (the hound's howl, the console): they come in near the squad.
func send_dogs(n: int, _howl: bool = false) -> int:
	var made: int = 0
	var room: int = int(_ecfg(&"totenhund").get("max_active", 8)) + 4 - _count(&"totenhund")
	for i: int in mini(n, room):
		var at: Vector3 = _portal_point()
		if not at.is_finite():
			break
		_loose(RoundManager.take_extra_spawn(), _snap(at))
		made += 1
	return made


func add_extra(z: Zombie) -> void:
	z.director = self
	if Net.session != null:
		z.net_id = Net.session.next_extra_id()
	add_child(z)
	_extras.append(z)


## Creates a Foreman or Screamer at `at`. Counts as alive for round-end, outside the round queue.
## Homage bosses: "cousins" starts the Cousins Round on its map; "hammer" / "reach" / "alix" (or their
## cousin_* ids) bring one cousin alone (testing; no encounter around her).
func summon_boss(enemy_id: StringName, at: Vector3) -> Node3D:
	var z: Zombie = null
	match enemy_id:
		&"cousins":
			if cousins != null:
				cousins.start_now()
			return cousins
		&"hammer", &"reach", &"alix", &"cousin_hammer", &"cousin_reach", &"cousin_alix":
			var key: String = String(enemy_id).trim_prefix("cousin_")
			var hb: HomageBoss = CousinHammer.new() if key == "hammer" else (CousinReach.new() if key == "reach" else CousinAlix.new())
			add_extra(hb)
			RoundManager.take_extra_spawn()
			hb.spawn_homage(_snap(at), CousinsRound.boss_hp(key, RoundManager.players, HomageBoss.cfg()))
			GLBus.enemy_spawned.emit(hb.enemy_id, hb.get_instance_id())
			return hb
		&"paul", &"slender", &"the_slender":
			if homage != null and homage.boss_id == ("paul" if enemy_id == &"paul" else "the_slender"):
				homage.start_now()
			return homage
		&"kranfuehrer":
			var kf: Kranfuehrer = Kranfuehrer.new()
			kf.director = self
			add_extra(kf)
			RoundManager.take_extra_spawn()
			kf.spawn_crane(at, HomageBoss.scaled_hp(float(kf.boss_cfg().get("hp_base", 24000)), RoundManager.players, float(kf.boss_cfg().get("hp_player_step", 0.75))))
			GLBus.boss_spawned.emit(&"kranfuehrer")
			GLBus.enemy_spawned.emit(kf.enemy_id, kf.get_instance_id())
			return kf
		&"der_kielholer":
			# T-153: Totenhafen's drowned captain (Letzte Fahrt's s6 or the standalone round); one at a time
			for n: Node in get_tree().get_nodes_in_group(&"homage_bosses"):
				if n is Kielholer and (n as Kielholer).is_active():
					return n as Node3D
			var kh: Kielholer = Kielholer.new()
			kh.director = self
			add_extra(kh)
			RoundManager.take_extra_spawn()
			kh.spawn_kielholer(_snap(at), HomageBoss.scaled_hp(float(kh.boss_cfg().get("hp_base", 28000)), RoundManager.players, float(Kielholer.table().get("hp_player_step", 0.75))))
			GLBus.boss_spawned.emit(&"der_kielholer")
			GLBus.enemy_spawned.emit(kh.enemy_id, kh.get_instance_id())
			return kh
		&"account_manager":
			var am: AccountManager = AccountManager.new()
			am.director = self
			add_extra(am)
			RoundManager.take_extra_spawn()
			am.spawn_manager(at, HomageBoss.scaled_hp(float(am.boss_cfg().get("hp_base", 45000)), RoundManager.players, float(am.boss_cfg().get("hp_player_step", 0.75))))
			GLBus.boss_spawned.emit(&"account_manager")
			GLBus.enemy_spawned.emit(am.enemy_id, am.get_instance_id())
			return am
		&"bordwart":
			var bw: Bordwart = Bordwart.new()
			bw.director = self
			add_extra(bw)
			RoundManager.take_extra_spawn()
			bw.spawn_bordwart(at, HomageBoss.scaled_hp(float(bw.boss_cfg().get("hp_base", 30000)), RoundManager.players, float(bw.boss_cfg().get("hp_player_step", 0.75))))
			GLBus.boss_spawned.emit(&"bordwart")
			GLBus.enemy_spawned.emit(bw.enemy_id, bw.get_instance_id())
			return bw
		&"testpilot":
			var tp: TestPilot = TestPilot.new()
			tp.director = self
			add_extra(tp)
			RoundManager.take_extra_spawn()
			tp.spawn_testpilot(at, HomageBoss.scaled_hp(float(tp.boss_cfg().get("hp_base", 32000)), RoundManager.players, float(tp.boss_cfg().get("hp_player_step", 0.75))))
			GLBus.boss_spawned.emit(&"testpilot")
			GLBus.enemy_spawned.emit(tp.enemy_id, tp.get_instance_id())
			return tp
		&"der_koloss", &"koloss":
			# T-409: the map's Koloss round now (its arrival beats, the horde cut); a map without one gets the boss alone
			var kr: KolossRound = get_parent().get_node_or_null("KolossRound") as KolossRound
			if kr != null:
				kr.start_now()
				return kr
			var ko: Koloss = Koloss.new()
			add_extra(ko)
			RoundManager.take_extra_spawn()
			ko.spawn_homage(_snap(at), Koloss.health_for(maxi(1, RoundManager.current_round), RoundManager.players, Koloss.block_cfg()))
			GLBus.boss_spawned.emit(&"der_koloss")
			GLBus.enemy_spawned.emit(ko.enemy_id, ko.get_instance_id())
			return ko
		&"foreman":
			var f: Foreman = Foreman.new()
			f.director = self
			if Net.session != null:
				f.net_id = Net.session.next_extra_id()
			add_child(f)
			RoundManager.take_extra_spawn()
			f.spawn_boss(at, float(RoundManager.foreman_health(maxi(1, RoundManager.current_round), RoundManager.players, _ecfg(&"foreman"))))

			GLBus.boss_spawned.emit(&"foreman")
			z = f
		&"screamer":
			var s: Screamer = Screamer.new()
			s.director = self
			if Net.session != null:
				s.net_id = Net.session.next_extra_id()
			add_child(s)
			RoundManager.take_extra_spawn()
			s.spawn_screamer(at, float(RoundManager.current_health()) * float(_ecfg(&"screamer")["health_mult"]))
			GLBus.boss_spawned.emit(&"screamer")
			z = s
		_:
			return null
	_extras.append(z)
	GLBus.enemy_spawned.emit(enemy_id, z.get_instance_id())
	return z


## Offline practice uses the flat firing lanes. Recheck each point against
## live occupants, including bodies that were added in this same frame.
func spawn_range(id: StringName, count: int, cfg: Dictionary) -> int:
	if puppet_mode or Net.is_online() or not Net.is_authority() or GameState.map_id != &"test_range":
		return 0
	if get_parent().scene_file_path != "res://gravelight/maps/test_range/test_range.tscn" or not cfg.enemies.has(id):
		return 0
	var players := _alive_players()
	if players.is_empty():
		return 0
	var row: Dictionary = cfg.enemies[id]
	var kind := StringName(row.get("kind", id))
	var boss := kind in [&"foreman", &"screamer"]
	var occupied := active_zombies()
	var limit := mini(count, int(cfg.max_count) - occupied.size())
	if boss:
		limit = mini(limit, int(cfg.boss_cap) - _count(&"foreman") - _count(&"screamer"))
	else:
		limit = mini(limit, _free.size())
	var made := 0
	for lane_z: float in cfg.rows_z:
		for lane_x: float in cfg.lanes_x:
			if made >= limit:
				return made
			var at := Vector3(lane_x, 0.04, lane_z)
			if not NearSpawn._spaced(at, float(cfg.clearance_m), 0.5, players, occupied) or not spawn_spot_ok(at):
				continue
			var z: Zombie
			if boss:
				z = summon_boss(kind, at) as Zombie
			else:
				var spec := _spec_for(kind, RoundManager.take_extra_spawn())
				spec.variant = _pick_variant()
				spec.crawler = bool(row.get("crawler", false))
				if row.has("tier"):
					spec.tier = StringName(row.tier)
				z = _activate_at(spec, at)
			if z != null and z.is_active():
				occupied.append(z)
				made += 1
	return made


## Extra waves (Heartstorm etc.) that don't count toward the round total but must die before it ends.
## enemy_id: ganger | glasshide | bellringer | foreman | screamer. Returns how many spawned.
func spawn_special(enemy_id: StringName, count: int, points: Array) -> int:
	var made: int = 0
	for i: int in count:
		var at: Vector3 = (points[i % points.size()] as Vector3) if not points.is_empty() else _portal_point()
		if at == Vector3.INF:
			break
		if enemy_id == &"foreman" or enemy_id == &"screamer":
			if points.is_empty():
				at = _mobile_point(enemy_id)
			if at.is_finite() and summon_boss(enemy_id, at) != null:
				made += 1
			continue
		if _free.is_empty():
			break
		var spec: Dictionary = _spec_for(enemy_id, RoundManager.take_extra_spawn())
		if _activate_at(spec, _snap(at + Vector3(_rng.randf_range(-1, 1), 0, _rng.randf_range(-1, 1)))) != null:
			made += 1
		else:
			RoundManager.alive = maxi(0, RoundManager.alive - 1)
	return made


## Seconds the round has had zombies to spawn and no spawn to put them at (the players somewhere no active spawn
## serves: a closed zone, a gap, every ground spawn in sight). After `NO_SPAWN_FALLBACK_S` any active spawn
## will do (T-116: the bots-alone soak on Werk Thalbach sat in a closed zone for an hour on round 5).
var no_spawn_t: float = 0.0
var no_spawn_fallbacks: int = 0
const NO_SPAWN_FALLBACK_S: float = 20.0


## True when a spawn-less stretch of `no_spawn_s` with `to_spawn` zombies waiting should fall back to any spawn.
static func spawn_fallback_due(no_spawn_s: float, to_spawn: int) -> bool:
	return to_spawn > 0 and no_spawn_s >= NO_SPAWN_FALLBACK_S


var _watched_marker := false

func _spawn_seen(at: Vector3, observers: Array[Player]) -> bool:
	if GameState.map_id != &"map00_crossroads":
		return false
	var space := get_world_3d().direct_space_state
	for player in observers:
		if player.is_bot or player.camera == null or not player.is_alive():
			continue
		for y in [1.62,0.86]:
			var point := at + Vector3.UP * float(y)
			if not player.camera.is_position_in_frustum(point):
				continue
			var ray := PhysicsRayQueryParameters3D.create(player.camera.global_position,point,NearSpawn.SOLIDS)
			if space.intersect_ray(ray).is_empty():
				return true
	return false


func _near_marker() -> Vector3:
	if GameState.world_links.is_empty():
		return NearSpawn.find(self,6.0,16.0)
	var cfg: Dictionary = GameState.world_links.horde
	var point := NearSpawn.find(self,float(cfg.near_m),float(cfg.far_m),0.4,1.8,true,false,_front.anchor)
	return point if point.is_finite() and _front.serves(point,GameState.world_links) else Vector3.INF

func _spawn_one() -> bool:
	if not GameState.world_links.is_empty():
		_front.choose(_alive_players(),_pool,GameState.world_links,1)
		if _front.target < 0:
			return false
	var want_glass: bool = _roll_glasshide()
	var sp: ZombieSpawn = _choose_spawn(want_glass)
	if sp == null and want_glass:
		want_glass = false
		sp = _choose_spawn()
	# A watched local entry needs another approach immediately. A locked
	# zone still uses the ordinary timeout. Reserve only after validation.
	if sp == null and (_watched_marker or not GameState.world_links.is_empty()):
		var safe := _near_marker()
		if safe.is_finite() and not _spawn_seen(safe,_alive_players()):
			var nearby := RoundManager.take_spawn()
			nearby["variant"] = _pick_variant()
			no_spawn_t = 0.0
			return _activate_at(nearby, safe) != null
		sp = _choose_spawn(false, true)
	if sp == null and spawn_fallback_due(no_spawn_t, RoundManager.to_spawn):
		sp = _choose_spawn(false, true)
		if sp != null:
			no_spawn_fallbacks += 1
			if no_spawn_fallbacks == 1 or no_spawn_fallbacks % 20 == 0:
				print("[director] no spawn served the players for %.0f s on round %d (zones %s): falling back to any active spawn (%s, %d so far)" % [
					no_spawn_t, RoundManager.current_round, str(_player_zones().keys()), sp.name, no_spawn_fallbacks])
	if sp == null:
		return false
	# Check ground spawns BEFORE consuming the slot. Never use the old
	# occupied-centre fallback, which pushed bodies up through ceilings.
	var at := sp.global_position
	if sp.kind == &"ground":
		at = _scatter(at, 0, true)
		var observers := _alive_players()
		if at == Vector3.INF or not spawn_spot_ok(at) or _spawn_seen(at, observers):
			at = _near_marker()
			if at == Vector3.INF or _spawn_seen(at, observers):
				return false
	no_spawn_t = 0.0
	if sp.kind == &"ground" and _dogs_due():
		_send_pack(at)
		return true
	var spec: Dictionary = RoundManager.take_spawn()
	spec["variant"] = _pick_variant()
	if ZoneVolume.vacuum_at(get_tree(), sp.global_position) and _map_allows(&"suited") and (GLData.table("enemies")["enemies"] as Dictionary).has("suited"):
		spec = _spec_for(&"suited", spec)   # no air: only the Suited rise here (T-112)
		want_glass = false
	elif want_glass:
		spec = _spec_for(&"glasshide", spec)
	else:
		spec["variant"] = _maybe_soviet(str(spec["variant"]), sp.global_position)   # T-192: the Returned
	var z: Zombie = _free.pop_back()
	z.activate(spec, sp, _any_player())
	z.global_position = at
	GLBus.enemy_spawned.emit(z.enemy_id, z.get_instance_id())
	return true


func _player_zones() -> Dictionary:
	var out: Dictionary = {}
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.is_alive():
			out[ZoneVolume.zone_at(get_tree(), p.global_position)] = true
	return out


## T-080: where the living players standing on open ground (ZoneVolume.roam) are.
func _roaming_players() -> Array[Vector3]:
	var out: Array[Vector3] = []
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p != null and p.is_alive() and ZoneVolume.roam_at(get_tree(), p.global_position):
			out.append(p.global_position)
	return out


## True when one of `roamers` is within `dist` (flat) of `at` and can see it: a clear line from their eyes to a
## standing zombie's chest there (walls, the stable, the wreck hide a spawn; the night and the fog don't).
static func _seen_from(at: Vector3, dist: float, roamers: Array[Vector3], space: PhysicsDirectSpaceState3D) -> bool:
	for q: Vector3 in roamers:
		if Vector2(q.x - at.x, q.z - at.z).length() < dist and absf(q.y - at.y) < 4.0:
			if space == null:
				return true
			var ray: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(q + Vector3.UP * 1.6, at + Vector3.UP * 1.2, 1)
			if space.intersect_ray(ray).is_empty():
				return true
	return false


func _zone_allowed(zone: StringName, player_zones: Dictionary) -> bool:
	if adjacency.is_empty() or player_zones.has(zone):
		return true
	for pz: Variant in player_zones.keys():
		if (adjacency.get(pz, []) as Array).has(String(zone)) or (adjacency.get(pz, []) as Array).has(zone):
			return true
	return false


## Glasshides: Map 1, round 15+, a growing share of spawns, never more than max_active at once.
func _roll_glasshide() -> bool:
	if not _map_allows(&"glasshide") or EggMode.on():   # T-181: crawlers only in Easter Egg Mode
		return false
	var e: Dictionary = _ecfg(&"glasshide")
	if _count(&"glasshide") >= int(e["max_active"]):
		return false
	return _rng.randf() < RoundManager.glasshide_chance(RoundManager.current_round, e)


## `any_active`: the fallback above: every active spawn, irrespective of zone, still outside the player's view.
func _choose_spawn(ground_only: bool = false, any_active: bool = false) -> ZombieSpawn:
	_watched_marker = false
	var round_number: int = maxi(1, RoundManager.current_round)
	var player_zones: Dictionary = _player_zones()
	var roamers: Array[Vector3] = _roaming_players()
	var field_players: Array[Vector3] = []
	var living_players := _alive_players()
	if GameState.map_id == &"map00_crossroads" and not any_active:
		for p: Player in living_players:
			if ZoneVolume.zone_at(get_tree(), p.global_position) in [&"FLUGFELD", &"SCHNEISE", &"HALLE_EINS", &"HALLE_ZWEI"]:
				field_players.append(p.global_position)
	var candidates: Array[ZombieSpawn] = []
	var weights: Array[float] = []
	var total: float = 0.0
	for n: Node in get_tree().get_nodes_in_group(&"zombie_spawns"):
		var sp: ZombieSpawn = n as ZombieSpawn
		if sp == null or not sp.is_active(round_number) or (not any_active and not _zone_allowed(sp.zone_id, player_zones)):
			continue
		# FLUGFELD stretches over 400 m. Its far pockets used to carry the
		# same weight as the closest pocket, even for a slow shambler.
		if not GameState.world_links.is_empty() and not _front.serves(sp.global_position,GameState.world_links):
			continue
		var field_only := not field_players.is_empty() and field_players.size() == living_players.size()
		if field_only and far_from_all(sp.global_position, field_players, 65.0):
			continue
		# Both hangars can be approached across the apron.
		var apron := field_only and sp.zone_id == &"FLUGFELD"
		if sp.player_zone_only and not player_zones.has(sp.zone_id) and not any_active and not apron:
			continue
		if ground_only and sp.kind != &"ground":
			continue
		if sp.reach_m > 0.0 and not any_active and far_from_all(sp.global_position, _places(living_players), sp.reach_m):
			continue
		if sp.hide_from_m > 0.0 and not any_active and _seen_from(sp.global_position, sp.hide_from_m, roamers, get_world_3d().direct_space_state):
			if GameState.map_id == &"map00_crossroads":
				_watched_marker = true
			continue
		var w: float = 4.0 if player_zones.has(sp.zone_id) else 1.0
		w *= float(_boost.get(sp.zone_id, 1.0))
		var win: Barricade = sp.window()
		if win != null and win.occupant != null:
			w *= 0.5
		candidates.append(sp)
		weights.append(w)
		total += w
	if candidates.is_empty():
		return null
	# Draw without replacement. The normal case tests one candidate,
	# instead of raycasting each active marker for every player.
	while not candidates.is_empty():
		var roll := _rng.randf() * total
		var idx := 0
		while idx < candidates.size()-1 and roll > weights[idx]:
			roll -= weights[idx]
			idx += 1
		var picked := candidates[idx]
		if not _spawn_seen(picked.global_position,living_players):
			return picked
		_watched_marker = true
		total -= weights[idx]
		candidates.remove_at(idx)
		weights.remove_at(idx)
	return null


static func _places(who: Array) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Node3D in who:
		out.append(p.global_position)
	return out


static func opening_variants() -> Dictionary:
	var early := variant_table().duplicate()
	# The second wave can draw from the Returned independently of the
	# ordinary Ganger kit weights. Never merge into the live spawn table.
	if soviet_share(String(GameState.map_id), 2, 0.0) > 0.0:
		var risen: Dictionary = GLData.table("enemies").get("soviet_risen", {})
		early.merge(risen.get("kits", RisenColumn.DEFAULT_KITS))
	return early


## The Gänger outfit kits this map spawns: enemies.json ganger.variants_by_map[map] over the default variants
## (MZ: Crossroads villagers and soldiers, Kaltenbrunn miners / lab staff / technicians, Totenhafen sailors and
## dockworkers; `laborer` is retired).
static func variant_table() -> Dictionary:
	var g: Dictionary = GLData.table("enemies")["enemies"]["ganger"]
	var by_map: Dictionary = g.get("variants_by_map", {})
	if by_map.has(String(GameState.map_id)):
		return by_map[String(GameState.map_id)]
	return g["variants"]


## UPDATE 11 (T-192): the share of plain Gänger spawns that are Soviet risen on `map_id` at `round_number` for a spawn
## at height `y` (enemies.json soviet_risen.maps; 0 off the listed maps, before from_round, below min_y). Pure.
static func soviet_share(map_id: String, round_number: int, y: float, cfg: Dictionary = {}) -> float:
	var c: Dictionary = cfg if not cfg.is_empty() else (GLData.table("enemies") as Dictionary).get("soviet_risen", {})
	var m: Dictionary = (c.get("maps", {}) as Dictionary).get(map_id, {})
	if m.is_empty() or round_number < int(m.get("from_round", 1)) or y < float(m.get("min_y", -INF)):
		return 0.0
	return clampf(float(m.get("share", 0.0)), 0.0, 1.0)


## T-192: `variant` swapped for a Soviet kit with this map's share (the director's own rng, so a seed replays).
func _maybe_soviet(variant: String, at: Vector3) -> String:
	var sh: float = soviet_share(String(GameState.map_id), RoundManager.current_round, at.y)
	if sh <= 0.0 or _rng.randf() >= sh:
		return variant
	var kits: Dictionary = ((GLData.table("enemies") as Dictionary).get("soviet_risen", {}) as Dictionary).get("kits", RisenColumn.DEFAULT_KITS)
	return RisenColumn.pick_kit(kits, _rng.randf())


## UPDATE 11 (T-192, Hard Truth): a bled-out teammate's body as a zombie lying still at `at` (facing `yaw`), outside the
## round queue like rise_at (it must die before the round can end) and in the pool like any zombie. It stays dormant
## until the caller wakes it (Zombie.wake_from_dormant). null on a client or with the pool empty.
func rise_dormant(at: Vector3, variant: String, yaw: float = 0.0) -> Zombie:
	if puppet_mode or _free.is_empty():
		return null
	var spec: Dictionary = RoundManager.take_extra_spawn()
	spec["variant"] = variant
	spec["tier"] = &"shamble"
	var z: Zombie = _activate_at(spec, _snap(at))
	if z == null:
		RoundManager.alive = maxi(0, RoundManager.alive - 1)
		return null
	z.rotation.y = yaw
	z.lie_dormant()
	return z


## Kits to build up front: the map's Gänger kits plus the specials that share the body.
static func map_kits() -> PackedStringArray:
	var out: PackedStringArray = []
	for k: Variant in variant_table().keys():
		out.append(str(k))
	if soviet_share(String(GameState.map_id), 99, 0.0) > 0.0:
		for sk: String in ZombieBody.SOVIET_KITS:   # T-192: the Returned on this map
			if not out.has(sk):
				out.append(sk)
	for extra: String in ["bellringer", "nurse"]:
		if not out.has(extra):
			out.append(extra)
	return out


## Free pool slots (corpses hurry their dissolve when this runs low, Zombie._update_dead).
func free_count() -> int:
	return _free.size()


func _pick_variant() -> String:
	var v: Dictionary = variant_table()
	var roll: float = _rng.randf()
	for key: Variant in v.keys():
		roll -= float(v[key])
		if roll <= 0.0:
			return str(key)
	return "soldier"


func _any_player() -> Player:
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		if n is Player:
			return n as Player
	return null


## The last zombie of a round speeds up after a while so players can't stall forever (crawlers excepted).
func _update_last_zombie(delta: float) -> void:
	if RoundManager.remaining() != 1:
		_last_t = 0.0
		return
	_last_t += delta
	if _last_t >= float(GLData.table("enemies")["enemies"]["ganger"]["last_zombie_seconds"]):
		for z: Zombie in active_zombies():
			z.is_last = true


## Co-op client: a boss puppet the host announced (pooled ganger puppets are already in _pool).
## T-601: which body a network puppet needs (NetMatch's spawn event): the horde's, or one of the special ones.
static func kind_class_of(z: Zombie) -> int:
	if z is Foreman:
		return 1
	if z is Screamer:
		return 2
	if z is ZombieDog:
		return 3
	if z is HoundBoss:
		return 4
	if z is CousinHammer:
		return 5
	if z is CousinReach:
		return 6
	if z is CousinAlix:
		return 7
	if z is Koloss:
		return 8
	if z is Paul:
		return 9
	if z is TestPilot:
		return 10
	if z is HorseBoss:
		return 11 if (z as HorseBoss).boss_key != "totenross_fuhrmann" else 12
	if z is MoonBoss:   # T-625
		return 13 if z is FirstMan else (14 if z is Weaver else 15)
	return 0


func make_puppet_extra(kind_class: int) -> Zombie:
	var z: Zombie
	match kind_class:
		1:
			z = Foreman.new()
		2:
			z = Screamer.new()
		3:
			z = ZombieDog.new()
		4:
			z = HoundBoss.new()
		5:
			z = CousinHammer.new()
		6:
			z = CousinReach.new()
		7:
			z = CousinAlix.new()
		8:
			z = Koloss.new()
		9:
			z = Paul.new()
		10:
			z = TestPilot.new()
		11, 12:
			var hb: HorseBoss = HorseBoss.new()
			hb.boss_key = "totenross" if kind_class == 11 else "totenross_fuhrmann"
			z = hb
		13:
			z = FirstMan.new()
		14:
			z = Weaver.new()
		15:
			z = TideKing.new()
		_:
			z = Zombie.new()
	z.director = self
	add_child(z)
	z.make_puppet()
	return z


func on_zombie_returned(z: Zombie) -> void:
	if puppet_mode and z.net_id >= NetMatch.EXTRA_ID_BASE:
		z.queue_free()
		return
	if z is ZombieDog:
		if not _kennel.has(z):
			_kennel.append(z)
		return
	if _extras.has(z):
		_extras.erase(z)
		z.queue_free()
		return
	if not _free.has(z):
		_free.append(z)


func _pool_exit(z: Zombie) -> void:
	_free.erase(z)
	# Keep the net id (the index in _pool) stable even after unexpected deletion.
	if is_inside_tree():
		_replace_slot.call_deferred(z.net_id)


func _replace_slot(index: int) -> void:
	if not is_inside_tree() or index < 0 or index >= _pool.size():
		return
	var z := Zombie.new()
	z.director = self
	z.net_id = index
	add_child(z)
	if puppet_mode:
		z.make_puppet()
	z.tree_exiting.connect(_pool_exit.bind(z))
	_pool[index] = z
	_free.append(z)


static func _living(z: Zombie) -> bool:
	return is_instance_valid(z) and z.is_inside_tree() and not z.is_queued_for_deletion() and z.is_active() and z.hp > 0.0


func living_count() -> int:
	var n := 0
	for z: Zombie in _pool:
		if _living(z):
			n += 1
	for z: Zombie in _extras:
		if _living(z):
			n += 1
	return n


func active_zombies() -> Array[Zombie]:
	var out: Array[Zombie] = []
	for z: Zombie in _pool:
		if _living(z):
			out.append(z)
	for x: Zombie in _extras:
		if _living(x):
			out.append(x)
	return out


func kill_all(silent: bool = true) -> void:
	for z: Zombie in active_zombies():
		if silent:
			z.kill_silently()
		else:
			z.take_damage(z.hp + 1.0, &"torso", &"none", 1, &"explosive")


# ---------------------------------------------------------------- hooks for world events (M3)

func _current_boost() -> float:
	var best: float = 1.0
	for pz: Variant in _player_zones().keys():
		best = maxf(best, float(_boost.get(pz, 1.0)))
	return best


## Pylon holdouts: multiply the spawn rate in a zone (1.0 = normal).
func set_spawn_boost(zone: StringName, mult: float) -> void:
	if mult <= 1.0:
		_boost.erase(zone)
	else:
		_boost[zone] = mult


## Adds temporary ground spawn points (e.g. around a pylon ring). Remove them with the same key.
func add_temp_spawns(key: StringName, points: Array, zone: StringName) -> void:
	remove_temp_spawns(key)
	var list: Array = []
	for p: Variant in points:
		var sp: ZombieSpawn = ZombieSpawn.new()
		sp.zone_id = zone
		sp.kind = &"ground"
		sp.name = "Temp_%s_%d" % [key, list.size()]
		add_child(sp)
		sp.global_position = p as Vector3
		list.append(sp)
	_temp_spawns[key] = list


func remove_temp_spawns(key: StringName) -> void:
	for sp: Variant in _temp_spawns.get(key, []):
		if is_instance_valid(sp):
			(sp as Node).queue_free()
	_temp_spawns.erase(key)


# ---------------------------------------------------------------- relief squads (T-142, contract C5)

## The active-actor cap left for zombies with `soldiers` relief-squad soldiers alive (rounds.json max_active counts
## every actor): max_active - soldiers, never below 0.
static func budget_for(max_active: int, soldiers: int) -> int:
	return maxi(0, max_active - maxi(0, soldiers))


## How many zombies may be active now (the round's spawning stops at it; the queue waits, it is never cut).
func actor_budget() -> int:
	return budget_for(RoundManager.max_active(), soldiers_alive)


func set_soldiers_alive(n: int) -> void:
	soldiers_alive = maxi(0, n)
	RoundManager.actor_reserve = soldiers_alive


## A dead soldier gets up (the Marke at work, or the substrate near the squad maps; CANON 2.2): a pooled zombie at
## `at` in the soldier's clothes (`kit`: a SoldierKits tag, or a plain zombie kit), outside the round queue (it adds
## one to the alive count, like a power-on burst) so it must die before the round can end, and it fills an active
## slot like any zombie. It gets up off the floor over `getup_s`. null on a client or with the pool empty.
func rise_at(at: Vector3, kit: String, getup_s: float = 2.2) -> Zombie:
	if puppet_mode or _free.is_empty():
		return null
	var spec: Dictionary = RoundManager.take_extra_spawn()
	spec["variant"] = SoldierKits.zombie_variant(kit)
	var z: Zombie = _activate_at(spec, _snap(at))
	if z == null:
		RoundManager.alive = maxi(0, RoundManager.alive - 1)
		return null
	if SoldierKits.is_tag(kit):
		SoldierKits.dress_risen(z, kit)
	z.rise_from_floor(getup_s)
	return z


## Activates a zombie whose round slot was already taken off the queue (RoundManager.take_spawn) at `at`: it
## emerges there, and the caller may change its state next (Map 0's opening: the attackers in the snow, the
## patrons rising where they fell; T-072). null when the pool is empty (the caller gives the slot back).
func activate_reserved(spec: Dictionary, at: Vector3) -> Zombie:
	if puppet_mode:
		return null
	if not spec.has("variant"):
		spec["variant"] = _pick_variant()
	return _activate_at(spec, _snap(at))


## Spawns extra zombies at given points right away. They don't count toward the round total
## (power-on burst), but they must still die before the round can end.
func spawn_burst(points: Array, count: int) -> int:
	var made: int = 0
	for i: int in count:
		if _free.is_empty() or points.is_empty():
			break
		var sp: ZombieSpawn = ZombieSpawn.new()
		sp.kind = &"ground"
		add_child(sp)
		sp.global_position = points[i % points.size()] as Vector3
		sp.global_position = _scatter(sp.global_position, i)
		var spec: Dictionary = RoundManager.take_extra_spawn()
		spec["variant"] = _maybe_soviet(_pick_variant(), sp.global_position)   # T-192
		_free.pop_back().activate(spec, sp, _any_player())
		sp.queue_free()
		made += 1
	return made


## Dev / captures / smokes (T-268): puts `count` zombies on the ladder `link_name` (a climb link with a line under the
## map's ClimbLinks) at once, `gap_s` seconds of climbing apart, as if each had reached its foot. Returns them.
func debug_ladder(link_name: String, count: int = 1, gap_s: float = 1.6) -> Array[Zombie]:
	var out: Array[Zombie] = []
	var link: NavigationLink3D = get_parent().get_node_or_null("ClimbLinks/" + link_name) as NavigationLink3D
	if link == null or not link.has_meta(ClimbLink.LINE):
		return out
	var before: Array[Zombie] = active_zombies()
	spawn_burst([link.global_transform * link.start_position], count)
	for z: Zombie in active_zombies():
		if before.has(z):
			continue
		z._enter(Zombie.State.CHASE)
		z._ladder_begin(link, link.global_transform * link.start_position, link.global_transform * link.end_position, false)
		z._state_t = Zombie.LADDER_MOUNT_S + gap_s * float(out.size())
		out.append(z)
	return out


## Dev console: spawn `count` of a kind near the player (bosses included). Ignores the round queue.
func debug_spawn_kind(enemy_id: StringName, count: int) -> int:
	if enemy_id == &"ganger":
		debug_spawn(count)
		return count
	var pts: Array = []
	for i: int in count:
		var pt: Vector3 = _portal_point()
		if pt != Vector3.INF:
			pts.append(pt)
	return spawn_special(enemy_id, count, pts)


## Dev console: force-spawn n zombies at the nearest active spawn (ignores the round queue).
func debug_spawn(count: int) -> void:
	for i: int in count:
		var sp: ZombieSpawn = _choose_spawn()
		if sp == null or _free.is_empty():
			return
		RoundManager.to_spawn += 1
		var spec: Dictionary = RoundManager.take_spawn()
		spec["variant"] = _pick_variant()
		_free.pop_back().activate(spec, sp, _any_player())
