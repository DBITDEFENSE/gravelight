class_name JetpackZombies
extends Node3D
## T-295: the Duesenlaeufer, a dead man in a field-built rocket pack (the owner: "ZOMBIES THAT HAVE JETPACKS AND THAT
## WILL HIT A QUICK JUMP AND SLAM ON OR NEAR THE PLAYER, MAKE A NEW MODEL FOR THEM, THEY CAN'T USE JETPACK IN DOORS").
## Data: data/gravelight/enemies.json "duesenlaeufer" (every number; its _doc). Model: assets/ours/world/jetpack
## (tools_src/blender/world/jetpack.py). Sounds: gravelight/tools_src/gen_audio_duesen.py.
##
## Not a pooled kind (GroomController's pattern): on the listed maps the host tags Gangers as they spawn, from
## from_round, by chance, capped, straps the pack to the Chest bone and drives the hop:
##   GROUND  chasing as any Ganger; every think it asks can_jump (outdoors, in the range band, a landing on the navmesh
##           in an open zone, no roof over the take-off or the landing, a clear arc)
##   WINDUP  held still for windup_s, facing the landing: thrusters flare, the whine, a ring on the landing
##   AIR     an external push on the ballistic arc to the landing; any hit fails the pack (CRASH: it dies, a small
##           blast that hurts only the dead)
##   SLAM    on landing: damage and knockback to every survivor within slam_radius_m, dirt, a scorch, the slam
##           then recover_s standing and cooldown_s before it may jump again
## Co-op: the host decides everything; the clients' puppets get the pack and the flames, the ring, the slam and the
## crash through NetMatch.zombie_event(z, "fx", ["jetpack", what, ...]) (Zombie.puppet_fx -> JetpackZombies.on_fx;
## a late joiner gets "on" with the zombie's spawn). The slam's damage and knockback reach a client's player through
## Player.take_hit / apply_knockback, which forward to the owner.

const NODE_NAME: String = "JetpackZombies"
const GROUP: StringName = &"jetpack_zombies"
const PACK_FOLDER: String = "jetpack"
const MASK_ARC: int = Zombie.LAYER_WORLD | Zombie.LAYER_DOOR
const FLAME_LEN: float = 0.55
const MOVED_M: float = 0.5   # moved further than this during the tell: the planned arc no longer holds

enum S { GROUND, WINDUP, AIR, RECOVER }

var cfg: Dictionary = {}
var host: bool = true
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
## Zombie -> {life, s, t, cd, land, v, air, by, pack, ring, thrust}
var packs: Dictionary = {}
var counts: Dictionary = {"tagged": 0, "jumps": 0, "slams": 0, "crashes": 0, "refused_roof": 0, "refused_arc": 0}
var _think_t: float = 0.0
var last_refusal: String = ""   # why the last plan was refused (target, airborne, range, landing, height, roof, arc)


# ================================================================== pure rules (static: the tests call them)

## The table row (enemies.json "duesenlaeufer").
static func table() -> Dictionary:
	return (GLData.table("enemies")["enemies"] as Dictionary).get("duesenlaeufer", {})


## How many may be about at once on round `r`.
static func cap_for(c: Dictionary, r: int) -> int:
	if r < int(c.get("from_round", 8)):
		return 0
	var extra: int = (r - int(c.get("from_round", 8))) / maxi(1, int(c.get("extra_every", 6)))
	return mini(int(c.get("max_active", 1)) + extra, int(c.get("max_active_cap", 3)))


## Seconds in the air for a hop of `dist` m (flat).
static func air_seconds(c: Dictionary, dist: float) -> float:
	return clampf(float(c.get("air_min_s", 0.7)) + dist * float(c.get("air_per_m", 0.035)), float(c.get("air_min_s", 0.7)),
		float(c.get("air_max_s", 1.05)))


## The launch velocity that lands a body thrown from `from` at `to` after `air_s` seconds under gravity `g`.
static func arc_velocity(from: Vector3, to: Vector3, air_s: float, g: float) -> Vector3:
	var t: float = maxf(0.2, air_s)
	var d: Vector3 = to - from
	return Vector3(d.x / t, (d.y + 0.5 * g * t * t) / t, d.z / t)


## Where that body is `t` s after the launch.
static func arc_point(from: Vector3, v: Vector3, g: float, t: float) -> Vector3:
	return from + Vector3(v.x * t, v.y * t - 0.5 * g * t * t, v.z * t)


## The arc's highest point above the take-off.
static func apex_height(v: Vector3, g: float) -> float:
	return maxf(0.0, v.y * v.y / (2.0 * g)) if v.y > 0.0 else 0.0


## The slam's damage on round `r` at `d` m from the centre (0 outside slam_radius_m).
static func slam_damage(c: Dictionary, r: int, d: float) -> float:
	var radius: float = float(c.get("slam_radius_m", 2.6))
	if d > radius:
		return 0.0
	var full: float = minf(float(c.get("slam_damage", 30)) + float(c.get("slam_damage_per_round", 2.0)) * float(r), float(c.get("slam_damage_max", 70)))
	return full * lerpf(1.0, float(c.get("edge_mult", 0.4)), clampf(d / radius, 0.0, 1.0))


## A roof (world or door) within `up_m` over `at` (checked from 1 m up): indoors, or under a canopy or a gallery.
static func covered(space: PhysicsDirectSpaceState3D, at: Vector3, up_m: float) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(at + Vector3.UP * 1.0, at + Vector3.UP * (1.0 + up_m), MASK_ARC)
	return not space.intersect_ray(q).is_empty()


## Nothing solid along the arc at the body's knees and head (sampled in `steps` straight pieces).
static func arc_clear(space: PhysicsDirectSpaceState3D, from: Vector3, v: Vector3, g: float, air_s: float, steps: int = 10) -> bool:
	for h: float in [0.5, 1.7]:
		var prev: Vector3 = from + Vector3.UP * h
		for i: int in range(1, steps + 1):
			var t: float = air_s * float(i) / float(steps)
			var p: Vector3 = arc_point(from, v, g, t) + Vector3.UP * h
			if i == steps:
				p = p + Vector3.UP * 0.1   # (the last piece ends over the landing, not in the floor)
			var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(prev, p, MASK_ARC)
			if not space.intersect_ray(q).is_empty():
				return false
			prev = p
	return true


# ================================================================== attach

static func attach(map_root: Node) -> JetpackZombies:
	if map_root == null:
		return null
	var old: Node = map_root.get_node_or_null(NODE_NAME)
	if old is JetpackZombies:
		return old as JetpackZombies
	var c: Dictionary = table()
	var id: String = str(map_root.get("map_id")) if map_root.get("map_id") != null else ""
	if c.is_empty() or not (c.get("maps", []) as Array).has(id):
		return null
	var j: JetpackZombies = JetpackZombies.new()
	j.name = NODE_NAME
	j.cfg = c
	map_root.add_child(j)
	return j


func _ready() -> void:
	add_to_group(GROUP)
	if cfg.is_empty():
		cfg = table()
	host = Net.is_authority()
	_rng.randomize()
	if host:
		GLBus.enemy_spawned.connect(_on_enemy_spawned)
	else:
		GLBus.enemy_spawned.connect(_on_puppet_spawned)   # a puppet's new life: its last life's pack comes off


static func of(tree: SceneTree) -> JetpackZombies:
	return tree.get_first_node_in_group(GROUP) as JetpackZombies if tree != null else null


## The live Duesenlaeufer (a corpse still wearing its pack does not hold a place under the cap).
func active_count() -> int:
	var n: int = 0
	for z: Variant in packs.keys():
		var zz: Zombie = z as Zombie
		if _valid(zz) and zz.is_active():
			n += 1
	return n


func is_tagged(z: Zombie) -> bool:
	return packs.has(z) and _valid(z)


func state_of(z: Zombie) -> int:
	return int((packs[z] as Dictionary)["s"]) if packs.has(z) else -1


# ================================================================== the spawn hook

func _on_enemy_spawned(enemy_id: StringName, node_id: int) -> void:
	if not host or enemy_id != &"ganger":
		return
	var z: Zombie = instance_from_id(node_id) as Zombie
	if z == null or z.puppet or z is HomageBoss or z is Foreman or z is Screamer:
		return
	if packs.has(z):
		if _valid(z) and int((packs[z] as Dictionary)["life"]) == int(z.get("_life")):
			return
		_untag(z)   # a pooled body reborn before the next tick: its last life's entry goes, this life may be tagged
	if z.has_meta("groom") or str(z.get_meta("person", "")) != "" or z.is_crawler:
		return   # (another system's kind, a risen person, a crawler)
	if active_count() >= cap_for(cfg, RoundManager.current_round):
		return
	if _rng.randf() >= float(cfg.get("chance", 0.12)):
		return
	make(z)


## Straps the pack on a live Ganger and makes it a Duesenlaeufer (the spawn hook, the console, the tests).
func make(z: Zombie) -> void:
	if z == null or not is_instance_valid(z) or packs.has(z):
		return
	var hm: float = float(cfg.get("health_mult", 1.4))
	z.max_hp *= hm
	z.hp = z.max_hp
	z.set_meta("jetpack", true)
	var d: Dictionary = {"life": int(z.get("_life")), "s": S.GROUND, "t": 0.0, "cd": float(cfg.get("first_jump_s", 2.5)),
		"land": Vector3.ZERO, "v": Vector3.ZERO, "air": 0.0, "by": 0, "pack": attach_pack(z), "ring": null, "thrust": 0.0}
	packs[z] = d
	counts["tagged"] = int(counts["tagged"]) + 1
	if not z.damaged.is_connected(_on_damaged.bind(z)):
		z.damaged.connect(_on_damaged.bind(z))
	if Net.session != null and Net.is_host() and z.net_id >= 0 and (Net.session.get("_zknown") as Dictionary).get(z.net_id) == z:
		_fx(z, ["on"])   # (the clients already have this zombie; otherwise NetMatch._send_spawn sends "on" after its spawn)


func _untag(z: Zombie) -> void:
	var d: Dictionary = packs.get(z, {})
	packs.erase(z)
	if z == null or not is_instance_valid(z):
		_free_parts(d)
		return
	if z.damaged.is_connected(_on_damaged.bind(z)):
		z.damaged.disconnect(_on_damaged.bind(z))
	z.remove_meta("jetpack")
	_free_parts(d)


static func _free_parts(d: Dictionary) -> void:
	for k: String in ["pack", "ring"]:
		var n: Node = (d.get(k) if is_instance_valid(d.get(k)) else null) as Node
		if n != null and is_instance_valid(n):
			n.queue_free()


func _valid(z: Zombie) -> bool:
	if z == null or not is_instance_valid(z):
		return false
	var d: Dictionary = packs.get(z, {})
	return not d.is_empty() and int(d["life"]) == int(z.get("_life")) and z.state != Zombie.State.INACTIVE


# ================================================================== the pack's look (every peer)

## The pack on the zombie's Chest bone (Spine without one), sat on the middle of its back at chest height in the rest
## pose; the model's own art (assets/ours/world/jetpack) or a greybox stand-in. The flames hang at its nozzles.
static func attach_pack(z: Zombie) -> Node3D:
	var pack: Node3D = Node3D.new()
	pack.name = "JetpackRig"
	var art: Node3D = WorldArt.instance(PACK_FOLDER)
	if art == null:
		art = _greybox()
	pack.add_child(art)
	var flames: Array[MeshInstance3D] = []
	for nz: String in ["NozzleL", "NozzleR"]:
		var anchor: Node3D = WorldArt.part(art, nz)
		var host_n: Node3D = anchor if anchor != null else art
		var f: MeshInstance3D = _flame()
		if anchor == null:
			f.position = Vector3(-0.09 if nz == "NozzleL" else 0.09, -0.43, 0.115)
		host_n.add_child(f)
		flames.append(f)
	pack.set_meta("flames", flames)
	var l: OmniLight3D = OmniLight3D.new()
	l.name = "ThrustLight"
	l.light_color = Color(1.0, 0.55, 0.2)
	l.light_energy = 0.0
	l.omni_range = 4.0
	l.shadow_enabled = false
	l.position = Vector3(0, -0.6, 0.12)
	l.visible = false
	pack.add_child(l)
	var bone: BoneAttachment3D = z.bone_attachment("Chest")
	if bone == null:
		bone = z.bone_attachment("Spine")
	if bone == null:
		z.add_child(pack)
		pack.position = Vector3(0, 1.3, 0.17)
		return pack
	bone.add_child(pack)
	pack.transform = _bone_local(z, bone)
	return pack


## The pack's transform under `bone`: in the skeleton's rest pose it sits straight (the zombie's basis) on the back,
## at the bone's height, 0.16 m behind the bone (the zombie faces -Z, so behind is +Z).
static func _bone_local(z: Zombie, bone: BoneAttachment3D) -> Transform3D:
	var skel: Skeleton3D = bone.get_parent() as Skeleton3D
	var idx: int = skel.find_bone(bone.bone_name) if skel != null else -1
	if skel == null or idx < 0:
		return Transform3D(Basis(), Vector3(0, 0.05, 0.16))
	var rest: Transform3D = skel.get_bone_global_rest(idx)                        # bone in skeleton space
	var root_from_skel: Transform3D = z.global_transform.affine_inverse() * skel.global_transform
	var bone_root: Transform3D = root_from_skel * rest                             # bone in the zombie's frame
	var want_root: Transform3D = Transform3D(Basis(), Vector3(0.0, bone_root.origin.y + 0.02, bone_root.origin.z + 0.16))
	return bone_root.affine_inverse() * want_root


static func _greybox() -> Node3D:
	var g: Node3D = Node3D.new()
	g.name = "Greybox"
	var od: Material = Interactable.greybox_mat(Color(0.27, 0.29, 0.18))
	for sx: float in [-0.09, 0.09]:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var cm: CylinderMesh = CylinderMesh.new()
		cm.top_radius = 0.068
		cm.bottom_radius = 0.068
		cm.height = 0.5
		mi.mesh = cm
		mi.material_override = od
		mi.position = Vector3(sx, 0.0, 0.115)
		g.add_child(mi)
	Interactable.add_box(g, Vector3(0.32, 0.46, 0.03), Vector3(0, 0, 0.015), Interactable.greybox_mat(Color(0.3, 0.3, 0.3)))
	return g


static func _flame() -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Flame"
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 0.05
	cm.bottom_radius = 0.004
	cm.height = FLAME_LEN
	cm.radial_segments = 8
	cm.rings = 1
	mi.mesh = cm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.62, 0.25, 0.85)
	m.emission_enabled = true
	m.emission = Color(1.0, 0.5, 0.15)
	m.emission_energy_multiplier = 3.0
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position = Vector3(0, -FLAME_LEN * 0.5, 0)
	mi.visible = false
	return mi


## The flames' and the light's strength (0 out, ~0.35 the flare, 1 the burn), flickering.
static func set_thrust(pack: Node3D, k: float) -> void:
	if pack == null or not is_instance_valid(pack):
		return
	var on: bool = k > 0.01
	for f: Variant in (pack.get_meta("flames", []) as Array):
		var mi: MeshInstance3D = (f if is_instance_valid(f) else null) as MeshInstance3D
		if mi == null or not is_instance_valid(mi):
			continue
		mi.visible = on
		if on:
			var s: float = k * randf_range(0.8, 1.15)
			mi.scale = Vector3(0.6 + 0.4 * k, s, 0.6 + 0.4 * k)
			mi.position = Vector3(0, -FLAME_LEN * 0.5 * s, 0)
	var l: OmniLight3D = pack.get_node_or_null("ThrustLight") as OmniLight3D
	if l != null:
		l.visible = on
		l.light_energy = 2.2 * k * randf_range(0.85, 1.1)


## The landing ring: an orange ring on the ground the size of the slam, pulsing until the zombie lands.
static func make_ring(parent: Node, at: Vector3, radius: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "JetpackRing"
	var tm: TorusMesh = TorusMesh.new()
	tm.inner_radius = radius - 0.12
	tm.outer_radius = radius
	tm.rings = 32
	tm.ring_segments = 4
	mi.mesh = tm
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.albedo_color = Color(1.0, 0.45, 0.12, 0.8)
	m.no_depth_test = false
	mi.material_override = m
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.scale = Vector3(1.0, 0.15, 1.0)
	parent.add_child(mi)
	mi.top_level = true
	mi.global_position = at + Vector3.UP * 0.06
	return mi


# ================================================================== the brain (host)

func _physics_process(delta: float) -> void:
	_think_t -= delta
	var think: bool = _think_t <= 0.0
	if think:
		_think_t = 0.15
	for zv: Variant in packs.keys():
		var z: Zombie = zv as Zombie
		if not _valid(z):
			_untag(z)
			continue
		var d: Dictionary = packs[z]
		_tick_look(d, delta)
		if not host or z.puppet:
			continue
		if not z.is_active():
			if int(d["s"]) == S.AIR:
				_crash_look(z, d, int(d.get("by", 0)))   # killed outright in the air: the pack still goes up
			_end_flight(z, d)
			if z.state == Zombie.State.DEAD and not bool(d.get("paid", false)):
				_pay(z, d)
			continue
		tick_one(z, d, delta, think)


func _tick_look(d: Dictionary, delta: float) -> void:
	var want: float = 0.0
	match int(d["s"]):
		S.WINDUP:
			want = 0.35
		S.AIR:
			want = 1.0
	d["thrust"] = move_toward(float(d["thrust"]), want, delta * 6.0)
	set_thrust(d.get("pack") as Node3D, float(d["thrust"]))
	var ring: MeshInstance3D = (d.get("ring") if is_instance_valid(d.get("ring")) else null) as MeshInstance3D
	if ring != null and is_instance_valid(ring):
		var k: float = 1.0 + 0.08 * sin(float(Time.get_ticks_msec()) * 0.02)
		ring.scale = Vector3(k, 0.15, k)


## One zombie's step (the tests call it with think = true).
func tick_one(z: Zombie, d: Dictionary, delta: float, think: bool) -> void:
	d["t"] = float(d["t"]) + delta
	match int(d["s"]):
		S.GROUND:
			d["cd"] = float(d["cd"]) - delta
			if think and float(d["cd"]) <= 0.0 and z.state == Zombie.State.CHASE and not z.is_pushed():
				var plan: Dictionary = can_jump(z, z.target)
				if not plan.is_empty():
					start_windup(z, d, plan)
		S.WINDUP:
			var to: Vector3 = d["land"]
			var fd: Vector3 = to - z.global_position
			if Vector2(fd.x, fd.z).length() > 0.1:
				z.rotation.y = atan2(-fd.x, -fd.z)
			if float(d["t"]) >= float(cfg.get("windup_s", 0.75)):
				launch(z, d)
		S.AIR:
			if d.has("crash_by"):
				crash(z, d, int(d["crash_by"]))
				return
			if float(d["t"]) > 0.2 and (z.is_on_floor() or float(d["t"]) > float(d["air"]) + 0.8):
				slam(z, d)
		S.RECOVER:
			if float(d["t"]) >= float(cfg.get("recover_s", 0.6)):
				d["s"] = S.GROUND
				d["t"] = 0.0


## A hop's plan from where `z` stands at `target`: {land, v, air} or {} (refused, the reason counted).
func can_jump(z: Zombie, target: Player) -> Dictionary:
	if target == null or not is_instance_valid(target) or not target.is_alive() or target.carry != null or not target.is_on_floor():
		return _no("target")
	if not z.is_on_floor():
		return _no("airborne")
	return plan_hop(z, target.global_position, target.velocity)


## The hop from where `z` stands at a target at `target_pos` moving at `target_vel` (the brain; the tests call it).
func plan_hop(z: Zombie, target_pos: Vector3, target_vel: Vector3) -> Dictionary:
	var from: Vector3 = z.global_position
	var aim: Vector3 = target_pos + Vector3(target_vel.x, 0.0, target_vel.z) * float(cfg.get("lead_s", 0.35))
	var flat: float = Vector2(aim.x - from.x, aim.z - from.z).length()
	if flat < float(cfg.get("min_m", 4.5)) or flat > float(cfg.get("max_m", 14.0)):
		return _no("range")
	var spread: float = float(cfg.get("land_spread_m", 0.9))
	var a: float = _rng.randf_range(0.0, TAU)
	aim += Vector3(cos(a), 0.0, sin(a)) * _rng.randf_range(0.0, spread)
	var land: Vector3 = landing_spot(z, aim)
	if land == Vector3.INF:
		return _no("landing")
	if absf(land.y - from.y) > float(cfg.get("max_dy_m", 3.0)):
		return _no("height")
	var space: PhysicsDirectSpaceState3D = z.get_world_3d().direct_space_state
	var up: float = float(cfg.get("roof_check_m", 5.0))
	if covered(space, from, up) or covered(space, land, up):
		counts["refused_roof"] = int(counts["refused_roof"]) + 1
		return _no("roof")
	var air: float = air_seconds(cfg, Vector2(land.x - from.x, land.z - from.z).length())
	var g: float = GameState.g_zombie()
	var v: Vector3 = arc_velocity(from, land, air, g)
	if not arc_clear(space, from, v, g, air):
		counts["refused_arc"] = int(counts["refused_arc"]) + 1
		return _no("arc")
	last_refusal = ""
	return {"land": land, "v": v, "air": air}


func _no(why: String) -> Dictionary:
	last_refusal = why
	return {}


## The floor under `aim`, moved onto the navmesh (its closest point, if within 0.6 m flat and 0.8 m up or down) and in an
## open zone; INF when none.
## (T-292's rule for players holds for the dead too: no hop into a shut zone, onto a roof or off the walkable ground.)
func landing_spot(z: Zombie, aim: Vector3) -> Vector3:
	var space: PhysicsDirectSpaceState3D = z.get_world_3d().direct_space_state
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(aim + Vector3.UP * 2.5, aim + Vector3.DOWN * 3.0, Zombie.LAYER_WORLD)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return Vector3.INF
	var floor_p: Vector3 = hit["position"]
	var nav: RID = z.get_world_3d().navigation_map
	if nav.is_valid() and NavigationServer3D.map_get_iteration_id(nav) > 0 and not NavigationServer3D.map_get_regions(nav).is_empty():
		var c: Vector3 = NavigationServer3D.map_get_closest_point(nav, floor_p)
		if Vector2(c.x - floor_p.x, c.z - floor_p.z).length() > 0.6 or absf(c.y - floor_p.y) > 0.8:
			return Vector3.INF
		# on the navmesh itself (not just near its edge): the closest point, set on the floor under it
		var q2: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(c.x, floor_p.y + 1.0, c.z), Vector3(c.x, floor_p.y - 1.0, c.z), Zombie.LAYER_WORLD)
		var hit2: Dictionary = space.intersect_ray(q2)
		if hit2.is_empty():
			return Vector3.INF
		floor_p = hit2["position"]
	var zone: StringName = ZoneVolume.zone_at(get_tree(), floor_p + Vector3.UP * 0.2)
	if zone == &"" or not GameState.is_zone_open(zone):
		return Vector3.INF
	return floor_p


func start_windup(z: Zombie, d: Dictionary, plan: Dictionary) -> void:
	d["s"] = S.WINDUP
	d["t"] = 0.0
	d["land"] = plan["land"]
	d["v"] = plan["v"]
	d["air"] = plan["air"]
	d["from"] = z.global_position
	z.external_push(Vector3.ZERO, float(cfg.get("windup_s", 0.75)) + 0.1)
	_set_ring(d, z, plan["land"] as Vector3)
	AudioDirector.play_3d("duesen_whine", z.global_position + Vector3.UP * 1.2, 0.0)
	_fx(z, ["warn", plan["land"]])


func launch(z: Zombie, d: Dictionary) -> void:
	# The arc was planned from where the tell began: a blast or a shove since then would land it somewhere none of the
	# checks were made for (a roof, a shut zone, off the navmesh). Moved more than MOVED_M: no hop, back to walking.
	if z.global_position.distance_to(d.get("from", z.global_position) as Vector3) > MOVED_M:
		cancel(z, d)
		return
	var v: Vector3 = d["v"]
	var air: float = float(d["air"])
	z.external_push(Vector3(v.x, 0.0, v.z), air + 1.0)
	if not z.is_pushed():
		_end_flight(z, d)   # (it could not be pushed: a state that holds it)
		return
	z.velocity = v   # the lift: Zombie._update_push only applies a push's own lift the tick a state starts
	d["s"] = S.AIR
	d["t"] = 0.0
	d["hp0"] = z.hp
	counts["jumps"] = int(counts["jumps"]) + 1
	AudioDirector.play_3d("duesen_burst", z.global_position + Vector3.UP, 2.0)
	Effects.dirt_burst(z.global_position, "earth", 0.8, Vector3.UP, 12)
	_fx(z, ["fire"])


func slam(z: Zombie, d: Dictionary) -> void:
	if z.is_pushed():
		z.call("_end_push")
	var at: Vector3 = z.global_position
	var r: int = RoundManager.current_round
	var radius: float = float(cfg.get("slam_radius_m", 2.6))
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p: Player = n as Player
		if p == null or not p.is_alive():
			continue
		var off: Vector3 = p.global_position - at
		if absf(off.y) > 2.0:
			continue
		var dist: float = Vector2(off.x, off.z).length()
		var dmg: float = slam_damage(cfg, r, dist)
		if dmg <= 0.0:
			continue
		p.take_hit(dmg, z)
		var dir: Vector3 = Vector3(off.x, 0.0, off.z)
		dir = dir.normalized() if dir.length() > 0.15 else -z.global_basis.z
		p.apply_knockback(dir * float(cfg.get("slam_push", 6.5)) * lerpf(1.0, 0.5, dist / radius))
	counts["slams"] = int(counts["slams"]) + 1
	_slam_look(at, radius)
	d["s"] = S.RECOVER
	d["t"] = 0.0
	d["cd"] = float(cfg.get("cooldown_s", 6.0)) + _rng.randf_range(0.0, float(cfg.get("cooldown_jitter_s", 3.0)))
	_clear_ring(d)
	z.external_push(Vector3.ZERO, float(cfg.get("recover_s", 0.6)))
	_fx(z, ["slam", at])


static func _slam_look(at: Vector3, radius: float) -> void:
	Effects.dirt_burst(at, "earth", 1.3, Vector3.UP, 22)
	Effects.dust_puff(at, "earth", 16)
	Effects.scorch(at, radius * 0.45)
	AudioDirector.play_3d("duesen_slam", at + Vector3.UP * 0.4, 3.0)


## Shot in the air: the bottles fail, it comes down and dies; a small blast that hurts only the dead round it.
func crash(z: Zombie, d: Dictionary, by_player: int) -> void:
	d.erase("crash_by")
	_crash_look(z, d, by_player)
	if z.is_active():
		z.take_damage(z.hp + 1.0, &"torso", &"duesen_crash", by_player, &"explosive", true)


## The failing pack: the sputter, the small blast (the dead round it only: crash_blast has no self damage), once.
func _crash_look(z: Zombie, d: Dictionary, by_player: int) -> void:
	if bool(d.get("crashed", false)):
		return
	d["crashed"] = true
	counts["crashes"] = int(counts["crashes"]) + 1
	_clear_ring(d)
	d["s"] = S.GROUND
	var at: Vector3 = z.global_position
	_fx(z, ["crash", at])
	var blast: Dictionary = (cfg.get("crash_blast", {}) as Dictionary).duplicate()
	if not blast.is_empty():
		Explosion.detonate(self, at + Vector3.UP * 0.8, blast, by_player, &"duesen_crash")
	AudioDirector.play_3d("duesen_sputter", at + Vector3.UP, 2.0)


## The tell is called off (moved during it): walking again, the ring gone, the cooldown before the next try.
func cancel(z: Zombie, d: Dictionary) -> void:
	counts["cancelled"] = int(counts.get("cancelled", 0)) + 1
	_end_flight(z, d)
	d["cd"] = float(cfg.get("cooldown_s", 6.0))
	_fx(z, ["cancel"])


func _end_flight(z: Zombie, d: Dictionary) -> void:
	_clear_ring(d)
	if int(d["s"]) != S.GROUND:
		d["s"] = S.GROUND
		d["t"] = 0.0


func _on_damaged(amount: float, _limb: StringName, by_player: int, kind: StringName, z: Zombie) -> void:
	if not host or not packs.has(z) or amount <= 0.0:
		return
	var d: Dictionary = packs[z]
	if by_player > 0:
		d["by"] = by_player
	if int(d["s"]) == S.AIR and kind != &"world" and z.is_active():
		d["crash_by"] = by_player   # (handled on its next tick: never a kill from inside the hit that is being dealt)


func _pay(z: Zombie, d: Dictionary) -> void:
	d["paid"] = true
	var who: int = int(d.get("by", 0))
	var bonus: int = int(cfg.get("kill_bonus", 0))
	if who > 0 and bonus > 0 and Net.is_authority():
		Economy.award(who, bonus)


func _set_ring(d: Dictionary, z: Zombie, at: Vector3) -> void:
	_clear_ring(d)
	d["ring"] = make_ring(self, at, float(cfg.get("slam_radius_m", 2.6)))


static func _clear_ring(d: Dictionary) -> void:
	var ring: Node = (d.get("ring") if is_instance_valid(d.get("ring")) else null) as Node
	if ring != null and is_instance_valid(ring):
		ring.queue_free()
	d["ring"] = null


# ================================================================== co-op: the clients' puppets

func _fx(z: Zombie, args: Array) -> void:
	if Net.session != null and Net.is_host() and z.net_id >= 0:
		Net.session.zombie_event(z, &"fx", [&"jetpack"] + args)


## After a zombie's spawn went out (NetMatch._send_spawn to every client: peer 0; a late joiner: that peer), its pack
## follows on the same channel, so it lands after the spawn.
static func resync(z: Zombie, peer: int = 0) -> void:
	if z == null or not z.has_meta("jetpack") or z.net_id < 0 or not Net.is_host():
		return
	if peer > 0:
		Net._rpc_zev.rpc_id(peer, z.net_id, &"fx", [&"jetpack", "on"])
	else:
		Net._rpc_zev.rpc(z.net_id, &"fx", [&"jetpack", "on"])


func _on_puppet_spawned(_enemy_id: StringName, node_id: int) -> void:
	var z: Zombie = instance_from_id(node_id) as Zombie
	if z != null and packs.has(z):
		_untag(z)


## Zombie.puppet_fx("jetpack", args): the client's half (the pack, the flames, the ring, the slam's dirt, the crash).
static func on_fx(z: Zombie, args: Array) -> void:
	var j: JetpackZombies = of(z.get_tree())
	if j == null or args.is_empty():
		return
	var what: String = str(args[0])
	if not j.packs.has(z) or int((j.packs[z] as Dictionary)["life"]) != int(z.get("_life")):
		if j.packs.has(z):
			j._untag(z)
		j.packs[z] = {"life": int(z.get("_life")), "s": S.GROUND, "t": 0.0, "cd": 0.0, "land": Vector3.ZERO, "v": Vector3.ZERO,
			"air": 0.0, "by": 0, "pack": attach_pack(z), "ring": null, "thrust": 0.0}
		z.set_meta("jetpack", true)
	var d: Dictionary = j.packs[z]
	match what:
		"warn":
			d["s"] = S.WINDUP
			if args.size() > 1:
				j._set_ring(d, z, args[1] as Vector3)
			AudioDirector.play_3d("duesen_whine", z.global_position + Vector3.UP * 1.2, 0.0)
		"fire":
			d["s"] = S.AIR
			AudioDirector.play_3d("duesen_burst", z.global_position + Vector3.UP, 2.0)
			Effects.dirt_burst(z.global_position, "earth", 0.8, Vector3.UP, 12)
		"slam":
			d["s"] = S.GROUND
			_clear_ring(d)
			if args.size() > 1:
				_slam_look(args[1] as Vector3, float(j.cfg.get("slam_radius_m", 2.6)))
		"cancel":
			d["s"] = S.GROUND
			_clear_ring(d)
		"crash":
			d["s"] = S.GROUND
			_clear_ring(d)
			AudioDirector.play_3d("duesen_sputter", z.global_position + Vector3.UP, 2.0)
