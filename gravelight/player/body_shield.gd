class_name BodyShield
extends RefCounted
## UPDATE 25 section 6 (T-355): the body shield's rules. A staggered ordinary risen is grabbed with the shove key and
## held in front with the left arm (Zombie.grab / State.HELD); zombie hits from the front go to its own health, a hit
## from behind breaks it, the shove key (or the grenade key while holding) throws it into the dead behind it.
## The setting `body_shield` (auto / on / off): auto = on in the story rules, off under Classic Rules (the HardTruth
## pattern); online the host's, because the host decides every grab. Numbers: melee.json "body_shield".
##
## Respect (the lead's call 15): only an ordinary risen (`ganger`, the plain Zombie script) can be held, never one
## with a person's identity (metas `person`, `hard_truth_pid`), a tagged kind, a scripted or story body, a crawler,
## a burning body, a fire zombie, a wardrobe kit listed in shield_kits_excluded, a boss or a special type. Companions,
## civilians, survivors and Jakub are never Zombie instances (a test keeps it so).

const SETTING: String = "body_shield"
const MODES: PackedStringArray = ["auto", "on", "off"]
const MODE_LABELS: PackedStringArray = ["Auto (on in Story, off in Classic Rules)", "On", "Off"]
## Tagged kinds that ride on enemy_id ganger: never a shield.
const TAG_METAS: Array[String] = ["person", "hard_truth_pid", "kielholer", "groom", "jetpack", "bordschuetze", "wing_climber"]

## Authority: holder Player instance id -> the Zombie they hold.
static var _held: Dictionary = {}
static var _icpt: Callable = Callable()


static func cfg() -> Dictionary:
	return GLData.table("melee").get("body_shield", {}) as Dictionary


static func mode_of(values: Dictionary) -> String:
	var m: String = str(values.get(SETTING, str(cfg().get("setting_default", "auto"))))
	return m if MODES.has(m) else "auto"


## Pure: on / off are the player's call; auto follows the rules mode (on in Story, off under Classic Rules).
static func enabled_for(values: Dictionary) -> bool:
	match mode_of(values):
		"on":
			return true
		"off":
			return false
	return not bool(values.get("classic_rules", false))


static func enabled() -> bool:
	return enabled_for(GLSettings.values)


## The respect rule (pure on what the body carries): may `z` ever be held? Its state is checked by can_grab.
static func can_shield(z: Object) -> bool:
	if not (z is Zombie):
		return false
	var zz: Zombie = z as Zombie
	if zz.get_script() != Zombie or zz.enemy_id != &"ganger":
		return false   # bosses, the Foreman, the Screamer, shield cells, every subclass, every other kind
	for m: String in TAG_METAS:
		if zz.has_meta(m):
			return false
	if not bool(CloseQuarters.flag_row(CloseQuarters.flag_id(zz)).get("shield", false)):
		return false
	var C: Dictionary = cfg()
	if bool(C.get("refuse_crawlers", true)) and zz.is_crawler:
		return false
	if bool(C.get("refuse_burning", true)) and (zz.is_burning() or FireZombie.is_fire(zz)):
		return false
	if bool(C.get("refuse_scripted", true)) and (zz.forced_target != null or zz.prey != null or zz.is_dormant()):
		return false
	var kits: Array = C.get("shield_kits_excluded", []) as Array
	if not kits.is_empty() and kits.has(zz.kit_name()):
		return false
	return true


## Everything the host checks before a grab: the switch, the respect rule, the body staggered and in reach, the
## holder free (alive, not already holding, not carrying, no other carry limit) and their cooldown done (`now` and
## `last_release` on one clock; left out: the caller has its own gate).
static func can_grab(holder: Player, z: Zombie, slack_m: float = 0.0, now: float = INF, last_release: float = -INF) -> bool:
	if holder == null or z == null or not is_instance_valid(z) or not z.is_active():
		return false
	if not enabled() or not can_shield(z) or z.state != Zombie.State.STAGGER:
		return false
	if not holder.is_alive() or holder.carry != null or holder.away or held_by(holder) != null:
		return false
	if holder.weapons != null and holder.weapons.carry_limited:
		return false   # the Ballast coffin already has the hand
	if not CloseQuarters.cooldown_ready(last_release, now, float(cfg().get("cooldown_s", 6.0))):
		return false
	var to_z: Vector3 = z.global_position - holder.global_position
	return Vector2(to_z.x, to_z.z).length() <= float(cfg().get("grab_range_m", 1.8)) + slack_m and absf(to_z.y) <= float(cfg().get("max_dy_m", 1.2))


## Pure: is `source_pos` inside the front arc of a holder at `holder_pos` facing `facing` (flat)?
static func in_front(holder_pos: Vector3, facing: Vector3, source_pos: Vector3, arc_deg: float) -> bool:
	var f: Vector2 = Vector2(facing.x, facing.z)
	var to: Vector2 = Vector2(source_pos.x - holder_pos.x, source_pos.z - holder_pos.z)
	if f.length_squared() < CloseQuarters.EPS or to.length_squared() < CloseQuarters.EPS:
		return true
	return f.normalized().dot(to.normalized()) >= cos(deg_to_rad(arc_deg * 0.5))


# ---------------------------------------------------------------- the authority's record and the hit hook

## True while `p` holds a body (the holder's own machine, or the authority's record): Player guards its dive, slide,
## sprint and mantle starts with it.
static func holding(p: Player) -> bool:
	return CloseQuarters.holding(p)


static func held_by(p: Player) -> Zombie:
	if p == null:
		return null
	var z: Zombie = (_held.get(p.get_instance_id()) if is_instance_valid(_held.get(p.get_instance_id())) else null) as Zombie
	if z != null and (not is_instance_valid(z) or z.state != Zombie.State.HELD):
		_held.erase(p.get_instance_id())
		return null
	return z


## Authority: `z` is now in `p`'s arm (Zombie.grab): the record and the hit hook on the holder (on the host that is
## the remote holder's mirror, where the zombies' hits land first).
static func note_grab(p: Player, z: Zombie) -> void:
	_held[p.get_instance_id()] = z
	var c: Callable = interceptor()
	if not p.hit_interceptors.has(c):
		p.hit_interceptors.append(c)


static func note_release(p: Player) -> void:
	if p == null or not is_instance_valid(p):
		return
	_held.erase(p.get_instance_id())
	p.hit_interceptors.erase(interceptor())


static func interceptor() -> Callable:
	if not _icpt.is_valid():
		_icpt = Callable(BodyShield, &"intercept")
	return _icpt


## Player.hit_interceptors: true swallows the hit. Only where the zombies are simulated (offline, the host) and only
## for a hit with an attacker (a zombie's or a boss's swing; explosions and scripted damage pass `null` and pass).
## A swing from the front arc goes into the shield's health; from behind it breaks the shield and lands as usual.
## A boss's hit is not absorbed (absorbs_boss_hits false): it breaks the shield and lands.
static func intercept(p: Player, amount: float, source: Node) -> bool:
	if not Net.is_authority() or Net.applying or source == null or not is_instance_valid(source) or source == p or not (source is Zombie):
		return false   # only a zombie's or a boss's swing: never the holder's own (a dive's fall damage), a player's or a scripted hit
	var z: Zombie = held_by(p)
	if z == null or source == z:
		return false
	var C: Dictionary = cfg()
	if source is Zombie and CloseQuarters.is_boss(source as Zombie) and not bool(C.get("absorbs_boss_hits", false)):
		z.release(&"break")
		return false
	var src: Node3D = source as Node3D
	if src == null:
		return false
	if in_front(p.global_position, -p.global_basis.z, src.global_position, float(C.get("front_arc_deg", 140.0))):
		z.shield_hit(amount, src.global_position)
		return true
	if str(C.get("hit_from_behind", "break")) == "break":
		z.release(&"behind")
	return false


## Every body held on this machine's authority (tools, tests).
static func all_held() -> Array:
	return _held.values()


static func clear_all() -> void:
	_held.clear()
