class_name CloseQuarters
extends RefCounted
## UPDATE 25 section 6 (T-355): the knife's lunge plan and target pick, the shove / kick, the dive's knock, the ledge
## rule's map data, the enemy flags (staggered / resisted / immune) and the per-player close-quarters state. Pure
## rules and numbers from data/gravelight/melee.json (Classic; Heavy is the overlay in feel/melee.json, laid in place
## by GLFeel, so every read here is live). The zombie side is Zombie.shove / grab / release / knock_down; the body
## shield's rules are BodyShield; the Player calls in once a tick through close_quarters_tick (player.gd) and the
## WeaponHolder's knife through pick_target / lunge_plan.
##
## Online: the host decides every shove, grab, shield hit and throw. A client's press calls the same functions on its
## puppets, which forward themselves (`Zombie.shove` -> `_rpc_zfx &"shove"`), as the knife's hits do.

const STAGGERED: String = "staggered"
const RESISTED: String = "resisted"
const IMMUNE: String = "immune"
## The meta that holds a player's State (one per Player node, made on first use).
const META: StringName = &"close_quarters"
## A length or a time under this is nothing (a zero test that survives float error).
const EPS: float = 0.0001
## The simulation guard of lunge_covered (a tool loop never runs away).
const MAX_STEPS: int = 10000
## RemoteBody.fire kinds: 5 a shove, 6 a body shield thrown (poses on the other peers, no muzzle flash).
const KIND_SHOVE: int = 5
const KIND_THROW: int = 6


## The per-player close-quarters state (cooldowns, the view nudge of a lunge, the body held), kept as a meta on the
## Player so player.gd carries no fields for it (CONTRACT: T-355 edits only two function bodies there).
class State extends RefCounted:
	var clock: float = 0.0             # seconds of play this player has ticked (cooldowns run on it, not the wall clock)
	var shove_at: float = -1000.0      # clock of the last shove
	var grab_at: float = -1000.0       # clock of the last grab (the shield's cooldown runs from the release)
	var magnet_t: float = -1.0         # seconds into the lunge's view nudge (-1 = none)
	var magnet_s: float = 0.0          # its length
	var magnet_yaw: float = 0.0        # the whole turn (radians), spread over magnet_s on a smoothstep
	var magnet_pitch: float = 0.0
	var held: Zombie = null            # the body held as a shield on this machine (the holder's own copy)
	var throw_latch: bool = false      # the grenade key threw: it does nothing more until it is let go
	var busy_t: float = 0.0            # the shove's action block left (seconds)
	var shield_k: float = 1.0          # the shield's health left, 0..1 (HUD; a client hears it from the host)
	var shoves: int = 0                # shoves made (tools)


static func state_of(p: Object) -> State:
	if p == null:
		return null
	if not p.has_meta(META):
		p.set_meta(META, State.new())
	return p.get_meta(META) as State


static func cfg() -> Dictionary:
	return GLData.table("melee")


static func sec(name: String) -> Dictionary:
	return cfg().get(name, {}) as Dictionary


static func knife() -> Dictionary:
	return sec("knife")


static func shove_cfg() -> Dictionary:
	return sec("shove")


static func ledge_cfg() -> Dictionary:
	return sec("ledge")


static func dive_cfg() -> Dictionary:
	return sec("dive_knock")


# ================================================================== the knife

## The lunge on a fixed physics step `dt` (T-355): x = the timer to give Player._lunge_t, y = the speed. The movement
## code runs the lunge while the timer is above 0 and takes `dt` off it each tick, so this picks a whole number of
## ticks n (the nearest to `seconds`) and a timer half a tick short of n ticks, and the speed covers `distance`
## exactly in n ticks: 2.5 m is 2.5 m at 30, 60 and 144 Hz (before: 2.78 m at 30 Hz, 2.55 m at 144).
static func lunge_plan(distance: float, seconds: float, dt: float) -> Vector2:
	var step: float = maxf(dt, EPS)
	var n: int = maxi(1, roundi(seconds / step))
	return Vector2((float(n) - 0.5) * step, distance / (float(n) * step))


## What the movement code does with a plan (tests): the distance covered with the timer and speed at step `dt`.
static func lunge_covered(plan: Vector2, dt: float) -> float:
	var t: float = plan.x
	var d: float = 0.0
	var guard: int = 0
	while t > 0.0 and guard < MAX_STEPS:
		t -= dt
		d += plan.y * dt
		guard += 1
	return d


## The knife's target (and the shove's and the grab's): the nearest active zombie whose chest is within `max_range`
## of `eye` and inside `cone_deg` (a half-angle) round `fwd`; with `space`, only one with a clear line from the eye
## to the chest (the world layer). A held body is nobody's target.
static func pick_target(zombies: Array, eye: Vector3, fwd: Vector3, max_range: float, cone_deg: float,
		space: PhysicsDirectSpaceState3D = null, exclude: Array[RID] = []) -> Zombie:
	var best: Zombie = null
	var best_d: float = max_range
	var chest: float = float(knife().get("aim_height_m", 1.0))
	var cos_c: float = cos(deg_to_rad(cone_deg))
	for o: Variant in zombies:
		var z: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active() or z.state == Zombie.State.HELD:
			continue
		var aim: Vector3 = z.global_position + Vector3.UP * chest
		var to_z: Vector3 = aim - eye
		var d: float = to_z.length()
		if d >= best_d or d < EPS or fwd.dot(to_z / d) <= cos_c:
			continue
		if space != null and not clear_line(space, eye, aim, exclude):
			continue
		best_d = d
		best = z
	return best


## True when nothing of the world layer lies between `a` and `b`.
static func clear_line(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3, exclude: Array[RID] = []) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(a, b, int(knife().get("los_mask", 1)), exclude)
	return space.intersect_ray(q).is_empty()


## The knife-upgrade hook (melee.json upgrade.order, the lead's call 11): the best melee among `owned`, the one
## latest in the order; "" when none is in it. The bayonet joins only with upgrade.bayonet.enabled (no model yet).
static func best_melee(owned: Array) -> StringName:
	var up: Dictionary = sec("upgrade")
	var order: Array = (up.get("order", []) as Array).duplicate()
	if bool((up.get("bayonet", {}) as Dictionary).get("enabled", false)):
		order.append("bayonet")
	var best: StringName = &""
	for id: Variant in order:
		if owned.has(String(id)) or owned.has(StringName(str(id))):
			best = StringName(str(id))
	return best


## The best melee this player owns: the knife in hand (WeaponHolder.melee_id), and a bayonet when one is switched
## on and the gun in hand has a lug (weapons.json "bayonet_lug").
static func best_melee_for(p: Player) -> StringName:
	if p == null or p.weapons == null:
		return &""
	var owned: Array = [String(p.weapons.melee_id)]
	var w: WeaponInstance = p.weapons.current()
	if w != null and bool(w.data.get("bayonet_lug", false)):
		owned.append("bayonet")
	return best_melee(owned)


## The lunge's view nudge (melee.json knife.magnet): the yaw and pitch from the eye's forward to the target, each
## capped. Pure.
static func magnet_turn(eye_basis: Basis, eye: Vector3, target: Vector3) -> Vector2:
	var mg: Dictionary = knife().get("magnet", {}) as Dictionary
	var to: Vector3 = target - eye
	if to.length_squared() < EPS:
		return Vector2.ZERO
	var local: Vector3 = eye_basis.inverse() * to.normalized()
	var yaw: float = atan2(-local.x, -local.z)
	var pitch: float = atan2(local.y, Vector2(local.x, local.z).length())
	var my: float = deg_to_rad(float(mg.get("max_turn_deg", 10.0)))
	var mp: float = deg_to_rad(float(mg.get("max_pitch_deg", 5.0)))
	return Vector2(clampf(yaw, -my, my), clampf(pitch, -mp, mp))


## The share of a nudge applied by `t` of `s` seconds (a smoothstep): stepping it in any number of ticks adds up to
## the whole turn exactly.
static func magnet_k(t: float, s: float) -> float:
	var k: float = clampf(t / maxf(EPS, s), 0.0, 1.0)
	return smoothstep(0.0, 1.0, k)


# ================================================================== enemy flags

## The flag row's id for this body: a boss's own id, the tagged kinds' tag (they keep enemy_id ganger), else the id.
static func flag_id(z: Zombie) -> String:
	if z == null:
		return "default"
	if z.has_meta("groom"):
		return str(z.get_meta("groom"))
	if z.has_meta("kielholer"):
		var k: String = str(z.get_meta("kielholer"))
		return k if flag_rows().has(k) else "kielholer"
	if z.has_meta("jetpack"):
		return "duesenlaeufer"
	if z.has_meta("bordschuetze"):
		return "bordschuetze"
	if z is ShieldCell:
		return "shield_cell"
	if z is Foreman:
		return "foreman"
	if z is Screamer:
		return "screamer"
	return String(z.enemy_id)


static func flag_rows() -> Dictionary:
	return sec("enemy_flags")


## The row for `id`: its own, else a boss's default (any boss class), else the default.
static func flag_row(id: String, boss: bool = false) -> Dictionary:
	var rows: Dictionary = flag_rows()
	if rows.has(id) and rows[id] is Dictionary:
		return rows[id]
	if boss and rows.has("boss_default"):
		return rows["boss_default"]
	return rows.get("default", {"shove": RESISTED, "shield": false}) as Dictionary


static func is_boss(z: Zombie) -> bool:
	return z is Foreman or z is Screamer or z is HomageBoss or z is ShieldCell


## The shove's answer for this body right now: staggered / resisted / immune. Its type's row, then the states that
## override it: a body on its way in (rising, at or through a window, climbing), held, lifted, knocked down or
## getting up, a dormant Hard Truth body and a scripted one are immune; a crawler is resisted; a Duesenlaeufer or a
## Jumpjockey under its own push (the windup to the landing) is immune.
static func shove_flag(z: Zombie) -> String:
	if z == null or not z.is_active():
		return IMMUNE
	var row: Dictionary = flag_row(flag_id(z), is_boss(z))
	var f: String = str(row.get("shove", RESISTED))
	if f == IMMUNE:
		return IMMUNE
	if z.state in [Zombie.State.EMERGE, Zombie.State.TO_WINDOW, Zombie.State.WAIT_WINDOW, Zombie.State.TEAR,
			Zombie.State.CLIMB, Zombie.State.CLIMB_LINK, Zombie.State.LIFTED, Zombie.State.HELD,
			Zombie.State.KNOCKDOWN, Zombie.State.GETUP]:
		return IMMUNE
	if z.is_dormant() or z.forced_target != null or z.prey != null:
		return IMMUNE
	if z.is_pushed() and bool(row.get("immune_while_pushed", false)):
		return IMMUNE
	if z.is_crawler:
		return RESISTED
	return f


# ================================================================== the shove

static func cooldown_ready(last_t: float, now: float, cooldown_s: float) -> bool:
	return now - last_t >= cooldown_s - EPS


## Up to shove.max_targets zombies the shove reaches from `p`: within range_m on the flat, inside cone_deg (a
## half-angle) of the body's facing, within max_dy_m of height, with a clear line from the chest, nearest first.
static func shove_targets(p: Player, zombies: Array) -> Array[Zombie]:
	var S: Dictionary = shove_cfg()
	var out: Array[Zombie] = []
	if p == null:
		return out
	var fwd: Vector3 = -p.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > EPS else Vector3.FORWARD
	var cos_c: float = cos(deg_to_rad(float(S.get("cone_deg", 35.0))))
	var rng: float = float(S.get("range_m", 2.0))
	var cand: Array = []
	var space: PhysicsDirectSpaceState3D = p.get_world_3d().direct_space_state if p.is_inside_tree() else null
	var chest: Vector3 = p.global_position + Vector3.UP * float(S.get("chest_h_m", 1.2))
	for o: Variant in zombies:
		var z: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active() or z.state == Zombie.State.HELD:
			continue
		var to_z: Vector3 = z.global_position - p.global_position
		if absf(to_z.y) > float(S.get("max_dy_m", 1.4)):
			continue
		var flat: Vector3 = Vector3(to_z.x, 0.0, to_z.z)
		var d: float = flat.length()
		if d > rng or (d > float(S.get("point_blank_m", 0.45)) and fwd.dot(flat / d) < cos_c):
			continue
		if space != null and not clear_line(space, chest, z.global_position + Vector3.UP * float(S.get("chest_h_m", 1.2)), [p.get_rid()]):
			continue
		cand.append([d, z])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	for i: int in mini(int(S.get("max_targets", 2)), cand.size()):
		out.append(cand[i][1] as Zombie)
	return out


## The direction a shove from `p` throws `z`: mostly the shover's facing, a share along the line between them (a
## body to the side goes out to the side), flat.
static func shove_dir(p: Player, z: Zombie) -> Vector3:
	var fwd: Vector3 = -p.global_basis.z
	fwd.y = 0.0
	var to_z: Vector3 = z.global_position - p.global_position
	to_z.y = 0.0
	var k: float = float(shove_cfg().get("facing_share", 0.6))
	var d: Vector3 = fwd.normalized() * k + (to_z.normalized() if to_z.length_squared() > EPS else fwd.normalized()) * (1.0 - k)
	return d.normalized() if d.length_squared() > EPS else Vector3.FORWARD


## The shove itself on the shover's machine (the local player, a bot on the host): every target is shoved (a puppet
## forwards its own to the host). Returns how many were reached. The cooldown, stamina and presentation are the
## caller's (close_quarters_tick, BotAim.shove).
static func do_shove(p: Player, zombies: Array) -> int:
	var S: Dictionary = shove_cfg()
	var n: int = 0
	for z: Zombie in shove_targets(p, zombies):
		if z.shove(p, shove_dir(p, z), float(S.get("push_m", 1.5)), float(S.get("stagger_s", 1.2)), float(S.get("damage", 15.0))):
			n += 1
	return n


## The dolphin dive's landing knock (melee.json dive_knock; T-351 calls it through Player.dive_knock_hook): every
## zombie within radius_m of where `player` lands is pushed back push_m and staggered stagger_s (the same flags as
## the shove: an immune boss takes nothing), nearest first, up to max_targets. Runs where the diver is simulated (the
## local player; its puppets forward to the host). Returns how many were knocked.
static func dive_knock(player: Player) -> int:
	if player == null or not player.is_inside_tree():
		return 0
	var D: Dictionary = dive_cfg()
	var dir: Node = player.get_tree().get_first_node_in_group(&"director")
	if dir == null or not dir.has_method(&"active_zombies"):
		return 0
	var r: float = float(D.get("radius_m", 1.2))
	var cand: Array = []
	for o: Variant in dir.call(&"active_zombies"):
		var z: Zombie = o as Zombie
		if z == null or z.state == Zombie.State.HELD:
			continue
		var to_z: Vector3 = z.global_position - player.global_position
		if absf(to_z.y) > float(D.get("max_dy_m", 1.2)):
			continue
		var d: float = Vector2(to_z.x, to_z.z).length()
		if d <= r:
			cand.append([d, z])
	cand.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var n: int = 0
	for i: int in mini(int(D.get("max_targets", 4)), cand.size()):
		var z2: Zombie = cand[i][1]
		var away: Vector3 = z2.global_position - player.global_position
		away.y = 0.0
		if away.length_squared() < EPS:
			away = -player.global_basis.z
		if z2.shove(player, away.normalized(), float(D.get("push_m", 0.8)), float(D.get("stagger_s", 0.5)), float(D.get("damage", 0.0)), &"dive"):
			n += 1
	return n


# ================================================================== ledges (the authored shove gaps)

static var _ledge_cache: Dictionary = {}   # map json name -> Array of ledge rows


## The map json for a map id ("map02_totenhafen" -> "map02").
static func map_json_name(map_id: StringName) -> String:
	var s: String = String(map_id)
	var i: int = s.find("_")
	return s.substr(0, i) if i > 0 else s


## The map's shove ledges (mapNN.json "shove_ledges"): each {name, a: [x, z], b: [x, z], y, normal: [x, z], rails:
## [collider names]} is a stretch of rail a shoved, thrown or knocked body may go over when it is pushed out
## through it (a collision exception with the named rails, for that body only, while its ledge mark lasts).
static func ledges_for(map_id: StringName) -> Array:
	var key: String = map_json_name(map_id)
	if key == "":
		return []
	if not _ledge_cache.has(key):
		var path: String = "res://data/gravelight/%s.json" % key
		var rows: Array = []
		if FileAccess.file_exists(path):
			rows = (GLData.load_json(path).get("shove_ledges", []) as Array)
		_ledge_cache[key] = rows
	return _ledge_cache[key] as Array


## The ledge a push from `from` along the flat `dir` for `reach` m goes out through, or {}: the push's line crosses
## the ledge's segment (2D), the body stands within ledge.y_band_m of the ledge's height and the push points out
## (dir . normal >= cos(ledge.max_angle_deg)). Pure.
static func ledge_crossing(ledges: Array, from: Vector3, dir: Vector3, reach: float) -> Dictionary:
	var L: Dictionary = ledge_cfg()
	var cos_a: float = cos(deg_to_rad(float(L.get("max_angle_deg", 60.0))))
	var band: float = float(L.get("y_band_m", 1.0))
	var p0: Vector2 = Vector2(from.x, from.z)
	var d2: Vector2 = Vector2(dir.x, dir.z)
	if d2.length_squared() < EPS:
		return {}
	d2 = d2.normalized()
	var p1: Vector2 = p0 + d2 * reach
	for o: Variant in ledges:
		var row: Dictionary = o as Dictionary
		if row.is_empty():
			continue
		var a: Vector2 = _v2(row.get("a", [0, 0]))
		var b: Vector2 = _v2(row.get("b", [0, 0]))
		var nrm: Vector2 = _v2(row.get("normal", [0, 0])).normalized()
		if absf(from.y - float(row.get("y", 0.0))) > band or d2.dot(nrm) < cos_a:
			continue
		if Geometry2D.segment_intersects_segment(p0, p1, a, b) != null:
			return row
	return {}


static func _v2(v: Variant) -> Vector2:
	var arr: Array = v as Array if v is Array else []
	return Vector2(float(arr[0]), float(arr[1])) if arr.size() >= 2 else Vector2.ZERO


## The rail colliders a ledge names, found under `root` (the map scene); missing names are skipped.
static func ledge_rails(root: Node, row: Dictionary) -> Array[PhysicsBody3D]:
	var out: Array[PhysicsBody3D] = []
	if root == null:
		return out
	for n: Variant in (row.get("rails", []) as Array):
		var b: PhysicsBody3D = root.find_child(str(n), true, false) as PhysicsBody3D
		if b != null:
			out.append(b)
	return out


# ================================================================== the holder's own machine

## The holder's machine (offline, the host's own player, a client told by the host): the body is in the arm. ADS
## speed (the order's "move at ADS speed": the ADS share of walk, read live), pistol only (Ballast v2's carry limit,
## set here because it is not forwarded online), the off-hand asked for (a no-op until T-353's driver lands).
static func begin_hold_local(p: Player, z: Zombie) -> void:
	if p == null or z == null:
		return
	var st: State = state_of(p)
	st.held = z
	st.throw_latch = true   # the key that grabbed is still down: it throws only after a new press
	st.shield_k = 1.0
	p.set_move_mult(&"shield", p.weapons.ads_move_mult() if p.weapons != null else 1.0)
	if p.weapons != null:
		p.weapons.set_carry_limit(true)
		p.weapons.set_offhand(&"shield", shield_hand_point(z), &"hold_body", int(BodyShield.cfg().get("offhand_priority", 30)))


## Where the holder's left hand grips the held body (world space): its shoulder, body_shield.hand_h_m up. Refreshed
## every tick while holding (the off-hand driver reads a world point).
static func shield_hand_point(z: Zombie) -> Vector3:
	var C: Dictionary = BodyShield.cfg()
	return z.global_position + Vector3.UP * float(C.get("hand_h_m", 1.35)) + z.global_basis * Vector3(float(C.get("hand_x_m", 0.12)), 0.0, 0.0)


## The off-hand request's target follows the body (close_quarters_tick, every tick while holding).
static func refresh_hold_local(p: Player) -> void:
	var st: State = state_of(p)
	if st.held != null and is_instance_valid(st.held) and p.weapons != null:
		p.weapons.set_offhand(&"shield", shield_hand_point(st.held), &"hold_body", int(BodyShield.cfg().get("offhand_priority", 30)))


static func end_hold_local(p: Player) -> void:
	if p == null:
		return
	var st: State = state_of(p)
	var was: bool = st.held != null
	st.held = null
	st.grab_at = st.clock   # the shield's cooldown runs from the release
	p.set_move_mult(&"shield", 1.0)
	if p.weapons != null and was:
		p.weapons.set_carry_limit(false)
		p.weapons.clear_offhand(&"shield")


## The held body's hitboxes: the holder's own shots pass through it (WeaponHolder._trace's exclude list).
static func held_rids(p: Player) -> Array[RID]:
	var st: State = state_of(p) if p != null and p.has_meta(META) else null
	if st == null or st.held == null or not is_instance_valid(st.held):
		return []
	return st.held.hitbox_rids()


## True while this player holds a body (on the holder's own machine; the host also answers from its record).
static func holding(p: Player) -> bool:
	if p == null:
		return false
	if p.has_meta(META):
		var st: State = p.get_meta(META) as State
		if st.held != null and is_instance_valid(st.held) and st.held.state == Zombie.State.HELD:
			return true
	return BodyShield.held_by(p) != null


# ================================================================== the local player's presses (close_quarters_tick)

## A pad (contract keys): with the aim trigger (LT) held, the knife button (R3) is the shove and the knife yields.
## The chord is read from the pads directly (Godot's InputMap has no chords); melee.json pad_chord. Mutates `intent`.
static func pad_chord(intent: Dictionary) -> void:
	var P: Dictionary = sec("pad_chord")
	if not bool(P.get("enabled", true)):
		return
	var thr: float = float(P.get("trigger_threshold", 0.5))
	var lt: bool = false
	var r3: bool = false
	for dev: int in Input.get_connected_joypads():
		if Input.get_joy_axis(dev, JOY_AXIS_TRIGGER_LEFT) >= thr:
			lt = true
			r3 = r3 or Input.is_joy_button_pressed(dev, JOY_BUTTON_RIGHT_STICK)
	if not lt or not r3:
		return
	if bool(intent.get("melee", false)):
		intent["shove"] = true
	intent["melee"] = false


## The knife lunge's view nudge starts (Player.lunge_toward): the capped turn toward the target's chest, spread over
## knife.magnet.seconds. Local humans only, with knife.magnet.enabled (Heavy on, Classic off).
static func start_magnet(p: Player, target: Vector3) -> void:
	var mg: Dictionary = knife().get("magnet", {}) as Dictionary
	if p == null or not bool(mg.get("enabled", false)) or not p.is_local or p.is_bot or p.camera == null:
		return
	var st: State = state_of(p)
	var turn: Vector2 = magnet_turn(p.camera.global_basis, p.camera.global_position, target + Vector3.UP * float(knife().get("aim_height_m", 1.0)))
	st.magnet_yaw = turn.x
	st.magnet_pitch = turn.y
	st.magnet_s = maxf(EPS, float(mg.get("seconds", 0.12)))
	st.magnet_t = 0.0


static func _director_zombies(p: Node) -> Array:
	if p == null or not p.is_inside_tree():
		return []
	var dir: Node = p.get_tree().get_first_node_in_group(&"director")
	if dir == null or not dir.has_method(&"active_zombies"):
		return []
	return dir.call(&"active_zombies")


## The body the shove key would grab: the nearest staggered zombie that may be a shield (on a client the host checks
## again: some tags live only there), within body_shield.grab_range_m and grab_cone_deg of the facing.
static func grab_target(p: Player, zombies: Array) -> Zombie:
	var C: Dictionary = BodyShield.cfg()
	var fwd: Vector3 = -p.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > EPS else Vector3.FORWARD
	var cos_c: float = cos(deg_to_rad(float(C.get("grab_cone_deg", 35.0))))
	var best: Zombie = null
	var best_d: float = float(C.get("grab_range_m", 1.8))
	for o: Variant in zombies:
		var z: Zombie = (o if is_instance_valid(o) else null) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active() or z.state != Zombie.State.STAGGER or not BodyShield.can_shield(z):
			continue
		var to_z: Vector3 = z.global_position - p.global_position
		if absf(to_z.y) > float(C.get("max_dy_m", 1.2)):
			continue
		var flat: Vector3 = Vector3(to_z.x, 0.0, to_z.z)
		var d: float = flat.length()
		if d <= best_d and (d < float(C.get("point_blank_m", 0.3)) or fwd.dot(flat / d) >= cos_c):
			best_d = d
			best = z
	return best


## The shove key, pressed by the local player with nothing in the arm: a grab when a staggered ordinary risen is in
## reach (the switch on; a client always asks and the host's switch decides), else the shove (its cooldown and its
## stamina; a beat of action block and a camera kick). Returns &"grab", &"shove" or &"" (nothing happened).
static func press_local(p: Player, st: State) -> StringName:
	var zombies: Array = _director_zombies(p)
	var C: Dictionary = BodyShield.cfg()
	var S: Dictionary = shove_cfg()
	if (BodyShield.enabled() or Net.is_client()) and p.carry == null and p.weapons != null and not p.weapons.carry_limited \
			and cooldown_ready(st.grab_at, st.clock, float(C.get("cooldown_s", 6.0))):
		var g: Zombie = grab_target(p, zombies)
		if g != null:
			if g.puppet:
				if Net.session != null:
					Net.session.send_zombie_effect(g, &"grab", 0.0, 0.0)
				st.grab_at = st.clock - float(C.get("cooldown_s", 6.0)) + float(C.get("client_retry_s", 0.5))   # (asked: not again at once)
				return &"grab"
			if g.grab(p):
				return &"grab"
	if not cooldown_ready(st.shove_at, st.clock, float(S.get("cooldown_s", 0.9))):
		return &""
	if not p.spend_stamina(float(S.get("stamina_cost_s", 0.8)), float(S.get("min_stamina_s", 0.4)), float(PerkManager.stat(p.player_id, "shove_stamina_mult", 1.0))):
		AudioDirector.play_2d(str(S.get("sound_tired", "deny")), float(S.get("sound_tired_db", -8.0)))
		return &""
	st.shove_at = st.clock
	st.shoves += 1
	do_shove(p, zombies)
	shove_presentation(p)
	p.set_action_block(&"shove", true)
	st.busy_t = float(S.get("busy_s", 0.35))
	return &"shove"


## What everyone sees and hears of a shove: the swing, the camera's kick (the Player's own camera calls), the pose on
## the other peers (fire kind 5).
static func shove_presentation(p: Player) -> void:
	var S: Dictionary = shove_cfg()
	if p.is_local and not p.is_bot:
		AudioDirector.play_2d(str(S.get("sound_swing", "shove_swing")), float(S.get("sound_swing_db", -6.0)))
		p.kick_camera(float(S.get("camera_kick_deg", 1.5)), float(S.get("camera_kick_yaw_deg", 0.6)), 0.0,
			float(S.get("camera_recover", 9.0)), float(S.get("camera_shake", 0.12)), 0.0)
	report_fire(p, KIND_SHOVE, &"shove")


## Fire kinds 5 (shove) and 6 (shield throw) to the other peers' RemoteBody (a pose, no muzzle flash).
static func report_fire(p: Player, kind: int, id: StringName) -> void:
	if Net.session == null or p == null or p.camera == null:
		return
	var o: Vector3 = p.camera.global_position
	var e: Vector3 = o - p.camera.global_basis.z
	if p.is_bot and Net.is_host():
		Net.session.bot_fired(p.player_id, kind, id, o, e)
	elif p.is_local and not p.is_bot:
		Net.session.local_fired(kind, id, o, e)


## The throw's velocity from `p`'s view: throw.speed_mps along the flat facing, up_mps upward.
static func throw_velocity(p: Player) -> Vector3:
	var T: Dictionary = BodyShield.cfg().get("throw", {}) as Dictionary
	var fwd: Vector3 = -p.global_basis.z
	fwd.y = 0.0
	fwd = fwd.normalized() if fwd.length_squared() > EPS else Vector3.FORWARD
	return fwd * float(T.get("speed_mps", 8.0)) + Vector3.UP * float(T.get("up_mps", 3.2))


static func throw_local(p: Player) -> void:
	var st: State = state_of(p)
	var z: Zombie = st.held
	st.throw_latch = true
	if z == null or not is_instance_valid(z):
		return
	if p.is_local and not p.is_bot:
		AudioDirector.play_2d(str(BodyShield.cfg().get("sound_throw", "shield_throw")), float(BodyShield.cfg().get("sound_throw_db", -4.0)))
		p.kick_camera(float(shove_cfg().get("camera_kick_deg", 1.5)), 0.0, 0.0, float(shove_cfg().get("camera_recover", 9.0)), float(BodyShield.cfg().get("throw_camera_shake", 0.1)), 0.0)
	report_fire(p, KIND_THROW, &"shield_throw")
	if z.puppet:
		if Net.session != null:
			var v: Vector3 = throw_velocity(p)
			Net.session.send_zombie_effect(z, &"throw", atan2(-v.x, -v.z), 0.0)
		return
	z.release(&"throw", throw_velocity(p))


static func drop_local(p: Player) -> void:
	var st: State = state_of(p)
	var z: Zombie = st.held
	if z == null or not is_instance_valid(z):
		end_hold_local(p)
		return
	if z.puppet:
		if Net.session != null:
			Net.session.send_zombie_effect(z, &"drop", 0.0, 0.0)
		end_hold_local(p)
		return
	z.release(&"drop")


# ================================================================== bots (ai/combat.json "shove")

## A bot shoves when cornered (BotActions' two cornered branches, at `z`, the zombie in its face): the same rules,
## its own cooldown on its State, no stamina (bots manage none), never a grab (the lead's call 15). Host / offline only
## (bots live there). True when it shoved.
static func bot_shove(p: Player, z: Zombie = null) -> bool:
	if p == null or not p.is_bot or p.downed:
		return false
	var B: Dictionary = bot_cfg()
	if not bool(B.get("enabled", true)):
		return false
	if p.is_companion and not bool(B.get("companions", true)):
		return false
	var st: State = state_of(p)
	st.clock = float(Time.get_ticks_msec()) / 1000.0
	if not cooldown_ready(st.shove_at, st.clock, float(B.get("min_gap_s", 2.5))):
		return false
	var targets: Array[Zombie] = shove_targets(p, _director_zombies(p))
	if targets.is_empty() and z != null and is_instance_valid(z) and z.is_active():
		var to_z: Vector3 = z.global_position - p.global_position
		if Vector2(to_z.x, to_z.z).length() <= float(B.get("range_m", 1.8)) and absf(to_z.y) <= float(shove_cfg().get("max_dy_m", 1.4)):
			targets.append(z)   # (the body may not have turned to it yet: the one in its face counts)
	if targets.is_empty():
		return false
	st.shove_at = st.clock
	st.shoves += 1
	var S: Dictionary = shove_cfg()
	var n: int = 0
	for t: Zombie in targets:
		if t.shove(p, shove_dir(p, t), float(S.get("push_m", 1.5)), float(S.get("stagger_s", 1.2)), float(S.get("damage", 15.0))):
			n += 1
	var eye: Vector3 = p.global_position + Vector3.UP * float(S.get("chest_h_m", 1.2))
	p.remote_fire(KIND_SHOVE, &"shove", eye, eye - p.global_basis.z)
	if Net.session != null and Net.is_host():
		Net.session.bot_fired(p.player_id, KIND_SHOVE, &"shove", eye, eye - p.global_basis.z)
	return n > 0


## ai/combat.json "shove" (BotAIData's table).
static func bot_cfg() -> Dictionary:
	return BotAIData.table("combat").get("shove", {}) as Dictionary
