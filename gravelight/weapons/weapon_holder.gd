class_name WeaponHolder
extends Node3D
## Lives under the player's camera. Owns the weapon slots, grenades and melee, fires hitscan shots,
## and animates the greybox viewmodel. Input arrives as an "intent" Dictionary from the Player each frame,
## so a network layer can feed the same intents later.
##
## Co-op (M7): a teammate's puppet carries a `mirror` holder: no viewmodel, never ticks, its slots are the
## owner's replicated inventory (apply_net). Host-side world code reads it as usual; the mutating calls
## (give_weapon, refill..., remove_current) also go to the owner's real holder (D-065). Shots made by the
## local player are reported to the session for remote muzzle flashes and host-validated hits.

const TickSpring: GDScript = preload("res://gravelight/player/tick_spring.gd")   # springs stepped at 60 Hz at any frame rate
const Wristwatch: GDScript = preload("res://gravelight/weapons/wristwatch.gd")   # UPDATE 25: the watch on the left wrist
# UPDATE 25 guards (not tunables): the smallest divisor / length / time the maths below lets through
const EPS_DIV: float = 0.001
const EPS_LEN: float = 0.0001
const MIN_TIME: float = 0.01
const MIN_SHARE: float = 0.05
const LAYERS_MAX: int = 32           # Godot's collision layers
const SECONDS_PER_HOUR: float = 3600.0
const MASK_SHOT: int = 1 | (1 << 3) | (1 << 8) | DecorHit.LAYER   # world | zombie_hitbox | door | decor (T-053)
const SHOT_RANGE: float = 220.0
const RECOIL: Dictionary = {&"pistol": 1.3, &"rifle": 2.4, &"bolt": 3.4, &"smg": 0.55, &"assault": 0.75,
	&"shotgun": 4.2, &"lmg": 0.9, &"sniper": 4.5}
const ADS_ZOOM: Dictionary = {&"pistol": 0.9, &"rifle": 0.75, &"bolt": 0.72, &"smg": 0.85, &"assault": 0.8,
	&"shotgun": 0.9, &"lmg": 0.85, &"sniper": 0.45}
const SOUND: Dictionary = {&"pistol": "gun_pistol", &"rifle": "gun_rifle", &"bolt": "gun_bolt", &"smg": "gun_smg",
	&"assault": "gun_assault", &"shotgun": "gun_shotgun", &"lmg": "gun_lmg", &"sniper": "gun_sniper"}
## Reload sound cues per viewmodel reload kind: [progress 0..1, key]. "<kind>_empty" cues are appended on an empty
## reload; "<kind>_round" replaces the list for one-round-at-a-time loading. Phases match _animate_reload().
const RELOAD_CUES: Dictionary = {
	"mag": [[0.08, "reload_mag_out"], [0.74, "reload_mag_in"]], "mag_empty": [[0.93, "reload_bolt_fwd"]],
	"pistol": [[0.08, "reload_mag_out"], [0.74, "reload_mag_in"]], "pistol_empty": [[0.93, "reload_bolt_fwd"]],
	"capsule": [[0.08, "reload_mag_out"], [0.74, "reload_mag_in"]],
	"drum": [[0.08, "reload_mag_out"], [0.74, "reload_drum_in"]], "drum_empty": [[0.93, "reload_bolt_fwd"]],
	"belt": [[0.06, "reload_cover_open"], [0.5, "reload_belt"], [0.8, "reload_cover_close"]],
	"bolt": [[0.03, "reload_bolt_back"], [0.5, "reload_stripper_clip"], [0.8, "reload_bolt_fwd"]],
	"bolt_round": [[0.7, "reload_shell_insert"]],
	"shell": [[0.7, "reload_shell_insert"]],
	"enbloc": [[0.55, "reload_mag_in"], [0.68, "reload_bolt_fwd"]],
	"break": [[0.06, "reload_cover_open"], [0.6, "reload_shell_insert"], [0.86, "reload_cover_close"]],
	"rocket": [[0.45, "reload_rocket_load"]],
	# T-090: the Ashlight's capsule charges up after an empty reload; the Sankt-Elmsfeuer's magneto winds and arcs
	"capsule_empty": [[0.86, "ashlight_charge"]],
	"crank": [[0.12, "totenglocke_crank"], [0.38, "scrip_tick"], [0.58, "scrip_tick"], [0.8, "ashlight_charge"], [0.9, "perk_overclock_arc"]],
	# T-105: the Lodestone's yoke down, a quarter turn of the lens in its cradle, the yoke up
	"lodestone": [[0.2, "scrip_tick"], [0.5, "lodestone_turn"], [0.82, "lodestone_lift"]],
	# T-153: the Undertow's three pump strokes
	"undertow": [[0.14, "undertow_pump"], [0.44, "undertow_pump"], [0.74, "undertow_pump"]],
}
const FIRE_BUFFER: float = 0.12    # seconds a too-early semi-auto click is remembered
const SWAP_TIME: float = 0.42      # raise time after a weapon swap (firing is blocked meanwhile)

var player: Player
## Tools (vm_shots --camo=): the camo every viewmodel is built with instead of the profile's (T-098). "" = off.
static var camo_override: StringName = &""
var slots: Array[WeaponInstance] = []
var current_index: int = 0
var melee_id: StringName = &"trench_knife"
var grenades: int = 2
var tactical_id: StringName = &""
var tactical_count: int = 0

# timers / state
var ads_t: float = 0.0
var bloom: float = 0.0
var _fire_cd: float = 0.0
var _cycle_delay := 0.0
var _cycle_sound := ""
var _empty_delay := 0.0
var _pending_weapon: WeaponInstance
var _reload_t: float = 0.0
var _reloading: bool = false
var _reload_per_round: bool = false
var _swap_t: float = 0.0
var _melee_t: float = 0.0
var _melee_hit_pending: bool = false
## T-412: this swing's length (Cutthroat Kirsch's melee_swing_mult x the row's), its strike moment from the start, and
## its look (KnifeAnim: slash / backhand / stab); when the last one ended (the slash / backhand alternation).
var _melee_swing: float = 0.0
var _melee_delay: float = 0.13
var melee_variant: int = 0
## The owner (2026-12-19): the knife kept in the hand while the knife key is held (movement.json knife_hold; the local
## human only): the gun is down, Fire swings the knife, and the Bowie can bite a wall (Player.wall_grip).
var knife_out: bool = false
var _knife_hold_t: float = 0.0     # seconds the knife key has been held
var _sheath_t: float = 0.0         # the beat after the knife goes away before the gun shoots
var _knife_rest: Transform3D = Transform3D.IDENTITY   # where the held knife is now (eased between the rest poses)
var _knife_rest_live: bool = false
var _melee_end_msec: int = -100000
var _sprint_out_t: float = 0.0
var _cooking: bool = false
var _cook_t: float = 0.0
var _kick: float = 0.0             # 1 on a shot, decays (kept for tools; motion comes from the springs)

# viewmodel
var _vm: Node3D
var _gun: Node3D
var _muzzle: Node3D
var _flash_light: OmniLight3D
var _flash_mesh: MeshInstance3D
var _knife: Node3D
var _flash_t: float = 0.0
var _flame: CPUParticles3D
var _flame_t: float = 0.0
var _flame_snd_t: float = 0.0
var _stream_len: float = 13.0      # T-320: how far the stream runs before a wall stops it (this tick)
var _stream_reach: float = 13.0
const FLAME_SPEED: float = 30.0    # m/s: the stream particles' mean speed (lifetime x speed ~ the reach)
var _burst_left: int = 0
var _burst_cd: float = 0.0
var _ground_t: float = 0.0
var _fired_this_frame: bool = false
var _bell: Totenglocke = null      # Totenglocke wind-and-toll logic (gravelight/weapons/totenglocke.gd), made on first use
var _lode: Lodestone = null        # the Lodestone's lift / slam / fling (gravelight/weapons/lodestone.gd, T-105), made on first use
var _sun: Suncatcher = null           # the Suncatcher's beam and what it drinks (T-624), made on first use
var _harpoon: Undertow = null      # the Undertow's harpoon, reel and whirl (gravelight/weapons/undertow.gd, T-153), made on first use
var _bell_crank: Node3D = null
## T-153 (Totenhafen Ballast v2): carrying a coffin limits the hands to melee and the pistol slot.
var carry_limited: bool = false
## T-153 (the Searchlight): a manned station holsters everything (no fire, no melee, no swap; the gun hidden).
var holstered: bool = false
## T-230: the hands off the gun and on a ladder's rungs or a zip line's bar (set_hands &"climb" / &"hang"): the gun is
## away, both arms reach from shoulders lifted by `hands_shoulder` to `hand_l` / `hand_r` (rig space, the space the hip
## pose is in: x right, y up, -z ahead of the eye), which LadderClimb / ZipLine set every frame.
var hands_mode: StringName = &""
var hand_l: Transform3D = Transform3D.IDENTITY
var hand_r: Transform3D = Transform3D.IDENTITY
var hands_shoulder: float = 0.0
const HANDS_GRIP: float = 0.019   # a rung's, a bar's radius for the fists
const HANG_SHOULDER_R: Vector3 = Vector3(0.42, -0.05, 0.02)   # hanging from a bar the arms come in from the frame's sides (the
const HANG_SHOULDER_L: Vector3 = Vector3(-0.42, -0.05, 0.02)  # real shoulders are behind the eye: an upper arm through the lens smears)
const VM_MIN_DEPTH: float = 0.3   # vm_target keeps a hand at least this far ahead (the rig compresses toward the eye; nearer clips)
var _fire_keys: Dictionary = {}    # base weapon id -> fire sound key (cached: "fire_<id>" or the class key)
var _fire_buffer: float = 0.0      # a semi-auto click that arrived slightly early fires as soon as it can
var _look_in: Vector2 = Vector2.ZERO
var _feel: Dictionary = {}         # resolved feel/viewmodel tuning for the held weapon (feel_for)
var _cues: Array = []              # sound cues of the reload in progress (RELOAD_CUES)
var _cue_i: int = 0
var _sprinting: bool = false       # from this frame's intent: sprinting interrupts reloads unless sprint_reload_allowed (see _tick_reload)
# Update 02 §1 gunplay feel
const MOVE_FIRE_BUFFER: float = 0.75   # a fire press during sprint-out / an early slide / a mantle waits this long at most
var _sprint_out_total: float = 0.3     # this weapon's sprint-out time (movement.json sprint_out), for the pose blend
var _move_fire_buffer: float = 0.0     # a fire press that arrived while sprinting / sprinting out / sliding early / mantling
var _since_shot: float = 99.0
var _shot_i: int = 0                   # shots in the current burst (recoil pattern index)
var _recoil: Dictionary = {}           # resolved recoil pattern for the held weapon (recoil_for), cached by id
var _recoil_id: StringName = &""
var _vel_prev: Vector3 = Vector3.ZERO  # weapon inertia: the player's velocity last frame
var _inertia: Vector3 = Vector3.ZERO   # weapon inertia offset (camera space, m) and its velocity
var _inertia_v: Vector3 = Vector3.ZERO
var _inertia_acc: float = 0.0          # (TickSpring: the time past the spring's last 60 Hz step; _sway_acc, _vk_*_acc too)
var _reload_queued: bool = false   # a reload asked for while sprinting starts once the sprint ends
## Co-op puppet inventory (see the class doc). Set before setup().
var mirror: bool = false
## T-386: blood on the gun and the melee weapon in hand (the local human player's viewmodel only; null otherwise).
var blood: GunBlood = null
var _last_stand_stash: Dictionary = {}   # co-op downed: the loadout put away while crawling with the pistol


func setup(owner_player: Player) -> void:
	player = owner_player
	_set_start_loadout()
	if mirror:
		set_process(false)
		set_physics_process(false)
		return
	_build_viewmodel()
	GLBus.round_started.connect(_on_round_started)
	if not GLFeel.changed.is_connected(_on_feel_changed):
		GLFeel.changed.connect(_on_feel_changed)   # UPDATE 25: a preset or a panel slider re-resolves the cached feel


func _set_start_loadout() -> void:
	var loadout: Dictionary = GLData.table("player")["start_loadout"]
	var pid: int = _muster_pid()
	slots = [WeaponInstance.create(Muster.start_pistol(pid) if pid > 0 else StringName(loadout["primary"]))]   # the Muster's sidearm (T-079)
	_apply_profile_kit(slots[0])
	melee_id = StringName(loadout["melee"])
	grenades = int(loadout["lethal_count"])
	tactical_id = &""
	tactical_count = 0
	current_index = 0
	if pid > 0:
		Muster.apply_start_kit(self, pid)   # Field Habits: reserve, a grenade, a gramophone


## The player id whose Muster kit this holder starts with (T-079); 0 for bots, Jakub and holders without a player.
func _muster_pid() -> int:
	if player == null or player.is_bot or player.is_companion:
		return 0
	return player.player_id


## The local human's starting M1911 gets their Loadout Pick and finish (UPDATE_04 section 6, M1911Kit). Bots, Jakub,
## mirrors and tools (a Player outside the tree) start plain.
func _apply_profile_kit(w: WeaponInstance) -> void:
	if player == null or mirror or player.is_bot or player.is_companion or not player.is_local or not player.is_inside_tree():
		return
	M1911Kit.apply_start(w, M1911Kit.equipped_pick(), M1911Kit.equipped_finish())


# ---------------------------------------------------------------- queries

func current() -> WeaponInstance:
	if slots.is_empty():
		return null
	return slots[clampi(current_index, 0, slots.size() - 1)]


func find_weapon(weapon_id: StringName) -> WeaponInstance:
	for w: WeaponInstance in slots:
		if w.id == weapon_id:
			return w
	return null


## The held weapon whose base is `base` (e.g. mp40_up for the MP40 wall).
func find_weapon_base(base: StringName) -> WeaponInstance:
	for w: WeaponInstance in slots:
		if w.id == base or w.base_id() == base:
			return w
	return null


## Takes the current weapon out of the slots (the Crucible). The player may end up holding nothing.
func remove_current() -> WeaponInstance:
	_forward_op(&"remove_current", [])
	var w: WeaponInstance = current()
	if w == null:
		return null
	slots.erase(w)
	_cancel_reload()
	_burst_left = 0
	current_index = clampi(current_index, 0, maxi(0, slots.size() - 1))
	_swap_t = SWAP_TIME
	_rebuild_gun()
	return w


func max_slots() -> int:
	return int(PerkManager.stat(player.player_id, "weapon_slots", int(GLData.table("player")["weapon_slots"])))


## Drops weapons beyond the slot limit (e.g. Packmule Porter lost on down).
## Ballast v2 (C2): limit to melee + the pistol slot while on (switches to a pistol when one is held).
func set_carry_limit(on: bool) -> void:
	carry_limited = on
	if on:
		var pi: int = pistol_slot()
		if pi >= 0 and pi != current_index:
			_select(pi)


## The first slot holding a pistol-class weapon, -1 = none.
func pistol_slot() -> int:
	for i: int in slots.size():
		if slots[i] != null and carry_allows(slots[i]):
			return i
	return -1


## Pure (tested): may a carrier fire this weapon? Only the pistol class.
static func carry_allows(w: WeaponInstance) -> bool:
	return w != null and w.weapon_class() == &"pistol"


## The Searchlight station: holster (hide the gun, block fire / melee / swap) or draw again.
func set_holstered(on: bool) -> void:
	if on != holstered:
		_presentation.reset()
	holstered = on
	ads_t = 0.0
	visible = not on


## T-230: where a hand must be, in viewmodel (rig) space, to appear on the world point `world_pos`: the same direction
## from the eye (the rig's x / y scale is undone), at viewmodel depth (the real depth if it is VM_MIN_DEPTH or more, else
## pushed out along the same ray). A hand gripping a real rung or bar is placed with this every frame.
func vm_target(world_pos: Vector3) -> Vector3:
	var local: Vector3 = global_transform.affine_inverse() * world_pos
	var k: float = 1.0
	if _rig != null and _rig.scale.z > 0.0001:
		k = _rig.scale.x / _rig.scale.z
	var p: Vector3 = Vector3(local.x / k, local.y / k, local.z)
	if p.z > -VM_MIN_DEPTH:
		var depth: float = maxf(-p.z, 0.001)
		p *= VM_MIN_DEPTH / depth
		p.z = -VM_MIN_DEPTH
	return p


## T-230: the hands onto a ladder (&"climb") or a zip line's bar (&"hang"), or back on the gun (&"", which rises again
## as after a swap). The controller that set the mode sets hand_l / hand_r each frame while it lasts.
func set_hands(mode: StringName) -> void:
	if mode == hands_mode or _hand_r == null or _hand_l == null:
		return
	var was: StringName = hands_mode
	hands_mode = mode
	if mode != &"":
		_refresh_grips()
		ads_t = 0.0
	elif was != &"":
		if _model != null:
			_refresh_grips()
		_swap_t = maxf(_swap_t, SWAP_TIME * 0.7)


## T-362: the right hand's shape for a takedown's empty hand (&"fist" / &"open"), or the gun's grip again (&"").
func _td_hand_shape(shape: StringName) -> void:
	if String(shape) == _td_shape or _hand_r == null:
		return
	_td_shape = String(shape)
	var mi: MeshInstance3D = _hand_r.get_node_or_null("Mesh") as MeshInstance3D
	if mi == null:
		return
	if shape == &"":
		mi.mesh = _hand_mesh(false, _grip_r_radius, "trigger")
	else:
		mi.mesh = _hand_mesh(false, HANDS_GRIP, String(shape))


## T-262: a fire press made while the hands were elsewhere (a galloping horse's reins) is kept as one made during a
## sprint-out or a mantle is, and fires when the gun is up. The Player's own tick keeps it when it runs before the
## carrier's; the carrier calls this for the frame where it ran first.
func keep_fire_press() -> void:
	if current() != null and _melee_t <= 0.0:
		_move_fire_buffer = MOVE_FIRE_BUFFER


func enforce_slot_limit() -> void:
	while slots.size() > max_slots():
		slots.pop_back()
	if current_index >= slots.size():
		current_index = slots.size() - 1
		_rebuild_gun()


func grenade_max() -> int:
	var lethal: Dictionary = GLData.table("weapons")["lethal"]["frag"]
	var m: int = int(lethal["max"])
	if GameState.player_has_trait(player.player_id if player != null else 1, &"peg"):
		m += int(GLData.table("player")["traits"]["peg_extra_grenades"])
	if player != null:
		m += PerkManager.grenade_bonus(player.player_id)   # Packmule II (T-075)
	return m


func is_reloading() -> bool:
	return _reloading


func is_busy() -> bool:
	return _swap_t > 0.0 or _melee_t > 0.0 or knife_out


## T-288: holding a cooked grenade (the pose flag PF_COOK carries it to the other peers).
func is_cooking() -> bool:
	return _cooking


func cook_left() -> float:
	if not _cooking:
		return -1.0
	return float(GLData.table("weapons")["lethal"]["frag"]["fuse"]) - _cook_t


## True while aiming a scoped rifle: the HUD draws the scope picture and the viewmodel hides.
func scoped() -> bool:
	return _model != null and _model.has_meta("scope") and ads_t > 0.9 and not _reloading


func spread_deg() -> float:
	var w: WeaponInstance = current()
	if w == null:
		return 0.0
	var sway: float = float(PerkManager.stat(player.player_id, "sway_mult", 1.0))
	var mv: Dictionary = GLData.table("movement")
	var hip: float = w.f("spread_hip", 3.0)
	if player.crouching or player.prone:
		hip *= float(mv.get("crouch_spread_mult", 0.8))
	var base: float = lerpf(hip, w.f("spread_ads", 0.5) * sway, ads_t)
	# walking fire: allowed, with a cone penalty that grows with speed (up to walk_spread_deg at walk speed)
	var walk: float = float(GLData.table("player")["walk_speed"])
	var move_pen: float = clampf(player.horizontal_speed() / walk, 0.0, 1.3) * float(mv.get("walk_spread_deg", 2.2)) * (1.0 - ads_t)
	# T-262: a carrier adds its own (a horse by its gait)
	return base + bloom * (1.0 - 0.7 * ads_t) + move_pen + player.air_spread_deg(ads_t) + player.carry_spread   # T-292: the air cone (aimed, mostly gone)


func fov_mult() -> float:
	var w: WeaponInstance = current()
	if w == null:
		return 1.0
	return lerpf(1.0, ads_zoom(w), ads_t)


var _zoom_cache: Dictionary = {}   # weapon id -> ADS FOV multiplier


## ADS FOV multiplier for a weapon (T-047): weapons.json feel "ads_zoom" (per weapon, upgraded rows inherit
## the base row's, class value as the fallback), else the old per-class ADS_ZOOM table.
func ads_zoom(w: WeaponInstance) -> float:
	var key: String = String(w.id) + w.kit_sig()
	if not _zoom_cache.has(key):
		var fallback: float = float(ADS_ZOOM.get(w.weapon_class(), 0.8))
		_zoom_cache[key] = clampf(float(feel_for(w).get("ads_zoom", fallback)), 0.1, 1.0)
	return float(_zoom_cache[key])


func move_mult() -> float:
	var w: WeaponInstance = current()
	var m: float = 1.0 if w == null else w.f("move_mult", 1.0)
	if knife_out:
		# knife in hand, the gun slung: light on the feet (movement.json knife_hold sprint_mult / walk_mult)
		var H: Dictionary = knife_hold_cfg()
		m = maxf(m, 1.0) * float(H.get("sprint_mult", 1.06) if _sprinting else H.get("walk_mult", 1.0))
	return m


## ADS-walk speed as a share of the walk speed: the weapon row's ads_move_mult, else movement.json's (0.6).
func ads_move_mult() -> float:
	var dflt: float = float(GLData.table("movement").get("ads_move_mult", 0.6))
	var w: WeaponInstance = current()
	return dflt if w == null else w.f("ads_move_mult", dflt)


## Seconds from leaving a sprint until `w` can fire (movement.json sprint_out: per class, per-weapon overrides).
static func sprint_out_time(w: WeaponInstance) -> float:
	var so: Dictionary = GLData.table("movement").get("sprint_out", {})
	var dflt: float = float(so.get("default", 0.3))
	if w == null:
		return dflt
	var per: Dictionary = so.get("weapons", {})
	if per.has(String(w.base_id())):
		return float(per[String(w.base_id())])
	return float(so.get(String(w.weapon_class()), dflt))


## May `w` start and keep a reload while its holder sprints (T-083)? SMGs and pistols by class
## (movement.json "sprint_reload": default, per class, "weapons" per base id), and any gun wearing a bench part
## whose props set sprint_reload (the Paratrooper Sling). Firing still waits for the sprint-out.
static func sprint_reload_allowed(w: WeaponInstance) -> bool:
	if w == null:
		return false
	if bool(w.property("sprint_reload", false)):
		return true
	var sr: Dictionary = GLData.table("movement").get("sprint_reload", {})
	var per: Dictionary = sr.get("weapons", {})
	if per.has(String(w.base_id())):
		return bool(per[String(w.base_id())])
	return bool(sr.get(String(w.weapon_class()), sr.get("default", false)))


## True while a fire press is waiting for the sprint-out / slide / mantle to finish (the Player keeps the
## sprint off meanwhile so the shot is never lost).
func fire_pending() -> bool:
	return _move_fire_buffer > 0.0


# ---------------------------------------------------------------- inventory

func give_weapon(weapon_id: StringName, tier: int = 0) -> void:
	if player != null and not preload("res://gravelight/world/bell_claim.gd").permits(player.player_id, weapon_id):
		return
	_forward_op(&"give_weapon", [weapon_id, tier])
	var have: WeaponInstance = find_weapon(weapon_id)
	if have != null:
		if have.upgraded and tier > have.tier:
			have.tier = mini(tier, WeaponInstance.max_tier())
			_rebuild_gun()
		have.refill()
		return
	var w: WeaponInstance = WeaponInstance.create(weapon_id)
	if w.upgraded and tier > 1:
		w.tier = mini(tier, WeaponInstance.max_tier())
		w.refill()
	if slots.size() < max_slots():
		slots.append(w)
		current_index = slots.size() - 1
	else:
		slots[current_index] = w
	_cancel_reload()
	_swap_t = SWAP_TIME
	_rebuild_gun()


## Puts an existing weapon (with its ammo and attachments) into the hands: the gun Jakub hands back. Takes the
## current slot when the slots are full, like a wall-buy.
func give_instance(w: WeaponInstance) -> void:
	if w == null:
		return
	if player != null and not preload("res://gravelight/world/bell_claim.gd").permits(player.player_id, w.id):
		return
	_forward_op(&"give_net_entry", [net_entry(w)])   # online (T-138): a companion hands a teammate's gun back
	if slots.size() < max_slots():
		slots.append(w)
		current_index = slots.size() - 1
	else:
		slots[current_index] = w
	_cancel_reload()
	_swap_t = SWAP_TIME * w.draw_mult()
	_rebuild_gun()


## Online (T-138): the owner's side of give_instance: the very gun (ammo, tier, attachments) from its net entry.
func give_net_entry(e: Array) -> void:
	var probe: WeaponHolder = WeaponHolder.new()
	probe.apply_net({"s": [e]})
	var w: WeaponInstance = probe.slots[0] if not probe.slots.is_empty() else null
	probe.free()
	give_instance(w)


## A companion's round gift (T-135/T-138): one grenade, false when already full. Forwarded to a remote owner.
func gift_grenade() -> bool:
	if grenades >= grenade_max():
		return false
	_forward_op(&"gift_grenade", [])
	grenades += 1
	return true


## A companion's round gift: one magazine into the reserve of the gun in hand, false without one.
func gift_mag() -> bool:
	var w: WeaponInstance = current()
	if w == null:
		return false
	_forward_op(&"gift_mag", [])
	w.reserve += w.mag_size()
	return true


## Fits one attachment to the held weapon `weapon_id` (the Armorer's Bench, any gun: WeaponKit; "" clears the slot). Co-op: the
## host's puppet forwards it to the owner's real holder like the other inventory ops.
func fit_attachment(weapon_id: StringName, slot: String, option: String) -> void:
	_forward_op(&"fit_attachment", [weapon_id, slot, option])
	var w: WeaponInstance = find_weapon(weapon_id)
	if w == null or not WeaponKit.accepts(w):
		return
	WeaponKit.install(w, slot, option)
	_kit_changed(w)


## Replaces the whole kit (and finish) of `weapon_id`, full ammo (the Crucible hands Last Rites back with the
## pistol's attachments, each one now its upgraded version).
func set_kit(weapon_id: StringName, kit_list: Array, finish: String) -> void:
	_forward_op(&"set_kit", [weapon_id, kit_list, finish])
	var w: WeaponInstance = find_weapon(weapon_id)
	if w == null or not WeaponKit.accepts(w):
		return
	w.kit = WeaponKit.decode(kit_list, w)
	w.finish = StringName(finish)
	w.refresh_kit()
	w.refill()
	_kit_changed(w)


func _kit_changed(w: WeaponInstance) -> void:
	if w == current():
		_rebuild_gun()
	if player != null and player.remote_body != null and is_instance_valid(player.remote_body):
		player.remote_body.refresh_weapon()


func set_melee(weapon_id: StringName) -> void:
	_forward_op(&"set_melee", [weapon_id])
	melee_id = weapon_id
	_rebuild_knife()
	if knife_grips() and player != null and is_instance_valid(player) and player.has_method(&"knife_hint"):
		player.call(&"knife_hint", "bought")   # the how-to, once a match (the knife that bites walls is in the hand)


func refill_grenades() -> void:
	_forward_op(&"refill_grenades", [])
	grenades = grenade_max()


## Ammo for one held weapon (wall-buy ammo, the Crucible's upgraded-ammo refill).
func refill_weapon(base: StringName) -> void:
	_forward_op(&"refill_weapon", [base])
	var w: WeaponInstance = find_weapon_base(base)
	if w != null:
		w.refill()


func refill_all() -> void:
	_forward_op(&"refill_all", [])
	if not _last_stand_stash.is_empty():
		for sw: WeaponInstance in _last_stand_stash.get("slots", []):
			sw.refill()
	for w: WeaponInstance in slots:
		w.refill()
	grenades = grenade_max()
	if tactical_id != &"":
		tactical_count = int(GLData.table("weapons")["tactical"][String(tactical_id)]["max"])


## Crate tacticals (Siren Gramophone) go in the tactical slot instead of a weapon slot.
func give_tactical(id: StringName) -> void:
	_forward_op(&"give_tactical", [id])
	var t: Dictionary = GLData.table("weapons")["tactical"][String(id)]
	if tactical_id == id:
		tactical_count = mini(int(t["max"]), tactical_count + int(t["per_pickup"]))
	else:
		tactical_id = id
		tactical_count = int(t["per_pickup"])


# ---------------------------------------------------------------- co-op (M7)

## Puppet holder on the host: the change must also happen on the owner's machine. Returns true if sent.
func _forward_op(op: StringName, args: Array) -> bool:
	if mirror and Net.replicating() and player != null and not player.is_bot:

		player._forward(&"inv", [op, args])
		return true
	return false


## Co-op downed: crawl with a pistol. Your own pistol if you carry one (its ammo is kept), else the
## data's last-stand pistol; either way with at least `pistol_min_reserve` spare rounds.
func enter_last_stand() -> void:
	var dcfg: Dictionary = GLData.table("player").get("downed", {})
	_cancel_reload()
	_reload_queued = false
	_burst_left = 0
	_cooking = false
	_melee_t = 0.0
	_throw_anim_reset()
	_melee_hit_pending = false
	ads_t = 0.0
	var pistol: WeaponInstance = null
	for w: WeaponInstance in slots:
		if w.weapon_class() == &"pistol":
			pistol = w
			break
	var keep: Array[WeaponInstance] = []
	keep.assign(slots)
	_last_stand_stash = {"slots": keep, "current": current_index}
	if pistol == null:
		var own: int = _muster_pid()
		pistol = WeaponInstance.create(Muster.start_pistol(own) if own > 0 else StringName(str(dcfg.get("pistol", "m1911"))))
	pistol.reserve = maxi(pistol.reserve, mini(pistol.reserve_max(), int(dcfg.get("pistol_min_reserve", 32))))
	slots = [pistol]
	current_index = 0
	_swap_t = SWAP_TIME
	_rebuild_gun()


## Revived: the loadout comes back (Packmule's third gun is gone with the perks: enforce_slot_limit).
func exit_last_stand() -> void:
	if _last_stand_stash.is_empty():
		return
	_cancel_reload()
	var keep: Array = _last_stand_stash.get("slots", [])
	slots.clear()
	for w: Variant in keep:
		slots.append(w as WeaponInstance)
	current_index = clampi(int(_last_stand_stash.get("current", 0)), 0, maxi(0, slots.size() - 1))
	_last_stand_stash = {}
	enforce_slot_limit()
	_swap_t = SWAP_TIME
	_rebuild_gun()


func in_last_stand() -> bool:
	return not _last_stand_stash.is_empty()


## Bled out: everything is gone until the respawn.
func clear_for_spectate() -> void:
	_cancel_reload()
	_cooking = false
	_throw_anim_reset()
	slots.clear()
	grenades = 0
	tactical_id = &""
	tactical_count = 0
	_last_stand_stash = {}
	current_index = 0
	_rebuild_gun()
	visible = false


## Respawn at a new round: the starting loadout (GDD §3: M1911, trench knife, 2 frags).
func reset_loadout() -> void:
	_cancel_reload()
	_last_stand_stash = {}
	_set_start_loadout()
	ads_t = 0.0
	_swap_t = SWAP_TIME
	visible = true
	_rebuild_gun()
	_rebuild_knife()


## Owner -> host inventory snapshot (and host -> teammates, for the third-person weapon model).
func to_net() -> Dictionary:
	var s: Array = []
	for w: WeaponInstance in slots:
		s.append(net_entry(w))
	return {"s": s, "c": current_index, "m": String(melee_id), "g": grenades, "t": String(tactical_id), "tc": tactical_count}


## One weapon in to_net shape: [id, mag, reserve, fire mode, underbarrel on, underbarrel ammo, tier, attachments
## (WeaponKit.encode), finish].
static func net_entry(w: WeaponInstance) -> Array:
	return [String(w.id), w.mag, w.reserve, w.fire_mode, w.underbarrel_active, w.underbarrel_ammo, w.tier,
		WeaponKit.encode(w.kit), String(w.finish)]


## Mirror only: becomes the owner's inventory.
func apply_net(d: Dictionary) -> void:
	slots.clear()
	for e: Variant in d.get("s", []):
		var a: Array = e
		var t: Dictionary = GLData.table("weapons")
		var wid: String = str(a[0])
		if player != null and not preload("res://gravelight/world/bell_claim.gd").permits(player.player_id, StringName(wid)):
			continue
		if not (t["weapons"] as Dictionary).has(wid) and not (t.get("upgraded", {}) as Dictionary).has(wid):
			continue
		var w: WeaponInstance = WeaponInstance.create(StringName(wid))
		w.mag = int(a[1])
		w.reserve = int(a[2])
		w.fire_mode = str(a[3])
		w.underbarrel_active = bool(a[4])
		w.underbarrel_ammo = int(a[5])
		if a.size() > 6 and w.upgraded:
			w.tier = clampi(int(a[6]), 1, WeaponInstance.max_tier())
		if a.size() > 7 and WeaponKit.accepts(w):
			w.kit = WeaponKit.decode(a[7], w)
			w.finish = StringName(str(a[8])) if a.size() > 8 else &""
			w.refresh_kit()
			w.mag = int(a[1])
			w.reserve = int(a[2])
		slots.append(w)
	current_index = clampi(int(d.get("c", 0)), 0, maxi(0, slots.size() - 1))
	melee_id = StringName(str(d.get("m", "trench_knife")))
	grenades = int(d.get("g", 0))
	tactical_id = StringName(str(d.get("t", "")))
	tactical_count = int(d.get("tc", 0))


## Campaign carry-over (T-033): the kit this holder left the last map with (to_net shape) comes back on the
## next one, on the owner's own holder (so the viewmodel is rebuilt) or a bot's mirror.
func apply_carry(d: Dictionary) -> void:
	_cancel_reload()
	_last_stand_stash = {}
	_cooking = false
	_throw_anim_reset()
	apply_net(d)
	if slots.is_empty():
		_set_start_loadout()
	ads_t = 0.0
	_swap_t = SWAP_TIME
	visible = true
	if not mirror:
		_rebuild_gun()
		_rebuild_knife()


## What changed since the last send: [structure (send now), ammo (send soon)].
func net_signature() -> Array:
	var ids: PackedStringArray = []
	var ammo: int = 0
	for w: WeaponInstance in slots:
		ids.append(String(w.id) + str(w.tier) + w.kit_sig())
		ammo = ammo * 31 + w.mag * 1000 + w.reserve
	return ["%s|%d|%s|%d|%s|%d" % [",".join(ids), current_index, melee_id, grenades, tactical_id, tactical_count], ammo]


func _report_fire(kind: int, weapon_id: StringName, origin: Vector3, end: Vector3) -> void:
	if Net.session != null and not mirror:
		Net.session.local_fired(kind, weapon_id, origin, end)
	elif Net.session != null and player != null and player.is_bot and Net.is_host():
		Net.session.bot_fired(player.player_id, kind, weapon_id, origin, end)   # online bots (T-138)


func _throw_tactical() -> void:
	if tactical_id == &"" or tactical_count <= 0 or _melee_t > 0.0 or _cooking:
		return
	tactical_count -= 1
	var t: Dictionary = GLData.table("weapons")["tactical"][String(tactical_id)]
	var g: Gramophone = Gramophone.new()
	g.cfg = t
	g.by_player = player.player_id
	player.get_parent().add_child(g)
	var cam: Camera3D = player.camera
	g.global_position = spawn_point(cam.global_position, cam.global_position - cam.global_basis.z * 0.7)
	g.linear_velocity = -cam.global_basis.z * float(t["throw_speed"]) + Vector3.UP * 2.5
	g.add_collision_exception_with(player)
	if throw_anim:
		_throw_t = 0.25   # T-288: the follow-through only (the lure leaves on the press, as before); it blocks nothing
		_throw_released(g.global_position, tactical_id)
	if Net.is_client() and Net.session != null:
		# The lure has to exist where the zombies are simulated: the host throws the real one (D-068).
		g.visual_only = true
		Net._rpc_fx.rpc_id(1, &"gramophone", [g.global_position, g.linear_velocity, String(tactical_id)])
	AudioDirector.play_2d("gramophone_windup" if tactical_id == &"gramophone" else "grenade_pin", -6.0)
	if tactical_count <= 0:
		tactical_id = &""


func _on_round_started(round_number: int, _special: bool) -> void:
	if round_number > 1 and not player.spectating:
		grenades = mini(grenade_max(), grenades + int(GLData.table("weapons")["lethal"]["frag"]["per_round"]))
		if tactical_id != &"":
			var t: Dictionary = GLData.table("weapons")["tactical"][String(tactical_id)]
			tactical_count = mini(int(t["max"]), tactical_count + int(t["per_round"]))


# ---------------------------------------------------------------- per-frame

func tick(delta: float, intent: Dictionary) -> void:
	# The cooldown may run slightly negative so automatic fire keeps its exact cadence at any frame rate
	# (the overshoot carries into the next interval instead of being lost each shot).
	_fire_cd = maxf(-0.05, _fire_cd - delta)
	_fire_buffer = maxf(0.0, _fire_buffer - delta)
	_swap_t = maxf(0.0, _swap_t - delta)
	_since_shot += delta
	_move_fire_buffer = maxf(0.0, _move_fire_buffer - delta)
	_tick_bloom(delta)
	_kick = move_toward(_kick, 0.0, delta * 6.0)
	var sprinting: bool = bool(intent.get("sprinting", false))
	_sprinting = sprinting
	var w: WeaponInstance = current()
	if sprinting:
		_sprint_out_total = sprint_out_time(w) * float(PerkManager.stat(player.player_id, "sprint_out_mult", 1.0))   # Marathon II
		_sprint_out_t = _sprint_out_total     # held full while sprinting; runs down from the moment the sprint ends
	else:
		_sprint_out_t = maxf(0.0, _sprint_out_t - delta)
	var action_block: bool = bool(intent.get("action_block", false))   # UPDATE 25: a dive, a shove: no aim, melee, grenade, reload, swap, fire
	var fire_block: bool = bool(intent.get("fire_block", false)) or action_block or holstered or (carry_limited and not carry_allows(w))
	# A held action can be blocked or on cooldown. Either way, it interrupts the idle pose.
	_presentation_busy = fire_block or bool(intent.get("fire_held", false)) or bool(intent.get("fire_pressed", false)) \
			or bool(intent.get("ads", false)) or bool(intent.get("reload", false)) or bool(intent.get("mantle", false))
	# ADS
	_tick_knife_hold(delta, intent, action_block)   # the knife key held: the knife stays in the hand
	var want_ads: bool = bool(intent.get("ads", false)) and not sprinting and _melee_t <= 0.0 and not knife_out and not bool(intent.get("mantle", false)) and not action_block
	_tick_ads(delta, want_ads, w)
	# UPDATE 25: the wristwatch is up while check_watch is held; aiming, firing, a reload, a swing or a grenade put it down
	_watch_wanted = bool(intent.get("check_watch", false)) and not bool(intent.get("ads", false)) and not bool(intent.get("fire_held", false)) 		and not _reloading and _melee_t <= 0.0 and not _cooking and not sprinting
	# Swap
	if bool(intent.get("swap", false)) and slots.size() > 1 and _melee_t <= 0.0 and not holstered and not action_block:
		var nxt: int = (current_index + 1) % slots.size()
		if carry_limited:
			nxt = pistol_slot()
		if nxt >= 0 and nxt != current_index:
			_select(nxt)
	var slot_req: int = int(intent.get("slot", -1))
	if slot_req >= 0 and slot_req < slots.size() and slot_req != current_index and not holstered and not action_block and (not carry_limited or carry_allows(slots[slot_req])):
		_select(slot_req)
	w = current()
	if _pending_weapon != null:
		_tick_pending_shot(delta,w,action_block or holstered or hands_mode != &"")
	# Melee
	_tick_melee(delta, (bool(intent.get("melee", false)) or (knife_out and bool(intent.get("fire_pressed", false)))) and not holstered and hands_mode == &"" and not action_block)
	# Grenades / tactical
	_tick_grenade(delta, bool(intent.get("lethal_held", false)) and not action_block)
	if bool(intent.get("tactical", false)) and not action_block:
		_throw_tactical()
	# Reload
	if bool(intent.get("reload", false)) and not action_block:
		start_reload()
	elif _reload_queued and not sprinting:
		_reload_queued = false
		start_reload()
	_tick_reload(delta, bool(intent.get("fire_pressed", false)))
	# Alt-fire (fire-mode selector / underbarrel / volley). Read from the intent, or Input as a fallback.
	var alt: bool = bool(intent.get("alt_fire", false))
	if not intent.has("alt_fire") and InputMap.has_action(&"alt_fire") and not GameState.input_blocked:
		alt = Input.is_action_just_pressed(&"alt_fire")
	if alt and w != null and _swap_t <= 0.0 and _melee_t <= 0.0:
		_alt_fire(w)
	# Fire
	_fired_this_frame = false
	_burst_cd = maxf(0.0, _burst_cd - delta)
	var can_shoot: bool = w != null and not sprinting and _sprint_out_t <= 0.0 and _swap_t <= 0.0 and _melee_t <= 0.0 and not _cooking and not fire_block \
			and not knife_out and _sheath_t <= 0.0
	# A press while the gun is still coming out of a sprint (or early in a slide, or mid-mantle) is remembered and
	# fires the moment it can: the input is never eaten.
	if bool(intent.get("fire_pressed", false)) and w != null and (sprinting or _sprint_out_t > 0.0 or fire_block) and _swap_t <= 0.0 and _melee_t <= 0.0 and not action_block \
			and not knife_out:
		_move_fire_buffer = MOVE_FIRE_BUFFER
	if w != null and w.data.has("bell"):
		_tick_bell(w, delta, can_shoot and bool(intent.get("fire_held", false)), bool(intent.get("fire_pressed", false)))
	elif w != null and w.data.has("gravity"):
		_tick_gravity(w, delta, can_shoot and bool(intent.get("fire_held", false)), can_shoot and bool(intent.get("fire_pressed", false)))
	elif w != null and w.data.has("sunbeam"):
		sun_logic().tick(w, delta, can_shoot and bool(intent.get("fire_held", false)), can_shoot and bool(intent.get("fire_pressed", false)))
	elif w != null and w.data.has("harpoon"):
		harpoon_logic().tick(w, delta, can_shoot and bool(intent.get("fire_held", false)), can_shoot and bool(intent.get("fire_pressed", false)))
	elif can_shoot and _burst_left > 0 and _burst_cd <= 0.0 and w.mag > 0:
		_burst_left -= 1
		_burst_cd = 60.0 / 900.0
		_fire(w)
	elif can_shoot and w.can_fire_heat():
		var mode: String = w.fire_mode
		var pressed: bool = bool(intent.get("fire_pressed", false))
		if pressed and mode != "auto" and _fire_cd > 0.0 and _fire_cd <= FIRE_BUFFER:
			_fire_buffer = FIRE_BUFFER
		var trigger: bool = bool(intent.get("fire_held", false)) if mode == "auto" else (pressed or _fire_buffer > 0.0)
		trigger = trigger or _move_fire_buffer > 0.0
		if trigger and _fire_cd <= 0.0:
			_fire_buffer = 0.0
			_move_fire_buffer = 0.0
			if w.underbarrel_active:
				_fire_underbarrel(w)
			elif w.mag > 0 and (not _reloading or _reload_per_round):
				_cancel_reload()
				if mode == "burst3":
					_burst_left = 2
					_burst_cd = 60.0 / 900.0
				_fire(w)
			elif w.mag <= 0 and bool(intent.get("fire_pressed", false)):
				AudioDirector.play_2d("gun_dry", -4.0)
				_fire_cd = 0.25
				start_reload()
	if w != null:
		var was_hot: bool = w.overheat_lockout > 0.0
		w.tick_heat(delta, _fired_this_frame or (bool(intent.get("fire_held", false)) and _fire_cd > 0.0 and w.can_fire_heat()))
		if not was_hot and w.overheat_lockout > 0.0:
			AudioDirector.play_2d("weapon_overheat", 0.0, 0.0)
			# Overclock Cordial: a heat-bar weapon's overheat vent counts as a full-empty reload (WEAPONS.md 20.2;
			# the OMNI-BLASTER, "heat_per_shot"). A belt gun's overheat is a jam, not a vent, and stays out.
			if w.data.has("heat_per_shot"):
				PerkManager.overclock_reload(player, 1.0)
	if not (bool(intent.get("fire_held", false)) and w != null and w.fire_mode == "auto") and not _fired_this_frame:
		_fire_cd = maxf(_fire_cd, 0.0)
	if not _per_frame():
		_look_in += intent.get("look_delta", Vector2.ZERO) as Vector2   # (per frame: _process takes the frame's own look)
	if animate_per_frame:
		_anim_sprinting = sprinting   # T-133: the viewmodel animates in _process, every rendered frame
	else:
		_animate(delta, sprinting)


## T-133 (smooth motion): the local human's viewmodel animates at the render rate (Player.set_smooth_view).
var animate_per_frame: bool = false
var _anim_sprinting: bool = false


func _process(delta: float) -> void:
	if _per_frame():
		# the look sway reads this frame's own turn: fed per tick it saw a 60 Hz turn as one frame at four times
		# the rate and three at none on a 240 Hz screen, and the sway's cap cut it to a third
		_look_in += player.take_frame_look()
		_animate(delta, _anim_sprinting)


## True when this viewmodel animates in _process (the local human's, with smooth motion).
func _per_frame() -> bool:
	return animate_per_frame and player != null and player.is_local and not player.bot_driven and not mirror


func _select(index: int) -> void:
	current_index = index
	if _sun != null:
		_sun.stop()
	_cancel_reload()
	_reload_queued = false
	_swap_t = SWAP_TIME * (current().draw_mult() if current() != null else 1.0) * float(PerkManager.stat(player.player_id, "swap_time_mult", 1.0))
	if current() != null and current().weapon_class() == &"pistol":
		_swap_t *= Muster.mult(_muster_pid(), "pistol_draw_mult")   # Quick Holster (T-079)
	ads_t = 0.0
	AudioDirector.play_2d("weapon_raise", -6.0)
	_rebuild_gun()


# ---------------------------------------------------------------- firing

func _fire(w: WeaponInstance) -> void:
	if not PerkManager.round_saved(player.player_id, w):   # Twin Barrel III: one shot in four is free (T-075)
		w.mag -= 1
	_fired_this_frame = true
	if blood != null:
		blood.fired()   # T-386
	if w.mag == 0 and w.mag_size() > 1 and not w.data.has("stream"):
		AudioDirector.play_2d("last_round_click", -3.0, 0.0)   # the "last bullet" tell: a light hollow click
	if player.camera != null:
		GLBus.mark_shot(player.player_id, w.is_suppressed())   # read by weapon_fired listeners (the minimap's reveal)
		GLBus.weapon_fired.emit(player.player_id, w.id, w.upgraded, player.camera.global_position, -player.camera.global_basis.z)
	var rpm: float = maxf(1.0, w.f("rpm", 300.0) * float(PerkManager.stat(player.player_id, "fire_rate_mult", 1.0)))
	_fire_cd = minf(_fire_cd, 0.0) + 60.0 / rpm
	if w.data.has("stream"):
		_fire_stream(w)
		_ammo_warnings(w)
		if w.mag <= 0 and w.reserve > 0:
			start_reload()
		return
	if w.data.has("sickle"):
		MoonSickle.throw(self, w)   # T-624: the blade leaves the rail and comes back
		_shot_feedback(w)
		AudioDirector.play_2d("sickle_throw", -3.0, 0.06)
		_report_fire(1, w.id, player.camera.global_position, player.camera.global_position - player.camera.global_basis.z * 2.0)
		if w.mag <= 0 and w.reserve > 0:
			_defer_empty(w, true)
		_ammo_warnings(w)
		return
	if w.data.has("projectile"):
		_fire_projectile(w)
		_shot_feedback(w)
		AudioDirector.play_2d(_fire_key(w), -2.0, 0.1)
		if w.mag <= 0 and w.reserve > 0:
			_defer_empty(w,true)
		_ammo_warnings(w)
		return
	var pellets: int = maxi(1, int(w.data.get("pellets", 1)))
	var cam: Camera3D = player.camera
	var hits: Dictionary = {}   # Zombie -> {dmg, limb, mult}
	var spread: float = spread_deg() * (0.6 if w.fire_mode == "burst3" else 1.0)
	for i: int in pellets:
		var dir: Vector3 = _spread_dir(cam.global_basis, spread)
		_trace(cam.global_position, dir, w, hits)
	var pid: int = player.player_id
	var piercing: bool = bool(w.property("armor_piercing", false)) or bool(w.property("armor_ignore", false))
	var tier_mult: float = PerkManager.shot_mult(pid, ads_t >= 0.95)   # Trigger Tonic III / Hawkeye III (T-075)
	NetMatch.shot_origin = cam.global_position
	NetMatch.shot_dir = -cam.global_basis.z
	for z: Variant in hits.keys():
		var zz: Zombie = z as Zombie
		var h: Dictionary = hits[z]
		var limb: StringName = StringName(h["limb"])
		var pos: Vector3 = h.get("point", zz.global_position + Vector3.UP * 1.6)
		zz.last_hit_bone = str(h.get("bone", ""))
		if limb == &"marke":
			limb = zz.marke_host_limb()   # T-137: the feedback below is the host limb's; the zombie sees "marke"
		var before_hit := zz.hp
		var killed: bool = zz.take_damage(float(h["dmg"]) * tier_mult, StringName(h["limb"]), w.id, pid, &"bullet", piercing)
		preload("res://gravelight/weapons/crucible_hit.gd").confirmed(player, w, zz, before_hit, cam.global_position, pos)
		if not killed and zz.is_active() and PerkManager.shot_is_shock(pid):
			zz.force_stagger()   # Trigger Tonic IV: a shock round knocks it off its feet
		var head: bool = limb == &"head"
		if killed:
			PerkManager.on_bullet_kill(pid, w, head, pos)   # Hawkeye II refunds a round, IV chains a shot on
		GLBus.enemy_hit_feedback.emit(pid, killed, head)
		_on_hit_effects(w, zz, limb, killed, pos)
	if w.has_property("ricochet"):
		_ricochet(w, hits)
	NetMatch.shot_dir = Vector3.ZERO
	_report_fire(0, w.id, cam.global_position, _last_impact)
	var rc: Dictionary = recoil_cfg(w)
	bloom = minf(bloom + float(rc.get("bloom", 1.0)) * (1.0 if pellets == 1 else 0.35), float(rc.get("bloom_max", 6.0)))
	_play_report(w)
	if not w.kit.is_empty():
		_kit_fire_layer(w)
	_glassy_layer(w)
	_shot_feedback(w)
	var cyc_mode: String = str(w.data.get("mode", ""))
	if cyc_mode == "bolt" or cyc_mode == "pump":
		_pending_weapon = w
		_cycle_delay = GLData.table("gunfeel").report.cycle_s
		_cycle_sound = "bolt_cycle" if cyc_mode == "bolt" else "reload_pump"
	_after_shot_anim(w)
	if w.mag <= 0 and w.reserve > 0:
		_defer_empty(w,false)
	_ammo_warnings(w)


var _warned_low: Dictionary = {}


func _play_report(w: WeaponInstance) -> void:
	var db := float(_feel.get("fire_db", -2.0))
	var accent: Dictionary = {} if w.is_suppressed() else GLData.table("gunfeel").report.sidearms.get(String(w.base_id()),{})
	var main := AudioDirector.play_2d(_fire_key(w),db+float(accent.get("gain_db",0)))
	if not accent.is_empty() and main != null:
		main.pitch_scale *= float(accent.pitch)
		AudioDirector.play_2d(accent.tail,accent.tail_db)


func _defer_empty(w: WeaponInstance, launcher: bool) -> void:
	var timing: Dictionary = GLData.table("gunfeel").report
	_pending_weapon = w
	_empty_delay = timing.launcher_empty_s if launcher else timing.empty_s


func _cancel_pending_shot() -> void:
	_pending_weapon = null
	_empty_delay = 0
	_cycle_delay = 0
	_cycle_sound = ""


# Timed actions belong to a held gun. Swapping away and immediately back
# must cancel these too, which an identity check alone cannot guarantee.
func _tick_pending_shot(delta: float,w: WeaponInstance, blocked: bool) -> void:
	if w == null or w != _pending_weapon:
		_cancel_pending_shot()
		return
	if _cycle_delay > 0:
		_cycle_delay -= delta
		if _cycle_delay <= 0 and not blocked:
			AudioDirector.play_2d(_cycle_sound, GLData.table("gunfeel").report.cycle_db)
	if _empty_delay > 0 and not blocked:
		_empty_delay -= delta
		if _empty_delay <= 0 and w.mag <= 0 and w.reserve > 0:
			start_reload()
	if _cycle_delay <= 0 and _empty_delay <= 0:
		_cancel_pending_shot()


## "fire_<base id>" when the bank has it, else the class sound. Cached per weapon so firing builds no strings.
func _fire_key(w: WeaponInstance) -> String:
	if w.is_suppressed():
		var sk: String = WeaponKit.suppressed_sound(w)
		if sk != "":
			return sk
	var base: StringName = w.base_id()
	var k: Variant = _fire_keys.get(base)
	if k == null:
		var own: String = "fire_" + String(base)
		var fallback: String = "gun_launcher" if w.data.has("projectile") else str(SOUND.get(w.weapon_class(), "gun_rifle"))
		k = own if AudioDirector.has_sound(own) else fallback
		_fire_keys[base] = k
	return str(k)


## The compensator's side blast under the shot (attachments).
func _kit_fire_layer(w: WeaponInstance) -> void:
	var fl: String = str(w.kit_mods().get("flash", ""))
	if fl == "comp" or fl == "censer":
		AudioDirector.play_2d(WeaponKit.sound("comp_layer", "kit_comp_blast"), -5.0, 0.06)


func _ammo_warnings(w: WeaponInstance) -> void:
	var total: int = w.mag + w.reserve
	if total == 0:
		GLBus.no_ammo.emit(player.player_id, w.id)
	elif total <= int(ceil((w.mag_size() + w.reserve_max()) * 0.15)) and not _warned_low.get(w.id, false):
		_warned_low[w.id] = true
		GLBus.low_ammo.emit(player.player_id, w.id)
	elif total > int(ceil((w.mag_size() + w.reserve_max()) * 0.15)):
		_warned_low[w.id] = false


func _fire_projectile(w: WeaponInstance) -> void:
	var pd: Dictionary = w.data["projectile"]
	var cam: Camera3D = player.camera
	var dir: Vector3 = _spread_dir(cam.global_basis, spread_deg())
	var p: Projectile = Projectile.new()
	p.kind = StringName(str(pd["kind"]))
	p.weapon_id = w.id
	p.by_player = player.player_id
	p.velocity = dir * float(pd["speed"])
	p.exclude = [player.get_rid()]
	if p.kind == &"bolt":
		p.direct_damage = w.f("damage", 900.0)
		p.ricochets = int(pd.get("ricochets", 1))
		p.chain = int(w.property("chain", 0))
		var chain_cfg: Dictionary = GLData.table("weapons").get("chain", {})
		p.chain_radius = float(chain_cfg.get("radius", 6.0))
		p.chain_mult = float(chain_cfg.get("mult", 0.7))
		p.cfg = {"damage": float(w.property("splash", pd["splash"])), "radius": float(pd["radius"]), "edge_mult": float(pd["edge_mult"]),
			"self_damage_near": float(pd["self_damage"]), "self_near_m": float(pd["self_radius"]), "self_damage_far": 0,
			"sound": "ashlight_splash", "sound_db": 0.0}
	else:
		p.cfg = {"damage": w.f("damage", 1000.0), "radius": float(pd["radius"]), "edge_mult": float(pd["edge_mult"]),
			"self_damage_near": float(pd["self_damage"]), "self_near_m": float(pd["self_radius"]), "self_damage_far": 0,
			"sound": "explosion_large"}
		p.hunting = w.weapon_class() == "launcher"   # T-611: it can bring down a rocket in the sky
		if w.has_property("cluster"):
			p.cluster = w.property("cluster") as Dictionary
	player.get_parent().add_child(p)
	_glassy_layer(w)
	p.global_position = spawn_point(cam.global_position, cam.global_position + dir * _gn((GLData.table("gunfeel") as Dictionary).get("wall", {}), "projectile_ahead"))
	_report_fire(1, w.id, cam.global_position, cam.global_position + dir * 2.0)


## The flamethrower's tick numbers at this round (T-320): the stream's damage per tick and the burn's damage per second
## follow the round's zombie health (tick_frac / burn_frac of it, never under the flat damage / burn_dps), so the fire
## still kills at round 25 instead of tickling. {"tick": dmg, "burn_dps": dps, "burn_s": s, "spread": hops}.
static func stream_numbers(w: WeaponInstance, round_health: float) -> Dictionary:
	var sd: Dictionary = w.data["stream"]
	return {"tick": maxf(w.f("damage", 40.0), round_health * float(sd.get("tick_frac", 0.0))),
		"burn_dps": maxf(float(sd["burn_dps"]), round_health * float(sd.get("burn_frac", 0.0))),
		"burn_s": float(sd["burn_seconds"]), "spread": int(sd.get("spread", 0))}


func _fire_stream(w: WeaponInstance) -> void:
	var sd: Dictionary = w.data["stream"]
	var reach: float = float(w.property("reach", sd["reach"]))
	_fired_this_frame = true
	var cos_cone: float = cos(deg_to_rad(float(sd["cone_deg"]) * 0.5))
	var cam: Camera3D = player.camera
	var fwd: Vector3 = -cam.global_basis.z
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var nums: Dictionary = stream_numbers(w, float(RoundManager.current_health()))
	# T-320: the stream ends at the first wall: the flames stop there and nothing behind it burns
	var wall_q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, cam.global_position + fwd * reach, 1)
	wall_q.exclude = [player.get_rid()]
	var wall_hit: Dictionary = space.intersect_ray(wall_q)
	_stream_len = reach if wall_hit.is_empty() else cam.global_position.distance_to(wall_hit["position"])
	_stream_reach = reach
	for z: Zombie in _director_zombies():
		var chest: Vector3 = z.global_position + Vector3.UP * (0.35 if z.is_crawler else 1.0)
		var to_z: Vector3 = chest - cam.global_position
		var d: float = to_z.length()
		# the cone, plus a body's width near the nozzle (a zombie at arm's length is never "outside" a 9 degree cone)
		if d > reach or (fwd.dot(to_z / maxf(d, 0.01)) < cos_cone and (to_z - fwd * fwd.dot(to_z)).length() > 0.45):
			continue
		if fwd.dot(to_z) < 0.0:
			continue
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, chest, 1 | (1 << 8))
		if not space.intersect_ray(q).is_empty():
			continue
		var before_hit := z.hp
		var killed: bool = z.take_damage(float(nums["tick"]), &"torso", w.id, player.player_id, &"fire")
		preload("res://gravelight/weapons/crucible_hit.gd").confirmed(player, w, z, before_hit, cam.global_position, chest)
		if not killed:
			z.ignite(float(nums["burn_dps"]), float(nums["burn_s"]), player.player_id, int(nums["spread"]))
		else:
			GLBus.enemy_hit_feedback.emit(player.player_id, true, false)
	_flame_t = 0.12
	if w.has_property("burning_ground"):
		_ground_t -= 1.0 / 20.0
		if _ground_t <= 0.0:
			_ground_t = float(GLData.table("weapons").get("burning_ground", {}).get("interval", 0.5))
			_spawn_burning_ground(w, cam.global_position, fwd, reach)
	_flame_snd_t -= 1.0 / 20.0
	if _flame_snd_t <= 0.0:
		_flame_snd_t = 0.25
		AudioDirector.play_2d(_fire_key(w), -6.0, 0.1)
		_report_fire(2, w.id, cam.global_position, cam.global_position + fwd * reach)


# ---------------------------------------------------------------- upgraded-weapon behavior (Crucible)

func _alt_fire(w: WeaponInstance) -> void:
	if w.data.has("gravity"):
		gravity_logic().alt_fire(w)   # the Lodestone's fling (T-105)
		return
	if w.data.has("bell"):
		bell_logic().alt_fire(w)   # the Bell Dome
		return
	if w.has_property("volley"):
		_volley(w)
		return
	var what: StringName = w.toggle_alt()
	if what != &"":
		AudioDirector.play_2d("bolt_cycle", -6.0, 0.0)


## Twin Coffins: alt-fire dumps every loaded barrel at once.
func _volley(w: WeaponInstance) -> void:
	if w.mag <= 0 or _fire_cd > 0.0:
		return
	var shots: int = w.mag
	for i: int in shots:
		_fire(w)
	_fire_cd = 60.0 / maxf(1.0, w.f("rpm", 400.0)) * 2.0
	player.add_recoil(float(RECOIL.get(w.weapon_class(), 4.0)) * float(shots) * 0.5)


## Eight-Ping Benediction underbarrel: a rifle grenade (rocket-style projectile).
func _fire_underbarrel(w: WeaponInstance) -> void:
	if w.underbarrel_ammo <= 0:
		AudioDirector.play_2d("gun_dry", -4.0)
		_fire_cd = 0.3
		return
	var rg: Dictionary = GLData.table("weapons").get("rifle_grenade", {})
	w.underbarrel_ammo -= 1
	_fire_cd = 0.9
	_fired_this_frame = true
	var cam: Camera3D = player.camera
	var dir: Vector3 = _spread_dir(cam.global_basis, 0.5)
	var p: Projectile = Projectile.new()
	p.kind = &"rocket"
	p.weapon_id = w.id
	p.by_player = player.player_id
	p.velocity = dir * float(rg.get("speed", 30.0))
	p.exclude = [player.get_rid()]
	p.cfg = {"deep_source": "rifle_grenade", "damage": float(rg.get("damage", 300)), "radius": float(rg.get("radius", 3.5)), "edge_mult": float(rg.get("edge_mult", 0.3)),
		"self_damage_near": float(rg.get("self_damage", 50)), "self_near_m": float(rg.get("self_radius", 3.0)), "self_damage_far": 0,
		"sound": "explosion_large"}
	player.get_parent().add_child(p)
	p.global_position = spawn_point(cam.global_position, cam.global_position + dir * _gn((GLData.table("gunfeel") as Dictionary).get("wall", {}), "projectile_ahead"))
	_report_fire(1, w.id, cam.global_position, cam.global_position + dir * 2.0)
	_vm_kick(1.6)
	player.add_recoil(3.0)
	AudioDirector.play_2d("gun_launcher", -4.0, 0.1)
	_glassy_layer(w)


## Per-zombie on-hit bonuses for upgraded bullets.
func _on_hit_effects(w: WeaponInstance, z: Zombie, limb: StringName, killed: bool, head_pos: Vector3) -> void:
	if killed and blood != null and player.camera != null:
		blood.kill_at(head_pos, player.camera.global_position)   # T-386: a close kill splashes the gun
	if not w.kit.is_empty():
		var eye: Vector3 = player.camera.global_position if player.camera != null else player.global_position
		WeaponKit.on_hit(w, z, killed, eye.distance_to(head_pos), player.player_id)
	if not w.upgraded and not w.has_property("frost"):   # (T-624: the Frost Fan is cold before the Crucible touches it)
		return
	var pid: int = player.player_id
	if killed:
		var pop: Variant = w.property("headshot_pop")
		if pop is Dictionary and limb == &"head":
			var pd: Dictionary = pop
			Explosion.detonate(player, head_pos, {"damage": float(pd.get("dmg", 300)), "radius": float(pd.get("r", 2.0)),
				"edge_mult": 0.5, "self_damage_near": 0, "self_damage_far": 0, "sound": "headshot", "sound_db": -2.0}, pid, w.id)
		return
	var inc: Variant = w.property("incendiary")
	if inc is Dictionary:
		z.ignite(float((inc as Dictionary).get("dps", 60)), float((inc as Dictionary).get("dur", 3.0)), pid)
	var frost: Variant = w.property("frost")
	if frost is Dictionary:
		z.apply_frost(float((frost as Dictionary).get("slow", 0.3)), float((frost as Dictionary).get("dur", 2.0)))
	if randf() < float(w.property("stagger", 0.0)):
		z.force_stagger()
	if randf() < float(w.property("sever_chance", 0.0)):
		z.become_crawler()
	if w.has_property("hollow_point") and limb == &"legs" and randf() < 0.35:
		z.become_crawler()


## Last Rites: each round bounces once toward the nearest other zombie within 8 m, at 50% damage.
func _ricochet(w: WeaponInstance, hits: Dictionary) -> void:
	var cfg: Dictionary = GLData.table("weapons").get("ricochet", {})
	var radius: float = float(cfg.get("radius", 8.0))
	var mult: float = float(cfg.get("mult", 0.5))
	var origin: Vector3 = _last_impact
	var best: Zombie = null
	var best_d: float = radius
	for z: Zombie in _director_zombies():
		if hits.has(z):
			continue
		var d: float = origin.distance_to(z.global_position + Vector3.UP)
		if d < best_d:
			best_d = d
			best = z
	if best == null:
		return
	var before_hit := best.hp
	var killed: bool = best.take_damage(w.f("damage", 120.0) * mult, &"torso", w.id, player.player_id, &"bullet")
	preload("res://gravelight/weapons/crucible_hit.gd").confirmed(player, w, best, before_hit, origin, best.global_position + Vector3.UP)
	GLBus.enemy_hit_feedback.emit(player.player_id, killed, false)
	Effects.tracer(origin, best.global_position + Vector3.UP, true, w.weapon_class())
	Effects.blood(best.global_position + Vector3.UP * 1.2, Vector3.UP)


## Furnace Warrant: leaves a patch of burning ground where the stream lands.
func _spawn_burning_ground(w: WeaponInstance, from: Vector3, fwd: Vector3, reach: float) -> void:
	var bg: Variant = w.property("burning_ground")
	if not (bg is Dictionary):
		return
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var aim_end: Vector3 = from + fwd * reach
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, aim_end, 1)
	var hit: Dictionary = space.intersect_ray(q)
	var point: Vector3 = hit["position"] if not hit.is_empty() else aim_end
	var down: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(point + Vector3.UP * 0.5, point + Vector3.DOWN * 4.0, 1)
	var floor_hit: Dictionary = space.intersect_ray(down)
	if floor_hit.is_empty():
		return
	var g: BurningGround = BurningGround.new()
	g.dps = float((bg as Dictionary).get("dps", 150))
	g.duration = float((bg as Dictionary).get("dur", 4.0))
	g.radius = float(GLData.table("weapons").get("burning_ground", {}).get("radius", 1.6))
	g.by_player = player.player_id
	g.weapon_id = w.id
	player.get_parent().add_child(g)
	g.global_position = floor_hit["position"]


## Upgraded weapons get a low glassy hum under every shot.
func _glassy_layer(w: WeaponInstance) -> void:
	if not w.upgraded:
		return
	var sl: Dictionary = GLData.table("weapons").get("sound_layer", {})
	var ap: AudioStreamPlayer = AudioDirector.play_2d(str(sl.get("name", "nachtglas_layer")), float(sl.get("db", -10.0)), 0.0)
	var pitch: float = float(sl.get("pitch", 1.0))
	if ap != null and pitch != 1.0:   # 1.0 keeps the bank's own pitch range
		ap.pitch_scale = pitch


func _spread_dir(basis: Basis, spread: float) -> Vector3:
	var fwd: Vector3 = -basis.z
	if spread <= 0.001:
		return fwd
	var r: float = sqrt(randf()) * deg_to_rad(spread)
	var a: float = randf() * TAU
	return (fwd + basis.x * sin(a) * tan(r) + basis.y * cos(a) * tan(r)).normalized()


var _last_impact: Vector3 = Vector3.ZERO


## One ray with penetration. Accumulates damage per zombie into `hits`.
func _trace(origin: Vector3, dir: Vector3, w: WeaponInstance, hits: Dictionary) -> void:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var exclude: Array[RID] = [player.get_rid()]
	exclude.append_array(CloseQuarters.held_rids(player))   # T-355: the body in your own arm takes none of your shots (teammates' do hit it)
	var pierce: int = int(w.data.get("penetration", 0)) + int(w.property("kit_penetration", 0))
	var from: Vector3 = origin
	var end_point: Vector3 = origin + dir * SHOT_RANGE
	var last_hit: Vector3 = end_point
	var fx: GunFx = GunFx.get_for(self)
	var passes: int = pierce + 1
	var decor_passes: int = 0
	while passes > 0:
		passes -= 1
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, end_point, MASK_SHOT, exclude)
		q.collide_with_areas = true
		var res: Dictionary = space.intersect_ray(q)
		if res.is_empty():
			break
		var pos: Vector3 = res["position"]
		last_hit = pos
		var col: Object = res["collider"]
		if col is StaticBody3D and col.is_in_group(&"hostile_armour"):
			col.ground_hit(pos,w.f("damage",50.0)*w.falloff(origin.distance_to(pos)),player.player_id,0.0,w.id)
		if DecorHit.is_decor(col):
			# set dressing that reacts (a bottle shatters, a lamp swings; T-053): local presentation, and the shot
			# carries on through it without spending a penetration
			DecorHit.hit(col, pos, dir)
			exclude.append((col as CollisionObject3D).get_rid())
			from = pos + dir * 0.02
			decor_passes += 1
			if decor_passes <= DecorHit.MAX_PER_SHOT:
				passes += 1
			continue
		if col is Hitbox:
			var hb: Hitbox = col as Hitbox
			var z: Zombie = hb.enemy as Zombie
			if z == null or not z.is_active():
				exclude.append(hb.get_rid())
				continue
			# the Marke (T-137): the weapon's multiplier is the host limb's (the hand's arms, the forehead's head);
			# the zombie adds the Marke's own x on top and continues the hit on that limb
			var wl: StringName = z.marke_host_limb() if hb.limb == &"marke" else hb.limb
			var mult: float = w.limb_mult(wl)
			if wl == &"head":
				mult *= float(PerkManager.stat(player.player_id, "head_damage_mult", 1.0))
			if hb.limb == &"marke":
				mult *= 1.0001   # the Marke box wins a tie with the limb box it sits in
			var dmg: float = w.f("damage", 50.0) * w.falloff(origin.distance_to(pos)) * mult
			var cur: Dictionary = hits.get(z, {"dmg": 0.0, "limb": "torso", "mult": 0.0})
			cur["dmg"] = float(cur["dmg"]) + dmg
			if mult > float(cur["mult"]):
				cur["mult"] = mult
				cur["limb"] = String(hb.limb)
				cur["bone"] = hb.bone
				cur["point"] = pos
			hits[z] = cur
			if z.enemy_id == &"glasshide" and (hb.limb == &"torso" or hb.limb == &"arms"):
				if fx != null:
					fx.nachtglas_spark(pos, -dir)       # the crystal plates throw glints, not blood
			else:
				Effects.zombie_hit(pos, -dir, w.id, w.upgraded)   # T-095: blood + the Nachtglas spark on a taught gun
				if fx != null:
					fx.blood_mist(pos, -dir)
			for rid: RID in z.hitbox_rids():
				exclude.append(rid)
			from = pos + dir * 0.05
		else:
			var target: Node = shootable_of(col)
			if target != null:
				notify_shot(target, w.id, w.upgraded, player.player_id)
			var surf: String = GunFx.surface_of(col, pos, res["normal"], space)
			Effects.impact(pos, res["normal"], surf, col)
			if fx != null:
				fx.impact(pos, res["normal"], col, surf)
			break
	_last_impact = last_hit
	Effects.tracer(_muzzle_world().origin, last_hit, w.upgraded, w.weapon_class(), not mirror and player != null and player.is_local)


## Quest objects (bells, the drummer) are Area3Ds on the hitbox layer with an on_shot() method on
## themselves or their parent. Returns that node, or null.
static func shootable_of(col: Object) -> Node:
	var n: Node = col as Node
	if n == null:
		return null
	if n.has_method("on_shot"):
		return n
	if n.get_parent() != null and n.get_parent().has_method("on_shot"):
		return n.get_parent()
	return null


static func notify_shot(target: Node, weapon_id: StringName, upgraded: bool, by_player: int) -> void:
	if Net.is_client():
		if Net.session != null:
			Net.session.send_shootable(target, weapon_id, upgraded)   # quest targets live on the host
		return
	target.call("on_shot", weapon_id, upgraded, by_player)
	var tid: StringName = StringName(str(target.get("target_id"))) if target.get("target_id") != null else StringName(target.name)
	GLBus.shootable_hit.emit(tid, weapon_id, upgraded, by_player)


# ---------------------------------------------------------------- Totenglocke (wind and toll, T-048)

## The bell's logic lives in Totenglocke (tap = toll, hold = wind for the Great Toll, alt = Bell Dome).
func _tick_bell(w: WeaponInstance, delta: float, held: bool, pressed: bool) -> void:
	bell_logic().tick(w, delta, held, pressed)


func bell_logic() -> Totenglocke:
	if _bell == null:
		_bell = Totenglocke.new(self)
	return _bell


## The Lodestone (T-105): tap = lift, tap again = slam, alt = fling.
func _tick_gravity(w: WeaponInstance, delta: float, held: bool, pressed: bool) -> void:
	gravity_logic().tick(w, delta, held, pressed)


## The Suncatcher's logic for this holder (T-624).
func sun_logic() -> Suncatcher:
	if _sun == null:
		_sun = Suncatcher.new(self)
	return _sun


## The Undertow's logic for this holder (T-153).
func harpoon_logic() -> Undertow:
	if _harpoon == null:
		_harpoon = Undertow.new(self)
	return _harpoon


func gravity_logic() -> Lodestone:
	if _lode == null:
		_lode = Lodestone.new(self)
	return _lode


func start_reload() -> void:
	var w: WeaponInstance = current()
	if w == null or _reloading or w.reserve <= 0 or w.mag >= w.mag_size() or _melee_t > 0.0 or knife_out:
		return
	if _sprinting and not sprint_reload_allowed(w):
		# Sprinting and reloading don't mix for this gun: remember the request and start when the sprint ends.
		# (An SMG, a pistol or a gun on a Paratrooper Sling reloads on the run, T-083.)
		_reload_queued = true
		return
	_reload_queued = false
	_reloading = true
	if blood != null:
		blood.reload()   # T-386: the hands wipe some of the blood off
	ads_t = minf(ads_t, 0.4)
	# Overclock Cordial: the start of any reload may release a static burst (once per reload, so a bolt or
	# shell-by-shell reload counts on its first round only; later rounds go through _tick_reload).
	PerkManager.overclock_reload(player, PerkManager.overclock_spent(w.mag, w.mag_size()))
	var mult: float = player.reload_mult() * float(w.property("reload_mult", 1.0))
	if bool(w.data.get("per_round_reload", false)) and not (w.mag == 0 and w.weapon_class() == &"bolt"):
		_reload_per_round = true
		_reload_t = w.f("reload_partial", 0.5) * mult
	else:
		_reload_per_round = false
		_reload_t = (w.f("reload_empty", 2.5) if w.mag == 0 else w.f("reload_partial", 2.0)) * mult
	_on_reload_started(w)
	_set_reload_cues()
	if WeaponKit.has_option(w, "mag", "drum"):
		AudioDirector.play_2d(WeaponKit.sound("drum_reload", "kit_drum_wind"), -4.0, 0.0)
	if _cues.is_empty():
		AudioDirector.play_2d("reload_start", -5.0)


func _tick_reload(delta: float, fire_pressed: bool) -> void:
	if not _reloading:
		return
	var w: WeaponInstance = current()
	if w == null:
		_cancel_reload()
		return
	if _reload_per_round and fire_pressed and w.mag > 0:
		_cancel_reload()
		return
	if _sprinting and not sprint_reload_allowed(w):
		# Sprint cancels the reload. Ammo only moves when a step completes, so nothing is lost or duplicated:
		# a magazine-style reload keeps the old mag's count, a round-by-round reload keeps the shells
		# already inserted (the one in hand goes back to the reserve). SMGs, pistols and slung guns carry on.
		_cancel_reload()
		return
	_reload_t -= delta
	_tick_reload_cues()
	if _reload_t > 0.0:
		return
	_flush_reload_cues()
	var frac_before: float = 1.0   # T-129: what was left in the mag (Trigger Tonic IV)
	if _reload_per_round:
		var add: int = mini(1, w.reserve)
		w.mag += add
		w.reserve -= add
		if _cues.is_empty():
			AudioDirector.play_2d("reload_end", -8.0)
		if w.mag < w.mag_size() and w.reserve > 0:
			_reload_t = w.f("reload_partial", 0.5) * player.reload_mult() * float(w.property("reload_mult", 1.0))
			_on_round_loaded()
			_cue_i = 0
			return
	else:
		frac_before = float(w.mag) / float(maxi(1, w.mag_size()))
		var take: int = mini(w.mag_size() - w.mag, w.reserve)
		w.mag += take
		w.reserve -= take
		if _cues.is_empty():
			AudioDirector.play_2d("reload_end", -4.0)
	_reloading = false
	_reload_per_round = false
	PerkManager.reload_finished(player.player_id, frac_before)   # Trigger Tonic III's fresh clip, IV's shock rounds
	_on_reload_finished()


func _cancel_reload() -> void:
	var was: bool = _reloading
	_reloading = false
	_reload_per_round = false
	# Pending cues (mag in, bolt forward...) must not play for a reload that never finished.
	_cues = []
	_cue_i = 0
	if was:
		_on_reload_cancelled()


## Picks the sound cues for the reload that just started (kind from the viewmodel, see RELOAD_CUES).
func _set_reload_cues() -> void:
	_cue_i = 0
	if _reload_per_round:
		_cues = RELOAD_CUES.get(_reload_kind + "_round", RELOAD_CUES.get(_reload_kind, [])) as Array
		return
	_cues = RELOAD_CUES.get(_reload_kind, []) as Array
	if _reload_started_empty and RELOAD_CUES.has(_reload_kind + "_empty"):
		_cues = _cues + (RELOAD_CUES[_reload_kind + "_empty"] as Array)


func _tick_reload_cues() -> void:
	if _cue_i >= _cues.size():
		return
	var p: float = 1.0 - _reload_t / maxf(0.05, _reload_total)
	while _cue_i < _cues.size() and p >= float((_cues[_cue_i] as Array)[0]):
		AudioDirector.play_2d(str((_cues[_cue_i] as Array)[1]), -4.0)
		_cue_i += 1


## A reload can finish within one long frame: play whatever cues are still pending.
func _flush_reload_cues() -> void:
	while _cue_i < _cues.size():
		AudioDirector.play_2d(str((_cues[_cue_i] as Array)[1]), -4.0)
		_cue_i += 1


# ---------------------------------------------------------------- melee

func _melee_data() -> Dictionary:
	return GLData.table("weapons")["melee"][String(melee_id)]


func _tick_melee(delta: float, pressed: bool) -> void:
	var K: Dictionary = CloseQuarters.knife()   # T-355: the literals here are melee.json "knife" (Classic = today's numbers)
	if _melee_t > 0.0:
		_melee_t -= delta
		var md: Dictionary = _melee_data()
		var sw: float = _melee_swing if _melee_swing > 0.0 else float(md["swing"])
		if _melee_hit_pending and _melee_t <= sw - _melee_delay:
			_melee_hit_pending = false
			_melee_strike(md)
		if _melee_t <= 0.0:
			_melee_end_msec = Time.get_ticks_msec()
		return
	if not pressed or _cooking:
		return
	var md2: Dictionary = _melee_data()
	_cancel_reload()
	# T-412: Cutthroat Kirsch's quicker swing: the swing and its strike moment scale together (1.0 without the tonic)
	var pid: int = player.player_id
	var sm: float = Cutthroat.swing_mult(pid)
	_melee_swing = float(md2["swing"]) * sm
	_melee_delay = float(K.get("strike_delay_s", 0.13)) * sm
	_melee_t = _melee_swing
	_melee_hit_pending = true
	AudioDirector.play_2d(str(md2.get("sound_swing", "knife_swing")), -4.0)   # literal-ok: the knife's swing as it was (the mix, not a T-355 tunable); T-412 the Bowie's own
	_report_fire(3, melee_id, player.camera.global_position, player.camera.global_position - player.camera.global_basis.z)   # literal-ok: fire kind 3 = melee (RemoteBody.fire)
	var lunged: bool = false
	var target: Zombie = _melee_target(_knife_cap(float(md2["lunge_range"]), K, "lunge_range_cap_m") * Cutthroat.lunge_range_mult(pid), float(K.get("lunge_cone_deg", 40.0)))
	if target != null:
		var d: float = player.global_position.distance_to(target.global_position)
		if d > float(md2["reach"]) * float(K.get("lunge_min_gap_mult", 0.8)):
			player.lunge_toward(target.global_position, minf(_knife_cap(float(md2["lunge_distance"]), K, "lunge_distance_cap_m") * Cutthroat.lunge_distance_mult(pid),
				d - float(K.get("lunge_stop_m", 0.9))))
			lunged = true
	melee_variant = KnifeAnim.next_variant(melee_variant, float(Time.get_ticks_msec() - _melee_end_msec) / 1000.0, lunged)


## A knife row's number under melee.json knife.<cap_key> when that is above 0 (Heavy's shorter lunge), else the row's.
static func _knife_cap(v: float, K: Dictionary, cap_key: String) -> float:
	var cap: float = float(K.get(cap_key, 0.0))
	return minf(v, cap) if cap > 0.0 else v


func _melee_strike(md: Dictionary) -> void:
	var K: Dictionary = CloseQuarters.knife()
	var reach: float = float(md["reach"]) + float(K.get("strike_reach_pad_m", 0.4))
	var cos_arc: float = cos(deg_to_rad(float(md["arc_deg"]) * 0.5))
	var dmg: float = float(md["damage"])
	if GameState.player_has_trait(player.player_id, &"dutch"):
		dmg *= float(GLData.table("player")["traits"]["dutch_melee_mult"])
	dmg *= Muster.mult(_muster_pid(), "melee_damage_mult")   # Whetstone (T-079)
	var fwd: Vector3 = -player.global_basis.z
	var candidates: Array = []
	for z: Zombie in _director_zombies():
		if z.state == Zombie.State.HELD:
			continue   # T-355: a body in someone's arm is not a knife target
		var to_z: Vector3 = z.global_position - player.global_position
		var flat: Vector3 = Vector3(to_z.x, 0, to_z.z)
		if flat.length() > reach + float(K.get("strike_slack_m", 0.3)) or absf(to_z.y) > float(K.get("strike_max_dy_m", 1.6)):
			continue
		if flat.length() > float(K.get("strike_point_blank_m", 0.4)) and fwd.dot(flat.normalized()) < cos_arc:
			continue
		candidates.append([flat.length(), z])
	candidates.sort_custom(func(a: Array, b: Array) -> bool: return float(a[0]) < float(b[0]))
	var hit_any: bool = false
	# T-412: Cutthroat Kirsch: x damage, Last Rites' execute (Cutthroat.strike_damage), Two Throats' cleave (+targets)
	for i: int in mini(int(md["targets"]) + Cutthroat.extra_targets(player.player_id), candidates.size()):
		var z2: Zombie = candidates[i][1]
		var killed: bool = z2.take_damage(Cutthroat.strike_damage(player.player_id, dmg, z2), &"torso", melee_id, player.player_id, &"melee")
		if blood != null:
			blood.melee(killed)   # T-386
		GLBus.enemy_hit_feedback.emit(player.player_id, killed, false)
		Effects.blood(z2.global_position + Vector3.UP * float(K.get("blood_h_m", 1.2)), fwd)
		KnifeGore.on_hit(z2, killed, player, fwd, melee_id, melee_variant)   # T-412: the cut, the artery, the lens
		Cutthroat.on_hit(player, z2, killed, melee_id)
		hit_any = true
	if hit_any:
		AudioDirector.play_2d(str(md.get("sound_hit", "knife_hit")), -2.0)
		if KnifeAnim.enabled and player.is_local and not player.is_bot and player.has_method(&"kick_camera"):
			var hk: Array = KnifeAnim.hit_kick(melee_id)   # T-412: the camera nudge when it lands
			var yaw: float = 0.0 if melee_variant == KnifeAnim.STAB else float(hk[1])
			player.kick_camera(-float(hk[0]), yaw, 0.0, float(hk[2]), float(hk[3]), 0.0)


## The lunge's target: CloseQuarters.pick_target over the director's zombies from the eye (a half-angle cone;
## with knife.needs_line_of_sight, never one behind a wall or outside a barricade's boards).
func _melee_target(max_range: float, cone_deg: float) -> Zombie:
	var space: PhysicsDirectSpaceState3D = null
	if bool(CloseQuarters.knife().get("needs_line_of_sight", false)) and player.is_inside_tree():
		space = player.get_world_3d().direct_space_state
	return CloseQuarters.pick_target(_director_zombies(), player.camera.global_position, -player.camera.global_basis.z, max_range, cone_deg, space, [player.get_rid()])


func _director_zombies() -> Array[Zombie]:
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir == null:
		return []
	return dir.active_zombies()


# ---------------------------------------------------------------- grenades

func _tick_grenade(delta: float, held: bool) -> void:
	var cfg: Dictionary = GLData.table("weapons")["lethal"]["frag"]
	if _cooking:
		_cook_t += delta
		if _cook_t >= float(cfg["fuse"]):
			_cooking = false
			Explosion.detonate(player, player.global_position + Vector3.UP, cfg, player.player_id)
			return
		if not held:
			_cooking = false
			_throw(cfg)
		return
	if held and grenades > 0 and _melee_t <= 0.0:
		_cooking = true
		_cook_t = 0.0
		grenades -= 1
		_cancel_reload()
		AudioDirector.play_2d("grenade_pin", -4.0)
		_throw_anim_start()


func _throw(cfg: Dictionary) -> void:
	var g: Grenade = Grenade.new()
	g.fuse = float(cfg["fuse"]) - _cook_t
	g.cfg = cfg
	g.by_player = player.player_id
	player.get_parent().add_child(g)
	var cam: Camera3D = player.camera
	g.global_position = spawn_point(cam.global_position, cam.global_position - cam.global_basis.z * 0.6 + Vector3.DOWN * 0.1)
	g.linear_velocity = -cam.global_basis.z * float(cfg["throw_speed"]) + Vector3.UP * 3.0 + player.velocity * 0.5
	g.add_collision_exception_with(player)
	_throw_t = 0.25
	_throw_released(g.global_position, &"frag")
	# (the throw's origin is the spawn point now, its end along the throw: a remote body puts its hand there; T-288)
	_report_fire(4, &"frag", g.global_position, g.global_position + g.linear_velocity.normalized())


# ---------------------------------------------------------------- T-288: the throw, animated
# Presentation only: the grenade still leaves on the release of the button, from the same point at the same speed
# (_throw above); the cook still starts on the press. The left arm is animated round those two moments:
#   the press:   the grenade comes up to the gun hand, which pulls the pin (the ring drops away), then the arm
#                draws back and holds the grenade up by the head (the cook pose; it trembles as the fuse runs down);
#   the release: the hand is put ON the spawn point's spot in the viewmodel (vm_target: the same ray from the eye) and
#                the grenade leaves it there; the spoon flies off; the arm follows through forward and down and comes
#                back to the gun in the existing 0.25 s (_throw_t), which never blocked anything and still does not.
# The Siren Gramophone (the tactical) gets the same follow-through. Per-frame work only while cooking or throwing.
# `throw_anim` false: the old two-pose snap (the before, for A/B and tests).
static var throw_anim: bool = OS.get_environment("CZ_T288_OFF") == ""
const PIN_S: float = 0.2            # the pin pull, from the press
const DRAW_S: float = 0.22          # then the draw back into the cook pose
const THROW_S: float = 0.25         # the follow-through (the existing _throw_t)
const POSE_PIN: Vector3 = Vector3(0.035, -0.13, -0.3)       # the grenade at the gun hand's knuckles
const POSE_PIN_ROT: Vector3 = Vector3(0.35, -0.5, 0.15)
const POSE_BACK: Vector3 = Vector3(-0.13, 0.03, -0.29)      # drawn back up by the head, the cook (top left of the view)
const POSE_BACK_ROT: Vector3 = Vector3(0.85, 0.55, 0.45)
const FOLLOW_OFF: Vector3 = Vector3(0.12, -0.24, -0.04)     # where the follow-through ends, from the release point
var _rel_pos: Vector3 = Vector3(0.0, -0.06, -0.45)          # the release point in rig space (set at each release)
var _throw_kind: StringName = &"frag"
var _pin_pulled: bool = false
## Read by the tools and tests: the last release, in rig space, and when it happened.
var last_release_rig: Vector3 = Vector3.INF
var last_release_msec: int = -1


func _throw_anim_start() -> void:
	_pin_pulled = false
	_throw_kind = &"frag"
	_set_prop_part("Pin", true)
	_set_prop_part("Spoon", true)


func _throw_anim_reset() -> void:
	_throw_t = 0.0
	_pin_pulled = false
	if _frag_prop != null:
		_frag_prop.hide()


func _set_prop_part(part: String, on: bool) -> void:
	if _frag_prop == null:
		return
	var n: Node3D = _frag_prop.get_node_or_null(part) as Node3D
	if n != null:
		n.visible = on


## The release: where the hand must be (the spawn point's spot in the viewmodel), the spoon off the grenade.
func _throw_released(spawn_world: Vector3, kind: StringName) -> void:
	_throw_kind = kind
	_rel_pos = vm_target(spawn_world) if _rig != null else _rel_pos
	last_release_rig = _rel_pos
	last_release_msec = Time.get_ticks_msec()
	if kind == &"frag" and _frag_prop != null and _frag_prop.visible and throw_anim and player != null and player.is_local:
		var spoon: Node3D = _frag_prop.get_node_or_null("Spoon") as Node3D
		if spoon != null and spoon.visible:
			_spawn_debris(spoon, Vector3(1.4, 2.2, 0.4), false)
			spoon.visible = false


## Pure: the left hand's place in rig space at a moment of the throw. `cook_t` seconds since the press while cooking
## (`cooking` true), else `throw_left` seconds left of the follow-through from `rel`; `gun` is where the hand rests
## on the gun. Returns [position, euler].
static func throw_pose(cooking: bool, cook_t: float, throw_left: float, rel: Vector3, gun: Vector3) -> Array:
	if cooking:
		if cook_t < PIN_S:
			var a: float = smoothstep(0.0, 1.0, cook_t / PIN_S)
			return [gun.lerp(POSE_PIN, a), Vector3.ZERO.lerp(POSE_PIN_ROT, a)]
		var b: float = smoothstep(0.0, 1.0, clampf((cook_t - PIN_S) / DRAW_S, 0.0, 1.0))
		return [POSE_PIN.lerp(POSE_BACK, b), POSE_PIN_ROT.lerp(POSE_BACK_ROT, b)]
	var q: float = 1.0 - clampf(throw_left / THROW_S, 0.0, 1.0)   # 0 at the release, 1 when the gun has the hand back
	var end: Vector3 = rel + FOLLOW_OFF
	if q < 0.5:
		var c: float = 1.0 - pow(1.0 - q / 0.5, 2.0)   # fast out of the release, slowing at the end of the swing
		return [rel.lerp(end, c), Vector3(0.6, 0.2, 0.0).lerp(Vector3(-0.3, -0.4, -0.5), c)]
	var d: float = smoothstep(0.0, 1.0, (q - 0.5) / 0.5)
	return [end.lerp(gun, d), Vector3(-0.3, -0.4, -0.5).lerp(Vector3.ZERO, d)]


func _throw_hand(delta: float) -> Transform3D:
	var gun: Vector3 = Vector3(-0.2, -0.35, -0.2)
	if _model != null and _model.has_node("LeftHand"):
		gun = (_vm.transform * _gun.transform * _model.transform) * (_model.get_node("LeftHand") as Node3D).position
	if not _cooking:
		_throw_t = maxf(0.0, _throw_t - delta)
	var pose: Array = throw_pose(_cooking, _cook_t, _throw_t, _rel_pos, gun)
	var pos: Vector3 = pose[0]
	var rot: Vector3 = pose[1]
	if _cooking and _cook_t > PIN_S + DRAW_S:
		# holding a live grenade: a tremor that grows as the fuse runs down (the last 1.5 s)
		var left: float = cook_left()
		var k: float = 0.002 + 0.006 * clampf(1.0 - left / 1.5, 0.0, 1.0)
		pos += Vector3(sin(_cook_t * 37.0), sin(_cook_t * 29.0 + 1.3), 0.0) * k
	if _cooking and not _pin_pulled and _cook_t >= PIN_S * 0.6:
		# the gun hand's thumb hooks the ring: it drops away
		_pin_pulled = true
		var pin: Node3D = _frag_prop.get_node_or_null("Pin") as Node3D if _frag_prop != null else null
		if pin != null and pin.visible and player != null and player.is_local:
			_spawn_debris(pin, Vector3(0.6, 0.4, 0.3), false)
		_set_prop_part("Pin", false)
	var lh: Transform3D = Transform3D(Basis.from_euler(rot), pos)
	var released: bool = not _cooking
	if _frag_prop != null:
		# the grenade is in the hand until the release frame; from then on the real one flies (a tactical's follow-
		# through is an empty hand: the lure left on the press, as before)
		_frag_prop.visible = _throw_kind == &"frag" and not released
		_frag_prop.transform = lh * Transform3D(Basis(), Vector3(-0.01, 0.03, -0.03))
	return lh


# ---------------------------------------------------------------- viewmodel
# The viewmodel is a WeaponModels model held by two procedurally posed arms (two-bone IK to fixed
# shoulders). Reloads, bolt/pump cycling and slide blowback are procedural part animations driven by
# the gameplay timers above, which stay authoritative.

const HeldPresentation = preload("res://gravelight/weapons/held_presentation.gd")
var _presentation: HeldPresentation = HeldPresentation.new()
var _presentation_busy: bool = false

const SHOULDER_R: Vector3 = Vector3(0.24, -0.4, 0.16)
const SHOULDER_L: Vector3 = Vector3(-0.27, -0.48, 0.1)
const UPPER_ARM: float = 0.34
const FOREARM: float = 0.34
# Arm geometry in rig metres. The small overlaps close the sleeve seams at full flexion.
const ELBOW_POLE := Vector3(0.8, -1.0, 0.3)
const CUFF_OVERLAP := 0.01
const ELBOW_OVERLAP := 0.018
const MIN_LIMB_LENGTH := 0.01
const LIMB_AXIS_EPSILON_SQ := 0.001

var _model: Node3D
var _parts: Dictionary = {}          # name -> Node3D (moving parts)
var _rest: Dictionary = {}           # name -> Transform3D
var _reload_kind: String = "mag"
var _reload_total: float = 1.0
var _reload_started_empty: bool = false
var _bolt_open: float = 0.0          # 0..1 (bolt rifles hold the bolt open while loading rounds)
var _cycle_t: float = 0.0            # post-shot bolt / pump cycle
var _cycle_total: float = 0.0
var _cycle_ejected: bool = false
var _cycle_weapon: StringName = &""   # T-354: the gun the cycle's case came from (a swap flushes it)
var _blowback_t: float = 0.0
var _throw_t: float = 0.0
var _support_b: float = 1.0          # T-629: 1 while the left hand is on the gun (the arm comes from under it)
var _hand_r: Node3D
var _hand_l: Node3D
var _arm_r: Array[MeshInstance3D] = []
var _arm_l: Array[MeshInstance3D] = []
var _prop: Node3D                    # the thing in the support hand during a reload (mag, shell, clip, rocket)
var _prop_kind: String = ""
var _frag_prop: Node3D
var _debris: Array = []              # [{node, vel, floor_y, t}]
var _hip: Vector3 = Vector3(0.16, -0.19, -0.3)
var _hip_rot: Vector3 = Vector3.ZERO     # extra hip-only rotation (radians), from data vm_hip_rot
var _reload_tilt: float = 1.0            # how far the gun rolls toward the face while reloading (data vm_reload_tilt)
var _ads: Vector3 = Vector3(0.0, -0.06, -0.2)
var _ads_rot: Vector3 = Vector3.ZERO       # ADS turn that lines the front sight up with the rear (_compute_ads_pose)
## Tools only (ads_check, vm_shots): pose the viewmodel without sway, bob, breathing or kick.
var steady: bool = false
var _sprint_style: String = "rifle"
var _rig: Node3D                            # viewmodel-FOV scale node (see _build_viewmodel)
var _sprint_b: float = 0.0
var _crouch_b: float = 0.0
var _cook_b: float = 0.0
var _bob_amt: float = 0.0
var _idle_t: float = 0.0
var _tilt_s: float = 0.0
var _sway: Vector2 = Vector2.ZERO           # look-lag (yaw, pitch) radians
var _sway_v: Vector2 = Vector2.ZERO
var _sway_acc: float = 0.0
var _sway_show: Vector2 = Vector2.ZERO      # what this frame draws (the spring between two of its 60 Hz steps)
var _vk_p: Vector3 = Vector3.ZERO           # shot kick spring (_vm_kick): position offset and velocity
var _vk_pv: Vector3 = Vector3.ZERO
var _vk_r: Vector3 = Vector3.ZERO           # ... and rotation offset (pitch, yaw, roll)
var _vk_rv: Vector3 = Vector3.ZERO
var _vk_p_acc: float = 0.0
var _vk_p_show: Vector3 = Vector3.ZERO      # what this frame draws of the kick AND the jump / landing spring (summed; tools read it)
var _vk_r_acc: float = 0.0
# UPDATE 25 (T-353): the jump lift and the landing jolt (and the slide / mantle / wall-run jolts that call on_landed)
# on a spring of their own (gunfeel.json jump_land); before, they shared the shot kick's spring and its stiffness.
var _jl_p: Vector3 = Vector3.ZERO
var _jl_pv: Vector3 = Vector3.ZERO
var _jl_r: Vector3 = Vector3.ZERO
var _jl_rv: Vector3 = Vector3.ZERO
var _jl_p_acc: float = 0.0
var _jl_r_acc: float = 0.0
var _forearm_r: MeshInstance3D
var _forearm_l: MeshInstance3D
var _grip_r: Transform3D = Transform3D.IDENTITY   # firing-hand fist in model space
var _grip_r_radius: float = WeaponModels.HAND_R0
var _lh_axis: String = "z"
var _lh_radius: float = 0.024
const VM_LAYER: int = 1 << 19            # render layer 20: first-person viewmodel
const VM_COMPRESS: float = 0.25          # viewmodel shrink toward the eye (anti-clipping, see _update_rig_scale)
var _vm_compress: float = VM_COMPRESS
var _eye_off: Vector3 = Vector3.ZERO     # camera shake h/v offset: the point the rig is compressed toward
var _wall_b: float = 0.0
var _muzzle_proxy: Node3D                # top-level, at the true muzzle: hosts the flame particles
const FLASH_SCALE: Dictionary = {&"pistol": 0.7, &"smg": 0.85, &"assault": 0.95, &"rifle": 1.05, &"bolt": 1.1,
	&"sniper": 1.1, &"shotgun": 1.35, &"lmg": 1.15, &"launcher": 1.5, &"wonder": 1.2}


func _build_viewmodel() -> void:
	if blood == null and player != null and player.is_local and not player.is_bot and not player.is_companion:
		blood = GunBlood.new()
		blood.name = "GunBlood"
		blood.setup((Effects.vfx.get("gore", {}) as Dictionary).get("weapon", {}))
		add_child(blood)
	# Everything first-person lives under _rig, which is scaled (k, k, 1) in camera space. That projects
	# exactly like rendering the viewmodel with its own narrower FOV (data: feel.viewmodel_fov), so guns
	# keep the same size and framing whatever the FOV setting or ADS zoom, and the sight line (the camera
	# axis) is unaffected.
	_rig = Node3D.new()
	_rig.name = "Rig"
	add_child(_rig)
	_vm = Node3D.new()
	_vm.name = "Viewmodel"
	_rig.add_child(_vm)
	_flash_light = OmniLight3D.new()
	_flash_light.light_color = Color(1.0, 0.75, 0.4)
	_flash_light.omni_range = 7.0
	_flash_light.omni_attenuation = 1.4
	_flash_light.light_energy = 0.0
	_flash_light.shadow_enabled = false
	_flash_light.light_cull_mask = 0xFFFFF & ~VM_LAYER    # lights the world, not the gun in your hands
	add_child(_flash_light)
	# UPDATE 25: a soft fill on the hands and the gun only (cull mask = the viewmodel layer), so a dim map does not turn
	# the arms into a black shape; gunfeel.json poses.vm_fill_* (Classic 0 = off, as before)
	_vm_fill = DirectionalLight3D.new()
	_vm_fill.name = "ViewmodelFill"
	_vm_fill.light_cull_mask = VM_LAYER
	_vm_fill.shadow_enabled = false
	_vm_fill.visible = false
	add_child(_vm_fill)
	_muzzle_proxy = Node3D.new()
	_muzzle_proxy.name = "MuzzleProxy"
	_muzzle_proxy.top_level = true
	add_child(_muzzle_proxy)
	_hand_r = WeaponModels.build_hand(false)
	_hand_l = WeaponModels.build_hand(true)
	_rig.add_child(_hand_r)
	_rig.add_child(_hand_l)
	_forearm_r = WeaponModels.build_forearm()
	_forearm_l = WeaponModels.build_forearm()
	_rig.add_child(_forearm_r)
	_rig.add_child(_forearm_l)
	for i: int in 2:
		var a: MeshInstance3D = WeaponModels.build_limb(0.037 if i == 0 else 0.044, 0.044 if i == 0 else 0.05)
		_rig.add_child(a)
		_arm_r.append(a)
		var b: MeshInstance3D = WeaponModels.build_limb(0.037 if i == 0 else 0.044, 0.044 if i == 0 else 0.05)
		_rig.add_child(b)
		_arm_l.append(b)
	_frag_prop = WeaponModels.build(&"frag")
	_rig.add_child(_frag_prop)
	_frag_prop.hide()
	for n: Node in [_hand_r, _hand_l, _forearm_r, _forearm_l, _frag_prop]:
		_set_vm_layer(n)
	for a2: MeshInstance3D in _arm_r + _arm_l:
		_set_vm_layer(a2)
	_watch = Wristwatch.new()
	_watch.build((GLData.table("gunfeel") as Dictionary).get("watch", {}))
	_forearm_l.add_child(_watch)
	_set_vm_layer(_watch)
	_apply_arms()
	_rebuild_gun()
	_rebuild_knife()
	_vm.position = _hip


## T-391: the weapons whose blood GunBlood keeps: the guns held (a last stand's stashed loadout too) and the melee
## weapon. GunBlood stores blood per weapon id, not per gun, so without this a gun handed to the Crucible or traded at
## a wall left its entry behind and the next gun of that kind came out of the wall bloody.
func _blood_keys() -> Array[StringName]:
	var keys: Array[StringName] = [melee_id]
	for w: WeaponInstance in slots:
		keys.append(w.id)
	for sw: Variant in _last_stand_stash.get("slots", []):
		if sw is WeaponInstance:
			keys.append((sw as WeaponInstance).id)
	return keys


func _rebuild_gun() -> void:
	var pt: int = BotProf.t()   # T-385: a measured site (hitch_probe)
	_rebuild_gun_now()
	BotProf.add(&"gun.rebuild", pt)


func _rebuild_gun_now() -> void:
	_cancel_pending_shot()
	_burst_left = 0
	_fire_buffer = 0.0
	_move_fire_buffer = 0.0
	_reload_queued = false
	_presentation.reset()
	if mirror or _vm == null:
		return
	_flush_cycle_casing()
	if _gun != null:
		_gun.queue_free()
	_gun = Node3D.new()
	_gun.name = "Gun"
	_vm.add_child(_gun)
	_parts.clear()
	_rest.clear()
	_clear_prop()
	_bolt_open = 0.0
	_cycle_t = 0.0
	_bell_crank = null
	if _flame != null and is_instance_valid(_flame):
		_flame.queue_free()
	_flame = null
	var w: WeaponInstance = current()
	if blood != null:
		blood.keep_only(_blood_keys())   # T-391: a gun given up (the Crucible, a trade at a wall) takes its blood with it
	if w == null:
		# Empty hands (e.g. the only gun is in the Crucible): keep a muzzle node for effects.
		if blood != null:
			blood.dress(null, &"", GunBlood.GUN)   # T-391: no gun in hand: GunBlood must not go on marking the one that was
		_model = null
		_muzzle = Node3D.new()
		_gun.add_child(_muzzle)
		_flash_mesh = Interactable.add_box(_muzzle, Vector3(0.01, 0.01, 0.01), Vector3.ZERO, Interactable.greybox_mat(Color(0, 0, 0)))
		_flash_mesh.hide()
		_flame = null
		return
	var cos: Dictionary = cosmetic_entry(w.base_id())   # T-302: the chosen camo, the charm and the kill tally
	var camo: StringName = &"" if w.upgraded else StringName(str(cos.get("camo", "")))
	if camo_override != &"" and not w.upgraded:
		camo = camo_override
	WeaponShader._tick_frost()   # T-089: the map's rime on every gun (model_fit frost_by_map)
	var klook: Dictionary = WeaponKitModels.look_of(w)
	var mt: int = BotProf.t()
	_model = WeaponModels.build(w.base_id(), w.upgraded, camo, klook)
	WeaponCosmetics.dress(_model, w.base_id(), cos, str(klook.get("sig", "")))
	BotProf.add(&"gun.rebuild.model", mt)
	_gun.add_child(_model)
	if blood != null:
		blood.dress(_model, w.id, GunBlood.GUN)   # T-386: before the flash and the flame are added under it
	for part: String in ["Mag", "Bolt", "Slide", "Pump", "Cover", "Barrels", "Crank", "Rocket", "Valve"]:
		var n: Node3D = _model.get_node_or_null(part) as Node3D
		if n != null:
			_parts[part] = n
			_rest[part] = n.transform
	var bolt: Node3D = _parts.get("Bolt") as Node3D
	if bolt != null and bolt.get_node_or_null("Handle") != null:
		_parts["Handle"] = bolt.get_node("Handle")
		_rest["Handle"] = (_parts["Handle"] as Node3D).transform
	_bell_crank = _parts.get("Crank") as Node3D
	_reload_kind = str(_model.get_meta("reload", "mag"))
	_resolve_feel(w)
	_grip_r = _model.get_meta("grip_r", Transform3D(Basis(), Vector3(0, -0.04, 0.05)))
	_grip_r_radius = float(_model.get_meta("grip_r_radius", WeaponModels.HAND_R0))
	_lh_axis = str(_model.get_meta("lh_axis", "z"))
	_lh_radius = float(_model.get_meta("lh_radius", 0.024))
	_refresh_grips()
	_muzzle = _model.get_node("Muzzle") as Node3D
	# One flash mesh per gun, reused for every shot (re-aimed and re-scaled per shot in _on_shot_fx).
	_flash_t = 0.0
	_flash_mesh = MeshInstance3D.new()
	_flash_mesh.name = "Flash"
	_flash_mesh.mesh = WeaponModels.muzzle_flash_mesh()
	_flash_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_flash_mesh.set_meta("size", float(FLASH_SCALE.get(w.weapon_class(), 1.0)) * WeaponKitModels.flash_scale(w))
	_muzzle.add_child(_flash_mesh)
	_flash_mesh.hide()
	# T-320: a real stream (it was 60 orange balls that died at 6 m): soft additive flame puffs that leave the nozzle
	# thin and white-hot, swell and redden as they go, and reach the weapon's range (the speed is cut per tick where a
	# wall stops the stream, _tick_flame_reach)
	_flame = CPUParticles3D.new()
	_flame.emitting = false
	_flame.amount = 170
	_flame.lifetime = 0.46
	_flame.direction = Vector3(0, 0, -1)
	_flame.spread = 5.0
	_flame.initial_velocity_min = FLAME_SPEED * 0.85
	_flame.initial_velocity_max = FLAME_SPEED * 1.15
	_flame.damping_min = 6.0
	_flame.damping_max = 10.0
	_flame.gravity = Vector3(0, 2.2, 0)
	_flame.scale_amount_min = 0.7
	_flame.scale_amount_max = 1.3
	var sc: Curve = Curve.new()
	sc.add_point(Vector2(0.0, 0.25))
	sc.add_point(Vector2(0.35, 1.0))
	sc.add_point(Vector2(1.0, 2.4))
	_flame.scale_amount_curve = sc
	var ramp: Gradient = Gradient.new()
	ramp.offsets = PackedFloat32Array([0.0, 0.18, 0.55, 1.0])
	ramp.colors = PackedColorArray([Color(1.0, 0.95, 0.75, 1.0), Color(1.0, 0.7, 0.25, 0.95), Color(1.0, 0.35, 0.06, 0.7), Color(0.35, 0.08, 0.02, 0.0)])
	_flame.color_ramp = ramp
	var fm: QuadMesh = QuadMesh.new()
	fm.size = Vector2(0.55, 0.55)
	fm.material = Props._particle_mat(Color(1.0, 0.6, 0.2), Color(1.0, 0.3, 0.05), 2.5, true)
	_flame.mesh = fm
	_flame.local_coords = false
	_flame.name = "Flame"
	_set_vm_layer(_model)
	_muzzle_proxy.add_child(_flame)   # a world effect (layer 1): lit by the flash light, depth-tested against walls
	# The Nachtglas glow lives in compressed space; shrink its reach to match.
	var glow: OmniLight3D = _model.get_node_or_null("Nachtglow") as OmniLight3D
	if glow != null:
		glow.omni_range = 0.7 * _vm_compress
	# Empty Garand: the clip is gone and the bolt is locked back until a new en-bloc goes in.
	if _reload_kind == "enbloc" and w.mag == 0 and _parts.has("Mag"):
		(_parts["Mag"] as Node3D).hide()


## The feel numbers cached from the weapon's data (feel_for: class < row < upgraded row < attachments) and what is
## derived from them: the hip pose, the reload tilt, the ADS pose. _rebuild_gun and refresh_feel (UPDATE 25).
func _resolve_feel(w: WeaponInstance) -> void:
	_feel = feel_for(w)
	_hip = _v3(_feel.get("hip", []))
	_hip_rot = _v3(_feel.get("hip_rot", [0, 0, 0])) * (PI / 180.0)
	_reload_tilt = float(_feel.get("reload_tilt", 1.0))
	_sprint_style = str(_feel.get("sprint", "rifle"))
	_compute_ads_pose()


## T-302: what this holder's gun carries: your own profile's choice (ProfileSave.weapon_entry: the camo chosen in
## Customize or the best earned, the charm, the stamp and the kill tally) for the local human; anyone else's from
## their identity (Net.identity), never from the local profile.
func cosmetic_entry(base: StringName) -> Dictionary:
	var pid: int = player.player_id if player != null else Net.local_player_id()
	if player == null or (player.is_local and not player.is_bot):
		return ProfileSave.weapon_entry(base)
	var weps: Variant = Net.identity(pid).get("weapons", {})
	var e: Variant = (weps as Dictionary).get(String(base), {}) if weps is Dictionary else {}
	return e if e is Dictionary else {}


## T-089: the survivor's own arms (Arms: assets/ours/arms/<character>.glb, Dutch's when a survivor has none) on the
## same IK rig; without a set the procedural WeaponModels arms built in _build_viewmodel stay.
var _arms_char: StringName = &""
## T-302: the outfit the arms' sleeves and gloves follow (Arms.outfit_for: the player's equipped outfit).
var _arms_outfit: String = ""


## Swap the sleeves and both grips in place. Preserve the current weapon, reload and aim.
func refresh_survivor() -> void:
	if _hand_r == null or _hand_l == null:
		return
	_apply_arms()
	_refresh_grips()


func _refresh_grips() -> void:
	if hands_mode == &"":
		(_hand_r.get_node("Mesh") as MeshInstance3D).mesh = _hand_mesh(false, _grip_r_radius, "trigger")
		(_hand_l.get_node("Mesh") as MeshInstance3D).mesh = _hand_mesh(true, _lh_radius, "open" if _lh_axis == "z" else "fist")
	else:
		(_hand_r.get_node("Mesh") as MeshInstance3D).mesh = _hand_mesh(false, HANDS_GRIP, "fist")
		(_hand_l.get_node("Mesh") as MeshInstance3D).mesh = _hand_mesh(true, HANDS_GRIP, "fist")


func _apply_arms() -> void:
	_arms_char = Arms.character_for(player)
	if _arms_char == &"":
		return
	_arms_outfit = Arms.outfit_for(player, _arms_char) if player != null and GameState.character_of(player.player_id) == _arms_char else ""
	var fm: Mesh = Arms.forearm(_arms_char, _arms_outfit)
	for f: MeshInstance3D in [_forearm_r, _forearm_l]:
		if fm != null:
			f.mesh = fm
			f.material_override = null
	var sm: Mesh = Arms.sleeve(_arms_char, _arms_outfit)
	if sm != null:
		sm = _outward_sleeve(sm)
	for a: MeshInstance3D in _arm_r + _arm_l:
		if sm != null:
			a.mesh = sm
			a.material_override = null


## The six shipped sleeve tubes are inside out. With backface culling the camera
## sees through the near side to the cuff's end cap. Fix the winding and normals
## once when building the rig, leaving replacement meshes and the source intact.
static func _outward_sleeve(src: Mesh) -> Mesh:
	if src.get_surface_count() != 1:
		return src
	var arrays := src.surface_get_arrays(0)
	var positions: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	if arrays[Mesh.ARRAY_NORMAL] == null or arrays[Mesh.ARRAY_INDEX] == null:
		return src
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var radial := positions[0] * Vector3(1, 0, 1)
	if radial.dot(normals[0]) >= 0.0:
		return src
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for i: int in range(0, indices.size(), 3):
		var old := indices[i]
		indices[i] = indices[i + 1]
		indices[i + 1] = old
	for i: int in normals.size():
		normals[i] = -normals[i]
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_NORMAL] = normals
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	result.surface_set_material(0, src.surface_get_material(0))
	return result


## The hand mesh for a grip (Arms when the survivor has a set, else the procedural glove).
func _hand_mesh(left: bool, radius: float, pose: String) -> Mesh:
	if _arms_char != &"":
		var m: Mesh = Arms.hand(_arms_char, left, radius, pose, _arms_outfit)
		if m != null:
			return m
	return WeaponModels.hand_mesh(left, radius)


## ADS pose (T-047): the gun is placed so its SightPoint marker sits exactly on the camera's center ray at
## the weapon's eye relief (data: weapons.json feel.eye_relief), turned so its FrontSight marker lies on the
## same ray. Nothing else offsets the aimed pose: a model only has to build its sights with the WeaponModels
## sight helpers. The viewmodel FOV scale and the anti-clipping compression (_update_rig_scale) scale about
## the eye, which maps the center ray onto itself, so they cannot move the sight picture.
func _compute_ads_pose() -> void:
	var marks: Array = sight_marks_model()
	var sight: Vector3 = marks[0]
	var d: Vector3 = (marks[1] as Vector3) - sight
	var relief: float = maxf(0.05, float(_model.get_meta("eye_relief", _feel.get("eye_relief", 0.25))) if _model != null else float(_feel.get("eye_relief", 0.25)))   # T-089: a downloaded model may set its own
	var b: Basis = Basis.IDENTITY
	if d.length() > 0.01:
		b = Basis.looking_at(d.normalized(), Vector3.UP).inverse()   # sight line (rear -> front) onto -Z, no roll
	_ads_rot = b.get_euler()
	_ads = Vector3(0, 0, -relief) - b * sight


## The held model's [SightPoint, FrontSight] in model space. `rest`: as built (moving parts at rest), else
## as they are this frame. Without markers (no gun): a point above the grip and one straight ahead.
func sight_marks_model(rest: bool = true) -> Array:
	var out: Array = [Vector3(0, 0.05, 0), Vector3(0, 0.05, -0.5)]
	if _model == null:
		return out
	var names: Array = ["SightPoint", "FrontSight"]
	for i: int in 2:
		var n: Node3D = _model.find_child(names[i], true, false) as Node3D
		if n == null:
			continue
		var xf: Transform3D = n.transform
		var p: Node = n.get_parent()
		while p != null and p != _model:
			var pxf: Transform3D = (p as Node3D).transform
			if rest and _rest.has(String(p.name)):
				pxf = _rest[String(p.name)]
			xf = pxf * xf
			p = p.get_parent()
		out[i] = xf.origin
	return out


## Camera-space [SightPoint, FrontSight]. `live`: where the viewmodel draws them this frame (sway, kick and
## all); otherwise the pure ADS pose through the same rig transform (what the alignment math promises).
func sight_marks_camera(live: bool = false) -> Array:
	if _model == null or _rig == null:
		return []
	_update_rig_scale()
	var vm_xf: Transform3D = _vm.transform if live else Transform3D(Basis.from_euler(_ads_rot), _ads)
	var xf: Transform3D = _rig.transform * vm_xf * _gun.transform * _model.transform
	var m: Array = sight_marks_model(not live)
	return [xf * (m[0] as Vector3), xf * (m[1] as Vector3)]


## Pixel offset from the screen center (+x right, +y down) of a camera-space point, for a camera with vertical
## FOV `fov_deg` drawing `height` px tall (Camera3D keep-height). Used by the ADS checks.
static func project_offset_px(p: Vector3, fov_deg: float, height: float) -> Vector2:
	if p.z > -0.0001:
		return Vector2(INF, INF)
	var f: float = height * 0.5 / tan(deg_to_rad(fov_deg) * 0.5)
	return Vector2(p.x / -p.z, -p.y / -p.z) * f


func _rebuild_knife() -> void:
	if mirror or _rig == null:
		return
	if _knife != null:
		_knife.queue_free()
	_knife = WeaponModels.build(melee_id)
	if blood != null:
		blood.dress(_knife, melee_id, GunBlood.MELEE)
	_set_vm_layer(_knife)
	_rig.add_child(_knife)
	_knife.hide()


# ---- animation helpers

## 0..1 ramp of `p` across [a, b] with smoothstep easing.
static func _seg(p: float, a: float, b: float) -> float:
	return smoothstep(0.0, 1.0, clampf((p - a) / maxf(0.0001, b - a), 0.0, 1.0))


## Up-then-down bump across [a, b] (0 -> 1 -> 0).
static func _bump(p: float, a: float, b: float) -> float:
	var t: float = clampf((p - a) / maxf(0.0001, b - a), 0.0, 1.0)
	return sin(t * PI)


func _part(n: String) -> Node3D:
	return _parts.get(n) as Node3D


func _reset_parts() -> void:
	for k: Variant in _rest.keys():
		var n: Node3D = (_parts[k] if is_instance_valid(_parts[k]) else null) as Node3D
		if is_instance_valid(n):
			n.transform = _rest[k]


## Called by start_reload(): remember what kind of reload this is so the animation can match it.
func _on_reload_started(w: WeaponInstance) -> void:
	_reload_total = maxf(0.05, _reload_t)
	_reload_started_empty = w.mag == 0
	if _reload_kind == "bolt" or _reload_kind == "shell":
		_bolt_open = 1.0 if _reload_kind == "bolt" else 0.0
	_clear_prop()


func _on_round_loaded() -> void:
	_reload_total = maxf(0.05, _reload_t)
	_clear_prop()


## A reload was interrupted (sprint, melee, grenade, a shot during round-by-round loading): put the gun
## back the way its ammo says it is, e.g. the magazine dropped mid-reload is back in the well.
func _on_reload_cancelled() -> void:
	_clear_prop()
	var mag: Node3D = _part("Mag")
	if mag != null and is_instance_valid(mag):
		var w: WeaponInstance = current()
		mag.visible = not (_reload_kind == "enbloc" and w != null and w.mag == 0)


func _on_reload_finished() -> void:
	_clear_prop()
	if _reload_kind == "shell" and _reload_started_empty:
		_start_cycle(0.55, false)   # T-354: the rack after an empty reload chambers a round, it ejects nothing
		AudioDirector.play_2d("reload_pump", -4.0)
	if _reload_kind == "enbloc" and _parts.has("Mag"):
		(_parts["Mag"] as Node3D).show()


func _start_cycle(seconds: float, ejects: bool = true) -> void:
	_cycle_total = seconds
	_cycle_t = seconds
	_cycle_ejected = not ejects
	var cw: WeaponInstance = current()
	_cycle_weapon = cw.id if cw != null else &""


## Post-shot mechanical feedback: bolt cycling, pumping, blowback, brass.
func _after_shot_anim(w: WeaponInstance) -> void:
	var mode: String = str(w.data.get("mode", "semi"))
	if mode == "bolt":
		_start_cycle(clampf(60.0 / maxf(1.0, w.f("rpm", 50.0)) * 0.9, 0.35, 1.1))
	elif mode == "pump":
		_start_cycle(clampf(60.0 / maxf(1.0, w.f("rpm", 60.0)) * 0.8, 0.3, 0.8))
	else:
		_blowback_t = 0.07
		if _model != null and _reload_kind in ["mag", "pistol", "drum", "belt", "enbloc"]:
			_eject_casing()
	if _reload_kind == "enbloc" and w.mag == 0 and _parts.has("Mag"):
		# The famous ping: the empty en-bloc flies out of the receiver.
		var clip: Node3D = _part("Mag")
		var clip_fx: GunFx = GunFx.get_for(self)   # T-354: a pooled clip with its own tumble and landing sound
		if clip_fx != null and _model != null:
			clip_fx.eject_clip(_vm_world(clip.global_position), _vm_true_xf().basis * _model.global_basis, player.velocity)
		clip.hide()
		AudioDirector.play_2d("reload_clip_ping", 0.0, 0.0)


func _eject_casing(weapon_id: StringName = &"") -> void:
	if _model == null or not is_inside_tree():
		return
	if str(_feel.get("casing", "rifle")) == "none":
		return
	_throw_case(str(_feel.get("casing", "rifle")), weapon_id)


## One case out of the gun's port (a model's `port` meta): the speed, spin and family are data (gunfeel.json brass).
func _throw_case(kind: String, weapon_id: StringName) -> void:
	var fx: GunFx = GunFx.get_for(self)
	if fx == null:
		return
	var id: StringName = weapon_id if weapon_id != &"" else current().id
	var gb: Basis = _vm_true_xf().basis * _model.global_basis
	var port: Vector3 = _model.get_meta("port", Vector3(0.012, 0.04, -0.03))   # literal-ok: the port of a model that has none
	var from: Vector3 = _vm_world(_model.global_transform * port)
	fx.eject_port(kind, from, gb.x.normalized(), gb.y.normalized(), gb.z.normalized(), player.velocity, id)


## The cases a break-open reload throws (brass.reload_eject: the sawed-off 2, the Webley 6; a gun with no family none).
func _eject_reload_cases() -> void:
	if _model == null or not is_inside_tree() or current() == null or Effects.casings == null:
		return
	var id: StringName = current().id
	for i: int in Effects.casings.reload_count(id):
		_throw_case("none", id)


## A swap in the middle of a bolt / pump cycle: the case already in the chamber leaves with the old gun.
func _flush_cycle_casing() -> void:
	if _cycle_t > 0.0 and not _cycle_ejected and _model != null:
		_cycle_ejected = true
		_eject_casing(_cycle_weapon)


## Drops a copy of a part (empty mag, en-bloc clip, shells) that falls to the floor and disappears.
func _spawn_debris(src: Node3D, local_vel: Vector3, from_gun: bool) -> void:
	var host: Node = player.get_parent()
	if host == null or src == null:
		return
	var copy: Node3D = _copy_part(src)
	copy.show()
	_set_vm_layer(copy, 1)
	host.add_child(copy)
	copy.global_transform = Transform3D(src.global_basis.orthonormalized(), _vm_world(src.global_position))
	var basis: Basis = _vm_true_xf().basis * (_model.global_basis if from_gun and _model != null else global_basis)
	_debris.append({"node": copy, "vel": basis * local_vel + player.velocity, "floor_y": _floor_below(copy.global_position), "t": 2.0,
		"spin": Vector3(randf_range(-6, 6), randf_range(-6, 6), randf_range(-6, 6))})


func _floor_below(p: Vector3) -> float:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p, p + Vector3.DOWN * 4.0, 1)
	var res: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	return float((res["position"] as Vector3).y) if not res.is_empty() else p.y - 4.0


func _tick_debris(delta: float) -> void:
	for i: int in range(_debris.size() - 1, -1, -1):
		var d: Dictionary = _debris[i]
		var n: Node3D = (d["node"] if is_instance_valid(d["node"]) else null) as Node3D
		d["t"] = float(d["t"]) - delta
		if not is_instance_valid(n) or float(d["t"]) <= 0.0:
			if is_instance_valid(n):
				n.queue_free()
			_debris.remove_at(i)
			continue
		var v: Vector3 = d["vel"]
		if n.global_position.y > float(d["floor_y"]) + 0.01:
			v.y -= 9.8 * delta
			n.global_position += v * delta
			n.rotation += (d["spin"] as Vector3) * delta
			if n.global_position.y < float(d["floor_y"]):
				n.global_position.y = float(d["floor_y"]) + 0.005
				v = Vector3.ZERO
		d["vel"] = v


## Puts a model of what the support hand is carrying into the scene (in the gun's space).
func _set_prop(kind: String) -> void:
	if _prop_kind == kind and _prop != null:
		return
	_clear_prop()
	_prop_kind = kind
	if _model == null:
		return
	match kind:
		"mag", "drum", "belt", "capsule":
			var src: Node3D = _part("Mag")
			if src != null:
				_prop = _copy_part(src)
		"shell":
			_prop = Node3D.new()
			var s: MeshInstance3D = MeshInstance3D.new()
			var cm: CylinderMesh = CylinderMesh.new()
			cm.top_radius = 0.0105
			cm.bottom_radius = 0.0105
			cm.height = 0.065
			s.mesh = cm
			s.rotation_degrees = Vector3(90, 0, 0)
			s.material_override = WeaponModels.base_mat("red_paint")
			_prop.add_child(s)
			var cap: MeshInstance3D = MeshInstance3D.new()
			var cm2: CylinderMesh = CylinderMesh.new()
			cm2.top_radius = 0.0112
			cm2.bottom_radius = 0.0112
			cm2.height = 0.014
			cap.mesh = cm2
			cap.rotation_degrees = Vector3(90, 0, 0)
			cap.position = Vector3(0, 0, 0.03)
			cap.material_override = WeaponModels.base_mat("brass")
			_prop.add_child(cap)
		"rounds6":
			_prop = Node3D.new()
			# six revolver rounds in a ring (hand-loaded together), noses forward (-z)
			for i: int in 6:
				var a: float = TAU * float(i) / 6.0
				var at: Vector3 = Vector3(0.0112 * cos(a), 0.0112 * sin(a), 0.0)
				var body: MeshInstance3D = MeshInstance3D.new()
				var bm: CylinderMesh = CylinderMesh.new()
				bm.top_radius = 0.005
				bm.bottom_radius = 0.005
				bm.height = 0.02
				bm.radial_segments = 10
				body.mesh = bm
				body.rotation_degrees = Vector3(90, 0, 0)
				body.position = at
				body.material_override = WeaponModels.base_mat("brass")
				_prop.add_child(body)
				var nose: MeshInstance3D = MeshInstance3D.new()
				var nm: CylinderMesh = CylinderMesh.new()
				nm.top_radius = 0.0045
				nm.bottom_radius = 0.0022
				nm.height = 0.01
				nm.radial_segments = bm.radial_segments
				nose.mesh = nm
				nose.rotation_degrees = Vector3(90, 0, 0)
				nose.position = at + Vector3(0, 0, float(GLData.table("gunfeel").viewmodel_fit.round_nose_z_m))
				nose.material_override = WeaponModels.base_mat("steel")
				_prop.add_child(nose)
		"clip":
			_prop = Node3D.new()
			# five rounds stacked in a stripper clip, pointing forward
			var clip: Dictionary = GLData.table("gunfeel").viewmodel_fit.stripper_clip
			for i: int in int(clip.rounds):
				var r: MeshInstance3D = MeshInstance3D.new()
				var rm: CylinderMesh = CylinderMesh.new()
				rm.top_radius = float(clip.top_radius_m)
				rm.bottom_radius = float(clip.base_radius_m)
				rm.height = float(clip.length_m)
				r.mesh = rm
				r.position = Vector3(0, i * float(clip.spacing_m), float(clip.z_m))
				r.rotation_degrees = Vector3(90, 0, 0)
				r.material_override = WeaponModels.base_mat("brass")
				_prop.add_child(r)
			var strip: MeshInstance3D = MeshInstance3D.new()
			var sm2: BoxMesh = BoxMesh.new()
			sm2.size = _v3(clip.strip_size_m)
			strip.mesh = sm2
			strip.position = _v3(clip.strip_offset_m)
			strip.material_override = WeaponModels.base_mat("blued")
			_prop.add_child(strip)
		"enbloc", "rocket":
			var src2: Node3D = _part("Mag") if kind == "enbloc" else _part("Rocket")
			if src2 != null:
				_prop = _copy_part(src2)
	if _prop != null:
		_prop.show()
		_set_vm_layer(_prop)
		_model.add_child(_prop)


func _clear_prop() -> void:
	if _prop != null and is_instance_valid(_prop):
		_prop.queue_free()
	_prop = null
	_prop_kind = ""


## Puts viewmodel geometry on its own render layer so the muzzle-flash light can skip it.
static func _set_vm_layer(n: Node, layer: int = VM_LAYER) -> void:
	if n is VisualInstance3D and not (n is Light3D):
		(n as VisualInstance3D).layers = layer
	for c: Node in n.get_children():
		_set_vm_layer(c, layer)


## Muzzle flash for one shot: the single reused flash mesh gets a fresh random roll and size, then shows
## for `seconds`. Nothing re-randomizes it while it is up, so a shot reads as exactly one flash.
func _on_shot_fx(seconds: float) -> void:
	_flash_t = seconds
	if _flash_mesh == null or not is_instance_valid(_flash_mesh):
		return
	var fit: Dictionary = GLData.table("gunfeel")["viewmodel_fit"]
	var width := _g2(fit, "flash_width")
	var depth := _g2(fit, "flash_depth")
	var k := float(_flash_mesh.get_meta("size", 1.0)) * randf_range(width.x, width.y)
	var turn := Basis(Vector3.BACK, randf() * TAU)
	var scale := Vector3(k, k, k * randf_range(depth.x, depth.y))
	_flash_mesh.transform = Transform3D(turn.scaled(scale), Vector3.BACK * _gn(fit, "flash_offset_m"))
	# T-095: Effects draws the first-person flash when vfx.json flash.first_person is "effects"; the holder's own star only otherwise
	if str((Effects.vfx.get("flash", {}) as Dictionary).get("first_person", "effects")) != "effects":
		_flash_mesh.show()
	if _model != null and _model.has_node("KitFlash"):
		M1911KitModels.pulse_flash(_model.get_node("KitFlash") as Node3D, seconds)


## Support-hand orientation for the held part: along the barrel (palm under, fingers up the right side)
## or an upright grip (palm on the left/back, fingers around the front).
func _lh_basis() -> Basis:
	var fit: Dictionary = GLData.table("gunfeel")["viewmodel_fit"]
	if _lh_axis == "y":
		return Basis(Vector3.UP, _gn(fit, "support_yaw_rad"))
	var b: Basis = Basis(Vector3(0, 1, 0), Vector3(0, 0, -1), Vector3(-1, 0, 0))
	# (T-629: support_back_rad turns the wrist toward the shooter, so the forearm has a way down and back)
	return Basis(Vector3.UP, _gn(fit, "support_back_rad")) * Basis(Vector3.BACK, _gn(fit, "support_roll_rad")) * b


## Two-bone IK: returns the elbow position for a shoulder->hand chain with a pole direction.
static func _solve_elbow(shoulder: Vector3, hand: Vector3, l1: float, l2: float, pole: Vector3) -> Vector3:
	var d: Vector3 = hand - shoulder
	var fit: Dictionary = GLData.table("gunfeel")["viewmodel_fit"]
	var dist := clampf(d.length(), _gn(fit, "min_reach_m"), l1 + l2 - _gn(fit, "extend_margin_m"))
	var dir: Vector3 = d.normalized()
	var a: float = (l1 * l1 + dist * dist - l2 * l2) / (2.0 * dist)
	var h: float = sqrt(maxf(l1 * l1 - a * a, 0.0))
	var p: Vector3 = (pole - dir * pole.dot(dir))
	const POLE_EPSILON_SQUARED := 0.0001 # Near-parallel vectors have no reliable bend plane.
	p = p.normalized() if p.length_squared() > POLE_EPSILON_SQUARED else Vector3.DOWN
	return shoulder + dir * a + p * h


static func _place_limb(m: MeshInstance3D, a: Vector3, b: Vector3) -> void:
	var v: Vector3 = b - a
	var seg_len: float = maxf(MIN_LIMB_LENGTH, v.length())
	var y: Vector3 = v / seg_len
	var x: Vector3 = y.cross(Vector3.FORWARD)
	if x.length_squared() < LIMB_AXIS_EPSILON_SQ:
		x = y.cross(Vector3.RIGHT)
	x = x.normalized()
	var z: Vector3 = x.cross(y).normalized()
	m.transform = Transform3D(Basis(x, y * seg_len, z), (a + b) * 0.5)


## Poses one arm: hand at `hand_xf` (fist frame, see WeaponModels.hand_mesh), forearm cuff/rolled sleeve
## from the wrist toward the IK elbow, then sleeve limbs to the fixed shoulder.
func _pose_arm(hand_node: Node3D, limbs: Array[MeshInstance3D], forearm: MeshInstance3D, hand_xf: Transform3D,
		shoulder: Vector3, side: float, grip_radius: float, watch_lift: float = 0.0, pole: Vector3 = Vector3.ZERO) -> void:
	hand_node.transform = hand_xf
	var joint := WeaponModels.hand_wrist(side < 0.0, grip_radius)
	var wrist: Vector3 = hand_xf * joint
	var bend: Vector3 = pole if pole != Vector3.ZERO else ELBOW_POLE * Vector3(side, 1, 1)
	var elbow: Vector3 = _solve_elbow(shoulder, wrist, UPPER_ARM, FOREARM, bend)
	var dir: Vector3 = (elbow - wrist).normalized()
	# A close weapon can put the pole on the palm side of the wrist. Limit
	# the visible bend and let the upper sleeve take up the difference.
	# The watch comes across the chest. Follow the authored wrist axis so
	# the elbow rises with the hand and the face stays fixed to the strap.
	if watch_lift > 0.0:
		dir = dir.slerp(hand_xf.basis.z.normalized(), watch_lift)
	dir = Arms.pose_wrist(hand_node, joint, dir)
	elbow = wrist + dir * FOREARM
	var fx: Transform3D = WeaponModels._seg_xf(wrist, wrist + dir)
	forearm.transform = Transform3D(fx.basis, wrist)
	# Tuck the open sleeve rim over the cuff and overlap the two tubes at the bent elbow.
	_place_limb(limbs[0], wrist + dir * (WeaponModels.FOREARM_BARE - CUFF_OVERLAP), elbow + dir * ELBOW_OVERLAP)
	_place_limb(limbs[1], elbow + shoulder.direction_to(elbow) * ELBOW_OVERLAP, shoulder)


func _animate(delta: float, sprinting: bool) -> void:
	_tick_debris(delta)
	_update_rig_scale()
	_feel_rig(delta)
	var w: WeaponInstance = current()
	var ads_e: float = smoothstep(0.0, 1.0, ads_t)
	var hip_k: float = 1.0 - ads_e
	# UPDATE 25 (T-353): every number below is in data/gravelight/gunfeel.json (the Classic values; the Heavy preset
	# lays its own over them, GLFeel), and every motion layer is multiplied by its switch (GLFeel.layer_k) where the
	# pose is composed, near the end.
	var gf: Dictionary = GLData.table("gunfeel")
	var SP: Dictionary = gf.get("sprint_pose", {})
	var PO: Dictionary = gf.get("poses", {})
	var BO: Dictionary = gf.get("bob", {})
	var BR: Dictionary = gf.get("breathing", {})
	var SW: Dictionary = gf.get("sway", {})
	var AD: Dictionary = gf.get("ads", {})
	# ---- eased blends: sprint, crouch, grenade cook, reload tilt
	# sprint-out: the pose comes down over exactly the weapon's sprint-out time, so the gun is up when it can fire
	if sprinting:
		_sprint_b = move_toward(_sprint_b, 1.0, delta * _gn(SP, "in_rate"))
	else:
		_sprint_b = minf(move_toward(_sprint_b, 0.0, delta * _gn(SP, "out_rate")), _sprint_out_t / maxf(MIN_SHARE, _sprint_out_total))
	var sprint_e: float = smoothstep(0.0, 1.0, _sprint_b)
	# Reloading on the run (T-083: SMGs, pistols, the Paratrooper Sling): the sprint pose gives most of itself up
	# to the reload (feel "sprint_reload_pose" = the share kept, 0.35) and the bob keeps running, eased by the
	# reload tilt (last frame's _tilt_s) so the gun never snaps between the two poses.
	if _reloading and sprint_e > 0.0:
		sprint_e *= lerpf(1.0, clampf(float(_feel.get("sprint_reload_pose", 0.35)), 0.0, 1.0), _tilt_s)
	var slide_own: bool = _gn(PO, "slide_own") > 0.0   # Heavy: the slide has its own pose; Classic: the crouch pose
	_crouch_b = move_toward(_crouch_b, 1.0 if (player.crouching or (player.sliding and not slide_own)) else 0.0, delta * _gn(PO, "crouch_rate"))
	var crouch_e: float = smoothstep(0.0, 1.0, _crouch_b) * hip_k
	_cook_b = move_toward(_cook_b, 1.0 if (_cooking or _throw_t > 0.0) else 0.0, delta * _gn(PO, "cook_rate"))
	# ---- walk bob on the footstep cadence (the gun dips on every footfall) + idle breathing
	var on_floor: bool = player.is_on_floor()
	var moving: float = clampf(player.horizontal_speed() / _gn(BO, "speed_ref"), 0.0, _gn(BO, "amt_cap")) if on_floor else 0.0
	_bob_amt = move_toward(_bob_amt, moving, delta * _gn(BO, "ramp"))
	var ph: float = player.step_phase() * PI
	var sw: float = sin(ph)
	var dip: float = 1.0 - absf(sw)
	var bob_k: float = _bob_amt * lerpf(1.0, _gn(AD, "bob_keep"), ads_e) * float(_feel.get("bob_mult", 1.0))
	var bob_pos: Vector3 = Vector3(sw * _gn(BO, "pos_x"), -dip * _gn(BO, "pos_y") + _gn(BO, "pos_lift"), 0.0) * bob_k * (1.0 + sprint_e * _gn(BO, "sprint_pos_mult"))
	var b_rot: Vector3 = _gv(BO, "rot_rad")
	var b_srot: Vector3 = _gv(BO, "sprint_rot_rad")
	var bob_rot: Vector3 = Vector3(-dip * b_rot.x, sw * b_rot.y, sw * b_rot.z) * bob_k + Vector3(-dip * b_srot.x, sw * b_srot.y, sw * b_srot.z) * sprint_e * _bob_amt
	# UPDATE 25 (Heavy): a true figure 8 on the same footstep phase (bob.fig8 blends it in; 0 = the Classic arch).
	# x = sin(th), y = sin(2 th), th = the step phase + fig8_phase_deg: the low point of each loop lands on a footfall.
	var f8: float = clampf(_gn(BO, "fig8"), 0.0, 1.0)
	if f8 > 0.0:
		var th: float = ph + deg_to_rad(_gn(BO, "fig8_phase_deg"))
		var xn: float = sin(th)
		var yn: float = sin(2.0 * th)
		var r8: Vector3 = _gv(BO, "fig8_rot_rad")
		var p8: Vector3 = Vector3(xn * _gn(BO, "fig8_x"), yn * _gn(BO, "fig8_y"), 0.0) * bob_k * (1.0 + sprint_e * _gn(BO, "sprint_pos_mult"))
		var rot8: Vector3 = Vector3(-yn * r8.x, xn * r8.y, xn * r8.z) * bob_k + Vector3(-yn * b_srot.x, xn * b_srot.y, xn * b_srot.z) * sprint_e * _bob_amt
		bob_pos = bob_pos.lerp(p8, f8)
		bob_rot = bob_rot.lerp(rot8, f8)
	# Reduce camera motion (T-352's Player.camera_motion_scale, 0 when on): the gun's bob follows it
	var cms: float = clampf(float(player.call(&"camera_motion_scale")), 0.0, 1.0) if player.has_method(&"camera_motion_scale") else 1.0
	bob_pos *= cms
	bob_rot *= cms
	_idle_t += delta
	var idle_k: float = (1.0 - ads_e) * (1.0 - _bob_amt * _gn(BR, "move_cut"))
	var bp_f: Vector2 = _g2(BR, "pos_freq")
	var bp_a: Vector2 = _g2(BR, "pos_amp")
	var br_f: Vector2 = _g2(BR, "rot_freq")
	var br_a: Vector2 = _g2(BR, "rot_amp_rad")
	var breathe_pos: Vector3 = Vector3(sin(_idle_t * bp_f.x) * bp_a.x, sin(_idle_t * bp_f.y) * bp_a.y, 0.0) * idle_k
	var breathe_rot: Vector3 = Vector3(sin(_idle_t * br_f.x) * br_a.x, sin(_idle_t * br_f.y) * br_a.y, 0.0) * idle_k
	# ---- look sway: the gun lags behind fast turns on a spring and overshoots a little when you stop
	var rate: Vector2 = _look_in / maxf(delta, EPS_DIV)
	_look_in = Vector2.ZERO
	# ADS sway (T-047) scales with the weapon's "sway" stat (x the perk sway_mult): aimed, the turn lag is a
	# fraction of the hip's, and the gun traces a slow figure-8 (idle: the breathing layer) / a stride-paced one
	# (walking: the bob layer).
	var ads_sway: float = _gn(AD, "default_sway") if w == null else w.f("sway", _gn(AD, "default_sway")) * float(PerkManager.stat(player.player_id, "sway_mult", 1.0))
	var sway_k: float = lerpf(1.0, _gn(AD, "sway_keep") * ads_sway, ads_e) * float(_feel.get("sway_mult", 1.0))
	var i8_f: Vector2 = _g2(BR, "ads_idle8_freq")
	var idle8: Vector2 = Vector2(sin(_idle_t * i8_f.x), sin(_idle_t * i8_f.y) * _gn(BR, "ads_idle8_y_share")) * _gn(BR, "ads_idle8_amp") * (1.0 - _bob_amt * _gn(BR, "ads_idle8_move_cut"))
	var walk8: Vector2 = Vector2(sin(ph), sin(ph * 2.0) * _gn(BO, "ads_walk8_y_share")) * _gn(BO, "ads_walk8_amp") * _bob_amt * cms
	# aimed breathing: Classic keeps the idle figure 8 on every gun; Heavy stops it (ads_k 0) except for the classes
	# listed in ads_classes (the snipers)
	if w != null and not (BR.get("ads_classes", []) as Array).has(String(w.weapon_class())):
		idle8 *= _gn(BR, "ads_k")
	var s8_k: float = ads_sway * ads_e * float(_feel.get("ads_sway_mult", 1.0))
	var target: Vector2 = (rate * _gn(SW, "gain") * sway_k).limit_length(_gn(SW, "cap"))
	var spr: Array = TickSpring.advance(_sway, _sway_v, target, _gn(SW, "w"), _gn(SW, "z"), _sway_acc, delta)
	_sway = spr[0]
	_sway_v = spr[1]
	_sway_acc = spr[2]
	var sway: Vector2 = spr[3]
	if _gn(SW, "out_cap") > 0.0:   # Heavy: what is drawn never passes the cap either (Classic caps only the target)
		sway = sway.limit_length(_gn(SW, "cap") * _gn(SW, "out_cap"))
	_sway_show = sway
	# ---- shot kick: spring-damper offsets (position and rotation)
	var kw: float = kick_w()
	var kz: float = float(_feel.get("vm_damp", _gn(gf["viewmodel_fit"], "default_damping")))
	var r1: Array = TickSpring.advance(_vk_p, _vk_pv, Vector3.ZERO, kw, kz, _vk_p_acc, delta)
	_vk_p = r1[0]
	_vk_pv = r1[1]
	_vk_p_acc = r1[2]
	var vk_p: Vector3 = r1[3]
	var r2: Array = TickSpring.advance(_vk_r, _vk_rv, Vector3.ZERO, kw * _gn(gf.get("recoil", {}), "rot_w_mult"), kz, _vk_r_acc, delta)
	_vk_r = r2[0]
	_vk_rv = r2[1]
	_vk_r_acc = r2[2]
	var vk_r: Vector3 = r2[3]
	# ---- jump lift / landing jolt: their own spring (Classic: the weapon's kick stiffness, as when they shared it)
	var JL: Dictionary = gf.get("jump_land", {})
	var jw: float = _jl_w()
	var jz: float = _gn(JL, "z") if _gn(JL, "z") > 0.0 else kz
	var r3: Array = TickSpring.advance(_jl_p, _jl_pv, Vector3.ZERO, jw, jz, _jl_p_acc, delta)
	_jl_p = r3[0]
	_jl_pv = r3[1]
	_jl_p_acc = r3[2]
	var jl_p: Vector3 = r3[3]
	var r4: Array = TickSpring.advance(_jl_r, _jl_rv, Vector3.ZERO, jw * _gn(JL, "rot_w_mult"), jz, _jl_r_acc, delta)
	_jl_r = r4[0]
	_jl_rv = r4[1]
	_jl_r_acc = r4[2]
	var jl_r: Vector3 = r4[3]
	_vk_p_show = vk_p + jl_p
	# ---- base pose: hip <-> ADS; the sprint and crouch / slide poses are layers (composed below)
	var pos: Vector3 = _hip.lerp(_ads, ads_e)
	var rot: Vector3 = _hip_rot.lerp(_ads_rot, ads_e)
	var sprint_p: Vector3 = _v3(_feel.get("sprint_pos", [])) * sprint_e
	var sprint_r: Vector3 = _v3(_feel.get("sprint_rot", [])) * (PI / 180.0) * sprint_e
	var move_p: Vector3 = _gv(PO, "crouch_pos") * crouch_e
	var move_r: Vector3 = _gv(PO, "crouch_rot_rad") * crouch_e
	# UPDATE 25: Heavy's extra sprint lowering (on top of the weapon's own sprint pose; Classic 0)
	sprint_p += _gv(SP, "extra_pos") * sprint_e
	sprint_r += _gv(SP, "extra_rot_deg") * (PI / 180.0) * sprint_e
	# UPDATE 25: the slide, the dive, the get-up and the wall-run poses (hip only; Classic: all zero). Their turns are
	# composed as a rotation of their own (below), not summed into the Euler angles.
	var mpo: Array = _move_poses(delta, PO, hip_k)
	move_p += mpo[0]
	var pose_rot_deg: Vector3 = mpo[1]
	# UPDATE 25: strafe tilt: the gun rolls into a strafe on a spring (gunfeel.json tilt; Classic 0 degrees)
	var st: Array = _strafe_tilt(delta, gf.get("tilt", {}), ads_e)
	var tilt_roll: float = st[0]
	var tilt_lag: float = st[1]
	# Layer small wrist motions before the two arm solvers read the pose. No aim, camera or action
	# state takes a value from here. Suppress all extras in pose tools, on puppets and in comfort mode.
	var dressing: float = cms * _lk(&"move_poses")
	if steady or mirror or w == null or holstered or hands_mode != &"" or td_item != &"" \
			or not player.is_local or player.bot_driven or bool(GLSettings.values.get("reduce_motion", false)) \
			or bool(GLSettings.values.get("reduce_camera_motion", false)):
		dressing = 0.0
	if dressing > 0.0:
		var quiet: bool = not _presentation_busy and not GameState.input_blocked and not _watch_wanted \
				and not _reloading and not sprinting and on_floor and moving < float(gf["inspect_max_move"]) and rate.length_squared() < float(gf["inspect_max_turn_squared"]) \
				and ads_t <= 0.0 and _melee_t <= 0.0 and _cook_b <= 0.0 and _swap_t <= 0.0 and _since_shot > float(gf["inspect_quiet_s"]) \
				and not offhand_busy() and player.interact_progress <= 0.0
		_presentation.begin_frame(delta, quiet)
		dressing *= hip_k
	else:
		_presentation.reset()
	# ---- swap: the new gun rises from below the frame
	if _swap_t > 0.0:
		var k: float = smoothstep(0.0, 1.0, clampf(_swap_t / SWAP_TIME, 0.0, 1.0))
		pos += _gv(PO, "swap_pos") * k
		rot += _gv(PO, "swap_rot_rad") * k
		if dressing > 0.0:
			_presentation.draw_pose(k)
	_reset_parts()
	if _bell != null:
		_bell.pose_parts(_bell_crank, _model)   # wind-up crank spin, the bell's ring-out vibration
	if _lode != null and w != null and w.data.has("gravity"):
		_lode.pose_parts(_model)   # T-105: the lens spins, the cradle opens on a lift, the coil glows on the charge
	if w != null and w.data.has("harpoon"):
		harpoon_logic().pose_parts(_model, w)   # T-153: the gauge needle, the loaded harpoon, the pump handle
	if _model != null and _model.has_meta("wonder"):
		WonderLook.tick(self, _model, delta)   # T-090: the wonder weapons' fluid, gauges, hammer, arcs (driven by this state)
	var lh_override: Variant = null      # support-hand target in gun space, if a reload moves it
	var lh_basis: Basis = _lh_basis()
	var tilt: float = 0.0
	if _reloading and w != null:
		var p: float = 1.0 - _reload_t / maxf(_gn(PO, "reload_min_s"), _reload_total)
		lh_override = _animate_reload(p)
		if lh_override != null and _reload_kind in ["mag", "pistol", "drum", "belt"]:
			# Turn the palm away from the handguard to wrap the magazine. Side feeds
			# turn with the magazine axis, then ease back before the bolt is racked.
			var axis: Vector3 = _model.get_meta("mag_dir", Vector3.DOWN)
			if axis.y < 0.0:
				axis = -axis
			var grasp := Basis(Quaternion(Vector3.UP, axis.normalized())) * Basis(Vector3.UP, _gn(PO, "reload_grasp_yaw_rad"))
			var start := _gn(PO, "reload_belt_grip_at" if _reload_kind == "belt" else "reload_mag_grip_at")
			var release := _g2(PO, "reload_release")
			lh_basis = lh_basis.slerp(grasp, _seg(p, 0.0, start) * (1.0 - _seg(p, release.x, release.y)))
		if dressing > 0.0:
			_presentation.reload_pose(p, _reload_started_empty, _reload_per_round)
		var window := _g2(PO, "reload_tilt_window")
		tilt = _seg(p, 0.0, window.x) * (1.0 - _seg(p, window.y, 1.0))
		if _reload_per_round:
			tilt = 1.0
	else:
		_clear_prop()
		if _bolt_open > 0.0:
			_bolt_open = maxf(0.0, _bolt_open - delta * _gn(PO, "reload_bolt_close_rate"))
	_tilt_s = move_toward(_tilt_s, tilt, delta * _gn(PO, "reload_settle_rate")) if tilt < _tilt_s else tilt
	# Reload: the gun rolls toward the face and comes up and in a little, so the mag well / port reads,
	# with the muzzle kept pointing up-forward rather than at the sky.
	var rl: Vector3 = _v3(_feel.get("reload_rot", PO["reload_default_rot_deg"])) * (PI / 180.0)
	rot += rl * _tilt_s * _reload_tilt
	pos += _v3(_feel.get("reload_pos", PO["reload_default_pos"])) * _tilt_s * _reload_tilt
	var cyc: float = _animate_cycle(delta)
	if cyc > 0.0:
		# working a bolt / pump: the gun cants and dips while the hand works it
		var ck: float = lerpf(1.0, _gn(PO, "cycle_ads_mult"), ads_e)
		rot += _gv(PO, "cycle_rot_rad") * cyc * ck
		pos += _gv(PO, "cycle_pos") * cyc * ck
	# Ease the existing stow and return without extending either end of the action.
	var stow: float = lerpf(_cook_b, smoothstep(0.0, 1.0, _cook_b), dressing)
	pos += _gv(PO, "cook_pos") * stow + _presentation.offset * dressing
	rot += _gv(PO, "cook_rot_rad") * stow + _presentation.angles * dressing
	# facing a wall: ease the gun back and tip the muzzle up. Aiming only draws it back a little along the
	# sight line, so the sight picture stays lined up.
	var WL: Dictionary = gf.get("wall", {})
	var wall_k: float = _tick_wall_pull(delta)
	var w_pos: Vector3 = _gv(WL, "pos")
	var wall_p: Vector3 = Vector3(w_pos.x * hip_k, w_pos.y * hip_k, w_pos.z * lerpf(1.0, _gn(WL, "ads_back"), ads_e)) * wall_k
	var wall_r: Vector3 = _gv(WL, "rot_rad") * wall_k * hip_k * float(_feel.get("wall_rot", 1.0))   # launchers: less, so the shield stays out of view
	# ---- compose: each layer times its switch (gunfeel.json layers; the tuning panel feels one layer alone)
	var l_sprint: float = _lk(&"sprint_pose")
	var l_move: float = _lk(&"move_poses")
	var l_wall: float = _lk(&"wall_pull")
	var l_bob: float = _lk(&"bob")
	var l_breath: float = _lk(&"breathing")
	var l_sway: float = _lk(&"sway")
	var l_kick: float = _lk(&"kick")
	var l_jl: float = _lk(&"jump_land")
	pos += sprint_p * l_sprint + move_p * l_move + wall_p * l_wall
	rot += sprint_r * l_sprint + move_r * l_move + wall_r * l_wall
	var s8: Vector2 = (idle8 * l_breath + walk8 * l_bob) * s8_k   # ADS figure-8 (yaw, pitch)
	_rig.visible = not scoped()
	_vm.position = pos + bob_pos * l_bob + breathe_pos * l_breath + vk_p * l_kick + jl_p * l_jl + Vector3(-sway.x * _gn(SW, "pos_x"), sway.y * _gn(SW, "pos_y"), 0.0) * l_sway
	_vm.rotation = rot + bob_rot * l_bob + breathe_rot * l_breath + vk_r * l_kick + jl_r * l_jl + Vector3(sway.y * _gn(SW, "rot_pitch"), sway.x * _gn(SW, "rot_yaw"), sway.x * _gn(SW, "rot_roll")) * l_sway
	_vm.rotation += Vector3(s8.y, s8.x, 0.0)
	_vm.position.x += tilt_lag * _lk(&"strafe_tilt")
	if steady:   # check tools (ads_check): the bare pose, no sway / bob / breathing / kick
		_vm.position = pos
		_vm.rotation = rot
	# the new layers' turns, composed as rotations (basis products) about an axis along the view through a pivot
	# that is the grip at the hip and slides onto the sight line as you aim: a roll about the sight line leaves the
	# sights on the centre ray, so the aimed picture never moves (T-047)
	var extra: Basis = Basis.from_euler(pose_rot_deg * (PI / 180.0) * l_move)
	if not steady:
		extra = Basis(Vector3.BACK, tilt_roll * _lk(&"strafe_tilt")) * extra
	if not extra.is_equal_approx(Basis.IDENTITY):
		var xf: Transform3D = _vm.transform
		var pivot: Vector3 = Vector3(xf.origin.x * hip_k, xf.origin.y * hip_k, xf.origin.z)
		_vm.transform = Transform3D(extra, pivot) * Transform3D(Basis.IDENTITY, -pivot) * xf
	if td_item != &"":
		TakedownAnim.vm_pose(self)   # T-362: the takedown's hands for this rendered frame (td_xf, the off-hand)
		if td_item == &"gun":
			_vm.transform = td_xf * _vm.transform
	var wisp: float = _presentation.tick_wisp(delta)
	if wisp > 0.0 and _muzzle != null and not scoped() and is_inside_tree():
		var tip: Transform3D = _muzzle_world()
		Effects.muzzle_smoke(tip.origin, Vector3.UP - tip.basis.z * float(gf["wisp_drift"]), wisp)
	_tick_offhand_requests(delta)
	# ---- arms
	if hands_mode != &"":
		# T-230: on a ladder's rungs or a zip line's bar (set_hands; LadderClimb / ZipLine set hand_l / hand_r each frame):
		# the gun is away, both arms reach from lifted shoulders
		_gun.visible = false
		_knife.hide()
		_frag_prop.hide()
		var lift: Vector3 = Vector3(0.0, hands_shoulder, -0.2 * hands_shoulder)
		var hanging: bool = hands_mode == &"hang"
		var sh_r: Vector3 = HANG_SHOULDER_R.lerp(SHOULDER_R + lift, 1.0 - hands_shoulder / 0.25) if hanging else SHOULDER_R + lift
		var sh_l: Vector3 = HANG_SHOULDER_L.lerp(SHOULDER_L + lift, 1.0 - hands_shoulder / 0.25) if hanging else SHOULDER_L + lift
		_pose_arm(_hand_r, _arm_r, _forearm_r, hand_r, sh_r, 1.0, HANDS_GRIP)
		_pose_arm(_hand_l, _arm_l, _forearm_l, hand_l, sh_l, -1.0, HANDS_GRIP)
		for hn: Node3D in [_hand_r, _hand_l, _forearm_r, _forearm_l]:
			hn.visible = true
		for ha: MeshInstance3D in _arm_r + _arm_l:
			ha.visible = true
		if hanging and hands_shoulder > 0.2:
			_arm_r[1].visible = false   # the upper arms would pass through the lens
			_arm_l[1].visible = false
	else:
		var td_hand: bool = td_item == &"knife" or td_item == &"fist" or td_item == &"open"   # T-362
		var held_knife: bool = knife_out and _melee_t <= 0.0 and not td_hand   # the knife at rest in the hand (no swing running)
		var melee: bool = _melee_t > 0.0 or td_hand or held_knife
		_gun.visible = not melee
		_td_hand_shape(td_item if td_hand and td_item != &"knife" else &"")
		if td_hand:
			if td_item == &"knife":
				_knife.show()
				_knife.transform = td_xf
				_pose_arm(_hand_r, _arm_r, _forearm_r, td_xf * Transform3D(Basis(Vector3.RIGHT, -1.45), Vector3(0, 0.0, 0.035)), SHOULDER_R, 1.0, 0.013)
			else:
				_knife.hide()   # the empty hand on the knife's own grip frame (its -Z where the hand points)
				_pose_arm(_hand_r, _arm_r, _forearm_r, td_xf * Transform3D(Basis(Vector3.RIGHT, -1.45), Vector3(0, 0.0, 0.035)), SHOULDER_R, 1.0, HANDS_GRIP)
		elif held_knife:
			_knife.show()
			_knife.transform = _knife_rest_pose(delta)
			_pose_arm(_hand_r, _arm_r, _forearm_r, _knife.transform * Transform3D(Basis(Vector3.RIGHT, -1.45), Vector3(0, 0.0, 0.035)),
				SHOULDER_R, 1.0, 0.013)
		elif melee:
			_knife_rest_live = false   # a swing owns the knife: the rest pose starts again from where the swing ends
			var md: Dictionary = _melee_data()
			# (T-412: over this swing's own length; a stand-in pose set from outside runs over the row's)
			var swing_len: float = _melee_swing if _melee_swing > 0.0 and _melee_t <= _melee_swing + 0.0001 else float(md["swing"])
			var mp: float = clampf(1.0 - _melee_t / swing_len, 0.0, 1.0)
			_knife.show()
			if KnifeAnim.enabled:
				_knife.transform = KnifeAnim.pose(melee_id, melee_variant, mp)   # T-412: slash / backhand / stab, light or heavy
			else:
				_knife.position = Vector3(lerpf(0.32, -0.12, mp), lerpf(-0.12, -0.2, mp), lerpf(-0.32, -0.45, _bump(mp, 0.2, 0.8)))
				_knife.rotation = Vector3(lerpf(-0.1, -0.35, mp), lerpf(1.0, -1.1, mp), lerpf(0.3, -0.5, mp))
			_pose_arm(_hand_r, _arm_r, _forearm_r, _knife.transform * Transform3D(Basis(Vector3.RIGHT, -1.45), Vector3(0, 0.0, 0.035)),
				SHOULDER_R, 1.0, 0.013)
		else:
			_knife.hide()
			if _model != null:
				var grip: Transform3D = _grip_r
				var handle: Node3D = _part("Handle")
				if handle != null and _reload_kind == "bolt" and _cycle_t > 0.0:
					# bolt action: the firing hand leaves the grip, works the handle, and comes back
					var cp: float = 1.0 - _cycle_t / maxf(0.01, _cycle_total)
					var reach: float = _seg(cp, 0.0, 0.16) * (1.0 - _seg(cp, 0.8, 1.0))
					var knob: Vector3 = (_model.global_transform.affine_inverse() * handle.global_transform) * Vector3(0.05, 0, 0)
					var at_bolt: Transform3D = Transform3D(Basis(Vector3.BACK, -1.35) * Basis(Vector3.UP, 0.4), knob + Vector3(0.012, 0.004, 0.006))
					grip = grip.interpolate_with(at_bolt, reach)
				_pose_arm(_hand_r, _arm_r, _forearm_r, _vm.transform * _gun.transform * _model.transform * grip, SHOULDER_R, 1.0, _grip_r_radius)
		# support hand: on the gun, carrying a reload prop, or holding the grenade
		var lh: Transform3D
		var watch_lift := 0.0
		if (_cooking or _throw_t > 0.0) and not throw_anim:
			_throw_t = maxf(0.0, _throw_t - delta)
			var back: float = 1.0 if _cooking else _throw_t / 0.25
			# cooking: the grenade is held up on the left, then the arm snaps forward on the throw
			lh = Transform3D(Basis.from_euler(Vector3(0.5, 0.35, 0.25)), Vector3(lerpf(-0.05, -0.095, back), lerpf(-0.02, -0.07, back), lerpf(-0.5, -0.26, back)))
			_frag_prop.show()
			_frag_prop.transform = lh * Transform3D(Basis(), Vector3(-0.01, 0.03, -0.03))
			_hand_l.visible = true
		elif _cooking or _throw_t > 0.0:
			lh = _throw_hand(delta)
			_hand_l.visible = true
		else:
			_frag_prop.hide()
			var gun_xf: Transform3D = _vm.transform * _gun.transform
			if _model != null:
				gun_xf = gun_xf * _model.transform
				var lh_local: Vector3 = (_model.get_node("LeftHand") as Node3D).position
				var pump: Node3D = _part("Pump")
				if pump != null:
					lh_local += pump.position - (_rest["Pump"] as Transform3D).origin
				if lh_override != null:
					lh_local = lh_override
				lh = gun_xf * Transform3D(lh_basis, lh_local)
			else:
				lh = Transform3D(Basis(), Vector3(-0.2, -0.35, -0.2))
			if melee:
				lh = Transform3D(Basis(), Vector3(-0.22, -0.32, -0.25))
			# UPDATE 25: the off-hand's owner (set_offhand): a body held, a reach into the world, the watch. A reload's
			# hand and the grenade keep the hand; a melee swing does too unless the asker outranks it (the shield).
			lh = _offhand_pose(delta, lh, lh_override == null and (not melee or _offhand_top_priority() >= int(_gn(gf.get("offhand", {}), "over_melee_priority"))))
			watch_lift = smoothstep(0.0, 1.0, _watch_lift)
		# T-629: on a gun the support arm comes up from under it (gunfeel.json viewmodel_fit support_shoulder_m /
		# support_pole), so the sleeve no longer crosses the picture from the side; off the gun (a throw, a swing, the
		# off-hand's own poses) it has its old reach back
		var fit: Dictionary = gf.get("viewmodel_fit", {})
		var busy: bool = _cooking or _throw_t > 0.0 or melee
		_support_b = move_toward(_support_b, 0.0 if busy else 1.0, delta * _gn(fit, "support_blend_per_s"))
		var under: float = smoothstep(0.0, 1.0, _support_b) * (1.0 - smoothstep(0.0, 1.0, _oh_b))
		_pose_arm(_hand_l, _arm_l, _forearm_l, lh, SHOULDER_L.lerp(_gv(fit, "support_shoulder_m"), under), -1.0,
				_lh_radius if not (_cooking or _throw_t > 0.0) else 0.03, watch_lift,
				(ELBOW_POLE * Vector3(-1, 1, 1)).lerp(_gv(fit, "support_pole"), under))
		_hand_r.visible = _model != null or melee
		_forearm_r.visible = _hand_r.visible
		for a: MeshInstance3D in _arm_r:
			a.visible = _hand_r.visible
	_tick_watch()
	_tick_vm_fill()
	# ---- Nachtglas: the upgraded glow breathes
	if _model != null and _model.has_node("Nachtglow"):
		# Omni falloff is in absolute units, so in compressed space the same glow is far too strong on the
		# sleeve. compress^2 matches the uncompressed render (checked side by side with vm_shots --compress=1).
		var glow: OmniLight3D = _model.get_node("Nachtglow") as OmniLight3D
		glow.light_energy = (0.32 + 0.16 * sin(_idle_t * 2.3) + _flash_t * 6.0) * _vm_compress * _vm_compress
		var cw: WeaponInstance = current()
		if cw != null and cw.tier >= 2:   # re-taught (T-037): the veins run amber at II and white-hot at III
			glow.light_color = Color(1.0, 0.62, 0.3) if cw.tier == 2 else Color(1.0, 0.92, 0.85)
			glow.light_energy *= 1.4
	# ---- flamethrower stream
	var flaming: bool = _flame != null and is_instance_valid(_flame) and _flame_t > 0.0
	var mxf: Transform3D = _muzzle_world() if (_flash_t > 0.0 or flaming) else global_transform.orthonormalized()
	if flaming:
		# the proxy keeps the old (uncompressed) scale so the stream's size and speed are unchanged
		_muzzle_proxy.global_transform = Transform3D(_vm_true_xf().basis * _muzzle.global_basis, mxf.origin)
	if _flame != null and is_instance_valid(_flame):
		_flame_t -= delta
		_flame.emitting = _flame_t > 0.0
		if flaming:
			# a wall cuts the stream short: the new puffs fly only as far as it (the damage stops there too)
			var k: float = clampf(_stream_len / maxf(1.0, _stream_reach), 0.12, 1.0) * clampf(_stream_reach / 13.0, 0.6, 1.6)
			_flame.initial_velocity_min = FLAME_SPEED * 0.85 * k
			_flame.initial_velocity_max = FLAME_SPEED * 1.15 * k
		if _flame_t > 0.0:
			_flash_light.global_position = mxf.origin - mxf.basis.z
			_flash_light.light_energy = 3.0
	# ---- muzzle flash
	if _flash_t > 0.0:
		_flash_t -= delta
		# Ahead of the muzzle so it lights the world, not the gun's own top surfaces.
		_flash_light.global_position = mxf.origin - mxf.basis.z * 0.6
		_flash_light.light_energy = float(_feel.get("flash_light", 2.0)) * clampf(_flash_t / 0.03, 0.3, 1.0)
		if _flash_t <= 0.0:
			_flash_mesh.hide()
	else:
		_flash_mesh.hide()
		if _flame_t <= 0.0:
			_flash_light.light_energy = 0.0


# ---- feel: data lookup, springs, shot feedback

## Resolved feel / viewmodel tuning for a weapon: data/weapons.json feel.classes[<class>], overlaid by the
## base row's "feel" and then the upgraded row's "feel". Legacy vm_hip / vm_hip_rot / vm_reload_tilt keys
## on the base row still apply.
static func feel_for(w: WeaponInstance) -> Dictionary:
	var t: Dictionary = GLData.table("weapons")
	var root: Dictionary = t.get("feel", {})
	var out: Dictionary = {}
	var classes: Dictionary = root.get("classes", {})
	out.merge(classes.get("default", {}) as Dictionary, true)
	out.merge(classes.get(String(w.weapon_class()), {}) as Dictionary, true)
	var base_row: Dictionary = (t["weapons"] as Dictionary).get(String(w.base_id()), {})
	if base_row.has("vm_hip"):
		out["hip"] = base_row["vm_hip"]
	if base_row.has("vm_hip_rot"):
		out["hip_rot"] = base_row["vm_hip_rot"]
	if base_row.has("vm_reload_tilt"):
		out["reload_tilt"] = base_row["vm_reload_tilt"]
	out.merge(base_row.get("feel", {}) as Dictionary, true)
	if w.upgraded:
		out.merge(w.data.get("feel", {}) as Dictionary, true)
	if not w.kit.is_empty():
		out.merge(w.kit_mods().get("feel", {}) as Dictionary, true)   # attachments (zoom, flash, sound)
	return out


static func _v3(a: Variant) -> Vector3:
	if a is Vector3:
		return a
	var arr: Array = a as Array
	if arr == null or arr.size() < 3:
		return Vector3.ZERO
	return Vector3(float(arr[0]), float(arr[1]), float(arr[2]))


## Viewmodel FOV: scale the rig (k, k, 1) so it projects as if drawn with feel.viewmodel_fov.
## Anti-clipping (D-062): the whole rig is also shrunk uniformly toward the eye by VM_COMPRESS. A uniform
## scale about the projection center leaves every pixel where it was (x/z and y/z are unchanged), so the
## gun looks identical, but it now physically sits within ~0.25 m of the eye, inside the player's 0.35 m
## collision capsule, and the ordinary depth test keeps walls from cutting through it.
func _update_rig_scale() -> void:
	var cam_fov: float = 75.0
	if player != null and player.camera != null:
		cam_fov = player.camera.fov
	var feel_root: Dictionary = GLData.table("weapons").get("feel", {}) as Dictionary
	var vm_fov: float = float(feel_root.get("viewmodel_fov", 56.0))
	_vm_compress = clampf(float(feel_root.get("viewmodel_compress", VM_COMPRESS)), 0.05, 1.0)
	var k: float = tan(deg_to_rad(clampf(cam_fov, 20.0, 150.0)) * 0.5) / tan(deg_to_rad(vm_fov) * 0.5)
	_rig.scale = Vector3(k, k, 1.0) * _vm_compress
	if blood != null:
		blood.set_eye_scale(1.0 / _vm_compress)   # T-386: the gun's blood is sized and placed in real-gun metres
	# Camera shake moves the rendered eye by h/v_offset; shrink about that point, not the camera node, or the
	# compressed gun would shake 1/compress times harder than before.
	_eye_off = Vector3.ZERO
	if player != null and player.camera != null:
		_eye_off = Vector3(player.camera.h_offset, player.camera.v_offset, 0.0)
	# Aimed, the rig rides the shaken eye fully (T-047), so screen shake can't knock the sights off the
	# center ray; at the hip it keeps the D-062 behaviour.
	_rig.position = _eye_off * (1.0 - _vm_compress * (1.0 - smoothstep(0.0, 1.0, ads_t)))


## Maps compressed viewmodel space back to where the viewmodel visually is in the world (undoes the
## VM_COMPRESS shrink about the eye). World-space effects that start at the gun (tracers, smoke, brass,
## dropped mags, the flash light, the flame stream) use this so they keep their size and placement.
func _vm_true_xf() -> Transform3D:
	var eye: Transform3D = global_transform * Transform3D(Basis(), _eye_off)
	return eye * Transform3D(Basis.from_scale(Vector3.ONE / _vm_compress), Vector3.ZERO) * eye.affine_inverse()


## A viewmodel point (global, compressed) at its true world position, pulled back out of any wall between
## the eye and it, so effects never spawn on the far side of the geometry the player is pressed against.
func _vm_world(p_global: Vector3) -> Vector3:
	var p: Vector3 = _vm_true_xf() * p_global
	if not is_inside_tree():
		return p
	var eye: Vector3 = global_transform * _eye_off
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, p, 1)
	if player != null:
		q.exclude = [player.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return p
	var to: Vector3 = (hit["position"] as Vector3) - eye
	return eye + to * maxf(0.0, 1.0 - 0.04 / maxf(0.04, to.length()))


## The muzzle at its true world position / orientation (unscaled basis), wall-clamped.
func _muzzle_world() -> Transform3D:
	if _muzzle == null or not is_instance_valid(_muzzle):
		return global_transform.orthonormalized()
	return Transform3D(_muzzle.global_basis.orthonormalized(), _vm_world(_muzzle.global_position))


## Wall proximity: one short ray along the view; the gun eases back and tips up when you face a wall.
func _tick_wall_pull(delta: float) -> float:
	var WL: Dictionary = (GLData.table("gunfeel") as Dictionary).get("wall", {})
	var reach: float = _gn(WL, "reach")
	var full: float = _gn(WL, "full")
	var target: float = 0.0
	if is_inside_tree():
		var eye: Vector3 = global_transform * _eye_off
		# what the gun backs off from: gunfeel.json wall.mask_layers (Classic: the world; Heavy adds teammates, barricades
		# and doors; never zombies)
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, eye - global_basis.z.normalized() * reach, layers_mask(WL.get("mask_layers", [1])))
		if player != null:
			q.exclude = [player.get_rid()]
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
		if not hit.is_empty():
			var d: float = eye.distance_to(hit["position"] as Vector3)
			target = clampf((reach - d) / maxf(EPS_DIV, reach - full), 0.0, 1.0)
	_wall_b = move_toward(_wall_b, target, delta * _gn(WL, "ramp"))
	return smoothstep(0.0, 1.0, _wall_b)


## A collision mask from 1-based layer numbers (as the editor names them: 1 world, 2 players, 6 barricades, 9 doors).
static func layers_mask(layers: Variant) -> int:
	var m: int = 0
	if layers is Array:
		for l: Variant in (layers as Array):
			if int(l) >= 1 and int(l) <= LAYERS_MAX:
				m |= 1 << (int(l) - 1)
	return m


## UPDATE 25 (T-353, no firing through walls): where a thrown or fired object may start. `want` is its spawn point
## ahead of the eye; when a wall, door or barricade (gunfeel.json wall.spawn_mask_layers) is between the eye and it,
## the object starts wall.spawn_gap short of that surface, on the eye's side. Hitscan already starts at the eye.
func spawn_point(eye: Vector3, want: Vector3) -> Vector3:
	if not is_inside_tree():
		return want
	var WL: Dictionary = (GLData.table("gunfeel") as Dictionary).get("wall", {})
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(eye, want, layers_mask(WL.get("spawn_mask_layers", [1])))
	if player != null:
		q.exclude = [player.get_rid()]
	var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty():
		return want
	var to: Vector3 = (hit["position"] as Vector3) - eye
	var d: float = to.length()
	if d < EPS_LEN:
		return eye
	return eye + to * (maxf(0.0, d - _gn(WL, "spawn_gap")) / d)


## Everything a shot does to the player's view: camera kick (pitch + random yaw, part of it recovering on a
## spring), viewmodel kick-back / climb / roll on its own spring, shake and FOV punch, flash, smoke, brass.
func _shot_feedback(w: WeaponInstance) -> void:
	_kick = 1.0
	var f: Dictionary = _feel
	var ads_k: float = _shot_ads_k()
	# Aim recoil = the weapon's pattern (_apply_recoil_pattern); the camera kick on top is a short visual punch
	# that springs fully back (punch share of the feel numbers), and the viewmodel kick is separate again.
	_camera_punch(w, ads_k)
	_apply_recoil_pattern(w, ads_k)
	_vm_kick(1.0)
	_on_shot_fx(float(f.get("flash_time", 0.05)))
	if _muzzle != null and _model != null and not _model.has_meta("wonder") and not bool(f.get("smoke", false)):
		_presentation.note_flash()
	if bool(f.get("smoke", false)) and _muzzle != null and is_inside_tree():
		var fx: GunFx = GunFx.get_for(self)
		if fx != null:
			var mx: Transform3D = _muzzle_world()
			fx.smoke(mx.origin - mx.basis.z * 0.05, -mx.basis.z, float(f.get("smoke_k", 1.0)))


## The held weapon's recoil profile (the gun's own kick; the camera's aim pattern is recoil_for / T-352): feel keys
## vm_back (kick back, m), vm_lift (rise of the gun, share of vm_back), vm_climb (muzzle rise, deg), vm_side (side
## jitter, share of vm_back), vm_roll (roll / yaw jitter, deg), vm_spring / vm_damp (stiffness 1/s, damping ratio)
## and vm_recover (recovery time, s: when set it gives the stiffness, settle_k / (vm_damp x vm_recover), so the kick
## settles within about 5 % in that time). Rows that leave a key out take the class value, then gunfeel.json recoil.
func recoil_profile() -> Dictionary:
	var RC: Dictionary = (GLData.table("gunfeel") as Dictionary).get("recoil", {})
	return {"back": float(_feel.get("vm_back", 0.03)), "lift": float(_feel.get("vm_lift", 0.12)), "climb": float(_feel.get("vm_climb", 4.0)),
		"side": float(_feel.get("vm_side", _gn(RC, "side"))), "roll": float(_feel.get("vm_roll", 2.0)), "spring": kick_w(),
		"damp": float(_feel.get("vm_damp", 0.55)), "recover": float(_feel.get("vm_recover", _gn(RC, "recover")))}


## The kick spring's stiffness: vm_spring, or from vm_recover when the profile sets a recovery time.
func kick_w() -> float:
	var RC: Dictionary = (GLData.table("gunfeel") as Dictionary).get("recoil", {})
	var t: float = float(_feel.get("vm_recover", _gn(RC, "recover")))
	if t > 0.0:
		return clampf(_gn(RC, "settle_k") / (maxf(MIN_SHARE, float(_feel.get("vm_damp", 0.55))) * t), _gn(RC, "w_min"), _gn(RC, "w_max"))
	return float(_feel.get("vm_spring", 20.0))


## The shot's ADS factor for the camera punch and the aim pattern (feel ads_recoil).
func _shot_ads_k() -> float:
	return lerpf(1.0, float(_feel.get("ads_recoil", 0.65)), ads_t)


## The camera's visual punch of one shot (springs fully back; separate from the aim pattern and the gun's kick).
## The player's shots and the player bot's view (bot_shot_fx) share it.
func _camera_punch(w: WeaponInstance, ads_k: float) -> void:
	if player == null:
		return
	var f: Dictionary = _feel
	var punch: float = float(recoil_cfg(w).get("punch", 0.45))
	player.kick_camera(float(f.get("cam_pitch", 1.0)) * ads_k * punch, float(f.get("cam_yaw", 0.3)) * ads_k * punch, 0.0,
		float(f.get("cam_recover", 12.0)), float(f.get("shake", 0.05)) * ads_k, float(f.get("fov_punch", 0.5)) * ads_k)


## Viewmodel kick impulse (scaled by `strength`): back along the barrel, muzzle climb, random roll / yaw.
## The wonder weapons call it with their own strengths (Totenglocke, Lodestone, Undertow): keep its meaning.
func _vm_kick(strength: float) -> void:
	var f: Dictionary = _feel
	var RC: Dictionary = (GLData.table("gunfeel") as Dictionary).get("recoil", {})
	var ads_k: float = lerpf(1.0, float(f.get("ads_kick", 0.5)), ads_t) * strength
	var wv: float = kick_w()
	var amp: float = wv * _gn(RC, "amp") * ads_k   # velocity impulse: peak displacement ~= vm_back at vm_damp 0.5
	var back: float = float(f.get("vm_back", 0.03))
	var climb: float = deg_to_rad(float(f.get("vm_climb", 4.0)))
	var roll: float = deg_to_rad(float(f.get("vm_roll", 2.0)))
	var side: float = float(f.get("vm_side", _gn(RC, "side")))
	var yj: float = _gn(RC, "yaw_jitter")
	var rj: float = _gn(RC, "roll_jitter")
	_vk_pv += Vector3(randf_range(-side, side) * back, back * float(f.get("vm_lift", 0.12)), back) * amp
	_vk_rv += Vector3(climb, randf_range(-yj, yj) * roll, randf_range(-rj, rj) * roll) * amp


## Resolved recoil pattern for a weapon: weapons.json recoil.classes.default < classes[<class>] <
## recoil.weapons[<base id>] < the weapon row's "recoil" (base row, then the upgraded row).
static func recoil_for(w: WeaponInstance) -> Dictionary:
	var t: Dictionary = GLData.table("weapons")
	var root: Dictionary = t.get("recoil", {})
	var classes: Dictionary = root.get("classes", {})
	var out: Dictionary = {}
	out.merge(classes.get("default", {}) as Dictionary, true)
	out.merge(classes.get(String(w.weapon_class()), {}) as Dictionary, true)
	out.merge((root.get("weapons", {}) as Dictionary).get(String(w.base_id()), {}) as Dictionary, true)
	var base_row: Dictionary = (t["weapons"] as Dictionary).get(String(w.base_id()), {})
	out.merge(base_row.get("recoil", {}) as Dictionary, true)
	if w.upgraded:
		out.merge(w.data.get("recoil", {}) as Dictionary, true)
	if not w.kit.is_empty():
		out = WeaponKit.apply_recoil(out, w)   # attachments (compensator, stock, bipod)
	return out


func recoil_cfg(w: WeaponInstance) -> Dictionary:
	if w == null:
		return {}
	var key: StringName = StringName(String(w.id) + w.kit_sig())
	if key != _recoil_id:
		_recoil_id = key
		_recoil = recoil_for(w)
	return _recoil


## The per-weapon recoil pattern (deterministic per shot index; separate from the viewmodel's visual kick):
## shot i climbs v x min(v_max_mult, 1 + v_growth x i) degrees, swings sideways along h_swing x sin(i x h_freq
## + phase) plus a small random +-h, and (1 - keep) of the burst drifts back after recover_delay. The index
## resets after `reset` seconds without a shot.
func _apply_recoil_pattern(w: WeaponInstance, ads_k: float) -> void:
	var rc: Dictionary = recoil_cfg(w)
	if _since_shot > float(rc.get("reset", 0.35)):
		_shot_i = 0
	var i: float = float(_shot_i)
	var v: float = float(rc.get("v", 0.6)) * minf(float(rc.get("v_max_mult", 1.5)), 1.0 + float(rc.get("v_growth", 0.0)) * i)
	var phase: float = float(absi(hash(String(w.base_id()))) % 628) * 0.01
	var h: float = float(rc.get("h_swing", 0.0)) * sin(i * float(rc.get("h_freq", 0.7)) + phase) + randf_range(-1.0, 1.0) * float(rc.get("h", 0.15))
	var crouch_k: float = float(rc.get("crouch_mult", 0.85)) if (player.crouching or player.prone) else 1.0
	crouch_k *= float(PerkManager.stat(player.player_id, "recoil_mult", 1.0))   # Twin Barrel II (T-075)
	player.apply_recoil_pattern(v * ads_k * crouch_k, h * ads_k * crouch_k, float(rc.get("keep", 0.3)), float(rc.get("recover", 7.0)),

		float(rc.get("recover_delay", 0.12)))
	_shot_i += 1
	_since_shot = 0.0


## Hip bloom: grows with each shot (recoil "bloom"), holds while you keep firing, then shrinks: fast standing
## still, slower on the move, faster again crouched.
func _tick_bloom(delta: float) -> void:
	if bloom <= 0.0 or _since_shot < 0.09:
		return
	var rc: Dictionary = recoil_cfg(current())
	var still: bool = player == null or player.horizontal_speed() < 0.6
	var rate: float = float(rc.get("bloom_still", 9.0)) if still else float(rc.get("bloom_move", 4.5))
	if player != null and (player.crouching or player.prone):
		rate *= 1.4
	bloom = move_toward(bloom, 0.0, rate * delta)


## Movement feel on the whole first-person rig (on top of the hip / ADS pose, so the sight picture is untouched
## when aimed): weapon inertia (the gun lags changes of velocity), and the mantle dip / roll.
func _feel_rig(delta: float) -> void:
	if player == null or _rig == null:
		return
	var C: Dictionary = GLData.table("movement").get("camera", {})
	var gf: Dictionary = GLData.table("gunfeel")
	var SW: Dictionary = gf.get("sway", {})
	var PO: Dictionary = gf.get("poses", {})
	var hip_k: float = 1.0 - smoothstep(0.0, 1.0, ads_t)
	var dv: Vector3 = (player.velocity - _vel_prev)
	_vel_prev = player.velocity
	var local_dv: Vector3 = global_basis.inverse() * dv          # camera space: x right, y up, z back
	var wts: Vector3 = _gv(SW, "inertia_weights")
	var push: Vector3 = Vector3(-local_dv.x * wts.x, -local_dv.y * wts.y, -local_dv.z * wts.z) * float(C.get("inertia", 0.0042))
	_inertia_v += push * _gn(SW, "inertia_impulse")
	var r: Array = TickSpring.advance(_inertia, _inertia_v, Vector3.ZERO, _gn(SW, "inertia_w"), _gn(SW, "inertia_z"), _inertia_acc, delta)
	_inertia = (r[0] as Vector3).limit_length(float(C.get("inertia_max", 0.03)))
	_inertia_v = r[1]
	_inertia_acc = r[2]
	var inertia: Vector3 = (r[3] as Vector3).limit_length(float(C.get("inertia_max", 0.03)))
	var mk: float = (player.mantle_k() if player.has_method("mantle_k") else 0.0) * _lk(&"move_poses")
	var off: Vector3 = (inertia * _lk(&"inertia") + _gv(PO, "mantle_pos") * mk) * hip_k
	_rig.position += off * _vm_compress
	_rig.rotation = _gv(PO, "mantle_rot_rad") * mk * hip_k


var _slide_b: float = 0.0
var _dive_b: float = 0.0
var _wr_b: float = 0.0
var _prone_b: float = 0.0
var _strafe: float = 0.0                    # strafe tilt spring: roll (radians) and its velocity, on the 60 Hz grid
var _strafe_v: float = 0.0
var _strafe_acc: float = 0.0
var _strafe_show: float = 0.0


## UPDATE 25: the movement poses of the slide, the dolphin dive, its get-up, prone and the wall run (gunfeel.json poses;
## the Player's sliding, diving, getup_k(), wallrun_side(): T-351 fills the last three). Returns [position offset
## (rig metres), rotation (degrees, composed as a rotation of its own)], both already times hip_k. Ramps are linear
## in time (the same at any frame rate) and eased with smoothstep.
func _move_poses(delta: float, PO: Dictionary, hip_k: float) -> Array:
	var diving: bool = bool(player.get("diving")) if "diving" in player else false
	var getup: float = clampf(float(player.call(&"getup_k")), 0.0, 1.0) if player.has_method(&"getup_k") else 0.0
	var side: float = clampf(float(player.call(&"wallrun_side")), -1.0, 1.0) if player.has_method(&"wallrun_side") else 0.0
	_slide_b = move_toward(_slide_b, 1.0 if player.sliding else 0.0, delta * _gn(PO, "slide_rate"))
	_dive_b = move_toward(_dive_b, 1.0 if diving else 0.0, delta * _gn(PO, "dive_rate"))
	_wr_b = move_toward(_wr_b, side, delta * _gn(PO, "wallrun_rate"))
	_prone_b = move_toward(_prone_b, 1.0 if player.prone else 0.0, delta * _gn(PO, "prone_rate"))
	var prone_e: float = smoothstep(0.0, 1.0, _prone_b) * hip_k
	var slide_e: float = smoothstep(0.0, 1.0, _slide_b) * hip_k
	var dive_e: float = smoothstep(0.0, 1.0, _dive_b) * hip_k
	var getup_e: float = smoothstep(0.0, 1.0, getup) * hip_k
	var wr_a: float = smoothstep(0.0, 1.0, absf(_wr_b)) * hip_k
	var wr_s: float = signf(_wr_b) * wr_a
	var wp: Vector3 = _gv(PO, "wallrun_pos")
	var wr: Vector3 = _gv(PO, "wallrun_rot_deg")
	var p: Vector3 = _gv(PO, "slide_pos") * slide_e + _gv(PO, "dive_pos") * dive_e + _gv(PO, "getup_pos") * getup_e + _gv(PO, "prone_pos") * prone_e 		+ Vector3(wp.x * wr_s, wp.y * wr_a, wp.z * wr_a)
	var r: Vector3 = _gv(PO, "slide_rot_deg") * slide_e + _gv(PO, "dive_rot_deg") * dive_e + _gv(PO, "getup_rot_deg") * getup_e + _gv(PO, "prone_rot_deg") * prone_e 		+ Vector3(wr.x * wr_a, wr.y * wr_s, wr.z * wr_s)
	return [p, r]


## UPDATE 25: the strafe tilt. The player's sideways speed in view space (share of the walk speed, capped) sets a
## roll target (tilt.deg at full walk strafe; positive leans the gun into the strafe) on a spring stepped on the 60 Hz
## grid; aimed, ads_keep of it stays (a roll about the sight line: the sights stay on the centre). Also a small
## sideways lag (lag_m) opposite the strafe. Returns [roll radians, lag metres].
func _strafe_tilt(delta: float, TL: Dictionary, ads_e: float) -> Array:
	var walk: float = maxf(EPS_DIV, float(GLData.table("player").get("walk_speed", 4.5)))
	var lat: float = (global_basis.inverse() * player.velocity).x / walk if is_inside_tree() else (player.velocity.x / walk)
	var cap: float = _gn(TL, "speed_cap")
	lat = clampf(lat, -cap, cap)
	var target: float = -lat * deg_to_rad(_gn(TL, "deg"))
	var r: Array = TickSpring.advance(_strafe, _strafe_v, target, maxf(MIN_TIME, _gn(TL, "w")), _gn(TL, "z"), _strafe_acc, delta)
	_strafe = r[0]
	_strafe_v = r[1]
	_strafe_acc = r[2]
	_strafe_show = r[3]
	var k: float = lerpf(1.0, _gn(TL, "ads_keep"), ads_e)
	var lag: float = _strafe_show / maxf(EPS_LEN, deg_to_rad(_gn(TL, "deg"))) * _gn(TL, "lag_m") if _gn(TL, "deg") > 0.0 else 0.0
	return [_strafe_show * k, lag * (1.0 - ads_e)]


## Skyhook Sekt II (T-105): the gun comes up at once after a landing.
func instant_sprint_out() -> void:
	_sprint_out_t = 0.0


## The jump / landing spring's stiffness: gunfeel.json jump_land.w, or (0, Classic) the held weapon's kick stiffness.
func _jl_w() -> float:
	var jw: float = _gn((GLData.table("gunfeel") as Dictionary).get("jump_land", {}), "w")
	return jw if jw > 0.0 else kick_w()


## Jump take-off: an impulse on the jump / landing spring (gunfeel.json jump_land.jump_*, x movement.json
## jump.takeoff_dip). Classic dips (and a hair of roll); Heavy lifts.
func on_jump() -> void:
	var JL: Dictionary = (GLData.table("gunfeel") as Dictionary).get("jump_land", {})
	var k: float = float((GLData.table("movement").get("jump", {}) as Dictionary).get("takeoff_dip", 0.6))
	var m: float = k * _jl_w() * _gn(JL, "impulse_mult")
	_jl_pv += _gv(JL, "jump_pos") * m
	_jl_rv += _gv(JL, "jump_rot_rad") * m


## Landing: a jolt proportional to the fall speed, on the jump / landing spring (also the slide, mantle and wall-run
## starts' small jolts, which call this with a fixed speed).
func on_landed(fall_speed: float) -> void:
	var JL: Dictionary = (GLData.table("gunfeel") as Dictionary).get("jump_land", {})
	var lo: float = _gn(JL, "land_min_speed")
	var k: float = clampf((fall_speed - lo) / maxf(EPS_DIV, _gn(JL, "land_full_speed") - lo), 0.0, 1.0)
	if k <= 0.0:
		return
	var m: float = k * _jl_w() * _gn(JL, "impulse_mult")
	_jl_pv += _gv(JL, "land_pos") * m
	_jl_rv += _gv(JL, "land_rot_rad") * m


## Bolt / pump cycling after a shot, and pistol slide blowback. Returns 0..1, how far into a bolt / pump
## stroke the hand is (the viewmodel cants with it).
func _animate_cycle(delta: float) -> float:
	var bolt: Node3D = _part("Bolt")
	var handle: Node3D = _part("Handle")
	var pump: Node3D = _part("Pump")
	var slide: Node3D = _part("Slide")
	var cp: float = -1.0
	if _cycle_t > 0.0:
		_cycle_t = maxf(0.0, _cycle_t - delta)
		cp = 1.0 - _cycle_t / maxf(0.01, _cycle_total)
	# bolt rifles: handle up, back, forward, down (also held open while loading)
	if bolt != null and (_reload_kind == "bolt"):
		var up: float = 0.0
		var back: float = 0.0
		if cp >= 0.0:
			up = _seg(cp, 0.05, 0.25) * (1.0 - _seg(cp, 0.75, 0.95))
			back = _seg(cp, 0.25, 0.45) * (1.0 - _seg(cp, 0.5, 0.72))
			if cp >= 0.45 and not _cycle_ejected:
				_cycle_ejected = true
				_eject_casing()
		up = maxf(up, _bolt_open)
		back = maxf(back, _bolt_open)
		bolt.position = (_rest["Bolt"] as Transform3D).origin + Vector3(0, 0, 0.075 * back)
		if handle != null:
			handle.rotation_degrees.z = lerpf((_rest["Handle"] as Transform3D).basis.get_euler().z * 57.2958, 25.0, up)
	if pump != null and cp >= 0.0:
		var pb: float = _seg(cp, 0.05, 0.4) * (1.0 - _seg(cp, 0.45, 0.85))
		pump.position = (_rest["Pump"] as Transform3D).origin + Vector3(0, 0, 0.09 * pb)
		if cp >= 0.4 and not _cycle_ejected:
			_cycle_ejected = true
			_eject_casing()
	if slide != null:
		var w: WeaponInstance = current()
		var locked: bool = w != null and w.mag == 0
		var sb: float = 1.0 if locked else 0.0
		if _blowback_t > 0.0:
			_blowback_t = maxf(0.0, _blowback_t - delta)
			sb = maxf(sb, sin((1.0 - _blowback_t / 0.07) * PI))
			slide.position = (_rest["Slide"] as Transform3D).origin + Vector3(0, 0, 0.03 * sb)
	elif _blowback_t > 0.0:
		_blowback_t = maxf(0.0, _blowback_t - delta)
		if bolt != null and _reload_kind != "bolt":
			bolt.position = (_rest["Bolt"] as Transform3D).origin + Vector3(0, 0, 0.03 * sin((1.0 - _blowback_t / 0.07) * PI))
	if cp >= 0.0 and (pump != null or (bolt != null and _reload_kind == "bolt")):
		return _bump(cp, 0.0, 1.0)
	return 0.0


## Reload part animation for progress p (0..1). Returns the support hand's target in gun space,
## or null to keep it on the weapon.
func _animate_reload(p: float) -> Variant:
	var mag: Node3D = _part("Mag")
	var lh_home: Vector3 = (_model.get_node("LeftHand") as Node3D).position
	var pouch: Vector3 = Vector3(-0.05, -0.35, 0.15)
	match _reload_kind:
		"mag", "pistol", "drum", "capsule":
			if mag == null:
				return null
			var mrest: Vector3 = (_rest["Mag"] as Transform3D).origin
			var out_dir: Vector3 = Vector3(0, -1, 0) if _reload_kind != "capsule" else Vector3(0, 0, 1)
			if _reload_kind == "drum":
				out_dir = Vector3(0, -0.6, 0.3)
			if _model.has_meta("mag_dir"):
				# T-248: a magazine that is not under the gun pulls out the way it went in (the Type 100's, the
				# Sten's and the FG 42's from the left side, the Bren's off the top)
				out_dir = (_model.get_meta("mag_dir") as Vector3).normalized()
			var hold: Vector3 = out_dir.normalized() * 0.04
			# old mag out (T-098: the Ashlight's capsule slides out of the back of the chamber only a little, then the hand
			# carries it down: a capsule pulled 12 cm back toward the eye, and a fresh one fed in from 25 cm behind, swung
			# past the camera's near plane in the tilted reload pose)
			var capsule: bool = _reload_kind == "capsule"
			if capsule:
				pouch.z = 0.10 # keep the long replacement cartridge below and forward of the eye
			var o: float = _seg(p, 0.06, 0.22)
			mag.position = mrest + out_dir * (0.12 if not capsule else 0.04) * o
			if capsule:
				mag.position += Vector3(-0.01, -0.07, 0.0) * _seg(p, 0.14, 0.24)
			if p >= 0.24:
				if mag.visible:
					_spawn_debris(mag, Vector3(0, -1.0, 0.1), true)
				mag.hide()
			else:
				mag.show()
			# Grab before extraction, follow the moving magazine through release,
			# then carry the replacement from the pouch with the same grip offset.
			if p < 0.5:
				return lh_home.lerp(mag.position + hold, _seg(p, 0.0, 0.06)).lerp(pouch, _seg(p, 0.24, 0.42))
			var ins: float = _seg(p, 0.5, 0.72)
			var seat: float = _seg(p, 0.72, 0.8)
			var mag_from: Vector3 = mrest + out_dir * 0.25
			var mag_near: Vector3 = mrest + out_dir * 0.04
			if capsule:
				# the fresh capsule comes up from below the grip to the chamber's open back, then slides in
				mag_from = mrest + Vector3(-0.015, -0.13, 0.03)
				mag_near = mrest + out_dir * 0.035
			var mag_pos: Vector3 = (pouch - hold).lerp(mag_from.lerp(mag_near, ins), _seg(p, 0.5, 0.6)).lerp(mrest, seat)
			var hand: Vector3 = mag_pos + hold
			if p < 0.8:
				_set_prop("capsule" if capsule else "mag")
				if _prop != null:
					_prop.position = mag_pos
				return hand
			mag.show()
			mag.position = mrest
			_clear_prop()
			if _reload_started_empty:
				# rack the bolt / slide
				var rack_target: Node3D = _part("Slide") if _part("Slide") != null else _part("Bolt")
				if rack_target != null:
					var r: float = _bump(p, 0.84, 0.97)
					rack_target.position = (_rest[String(rack_target.name)] as Transform3D).origin + Vector3(0, 0, 0.04 * r)
					return hand.lerp(rack_target.position + Vector3(-0.03, 0.0, 0.02), _seg(p, 0.8, 0.86)).lerp(lh_home, _seg(p, 0.94, 1.0))
			return hand.lerp(lh_home, _seg(p, 0.82, 0.98))
		"belt":
			var cover: Node3D = _part("Cover")
			if cover != null:
				cover.rotation.x = -1.1 * _seg(p, 0.05, 0.18) * (1.0 - _seg(p, 0.72, 0.84))
			if mag != null:
				var br: Vector3 = (_rest["Mag"] as Transform3D).origin
				var out: float = _seg(p, 0.18, 0.32)
				var back_in: float = _seg(p, 0.48, 0.68)
				mag.position = br + Vector3(0, -0.3, 0.0) * (out * (1.0 - back_in))
				if p > 0.3 and p < 0.48:
					mag.hide()
				else:
					mag.show()
				var grab: Vector3 = mag.position + Vector3(0, -0.05, 0)
				var exchange := _seg(p, 0.3, 0.39) * (1.0 - _seg(p, 0.39, 0.48))
				return lh_home.lerp(grab.lerp(pouch, exchange), _seg(p, 0.1, 0.18) * (1.0 - _seg(p, 0.85, 0.98)))
		"bolt":
			# Empty: stripper clip from above. Per-round: one cartridge at a time (bolt held open).
			var feed: Node3D = _part("Mag")
			var feed_pos: Vector3 = feed.position if feed != null else Vector3(0, 0.055, -0.03)
			_bolt_open = 1.0
			if _reload_per_round:
				var hand_r: Vector3 = lh_home.lerp(pouch, _seg(p, 0.0, 0.17)).lerp(feed_pos + Vector3(-0.03, 0.07, 0.01), _seg(p, 0.17, 0.45)).lerp(feed_pos + Vector3(-0.03, 0.03, 0.0), _seg(p, 0.5, 0.85))
				_set_prop("shell")
				if _prop != null:
					_prop.scale = Vector3(0.55, 0.55, 1.1)
					_prop.position = hand_r + Vector3(0.03, -0.02, 0.0)
					_prop.visible = p >= 0.17 and p < 0.85
				return hand_r.lerp(lh_home, _seg(p, 0.85, 1.0))
			if p > 0.72:
				_bolt_open = 1.0 - _seg(p, 0.75, 0.92)
			if p < 0.2:
				return lh_home.lerp(pouch, _seg(p, 0.0, 0.18))
			var above: Vector3 = feed_pos + Vector3(-0.03, 0.09, 0.0)
			var press: Vector3 = feed_pos + Vector3(-0.03, 0.035, 0.0)
			var hand_c: Vector3 = pouch.lerp(above, _seg(p, 0.2, 0.42)).lerp(press, _seg(p, 0.45, 0.66))
			if p < 0.7:
				_set_prop("clip")
				if _prop != null:
					_prop.position = hand_c + Vector3(0.03, -0.03, 0.0)
				return hand_c
			_clear_prop()
			return press.lerp(lh_home, _seg(p, 0.7, 0.95))
		"shell":
			var port: Vector3 = (_model.get_node("Mag") as Node3D).position if _model.get_node_or_null("Mag") != null else Vector3(0, -0.01, -0.03)
			var hand_s: Vector3 = lh_home.lerp(pouch, _seg(p, 0.0, 0.17)).lerp(port + Vector3(-0.02, -0.07, 0.04), _seg(p, 0.17, 0.45)).lerp(port + Vector3(-0.02, -0.035, -0.01), _seg(p, 0.5, 0.82))
			_set_prop("shell")
			if _prop != null:
				_prop.position = hand_s + Vector3(0.02, 0.03, -0.01)
				_prop.visible = p >= 0.17 and p < 0.83
			return hand_s.lerp(lh_home, _seg(p, 0.83, 1.0))
		"enbloc":
			var clip: Node3D = mag
			var crest: Vector3 = (_rest["Mag"] as Transform3D).origin if clip != null else Vector3(0, 0.04, -0.02)
			if clip != null:
				clip.hide()
			_set_prop("enbloc")
			var thumb: Vector3 = pouch.lerp(crest + Vector3(-0.02, 0.1, 0.0), _seg(p, 0.15, 0.42)).lerp(crest + Vector3(-0.02, 0.05, 0.0), _seg(p, 0.45, 0.62))
			if _prop != null:
				_prop.position = (thumb + Vector3(0.02, -0.05, 0.0)) if p < 0.62 else crest
			var opr: Node3D = _part("Bolt")
			if opr != null:
				opr.position = (_rest["Bolt"] as Transform3D).origin + Vector3(0, 0, 0.06 * (1.0 - _seg(p, 0.66, 0.72)))
			if p < 0.15:
				return lh_home.lerp(pouch, _seg(p, 0.0, 0.14))
			if p < 0.62:
				return thumb
			return (crest + Vector3(-0.02, 0.05, 0.0)).lerp(lh_home, _seg(p, 0.7, 0.95))
		"break":
			var br2: Node3D = _part("Barrels")
			if br2 != null:
				br2.rotation.x = -0.6 * _seg(p, 0.03, 0.18) * (1.0 - _seg(p, 0.8, 0.92))
			if p > 0.2 and p < 0.24 and _prop_kind != "ejected":
				_prop_kind = "ejected"
				_eject_reload_cases()
			var cylinder: bool = _model.has_meta("cylinder")
			var breech := Vector3(-0.016, 0.066, 0.05) if cylinder else Vector3(0, 0.035, -0.04)
			var offset := Vector3(-0.02, -0.025, 0.02)
			var grab := lh_home.lerp(pouch, _seg(p, 0.15, 0.3)).lerp(breech + offset, _seg(p, 0.35, 0.7))
			if p >= 0.35 and p < 0.75:
				_set_prop("rounds6" if cylinder else "shell")
				if _prop != null:
					_prop.position = grab - offset
					_prop.rotation.x = -0.6
			elif p >= 0.75:
				_clear_prop()
			return grab.lerp(lh_home, _seg(p, 0.75, 0.98))
		"rocket":
			_set_prop("rocket")
			if _prop != null:
				var rr: Vector3 = (_rest["Rocket"] as Transform3D).origin if _rest.has("Rocket") else Vector3(0, 0.07, 0.62)
				_prop.position = (rr + Vector3(-0.15, -0.3, 0.2)).lerp(rr, _seg(p, 0.15, 0.5)).lerp(rr + Vector3(0, 0, -0.3), _seg(p, 0.5, 0.75))
				_prop.visible = p < 0.76
				return lh_home.lerp(_prop.position + Vector3(-0.04, -0.04, 0.12), _seg(p, 0.0, 0.15) * (1.0 - _seg(p, 0.76, 0.98)))
		"fuel":
			var valve: Node3D = _part("Valve")
			if valve != null:
				valve.rotation.z = TAU * 1.5 * _seg(p, 0.2, 0.8)
				return lh_home.lerp(valve.position + Vector3(-0.03, 0.0, 0.0), _seg(p, 0.05, 0.2) * (1.0 - _seg(p, 0.85, 0.98)))
		"bell":
			return bell_logic().reload_hand(p, _part("Crank"), lh_home)   # the crank IS the reload
		"crank":
			return WonderLook.reload_crank(self, p, lh_home)   # T-090: the Sankt-Elmsfeuer's magneto crank
		"lodestone":
			return gravity_logic().reload_hand(p, _model, lh_home)   # T-105: the lens's quarter turn in the cradle
		"undertow":
			# Apply this tick's stroke before the support-hand solver. It already
			# adds the pump's travel to the weapon-specific LeftHand marker.
			var stroke: Variant = harpoon_logic().reload_hand(p, _model, lh_home)
			if stroke != null:
				_part("Pump").position.z = (stroke as Vector3).z
	return null


# ---------------------------------------------------------------- player bot mode (T-071)

var _bot_view_index: int = -1

## Player bot mode (T-071): the local human's own holder while the bots' brain plays them. The brain (BotAim) owns
## firing, reloads and the ammo; this only keeps the first-person view honest: the gun in hand (rebuilt after the
## brain swaps), the raise, the sprint pose, the reload animation and its sound cues, the bob and sway. It never
## moves ammo (the brain's reload does).
func bot_view_tick(delta: float, sprinting: bool, reloading: bool, reload_left: float, ads: bool = false) -> void:
	if mirror:
		return
	_swap_t = maxf(0.0, _swap_t - delta)
	_kick = move_toward(_kick, 0.0, delta * 6.0)
	_tick_bloom(delta)
	_sprinting = sprinting
	var w: WeaponInstance = current()
	if sprinting:
		_sprint_out_total = sprint_out_time(w)
		_sprint_out_t = _sprint_out_total
	else:
		_sprint_out_t = maxf(0.0, _sprint_out_t - delta)
	if _bot_view_index != current_index:
		var first: bool = _bot_view_index < 0
		_bot_view_index = current_index
		if _reloading:
			_reloading = false
			_cues = []
			_cue_i = 0
		if not first:
			_swap_t = SWAP_TIME * (w.draw_mult() if w != null else 1.0)
			AudioDirector.play_2d("weapon_raise", -6.0)
		_rebuild_gun()
	# the brain's aim already counts as down the sights when it engages at range: the view shows it (was always hip)
	var want_ads: bool = ads and not sprinting and not reloading and _swap_t <= 0.0
	_tick_ads(delta, want_ads, w)
	if w != null:
		if reloading and not _reloading:
			_reloading = true
			_reload_per_round = false
			_reload_t = maxf(0.05, reload_left)
			_on_reload_started(w)
			_set_reload_cues()
		elif reloading:
			if reload_left > _reload_t + 0.05:
				_reload_total = maxf(0.05, reload_left)   # a round-by-round reload's next shell
				_cue_i = 0
			_reload_t = maxf(0.0, reload_left)
			_tick_reload_cues()
		elif _reloading:
			_reloading = false
			_flush_reload_cues()
			_on_reload_finished()
	_animate(delta, sprinting)


## The control came back to the player: the holder picks up where the brain left the guns (the gun in hand is
## the one shown; no half-finished reload animation).
func bot_view_release() -> void:
	if _reloading:
		_cancel_reload()
	if _bot_view_index >= 0 and _bot_view_index != current_index:
		_rebuild_gun()
	_bot_view_index = -1
	_reload_queued = false


## One shot the player bot's brain fired (BotAim.fire): the viewmodel kick, the muzzle flash, the 2D fire sound,
## the bolt / brass, a visual-only camera punch (no aim change: the brain aims), the hitmarker, and the co-op relay
## (Net.session.local_fired) so the other peers see the shot.
func bot_shot_fx(w: WeaponInstance, origin: Vector3, end: Vector3, hit: bool) -> void:
	if mirror or w == null:
		return
	_fired_this_frame = true
	_since_shot = 0.0
	_kick = 1.0
	_camera_punch(w, _shot_ads_k())   # the same punch as a shot of your own; no aim pattern (the brain aims)
	_vm_kick(1.0)
	_on_shot_fx(float(_feel.get("flash_time", 0.05)))
	_play_report(w)
	if w.mag == 0 and w.mag_size() > 1:
		AudioDirector.play_2d("last_round_click", -3.0, 0.0)
	if hit and bool(GLSettings.values.get("hit_sounds", true)):
		AudioDirector.play_2d("hitmarker", -6.0)
	_after_shot_anim(w)
	_last_impact = end
	_report_fire(0, w.id, origin, end)


# ---- UPDATE 25 contract (docs/u25/CONTRACT.md): T-353 owns and fills these; other sections only call them. ----

## The off-hand (left arm). `source` names who asks (&"interact", &"shield", &"watch", &"reload", ...); the highest
## `priority` wins, the gun's foregrip when nobody asks. `target`: a world-space Vector3 the hand reaches to, or a
## Transform3D in rig space, or null for a free-arm pose. `pose`: the hand shape / arm pose (&"reach", &"push",
## &"take", &"pull", &"hold_body", &"free", &"watch").
func set_offhand(source: StringName, target: Variant, pose: StringName = &"reach", priority: int = 0) -> void:
	_offhand[source] = {"source": source, "target": target, "pose": pose, "priority": priority}


func clear_offhand(source: StringName) -> void:
	_offhand.erase(source)


## True while the left hand is off the gun for someone (the body shield, a reach): the gun is held one-handed.
func offhand_busy() -> bool:
	return not _offhand.is_empty()


## The request that owns the left hand now ({} = nobody: the gun's foregrip): the highest priority, the first
## asked among equals.
func offhand_top() -> Dictionary:
	var best: Dictionary = {}
	for r: Dictionary in _offhand.values():
		if best.is_empty() or int(r["priority"]) > int(best["priority"]):
			best = r
	return best


func _offhand_top_priority() -> int:
	var top: Dictionary = offhand_top()
	return -1 if top.is_empty() else int(top["priority"])


var _offhand: Dictionary = {}               # source -> {source, target, pose, priority[, blend_in, blend_out]} (set_offhand)
var _oh_b: float = 0.0                      # 0 = the hand on the gun, 1 = on the request's target (eased)
var _oh_last: Transform3D = Transform3D.IDENTITY   # the last request's hand, rig space (the hand eases back from it)
var _oh_out: float = 0.0                    # the last request's return time (s)
var _oh_pose: String = ""                   # the pose whose hand shape the left hand wears ("" = the gun's grip)
var _watch_lift := 0.0                    # independent of whether the hand has already left the grip
var _watch_wanted: bool = false             # the check_watch key, held (tick), and nothing cancels it
## The off-hand's reach into the world (presentation over the interact system: Player.interact_target and
## interact_progress, read on the local player's machine; the hold's timing and prompt are the Player's).
var _ia_node: Interactable = null
var _ia_kind: String = ""
var _ia_phase: int = 0                      # 0 none, 1 reaching / holding, 2 the act after the use (push, take, pull), then back
var _ia_t: float = 0.0
## Read by tests and the smoke: the off-hand's current source (&"" = on the gun) and the interaction kind.
var offhand_source: StringName = &""
## UPDATE 27 (T-362): a takedown's right hand, set each rendered frame by TakedownAnim.vm_pose (called from _animate
## while td_item is set): &"knife" the melee model in the hand at td_xf (rig space, the model's own frame); &"fist" /
## &"open" the empty hand at td_xf (the gun put away for the move); &"gun" the gun kept, the viewmodel moved by td_xf
## (rig space, laid over its pose). The left hand is the off-hand's (set_offhand &"takedown").
var td_item: StringName = &""
var td_xf: Transform3D = Transform3D.IDENTITY
var _td_shape: String = ""


## The left hand's transform (rig space) once the off-hand's owner has had its say: `gun_lh` is where the hand is
## without a request (the grip, a reload, a melee rest); `allowed` false keeps it there (the request waits).
func _offhand_pose(delta: float, gun_lh: Transform3D, allowed: bool) -> Transform3D:
	var OH: Dictionary = (GLData.table("gunfeel") as Dictionary).get("offhand", {})
	var top: Dictionary = offhand_top() if (allowed and _lk(&"offhand") > 0.0) else {}
	var t_in: float = maxf(MIN_TIME, _gn(OH, "blend_in"))
	if not top.is_empty():
		_oh_last = _offhand_target_xf(top, OH)
		t_in = maxf(MIN_TIME, float(top.get("blend_in", t_in)))
		_oh_out = maxf(MIN_TIME, float(top.get("blend_out", _gn(OH, "blend_out"))))
		offhand_source = top["source"]
	else:
		offhand_source = &""
	# With a pistol, both rest and watch are off the grip (_oh_b == 1).
	# Ease between those two poses, including a release halfway through.
	var checking := offhand_source == &"watch"
	if checking or _watch_lift > 0.0:
		var duration := _gn(OH, "watch_in" if checking else "watch_out")
		_watch_lift = move_toward(_watch_lift, 1.0 if checking else 0.0, delta / maxf(MIN_TIME, duration))
		if (checking or offhand_source == &"one_handed") and _offhand.has(&"one_handed"):
			var rest := _offhand_target_xf(_offhand[&"one_handed"], OH)
			var raised := _offhand_target_xf({"pose": &"watch", "target": null}, OH)
			_oh_last = rest.interpolate_with(raised, smoothstep(0.0, 1.0, _watch_lift))
	var t_out: float = maxf(MIN_TIME, _oh_out if _oh_out > 0.0 else _gn(OH, "blend_out"))
	_oh_b = move_toward(_oh_b, 1.0 if not top.is_empty() else 0.0, delta / (t_in if not top.is_empty() else t_out))
	# the hand's shape: the request's pose while the hand is more than half way off the gun, the grip's otherwise
	var want_pose: String = String(top["pose"]) if (not top.is_empty() and _oh_b > 0.5) else (_oh_pose if _oh_b > 0.5 else "")
	_set_lh_shape(want_pose, OH)
	if _oh_b <= 0.0:
		return gun_lh
	return gun_lh.interpolate_with(_oh_last, smoothstep(0.0, 1.0, _oh_b))


## The left hand wears the pose's hand shape (gunfeel.json offhand.poses.<pose>.shape "open" / "fist" and radius),
## or the grip's again ("").
func _set_lh_shape(pose: String, OH: Dictionary) -> void:
	if pose == _oh_pose or _hand_l == null:
		return
	_oh_pose = pose
	var mi: MeshInstance3D = _hand_l.get_node_or_null("Mesh") as MeshInstance3D
	if mi == null:
		return
	if pose == "":
		mi.mesh = _hand_mesh(true, _lh_radius, "open" if _lh_axis == "z" else "fist")
		return
	var pd: Dictionary = (OH.get("poses", {}) as Dictionary).get(pose, {})
	mi.mesh = _hand_mesh(true, float(pd.get("radius", _lh_radius)), str(pd.get("shape", "open")))


## A request's hand in rig space: a Transform3D is rig space already; a world point is reached along the ray from
## the eye (reach_point: on screen the hand covers the point, at arm's length at most) in the pose's orientation;
## null = the pose's rest place.
func _offhand_target_xf(req: Dictionary, OH: Dictionary) -> Transform3D:
	var poses: Dictionary = OH.get("poses", {})
	var pd: Dictionary = poses.get(String(req["pose"]), poses.get("reach", {}))
	var b: Basis = pose_basis(pd)
	var t: Variant = req["target"]
	if t is Transform3D:
		return t
	if t is Vector3 and _rig != null:
		return Transform3D(b, reach_point(t as Vector3))
	return Transform3D(b, _gv(pd, "rest_pos"))


## A pose's hand orientation in rig space: `back` (where the back of the hand faces) with `wrist` (where the forearm
## leaves the hand) or `fingers` (the fist's grip axis) when the pose gives them, else the Euler angles `rot_deg`.
static func pose_basis(pd: Dictionary) -> Basis:
	if pd.has("back") and pd.has("wrist"):
		# `wrist`: where the forearm leaves the hand (the hand's +Z runs to the wrist, WeaponModels.hand_wrist)
		var bx: Vector3 = -_v3(pd["back"]).normalized()
		var bz: Vector3 = _v3(pd["wrist"])
		bz = (bz - bx * bz.dot(bx)).normalized()
		return Basis(bx, bz.cross(bx), bz)
	if pd.has("back") and pd.has("fingers"):
		var x: Vector3 = -_v3(pd["back"]).normalized()        # the left hand's back is its -X (WeaponModels.hand_mesh)
		var y: Vector3 = _v3(pd["fingers"])
		y = (y - x * y.dot(x)).normalized()
		return Basis(x, y, x.cross(y))
	return Basis.from_euler(_gv(pd, "rot_deg") * (PI / 180.0))


var _watch: Node3D = null
var _vm_fill: DirectionalLight3D = null


## The viewmodel fill light from gunfeel.json poses (live: a preset or a slider changes it at once).
func _tick_vm_fill() -> void:
	if _vm_fill == null:
		return
	var PO: Dictionary = (GLData.table("gunfeel") as Dictionary).get("poses", {})
	var e: float = _gn(PO, "vm_fill_energy")
	_vm_fill.visible = e > 0.0
	if e <= 0.0:
		return
	_vm_fill.light_energy = e
	var c: Vector3 = _gv(PO, "vm_fill_color")
	_vm_fill.light_color = Color(c.x, c.y, c.z)
	_vm_fill.rotation = _gv(PO, "vm_fill_rot_deg") * (PI / 180.0)


## UPDATE 25: the wristwatch rides the left forearm; its roll about the forearm follows the back of the hand (the
## forearm's own roll comes from the IK, not the hand), so the case sits on the back of the wrist and faces the eye
## when the hand is turned up to look at it. It shows the map's clock where the map has a day cycle, else the match
## clock, and the round in the window at six.
func _tick_watch() -> void:
	if _watch == null or _forearm_l == null:
		return
	var WC: Dictionary = (GLData.table("gunfeel") as Dictionary).get("watch", {})
	_watch.visible = _forearm_l.visible and bool(WC.get("on", true))
	if not _watch.visible:
		return
	var back: Vector3 = _hand_l.transform.basis.orthonormalized() * Vector3.LEFT
	var loc: Vector3 = _forearm_l.transform.basis.orthonormalized().inverse() * back
	var ang: float = atan2(loc.x, loc.z) if Vector2(loc.x, loc.z).length_squared() > EPS_LEN * EPS_LEN else 0.0
	_watch.transform = Transform3D(Basis(Vector3.UP, ang), Vector3(0.0, _gn(WC, "y"), 0.0))
	_watch.call(&"set_round", RoundManager.current_round)
	_watch.call(&"set_time", watch_hours())


## What the watch shows (hours, fractional): the map's DayCycle hour, else the match clock from watch.match_base_hour.
func watch_hours() -> float:
	if is_inside_tree():
		for nd: Node in get_tree().get_nodes_in_group(&"day_cycle"):
			if is_instance_valid(nd) and "hour" in nd:
				return float(nd.get("hour"))
	var WC: Dictionary = (GLData.table("gunfeel") as Dictionary).get("watch", {})
	return _gn(WC, "match_base_hour") + GameState.elapsed_seconds() / SECONDS_PER_HOUR


## Where the left hand goes (rig space) to touch `world_pos` on screen: vm_target's point on the same ray from the eye,
## no deeper than offhand.reach_depth and no further from the left shoulder than offhand.reach_max (the arm's length:
## past it the sleeves would stretch).
func reach_point(world_pos: Vector3) -> Vector3:
	var OH: Dictionary = (GLData.table("gunfeel") as Dictionary).get("offhand", {})
	var p: Vector3 = vm_target(world_pos)
	var depth: float = -p.z
	var max_d: float = _gn(OH, "reach_depth")
	if depth > max_d and depth > EPS_LEN:
		p *= max_d / depth
	var reach: float = _gn(OH, "reach_max")
	if (p - SHOULDER_L).length() > reach:
		# the point on the eye's ray (t x dir) at `reach` from the shoulder, the nearer root
		var d: Vector3 = p.normalized()
		var bq: float = -2.0 * d.dot(SHOULDER_L)
		var cq: float = SHOULDER_L.length_squared() - reach * reach
		var disc: float = bq * bq - 4.0 * cq   # literal-ok: the quadratic formula
		if disc >= 0.0:
			var t1: float = (-bq + sqrt(disc)) * 0.5
			if t1 > 0.0:
				p = d * minf(t1, p.length())
	return p


## UPDATE 25: the left hand's world reaches (gunfeel.json offhand.kinds / actions). The local player only (the
## viewmodel is theirs); bots and puppets have no first-person hand. Reads Player.interact_target / interact_progress
## each frame: a hold that starts on a known kind sends the hand to the thing (reach), it stays while the hold lasts
## (a revive), a completed use plays the kind's act (push the door, take the bottle, pull the lever) and the hand
## returns; a hold let go early returns at once. Nothing here touches the hold, its timing or its prompt.
func _tick_interact_reach(delta: float) -> void:
	if player == null or mirror or player.is_bot or not player.is_local:
		_ia_end()
		return
	var OH: Dictionary = (GLData.table("gunfeel") as Dictionary).get("offhand", {})
	var tgt: Interactable = player.interact_target
	var prog: float = player.interact_progress
	if _ia_phase == 0:
		if tgt != null and is_instance_valid(tgt) and prog > 0.0:
			var kind: String = interact_kind(tgt)
			if kind != "":
				_ia_node = tgt
				_ia_kind = kind
				_ia_phase = 2 if prog >= 1.0 else 1
				_ia_t = 0.0
	elif _ia_phase == 1:
		_ia_t += delta
		if tgt == _ia_node and prog >= 1.0:
			_ia_phase = 2
			_ia_t = 0.0
		elif prog <= 0.0 or tgt != _ia_node:
			_ia_end()   # let go early: the hand goes back to the gun
			return
	else:
		_ia_t += delta
		if _ia_t >= _gn(_ia_action(OH), "act_s"):
			_ia_end()
			return
	if _ia_phase == 0 or _ia_node == null or not is_instance_valid(_ia_node):
		_ia_end()
		return
	var act: Dictionary = _ia_action(OH)
	var pose: StringName = StringName(str(act.get("pose", "reach")))
	var pd: Dictionary = (OH.get("poses", {}) as Dictionary).get(String(pose), {})
	var xf: Transform3D = Transform3D(pose_basis(pd), reach_point(interact_point(_ia_node)))
	if _ia_phase == 2:
		# the act: out along act_offset and back over act_s (a bump), then the request ends and the hand returns
		var k: float = sin(clampf(_ia_t / maxf(MIN_TIME, _gn(act, "act_s")), 0.0, 1.0) * PI)
		xf.origin += _gv(act, "act_offset") * k
	_offhand[&"interact"] = {"source": &"interact", "target": xf, "pose": pose, "priority": int(_gn(OH, "interact_priority")),
		"blend_in": _gn(act, "reach_s"), "blend_out": _gn(act, "return_s"), "kind": _ia_kind}


func _ia_action(OH: Dictionary) -> Dictionary:
	return (OH.get("actions", {}) as Dictionary).get(_ia_kind, {})


func _ia_end() -> void:
	_ia_phase = 0
	_ia_node = null
	_ia_kind = ""
	_offhand.erase(&"interact")


## The off-hand action an interactable calls for (gunfeel.json offhand.kinds: its script's class name, or a base
## class's: BuyDoor covers the gate and breach doors), "" = the hand stays on the gun.
static func interact_kind(node: Node) -> String:
	if node == null:
		return ""
	if node.has_meta(&"offhand_kind"):   # a map's own interactable can name its hand action
		return str(node.get_meta(&"offhand_kind"))
	var kinds: Dictionary = ((GLData.table("gunfeel") as Dictionary).get("offhand", {}) as Dictionary).get("kinds", {})
	var sc: Script = node.get_script() as Script
	while sc != null:
		var n: String = String(sc.get_global_name())
		if n != "" and kinds.has(n):
			return str(kinds[n])
		sc = sc.get_base_script()
	return ""


## The world point the hand reaches for: the interactable's own `hand_point(player)` when it has one, else the centre
## of its use box (interact_offset).
func interact_point(node: Interactable) -> Vector3:
	if node.has_method(&"hand_point"):
		return node.call(&"hand_point", player)
	return node.global_transform * node.interact_offset


var _shoving: bool = false


## UPDATE 25: T-355's shove / kick (the Player's action block &"shove", its 0.35 s busy state): the left hand
## shoves forward (offhand.shove_*, on the shove's own priority) and the gun takes a jolt on its spring
## (poses.shove_jolt; Classic none). Presentation only: the shove's timing and effect are CloseQuarters'.
func _tick_shove_pose(OH: Dictionary) -> void:
	var on: bool = player != null and "action_blocks" in player and (player.get("action_blocks") as Dictionary).has(&"shove")
	if on and not _shoving:
		var PO: Dictionary = (GLData.table("gunfeel") as Dictionary).get("poses", {})
		var m: float = _jl_w() * _gn((GLData.table("gunfeel") as Dictionary).get("jump_land", {}), "impulse_mult")
		_jl_pv += _gv(PO, "shove_jolt_pos") * m
		_jl_rv += _gv(PO, "shove_jolt_rot_rad") * m
	_shoving = on
	if on and hands_mode == &"":
		var pd: Dictionary = (OH.get("poses", {}) as Dictionary).get("push", {})
		_offhand[&"shove"] = {"source": &"shove", "target": Transform3D(pose_basis(pd), _gv(OH, "shove_pos")), "pose": &"push",
			"priority": int(_gn(OH, "shove_priority")), "blend_in": _gn(OH, "shove_in"), "blend_out": _gn(OH, "shove_out")}
	else:
		_offhand.erase(&"shove")


## Is the held gun fired one-handed (a row's feel `one_handed`, Heavy's M1911; a shoulder stock makes it two-handed
## again), or is the left hand busy for someone else (the body shield) while a pistol is out?
func one_handed() -> bool:
	var w: WeaponInstance = current()
	if w == null:
		return false
	if offhand_top_priority_over_interact():
		return w.weapon_class() == &"pistol"
	return bool(_feel.get("one_handed", false)) and str(w.kit.get("grip", "")) != "stock"


func offhand_top_priority_over_interact() -> bool:
	var OH: Dictionary = (GLData.table("gunfeel") as Dictionary).get("offhand", {})
	return _offhand_top_priority() >= int(_gn(OH, "over_melee_priority"))


## UPDATE 25: the requests the holder makes of its own off-hand each frame: a reach into the world, the watch held
## up (check_watch; fire, aim, a reload or a swing put it down), a one-handed pistol's free arm (a row's feel
## `one_handed`: Heavy sets it on the M1911).
func _tick_offhand_requests(delta: float) -> void:
	var OH: Dictionary = (GLData.table("gunfeel") as Dictionary).get("offhand", {})
	_tick_interact_reach(delta)
	_tick_shove_pose(OH)
	if _watch_wanted and hands_mode == &"":
		_offhand[&"watch"] = {"source": &"watch", "target": null, "pose": &"watch", "priority": int(_gn(OH, "watch_priority")),
			"blend_in": _gn(OH, "watch_in"), "blend_out": _gn(OH, "watch_out")}
	else:
		_offhand.erase(&"watch")
	if _model != null and one_handed():
		_offhand[&"one_handed"] = {"source": &"one_handed", "target": null, "pose": &"free", "priority": int(_gn(OH, "one_handed_priority"))}
	else:
		_offhand.erase(&"one_handed")


## Re-resolves what is cached from the weapon's data at _rebuild_gun (the merged feel, the hip pose, the ADS pose,
## the zoom and recoil caches) without rebuilding the model. GLFeel.changed calls it (a preset, a panel slider).
func refresh_feel() -> void:
	_zoom_cache.clear()
	_recoil_id = &""
	var w: WeaponInstance = current()
	if mirror or w == null or _model == null:
		return
	_resolve_feel(w)


func _on_feel_changed(_path: String) -> void:
	refresh_feel()


# ---- UPDATE 25 (T-353): data helpers. gunfeel.json numbers are read through these every use (live under a preset
# or a panel slider); a key a section lacks reads 0 (test_u25_gun_layers checks every key the code reads exists).

static func _gn(sec: Dictionary, key: String) -> float:
	return float(sec.get(key, 0.0))


static func _gv(sec: Dictionary, key: String) -> Vector3:
	return _v3(sec.get(key, Vector3.ZERO))


static func _g2(sec: Dictionary, key: String) -> Vector2:
	var a: Variant = sec.get(key, [])
	if a is Array and (a as Array).size() >= 2:
		return Vector2(float((a as Array)[0]), float((a as Array)[1]))
	return Vector2.ZERO


## A motion layer's switch (gunfeel.json layers; the tuning panel's layer toggles): 1 on, 0 off.
static func _lk(layer: StringName) -> float:
	return GLFeel.layer_k(String(layer))


## Seconds to aim this weapon: the row's ads_time (gunfeel.json ads.default_time without one) x the perk's
## ads_time_mult, never under ads.min_time.
func _ads_time(w: WeaponInstance) -> float:
	var AD: Dictionary = (GLData.table("gunfeel") as Dictionary).get("ads", {})
	if w == null:
		return _gn(AD, "default_time")
	var mult: float = float(PerkManager.stat(player.player_id, "ads_time_mult", 1.0)) if player != null else 1.0
	return maxf(_gn(AD, "min_time"), w.f("ads_time", _gn(AD, "default_time")) * mult)


## The ADS ramp (linear in time: the same at any frame rate; the pose eases it with smoothstep). The player's tick
## and the player bot's view (bot_view_tick) share it.
func _tick_ads(delta: float, want_ads: bool, w: WeaponInstance) -> void:
	ads_t = move_toward(ads_t, 1.0 if want_ads else 0.0, delta / _ads_time(w))


## UPDATE 25 (T-357's tuning panel): the gun's live state, one short value per key (the panel prints `key value`).
func feel_readout() -> Dictionary:
	var top: Dictionary = offhand_top()
	return {
		"ads_t": snappedf(ads_t, 0.01),   # literal-ok: display rounding
		"sway_mm": snappedf(_sway_show.length() * _gn((GLData.table("gunfeel") as Dictionary).get("sway", {}), "pos_x") * 1000.0, 0.1),   # literal-ok: display rounding
		"tilt_deg": snappedf(rad_to_deg(_strafe_show), 0.1),   # literal-ok: display rounding
		"bob": snappedf(_bob_amt, 0.01),   # literal-ok: display rounding
		"sprint": snappedf(_sprint_b, 0.01),   # literal-ok: display rounding
		"kick_mm": snappedf((_vk_p_show - _jl_p).length() * 1000.0, 0.1),   # literal-ok: display rounding
		"jump_land_mm": snappedf(_jl_p.length() * 1000.0, 0.1),   # literal-ok: display rounding
		"kick_w": snappedf(kick_w(), 0.1),   # literal-ok: display rounding
		"inertia_mm": snappedf(_inertia.length() * 1000.0, 0.1),   # literal-ok: display rounding
		"wall": snappedf(_wall_b, 0.01),   # literal-ok: display rounding
		"offhand": "grip" if top.is_empty() else String(top["source"]),
		"one_handed": one_handed(),
	}


## 2026-12-11 cleanup: a copy of a gun part (the dropped mag, the fresh mag in the hand, a grenade's pin and spoon)
## without Node.duplicate(). duplicate() reads each mesh's property list, which asks the render server for its instance
## shader parameters; with the render thread separate (the launcher's default) the main thread then waits for the
## render thread, twice a reload (the owner's logs: ~790 "RenderingServer synchronizations" warnings a session, every
## one from _spawn_debris / _set_prop). A part made only of Node3D / Marker3D / MeshInstance3D, with no script, no
## group and no shader that declares an `instance uniform` (the wonder weapons' capsules), is copied by hand: the same
## meshes, materials, flags, transforms and metas. Anything else still goes through duplicate().
static var _inst_uniform_shaders: Dictionary = {}   # Shader instance id -> it declares an `instance uniform`


static func _copy_part(src: Node3D) -> Node3D:
	if not _plain_part(src):
		return src.duplicate() as Node3D
	return _copy_plain(src) as Node3D


static func _plain_part(n: Node) -> bool:
	var cls: String = n.get_class()
	if cls != "Node3D" and cls != "Marker3D" and cls != "MeshInstance3D":
		return false
	if n.get_script() != null:
		return false
	for g: StringName in n.get_groups():
		if not String(g).begins_with("_"):
			return false
	if n is MeshInstance3D:
		var mi: MeshInstance3D = n as MeshInstance3D
		if _has_instance_uniforms(mi.material_override) or _has_instance_uniforms(mi.material_overlay):
			return false
		if mi.mesh != null:
			for i: int in mi.mesh.get_surface_count():
				if _has_instance_uniforms(mi.get_surface_override_material(i)) or _has_instance_uniforms(mi.mesh.surface_get_material(i)):
					return false
	for c: Node in n.get_children():
		if not _plain_part(c):
			return false
	return true


static func _has_instance_uniforms(m: Material) -> bool:
	while m != null:
		if m is ShaderMaterial and (m as ShaderMaterial).shader != null:
			var sh: Shader = (m as ShaderMaterial).shader
			var id: int = sh.get_instance_id()
			if not _inst_uniform_shaders.has(id):
				_inst_uniform_shaders[id] = sh.code.contains("instance uniform")
			if bool(_inst_uniform_shaders[id]):
				return true
		m = m.next_pass
	return false


static func _copy_plain(src: Node) -> Node3D:
	var out: Node3D
	if src is MeshInstance3D:
		var s: MeshInstance3D = src as MeshInstance3D
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = s.mesh
		mi.skin = s.skin
		mi.skeleton = s.skeleton
		for i: int in s.get_surface_override_material_count():
			mi.set_surface_override_material(i, s.get_surface_override_material(i))
		mi.material_override = s.material_override
		mi.material_overlay = s.material_overlay
		mi.cast_shadow = s.cast_shadow
		mi.gi_mode = s.gi_mode
		mi.transparency = s.transparency
		mi.lod_bias = s.lod_bias
		mi.extra_cull_margin = s.extra_cull_margin
		mi.custom_aabb = s.custom_aabb
		mi.ignore_occlusion_culling = s.ignore_occlusion_culling
		mi.visibility_range_begin = s.visibility_range_begin
		mi.visibility_range_begin_margin = s.visibility_range_begin_margin
		mi.visibility_range_end = s.visibility_range_end
		mi.visibility_range_end_margin = s.visibility_range_end_margin
		mi.visibility_range_fade_mode = s.visibility_range_fade_mode
		mi.sorting_offset = s.sorting_offset
		mi.sorting_use_aabb_center = s.sorting_use_aabb_center
		mi.layers = s.layers
		out = mi
	elif src is Marker3D:
		var mk: Marker3D = Marker3D.new()
		mk.gizmo_extents = (src as Marker3D).gizmo_extents
		out = mk
	else:
		out = Node3D.new()
	var s3: Node3D = src as Node3D
	out.name = s3.name
	out.rotation_edit_mode = s3.rotation_edit_mode
	out.rotation_order = s3.rotation_order
	out.top_level = s3.top_level
	out.transform = s3.transform
	out.visible = s3.visible
	out.visibility_parent = s3.visibility_parent
	for k: StringName in src.get_meta_list():
		out.set_meta(k, src.get_meta(k))
	for c: Node in src.get_children():
		out.add_child(_copy_plain(c))
	return out


# ---------------------------------------------------------------- the knife held in the hand (the owner, 2026-12-19)

static func knife_hold_cfg() -> Dictionary:
	return GLData.table("movement").get("knife_hold", {}) as Dictionary


## True when this holder's body may keep the knife out: the local human with knife_hold on (a bot or a puppet never).
func knife_hold_allowed() -> bool:
	if player == null or not is_instance_valid(player) or not player.is_local or player.is_bot or player.bot_driven:
		return player != null and is_instance_valid(player) and bool(player.get(&"pk_test"))   # (the tests' body)
	return bool(knife_hold_cfg().get("enabled", true))


## True when the knife in hand can bite a wall (movement.json knife_hold.grip_weapons: the Bowie).
func knife_grips() -> bool:
	return (knife_hold_cfg().get("grip_weapons", []) as Array).has(String(melee_id))


## Once a tick, before the swing: the knife key held draw_s past its press keeps the knife out once the swing it
## began is over; letting go (or anything that takes the hands: a grenade cooking, a takedown, a ladder, a station, a
## body in the arm, an action block) puts it away, and the gun shoots again sheath_s later.
func _tick_knife_hold(delta: float, intent: Dictionary, action_block: bool) -> void:
	_sheath_t = maxf(0.0, _sheath_t - delta)
	var H: Dictionary = knife_hold_cfg()
	var held: bool = bool(intent.get("melee_held", false)) and knife_hold_allowed() and not holstered and hands_mode == &"" \
			and not action_block and not _cooking and td_item == &""
	if not held:
		_knife_hold_t = 0.0
		if knife_out:
			put_knife_away()
		return
	_knife_hold_t += delta
	if not knife_out and _melee_t <= 0.0 and _knife_hold_t >= float(H.get("draw_s", 0.22)):
		knife_out = true
		_cancel_reload()
		_move_fire_buffer = 0.0
		_burst_left = 0
		AudioDirector.play_2d("cloth_aim_in", -8.0, 0.1)


## The knife goes back (the key let go, or something took the hands).
func put_knife_away() -> void:
	if not knife_out:
		return
	knife_out = false
	_knife_rest_live = false
	_sheath_t = float(knife_hold_cfg().get("sheath_s", 0.18))
	_swap_t = maxf(_swap_t, _sheath_t)   # the gun comes up as on a swap's last beat
	if player != null and is_instance_valid(player) and player.has_method(&"knife_put_away"):
		player.call(&"knife_put_away")
	AudioDirector.play_2d("cloth_aim_out", -8.0, 0.1)


static func _pose_xf(row: Array) -> Transform3D:
	if row.size() < 6:
		return Transform3D(Basis.IDENTITY, Vector3(0.25, -0.27, -0.36))
	return Transform3D(Basis.from_euler(Vector3(deg_to_rad(float(row[3])), deg_to_rad(float(row[4])), deg_to_rad(float(row[5])))),
		Vector3(float(row[0]), float(row[1]), float(row[2])))


## Which rest pose the held knife wants now: "grip" / "haul" on a wall (the Bowie), "air", "run" or "ready".
func knife_rest_key() -> String:
	if player != null and is_instance_valid(player):
		if bool(player.get(&"wall_grip")):
			return "grip"
		if float(player.get(&"haul_t")) > 0.0:
			return "haul"
		if not player.is_on_floor():
			return "air"
	return "run" if _sprinting else "ready"


## The held knife's place in the rig this frame: eased toward its rest pose at pose_rate, pumped with the stride on a
## run (run_pump_m along the view, run_swing_deg about it: a runner's arm, the blade back along the forearm), a small
## breath standing, a tremble while the arm holds the body's weight on the wall.
func _knife_rest_pose(delta: float) -> Transform3D:
	var H: Dictionary = knife_hold_cfg()
	var key: String = knife_rest_key()
	var poses: Dictionary = H.get("pose", {})
	var want: Transform3D = _pose_xf(poses.get(key, poses.get("ready", [])) as Array)
	var t: float = float(Time.get_ticks_msec()) / 1000.0
	if key == "run" and player != null and is_instance_valid(player) and player.has_method(&"step_phase"):
		var ph: float = float(player.call(&"step_phase")) * TAU
		var pump: float = float(H.get("run_pump_m", 0.07))
		want.origin += Vector3(0.0, absf(sin(ph)) * pump * 0.5, sin(ph) * pump)
		want.basis = want.basis * Basis(Vector3.RIGHT, deg_to_rad(float(H.get("run_swing_deg", 16.0))) * sin(ph))
	elif key == "grip":
		var tr: float = float(H.get("grip_tremble_m", 0.004))
		want.origin += Vector3(sin(t * 41.0), sin(t * 53.0 + 1.3), 0.0) * tr
	elif key == "ready":
		want.origin.y += sin(t * 1.7) * 0.004
	if not _knife_rest_live:
		_knife_rest_live = true
		_knife_rest = want if _melee_end_msec < 0 else _knife.transform   # from where the swing left the blade
	var k: float = 1.0 - exp(-float(H.get("pose_rate", 14.0)) * delta)
	_knife_rest = Transform3D(_knife_rest.basis.orthonormalized().slerp(want.basis.orthonormalized(), k), _knife_rest.origin.lerp(want.origin, k))
	return _knife_rest
