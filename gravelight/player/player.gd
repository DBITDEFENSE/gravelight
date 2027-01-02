class_name Player
extends CharacterBody3D
## First-person survivor: movement (walk/sprint/crouch/slide/jump/lean), health and regen, the
## interaction ray with hold-to-use, and the camera. Weapons live in the WeaponHolder under the camera.
## Built entirely in code so the map just instances `Player.new()`.
##
## Co-op (M7): every peer has one *local* Player (camera, HUD, input, client-side prediction of its own
## movement) and a *remote* Player per teammate (`is_local = false`): a third-person RemoteBody moved by
## interpolated network state, a mirrored inventory (WeaponHolder.mirror) for host-side rules, and calls that
## must reach the owner (take_hit, apply_status, apply_knockback) forwarded to them. In co-op a downed player
## crawls with a pistol (last stand) until revived or bled out; bled out = spectate until the next round.
##
## AI teammates (T-031): a bot is a remote-style Player (`is_local = false, is_bot = true`) that lives on this
## machine: it collides with the world, takes damage and goes down here instead of forwarding to an owner, and a
## BotBrain child moves it, aims it and fires its weapons. Its RemoteBody is the same third-person body a co-op
## teammate has.

signal prompt_denied

const TickSpring: GDScript = preload("res://gravelight/player/tick_spring.gd")   # springs stepped at 60 Hz at any frame rate
const LAYER_PLAYER: int = 1 << 1
const MASK_MOVE: int = 1 | (1 << 2) | (1 << 5) | (1 << 8) | (1 << 10)   # world, zombie bodies, barricades, doors, the map's edge (T-084: shots pass it, bodies don't)
const MASK_INTERACT: int = 1 | (1 << 4) | (1 << 8)          # world, interactables, doors
const GRAVITY: float = 14.0        # the 1 g fallback; the live value is GameState.g_player() (world.json x gravity_scale, T-112)
const STAND_HEIGHT: float = 1.8
const CROUCH_HEIGHT: float = 1.1
const EYE_STAND: float = 1.62
const EYE_CROUCH: float = 1.0
const INTERACT_RANGE: float = 2.3
const STRIDE: float = 2.1                  # metres per footstep (sprint stretches it a little)
const STEP_NOSE_MARGIN: float = 0.05   # T-291: a stair nose under the capsule is taken once its normal's y is this far over the floor limit
const STEP_NOSE_MAX: float = 0.1       # T-291: and only if that is at most this much farther on
const DIVE_ROOM_LIFT: float = 0.1      # T-351: the dive's room check starts this far over the feet (clear of the floor)
const DIVE_LAND_SAMPLES: int = 4       # T-351: floor probes along a dive's path for the bots' guard (dive_landing)
## T-291: the step assist's stair rules (a nose met at the floor limit, a step up after a nose lifted the body off the
## floor). Off (env CZ_T291_OFF=1) = the T-236 step assist as it was, for A/B runs.
static var t291_steps: bool = OS.get_environment("CZ_T291_OFF") == ""
const HEARTBEAT_BELOW: float = 0.35        # health fraction that starts the heartbeat loop
## The camera shake's pseudo-noise (T-352 named them; the shape, not a tunable: amplitude and speed are gunfeel.json
## camera.shake_*): x = sin(t f0) + sin(t f1) w2; y = sin(t f2 + phase f3) + sin(t f4) w2.
const SHAKE_NOISE: PackedFloat32Array = [1.13, 2.71, 1.37, 1.9, 3.07]
const SHAKE_NOISE_2ND: float = 0.5
## Footstep surfaces: SurfaceTable (data/gravelight/gunfeel.json move_sound.surfaces) is the one table; see _floor_surface().

var player_id: int = 1
var character_id: StringName = &"dutch"
## false = a teammate's puppet on this peer (set by the map before add_child).
var is_local: bool = true
## T-133 "Smooth motion (high refresh)": the local human's camera (pitch, bob, recoil, roll, FOV) and viewmodel update
## every rendered frame instead of every 60 Hz physics tick, and the eye follows the body's position interpolated
## between ticks, so a 144 / 240 Hz screen doesn't show the view in 60 Hz steps. Bots and tools keep the tick path.
var smooth_view: bool = false
var _view_live: bool = false
var _tick_prev: Vector3 = Vector3.INF
var _tick_cur: Vector3 = Vector3.INF
## An AI teammate (with is_local = false): simulated here, driven by its BotBrain (set before add_child).
var is_bot: bool = false
## Online (T-138): this body's owner dropped and may rejoin; the body is out of the match meanwhile (set_away).
var away: bool = false
var remote_body: RemoteBody = null
var last_stand: bool = false      # co-op: downed and crawling with a pistol
var spectating: bool = false      # co-op: bled out, watching a teammate until the next round
var net_flags: int = 0            # remote: the last replicated state flags (see NetMatch.PF_*)
var interp: InterpBuffer = null   # remote: interpolation samples
var _net_at := Vector3.INF          # remote: the place the last tick took from them
var bot_damage_mult: float = 1.0  # bot: skill preset damage_taken_mult (bots.json)
var bleedout_seconds: float = 0.0  # > 0: this player's own co-op bleed-out clock (a companion; 0 = player.json)
## A companion (Jakub, U02 section 6.2): a bot-style Player that is no match player (no id in GameState.player_ids,
## no slot, no scaling, no perks). It always goes into last stand when downed (even in solo) and never keeps a
## solo match alive on its own (MapRoot._on_player_downed).
var is_companion: bool = false
## T-127: max health relative to player.json max_health (Jakub: his own 100, x0.7 wounded), so a tonic's
## max_health (Ironhide) scales with it and losing it never resets him to a player's base.
var hp_scale: float = 1.0
## Player bot mode (T-071, gravelight/bots/player_bot.gd): the local human's survivor driven by a BotBrain while
## they watch. Movement, aim and firing come from the brain (drive_bot, bot_view_tick); the local input is not read.
var bot_driven: bool = false

var camera: Camera3D
var head: Node3D
var weapons: WeaponHolder

var max_hp: float = 100.0
var hp: float = 100.0
var downed: bool = false
var crouching: bool = false
var sliding: bool = false
var sprinting: bool = false
var noclip: bool = false
var noclip_speed: float = 12.0          # T-221 (flyspeed): m/s, eased; flies in real time under `timescale` unless noclip_realtime is off
var noclip_realtime: bool = true
var _fly_v: Vector3 = Vector3.ZERO

var interact_target: Interactable = null
var interact_progress: float = 0.0   # 0..1 for the HUD
var prompt_text: String = ""

var _cfg: Dictionary = {}
var _pitch: float = 0.0
var _rk: Vector2 = Vector2.ZERO          # recoil camera offset (pitch, yaw) radians, spring back to 0
var _rk_v: Vector2 = Vector2.ZERO
var _rk_acc: float = 0.0                 # the recoil and landing springs step at 60 Hz whatever the frame rate
var _rk_show: Vector2 = Vector2.ZERO     # (TickSpring): the time past the last step, and what this frame draws
var _rk_w: float = 12.0                  # recoil spring angular frequency (per weapon, from data)
var _fov_punch: float = 0.0
var _shake_t: float = 0.0
var _step_count: int = 0
var _look_delta: Vector2 = Vector2.ZERO
var _look_frame: Vector2 = Vector2.ZERO  # the same look input, for the viewmodel's sway at the render rate (take_frame_look)
var _pad_assist: bool = false            # the crosshair was on an enemy at the last tick (the pad's aim-assist slowdown)
var _since_hit: float = 99.0
var _enemy_grace_t: float = 0.0   # Enemy attacks only. Hazards, falls and self-damage still apply.
var _stamina: float = 4.0
var _stamina_wait: float = 0.0
var _slide_t: float = 0.0
var _slide_dir: Vector3 = Vector3.ZERO
var _slide_speed: float = 0.0            # current slide speed (decays with friction, slopes add or take)
var _slide_cd: float = 0.0               # seconds until the next slide may start
var _slide_k: float = 0.0                # 0..1 camera blend for the slide dip / tilt
# UPDATE 07 (T-105): outside pushes (turbulence, a breach's suction, the Bordwart's pull, the Lodestone) and
# Skyhook Sekt's air hop / stomp.
var _push_v: Vector3 = Vector3.ZERO
var _push_t: float = 0.0
## Seconds of legit air time left from a launch plate's arc (T-185: BoundsGuard leaves the flight alone).
var air_grace_t: float = 0.0
var _hops_left: int = 0
var _did_hop: bool = false
var _stomp_cd: float = 0.0
var slides: int = 0                      # slides started this match (tools / HUD)
var slide_jumps: int = 0
var _lunge_t: float = 0.0
var _sprinter_anchor: Vector3 = Vector3.INF
var _sprinter_hold: float = 0.0
var _sprinter_lock: float = 0.0
var _sprinter_flight: float = 0.0
var _sprinter_ground: float = 0.0
var ambush_held: bool = false           # T-419: the clutch is an ambusher's (long; struggle out with Use)
var struggle_presses: int = 0           # T-419: Use presses during this clutch (the HUD bar; the host counts its own)
var shaken_t: float = 0.0               # T-421: after a grab the hands shake for a few seconds
var _lunge_vel: Vector3 = Vector3.ZERO
var _status: Dictionary = {}      # effect -> seconds left (scream, shard_slow, whip_slow, knockdown)
## The AIR gauge (UPDATE 07 Map 4 Act IV, T-112): seconds of air left in a vacuum zone (GameState.vacuum_cfg), refilled
## in pressure or at an AirPost; at zero the suit's wearer takes damage_per_second. in_vacuum: breathing from it now.
var air: float = 25.0
var air_max: float = 25.0
var in_vacuum: bool = false
var _air_tick: float = 0.0
var _vac_fx: bool = false
var _vac_lp: Dictionary = {}      # bus name -> effect index (the suit's muffled mix)
var _vac_said: bool = false
var _vac_bot_t: float = 0.0
var _status_fx: CanvasLayer = null
var _hold_t: float = 0.0
var _hold_locked: bool = false
var _hold_lost_t: float = 0.0     # T-293: seconds the held target has been out of the use cone (a short grace keeps the hold)
var _lean: float = 0.0
var _eye: float = EYE_STAND
var _shake: float = 0.0
var _fov_base: float = 0.0
var _capsule: CapsuleShape3D
var _collider: CollisionShape3D
var _was_on_floor: bool = true
var _step_dist: float = 0.0
var _step_length: float = STRIDE
var _surface_cache: Dictionary = {}   # collider instance id -> "snow"/"wood"/"stone"/"metal", or "ground" (roof probe)
var _heartbeat: AudioStreamPlayer
var _hold_node: Interactable = null   # the interactable a hold is in progress on (Interactable.hold_changed)

# Update 02 §1 feel (numbers: data/gravelight/movement.json, see _mv)
var prone: bool = false
var mantling: bool = false
## T-230: a ladder or a zip line carries the body (begin_carry): it sets the position every physics frame and these
## camera extras; movement, interaction, fire and ADS are off meanwhile. The hands are the WeaponHolder's (set_hands).
var carry: Node = null
var carry_head: Vector3 = Vector3.ZERO    # head position offset (the climb's bob, the ride's sway), body space
var carry_pitch: float = 0.0              # radians added to the view pitch (looking up the ladder)
var carry_roll: float = 0.0               # radians of camera roll (the reach, the swing)
var carry_fov: float = 0.0                # degrees added to the FOV (the rush of the line)
var carry_exposure: float = 1.0           # T-592: the picture's exposure while a ride carries the view (RideLight); 1: the map's own
var carry_fire: bool = false             # T-240: the carrier lets the rider shoot (a horse at a walk or a trot); off with every begin_carry / end_carry
var carry_spread: float = 0.0             # T-262: degrees the carrier adds to the weapon cone (a horse by its gait); 0 with every begin_carry / end_carry
## T-278: a carrier with a view of its own (the driven Sherman's orbit camera). The look input (mouse, stick, with the
## player's sensitivity and invert-Y) still turns this body's yaw and pitch; the carrier reads them (look_angles).
## All three are back to their defaults with every begin_carry / end_carry.
var carry_look_mult: float = 1.0          # scales the look input (a zoomed sight turns slower)
var carry_pitch_lim: Vector2 = Vector2(deg_to_rad(-88.0), deg_to_rad(88.0))   # the view pitch's range (radians, min / max)
var carry_sight: bool = false             # the carrier draws its own sight: the HUD's crosshair is off
var carry_no_weapons: bool = false        # T-295: the carrier has no use for the player's guns (the Ho 229): the weapon tick is skipped; off with every begin_carry / end_carry
var mantles: int = 0                     # mantles / vaults started this match (tools)
var _mv: Dictionary = {}
var _sprint_toggled: bool = false        # Toggle sprint mode: on until cancelled / you stop moving forward
var _sprint_block: float = 0.0           # fire / ADS cancelled the sprint: Hold mode resumes when this runs out
var _fire_override: bool = false         # sprint pressed while fire / ADS was held: those no longer cancel it until released
var _sprint_k: float = 0.0               # eased 0..1 sprint blend (FOV kick, head bob)
var _crouch_hold_t: float = -1.0         # seconds crouch has been held toward prone (< 0: not counting)
var _crouch_release_stands: bool = false # prone setting: a crouched tap stands up on release (a hold goes prone)
var _air_cap: float = 0.0                # horizontal speed allowed while airborne (no bunny-hop gain)
var _floor_y: float = 0.0                # feet height on the last floor (mantle reach in the air)
var _ww: WalkWeight = WalkWeight.new()   # T-647: the weight in the walk
var _roll: float = 0.0                   # strafe roll (radians)
var _bob_k: float = 0.0
var _land_dip: float = 0.0               # head dip on landing (spring)
var _land_dip_v: float = 0.0
var _land_acc: float = 0.0
var _land_show: float = 0.0
var _punch_roll: float = 0.0             # damage punch roll (decays)
var _rk_drawn: Vector2 = Vector2.ZERO    # T-352: the recoil spring's part of the view this frame (after the cam_recoil layer)
var _mantle_pitch_drawn: float = 0.0     # T-352: the mantle's pitch dip drawn this frame (bot_view_tick takes both back out)
var ext_roll_deg: float = 0.0            # UPDATE 07: the Kranich banks (FlightController sets it; eased in the camera tick)
var _ext_roll: float = 0.0
var _slide_dur: float = 1.0
var _slide_v0: float = 1.0
var _mantle_t: float = 0.0
var _mantle_pts: PackedVector3Array = []  # rise, across, (drop) waypoints of the current mantle
var _mantle_exit: Vector3 = Vector3.ZERO
var _mantle_vault: bool = false
var _mantle_from: Vector3 = Vector3.ZERO
var _mantle_buffer: float = 0.0
var _mantle_air: bool = false            # airborne from a jump: moving forward into a ledge still catches it
var _rc_pool: Vector2 = Vector2.ZERO     # recoil pattern still to recover (pitch, yaw) radians
var _rc_recover: float = 8.0
var _rc_delay: float = 0.1
var _rc_since: float = 99.0
## T-236 (movement.json "jump" / "step"): jump forgiveness, the step assist's eased eye, and the tick values the
## camera reads, kept for the last two ticks so the render-rate camera (smooth motion) can blend them.
var _coyote_t: float = 0.0               # seconds a jump still counts as from the floor after the feet left it
var _jump_buf: float = 0.0               # seconds a jump press is remembered (pressed just before landing)
var _view_off: Vector3 = Vector3.ZERO    # world offset of the eye from the body after a step up / down; eases to 0
var _step_hold: float = 0.0              # seconds the body waits after a step (the distance the step skipped ahead)
var _eye_prev: float = EYE_STAND
var _phase_prev: float = 0.0
var _slide_k_prev: float = 0.0
## T-292 parkour (movement.json "parkour"; humans only, never bots): wall runs, wall jumps, the higher climb, speed
## vaults, the landing slide, and the trick-shot bonus. See the "parkour" section below.
var wallrunning: bool = false
var pk_test: bool = false                # tests: parkour on for a bot-driven test body (never set in play)
var wall_runs: int = 0                   # started this match (tools / tests)
## The owner (2026-12-19): the Bowie bites a wall (movement.json knife_hold): hanging from the blade, the haul.
var wall_grip: bool = false              # hanging from the knife in a wall
var haul_t: float = 0.0                  # seconds left of a haul's pull (the viewmodel's pose)
var wall_grips: int = 0                  # bitten this match (tools / tests)
var wall_hauls: int = 0
var _grip_t: float = 0.0                 # seconds on the blade
var _grips_left: int = 0                 # grips left this airtime (reset on the floor)
var _grip_cd: float = 0.0
var _grip_n: Vector3 = Vector3.ZERO      # the gripped wall's normal
var _knife_hints: Dictionary = {}        # the how-to lines already shown this match
var wall_jumps: int = 0                  # done this match (tools / tests)
var trick_kills: int = 0                 # kills that paid a trick bonus this match
var _wr_t: float = 0.0                   # seconds into the current wall run
var _wr_n: Vector3 = Vector3.ZERO        # the wall's normal (horizontal) while running
var _wr_roll: float = 0.0                # eased camera roll away from the wall (radians)
var _wall_last_n: Vector3 = Vector3.ZERO # the last wall run / jumped from (no climbing one wall by repeating)
var _wall_last_p: Vector3 = Vector3.INF
var _walljumps_left: int = 0
var _pk_chain: bool = false              # airborne from a wall run / wall jump / slide-jump / zip line drop
var _pk_chain_t: float = 0.0             # seconds since the chain move (a kill this soon after still counts)
var _pk_legal_pos: Vector3 = Vector3.INF # last floor spot in an open zone (a chain landing in a shut one comes back here)
var _pk_legal_zone: StringName = &""
var _slide_queued: float = 0.0           # crouch pressed in the air at speed: slide on landing within this many s
var _mantle_dur: float = 0.4             # this mantle's length (higher climbs take longer)
var _mantle_rise_end: float = 0.4        # T-294: the share of the move spent pulling up (longer on a perk's tall climb)
var _run_speed: float = 0.0              # last tick's horizontal speed before the move (a wall hit zeroes the real one)
var _trick_pending: int = 0              # trick kills not yet paid (a multi-kill pays once)
var _trick_amount: int = 0
var _trick_label: String = ""
var _trick_flush_t: float = 0.0
## T-351 the dolphin dive (movement.json "dive"): the flight (`diving`, in the contract block), the belly landing
## into prone and the get-up; player fall damage (movement.json "fall_damage", dives only by default).
var dives: int = 0                       # dives started this match (tools / tests)
var _dive_t: float = 0.0                 # seconds into the flight
var _dive_est: float = 0.5               # the flight's length on flat ground (dive_k's time scale)
var _dive_dir: Vector3 = Vector3.ZERO
var _dive_speed: float = 0.0
var _dive_y0: float = 0.0                # feet height at take-off (the drop that hurts is measured from it)
var _dive_cd: float = 0.0                # seconds until the next dive may start
var _dive_hold_t: float = -1.0           # crouch held into a slide (s; < 0: not counting): at dive.pad_hold_s it dives
var _dive_runup: float = 0.0             # the run's speed when the slide started (a slide turned dive takes off at it)
var _getup_t: float = 0.0                # seconds of the get-up left after a belly landing
var _getup_dur: float = 0.0
var _belly_speed: float = 0.0            # the belly slide's speed through the get-up
var _belly_dir: Vector3 = Vector3.ZERO
var _fall_top_y: float = 0.0             # the highest feet height of this airtime (fall_damage.all_falls)
var last_fall_damage: float = 0.0        # the last landing's fall damage before perks (tests / tools)
var last_dive_drop: float = 0.0          # how far the last dive landed below its take-off (m)
var _took_off: bool = false              # T-351: a slide-jump or a dive left the floor this tick (_tick_corr's take-off rule)
## Update 03 section 3 (T-056): the movement code reads this, not Input. The local human fills it from Input
## each frame (_read_move_intent); a bot's BotLocomotion passes its own to drive_bot().
var _mi: MoveIntent = MoveIntent.new()


func _ready() -> void:
	if not is_local:
		_ready_remote()
		return
	_cfg = GLData.table("player")
	_mv = GLData.table("movement")
	add_to_group(&"players")
	collision_layer = LAYER_PLAYER
	collision_mask = MASK_MOVE
	floor_max_angle = deg_to_rad(46.0)
	floor_snap_length = 0.35
	max_hp = float(_cfg["max_health"])
	hp = max_hp
	_stamina = float(_cfg["sprint_duration"]) * Muster.mult(player_id, "sprint_duration_mult")   # Long March (T-079)
	character_id = GameState.character_of(player_id)
	_collider = CollisionShape3D.new()
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.35
	_capsule.height = STAND_HEIGHT
	_collider.shape = _capsule
	_collider.position.y = STAND_HEIGHT * 0.5
	add_child(_collider)
	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_STAND
	add_child(head)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.near = 0.01        # the viewmodel is compressed toward the eye (D-062)
	camera.far = 400.0
	camera.current = true
	head.add_child(camera)
	weapons = WeaponHolder.new()
	weapons.name = "Weapons"
	camera.add_child(weapons)
	weapons.setup(self)
	if DisplayServer.get_name() != "headless" and get_parent() is MapRoot:
		var body: Node3D = load("res://gravelight/player/first_person_body.gd").new()
		body.name = "FirstPersonBody"
		add_child(body)
	set_smooth_view(bool(GLSettings.values.get("smooth_motion", true)) and DisplayServer.get_name() != "headless")
	_heartbeat = AudioDirector.make_loop_2d("heartbeat", self)
	GLBus.explosion.connect(_on_explosion)
	GLBus.perks_changed.connect(_on_perks_changed)
	GLBus.player_status.connect(_on_player_status)
	GLBus.enemy_killed.connect(_on_enemy_killed_pk)   # T-292 trick shots
	GLBus.perk_bought.connect(_on_perk_bought_rj)     # T-294 Rocket Man's how-to
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED


## A teammate's puppet: collision (zombies push against it), a head + camera that carry the aim, a mirrored
## inventory, and the third-person body. It never reads input.
func _ready_remote() -> void:
	_cfg = GLData.table("player")
	_mv = GLData.table("movement")
	add_to_group(&"players")
	collision_layer = LAYER_PLAYER
	collision_mask = 0
	if is_bot:
		add_to_group(&"bots")
		collision_mask = MASK_MOVE   # a bot walks the world itself
		floor_max_angle = deg_to_rad(46.0)
		floor_snap_length = 0.35
	max_hp = float(_cfg["max_health"])
	hp = max_hp
	character_id = GameState.character_of(player_id)
	_collider = CollisionShape3D.new()
	_capsule = CapsuleShape3D.new()
	_capsule.radius = 0.35
	_capsule.height = STAND_HEIGHT
	_collider.shape = _capsule
	_collider.position.y = STAND_HEIGHT * 0.5
	add_child(_collider)
	head = Node3D.new()
	head.name = "Head"
	head.position.y = EYE_STAND
	add_child(head)
	camera = Camera3D.new()
	camera.name = "Camera"
	camera.current = false
	head.add_child(camera)
	weapons = WeaponHolder.new()
	weapons.name = "Weapons"
	weapons.mirror = true
	camera.add_child(weapons)
	weapons.setup(self)
	remote_body = RemoteBody.new()
	remote_body.name = "Body"
	add_child(remote_body)
	remote_body.setup(character_id, player_id)
	if not is_bot:
		interp = InterpBuffer.new()
	GLBus.perks_changed.connect(_on_perks_changed)
	if is_bot:
		GLBus.player_status.connect(_on_player_status)


# ---------------------------------------------------------------- input

func _unhandled_input(event: InputEvent) -> void:
	if not is_local or bot_driven or (downed and not last_stand) or spectating or GameState.phase != GameState.Phase.PLAYING or GameState.input_blocked:
		return
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		mouse_look((event as InputEventMouseMotion).relative)
	elif event is InputEventMouseButton and event.is_pressed():
		var mb: InputEventMouseButton = event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_WHEEL_UP or mb.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			if carry != null and is_instance_valid(carry) and carry.has_method(&"carry_wheel"):
				carry.call(&"carry_wheel", 1 if mb.button_index == MOUSE_BUTTON_WHEEL_UP else -1)   # T-278: the tank's zoom
			else:
				_wheel_swap = true
		elif Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

var _wheel_swap: bool = false


## One mouse movement of `rel` counts (x right, y down): the look sensitivity (gunfeel.json camera), the ADS scale,
## _apply_look, and the look accumulators the viewmodel's sway reads. _unhandled_input calls it; tools that drive the
## view without a captured mouse (clip_feel) call it too, so they always take the player's own path (T-352).
func mouse_look(rel: Vector2) -> void:
	var CC: Dictionary = _gf("camera")
	var sens: float = float(CC.get("mouse_rad_per_count", 0.0022)) * GLSettings.get_f("sensitivity")
	if weapons.ads_t > float(CC.get("ads_sens_from", 0.5)):
		sens *= GLSettings.get_f("ads_sensitivity")
	_apply_look(rel * sens)
	_look_delta += rel
	if smooth_view:
		_look_frame += rel


## T-133: the smooth-motion switch (Settings > Video), applied live.
func set_smooth_view(on: bool) -> void:
	smooth_view = on
	_look_frame = Vector2.ZERO
	_tick_prev = Vector3.INF
	_tick_cur = Vector3.INF
	if weapons != null:
		weapons.animate_per_frame = on


## T-133: with smooth motion, the camera and the eye's tick interpolation run at the render rate.
func _process(delta: float) -> void:
	if not smooth_view or not is_local or bot_driven or camera == null:
		return
	if not _view_live or GameState.phase != GameState.Phase.PLAYING or downed or spectating or GameState.input_blocked:
		_view_live = false
		return
	_pad_look(delta, true)   # the right stick turns the view every rendered frame, like the mouse (it stepped at 60 Hz)
	_update_camera(delta)
	if _tick_prev.is_finite() and _tick_cur.is_finite():
		var interp: Vector3 = _tick_prev.lerp(_tick_cur, Engine.get_physics_interpolation_fraction())
		head.position += global_basis.inverse() * (interp - global_position)   # (_update_camera set all three axes, the carry's and the step's offsets included)


## T-588: true when this frame's eye is drawn between the last two ticks (what `_process` above does), false when
## it is drawn at the tick itself. A carrier that stands itself for every drawn frame (the Express) asks, so that
## it is drawn at the same moment as the rider's eye: a car drawn at another moment shakes against it.
func view_between_ticks() -> bool:
	return smooth_view and is_local and not bot_driven and camera != null and _view_live \
		and GameState.phase == GameState.Phase.PLAYING and not downed and not spectating and not GameState.input_blocked \
		and _tick_prev.is_finite() and _tick_cur.is_finite()


func _apply_look(rel: Vector2) -> void:
	if sprinting:
		rel *= float(_mv.get("sprint_turn_mult", 1.0))   # a little heavier to turn at a run
	rel *= carry_look_mult   # T-278: 1 unless a carrier's zoomed sight asks for less
	rotate_y(-rel.x)
	var inv: float = -1.0 if bool(GLSettings.values.get("invert_y", false)) else 1.0
	var before: float = _pitch
	_pitch = clampf(_pitch - rel.y * inv, carry_pitch_lim.x, carry_pitch_lim.y)
	if _pitch < before and _rc_pool.x > 0.0:
		_rc_pool.x = maxf(0.0, _rc_pool.x - (before - _pitch))   # pulling down already paid back that much recoil
	# T-352: the same for the sideways drift: a turn against the pool's yaw is the player's own correction, so the
	# recovery does not turn the view back past where they put it (the pool's yaw and rel.x share a sign).
	# T-358: Heavy only (gunfeel.json camera.recoil_yaw_payback). Classic keeps the old recovery: the soak's scripted
	# player, which corrects its aim every tick, took 40 % more of the kills with this on.
	if rel.x != 0.0 and _rc_pool.y != 0.0 and signf(rel.x) != signf(_rc_pool.y) and bool(_gf("camera").get("recoil_yaw_payback", false)):
		_rc_pool.y = signf(_rc_pool.y) * maxf(0.0, absf(_rc_pool.y) - absf(rel.x))


## gunfeel.json sections (T-351 / T-352: `camera`, `pad`): the table's own Dictionary (live under GLFeel).
func _gf(section: String) -> Dictionary:
	return (GLData.table("gunfeel") as Dictionary).get(section, {})


## movement.json "controller" (T-351): the movement code's former literals.
func _ctl() -> Dictionary:
	return _mv.get("controller", {})


## The pad's right stick. `per_frame`: called from _process with the frame's time (smooth motion); the aim-assist
## ray is then the last tick's (_pad_assist), not a ray a frame. Numbers: gunfeel.json `pad`.
func _pad_look(delta: float, per_frame: bool = false) -> void:
	var PD: Dictionary = _gf("pad")
	var v: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down", float(PD.get("look_deadzone", 0.15)))
	if v.length_squared() < 0.0001 or (BotCommandWheel.capturing or SquadWheel.capturing):   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		_pad_assist = false
		return   # (the squad command wheel uses the stick while it is open)
	v = pad_curve(v, float(PD.get("look_curve", 2.0)))
	var rate: float = float(PD.get("look_rate", 2.8)) * GLSettings.get_f("pad_sensitivity")
	if weapons.ads_t > float(PD.get("look_ads_from", 0.5)):
		rate *= float(PD.get("look_ads_mult", 0.55))
	if not per_frame:
		_pad_assist = _crosshair_on_enemy()
	if _pad_assist:
		rate *= float(PD.get("aim_assist_slow", 0.6))     # aim-assist slowdown (on for every pad player, the lead's call 9)
		if bool(PD.get("aim_assist_extra", false)):
			rate *= aim_assist_extra_mult()             # the order's stronger stage: a hook, off by default
	_apply_look(v * rate * delta)
	var sway_in: Vector2 = v * (float(PD.get("look_sway_per_s", 480.0)) * delta)   # (8 a tick at 60 ticks a second: the viewmodel's look sway)
	_look_delta += sway_in
	if smooth_view:
		_look_frame += sway_in


## The stick's response curve: out = v x |v|^(exp - 1) (exp 2 = the quadratic curve the pad always had).
static func pad_curve(v: Vector2, exp_: float) -> Vector2:
	var l: float = v.length()
	if l < 0.000001:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		return Vector2.ZERO
	return v * pow(l, maxf(0.0, exp_ - 1.0))


## UPDATE 25 section 9: the hook for a stronger pad aim-assist stage (gunfeel.json pad.aim_assist_extra, off by
## default). Empty today: the turn rate is multiplied by what it returns (1.0 = no extra slowdown).
func aim_assist_extra_mult() -> float:
	return 1.0


## The pad's aim-assist ray for the frames until the next tick (smooth motion: the stick itself is read per frame).
func _pad_assist_tick() -> void:
	var v: Vector2 = Input.get_vector(&"look_left", &"look_right", &"look_up", &"look_down", float(_gf("pad").get("look_deadzone", 0.15)))
	_pad_assist = v.length_squared() >= 0.0001 and not (BotCommandWheel.capturing or SquadWheel.capturing) and _crosshair_on_enemy()   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable


## The look input since the last call (mouse counts and the stick's equivalent): the viewmodel's sway reads it once
## a rendered frame with smooth motion, so the turn rate it sees is the frame's own (WeaponHolder._process).
func take_frame_look() -> Vector2:
	var l: Vector2 = _look_frame
	_look_frame = Vector2.ZERO
	return l


func _crosshair_on_enemy() -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from: Vector3 = camera.global_position
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from - camera.global_basis.z * float(_gf("pad").get("aim_assist_range_m", 30.0)), 1 | (1 << 3))   # literal-ok: collision layer bits (world | hitboxes)
	q.collide_with_areas = true
	var res: Dictionary = space.intersect_ray(q)
	return not res.is_empty() and res["collider"] is Hitbox


# ---- UPDATE 25 contract hooks (docs/u25/CONTRACT.md). Shared by the sections; they change nothing until a section uses them. ----

## Named speed multipliers on top of the weapon / perk / status ones (T-355: ADS speed while holding a body).
var move_mults: Dictionary = {}
## `func(p: Player, amount: float, source: Node) -> bool`; one returning true swallows the hit (T-355 body shield).
var hit_interceptors: Array[Callable] = []
## Named reasons the gun may not fire (T-351 dive and get-up): the press is buffered as in a mantle.
var fire_blocks: Dictionary = {}
## Named reasons for no aim, melee, grenade, tactical, reload, swap or fire (T-351 dive, T-355 shove): presses are dropped.
var action_blocks: Dictionary = {}
## T-351 fills these: true through the dolphin dive's flight.
var diving: bool = false


func set_move_mult(source: StringName, mult: float) -> void:
	if is_equal_approx(mult, 1.0):
		move_mults.erase(source)
	else:
		move_mults[source] = mult


func extra_move_mult() -> float:
	var m: float = 1.0
	for v: Variant in move_mults.values():
		m *= float(v)
	return m


func set_fire_block(source: StringName, on: bool) -> void:
	if on:
		fire_blocks[source] = true
	else:
		fire_blocks.erase(source)


func set_action_block(source: StringName, on: bool) -> void:
	if on:
		action_blocks[source] = true
	else:
		action_blocks.erase(source)


## Seconds of sprint left, and the full tank (perk and Muster included).
func stamina_seconds() -> float:
	return _stamina


func stamina_max() -> float:
	return float(_cfg["sprint_duration"]) * Muster.mult(player_id, "sprint_duration_mult")


## Takes `seconds` of sprint from the tank and restarts the refill delay. False (and nothing taken) when fewer than
## `min_left` seconds are in it. Free with a perk's unlimited_sprint. `cost_mult`: a perk's price factor (0 = free).
func spend_stamina(seconds: float, min_left: float = 0.0, cost_mult: float = 1.0) -> bool:
	if seconds * cost_mult <= 0.0 or bool(PerkManager.stat(player_id, "unlimited_sprint", false)):
		return true
	if _stamina < min_left:
		return false
	_stamina = maxf(0.0, _stamina - seconds * cost_mult)
	_stamina_wait = float(_cfg["sprint_recharge_delay"])
	return true


## T-351 fills: 0..1 through the dive's flight (0 when not diving); 1 -> 0 through the get-up after the belly landing.
func dive_k() -> float:
	if not diving:
		return 0.0
	return clampf(_dive_t / maxf(0.05, _dive_est), 0.0, 1.0)   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable


func getup_k() -> float:
	if _getup_t <= 0.0:
		return 0.0
	return clampf(_getup_t / maxf(0.01, _getup_dur), 0.0, 1.0)   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable


## T-351 fills: -1 a wall run with the wall on the left, +1 on the right, 0 not on a wall (for the gun's wall-run pose).
func wallrun_side() -> float:
	if not wallrunning or _wr_n == Vector3.ZERO:
		return 0.0
	return -signf(_wr_n.dot(global_basis.x))   # (the wall's normal points away from it: to the body's right = wall on the left)


## T-355 fills: the shove / kick, the body-shield grab and throw (CloseQuarters, BodyShield). Runs once a tick for
## the local player after the intent is read; bots call the same rules through BotAim.
func close_quarters_tick(delta: float, intent: Dictionary) -> void:
	var st: CloseQuarters.State = CloseQuarters.state_of(self)
	st.clock += delta
	CloseQuarters.pad_chord(intent)   # a pad: LT held + R3 is the shove, and the knife yields while LT is held
	Takedowns.tick(self, delta, intent)   # UPDATE 27 (T-361): the takedown key, the held melee, the move, the chain
	if st.magnet_t >= 0.0:
		# the knife lunge's view nudge (melee.json knife.magnet): a smoothstep share of the turn each tick, so the
		# whole turn lands the same at any step rate
		var t0: float = st.magnet_t
		st.magnet_t = minf(t0 + delta, st.magnet_s)
		var dk: float = CloseQuarters.magnet_k(st.magnet_t, st.magnet_s) - CloseQuarters.magnet_k(t0, st.magnet_s)
		var calm: float = float(call(&"camera_motion_scale")) if has_method(&"camera_motion_scale") else 1.0
		var inv: float = -1.0 if bool(GLSettings.values.get("invert_y", false)) else 1.0
		_apply_look(Vector2(-st.magnet_yaw * dk, -st.magnet_pitch * dk * inv) * calm)
		if st.magnet_t >= st.magnet_s:
			st.magnet_t = -1.0
	if st.busy_t > 0.0:
		st.busy_t -= delta
		if st.busy_t <= 0.0:
			set_action_block(&"shove", false)
	if st.held != null and (not is_instance_valid(st.held) or st.held.state != Zombie.State.HELD):
		CloseQuarters.end_hold_local(self)   # it died, broke or was let go on the host
	if st.held != null:
		# holding a body: ADS speed (the move mult); no sprint, slide, dive or mantle (BodyShield.holding guards at
		# their starts); no aim, knife, grenade or lure; a wall run or a carry that starts anyway drops it; the shove
		# key or the grenade key throws it (the grenade key only after the one that grabbed is let go)
		CloseQuarters.refresh_hold_local(self)
		sprinting = false
		intent["ads"] = false
		intent["melee"] = false
		intent["tactical"] = false
		var lethal: bool = bool(intent.get("lethal_held", false))
		intent["lethal_held"] = false
		if mantling or sliding or wallrunning or diving or carry != null:
			CloseQuarters.drop_local(self)
		elif bool(intent.get("shove", false)) or (lethal and not st.throw_latch):
			CloseQuarters.throw_local(self)
		elif not lethal and not bool(intent.get("shove_held", false)):
			st.throw_latch = false
		return
	if bool(intent.get("shove", false)) and not bool(intent.get("action_block", false)) and (carry == null or (carry.is_in_group(&"front_train") and not carry.raid.rules.is_empty())):
		if CloseQuarters.press_local(self, st) != &"":
			intent["action_block"] = true   # the shove's own beat (shove.busy_s): no shot, knife or swap with it


func _gather_intent() -> Dictionary:
	var slot: int = -1
	if Input.is_action_just_pressed(&"weapon_1"):
		slot = 0
	elif Input.is_action_just_pressed(&"weapon_2"):
		slot = 1
	elif Input.is_action_just_pressed(&"weapon_3"):
		slot = 2
	var swap: bool = Input.is_action_just_pressed(&"swap_weapon") or _wheel_swap
	_wheel_swap = false
	if carry != null and is_instance_valid(carry) and carry.has_method(&"carry_wheel"):
		swap = false   # T-278: the carrier takes the swap key (the tank's zoom steps)
	# On a pad, X is both reload and use: it reloads only when nothing is in front of you.
	var reload: bool = Input.is_action_just_pressed(&"reload") and (interact_target == null or not Input.is_action_pressed(&"interact"))
	var intent: Dictionary = {
		"fire_pressed": Input.is_action_just_pressed(&"fire"),
		"fire_held": Input.is_action_pressed(&"fire"),
		"ads": Input.is_action_pressed(&"ads") and not _status_flag("no_ads") and not _carry_no_ads(),   # T-420: snatched, from the hip
		"reload": reload,
		"melee": Input.is_action_just_pressed(&"melee"),
		"melee_held": Input.is_action_pressed(&"melee"),   # the knife kept in the hand (WeaponHolder.knife_out); Takedowns' held-melee reads it too
		"lethal_held": Input.is_action_pressed(&"lethal"),
		"tactical": Input.is_action_just_pressed(&"tactical"),
		"alt_fire": Input.is_action_just_pressed(&"alt_fire"),
		"swap": swap,
		"slot": slot,
		"sprinting": sprinting,
		"look_delta": _look_delta,
		"shove": InputMap.has_action(&"shove") and Input.is_action_just_pressed(&"shove"),   # UPDATE 25 (T-355): read by close_quarters_tick
		"shove_held": InputMap.has_action(&"shove") and Input.is_action_pressed(&"shove"),
		"check_watch": InputMap.has_action(&"check_watch") and Input.is_action_pressed(&"check_watch"),   # T-353: the wristwatch
		"action_block": not action_blocks.is_empty(),   # T-350 contract: no aim, melee, grenade, tactical, reload, swap; a fire press is dropped, not buffered
		"fire_block": not fire_blocks.is_empty() or mantling or (carry != null and not carry_fire) or (sliding and not slide_fire_ok()),   # mantle / first half of a slide: fire is buffered; a climb, a ride: no fire (T-240: a horse's rider may, carry_fire)
		"mantle": mantling or (carry != null and not carry_fire),
	}
	_look_delta = Vector2.ZERO
	return intent


# ---------------------------------------------------------------- update

func _physics_process(delta: float) -> void:
	_enemy_grace_t = maxf(0.0, _enemy_grace_t - delta)
	_sprinter_lock = maxf(0.0, _sprinter_lock - delta)
	_sprinter_hold = maxf(0.0, _sprinter_hold - delta)
	if ambush_held and _sprinter_hold <= 0.0:
		ambush_held = false
	shaken_t = maxf(0.0, shaken_t - delta)
	if ambush_held and is_local and not is_bot and not bot_driven and Input.is_action_just_pressed(&"interact"):
		struggle()
	if _push_t > 0.0:
		_push_t -= delta   # every body, bots included (their adapter adds push_velocity())
	if air_grace_t > 0.0:
		air_grace_t -= delta
	_stomp_cd = maxf(0.0, _stomp_cd - delta)
	if not is_local:
		if not is_bot:
			_remote_tick(delta)   # a bot's BotBrain moves it
		return
	if bot_driven:
		return   # T-071: the brain moves, aims and fires this body, then calls bot_view_tick (camera, viewmodel)
	if GameState.phase != GameState.Phase.PLAYING or downed or spectating:
		_view_live = false
		_set_heartbeat(false)
		if last_stand and GameState.phase == GameState.Phase.PLAYING:
			_last_stand_tick(delta)
		return
	if GameState.input_blocked:
		velocity = Vector3(0, velocity.y - GameState.g_player() * delta, 0) if not is_on_floor() else Vector3.ZERO
		move_and_slide()
		_update_health(delta)   # keep regen + heartbeat in step while a radio/switchboard UI is open
		return
	if smooth_view and _view_live:
		_pad_assist_tick()   # (the stick turns the view in _process, every rendered frame)
	else:
		_pad_look(delta)
	if carry != null and not is_instance_valid(carry):
		end_carry(carry)
	_eye_prev = _eye                 # T-236: last tick's values, for the render-rate camera's blend
	_phase_prev = _raw_step_phase()
	_slide_k_prev = _slide_k
	if carry != null:
		_update_health(delta)   # T-230: a ladder / zip line moves the body (begin_carry): no movement, no interaction
	else:
		_update_movement(delta)
		_update_health(delta)
		_update_interaction(delta)
	rocket_jump_tick(delta)   # T-294 Rocket Man
	var intent: Dictionary = _gather_intent()
	close_quarters_tick(delta, intent)   # UPDATE 25 (T-355): shove, grab, throw
	if not (carry != null and carry_no_weapons):
		weapons.tick(delta, intent)   # (T-295: the jet's pilot has no guns of their own in hand; the jet's cannon is theirs)
	_view_live = true
	if smooth_view:
		_tick_prev = _tick_cur if _tick_cur.is_finite() else global_position
		_tick_cur = global_position + _view_off   # (T-236: the eye's place, which lags the body after a step)
		if _tick_prev.distance_to(_tick_cur) > 2.0:
			_tick_prev = _tick_cur   # a teleport: no smear through space
	else:
		_update_camera(delta)


## The local human's movement intent, from the input actions (the same reads the movement code made before T-056).
func _read_move_intent(mi: MoveIntent) -> void:
	mi.move = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back", float(_gf("pad").get("move_deadzone", 0.2)))
	mi.jump_pressed = Input.is_action_just_pressed(&"jump")
	mi.jump_held = Input.is_action_pressed(&"jump")
	mi.sprint_pressed = Input.is_action_just_pressed(&"sprint")
	mi.sprint_held = Input.is_action_pressed(&"sprint")
	mi.crouch_pressed = Input.is_action_just_pressed(&"crouch")
	mi.crouch_held = Input.is_action_pressed(&"crouch")
	var has_prone: bool = InputMap.has_action(&"prone")   # (T-351: the prone key; a test or tool without the bindings has none)
	mi.prone_pressed = has_prone and Input.is_action_just_pressed(&"prone")
	mi.prone_held = has_prone and Input.is_action_pressed(&"prone")
	mi.fire_pressed = Input.is_action_just_pressed(&"fire")
	mi.fire_held = Input.is_action_pressed(&"fire")
	mi.ads_held = Input.is_action_pressed(&"ads")


## A bot's body (BotLocomotion): one physics frame of the shared movement code driven by `intent` instead of
## Input. The caller turns the body (rotation.y) first; `intent.move` is in the body's frame. Bots have no
## camera update, so the head height follows the stance here.
func drive_bot(delta: float, intent: MoveIntent) -> void:
	if not (is_bot or bot_driven) or downed or spectating:
		return
	_mi = intent
	_update_movement(delta)
	if not is_local:
		head.position.y = _eye   # (the local player's camera update places the head: bot_view_tick)


## Player bot mode (T-071): the rest of the local player's frame once the brain has moved and turned the body:
## the aim the brain left on the head becomes the view pitch, the viewmodel follows the brain's gun, the camera
## (bob, recoil springs, FOV) updates. Called by BotBrain at the end of its physics frame.
func bot_view_tick(delta: float, reloading: bool, reload_left: float, ads: bool = false) -> void:
	if not is_local or not bot_driven:
		return
	var lim: float = deg_to_rad(float(_gf("camera").get("pitch_limit_deg", 88.0)))
	_pitch = clampf(head.rotation.x - _rk_drawn.x + _mantle_pitch_drawn, -lim, lim)
	if GameState.phase != GameState.Phase.PLAYING or spectating:
		return
	if downed and not last_stand:
		return   # solo down: the fall tween owns the head
	interact_target = null
	interact_progress = 0.0
	prompt_text = ""
	weapons.bot_view_tick(delta, sprinting, reloading, reload_left, ads)
	_update_camera(delta)


func _update_movement(delta: float) -> void:
	if is_local and not bot_driven:
		_read_move_intent(_mi)
	if _sprinter_hold > 0.0 or _sprinter_flight > 0.0 or _sprinter_ground > 0.0:
		_sprinter_move(delta)
		return
	var input: Vector2 = _mi.move
	var wish: Vector3 = (global_basis * Vector3(input.x, 0, input.y))
	wish.y = 0.0
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	if noclip:
		# T-221: eased, crouch to sink, and real time under a slow-motion timescale (cinematic fly-throughs)
		var dt: float = delta / maxf(0.05, Engine.time_scale) if noclip_realtime else delta   # literal-ok: the dev noclip fly (T-221), not gameplay
		var fly: Vector3 = (camera.global_basis * Vector3(input.x, 0, input.y)) * noclip_speed
		if _mi.jump_held:
			fly.y += noclip_speed * 0.66   # literal-ok: the dev noclip fly (T-221), not gameplay
		if _mi.crouch_held:
			fly.y -= noclip_speed * 0.66   # literal-ok: the dev noclip fly (T-221), not gameplay
		_fly_v = _fly_v.lerp(fly, 1.0 - exp(-4.0 * dt))   # literal-ok: the dev noclip fly (T-221), not gameplay
		global_position += _fly_v * dt
		velocity = Vector3.ZERO
		return
	if mantling:
		_grip_release()   # a ledge caught from the blade: the climb has the body now
		_tick_mantle(delta)
		return
	var on_floor: bool = is_on_floor()
	_took_off = false
	_slide_cd = maxf(0.0, _slide_cd - delta)
	_dive_cd = maxf(0.0, _dive_cd - delta)
	var S: Dictionary = _cfg.get("slide", {})
	var CT: Dictionary = _ctl()
	var DV: Dictionary = _dive_cfg()
	var fwd_stick: float = float(CT.get("forward_stick", -0.3))
	if diving:
		_dive_t += delta
	elif _getup_t > 0.0:
		_tick_getup(delta)
	_update_stance_input(delta, wish, on_floor, S)
	# T-351: the dive's flight and its get-up take no jump, mantle, vault or wall move
	var lying: bool = diving or _getup_t > 0.0
	# mantle / vault: jump facing a waist-high ledge; a jump pressed a little early still catches the ledge
	# (mantle_buffer s while moving forward), and so does holding jump into one while airborne
	var jump_pressed: bool = _mi.jump_pressed and not lying
	var J: Dictionary = _mv.get("jump", {})
	# T-236 jump forgiveness: a press is remembered buffer_time (it jumps on the landing), and the floor counts
	# for coyote_time after the feet leave it (a jump at the lip of a ledge is not lost)
	_jump_buf = float(J.get("buffer_time", 0.12)) if jump_pressed else maxf(0.0, _jump_buf - delta)
	if lying:
		_jump_buf = 0.0
	if not on_floor:
		_coyote_t = maxf(0.0, _coyote_t - delta)
	_mantle_buffer = float((_mv.get("mantle", {}) as Dictionary).get("buffer", 0.35)) if jump_pressed else maxf(0.0, _mantle_buffer - delta)
	var forward: bool = input.y < fwd_stick
	if jump_pressed:
		_mantle_air = true                    # this jump may catch a ledge on the way (cleared on landing)
	var pk: bool = _pk_on()
	if not pk and wallrunning:
		wallrunning = false
	if not lying and not sliding and not prone and (jump_pressed or (forward and (_mantle_buffer > 0.0 or (not on_floor and (_mantle_air or _mi.jump_held))))):
		if not (jump_pressed and wallrunning) and _try_mantle():
			return
	# T-292 speed vault: sprinting into a waist-high rail or crate takes it without a jump
	if pk and not lying and sprinting and on_floor and forward and not sliding and is_on_wall() and _try_mantle(true):
		return
	if pk:
		_pk_tick(delta, input, wish, on_floor)
	if _knife_grip_tick(delta, input, on_floor, jump_pressed and not lying):
		return   # hanging from the Bowie in a wall (or hauling off it this tick): the blade has the body
	if jump_pressed and sliding and on_floor:
		_slide_jump()
	elif jump_pressed and prone:
		_set_prone(false)
		jump_pressed = false
		_jump_buf = 0.0
	elif jump_pressed and crouching and not sliding:
		crouching = false
	_update_sprint(delta, input, on_floor)
	var target_speed: float = float(_cfg["walk_speed"])
	if prone:
		target_speed = float((_mv.get("prone", {}) as Dictionary).get("speed", 1.1))
	elif sprinting:
		target_speed = float(_cfg["sprint_speed"])
	elif crouching:
		target_speed = float(_cfg["crouch_speed"])
	if has_meta(&"deep"):
		target_speed *= float(get_meta(&"deep").speed_mult(self))   # T-416 wading the cistern, T-418 Mole Rat Rum's crawl
	target_speed *= weapons.move_mult() * lerpf(1.0, weapons.ads_move_mult(), weapons.ads_t) * float(PerkManager.stat(player_id, "move_speed_mult", 1.0))
	target_speed *= status_move_mult() * extra_move_mult()
	var WT: Dictionary = WalkWeight.cfg(_mv) if is_local and not bot_driven else {}   # T-647: the weight in the walk
	if not WT.is_empty() and not prone:
		target_speed *= _ww.speed_mult(self, input, wish, on_floor, float(_cfg["walk_speed"]), float(_cfg["sprint_speed"]), delta, WT)
	var horizontal: Vector3 = Vector3(velocity.x, 0, velocity.z)
	# T-351: this tick's acceleration (m/s2) for the move (_tick_corr): an impulse (a jump, a lunge, a take-off) is not one
	var acc: Vector3 = Vector3.ZERO
	if diving and _dive_t < float(DV.get("max_s", 1.6)):
		# T-351 the dive's committed arc: the take-off's speed held, barely steered
		if wish.length_squared() > 0.01:   # literal-ok: the stick dead share for "steering" (as the slide always had)
			var st: float = float(DV.get("steer", 0.3)) * delta
			_dive_dir = _dive_dir.rotated(Vector3.UP, clampf(_dive_dir.signed_angle_to(wish.normalized(), Vector3.UP), -st, st)).normalized()
		horizontal = _dive_dir * _dive_speed
	elif _getup_t > 0.0 and on_floor:
		# T-351 the belly slide through the get-up: what the landing kept, lost to friction
		var bs0: float = _belly_speed
		_belly_speed = maxf(0.0, _belly_speed - float(DV.get("belly_friction", 9.0)) * delta)
		horizontal = _belly_dir * _belly_speed
		acc = _belly_dir * ((_belly_speed - bs0) / delta)
	elif sliding:
		_slide_t -= delta
		# steer a little toward the stick, lose speed to friction, gain it downhill (lose it uphill)
		if wish.length_squared() > 0.01:   # literal-ok: the stick dead share for "steering" (as the slide always had)
			var want: Vector3 = wish.normalized()
			var ang: float = _slide_dir.signed_angle_to(want, Vector3.UP)
			_slide_dir = _slide_dir.rotated(Vector3.UP, clampf(ang, -float(S.get("steer", 1.6)) * delta, float(S.get("steer", 1.6)) * delta)).normalized()
		var slope: float = 0.0
		if on_floor:
			slope = get_floor_normal().dot(_slide_dir)           # > 0 heading downhill (the normal leans that way)
		var ss0: float = _slide_speed
		_slide_speed -= float(S.get("friction", 7.5)) * delta
		_slide_speed += slope * float(S.get("slope_accel", 9.0)) * delta
		horizontal = _slide_dir * _slide_speed * minf(1.0, status_move_mult())
		acc = _slide_dir * ((_slide_speed - ss0) / delta) * minf(1.0, status_move_mult())
		if _slide_t <= 0.0 or _slide_speed <= float(S.get("min_speed", 3.2)):
			_end_slide(true)
			acc = Vector3.ZERO
		elif not on_floor:
			_end_slide(false)                                      # left the ground: keep the momentum
			acc = Vector3.ZERO
	elif _lunge_t > 0.0:
		_lunge_t -= delta
		horizontal = _lunge_vel
	elif wallrunning:
		horizontal = _wallrun_horizontal(horizontal)
	elif on_floor:
		# acceleration curves: ~accel_time to full speed whatever the target, a short slide to a stop
		var h0: Vector3 = horizontal
		var walk: float = float(_cfg["walk_speed"])
		var rate: float
		if wish.length_squared() < 0.0001:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
			var dec: float = maxf(0.02, float(_mv.get("decel_time", 0.17)))   # literal-ok: a floor on the time so a 0 slider cannot divide by zero
			if not WT.is_empty():
				dec = _ww.stop_s(dec, horizontal.length(), walk, float(_cfg["sprint_speed"]), WT)
			if _tick60(delta):
				rate = maxf(walk, horizontal.length()) / dec
				horizontal = horizontal.move_toward(wish * target_speed, rate * delta)
			else:
				horizontal = stop_step(horizontal, walk, dec, delta)   # (the 60 Hz stop's own curve at any tick)
		else:
			var up_s: float = maxf(0.02, float(_mv.get("accel_time", 0.12)))   # literal-ok: a floor on the time so a 0 slider cannot divide by zero
			if not WT.is_empty():
				up_s = _ww.speed_up_s(up_s, sprinting, WT)
			rate = maxf(target_speed, horizontal.length()) / up_s
			if horizontal.dot(wish) < 0.0:
				rate *= float(_mv.get("turn_boost", 1.0))   # T-236: braking against the stick is quicker (strafe reversals)
			horizontal = horizontal.move_toward(wish * target_speed, rate * delta)
		acc = (horizontal - h0) / delta
	else:
		# air control: weak, and never faster than you left the ground (no bunny-hop gain)
		var ha: Vector3 = horizontal
		horizontal = horizontal.move_toward(wish * target_speed, float(_mv.get("air_accel", 5.0)) * float(PerkManager.stat(player_id, "air_accel_mult", 1.0)) * (float(_pk().get("air_accel_mult", 1.0)) if pk else 1.0) * delta)
		var cap: float = maxf(_air_cap, target_speed) * float(_mv.get("air_speed_cap_mult", 1.0))
		if horizontal.length() > cap:
			horizontal = horizontal.limit_length(cap)
		acc = (horizontal - ha) / delta
	_ww.acc = acc if on_floor else Vector3.ZERO
	velocity.x = horizontal.x
	velocity.z = horizontal.z
	var jumped: bool = false
	if (on_floor or _coyote_t > 0.0) and (jump_pressed or _jump_buf > 0.0) and not crouching and not prone and velocity.y <= 0.0:
		velocity.y = float(_cfg["jump_velocity"]) * GameState.jump_mult()
		_air_cap = horizontal_speed() if on_floor else maxf(_air_cap, horizontal_speed())
		_jump_buf = 0.0
		_coyote_t = 0.0
		jumped = true
		weapons.on_jump()
		GLBus.player_jumped.emit(player_id, global_position)
	# T-292: off a wall (running on it or just next to it in the air) a jump kicks away from it
	if not jumped and pk and jump_pressed and not on_floor and _coyote_t <= 0.0 and not sliding and not prone and _try_wall_jump(wish):
		jumped = true
		acc = Vector3.ZERO
	if jumped or _took_off:
		# T-351: a take-off tick (a jump, a slide-jump, the dive) moves at the take-off speed for one 60 Hz tick before
		# gravity; a tick of another length follows that same path (nothing changes at 60 Hz)
		if not _tick60(delta) and velocity.y > 0.0:
			var g_to: float = GameState.g_player() * (float(DV.get("gravity_mult", 1.0)) if diving else 1.0)
			velocity.y -= g_to * (delta - TickSpring.H)
			acc.y = -g_to
	elif on_floor:
		if velocity.y < 0.0:
			velocity.y = -float(CT.get("floor_stick_speed", 0.5))
	else:
		# Skyhook Sekt: one more jump in the air (air_hops), a smaller one, reset on landing (tier II: on a slide too)
		if jump_pressed and _hops_left > 0 and not sliding and not prone and not _mantle_air_catching():
			_hops_left -= 1
			_did_hop = true
			_jump_buf = 0.0
			velocity.y = float(_cfg["jump_velocity"]) * GameState.jump_mult() * float(PerkManager.stat(player_id, "air_hop_mult", 0.6))   # literal-ok: a perk stat default (perks.json holds the value)
			_air_cap = maxf(_air_cap, horizontal_speed())
			weapons.on_jump()
			AudioDirector.play_2d("perk_skyhook_hop", -6.0, 0.1)   # literal-ok: a sound level and pitch spread (T-354's sounds)
			GLBus.player_jumped.emit(player_id, global_position)
			PerkManager.note_proc(player_id, &"skyhook_sekt", &"hop")
		var vy0: float = velocity.y
		velocity.y -= GameState.g_player() * _fall_gravity_mult() * _wallrun_gravity() * (float(DV.get("gravity_mult", 1.0)) if diving else 1.0) * delta
		if wallrunning:
			velocity.y = maxf(velocity.y, -float(_pk().get("wallrun_max_fall", 1.2)))
		acc.y = (velocity.y - vy0) / delta
	_update_stance_shape(delta)
	_slide_k = move_toward(_slide_k, 1.0 if sliding else 0.0, delta * (float(CT.get("slide_cam_in", 9.0)) if sliding else float(CT.get("slide_cam_out", 5.0))))
	var fall_speed: float = -velocity.y
	_run_speed = horizontal.length()
	# T-236: a step put the body ahead by the width of the edge; it waits that long (the eye keeps walking)
	var held: bool = _step_hold > 0.0 and on_floor and not jumped
	_step_hold = maxf(0.0, _step_hold - delta) if held else 0.0
	if held:
		velocity.x = 0.0
		velocity.z = 0.0
		acc.x = 0.0
		acc.z = 0.0
	# T-351: the move covers what the 60 Hz tick's motion covers in this time (0 at a 60 Hz tick: nothing changes)
	var corr: Vector3 = _tick_corr(acc, delta)
	velocity += corr
	var pre_move: Vector3 = velocity
	move_with_push()
	if corr != Vector3.ZERO:
		velocity = push_removed(pre_move, velocity, corr)
	if diving:
		# a wall or a body in the way takes the dive's speed (it never pushes on through)
		_dive_speed = clampf(Vector2(velocity.x, velocity.z).dot(Vector2(_dive_dir.x, _dive_dir.z)), 0.0, _dive_speed)
	if held:
		velocity.x = horizontal.x
		velocity.z = horizontal.z
	elif on_floor and not jumped and _lunge_t <= 0.0 and not lying:
		_step_assist(wish, horizontal)       # kerbs and low props are walked up, short drops walked down
	_ease_view_off(delta)
	if not _was_on_floor and is_on_floor():
		var drop_top: float = _fall_top_y - global_position.y
		if pk:
			_pk_landed()
		if diving:
			_dive_land(fall_speed)
		else:
			_on_landed(fall_speed)
			_fall_damage_landing(drop_top)
	if is_on_floor():
		if pk:
			_pk_on_floor()
		_coyote_t = float(J.get("coyote_time", 0.1))
		_air_cap = horizontal_speed()
		_floor_y = global_position.y
		_fall_top_y = global_position.y
		if not jump_pressed:
			_mantle_air = false
	else:
		_fall_top_y = maxf(_fall_top_y, global_position.y)
	_was_on_floor = is_on_floor()
	if is_on_floor() and not sliding and not lying:
		# Preserve progress through a stride when sprint/crouch changes its length.
		var stride := _stride()
		if _step_length != stride:
			_step_dist *= stride / _step_length
			_step_length = stride
		_step_dist += horizontal_speed() * delta
		if _step_dist >= stride:
			_step_dist = fmod(_step_dist, stride)
			_step_count += 1
			_footstep(_gait_db(), true)
	else:
		_step_dist = minf(_step_dist, _step_length * float(_ctl().get("air_stride_keep", 0.7)))


## Crouch / prone / slide input. Crouch toggles; crouch while sprinting (or carrying sprint speed) drops into a
## slide; crouch again during one cancels it; jump out of it is a slide-jump that keeps the speed. With the Prone
## setting on, holding crouch goes prone (a tap while crouched stands up on release), crouch or jump gets up.
## T-351: the prone key dives while sprinting (sprint + prone) and toggles prone otherwise; crouch still held
## dive.pad_hold_s into a slide turns the slide into the dive (sprint + HOLD crouch, pad and keyboard; a tap is the
## whole slide as before); a sprint press gets you up off your belly. The flight and the get-up take no stance input.
func _update_stance_input(delta: float, wish: Vector3, on_floor: bool, S: Dictionary) -> void:
	var prone_on: bool = prone_allowed()   # (bots never stay prone)
	if diving or _getup_t > 0.0:
		_crouch_hold_t = -1.0
		_dive_hold_t = -1.0
		return
	if prone and not prone_on:
		_set_prone(false)
	var fast: bool = horizontal_speed() >= float(S.get("min_sprint_speed", 4.0))
	if _mi.prone_pressed:
		_crouch_hold_t = -1.0
		if (sprinting or sliding or (fast and sprint_held())) and on_floor and not prone:
			if not try_dive(wish, _dive_runup if sliding else -1.0) and not sliding and _slide_cd <= 0.0:
				_start_slide(wish)      # no room to dive: the slide, so the key still does what a sprinting player meant
		elif prone:
			_set_prone(false)
		elif prone_on and on_floor and not sliding:
			_set_prone(true)
		return
	if prone and _mi.sprint_pressed and on_floor and not _head_blocked_to(CROUCH_HEIGHT):
		_set_prone(false)
		crouching = _head_blocked()
	if _mi.crouch_pressed:
		_crouch_hold_t = 0.0
		if prone:
			_set_prone(false)
			_crouch_hold_t = -1.0
		elif sliding:
			_end_slide(false)
			_crouch_hold_t = -1.0
		elif (sprinting or (fast and sprint_held())) and on_floor and _slide_cd <= 0.0:
			_dive_runup = horizontal_speed()
			_start_slide(wish)
			_crouch_hold_t = -1.0
			_dive_hold_t = 0.0     # T-351: still held at dive.pad_hold_s, it dives
		elif not on_floor and fast and not crouching and _pk_on():
			_slide_queued = float(_pk().get("landing_slide_window", 0.6))   # T-292: slide out of the landing
			_crouch_hold_t = -1.0
		elif crouching and prone_on:
			_crouch_release_stands = true      # decided on release: a tap stands, a hold goes prone
		else:
			crouching = not crouching
	if sliding and _dive_hold_t >= 0.0:
		if _mi.crouch_held:
			_dive_hold_t += delta
			if _dive_hold_t >= float(_dive_cfg().get("pad_hold_s", 0.18)):
				_dive_hold_t = -1.0
				if on_floor:
					try_dive(_slide_dir, _dive_runup)
		else:
			_dive_hold_t = -1.0   # a tap: the slide runs its course
	elif not sliding:
		_dive_hold_t = -1.0
	if prone_on and _crouch_hold_t >= 0.0 and _mi.crouch_held and not sliding and not prone and on_floor:
		_crouch_hold_t += delta
		if _crouch_hold_t >= float((_mv.get("prone", {}) as Dictionary).get("hold", 0.45)):
			_crouch_hold_t = -1.0
			_crouch_release_stands = false
			_set_prone(true)
	if not _mi.crouch_held:
		_crouch_hold_t = -1.0
		if _crouch_release_stands:
			_crouch_release_stands = false
			crouching = false


func _set_prone(on: bool) -> void:
	if on == prone:
		return
	prone = on
	crouching = true          # prone counts as crouched for everything else (net flags, slides, sprint)
	sprinting = false
	_sprint_toggled = false
	if on:
		_footstep(-8.0)


## True while the sprint input is on: the key held (Hold mode) or toggled on (Toggle mode).
func sprint_held() -> bool:
	if is_local and str(GLSettings.values.get("sprint_mode", "hold")) == "toggle":
		return _sprint_toggled
	return _mi.sprint_held


## Sprint: forward-ish only. Fire or ADS input cancels it at once (the gun's sprint-out runs and the shot is
## buffered, see WeaponHolder); Hold mode comes back once they are released, Toggle mode needs a new press.
## Pressing sprint while firing / aiming wins until those are let go.
func _update_sprint(delta: float, input: Vector2, on_floor: bool) -> void:
	var toggle_mode: bool = is_local and str(GLSettings.values.get("sprint_mode", "hold")) == "toggle"
	var fire_in: bool = _mi.fire_held
	var ads_in: bool = _mi.ads_held and not _status_flag("no_ads") and not ambush_held   # T-419: held, you fire from the hip
	if not fire_in and not ads_in:
		_fire_override = false
	if _mi.sprint_pressed:
		if toggle_mode:
			_sprint_toggled = not (_sprint_toggled or sprinting)
		_sprint_block = 0.0
		if fire_in or ads_in:
			_fire_override = true
	var fwd_stick: float = float(_ctl().get("forward_stick", -0.3))
	if toggle_mode and (input.y > fwd_stick or crouching or prone) and not sliding:
		_sprint_toggled = false
	var cancel: bool = (not _fire_override and (_mi.fire_pressed or fire_in or ads_in)) or weapons.fire_pending()
	if cancel:
		if toggle_mode and (sprinting or _sprint_toggled) and not weapons.fire_pending():
			_sprint_toggled = false
		_sprint_block = float(_mv.get("sprint_resume_delay", 0.25))
	else:
		_sprint_block = maxf(0.0, _sprint_block - delta)
	var unlimited: bool = bool(PerkManager.stat(player_id, "unlimited_sprint", false))
	var wants_sprint: bool = sprint_held() and input.y < fwd_stick and not crouching and not prone and not cancel and _sprint_block <= 0.0 \
			and not diving and _getup_t <= 0.0 and not BodyShield.holding(self)   # (T-355: no sprint with a body in the arm)
	if wants_sprint and (_stamina > 0.0 or unlimited) and on_floor or (sprinting and not on_floor and wants_sprint):
		sprinting = true
		if not unlimited:
			_stamina = maxf(0.0, _stamina - delta)
		_stamina_wait = float(_cfg["sprint_recharge_delay"])
	else:
		sprinting = false
		_stamina_wait = maxf(0.0, _stamina_wait - delta)
		if _stamina_wait <= 0.0:
			_stamina = minf(float(_cfg["sprint_duration"]) * Muster.mult(player_id, "sprint_duration_mult"), _stamina + delta * float(_ctl().get("stamina_refill", 1.5)))


## Landing: the fall height sets the camera shake and head dip; speed above the target is partly lost (no
## bunny-hop gain from chained jumps).
func _on_landed(fall_speed: float) -> void:
	var J: Dictionary = _mv.get("jump", {})
	var h: float = fall_speed * fall_speed / (2.0 * maxf(0.5, GameState.g_player() * _fall_gravity_mult(true)))   # the real fall: soft landings in low g (T-112)
	var safe: bool = bool(PerkManager.stat(player_id, "safe_landing", false))   # Skyhook Sekt (T-105)
	var shake_mult: float = float(PerkManager.stat(player_id, "landing_shake_mult", 1.0)) if safe else 1.0
	_shake = maxf(_shake, clampf((h - float(J.get("shake_from_m", 0.25))) * float(J.get("shake_per_m", 0.22)), 0.0, float(J.get("shake_max", 0.7))) * shake_mult)
	if not safe:
		_land_dip_v -= land_dip_impulse(fall_speed)
	# A contact restored by floor snap is not an audible landing. A genuine
	# landing plants both feet and starts a fresh stride without a second cue.
	if fall_speed > float(_ctl().get("land_dip_from_mps", 1.5)):
		_step_dist = 0.0
		_footstep(-2.0 + clampf(h - 0.5, 0.0, 4.0) - (4.0 if safe else 0.0))   # literal-ok: the landing footstep's loudness shape in dB (T-354's sound, unchanged)
	weapons.on_landed(fall_speed * (float(_ctl().get("safe_land_gun_mult", 0.4)) if safe else 1.0))
	if not sliding and not safe:
		var hv: Vector2 = Vector2(velocity.x, velocity.z)
		var walk: float = float(_cfg["sprint_speed"] if sprinting else _cfg["walk_speed"])
		if hv.length() > walk:
			var loss: float = float(_pk().get("land_speed_loss", _mv.get("land_speed_loss", 0.35))) if _pk_on() else float(_mv.get("land_speed_loss", 0.35))
			var keep: float = walk + (hv.length() - walk) * (1.0 - loss)   # (T-292: parkour keeps more of a run's speed)
			hv = hv.limit_length(keep)
			velocity.x = hv.x
			velocity.z = hv.y
	_hops_left = int(PerkManager.stat(player_id, "air_hops", 0))
	if safe and bool(PerkManager.stat(player_id, "instant_sprint_out_on_land", false)):
		weapons.instant_sprint_out()
	if _did_hop:
		_did_hop = false
		if bool(PerkManager.stat(player_id, "hop_stomp", false)) and _stomp_cd <= 0.0:
			_stomp_cd = float(PerkManager.stat(player_id, "hop_stomp_cooldown", 1.5))   # literal-ok: a perk stat default (perks.json holds the value)
			PerkManager.hop_stomp(self)


## The landing head dip's velocity impulse for a landing at `fall_speed` (movement.json jump.land_head_dip per m/s
## over controller.land_dip_from_mps, capped, x gunfeel.json camera.land_dip_impulse).
func land_dip_impulse(fall_speed: float) -> float:
	var J: Dictionary = _mv.get("jump", {})
	var over: float = maxf(0.0, fall_speed - float(_ctl().get("land_dip_from_mps", 1.5)))
	return minf(float(J.get("land_head_dip_max", 0.12)), over * float(J.get("land_head_dip", 0.012))) * float(_gf("camera").get("land_dip_impulse", 30.0))


# ---------------------------------------------------------------- the dolphin dive (T-351)
# UPDATE 25 section 2 (BO1): sprint + the prone key dives; sprint + a crouch held past dive.pad_hold_s turns the
# slide it started into the dive. A committed forward arc with no aim or fire (set_action_block &"dive"), a belly
# landing into prone and a short get-up with no fire (set_fire_block &"getup", buffered), then you are prone (sprint
# held: you stand and run on). A dive that lands more than dive.fall_free_m below its take-off hurts by the
# fall_damage curve unless Blastproof Bock's fall_damage_immune; its dive_shockwave_* stats (T-356) make a high
# landing the slide's shockwave. The landing knocks zombies back through dive_knock_hook (T-355's CloseQuarters).

func _dive_cfg() -> Dictionary:
	return _mv.get("dive", {})


## The Prone setting (Settings > Gameplay, on by default since UPDATE 25) for this body: bots never stay prone.
func prone_allowed() -> bool:
	return is_local and bool(GLSettings.values.get("prone_enabled", true))


## May a dive start now (the rules, not the room)?
func dive_allowed() -> bool:
	return bool(_dive_cfg().get("enabled", true)) and _dive_cd <= 0.0 and not diving and _getup_t <= 0.0 and carry == null \
			and not mantling and not downed and not noclip and not wallrunning and is_on_floor()


## The take-off speeds of a dive along the run: [horizontal m/s, upward m/s]. `runup` < 0: the current speed.
func dive_takeoff(runup: float = -1.0) -> Vector2:
	var DV: Dictionary = _dive_cfg()
	var run: float = runup if runup >= 0.0 else horizontal_speed()
	var spd: float = clampf(maxf(float(DV.get("speed", 7.6)), run * float(DV.get("keep", 1.0))), 0.0, float(DV.get("max_speed", 9.5)))
	return Vector2(spd, float(DV.get("up", 3.4)) * GameState.jump_mult())


## Room for a dive along `dir` (horizontal) taking off at `up` m/s: the flight's capsule (dive.height) clear up to
## the arc's height, then dive.room_m ahead there. World, barricades, doors and the map's edge count; zombies do not
## (a dive into them knocks them back). Never a dive into a wall, under a low ceiling or through a window.
func dive_room(dir: Vector3, up: float) -> bool:
	var DV: Dictionary = _dive_cfg()
	if not is_inside_tree():
		return false
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = _capsule.radius
	shape.height = maxf(shape.radius * 2.0, float(DV.get("height", CROUCH_HEIGHT)))
	var g: float = maxf(0.5, GameState.g_player() * float(DV.get("gravity_mult", 1.0)))
	var apex: float = up * up / (2.0 * g)
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = MASK_MOVE & ~(1 << 2)
	q.exclude = [get_rid()]
	var base: Vector3 = global_position + Vector3.UP * (shape.height * 0.5 + DIVE_ROOM_LIFT)
	q.transform = Transform3D(Basis.IDENTITY, base)
	q.motion = Vector3.UP * apex
	var r: PackedFloat32Array = space.cast_motion(q)
	if r.is_empty() or r[0] < 1.0:
		return false
	q.transform = Transform3D(Basis.IDENTITY, base + Vector3.UP * apex)
	q.motion = Vector3(dir.x, 0.0, dir.z).normalized() * float(DV.get("room_m", 1.6))
	r = space.cast_motion(q)
	return not r.is_empty() and r[0] >= 1.0


## Where a dive along `dir` from here would end (the flight on flat ground, then the belly slide), on the floor
## found under it; Vector3.INF when the floor anywhere along the way (DIVE_LAND_SAMPLES points) lies more than
## `max_drop` below the take-off or is missing. The bots' nav guard reads it (BotLocomotion.dive_safe).
func dive_landing(dir: Vector3, max_drop: float) -> Vector3:
	var DV: Dictionary = _dive_cfg()
	var to: Vector2 = dive_takeoff()
	var g: float = maxf(0.5, GameState.g_player() * float(DV.get("gravity_mult", 1.0)))
	var belly: float = to.x * float(DV.get("land_keep", 0.55))
	var reach: float = to.x * 2.0 * to.y / g + belly * belly / (2.0 * maxf(0.1, float(DV.get("belly_friction", 9.0))))   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	var flat: Vector3 = Vector3(dir.x, 0.0, dir.z).normalized()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var land: Vector3 = Vector3.INF
	for i: int in range(1, DIVE_LAND_SAMPLES + 1):
		var p: Vector3 = global_position + flat * (reach * float(i) / float(DIVE_LAND_SAMPLES))
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(p + Vector3.UP * STAND_HEIGHT * 0.5, p + Vector3.DOWN * (max_drop + DIVE_ROOM_LIFT), 1, [get_rid()])
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return Vector3.INF
		land = hit["position"]
	return land


## A dive along `wish` (or the view) now, if the rules and the room allow it. `runup`: the run's speed (a slide
## turned dive passes the speed it started at, not the slide's burst). True when it took off.
func try_dive(wish: Vector3, runup: float = -1.0) -> bool:
	if BodyShield.holding(self):
		return false   # T-355: a body in the arm: no dive
	if not dive_allowed():
		return false
	var dir: Vector3 = wish if wish.length_squared() > 0.01 else -global_basis.z   # literal-ok: the stick dead share for "no direction" (as the slide)
	dir.y = 0.0
	if dir.length_squared() < 0.0001:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		return false
	dir = dir.normalized()
	var to: Vector2 = dive_takeoff(runup)
	if not dive_room(dir, to.y):
		return false
	_start_dive(dir, to.x, to.y)
	return true


func _start_dive(dir: Vector3, speed: float, up: float) -> void:
	var DV: Dictionary = _dive_cfg()
	if sliding:
		sliding = false
	diving = true
	dives += 1
	sprinting = false
	crouching = false
	prone = false
	_crouch_hold_t = -1.0
	_dive_hold_t = -1.0
	_dive_t = 0.0
	_dive_dir = dir
	_dive_speed = speed
	_dive_y0 = global_position.y
	_fall_top_y = global_position.y
	_dive_est = 2.0 * up / maxf(0.5, GameState.g_player() * float(DV.get("gravity_mult", 1.0)))
	velocity = Vector3(dir.x * speed, up, dir.z * speed)
	_took_off = true
	_air_cap = speed
	_coyote_t = 0.0
	_jump_buf = 0.0
	set_action_block(&"dive", true)
	weapons.on_jump()
	MoveSound.dive_cue(&"launch")   # T-354: the whoosh (was a footstep placeholder)
	_shake = maxf(_shake, float(DV.get("takeoff_shake", 0.05)))


## The belly landing: prone, the speed the landing keeps slides out on the floor through the get-up, fall damage
## from a height, the shockwave perk, the knock on the zombies in the way.
func _dive_land(fall_speed: float) -> void:
	var DV: Dictionary = _dive_cfg()
	diving = false
	set_action_block(&"dive", false)
	var drop: float = _dive_y0 - global_position.y
	last_dive_drop = drop
	_on_landed(fall_speed)
	MoveSound.dive_cue(&"land", fall_speed)   # T-354: the thud and the grunt scaled by the fall, then the get-up cloth
	if not bool(PerkManager.stat(player_id, "safe_landing", false)):
		_land_dip_v -= land_dip_impulse(fall_speed) * float(_gf("camera").get("dive_land_dip", 1.0))   # the chest hits first
	_set_prone(true)
	_belly_dir = _dive_dir
	_belly_speed = _dive_speed * float(DV.get("land_keep", 0.55))
	velocity.x = _belly_dir.x * _belly_speed
	velocity.z = _belly_dir.z * _belly_speed
	_getup_dur = maxf(0.0, float(DV.get("getup_s", 0.45)) * float(PerkManager.stat(player_id, "dive_getup_mult", 1.0)))
	_getup_t = _getup_dur
	set_fire_block(&"getup", true)
	if drop > float(DV.get("fall_free_m", 3.0)):
		_take_fall_damage(drop, float(DV.get("fall_free_m", 3.0)))
	_dive_shockwave(drop)
	if has_method(&"dive_knock_hook"):
		call(&"dive_knock_hook")
	if _getup_t <= 0.0:
		_finish_getup()


## T-355 fills the knock through the lead's one line at merge (CloseQuarters.dive_knock(self)); called on every belly
## landing on the machine that moves this body.
func dive_knock_hook() -> void:
	CloseQuarters.dive_knock(self)   # T-355: the zombies the dive lands among are knocked back (melee.json dive_knock)


func _tick_getup(delta: float) -> void:
	_getup_t -= delta
	if _getup_t <= 0.0:
		_finish_getup()


## The get-up is over: fire again, the dive's cooldown starts; sprint held (dive.stand_on_sprint) or no Prone setting
## (a bot, or the setting off) stands you up if the head is clear, else you stay prone.
func _finish_getup() -> void:
	_getup_t = 0.0
	set_fire_block(&"getup", false)
	_dive_cd = float(_dive_cfg().get("cooldown_s", 0.5))
	var stand: bool = (bool(_dive_cfg().get("stand_on_sprint", true)) and _mi.sprint_held) or not prone_allowed()
	if stand and prone and not _head_blocked_to(CROUCH_HEIGHT):
		_set_prone(false)
		crouching = _head_blocked()


## A dive or a get-up in progress ends at once (a ladder or a ride takes the body, down, respawn, a mantle, a rocket
## jump, a launch plate): no block is left behind.
func _cancel_dive() -> void:
	diving = false
	_getup_t = 0.0
	_dive_hold_t = -1.0
	set_action_block(&"dive", false)
	set_fire_block(&"getup", false)


## The Blastproof Bock nod (T-356 adds the stats): a dive landing from at least dive_shockwave_min_fall_m (default
## the dive's free height) is the slide's shockwave. Nothing without the perk (damage 0).
func _dive_shockwave(drop: float) -> void:
	var dmg: float = float(PerkManager.stat(player_id, "dive_shockwave_damage", 0.0))
	if dmg <= 0.0 or drop < float(PerkManager.stat(player_id, "dive_shockwave_min_fall_m", float(_dive_cfg().get("fall_free_m", 3.0)))):
		return
	_shockwave(PerkManager.slide_shock_damage(player_id, dmg), float(PerkManager.stat(player_id, "dive_shockwave_radius", 3.0)))   # literal-ok: a perk stat default (the slide shockwave's radius default; T-356 adds the key)


## Blastproof Bock's concussive ring (the slide's, T-075; the dive's from a height): zombies within `r`.
## The owner (2026-12-19): each tier's blast is a little stronger and has its own colour. slide_blast_power x the
## damage and slide_blast_radius_add m on the reach (perks.json, per tier; 1.0 and 0 without them: tier I is the blast
## it always was); the look is the tier's (Effects.perk_blast, perk_fx.json), shown to the squad too; tier IV rings a
## second time slide_blast_aftershock_delay later at slide_blast_aftershock of the damage.
func _shockwave(shock: float, r: float) -> void:
	if shock <= 0.0:
		return
	var tier: int = maxi(1, PerkManager.tier_of(player_id, &"blastproof_bock"))
	shock *= float(PerkManager.stat(player_id, "slide_blast_power", 1.0))
	r += float(PerkManager.stat(player_id, "slide_blast_radius_add", 0.0))
	var at: Vector3 = global_position
	_shock_hit(at, shock, r)
	_shock_show(at, r, tier, false)
	PerkManager.note_proc(player_id, &"blastproof_bock", &"shockwave")
	var again: float = float(PerkManager.stat(player_id, "slide_blast_aftershock", 0.0))
	if again > 0.0 and is_inside_tree():
		var wait: float = maxf(0.05, float(PerkManager.stat(player_id, "slide_blast_aftershock_delay", 0.35)))   # literal-ok: a floor so a 0 in the data cannot fire both rings in one tick; a perk stat default (perks.json holds the value)
		get_tree().create_timer(wait).timeout.connect(_shock_again.bind(at, shock * again, r, tier))


## The zombies within `r` of `at` take the shockwave (Blastproof III also knocks the survivors down).
func _shock_hit(at: Vector3, shock: float, r: float) -> void:
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir == null:
		return
	for z: Zombie in dir.active_zombies():
		if z.global_position.distance_to(at) <= r:
			PerkManager.slide_hit(self, z, shock)


## The blast in its tier's look, here and (online) on every other screen.
func _shock_show(at: Vector3, r: float, tier: int, aftershock: bool) -> void:
	Effects.perk_blast(at, r, tier, aftershock)
	var boom: AudioStreamPlayer3D = AudioDirector.play_3d("grenade_explode", at, -8.0 + float(tier - 1) - (5.0 if aftershock else 0.0), 0.2)   # literal-ok: the slide shockwave's sound level and pitch spread (T-075); 1 dB louder each tier, the late ring 5 dB under
	if boom != null:
		boom.pitch_scale *= 1.0 - 0.07 * float(tier - 1)   # literal-ok: a deeper report each tier (the mix, not a gameplay tunable)
	if is_local and is_instance_valid(Net.session):   # (a match's session can outlive its map by a frame: never a freed one)
		Net.session.local_fx(&"perk_blast", [at, r, tier, aftershock])


## Tier IV's second ring, where the first went off (the player may have slid on, gone down or left).
func _shock_again(at: Vector3, shock: float, r: float, tier: int) -> void:
	if not is_inside_tree() or downed or not is_alive():
		return
	_shock_hit(at, shock, r)
	_shock_show(at, r, tier, true)
	PerkManager.note_proc(player_id, &"blastproof_bock", &"aftershock")


# ---------------------------------------------------------------- fall damage (T-351)

## movement.json fall_damage.curve at `x` m: linear between the points, flat outside them.
static func curve_at(curve: Array, x: float) -> float:
	if curve.is_empty():
		return 0.0
	var prev: Array = curve[0]
	if x <= float(prev[0]):
		return float(prev[1])
	for i: int in range(1, curve.size()):
		var p: Array = curve[i]
		if x <= float(p[0]):
			var span: float = maxf(0.0001, float(p[0]) - float(prev[0]))   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
			return lerpf(float(prev[1]), float(p[1]), (x - float(prev[0])) / span)
		prev = p
	return float(prev[1])


## The damage of a drop of `drop` m with `free_m` free: the curve, never lethal from full health under
## fall_damage.lethal_from_m.
func fall_damage_for(drop: float, free_m: float) -> float:
	if drop <= free_m:
		return 0.0
	var FD: Dictionary = _mv.get("fall_damage", {})
	var dmg: float = curve_at(FD.get("curve", []) as Array, drop)
	if drop < float(FD.get("lethal_from_m", 12.0)):
		dmg = minf(dmg, max_hp - 1.0)
	return maxf(0.0, dmg)


## Applies a fall's damage through take_hit (source: this body), unless a perk makes falls free
## (fall_damage_immune, Blastproof Bock) or a launch plate's arc is still flying. last_fall_damage keeps the amount.
func _take_fall_damage(drop: float, free_m: float) -> void:
	last_fall_damage = 0.0
	if not (is_local or is_bot) or air_grace_t > 0.0 or bool(PerkManager.stat(player_id, "fall_damage_immune", false)):
		return
	var dmg: float = fall_damage_for(drop, free_m)
	last_fall_damage = dmg
	if dmg > 0.0:
		take_hit(dmg, self)


## Every landing of the movement code: fall damage for ordinary falls only when fall_damage.all_falls is on (off by
## default: the lead's call 5), from the highest point of the airtime.
func _fall_damage_landing(drop_top: float) -> void:
	var FD: Dictionary = _mv.get("fall_damage", {})
	if bool(FD.get("all_falls", false)):
		_take_fall_damage(drop_top, float(FD.get("free_m", 3.0)))


# ---------------------------------------------------------------- frame-rate-consistent motion (T-351 / T-352)

## True at the game's 60 Hz physics tick (the movement code then runs exactly as it always did).
static func _tick60(delta: float) -> bool:
	return absf(delta - TickSpring.H) < 0.000001   # literal-ok: float tolerance for "this is the 60 Hz tick"


## The move's correction for a tick of `delta` s with acceleration `acc` (m/s2): the 60 Hz tick moves a body by its
## end-of-tick speed (semi-implicit), so the trajectory at 60 Hz is x(t) = v0 t + a t (t + H) / 2. Moving at
## end speed + a (H - delta) / 2 traces that same curve at any tick (30, 144 Hz: tests and the move_rates tool); at
## 60 Hz it is 0 and nothing changes.
static func _tick_corr(acc: Vector3, delta: float) -> Vector3:
	if _tick60(delta) or delta <= 0.0:
		return Vector3.ZERO
	return acc * ((TickSpring.H - delta) * 0.5)


## The ground stop (stick released) for a tick of any length: the 60 Hz rule (rate = max(walk, speed) / decel_time,
## taken off once a tick) is a geometric decay of (1 - H / decel) a tick above walk speed and a constant decel below
## it; this follows that curve exactly for `delta`.
static func stop_step(h: Vector3, walk: float, decel: float, delta: float) -> Vector3:
	var s: float = h.length()
	if s < 0.000001:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		return Vector3.ZERO
	var t: float = delta
	if s > walk and walk > 0.0:
		var r: float = 1.0 - TickSpring.H / decel
		if r <= 0.0:
			s = walk
		else:
			var t_knee: float = TickSpring.H * log(walk / s) / log(r)
			if t_knee >= t:
				return h / s * (s * pow(r, t / TickSpring.H))
			s = walk
			t -= t_knee
	s = maxf(0.0, s - maxf(walk, 0.0001) / decel * t)   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	return h / h.length() * s


## An exponential decay toward 0 at `rate` (1/s) that falls at least `floor_speed` a second, the same curve at every
## frame rate; at 60 frames a second it is the old move_toward(x, 0, delta x max(floor_speed, |x| x rate)).
static func decay60(x: float, rate: float, floor_speed: float, delta: float) -> float:
	var ax: float = absf(x)
	if ax <= 0.0 or delta <= 0.0:
		return x
	var t: float = delta
	var knee: float = floor_speed / maxf(0.0001, rate)   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	if ax > knee:
		var r: float = clampf(1.0 - rate * TickSpring.H, 0.0, 1.0)
		if r <= 0.0:
			ax = knee
		else:
			var t_knee: float = log(knee / ax) * TickSpring.H / log(r) if knee > 0.0 else INF
			if t_knee >= t:
				return signf(x) * ax * pow(r, t / TickSpring.H)
			ax = knee
			t -= t_knee
	return signf(x) * maxf(0.0, ax - floor_speed * t)


func _stride() -> float:
	return STRIDE * (float((_mv.get("footsteps", {}) as Dictionary).get("sprint_stride_mult", 1.25)) if sprinting else (float(_ctl().get("crouch_stride_mult", 0.8)) if crouching else 1.0))


## Footstep volume by gait (movement.json footsteps): sprinting is louder, crouching / prone quieter.
func _gait_db() -> float:
	var F: Dictionary = _mv.get("footsteps", {})
	if prone:
		return float(F.get("prone_db", -9.0))
	if crouching:
		return float(F.get("crouch_db", -6.0))
	if sprinting:
		return float(F.get("sprint_db", 4.0))
	return float(F.get("walk_db", 0.0))


# ---------------------------------------------------------------- steps and falls (T-236)

## Gravity on the way down (movement.json jump.fall_gravity_mult; 1 = the same both ways). Never during a launch
## plate's arc (air_grace_t: the arc was solved for plain gravity). `falling` forces the falling value (landings).
func _fall_gravity_mult(falling: bool = false) -> float:
	if (velocity.y >= 0.0 and not falling) or air_grace_t > 0.0:
		return 1.0
	return maxf(0.1, float((_mv.get("jump", {}) as Dictionary).get("fall_gravity_mult", 1.0)))


## After the move, for a body that stood on the floor: a kerb, sill or low prop it walked into is stepped onto, and
## a short drop it walked off is stepped down (no fall). The body moves at once; the eye follows eased
## (_view_off). Bots keep the plain slide unless movement.json step.bots is on.
func _step_assist(wish: Vector3, pre_h: Vector3) -> void:
	var S: Dictionary = _mv.get("step", {})
	var max_h: float = float(S.get("max_h", 0.4))
	if max_h <= 0.0 or ((is_bot or bot_driven) and not bool(S.get("bots", false))):
		return
	var want: Vector3 = wish.normalized() if wish.length_squared() > 0.01 else (_slide_dir if sliding else Vector3.ZERO)
	var from: Vector3 = global_position
	var to: Vector3 = Vector3.INF
	# (the body stood on the floor when the tick began: a stair nose it rode up can lift it off the floor in the same
	# move that runs it into the next riser; that is still a step up, T-291)
	if is_on_wall() and want != Vector3.ZERO and (is_on_floor() or t291_steps):
		to = step_up_spot(want, max_h, float(S.get("min_facing", 0.5)))
	if not to.is_finite() and not is_on_floor() and velocity.y <= 0.0 and pre_h.length_squared() > 0.09:
		to = step_down_spot(pre_h.normalized(), max_h)
	if not to.is_finite():
		return
	global_position = to
	_view_off = (_view_off + from - to).limit_length(float(S.get("view_max", 0.6)))
	_step_hold = clampf(Vector2(to.x - from.x, to.z - from.z).length() / maxf(1.0, pre_h.length()), 0.0, 0.2)
	# settle: the floor state is this spot's (no landing, no fall), the walk keeps its speed
	var stick: float = float(_ctl().get("floor_stick_speed", 0.5))
	velocity = Vector3(0.0, -stick, 0.0)
	move_and_slide()
	velocity = Vector3(pre_h.x, -stick, pre_h.z)


## Where a step up over what the last move hit would put the feet, or Vector3.INF: something low (up to max_h)
## met within min_facing of head on, with head room, room on top and a floor there. Never onto a body (zombies,
## teammates), a barricade, a door or a no_mantle collider.
func step_up_spot(want: Vector3, max_h: float, min_facing: float) -> Vector3:
	var cos_floor: float = cos(floor_max_angle)
	var into: Vector3 = Vector3.ZERO
	var edge: float = 0.0
	for i: int in get_slide_collision_count():
		var c: KinematicCollision3D = get_slide_collision(i)
		var n: Vector3 = c.get_normal()
		var flat: Vector3 = Vector3(-n.x, 0.0, -n.z)
		if n.y >= cos_floor - 0.01 or n.y < -0.01 or flat.length_squared() < 0.0001:
			continue
		flat = flat.normalized()
		if flat.dot(want) < min_facing or not _step_surface(c.get_collider()):
			continue
		into = flat
		edge = clampf((c.get_position() - global_position).dot(flat), 0.0, _capsule.radius)
		break
	if into == Vector3.ZERO and t291_steps and is_on_wall():
		# T-291: Jolt can report the riser a stair nose is pressed against only as the wall normal (met in its
		# recovery, not in the slide's motion), with no slide collision for it: walk into that instead. On a sphere
		# the contact sits the normal's flat part times the radius out from the middle.
		var wn: Vector3 = get_wall_normal()
		var wf: Vector3 = Vector3(-wn.x, 0.0, -wn.z)
		if wn.y < cos_floor - 0.01 and wn.y >= -0.01 and wf.length_squared() > 0.0001:
			var kc: KinematicCollision3D = KinematicCollision3D.new()
			if wf.normalized().dot(want) >= min_facing and test_move(global_transform, wf.normalized() * 0.05, kc) and _step_surface(kc.get_collider()):
				into = wf.normalized()
				edge = clampf(_capsule.radius * wf.length() / wn.length(), 0.0, _capsule.radius)
	if into == Vector3.ZERO:
		return Vector3.INF
	var t: Transform3D = global_transform
	if test_move(t, Vector3.UP * max_h):
		return Vector3.INF                          # no head room
	t.origin += Vector3.UP * max_h
	var fwd: Vector3 = into * (edge + 0.05)         # the capsule's middle just past the edge: it lands flat on top
	if test_move(t, fwd):
		return Vector3.INF                          # a wall, not a step
	t.origin += fwd
	var down: KinematicCollision3D = KinematicCollision3D.new()
	if not test_move(t, Vector3.DOWN * max_h, down) or not _step_surface(down.get_collider()):
		return Vector3.INF
	if not t291_steps and down.get_normal().y < cos_floor:
		return Vector3.INF
	if t291_steps and down.get_normal().y < minf(0.99, cos_floor + STEP_NOSE_MARGIN):
		# T-291. Stairs whose tread is shorter than the capsule is wide (0.18 x 0.30): set down just past this step's
		# edge, the capsule's round bottom meets the NEXT step's nose first, at an angle right on the floor limit
		# (45.6 deg exact; Godot Physics reports that, 0.4 deg inside the 46 limit; Jolt rounds box edges by its
		# collision margin and reports 46.3, outside it, so it refused every step). Under the round of the capsule
		# the contact turns flatter the nearer the middle comes to the nose: move on by just enough that it reads as
		# floor with STEP_NOSE_MARGIN to spare and set down again, on either engine. A slope stays steep and is
		# refused; a nose that was already floor keeps the first spot if the second try finds nothing better.
		var over: Array = _over_nose(t, down, into, cos_floor, max_h)
		if not over.is_empty():
			t = over[0]
			down = over[1]
		elif down.get_normal().y < cos_floor:
			return Vector3.INF
	var land: Vector3 = t.origin + down.get_travel()
	if land.y - global_position.y < -0.02:
		return Vector3.INF                          # (level is fine: a seam between two floor pieces that snagged the capsule)
	return land


## T-291: the capsule set down at `t` + down's travel rests on a stair nose ahead (`down`); moved on by
## _nose_advance until that nose reads as floor. Two ways: at the raised height along `into` and set down again (the
## plain case), or, when the step above blocks that, rolled over the nose along its tangent from where it rests
## (steep stairs; Jolt's rounded box edges). Returns [raised transform, its down collision] or [] when neither holds.
func _over_nose(t: Transform3D, down: KinematicCollision3D, into: Vector3, cos_floor: float, max_h: float) -> Array:
	var n: Vector3 = down.get_normal()
	var more: float = _nose_advance(n, into, cos_floor)
	if more <= 0.0:
		return []
	var t2: Transform3D = t
	t2.origin += into * more
	var down2: KinematicCollision3D = KinematicCollision3D.new()
	if not test_move(t, into * more) and test_move(t2, Vector3.DOWN * max_h, down2) 			and down2.get_normal().y >= cos_floor and _step_surface(down2.get_collider()):
		return [t2, down2]
	var rest: Transform3D = t
	rest.origin += down.get_travel()
	var along: Vector3 = (into - n * into.dot(n)).normalized()
	var d: Vector3 = along * (more / maxf(0.2, along.dot(into)))
	if test_move(rest, d):
		return []
	rest.origin += d
	var down3: KinematicCollision3D = KinematicCollision3D.new()
	if test_move(rest, Vector3.DOWN * 0.1, down3) and down3.get_normal().y >= cos_floor and _step_surface(down3.get_collider()):
		return [rest, down3]
	return []


## How much farther along `into` the capsule must go for an edge met ahead of its middle, under its round bottom,
## to read as floor with STEP_NOSE_MARGIN to spare (T-291), or 0 when the contact is not an edge ahead (behind or
## to the side, or already flat) or more than STEP_NOSE_MAX away. For a sphere of radius r on an edge the contact
## normal's flat part is the middle's distance to the edge over r.
func _nose_advance(n: Vector3, into: Vector3, cos_floor: float) -> float:
	var flat: Vector3 = Vector3(n.x, 0.0, n.z)
	if n.y <= 0.0 or flat.length_squared() < 0.0001 or flat.normalized().dot(into) > -0.7:
		return 0.0
	var want_y: float = minf(0.99, cos_floor + STEP_NOSE_MARGIN)
	var more: float = _capsule.radius * (flat.length() / n.length() - sqrt(1.0 - want_y * want_y))
	return more if more > 0.0 and more <= STEP_NOSE_MAX else 0.0


## Where a step down off the edge the feet just left would put them (at most max_h lower), or Vector3.INF. The
## capsule hangs on the edge for its last centimetres, so the spot is looked for a little ahead too.
func step_down_spot(dir: Vector3, max_h: float) -> Vector3:
	var cos_floor: float = cos(floor_max_angle)
	var down: KinematicCollision3D = KinematicCollision3D.new()
	for f: float in [0.0, 0.06, 0.12]:
		var t: Transform3D = global_transform
		if f > 0.0:
			if test_move(t, dir * f):
				break
			t.origin += dir * f
		if test_move(t, Vector3.DOWN * (max_h + 0.05), down) and down.get_normal().y >= cos_floor and _step_surface(down.get_collider()):
			var land: Vector3 = t.origin + down.get_travel()
			if global_position.y - land.y > 0.01:
				return land
	return Vector3.INF


## The eye's offset after a step runs out: sideways and forward at the walking speed (so the eye keeps the pace
## while the body waits out _step_hold), in height at step.view_rate (exponential).
func _ease_view_off(delta: float) -> void:
	if _view_off == Vector3.ZERO:
		return
	var flat: Vector3 = Vector3(_view_off.x, 0.0, _view_off.z).move_toward(Vector3.ZERO, maxf(1.0, horizontal_speed()) * delta)
	var y: float = _view_off.y * exp(-float((_mv.get("step", {}) as Dictionary).get("view_rate", 11.0)) * delta)
	_view_off = Vector3(flat.x, y if absf(y) > 0.002 else 0.0, flat.z)


## May the step assist use this collider? The world only.
func _step_surface(col: Object) -> bool:
	return col is Node and not (col is CharacterBody3D or col is RigidBody3D) and not _no_mantle(col)


## 1 on the tick path. With smooth motion the camera runs at the render rate: the frame's place between the last
## two physics ticks, for the tick values it reads (eye height, step phase, slide blend).
func _view_frac() -> float:
	if smooth_view and _view_live and not Engine.is_in_physics_frame():
		return clampf(Engine.get_physics_interpolation_fraction(), 0.0, 0.999)
	return 1.0


# ---------------------------------------------------------------- mantle / vault

## Tries to start a mantle or vault over what is in front (movement.json "mantle"). Returns true if one started.
func _try_mantle(auto: bool = false) -> bool:
	if BodyShield.holding(self):
		return false   # T-355: a body in the arm: no mantle
	var plan: Dictionary = probe_mantle(auto)
	if plan.is_empty():
		return false
	var M: Dictionary = _mv.get("mantle", {})
	var run_up: float = maxf(horizontal_speed(), _run_speed)   # (the rail already stopped the body last tick)
	var fast: bool = sprinting or run_up > float(_cfg["walk_speed"]) + 0.5
	# T-292: a climb above max_h takes longer (climb_extra_s per metre over it); a vault at speed is quicker and keeps
	# the speed (speed_vault_*), so a run over rails and crates flows
	_mantle_dur = maxf(0.1, float(M.get("seconds", 0.4)))
	var rise: float = float(plan["top"]) - float(plan.get("ref_y", global_position.y))
	_mantle_dur += maxf(0.0, rise - float(M.get("max_h", 1.3))) * float(M.get("climb_extra_s", 0.35))
	var speed_vault: bool = bool(plan["vault"]) and fast and _pk_on()
	if speed_vault:
		_mantle_dur *= float(M.get("speed_vault_time_mult", 0.75))
	if wallrunning:
		_end_wallrun(false)   # off the wall onto the ledge
	_mantle_buffer = 0.0
	_cancel_dive()   # T-351 (the movement code never mantles out of a dive; a tool's forced mantle still clears it)
	mantling = true
	mantles += 1
	sprinting = false
	crouching = false
	_mantle_t = 0.0
	_mantle_from = global_position
	_mantle_pts = plan["points"]
	_mantle_vault = bool(plan["vault"])
	_mantle_rise_end = float(M.get("perk_rise_frac", 0.55)) if bool(plan.get("tall", false)) else 0.4
	var fwd: Vector3 = plan["dir"]
	_mantle_exit = fwd * maxf(float(M.get("exit_speed", 3.2)), minf(horizontal_speed(), float(_cfg["walk_speed"])))
	if speed_vault:
		_mantle_exit = fwd * maxf(_mantle_exit.length(), run_up * float(M.get("speed_vault_keep", 0.95)))
	velocity = Vector3.ZERO
	weapons.on_landed(3.5)                 # the gun dips as the hands go to the ledge
	_shake = maxf(_shake, 0.06)
	_footstep(-4.0)
	return true


## Where a mantle / vault in front would go, or {} if there is none. Thin obstacles (the far side drops back down
## within vault_depth) are vaulted, deeper ones climbed onto. The path (rise, across, drop) is swept with a
## crouched capsule so it can never end inside geometry; barricade windows, doors, no_mantle colliders, spots off
## the navmesh, outside every zone or in a closed zone, and anything without a floor under it are refused.
## Returns {"points": [rise, across, land], "vault": bool, "dir": Vector3, "top": float}.
func probe_mantle(auto: bool = false) -> Dictionary:
	var M: Dictionary = _mv.get("mantle", {})
	var human: bool = _pk_on()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var fwd: Vector3 = -global_basis.z
	fwd.y = 0.0
	if fwd.length_squared() < 0.01:
		return {}
	fwd = fwd.normalized()
	var feet: Vector3 = global_position
	var ref_y: float = feet.y if is_on_floor() else minf(feet.y, _floor_y)   # airborne: still measured from the floor
	var radius: float = _capsule.radius
	var block_mask: int = MASK_MOVE & ~(1 << 2)      # world, barricades, doors (zombies are checked by the sweep)
	var hit: Dictionary = {}
	var heights: Array = [0.35, 0.7, 1.05, 1.25]
	if human and not auto:
		heights.append_array(M.get("climb_probe_heights", [1.5, 1.75, 1.95]) as Array)   # T-292: the higher climb
	# T-294: Marathon Malt / Skyhook Sekt climb walls and fences (climb_max_h, the higher of the two)
	var base_climb: float = float(M.get("climb_max_h", 2.0))
	var perk_h: float = perk_climb_h() if human and not auto else 0.0
	if perk_h > base_climb:
		for ph: Variant in (M.get("perk_probe_heights", [2.25, 2.6, 2.95, 3.3]) as Array):
			if float(ph) < perk_h:
				heights.append(float(ph))
	for h: float in heights:
		# measured from the floor you left, so a ledge is still found on the way up a jump
		var from: Vector3 = Vector3(feet.x, ref_y + h, feet.z)
		if from.y < feet.y + 0.05:
			continue
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + fwd * (radius + float(M.get("reach", 0.75))), block_mask, [get_rid()])
		hit = space.intersect_ray(q)
		if not hit.is_empty():
			break
	if hit.is_empty() or _no_mantle(hit["collider"] as Object):
		return {}
	var n: Vector3 = hit["normal"]
	if absf(n.y) > 0.4:
		return {}                                   # a ramp or step face, not a wall
	var into: Vector3 = Vector3(-n.x, 0.0, -n.z).normalized()
	if into.dot(fwd) < 0.6:
		return {}                                   # too glancing
	var face: Vector3 = hit["position"]
	var min_h: float = float(M.get("min_h", 0.5))
	var max_h: float = float(M.get("max_h", 1.3))
	if human:
		max_h = float(M.get("auto_vault_max_h", 1.15)) if auto else maxf(max_h, float(M.get("climb_max_h", max_h)))
	if perk_h > max_h:
		if _edge_only_wall(space, Vector3(feet.x, ref_y + 0.35, feet.z), fwd, radius + float(M.get("reach", 0.75)) + 0.3, [get_rid()]):
			return {}                               # T-294: the map's own edge (a boundary fence) is never climbed
		max_h = perk_h
	# the top, 0.18 m in from the face; T-294: a perk climb also looks closer in, so a fence thinner than that has a top
	var offsets: Array = [0.18]
	if perk_h > 0.0:
		offsets.append_array(M.get("perk_thin_samples", [0.08, 0.03]) as Array)
	var top_y: float = NAN
	for off: Variant in offsets:
		var tp: Vector3 = face + into * float(off)
		var q2: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(tp.x, ref_y + max_h + 0.5, tp.z), Vector3(tp.x, ref_y + min_h - 0.2, tp.z), block_mask, [get_rid()])
		var top: Dictionary = space.intersect_ray(q2)
		if top.is_empty() or (top["normal"] as Vector3).y < 0.7 or _no_mantle(top["collider"] as Object):
			continue
		var ty: float = (top["position"] as Vector3).y
		if ty - ref_y < min_h or ty - ref_y > max_h or ty < feet.y + 0.1:
			continue
		top_y = ty
		break
	if is_nan(top_y):
		return {}
	# vault or climb: does the top end within vault_depth (the far side drops back toward the floor)?
	var vault: bool = false
	var land: Vector3 = Vector3.ZERO
	var depth: float = float(M.get("vault_depth", 0.9))
	var d: float = 0.3
	while d <= depth + 0.001:
		var p: Vector3 = face + into * d
		var qd: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(p.x, top_y + 0.3, p.z), Vector3(p.x, top_y - 0.35, p.z), block_mask, [get_rid()])
		if space.intersect_ray(qd).is_empty():
			vault = true
			land = face + into * (d + radius + 0.08)
			break
		d += 0.15
	if auto and not vault:
		return {}                                   # a run only carries you over thin things, never up onto a ledge
	if vault:
		var ql: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(Vector3(land.x, top_y + 0.3, land.z), Vector3(land.x, ref_y - 1.6, land.z), block_mask, [get_rid()])
		var lh: Dictionary = space.intersect_ray(ql)
		if lh.is_empty() or (lh["normal"] as Vector3).y < 0.7:
			return {}                               # nothing to land on (a drop off the map)
		land.y = (lh["position"] as Vector3).y
	else:
		land = face + into * (radius + 0.12)
		land.y = top_y
	var rise: Vector3 = Vector3(feet.x, top_y + 0.04, feet.z)
	var across: Vector3 = Vector3(land.x, top_y + 0.04, land.z)
	land.y += 0.02
	# the path, swept with a crouched capsule a hair slimmer than ours, and the end spot itself
	for seg: Array in [[feet + Vector3.UP * 0.04, rise], [rise, across], [across, land]]:
		if not _sweep_clear(seg[0] as Vector3, seg[1] as Vector3, radius - 0.02):
			return {}
	if not _spot_clear(land, radius):
		return {}
	if not _mantle_spot_allowed(feet, land, float(M.get("nav_tolerance", 1.2)), float(M.get("barricade_clear", 1.6))):
		return {}
	return {"points": PackedVector3Array([rise, across, land]), "vault": vault, "dir": into, "top": top_y, "ref_y": ref_y,
		"tall": top_y - ref_y > base_climb + 0.01}


## T-294: the climb height a movement perk gives this player (0 without one): the highest climb_max_h they hold.
func perk_climb_h() -> float:
	return PerkManager.stat_max(player_id, "climb_max_h", 0.0)


## T-294: what stands in front at knee height is only the map's edge (layer 11, no world layer): a boundary fence or
## the invisible edge wall. The yards' fences are world up to their rails and edge above, so they are climbable.
static func _edge_only_wall(space: PhysicsDirectSpaceState3D, from: Vector3, fwd: Vector3, reach: float, exclude: Array[RID] = []) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + fwd * reach, 1 | (1 << 10), exclude)
	var hit: Dictionary = space.intersect_ray(q)
	if hit.is_empty():
		return false
	var co: CollisionObject3D = hit["collider"] as CollisionObject3D
	return co != null and (co.collision_layer & (1 << 10)) != 0 and (co.collision_layer & 1) == 0


func _no_mantle(col: Object) -> bool:
	var n: Node = col as Node
	if n == null:
		return true
	if n is CollisionObject3D and ((n as CollisionObject3D).collision_layer & (Barricade.LAYER_BARRICADE | (1 << 8))) != 0:
		return true                                 # zombie windows and doors are never exits
	for m: Node in [n, n.get_parent()]:
		if m != null and (m.has_meta("no_mantle") or m is Barricade or m is BuyDoor):
			return true
	return false


## A crouched capsule (feet at `a`) moved to `b` hits nothing that blocks the player (zombies included).
func _sweep_clear(a: Vector3, b: Vector3, r: float) -> bool:
	if a.distance_squared_to(b) < 0.0001:
		return true
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = r
	shape.height = CROUCH_HEIGHT
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = MASK_MOVE
	q.exclude = [get_rid()]
	q.transform = Transform3D(Basis(), a + Vector3.UP * (CROUCH_HEIGHT * 0.5))
	q.motion = b - a
	var res: PackedFloat32Array = get_world_3d().direct_space_state.cast_motion(q)
	return res.size() >= 1 and res[0] >= 0.999


## Room for a crouched capsule standing at `p`.
func _spot_clear(p: Vector3, r: float) -> bool:
	var shape: CapsuleShape3D = CapsuleShape3D.new()
	shape.radius = r
	shape.height = CROUCH_HEIGHT
	var q: PhysicsShapeQueryParameters3D = PhysicsShapeQueryParameters3D.new()
	q.shape = shape
	q.collision_mask = MASK_MOVE
	q.exclude = [get_rid()]
	q.transform = Transform3D(Basis(), p + Vector3.UP * (CROUCH_HEIGHT * 0.5 + 0.03))
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()


## Keeps mantles inside the playable map: the landing must be on the navmesh (when the map has one), inside a
## zone volume that is open (or the one you are in), and well clear of every barricade window.
func _mantle_spot_allowed(from: Vector3, land: Vector3, nav_tol: float, bar_clear: float) -> bool:
	for b: Node in get_tree().get_nodes_in_group(&"barricades"):
		var b3: Node3D = b as Node3D
		if b3 == null:
			continue
		var bp: Vector3 = b3.global_position
		if Vector2(bp.x - land.x, bp.z - land.z).length() < bar_clear or Vector2(bp.x - from.x, bp.z - from.z).length() < bar_clear * 0.75:
			return false
	var map_rid: RID = get_world_3d().navigation_map
	if map_rid.is_valid() and not NavigationServer3D.map_get_regions(map_rid).is_empty():
		var closest: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, land)
		if Vector2(closest.x - land.x, closest.z - land.z).length() > nav_tol or absf(closest.y - land.y) > 1.0:
			return false
	if get_tree().get_first_node_in_group(&"zone_volumes") != null:
		var here: StringName = ZoneVolume.zone_at(get_tree(), from + Vector3.UP * 0.2)
		var there: StringName = ZoneVolume.zone_at(get_tree(), land + Vector3.UP * 0.2)
		if there == &"" and here != &"":
			return false
		if there != here and there != &"" and not GameState.is_zone_open(there):
			return false
	return true


## 0.4 s scripted move along the planned path (rise, across, drop); the camera and gun dip with it. Ends with a
## little forward speed so a vault flows into the run.
func _tick_mantle(delta: float) -> void:
	var dur: float = maxf(0.1, _mantle_dur)
	_mantle_t += delta
	var k: float = clampf(_mantle_t / dur, 0.0, 1.0)
	var pos: Vector3
	var rise_end: float = _mantle_rise_end
	var across_end: float = (0.8 if _mantle_vault else 1.0) if rise_end < 0.79 else 1.0
	if k < rise_end:
		var a: float = smoothstep(0.0, 1.0, k / rise_end)
		pos = _mantle_from.lerp(_mantle_pts[0], a)
		pos += (_mantle_pts[1] - _mantle_pts[0]) * 0.12 * a     # start drifting forward near the top
	elif k < across_end:
		var b: float = smoothstep(0.0, 1.0, (k - rise_end) / (across_end - rise_end))
		pos = (_mantle_pts[0] + (_mantle_pts[1] - _mantle_pts[0]) * 0.12).lerp(_mantle_pts[1], b)
	else:
		var c: float = (k - across_end) / maxf(0.01, 1.0 - across_end)
		pos = _mantle_pts[1].lerp(_mantle_pts[2], c * c)
	global_position = pos
	velocity = Vector3.ZERO
	_set_crouch_shape(true, delta)
	_slide_k = move_toward(_slide_k, 0.0, delta * 5.0)
	if k >= 1.0:
		mantling = false
		global_position = _mantle_pts[2]
		velocity = _mantle_exit
		_air_cap = _mantle_exit.length()
		_was_on_floor = false
		move_and_slide()                           # settle onto the floor; resolves any hairline contact
		_on_landed(3.0 if _mantle_vault else 1.5)


## 0 -> 1 -> 0 over a mantle (camera roll / gun dip for the holder and the camera).
func mantle_k() -> float:
	if not mantling:
		return 0.0
	return sin(clampf(_mantle_t / maxf(0.1, _mantle_dur), 0.0, 1.0) * PI)


# ---------------------------------------------------------------- parkour (T-292)
# The owner (2026-11-29): "improve the movement make it more parkour like make mantleing and wall jumping a thing ...
# i want the player to be able to feel like they can trick shot". Humans only (bots keep the movement their paths
# were tuned on). Wall run: in the air, moving forward at wallrun_min_speed or more alongside a tall wall (not into
# it), at least wallrun_min_height off the floor you left; gravity is low at first and returns over wallrun_max_s; the
# gun stays up (no sprint), the view rolls away from the wall. Wall jump: jump in the air beside a wall (or on a wall
# run) kicks out along its normal, keeps the speed along the wall, and steers toward the stick; walljumps per airtime,
# never twice in a row off the same stretch of wall (same_wall_m), so one wall cannot be climbed. A chain landing (after
# a wall run / wall jump / slide-jump / zip line drop) in a shut zone, outside every zone, or far above the navmesh
# (nav_guard_dy) puts you back on the last floor you stood on in an open zone: paid doors and roofs stay out of reach.

func _pk() -> Dictionary:
	return _mv.get("parkour", {})


## Parkour is on for this body: a local human (not a squad bot or the player-bot mode) with movement.json parkour on.
func _pk_on() -> bool:
	if not pk_test and (not is_local or is_bot or bot_driven):
		return false
	var P: Dictionary = _pk()
	return not P.is_empty() and bool(P.get("enabled", true))


## The chain moves (wall run, wall jump, slide-jump, a zip line drop) open a trick window that lasts while airborne.
func pk_mark_chain() -> void:
	_pk_chain = true
	_pk_chain_t = 0.0


func _pk_tick(delta: float, input: Vector2, _wish: Vector3, on_floor: bool) -> void:
	var P: Dictionary = _pk()
	_slide_queued = maxf(0.0, _slide_queued - delta)
	if _pk_chain:
		_pk_chain_t += delta
	_trick_tick(delta)
	if on_floor:
		if wallrunning:
			_end_wallrun(false)
		return
	if wallrunning:
		_wr_t += delta
		var w: Dictionary = wall_probe(-_wr_n)
		var stay: bool = not w.is_empty() and (w["n"] as Vector3).dot(_wr_n) > 0.8
		if stay:
			_wr_n = w["n"]
		if not stay or _wr_t >= float(P.get("wallrun_max_s", 1.1)) or input.y > float(_ctl().get("wallrun_keep_stick", -0.2)) or is_on_ceiling() \
				or horizontal_speed() < float(P.get("wallrun_min_speed", 4.2)) * 0.6:
			_end_wallrun(true)
	else:
		_try_wallrun_start(input)


## A tall wall `dir` of the body within reach: {"n": its horizontal normal, "p": the hit} or {}. Two rays (waist and
## head height) must both find it, so rails, crates and sills are never run on; world geometry only (no zombies,
## barricades, doors or the map's invisible edge), nothing with the no_mantle / no_wallrun meta.
func wall_probe(dir: Vector3, reach_m: float = -1.0) -> Dictionary:
	dir.y = 0.0
	if dir.length_squared() < 0.01:
		return {}
	dir = dir.normalized()
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var reach: float = _capsule.radius + (reach_m if reach_m >= 0.0 else float(_pk().get("wall_reach", 0.45)))   # (the knife's own reach for the grip)
	var out: Dictionary = {}
	for h: float in [0.8, 1.5]:
		var from: Vector3 = global_position + Vector3.UP * h
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + dir * reach, 1, [get_rid()])
		var hit: Dictionary = space.intersect_ray(q)
		if hit.is_empty():
			return {}
		var n: Vector3 = hit["normal"]
		if absf(n.y) > 0.3 or _no_mantle(hit["collider"] as Object):
			return {}
		var c: Node = hit["collider"] as Node
		if c != null and (c.has_meta("no_wallrun") or (c.get_parent() != null and c.get_parent().has_meta("no_wallrun"))):
			return {}
		if out.is_empty():
			out = {"n": Vector3(n.x, 0.0, n.z).normalized(), "p": hit["position"], "c": hit["collider"]}
	return out


# ---------------------------------------------------------------- the Bowie in a wall (the owner, 2026-12-19)
# "if they have the Bowie knife, they can use it to stick onto the wall, or stick and go up another couple feet, so
# they can use it as a leverage thing." With the knife key held (WeaponHolder.knife_out) and a knife that grips
# (movement.json knife_hold.grip_weapons) a human in the air facing a tall wall drives the blade in and hangs from it;
# Jump hauls the body up haul_m (a ledge on the way is climbed like on any jump), the stick back with Jump kicks off
# the wall. Every number is movement.json knife_hold; the walls are the wall run's (wall_probe), and a landing after a
# grip is a parkour chain landing (pk_illegal_landing puts you back out of a shut zone).

func _knife_hold() -> Dictionary:
	return WeaponHolder.knife_hold_cfg()


## This body may grip now: a parkour human, the gripping knife out in the hand, nothing else carrying the body.
func knife_grip_ready() -> bool:
	if not _pk_on() or weapons == null or not weapons.knife_out or not weapons.knife_grips():
		return false
	if not bool(_knife_hold().get("enabled", true)):
		return false
	return not (sliding or prone or diving or mantling or _getup_t > 0.0 or carry != null or is_pushed() or BodyShield.holding(self))


## Once a movement tick. True while the blade has the body (hanging, or the tick of a haul): the caller moves nothing.
func _knife_grip_tick(delta: float, input: Vector2, on_floor: bool, jump_pressed: bool) -> bool:
	haul_t = maxf(0.0, haul_t - delta)
	_grip_cd = maxf(0.0, _grip_cd - delta)
	var H: Dictionary = _knife_hold()
	if on_floor:
		_grip_release()
		_grips_left = int(H.get("grips", 2))
		return false
	if wall_grip:
		return _grip_hang(delta, input, jump_pressed, H)
	return _try_grip(H)


## In the air, the knife out, a tall wall ahead within the knife's reach: the blade goes in.
func _try_grip(H: Dictionary) -> bool:
	if _grips_left <= 0 or _grip_cd > 0.0 or not knife_grip_ready() or is_on_ceiling():
		return false
	if global_position.y - _floor_y < float(H.get("grip_min_height", 0.35)):
		return false
	var fwd: Vector3 = -global_basis.z
	var w: Dictionary = wall_probe(fwd, float(H.get("grip_reach", 0.6)))
	if w.is_empty() or (w["n"] as Vector3).dot(fwd) > -0.5:
		return false   # no wall, or a wall met at a glance: that is the wall run's
	_grips_left -= 1
	wall_grip = true
	wall_grips += 1
	_grip_t = 0.0
	_grip_n = w["n"]
	if wallrunning:
		_end_wallrun(false)
	sprinting = false
	velocity = Vector3.ZERO
	_fall_top_y = global_position.y   # the fall is caught here: its damage starts again from the blade
	pk_mark_chain()
	var at: Vector3 = w["p"] as Vector3 + Vector3.UP * 0.25
	Effects.impact(at, _grip_n, "", w.get("c") as Object)   # the notch the blade leaves, and its dust
	Effects.dust_puff(at + _grip_n * 0.05, "stone", 4)
	AudioDirector.play_3d(str(H.get("sound_stick", "bowie_hit")), at, float(H.get("sound_stick_db", -5.0)), 0.08)
	if is_local and not is_bot:
		kick_camera(-float(H.get("cam_kick_deg", 1.8)), 0.0, 0.0, float(H.get("cam_recover", 9.0)), float(H.get("cam_shake", 0.12)), 0.0)
	weapons.on_landed(2.0)   # the arms take the weight
	knife_hint("grip")
	return true


## On the blade: no fall for hang_s (its last share sliding down), Jump hauls up or (stick back) kicks off.
func _grip_hang(delta: float, input: Vector2, jump_pressed: bool, H: Dictionary) -> bool:
	_grip_t += delta
	var hang: float = maxf(0.1, float(H.get("hang_s", 2.6)))
	if not knife_grip_ready() or _grip_t >= hang or wall_probe(-_grip_n, float(H.get("grip_reach", 0.6)) + 0.2).is_empty():
		_grip_release()
		return false
	if jump_pressed:
		var n: Vector3 = _grip_n
		_grip_release()
		if input.y > float(H.get("haul_back_stick", 0.3)):
			return false   # pulled back: the wall jump below takes this press
		# the haul: up a couple of feet off the blade, leaning into the wall so a ledge is caught on the way
		var up: float = sqrt(2.0 * GameState.g_player() * maxf(0.05, float(H.get("haul_m", 0.75))))
		var into: Vector3 = -n * float(H.get("haul_forward", 1.4))
		velocity = Vector3(into.x, up, into.z)
		_air_cap = maxf(_air_cap, into.length())
		haul_t = float(H.get("haul_pose_s", 0.35))
		wall_hauls += 1
		_jump_buf = 0.0
		_mantle_air = true
		pk_mark_chain()
		weapons.on_jump()
		AudioDirector.play_3d(str(H.get("sound_haul", "dive_grunt")), global_position + Vector3.UP * 1.4, float(H.get("sound_haul_db", -7.0)), 0.1)
		GLBus.player_jumped.emit(player_id, global_position)
		return true   # (this tick is the haul's: no wall jump, no air hop on the same press)
	sprinting = false
	_run_speed = 0.0
	var slip_at: float = hang * clampf(float(H.get("slip_from", 0.65)), 0.0, 1.0)
	velocity = Vector3.ZERO
	if _grip_t > slip_at:
		if _grip_t - delta <= slip_at:
			AudioDirector.play_3d(str(H.get("sound_slip", "cloth_sprint_stop")), global_position + Vector3.UP * 1.4, float(H.get("sound_slip_db", -6.0)), 0.1)
		velocity.y = -float(H.get("slip_speed", 0.5))   # the grip is going: sliding down the wall
		move_and_slide()
		velocity = Vector3.ZERO
	_fall_top_y = global_position.y
	return true


## Off the blade (a drop, a haul, the floor, a climb). A wall just left is not gripped again for grip_cooldown_s.
func _grip_release() -> void:
	if not wall_grip:
		return
	wall_grip = false
	_grip_cd = float(_knife_hold().get("grip_cooldown_s", 0.3))


## WeaponHolder: the knife went away (the key let go, the hands taken): nothing holds the body on the wall.
func knife_put_away() -> void:
	_grip_release()


## The how-to on the local human's screen, each once a match: "bought" when the gripping knife comes into the hand,
## "grip" the first time it bites (movement.json knife_hold.hints, with the keys bound now).
func knife_hint(which: String) -> void:
	if not is_local or is_bot or bot_driven or _knife_hints.has(which) or not is_inside_tree():
		return
	var text: String = str((_knife_hold().get("hints", {}) as Dictionary).get(which, ""))
	var hud: Hud = _rocket_hud()
	if text == "" or hud == null:
		return
	_knife_hints[which] = true
	hud.show_banner(text.replace("{knife}", GLSettings.action_label(&"melee")).replace("{jump}", GLSettings.action_label(&"jump")),
		float(_knife_hold().get("hint_seconds", 4.5)))


func _same_wall(n: Vector3, p: Vector3) -> bool:
	if not _wall_last_p.is_finite():
		return false
	return n.dot(_wall_last_n) > 0.85 and Vector2(p.x - _wall_last_p.x, p.z - _wall_last_p.z).length() < float(_pk().get("same_wall_m", 2.5))


func _try_wallrun_start(input: Vector2) -> void:
	var P: Dictionary = _pk()
	if input.y > float(_ctl().get("forward_stick", -0.3)) or sliding or prone or crouching or mantling or carry != null or _lunge_t > 0.0 or is_pushed() 			or diving or _getup_t > 0.0:
		return   # (T-351: never out of a dive)
	var hv: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	if hv.length() < float(P.get("wallrun_min_speed", 4.2)):
		return
	if global_position.y - _floor_y < float(P.get("wallrun_min_height", 0.25)):
		return
	var dir: Vector3 = hv.normalized()
	var side: Vector3 = dir.cross(Vector3.UP)
	for s: Vector3 in [side, -side]:
		var w: Dictionary = wall_probe(s)
		if w.is_empty():
			continue
		var n: Vector3 = w["n"]
		if absf(n.dot(dir)) > 0.55 or _same_wall(n, w["p"]):
			continue   # running into it, not along it; or the wall just left
		_start_wallrun(n, hv)
		return


func _start_wallrun(n: Vector3, hv: Vector3) -> void:
	var P: Dictionary = _pk()
	wallrunning = true
	wall_runs += 1
	_wr_t = 0.0
	_wr_n = n
	sprinting = false            # the gun comes up: shoot off the wall
	velocity.y = maxf(velocity.y * 0.5, float(P.get("wallrun_entry_lift", 1.0)))
	_air_cap = maxf(_air_cap, maxf(hv.length(), float(P.get("wallrun_speed", 7.4))))
	_walljumps_left = maxi(_walljumps_left, 1)   # a wall run can always be jumped off
	pk_mark_chain()
	_footstep(-4.0)
	weapons.on_landed(1.5)


func _end_wallrun(detach: bool) -> void:
	if not wallrunning:
		return
	wallrunning = false
	_wall_last_n = _wr_n
	_wall_last_p = global_position
	if detach:
		var push: Vector3 = _wr_n * float(_pk().get("wallrun_detach_push", 1.0))
		velocity.x += push.x
		velocity.z += push.z


## On a wall run the speed follows the wall at wallrun_speed or better (never past the run-up's cap), held lightly
## against it so move_and_slide keeps the contact round gentle bends.
func _wallrun_horizontal(h: Vector3) -> Vector3:
	var P: Dictionary = _pk()
	var t: Vector3 = h - _wr_n * h.dot(_wr_n)
	if t.length() < 0.1:
		return h
	var run: float = float(P.get("wallrun_speed", 7.4))
	var spd: float = minf(maxf(t.length(), run), maxf(run, _air_cap))
	return t.normalized() * spd - _wr_n * float(P.get("wallrun_stick", 0.6))


func _wallrun_gravity() -> float:
	if not wallrunning:
		return 1.0
	var P: Dictionary = _pk()
	var k: float = clampf(_wr_t / maxf(0.1, float(P.get("wallrun_max_s", 1.1))), 0.0, 1.0)
	return lerpf(float(P.get("wallrun_gravity_start", 0.12)), float(P.get("wallrun_gravity_end", 0.9)), k * k)


## Jump off a wall: on a wall run, or in the air with a wall within reach (walljumps per airtime, not the same wall
## twice running). The kick: walljump_push out along the normal, walljump_keep_along of the speed along the wall,
## walljump_steer toward the stick (never back into the wall), capped at walljump_max_speed; up at walljump_up_mult of
## a jump. Returns true when it jumped.
func _try_wall_jump(wish: Vector3) -> bool:
	var P: Dictionary = _pk()
	var n: Vector3
	var p: Vector3
	if wallrunning:
		n = _wr_n
		p = global_position
		_end_wallrun(false)
	else:
		if _walljumps_left <= 0 or mantling or carry != null:
			return false
		var hv0: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
		var dirs: Array[Vector3] = []
		if hv0.length() > 0.5:
			dirs.append(hv0.normalized())
		dirs.append_array([-global_basis.z, global_basis.z, global_basis.x, -global_basis.x])
		var best: Dictionary = {}
		var bd: float = INF
		for d: Vector3 in dirs:
			var w: Dictionary = wall_probe(d)
			if w.is_empty():
				continue
			var dd: float = (w["p"] as Vector3).distance_to(global_position + Vector3.UP * 0.8)
			if dd < bd:
				bd = dd
				best = w
		if best.is_empty():
			return false
		n = best["n"]
		p = best["p"]
		if _same_wall(n, p):
			return false
	_walljumps_left = maxi(0, _walljumps_left - 1)
	var hv: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
	var along: Vector3 = hv - n * hv.dot(n)
	var out: Vector3 = n * float(P.get("walljump_push", 4.8))
	if wish.length_squared() > 0.01:
		var wd: Vector3 = wish.normalized()
		if wd.dot(n) > -0.2:
			out += wd * float(P.get("walljump_steer", 1.6))
	var h: Vector3 = (along * float(P.get("walljump_keep_along", 0.9)) + out).limit_length(float(P.get("walljump_max_speed", 9.5)))
	velocity.x = h.x
	velocity.z = h.z
	velocity.y = float(_cfg["jump_velocity"]) * GameState.jump_mult() * float(P.get("walljump_up_mult", 1.05))
	_air_cap = maxf(_air_cap, h.length())
	_wall_last_n = n
	_wall_last_p = p
	wall_jumps += 1
	_jump_buf = 0.0
	_mantle_air = true            # a ledge on the way up is still caught
	pk_mark_chain()
	weapons.on_jump()
	_footstep(-2.0)
	_shake = maxf(_shake, 0.05)
	GLBus.player_jumped.emit(player_id, global_position)
	return true


## Every floor tick: the air budget comes back, and (every tenth tick) the spot is remembered if its zone is open.
func _pk_on_floor() -> void:
	_walljumps_left = int(_pk().get("walljumps", 2))
	_wall_last_p = Vector3.INF
	if wallrunning:
		_end_wallrun(false)
	if Engine.get_physics_frames() % 10 != 0 and _pk_legal_pos.is_finite():
		return
	if get_tree().get_first_node_in_group(&"zone_volumes") == null:
		_pk_legal_pos = global_position
		return
	var z: StringName = ZoneVolume.zone_at(get_tree(), global_position + Vector3.UP * 0.2)
	if z == &"" or GameState.is_zone_open(z):
		# (outside every zone: a zip line's tower deck, a ladder's top; stood on without a chain move, so it is legal)
		_pk_legal_pos = global_position
		_pk_legal_zone = z


## The landing tick: a chain landing in a forbidden spot goes back; a crouch pressed in the air at speed slides on.
func _pk_landed() -> void:
	if wallrunning:
		_end_wallrun(false)
	var chain: bool = _pk_chain
	_pk_chain = false
	if chain and pk_illegal_landing(global_position):
		global_position = _pk_legal_pos
		velocity = Vector3.ZERO
		_slide_queued = 0.0
		_shake = maxf(_shake, 0.1)
		return
	if _slide_queued > 0.0 and _slide_cd <= 0.0 and not sliding:
		var hv: Vector3 = Vector3(velocity.x, 0.0, velocity.z)
		if hv.length() >= float((_cfg.get("slide", {}) as Dictionary).get("min_sprint_speed", 4.0)):
			_start_slide(hv)
	_slide_queued = 0.0


## A chain landing at `at` that must not stand: a shut zone (not the one you left from), outside every zone when you
## came from one, or more than nav_guard_dy over the nearest navmesh (a roof, a tall stack).
func pk_illegal_landing(at: Vector3) -> bool:
	if not _pk_legal_pos.is_finite():
		return false
	if get_tree().get_first_node_in_group(&"zone_volumes") != null:
		var z: StringName = ZoneVolume.zone_at(get_tree(), at + Vector3.UP * 0.2)
		if z == &"" and _pk_legal_zone != &"":
			return true
		if z != &"" and z != _pk_legal_zone and not GameState.is_zone_open(z):
			return true
	var map_rid: RID = get_world_3d().navigation_map
	if map_rid.is_valid() and not NavigationServer3D.map_get_regions(map_rid).is_empty():
		var c: Vector3 = NavigationServer3D.map_get_closest_point(map_rid, at)
		var dy: float = float(_pk().get("nav_guard_dy", 1.8))
		if at.y - c.y > dy and at.y - _pk_legal_pos.y > dy:
			return true   # (high over the navmesh AND over where the chain began: a deck off the navmesh is no roof)
	return false


## Hip / airborne cone: in the air (movement.json air_spread_deg), most of it gone when aimed (air_spread_ads_mult),
## halved again on a wall run. A carried body keeps the old flat 4 degrees off the floor (the horse's own spread rides
## on top).
func air_spread_deg(ads: float) -> float:
	if is_on_floor():
		return 0.0
	if carry != null:
		return 4.0
	var k: float = lerpf(1.0, float(_mv.get("air_spread_ads_mult", 1.0)), clampf(ads, 0.0, 1.0))
	if wallrunning:
		k *= float(_pk().get("wallrun_spread_mult", 0.5))
	return float(_mv.get("air_spread_deg", 4.0)) * k


## What a kill by this player right now is worth as a trick (movement.json parkour.trick): [label, scrip] or ["", 0].
func trick_kind() -> Array:
	var T: Dictionary = _pk().get("trick", {})
	if T.is_empty() or not bool(T.get("enabled", true)):
		return ["", 0]
	if wallrunning:
		return ["WALL-RUN KILL", int(T.get("wallrun", 30))]
	if carry is ZipLine:
		return ["ZIP-LINE KILL", int(T.get("zip", 30))]
	if mantling:
		return ["VAULT KILL", int(T.get("vault", 20))]
	if not is_on_floor() and _pk_chain:
		return ["TRICK SHOT", int(T.get("air", 25))]
	if sliding:
		return ["SLIDE KILL", int(T.get("slide", 10))]
	return ["", 0]


func _on_enemy_killed_pk(_enemy_id: StringName, limb: StringName, _weapon_id: StringName, by_player: int) -> void:
	if by_player != player_id or not _pk_on():
		return
	var tk: Array = trick_kind()
	var amt: int = int(tk[1])
	if amt <= 0:
		return
	var label: String = str(tk[0])
	if limb == &"head":
		amt = roundi(float(amt) * float((_pk().get("trick", {}) as Dictionary).get("head_mult", 1.5)))
		label += " + HEADSHOT"
	trick_kills += 1
	_trick_pending += 1
	_trick_amount += amt
	_trick_label = label
	_trick_flush_t = 0.3
	if carry != null or mantling:
		_trick_tick(0.0)   # (the movement tick that pays it does not run while carried)


## Pays the trick kills gathered in the last 0.3 s as one slip ("+75  TRICK SHOT x3").
func _trick_tick(delta: float) -> void:
	if _trick_pending <= 0:
		return
	_trick_flush_t -= delta
	if _trick_flush_t > 0.0 and delta > 0.0:
		return
	var paid: int = 0
	if Net.is_client() and Net.session != null:
		Net.session.request_call(Net.session, &"net_by_trick", [_trick_amount])   # T-293: the host pays a guest's trick
		paid = _trick_amount
	else:
		paid = Economy.award(player_id, _trick_amount)
	var text: String = _trick_label + (" x%d" % _trick_pending if _trick_pending > 1 else "")
	GLBus.bonus_awarded.emit(player_id, &"trick", paid, text)
	AudioDirector.play_2d("perk_skyhook_hop", -10.0, 0.05)
	_trick_pending = 0
	_trick_amount = 0
	_trick_label = ""


## T-230: a ladder or a zip line takes the body. `by` sets global_position every physics frame until end_carry; the
## camera adds carry_head / carry_pitch / carry_roll / carry_fov meanwhile; fire, ADS, melee, interaction and the
## movement are off. The mouse stays the player's (the controller may clamp the yaw to the ladder).
func begin_carry(by: Node) -> void:
	_clear_sprinter()
	carry = by
	carry_no_weapons = false   # T-295 (the jet sets it after begin_carry)
	_cancel_dive()             # T-351: no dive or get-up under a carried body
	_view_off = Vector3.ZERO   # T-236: no eased step offset under a carried body
	_lunge_t = 0.0             # a lunge or a knockback in flight ends here (its clock only runs in _update_movement)
	carry_fire = false
	carry_spread = 0.0
	velocity = Vector3.ZERO
	sprinting = false
	sliding = false
	_sprint_toggled = false
	mantling = false
	wallrunning = false        # T-292
	_pk_chain = false          # T-293: a carry ends the chain (zip_release starts a new one)
	_slide_queued = 0.0
	interact_target = null
	prompt_text = ""
	interact_progress = 0.0
	_hold_t = 0.0
	_set_hold_node(null)
	_hold_locked = true   # the Use that started it is released before the next hold counts
	carry_head = Vector3.ZERO
	carry_pitch = 0.0
	carry_roll = 0.0
	carry_fov = 0.0
	carry_exposure = 1.0
	_reset_carry_view()


func end_carry(by: Node) -> void:
	if carry != null and is_instance_valid(carry) and carry != by:
		return
	if is_instance_valid(carry) and (carry is LadderClimb or carry is ZipLine) and is_alive():
		_enemy_grace_t = maxf(_enemy_grace_t, float(_cfg.get("dismount_grace_s", 1.25)))
	carry = null
	carry_no_weapons = false
	if not has_status(&"knockdown"):
		_lunge_t = 0.0   # a push taken in the saddle is not served on the way down (a knockdown's throw still is)
	carry_fire = false
	carry_spread = 0.0
	carry_head = Vector3.ZERO
	carry_pitch = 0.0
	carry_roll = 0.0
	carry_fov = 0.0
	carry_exposure = 1.0
	_reset_carry_view()
	if head != null:
		head.position.z = 0.0
	velocity = Vector3.ZERO
	_was_on_floor = false
	# Scene teardown can release a pilot after the player has left the tree.
	if is_inside_tree():
		_floor_y = global_position.y
	if weapons != null:
		weapons.set_hands(&"")


## T-292: let go of a zip line's bar mid-ride: the trolley's velocity becomes the body's; a ledge on the way is still
## caught, and the drop counts as a chain move (trick shots; a landing in a shut zone comes back).
func zip_release(v: Vector3) -> void:
	velocity = v
	_air_cap = horizontal_speed()
	_coyote_t = 0.0
	_mantle_air = true
	if _pk_on():
		pk_mark_chain()


func _reset_carry_view() -> void:
	carry_look_mult = 1.0
	carry_pitch_lim = Vector2(deg_to_rad(-88.0), deg_to_rad(88.0))
	carry_sight = false


## T-278: the view's pitch (radians, up is positive) and the body's world yaw: what the mouse and the stick have
## turned. A carrier with its own camera (the Sherman's orbit) reads them.
func look_angles() -> Vector2:
	return Vector2(_pitch, global_rotation.y)


## T-278: sets the view pitch (clamped to the carrier's range), e.g. when a sight with other limits takes over.
func set_look_pitch(pitch: float) -> void:
	_pitch = clampf(pitch, carry_pitch_lim.x, carry_pitch_lim.y)


## A landing's head dip and footfall after a scripted drop (the zip line's end, the last rung).
func land_dip(fall_speed: float) -> void:
	_on_landed(fall_speed)


## One footstep on whatever is underfoot (a short ray down, only when a step lands). `stride`: a real step of the
## walk (the stride branch of the move tick, which counts _step_count). T-391: only those lay a print. This is also
## the sound hook for going prone, a landing, a mantle, a wall run, a jump and a slide, none of which is a step or
## moves _step_count: each laid a print of the same foot as the last stride.
func _footstep(volume_db: float, stride: bool = false) -> void:
	if not is_local:
		return   # a bot driven by drive_bot(): its RemoteBody plays teammates' footsteps in 3D
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var ray: Dictionary = SurfaceTable.cfg()["floor_ray"]   # the foot ray: up_m above the feet, down_m long, the world and doors
	var from: Vector3 = global_position + Vector3.UP * float(ray["up_m"])
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3.DOWN * float(ray["down_m"]), int(ray["mask"]), [get_rid()])
	var hit: Dictionary = space.intersect_ray(q)
	var surface: String = _floor_surface(hit.get("collider") as Object) if not hit.is_empty() else str(SurfaceTable.cfg()["no_floor"])
	_ww.surface = surface   # T-647: what gives under the sole
	AudioDirector.play_2d(SurfaceTable.footstep_key(surface), volume_db, 0.0)
	MoveSound.step(self)   # T-354: the gear moves with the step
	if stride and Effects.gore != null:
		Effects.gore.footfall(self, global_position, -global_basis.z, _step_count & 1, surface, hit)   # T-386: prints at this step


## Floor material (cached per collider): SurfaceTable.classify (a "surface" meta on the collider or its parent, a moving
## body = metal, the data's name rules, the map's default); open-air "Ground" is settled by one ray up (the map's open
## ground, a roof, a straw roof).
func _floor_surface(col: Object) -> String:
	var n: Node = col as Node
	if n == null:
		return str(SurfaceTable.cfg()["no_floor"])
	var material := SurfaceTable.gallery_under(self)
	if material != "":
		return material
	var id: int = n.get_instance_id()
	var s: String = str(_surface_cache.get(id, ""))
	if s == "":
		s = _classify_floor(n)
		_surface_cache[id] = s
	if s == SurfaceTable.GROUND:
		return SurfaceTable.settle_ground(global_position, get_world_3d().direct_space_state, [get_rid()], GameState.map_id)
	return s


func _classify_floor(n: Node) -> String:
	return SurfaceTable.classify(n)


func _start_slide(wish: Vector3) -> void:
	if BodyShield.holding(self):
		return   # T-355: a body in the arm: no slide
	var S: Dictionary = _cfg.get("slide", {})
	sliding = true
	sprinting = false
	crouching = true
	slides += 1
	_slide_t = float(S.get("duration", _cfg.get("slide_duration", 0.7))) * float(PerkManager.stat(player_id, "slide_duration_mult", 1.0)) * GameState.slide_distance_mult   # the Moon: 1.4x farther (T-112)
	if bool(PerkManager.stat(player_id, "hop_reset_on_slide", false)):
		_hops_left = int(PerkManager.stat(player_id, "air_hops", 0))   # Skyhook II: a slide re-arms the hop
	_slide_dir = wish.normalized() if wish.length_squared() > 0.01 else -global_basis.z
	_slide_dir.y = 0.0
	_slide_dir = _slide_dir.normalized()
	_slide_speed = maxf(float(S.get("speed", _cfg.get("slide_speed", 8.5))), horizontal_speed() + 1.0) * float(PerkManager.stat(player_id, "slide_speed_mult", 1.0))
	_slide_dur = maxf(0.05, _slide_t)
	_slide_v0 = _slide_speed
	_slide_cd = float(S.get("cooldown", 0.45))
	_shake = maxf(_shake, 0.08)
	_footstep(-3.0)                                                 # the scrape as the knees hit the floor
	weapons.on_landed(2.0)                                          # a small viewmodel dip
	# Blastproof Bock: sliding releases a small concussive shockwave (no self damage).
	_shockwave(PerkManager.slide_shock_damage(player_id, float(PerkManager.stat(player_id, "slide_shockwave_damage", 0.0))),
		float(PerkManager.stat(player_id, "slide_shockwave_radius", 3.0)))


## The slide is over: pop back up when sprint is still held and the head is clear (COD), else stay crouched.
func _end_slide(natural: bool) -> void:
	if not sliding:
		return
	sliding = false
	var S: Dictionary = _cfg.get("slide", {})
	var stand: bool = bool(S.get("stand_up", true)) and sprint_held() and not _head_blocked()
	crouching = not stand
	if natural and not stand and _mi.crouch_held:
		crouching = true
	# whatever speed is left carries into the walk / sprint (the move_toward settles it)
	velocity.x = _slide_dir.x * _slide_speed
	velocity.z = _slide_dir.z * _slide_speed


## Jump out of a slide: keep the slide speed along its direction, a slightly bigger hop, stand up.
func _slide_jump() -> void:
	var S: Dictionary = _cfg.get("slide", {})
	var spd: float = _slide_speed
	sliding = false
	crouching = _head_blocked()
	slide_jumps += 1
	velocity.x = _slide_dir.x * spd
	velocity.z = _slide_dir.z * spd
	velocity.y = float(_cfg["jump_velocity"]) * GameState.jump_mult() + float(S.get("jump_boost", 0.6)) * float(PerkManager.stat(player_id, "slide_jump_boost_mult", 1.0))
	_took_off = true
	_slide_cd = maxf(_slide_cd, float(S.get("cooldown", 0.45)))
	_jump_buf = 0.0
	_coyote_t = 0.0
	if _pk_on():
		pk_mark_chain()


func is_sliding() -> bool:
	return sliding


## How far through the slide we are (0..1): the later of its time and its lost speed.
func slide_progress() -> float:
	if not sliding:
		return 1.0
	var S: Dictionary = _cfg.get("slide", {})
	var by_time: float = 1.0 - _slide_t / maxf(0.05, _slide_dur)
	var by_speed: float = (_slide_v0 - _slide_speed) / maxf(0.1, _slide_v0 - float(S.get("min_speed", 3.2)))
	return clampf(maxf(by_time, by_speed), 0.0, 1.0)


## Hip fire is allowed in the last part of a slide (movement.json slide_fire_from).
func slide_fire_ok() -> bool:
	return not sliding or slide_progress() >= float(_mv.get("slide_fire_from", 0.5))


## Last stand: the downed capsule and eye (kept for callers; the crawl passes its own eye height).
func _set_crouch_shape(crouch: bool, delta: float = 1.0 / 60.0, eye_target: float = -1.0) -> void:
	_shape_toward(CROUCH_HEIGHT if crouch else STAND_HEIGHT, (EYE_CROUCH if crouch else EYE_STAND) if eye_target < 0.0 else eye_target, delta)


## Stand / crouch / prone: capsule and eye ease to the stance's targets at a frame-rate independent rate. You
## can't stand (or leave prone) into a low ceiling: the stance drops back to what fits.
func _update_stance_shape(delta: float) -> void:
	var P: Dictionary = _mv.get("prone", {})
	var h: float = STAND_HEIGHT
	var eye: float = EYE_STAND
	if diving:
		h = float(_dive_cfg().get("height", CROUCH_HEIGHT))   # T-351: the flight's low body and eye
		eye = float(_dive_cfg().get("eye", 0.85))
	elif prone:
		h = float(P.get("height", 0.75))
		eye = float(P.get("eye", 0.6))
	elif crouching or sliding:
		h = CROUCH_HEIGHT
		eye = EYE_CROUCH
	if h > _capsule.height + 0.001 and _head_blocked_to(h):   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		if h >= STAND_HEIGHT and not _head_blocked_to(CROUCH_HEIGHT):
			crouching = true
			h = CROUCH_HEIGHT
			eye = EYE_CROUCH
		else:
			h = _capsule.height
			eye = minf(_eye, eye)
			if not prone and _capsule.height < CROUCH_HEIGHT - 0.01:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
				prone = true          # still under something low: stay down
			crouching = true
	_shape_toward(h, eye, delta)


func _shape_toward(h: float, eye: float, delta: float) -> void:
	_capsule.height = move_toward(_capsule.height, h, float(_ctl().get("capsule_rate", 12.0)) * delta)
	_collider.position.y = _capsule.height * 0.5
	var k: float = 1.0 - exp(-float(_mv.get("crouch_rate", 11.0)) * delta)
	_eye = lerpf(_eye, eye, k)
	if absf(_eye - eye) < 0.002:   # literal-ok: the eye ease's snap distance (m), invisible
		_eye = eye


func _head_blocked() -> bool:
	return _head_blocked_to(STAND_HEIGHT)


## Is there a ceiling between the top of the current capsule and `height` above the feet?
func _head_blocked_to(height: float) -> bool:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var base: float = minf(_capsule.height if _capsule != null else CROUCH_HEIGHT, height) - 0.05
	var from: Vector3 = global_position + Vector3.UP * maxf(0.3, base)
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, global_position + Vector3.UP * (height + 0.1), 1 | (1 << 8), [get_rid()])
	return not space.intersect_ray(q).is_empty()


## Timed status effects from enemies (data/enemies.json "status"). Refreshes, never stacks.
func apply_status(effect: StringName, seconds: float) -> void:
	if not is_local and not is_bot:
		_forward(&"status", [effect, seconds])
		return
	if downed:
		return
	_status[effect] = maxf(float(_status.get(effect, 0.0)), seconds)
	var def: Dictionary = (GLData.table("enemies").get("status", {}) as Dictionary).get(String(effect), {})
	if bool(def.get("fx", false)) and is_local:
		if _status_fx == null or not is_instance_valid(_status_fx):
			_status_fx = (load("res://gravelight/ui/status_fx.gd") as GDScript).new() as CanvasLayer
			add_child(_status_fx)
		_status_fx.call("pulse", effect, seconds)


func has_status(effect: StringName) -> bool:
	return float(_status.get(effect, 0.0)) > 0.0


func status_move_mult() -> float:
	var m: float = 1.0
	var defs: Dictionary = GLData.table("enemies").get("status", {})
	for e: Variant in _status.keys():
		if float(_status[e]) > 0.0:
			m = minf(m, float((defs.get(String(e), {}) as Dictionary).get("move_mult", 1.0)))
	return m


func _status_flag(key: String) -> bool:
	var defs: Dictionary = GLData.table("enemies").get("status", {})
	for e: Variant in _status.keys():
		if float(_status[e]) > 0.0 and bool((defs.get(String(e), {}) as Dictionary).get(key, false)):
			return true
	return false


## Shoves the player (Foreman jab, slam, charge).
func apply_knockback(impulse: Vector3) -> void:
	if not is_local and not is_bot:
		_forward(&"knock", [impulse])
		return
	impulse.y = 0.0
	if impulse.length() < 0.1:   # literal-ok: a knockback too small to show (m/s), not a tunable
		return
	var CT: Dictionary = _ctl()
	_lunge_t = float(CT.get("knockback_s", 0.25))
	_lunge_vel = impulse
	velocity.y = maxf(velocity.y, float(CT.get("knockback_lift", 2.5)))
	_shake = maxf(_shake, float(CT.get("knockback_shake", 0.5)))


func _on_player_status(pid: int, effect: StringName, seconds: float) -> void:
	if pid == player_id:
		apply_status(effect, seconds)


func _update_health(delta: float) -> void:
	for e: Variant in _status.keys():
		_status[e] = maxf(0.0, float(_status[e]) - delta)
	_update_air(delta)
	_since_hit += delta
	if _since_hit >= float(_cfg["regen_delay"]) * float(PerkManager.stat(player_id, "regen_delay_mult", 1.0)) * Muster.mult(player_id, "regen_delay_mult") and hp < max_hp:
		hp = minf(max_hp, hp + float(_cfg["regen_per_second"]) * delta)
	_set_heartbeat(hp < max_hp * HEARTBEAT_BELOW)


## The AIR gauge (T-112): in a vacuum zone (ZoneVolume.vacuum) away from an AirPost the air runs down (`air_seconds`
## from full), refills over `refill_seconds` in pressure or at a post, and hurts `damage_per_second` at zero. The
## `vacuum` status is refreshed while it runs (the HUD's visor rim, the bots' danger), the suit's muffled mix goes
## on the local player's buses. A bot with under `bot_leave_air` s left marks the vacuum zones as danger so it leaves.
func _update_air(delta: float) -> void:
	var vc: Dictionary = GameState.vacuum_cfg
	if vc.is_empty():
		if in_vacuum:
			in_vacuum = false
			_set_vacuum_mix(false)
		return
	air_max = float(vc.get("air_seconds", 25.0))
	var vac: bool = ZoneVolume.vacuum_at(get_tree(), global_position) and not AirPost.near(get_tree(), global_position, float(vc.get("air_post_radius", 2.0)))
	if vac and carry != null and carry.has_method("gives_air") and bool(carry.call("gives_air")):   # (T-620: the rover's bottles)
		vac = false
	if vac != in_vacuum:
		in_vacuum = vac
		if is_local:
			_set_vacuum_mix(vac)
		if vac and not _vac_said and not is_bot:
			_vac_said = true
			GLVO.say_as(player_id, "M4D_VACUUM")
	if in_vacuum:
		air = maxf(0.0, air - delta)
		_status[&"vacuum"] = 0.5
		if air <= 0.0:
			_air_tick += delta
			if _air_tick >= 0.5:
				_air_tick = 0.0
				take_hit(float(vc.get("damage_per_second", 20.0)) * 0.5, self)
	else:
		_air_tick = 0.0
		air = minf(air_max, air + delta * air_max / maxf(0.1, float(vc.get("refill_seconds", 3.0))))
	if is_bot:
		_vac_bot_t -= delta
		if _vac_bot_t <= 0.0:
			_vac_bot_t = 0.5
			if air < float(vc.get("bot_leave_air", 8.0)):
				_mark_vacuum_danger()


## Pure: seconds of air after `dt` in vacuum (0 at the bottom), or after `dt` of refilling.
static func air_after(air_now: float, dt: float, in_vac: bool, air_seconds: float, refill_seconds: float) -> float:
	if in_vac:
		return maxf(0.0, air_now - dt)
	return minf(air_seconds, air_now + dt * air_seconds / maxf(0.1, refill_seconds))


func air_fraction() -> float:
	return clampf(air / maxf(0.1, air_max), 0.0, 1.0)


## A bot short of air: every vacuum zone becomes a danger zone on the squad's blackboard for a second (BotLocomotion
## weighs it; the brain's escape picks a spot outside it).
func _mark_vacuum_danger() -> void:
	var map: Node = get_tree().current_scene
	var squad: Object = map.get("squad") if map != null else null
	if squad == null:
		return
	var bb: Object = squad.get("blackboard")
	if bb == null or not bb.has_method("add_danger"):
		return
	var now: float = float(squad.call("time")) if squad.has_method("time") else 0.0
	for n: Node in get_tree().get_nodes_in_group(&"zone_volumes"):
		var zv: ZoneVolume = n as ZoneVolume
		if zv != null and zv.vacuum:
			bb.call("add_danger", zv.global_position, maxf(zv.size.x, zv.size.z) * 0.5 + 1.0, 3.0, now + 1.2, "vacuum:%s" % zv.zone_id)


## The suit's mix: a low-pass on the SFX and Ambience buses while the local player breathes from the gauge.
func _set_vacuum_mix(on: bool) -> void:
	if _vac_fx == on:
		return
	_vac_fx = on
	for bus_name: String in ["SFX", "Ambience"]:
		var bus: int = AudioServer.get_bus_index(bus_name)
		if bus < 0:
			continue
		if on:
			if not _vac_lp.has(bus_name):
				var lp: AudioEffectLowPassFilter = AudioEffectLowPassFilter.new()
				lp.cutoff_hz = 900.0
				lp.resonance = 0.4
				AudioServer.add_bus_effect(bus, lp)
				_vac_lp[bus_name] = AudioServer.get_bus_effect_count(bus) - 1
			AudioServer.set_bus_effect_enabled(bus, int(_vac_lp[bus_name]), true)
		elif _vac_lp.has(bus_name) and int(_vac_lp[bus_name]) < AudioServer.get_bus_effect_count(bus):
			AudioServer.set_bus_effect_enabled(bus, int(_vac_lp[bus_name]), false)


## Low-health heartbeat: one looping child player, toggled only when the state changes.
func _set_heartbeat(on: bool) -> void:
	if _heartbeat == null or _heartbeat.playing == on:
		return
	if on:
		_heartbeat.play()
	else:
		_heartbeat.stop()


func _update_interaction(delta: float) -> void:
	var held: bool = Input.is_action_pressed(&"interact")
	interact_target = _probe_interactable()
	prompt_text = "" if interact_target == null else interact_target.get_prompt(self)
	# T-293: a hold that loses its target for a moment (the aim slipped past the edge, a zombie stepped through) is
	# paused, not lost: within `hold_grace_s` the target stays and the bar keeps what it had.
	if held and (interact_target == null or prompt_text == "") and _hold_node != null and is_instance_valid(_hold_node) \
			and _hold_t > 0.0 and not _hold_locked:
		_hold_lost_t += delta
		if _hold_lost_t <= float(_interact_cfg().get("hold_grace_s", 0.25)):
			var keep_prompt: String = _hold_node.get_prompt(self)
			if keep_prompt != "":
				interact_target = _hold_node
				prompt_text = keep_prompt
				return
	else:
		_hold_lost_t = 0.0
	if interact_target == null or prompt_text == "" or not held:
		_hold_t = 0.0
		interact_progress = 0.0
		_set_hold_node(null)
		if not held:
			_hold_locked = false
		return
	if _hold_locked:
		_set_hold_node(null)
		return
	_set_hold_node(interact_target)
	var need: float = maxf(0.01, interact_target.hold_time(self))
	_hold_t += delta
	interact_progress = clampf(_hold_t / need, 0.0, 1.0)
	if _hold_t >= need:
		_hold_t = 0.0
		var used: Interactable = interact_target   # T-294: a use that carries the player (zip line, ladder) clears interact_target
		if used.can_interact(self):
			use_interactable(used)
		else:
			AudioDirector.play_2d("deny", -4.0)
		if not used.repeats():
			_hold_locked = true
			_set_hold_node(null)


## Completes a use. On a co-op client the host runs it (with this player's puppet); local-only
## interactables (Intel, UIs that only read) run here.
func use_interactable(target: Interactable) -> void:
	if Net.is_client() and not target.net_local() and Net.session != null:
		Net.session.request_interact(target)
	else:
		target.interact(self)


## Tells an interactable when a hold starts/stops (a revive pauses the bleed-out while it's held).
func _set_hold_node(n: Interactable) -> void:
	if n == _hold_node:
		return
	if _hold_node != null and is_instance_valid(_hold_node):
		_hold_node.hold_changed(self, false)
	_hold_node = n
	if n != null:
		n.hold_changed(self, true)


## T-293 (the owner: "it feels like they have to stand in a very specific spot"): what Use is aimed at. Three passes:
##  1. while Use is held, the thing being held stays the target as long as it is inside a wide cone (sticky_deg) and
##     in reach: nudging the aim or stepping sideways no longer drops the bar;
##  2. the thin ray straight down the view (as before, a little further: player.json interact.range);
##  3. if that finds nothing with a prompt, the nearest use box inside a forgiving cone (cone_deg, wider within
##     near_m), whichever is closest to the crosshair, with a clear line to it (no prompts through walls).
## Only the local human player asks (bots and puppets do not), so its sphere query and few rays cost nothing.
func _probe_interactable() -> Interactable:
	var space: PhysicsDirectSpaceState3D = get_world_3d().direct_space_state
	var from: Vector3 = camera.global_position
	var fwd: Vector3 = -camera.global_basis.z
	var I: Dictionary = _interact_cfg()
	var reach: float = float(I.get("range", INTERACT_RANGE))
	# 1. the hold in progress
	if Input.is_action_pressed(&"interact") and _hold_t > 0.0 and _hold_node != null and is_instance_valid(_hold_node) \
			and _hold_node.area != null and _hold_node.is_inside_tree():
		var sc: Array = _use_aim(_hold_node, from, fwd, reach + float(I.get("sticky_extra_m", 0.8)))
		if not sc.is_empty() and float(sc[0]) <= float(I.get("sticky_deg", 40.0)) and _use_clear(space, from, sc[2], _hold_node):
			return _hold_node
	# 2. the ray
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + fwd * reach, MASK_INTERACT, [get_rid()])
	q.collide_with_areas = true
	var res: Dictionary = space.intersect_ray(q)
	var ray_hit: Interactable = null
	if not res.is_empty():
		var col: Node = res["collider"] as Node
		if col is Area3D and col.get_parent() is Interactable:
			ray_hit = col.get_parent() as Interactable
			if ray_hit.get_prompt(self) != "":
				return ray_hit
	# 3. the cone
	var best: Interactable = _cone_interactable(space, from, fwd, reach, I, ray_hit)
	return best if best != null else ray_hit


func _interact_cfg() -> Dictionary:
	if _cfg.is_empty():
		return {}
	return _cfg.get("interact", {}) as Dictionary


var _use_sq: PhysicsShapeQueryParameters3D = null
var _use_sphere: SphereShape3D = null


## The use box inside the cone nearest the crosshair (degrees off it, then distance), with a clear line to it.
func _cone_interactable(space: PhysicsDirectSpaceState3D, from: Vector3, fwd: Vector3, reach: float, I: Dictionary,
		skip: Interactable) -> Interactable:
	# 2026-12-11 cleanup: one query and one sphere kept (this runs every tick the look ray misses; a new shape is a
	# physics-server shape made and freed each time)
	if _use_sq == null:
		_use_sq = PhysicsShapeQueryParameters3D.new()
		_use_sphere = SphereShape3D.new()
		_use_sq.shape = _use_sphere
		_use_sq.collision_mask = Interactable.LAYER_INTERACTABLE
		_use_sq.collide_with_areas = true
		_use_sq.collide_with_bodies = false
	if _use_sphere.radius != reach + 1.0:
		_use_sphere.radius = reach + 1.0
	var sq: PhysicsShapeQueryParameters3D = _use_sq
	sq.transform = Transform3D(Basis.IDENTITY, from)
	var hits: Array[Dictionary] = space.intersect_shape(sq, 32)
	var cone: float = float(I.get("cone_deg", 22.0))
	var near_m: float = float(I.get("near_m", 1.5))
	var near_cone: float = float(I.get("near_cone_deg", 38.0))
	var best: Interactable = null
	var best_score: float = INF
	var seen: Dictionary = {}
	for h: Dictionary in hits:
		var a: Area3D = h.get("collider") as Area3D
		if a == null or seen.has(a) or not (a.get_parent() is Interactable):
			continue
		seen[a] = true
		var it: Interactable = a.get_parent() as Interactable
		if it == skip or not it.is_visible_in_tree():
			continue
		var sc: Array = _use_aim(it, from, fwd, reach)
		if sc.is_empty():
			continue
		var deg: float = float(sc[0])
		var dist: float = float(sc[1])
		if deg > (near_cone if dist <= near_m else cone):
			continue
		var score: float = deg + dist * 3.0
		if score >= best_score or it.get_prompt(self) == "" or not _use_clear(space, from, sc[2], it):
			continue
		best = it
		best_score = score
	return best


## [degrees off the view, distance, the box's point nearest the view line] for an interactable's use box within
## `reach`, or [] (out of reach, or behind). The nearest point: the point of the view line nearest the box's middle,
## clamped into the box.
func _use_aim(it: Interactable, from: Vector3, fwd: Vector3, reach: float) -> Array:
	if it.area == null:
		return []
	var best: Array = []
	for c: Node in it.area.get_children():
		var cs: CollisionShape3D = c as CollisionShape3D
		if cs == null or cs.disabled or cs.shape == null:
			continue
		var xf: Transform3D = cs.global_transform
		var centre: Vector3 = xf.origin
		var t: float = clampf((centre - from).dot(fwd), 0.0, reach)
		var on_line: Vector3 = from + fwd * t
		var pt: Vector3 = centre
		var box: BoxShape3D = cs.shape as BoxShape3D
		if box != null:
			var half: Vector3 = box.size * 0.5
			var loc: Vector3 = xf.affine_inverse() * on_line
			pt = xf * Vector3(clampf(loc.x, -half.x, half.x), clampf(loc.y, -half.y, half.y), clampf(loc.z, -half.z, half.z))
		var to: Vector3 = pt - from
		var dist: float = to.length()
		if dist > reach:
			continue
		var deg: float = 0.0 if dist < 0.05 else rad_to_deg(fwd.angle_to(to))
		if deg > 90.0:
			continue
		if best.is_empty() or deg < float(best[0]):
			best = [deg, dist, pt]
	return best


## Nothing solid between the eye and `pt` except the interactable's own body (a crate's lid, a door's leaf).
func _use_clear(space: PhysicsDirectSpaceState3D, from: Vector3, pt: Vector3, it: Interactable) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, pt, 1 | (1 << 8), [get_rid()])
	var res: Dictionary = space.intersect_ray(q)
	if res.is_empty():
		return true
	var col: Node = res["collider"] as Node
	if col != null and (col == it or it.is_ancestor_of(col)):
		return true
	var hit: Vector3 = res["position"]
	if from.distance_to(hit) >= from.distance_to(pt) - 0.05:
		return true
	return _in_use_box(it, hit, 0.05)


## `at` is inside one of the interactable's use boxes (grown by `pad`): a solid face inside the box is its own (a wall
## buy's chalk board on the wall it hangs on), not a wall between.
static func _in_use_box(it: Interactable, at: Vector3, pad: float) -> bool:
	if it.area == null:
		return false
	for c: Node in it.area.get_children():
		var cs: CollisionShape3D = c as CollisionShape3D
		var box: BoxShape3D = (cs.shape as BoxShape3D) if cs != null else null
		if box == null:
			continue
		var loc: Vector3 = cs.global_transform.affine_inverse() * at
		var half: Vector3 = box.size * 0.5 + Vector3.ONE * pad
		if absf(loc.x) <= half.x and absf(loc.y) <= half.y and absf(loc.z) <= half.z:
			return true
	return false


## T-592: the picture's exposure while a ride carries the view (carry_exposure, the ride's eye: RideLight). It is
## set on this camera's own attributes, which nothing else uses, so the map's Environment stays whoever's it is
## (the day, the look zones, the grade); none are made until a ride first asks for something other than 1.
func _show_exposure() -> void:
	if camera.attributes == null:
		if is_equal_approx(carry_exposure, 1.0):
			return
		camera.attributes = CameraAttributesPractical.new()
	camera.attributes.exposure_multiplier = carry_exposure


func _update_camera(delta: float) -> void:
	# T-352: every number from gunfeel.json `camera` (live under GLFeel); the panel's layer switches (cam_bob,
	# cam_roll, cam_dip, cam_recoil) and Settings > Accessibility > Reduce camera motion (camera_motion_scale) scale
	# their parts of the view's motion. Everything that moves over time is a spring on TickSpring's 60 Hz grid, a
	# _ease60 ease, an exact exponential or a decay60: the same at every frame rate.
	var CC: Dictionary = _gf("camera")
	var cms: float = camera_motion_scale()
	_show_exposure()
	var k_bob: float = GLFeel.layer_k("cam_bob") * cms if bool(GLSettings.values.get("head_bob", true)) else 0.0
	var k_roll: float = GLFeel.layer_k("cam_roll") * cms
	var k_dip: float = GLFeel.layer_k("cam_dip") * cms
	var k_rc: float = GLFeel.layer_k("cam_recoil")
	# Recoil: a critically damped spring pulls the kicked view back (the share of each kick that stays
	# in _pitch is the part you pull down yourself).
	# Both step at 60 Hz whatever the frame rate (TickSpring): stepped with the frame's time, the same kick peaked
	# up to 2.8 times higher at 240 frames a second than at 60.
	var rk: Array = TickSpring.advance(_rk, _rk_v, Vector2.ZERO, _rk_w, float(CC.get("recoil_damping", 1.0)), _rk_acc, delta)
	_rk = rk[0]
	_rk_v = rk[1]
	_rk_acc = rk[2]
	_rk_show = rk[3]
	# landing head dip: a stiffer spring of its own (T-352: under damping 1 it bounces; Heavy's is springy)
	var ld: Array = TickSpring.advance(_land_dip, _land_dip_v, 0.0, float(CC.get("land_dip_w", 14.0)), float(CC.get("land_dip_damping", 1.0)), _land_acc, delta)
	_land_dip = ld[0]
	_land_dip_v = ld[1]
	_land_acc = ld[2]
	_land_show = ld[3]
	_tick_recoil_recovery(delta)
	var S: Dictionary = _cfg.get("slide", {})
	var C: Dictionary = _mv.get("camera", {})
	var vf: float = _view_frac()
	var slide_k: float = lerpf(_slide_k_prev, _slide_k, vf)
	var dip: float = slide_k * float(S.get("cam_dip", 0.22)) * (float(CC.get("slide_dip_base", 0.75)) + float(CC.get("slide_dip_wobble", 0.25)) * sin(_shake_t * float(CC.get("slide_dip_wobble_hz", 0.9)))) * k_dip
	# head bob on the footstep cadence: the head dips on every footfall and sways toward the planted foot;
	# bigger at a sprint, small crouched, almost nothing aimed
	var on_floor: bool = is_on_floor() and not sliding and not mantling
	var amp: float = float(C.get("bob_walk", 0.012))
	if sprinting:
		amp = float(C.get("bob_sprint", 0.032))
	elif crouching or prone:
		amp = float(C.get("bob_crouch", 0.006))
	var walk: float = float(_cfg["walk_speed"])
	var moving: float = clampf(horizontal_speed() / maxf(0.1, walk), 0.0, float(CC.get("bob_speed_clamp", 1.3))) if on_floor else 0.0   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	_bob_k = lerpf(_bob_k, moving * amp * lerpf(1.0, float(C.get("bob_ads_mult", 0.25)), weapons.ads_t), _ease60(float(CC.get("bob_ease", 8.0)), delta))
	var bob_scale: float = lerpf(float(CC.get("bob_shake_floor", 0.4)), 1.0, clampf(shake_setting(), 0.0, 1.0))
	var ph: float = step_phase() * PI
	var sw: float = sin(ph)
	var bob_y: float = (float(CC.get("bob_y_mid", 0.5)) - (1.0 - absf(sw))) * _bob_k * bob_scale * k_bob
	var bob_x: float = sw * _bob_k * float(C.get("bob_side", 0.45)) * bob_scale * k_bob
	var bob_roll: float = sw * deg_to_rad(float(C.get("bob_roll_deg", 0.35))) * (_bob_k / maxf(0.001, float(C.get("bob_walk", 0.012)))) * float(CC.get("bob_roll_share", 0.5)) * bob_scale * k_bob   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	_sprint_k = lerpf(_sprint_k, 1.0 if sprinting else 0.0, 1.0 - exp(-float(_mv.get("sprint_fov_rate", 7.0)) * delta))
	var mk: float = mantle_k()
	# the eye eases after a step up / down instead of jumping with the body (T-236; at the render rate the tick
	# blend in _process carries it: _tick_cur includes the offset)
	var step_off: Vector3 = global_basis.inverse() * _view_off if vf >= 1.0 else Vector3.ZERO
	# T-647: the head's own weight (it stays back a little as the body sets off, goes on as it stops)
	var WT: Dictionary = WalkWeight.cfg(_mv)
	if not WT.is_empty():
		step_off += _ww.head_lag(global_basis, delta, _ease60(float(WT.get("head_rate", 9.0)), delta), WT) * k_bob * bob_scale
	_rk_drawn = _rk_show * k_rc
	_mantle_pitch_drawn = mk * float(CC.get("mantle_pitch", 0.06)) * k_dip
	head.position.y = lerpf(_eye_prev, _eye, vf) - dip + bob_y + _land_show * k_dip - mk * float(CC.get("mantle_dip_m", 0.08)) * k_dip + step_off.y + carry_head.y
	head.position.z = step_off.z + carry_head.z
	head.rotation.x = _pitch + _rk_drawn.x - _mantle_pitch_drawn + carry_pitch
	head.rotation.y = _rk_drawn.y
	# lean (and the slide's roll: the body leans into the slide direction)
	var lean_in: float = 0.0
	if bool(GLSettings.values.get("lean_enabled", true)):
		lean_in = Input.get_action_strength(&"lean_right") - Input.get_action_strength(&"lean_left")
	_lean = move_toward(_lean, lean_in, delta * float(CC.get("lean_rate", 5.0)))
	head.position.x = _lean * float(CC.get("lean_m", 0.35)) + bob_x + step_off.x + carry_head.x
	var side: float = 0.0
	if slide_k > 0.001:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		side = global_basis.x.dot(_slide_dir)                     # +1 sliding to the right
	# strafe roll: the view tips a little into a sideways move
	var lateral: float = global_basis.x.dot(velocity) if not sliding else 0.0
	var roll_target: float = -clampf(lateral / maxf(0.1, walk), -1.0, 1.0) * deg_to_rad(float(C.get("strafe_roll_deg", 1.5))) * bob_scale   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	_roll = lerpf(_roll, roll_target, 1.0 - exp(-float(C.get("roll_rate", 8.0)) * delta))
	# T-352: a hit's roll decays the same at every frame rate (it was an Euler step of the decay a frame)
	_punch_roll = decay60(_punch_roll, float(CC.get("punch_roll_rate", 6.0)), float(CC.get("punch_roll_floor", 0.2)), delta)
	# T-220: the flight's roll obeys the Camera Sway / Turbulence comfort setting (ext_roll_deg itself is the gameplay value)
	_ext_roll = lerpf(_ext_roll, deg_to_rad(CameraSway.roll_deg(ext_roll_deg)), 1.0 - exp(-float(CC.get("flight_roll_rate", 3.0)) * delta))
	# T-292: a wall run tips the view away from the wall
	if wallrunning and (downed or carry != null):
		wallrunning = false
	var wr_target: float = -signf(_wr_n.dot(global_basis.x)) * deg_to_rad(float(_pk().get("wallrun_roll_deg", 9.0))) * bob_scale if wallrunning else 0.0
	_wr_roll = lerpf(_wr_roll, wr_target, 1.0 - exp(-float(CC.get("wallrun_roll_rate", 10.0)) * delta))
	var slide_tilt: float = slide_k * (deg_to_rad(float(S.get("cam_tilt_deg", 3.5))) * (float(CC.get("slide_tilt_base", 0.6)) + float(CC.get("slide_tilt_side", 0.4)) * side))
	camera.rotation.z = -_lean * float(CC.get("lean_roll", 0.12)) + (-slide_tilt + _roll + _punch_roll + mk * float(CC.get("mantle_roll", 0.05)) + _wr_roll) * k_roll + bob_roll \
			+ _ext_roll + carry_roll
	# shake (smooth pseudo-noise rather than per-frame white noise, scaled by the Screen Shake setting)
	_shake = maxf(0.0, _shake - delta * float(CC.get("shake_decay", 1.8)))
	_shake_t += delta * float(CC.get("shake_hz", 38.0))
	var sk: float = _shake * float(CC.get("shake_amp", 0.05)) * shake_setting()
	var mix: float = float(CC.get("shake_mix", 0.67))
	camera.h_offset = (sin(_shake_t * SHAKE_NOISE[0]) + sin(_shake_t * SHAKE_NOISE[1]) * SHAKE_NOISE_2ND) * mix * sk
	camera.v_offset = (sin(_shake_t * SHAKE_NOISE[2] + SHAKE_NOISE[3]) + sin(_shake_t * SHAKE_NOISE[4]) * SHAKE_NOISE_2ND) * mix * sk
	# fov (+ a short punch on heavy shots, + the eased sprint kick); T-352: the punch decays the same at every frame rate
	_fov_punch = decay60(_fov_punch, float(CC.get("fov_punch_rate", 14.0)), float(CC.get("fov_punch_floor", 8.0)), delta)
	var fov: float = GLSettings.get_f("fov") * weapons.fov_mult() + float(_mv.get("sprint_fov_deg", 6.0)) * _sprint_k + carry_fov
	fov *= lerpf(1.0, float(S.get("fov_mult", 1.09)), slide_k)
	if _fov_base <= 0.0:
		_fov_base = camera.fov
	_fov_base = lerpf(_fov_base, fov, _ease60(float(CC.get("fov_ease", 12.0)), delta))
	camera.fov = _fov_base + _fov_punch


## T-352 (Settings > Accessibility > Reduce camera motion): 1, or gunfeel.json camera.reduce_motion_scale (0) when the
## switch is on. The camera's head bob, rolls (strafe, slide, mantle, wall run, hit) and dips (landing, slide, mantle)
## are multiplied by it; T-353 multiplies the gun's bob by it too. Screen shake keeps its own slider.
func camera_motion_scale() -> float:
	if bool(GLSettings.values.get("reduce_camera_motion", false)):
		return clampf(float(_gf("camera").get("reduce_motion_scale", 0.0)), 0.0, 1.0)
	return 1.0


## The blend weight of an ease written as `lerp(a, b, rate * delta)`, made the same curve at every frame rate: at
## 60 frames a second it is exactly rate / 60 (what the ease always did there); at any other rate it is the weight
## that leaves the same share after the same time (the plain product eased 12 % faster at 30 than at 240).
static func _ease60(rate: float, delta: float) -> float:
	return 1.0 - pow(clampf(1.0 - rate / 60.0, 0.0, 1.0), delta * 60.0)


# ---------------------------------------------------------------- API used by weapons / zombies / world

func horizontal_speed() -> float:
	return Vector2(velocity.x, velocity.z).length()


## Generic kick (explosive alt-fires, the Totenglocke ring). Weapons use kick_camera() with data values.
func add_recoil(degrees: float) -> void:
	var CC: Dictionary = _gf("camera")
	kick_camera(degrees * float(CC.get("add_recoil_pitch", 0.8)), degrees * float(CC.get("add_recoil_yaw", 0.2)), float(CC.get("add_recoil_keep", 0.35)),
		float(CC.get("add_recoil_w", 10.0)), degrees * float(CC.get("add_recoil_shake", 0.04)), degrees * float(CC.get("add_recoil_fov", 0.4)))


## One shot's camera recoil: `pitch_deg` up and a random +-`yaw_deg`; `keep` of it stays in the aim
## (you pull it down), the rest springs back at angular frequency `recover`. Shake and FOV punch are
## scaled by the Screen Shake setting.
func kick_camera(pitch_deg: float, yaw_deg: float, keep: float, recover: float, shake: float, fov_punch: float) -> void:
	var CC: Dictionary = _gf("camera")
	var p: float = deg_to_rad(pitch_deg)
	var y: float = deg_to_rad(yaw_deg) * randf_range(-1.0, 1.0)
	var lim: float = deg_to_rad(float(CC.get("pitch_limit_deg", 88.0)))
	_pitch = clampf(_pitch + p * keep, -lim, lim)
	rotate_y(-y * keep)
	_rk_w = maxf(float(CC.get("recoil_min_w", 3.0)), recover)
	# Velocity impulse that peaks at about the remaining kick for a critically damped spring (peak = v/(w*e)).
	_rk_v += Vector2(p, -y) * (1.0 - keep) * _rk_w * float(CC.get("recoil_impulse", 2.72))
	var sk: float = shake_setting()
	_shake = maxf(_shake, shake)
	_fov_punch = maxf(_fov_punch, fov_punch * sk)


## Recoil pattern (WeaponHolder._apply_recoil_pattern): one shot moves the aim itself by `pitch_deg` up and
## `yaw_deg` sideways. After `delay` s without a shot, (1 - keep) of what the burst added drifts back at `recover`
## (1/s, exponential), so a short burst settles near where you started and a long one leaves you to pull down.
func apply_recoil_pattern(pitch_deg: float, yaw_deg: float, keep: float, recover: float, delay: float) -> void:
	var p: float = deg_to_rad(pitch_deg)
	var y: float = deg_to_rad(yaw_deg)
	var before: float = _pitch
	var lim: float = deg_to_rad(float(_gf("camera").get("pitch_limit_deg", 88.0)))
	_pitch = clampf(_pitch + p, -lim, lim)
	rotate_y(-y)
	_rc_pool += Vector2(_pitch - before, y) * (1.0 - clampf(keep, 0.0, 1.0))
	_rc_recover = maxf(0.5, recover)
	_rc_delay = maxf(0.0, delay)
	_rc_since = 0.0


func _tick_recoil_recovery(delta: float) -> void:
	_rc_since += delta
	if _rc_since < _rc_delay or _rc_pool.length_squared() < 1e-10:   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
		return
	var take: Vector2 = _rc_pool * (1.0 - exp(-_rc_recover * delta))
	_rc_pool -= take
	var lim: float = deg_to_rad(float(_gf("camera").get("pitch_limit_deg", 88.0)))
	_pitch = clampf(_pitch - take.x, -lim, lim)
	rotate_y(take.y)


## Damage punch: the view snaps up and rolls a little with each hit, scaled by the damage (movement.json camera).
func _damage_punch(amount: float) -> void:
	var C: Dictionary = _mv.get("camera", {})
	var deg: float = minf(float(C.get("punch_max_deg", 4.0)), amount / 10.0 * float(C.get("punch_deg_per_10", 1.1))) * shake_setting()   # literal-ok: the "per 10 damage" unit of punch_deg_per_10
	if deg <= 0.0:
		return
	var CC: Dictionary = _gf("camera")
	_rk_w = maxf(_rk_w, float(CC.get("damage_punch_w", 10.0)))
	var yw: float = float(CC.get("damage_punch_yaw", 0.6))
	_rk_v += Vector2(deg_to_rad(deg), deg_to_rad(deg) * randf_range(-yw, yw)) * _rk_w * float(CC.get("recoil_impulse", 2.72))
	_punch_roll += deg_to_rad(deg) * float(CC.get("damage_punch_roll", 0.6)) * (1.0 if randf() < 0.5 else -1.0)


func shake_setting() -> float:
	return clampf(float(GLSettings.values.get("screen_shake", 1.0)), 0.0, 1.5)


## Footstep cadence as a continuous phase: the integer part counts footsteps, so sin(PI * phase) crosses
## zero on every footfall (the viewmodel bob dips there).
## With smooth motion (T-236) a render frame reads it blended between the last two ticks.
func step_phase() -> float:
	var now: float = _raw_step_phase()
	var vf: float = _view_frac()
	return now if vf >= 1.0 or absf(now - _phase_prev) > 0.5 else lerpf(_phase_prev, now, vf)


func _raw_step_phase() -> float:
	return float(_step_count) + clampf(_step_dist / _step_length, 0.0, 1.0)


func reload_mult() -> float:
	return float(PerkManager.stat(player_id, "reload_time_mult", 1.0))


func has_explosive_immunity() -> bool:
	return bool(PerkManager.stat(player_id, "self_explosive_immune", false))


func _on_perks_changed(pid: int) -> void:
	if pid != player_id:
		return
	var new_max: float = float(PerkManager.stat(player_id, "max_health", float(_cfg["max_health"]))) * hp_scale
	if new_max > max_hp:
		hp += new_max - max_hp
	max_hp = new_max
	hp = minf(hp, max_hp)
	weapons.enforce_slot_limit()


func lunge_toward(target: Vector3, distance: float) -> void:
	if distance <= float(CloseQuarters.knife().get("lunge_min_m", 0.1)) or carry != null:   # (a carried body does not lunge: the push would wait for the dismount)
		return
	var d: Vector3 = target - global_position
	d.y = 0.0
	# T-355: a whole number of physics steps and a speed that covers `distance` in exactly that many (the movement
	# code runs it while _lunge_t > 0): the same 2.5 m at 30, 60 and 144 Hz; the seconds are melee.json knife.lunge_seconds
	var plan: Vector2 = CloseQuarters.lunge_plan(distance, float(CloseQuarters.knife().get("lunge_seconds", 0.15)), get_physics_process_delta_time())
	_lunge_t = plan.x
	_lunge_vel = d.normalized() * plan.y
	CloseQuarters.start_magnet(self, target)


func is_alive() -> bool:
	return not downed


# ---------------------------------------------------------------- outside forces (UPDATE 07, T-105)

## Adds `v` (m/s, world frame) to this body's motion for `seconds`: the Kranich's turbulence, a breach's suction,
## the impeller pit's and the Bordwart's pull (`kind` &"pull"), the Lodestone's slam wave. Skyhook Sekt resists
## pushes (push_resist) and pulls (pull_resist); the Lodestone's holder ignores pulls (Ballast). Bots take it
## through push_velocity() in their adapter.
## True while an external push / pull (a bank, a breach, the Lodestone) still drives this body.
func is_pushed() -> bool:
	return _push_t > 0.0


func external_push(v: Vector3, seconds: float, kind: StringName = &"push") -> void:
	if downed or spectating:
		return
	var resist: float = float(PerkManager.stat(player_id, "pull_resist" if kind == &"pull" else "push_resist", 0.0))
	if kind == &"pull" and lodestone_ballast():
		return
	var pv: Vector3 = v * (1.0 - clampf(resist, 0.0, 1.0))
	if pv.y > 0.0:
		# T-185: a push's lift is a take-off, once (as Zombie._update_push does): the body leaves the floor at that
		# speed and gravity brings it down. Held as a speed every frame it built up to a launch (the shaft grate's
		# 3 m/s for 0.5 s threw a player ~90 m/s upward).
		if is_local or is_bot:
			velocity.y = maxf(velocity.y, pv.y)
		pv.y = 0.0
	_push_v = pv
	_push_t = maxf(0.05, seconds)


## A launch plate's throw (UPDATE 10 §3 Act IV, JumpPad, T-158): the arc's take-off velocity; the horizontal part is
## held for the flight (the lunge path, so air control neither adds to it nor bleeds it), gravity does the rest.
## Bots take the take-off velocity only (their adapter steers in the air).
func pad_launch(v: Vector3, seconds: float) -> void:
	if downed or spectating:
		return
	_cancel_dive()   # T-351: the plate's throw takes over a dive
	velocity = v
	air_grace_t = seconds + 1.0
	_air_cap = Vector2(v.x, v.z).length()
	if not is_bot:
		_lunge_t = maxf(0.05, seconds - 0.05)
		_lunge_vel = Vector3(v.x, 0.0, v.z)
	if sliding:
		_end_slide(false)


## The current push (zero when none), for the bots' movement adapter.
func push_velocity() -> Vector3:
	return _push_v if _push_t > 0.0 else Vector3.ZERO


## One move_and_slide with the outside push on top of the body's own velocity (T-185). A push is a speed (m/s)
## added for its seconds, not an acceleration: it goes in for the move and comes back out after it, by as much of
## it as the collision left (a wall that stopped the push takes nothing more of your own speed). Before T-185 it was
## added every frame and never taken out: a 1.6 m/s tilt built up to 16 m/s, the bomb-bay doors' 5 m/s to 30 m/s,
## and a body thrown that fast slid up whatever low edge it hit and into the sky.
func move_with_push() -> void:
	var pv: Vector3 = push_velocity()
	if pv == Vector3.ZERO:
		move_and_slide()
		return
	var pre: Vector3 = velocity + pv
	velocity = pre
	move_and_slide()
	velocity = push_removed(pre, velocity, pv)


## The body's own velocity after a pushed move: `after` (what move_and_slide left of `pre` = own + `pv`) less the
## share of the push the collision let through, per axis (a free move gives the own velocity back exactly; a wall
## that stopped the axis leaves 0, never a bounce back off it).
static func push_removed(pre: Vector3, after: Vector3, pv: Vector3) -> Vector3:
	var out: Vector3 = after
	for i: int in 3:
		if absf(pv[i]) < 0.0001:
			continue
		var k: float = 1.0 if absf(pre[i]) < 0.01 else clampf(after[i] / pre[i], 0.0, 1.0)
		out[i] = after[i] - pv[i] * k
	return out


## True while the Lodestone is in hand: immune to pulls and to its own slam's shockwave (docs/MAP4_FERNFLUG.md 8.2).
func lodestone_ballast() -> bool:
	var w: WeaponInstance = weapons.current() if weapons != null else null
	return w != null and w.data.has("gravity")


## True while a jump pressed in the air could still catch a ledge (the mantle wins over Skyhook's hop).
func _mantle_air_catching() -> bool:
	return mantling


## Hold and release are separate reliable events. Only an accepted, nonlethal
## hit starts a hold. A missed release packet cannot lock movement indefinitely.
## T-421 (UPDATE 36 §8): shaking hands: a nudge to the gun's look sway only (the view does not move).
func shake_hands(v: Vector2) -> void:
	_look_delta += v
	if smooth_view:
		_look_frame += v


## T-420: a carry that allows no aiming down the sights (the snatching Nachtmahr: you fire from the hip at its face).
func _carry_no_ads() -> bool:
	return carry != null and is_instance_valid(carry) and carry.has_meta(&"no_ads")


func can_be_caught() -> bool:
	return _sprinter_lock <= 0.0 and is_alive() and not spectating and not noclip and carry == null \
		and not mantling and not diving and not Takedowns.blocks_grab(self) \
		and not has_status(&"boss_grab") and not has_status(&"kielholer_grab")


func sprinter_held() -> bool:
	return _sprinter_hold > 0.0 and is_alive() and not spectating and carry == null and not Takedowns.blocks_grab(self)


## `hold` > 0: an ambusher's longer clutch (T-419), with the struggle (`ambush_held`, `struggle()`).
func _catch_sprinter(at: Vector3, hold: float = -1.0) -> void:
	if not can_be_caught():
		return
	var g: Dictionary = GLData.table("anim")["attack"]["grab"]
	_sprinter_anchor = at
	_sprinter_hold = (hold + 0.4) if hold > 0.0 else float(g.seconds) + 0.4
	_sprinter_lock = maxf(float(g.regrab_s), _sprinter_hold + 1.0)
	ambush_held = hold > 0.0
	struggle_presses = 0
	if not is_local and not is_bot:
		return
	_end_slide(false)
	wallrunning = false
	sprinting = false
	_lunge_t = 0.0
	_jump_buf = 0.0
	_mantle_buffer = 0.0
	velocity = Vector3.ZERO
	if is_local:
		AudioDirector.focus_grab()
		var scale: float = camera_motion_scale()
		kick_camera(float(g.pitch_deg) * scale, float(g.yaw_deg) * scale, 0.0, float(g.recover), 0.3 * scale, 0.0)


func sprinter_pull(delta: float, g: Dictionary) -> void:
	kick_camera(float(g.pitch_deg) * 2.5 * delta * camera_motion_scale(), 0.0, 0.0, float(g.recover), 0.0, 0.0)


func release_sprinter(away: Vector3) -> void:
	var toss: bool = sprinter_held() and not away.is_zero_approx()
	_sprinter_hold = 0.0
	if ambush_held and is_local:
		shaken_t = float(GLData.table("fear").get("ambush", {}).get("shaken_s", 5.0))   # T-421: the hands after
	ambush_held = false
	if not is_local and not is_bot:
		_forward(&"sprinter_release", [away if toss else Vector3.ZERO])
		return
	if not toss:
		return
	var g: Dictionary = GLData.table("anim")["attack"]["grab"]
	_sprinter_flight = 1.0
	velocity = away.normalized() * float(g.throw_mps) + Vector3.UP * float(g.lift_mps)
	_fall_top_y = global_position.y
	if is_local:
		AudioDirector.play_2d("dive_whoosh", -5.0)
		kick_camera(6.0 * camera_motion_scale(), 0.0, 0.0, 10.0, 0.0, 0.0)


## T-419: one heave against an ambusher's grip (Use, mashed). The host counts it (FearDirector.struggle); a client
## asks the host through the Deep's director. A held bot's brain calls it too.
func struggle() -> void:
	if not ambush_held:
		return
	struggle_presses += 1
	if is_local and not is_bot:
		AudioDirector.play_2d("ambush_struggle", -9.0, 0.08)
		kick_camera(randf_range(-1.2, 1.2) * camera_motion_scale(), randf_range(-1.6, 1.6) * camera_motion_scale(), 0.0, 14.0, 0.06 * camera_motion_scale(), 0.0)
	get_tree().call_group(&"fear_director", &"struggle", player_id)


func _clear_sprinter() -> void:
	_sprinter_hold = 0.0
	ambush_held = false
	_sprinter_flight = 0.0
	_sprinter_ground = 0.0


## The normal action loop still runs during the clutch so a melee hit can break it.
## The floor contact, not a timer, fires the impact and starts the short get-up.
func _sprinter_move(delta: float) -> void:
	var g: Dictionary = GLData.table("anim")["attack"]["grab"]
	_lunge_t = 0.0
	if _sprinter_flight > 0.0:
		_sprinter_flight = maxf(0.0, _sprinter_flight - delta)
		velocity.y -= GameState.g_player() * delta
		_fall_top_y = maxf(_fall_top_y, global_position.y)
		move_and_slide()
		_was_on_floor = is_on_floor()
		if _was_on_floor:
			_sprinter_flight = 0.0
			_sprinter_ground = float(g.ground_s)
			velocity = Vector3.ZERO
			_fall_damage_landing(_fall_top_y - global_position.y)
			if is_local:
				AudioDirector.play_2d("sprinter_slam")
				_footstep(-6.0)   # the floor underneath the thud
				var scale: float = camera_motion_scale()
				kick_camera(-11.0 * scale, 0.0, 0.0, 9.0, 0.62 * scale, 0.0)
				_punch_roll = deg_to_rad(13.0)
			else:
				AudioDirector.play_3d("sprinter_slam", global_position)
		return
	var pull := Vector3.ZERO
	if _sprinter_hold > 0.0:
		if is_local and Net.is_client():
			sprinter_pull(delta, g)
		var to_grip: Vector3 = _sprinter_anchor - global_position
		to_grip.y = 0.0
		pull = to_grip.normalized() * clampf((to_grip.length() - float(g.hold_m)) / delta, 0.0, float(g.pull_mps))
	else:
		var prone_cfg: Dictionary = _mv["prone"]
		_shape_toward(float(prone_cfg.height), float(prone_cfg.eye), delta)
		_sprinter_ground = maxf(0.0, _sprinter_ground - delta)
	velocity = pull + Vector3.UP * (minf(velocity.y, 0.0) - GameState.g_player() * delta)
	move_and_slide()
	_was_on_floor = is_on_floor()


## The host simulates attackers. The owner resolves health and dismounts, so forward
## the attack category too. Sprinter grabs already carry their origin over the wire.
func take_hit(amount: float, _source: Node, catch_from: Vector3 = Vector3.INF, hold: float = -1.0, enemy_hit: bool = false) -> void:
	if downed or spectating or GameState.phase != GameState.Phase.PLAYING:
		return
	enemy_hit = enemy_hit or _source is Zombie or catch_from.is_finite()
	if enemy_hit and _enemy_grace_t > 0.0:
		return
	for c: Callable in hit_interceptors:   # UPDATE 25 (T-355): a held body takes the hit (the callable checks who decides)
		if c.is_valid() and bool(c.call(self, amount, _source)):
			return
	if not is_local and not is_bot:
		if enemy_hit and amount > 0.0:
			_enemy_grace_t = float(_cfg.get("enemy_hit_grace_s", 0.4))
		Economy.bonuses.note_hit(player_id)   # T-078: the host never sees this hit land; it still spoils a clean round
		if catch_from.is_finite():
			_catch_sprinter(catch_from, hold)
			_forward(&"sprinter_hit", [amount, catch_from, hold])
		else:
			_forward(&"hit", [amount, enemy_hit])   # the owner applies it (their health is theirs, D-065)
		return
	if GameState.god_mode and is_local:
		GLBus.player_damaged.emit(player_id, 0.0)
		return
	if is_bot:
		amount *= bot_damage_mult
	amount = PerkManager.filter_hit(self, amount)   # perk tiers: iron skin, revive window, sprint dodge (T-075)
	if amount <= 0.0:
		return
	if enemy_hit:
		_enemy_grace_t = float(_cfg.get("enemy_hit_grace_s", 0.4))
	hp -= amount
	_since_hit = 0.0
	_shake = maxf(_shake, 0.35)
	if is_local:
		_damage_punch(amount)
	if is_bot:
		AudioDirector.play_3d("player_hurt", global_position + Vector3.UP * 1.3, -6.0)
	else:
		AudioDirector.play_2d("player_hurt", -2.0)
	GLBus.player_damaged.emit(player_id, amount)
	if hp <= 0.0:
		hp = 0.0
		down()
	elif catch_from.is_finite():
		_catch_sprinter(catch_from, hold)


func down() -> void:
	_clear_sprinter()
	if downed:
		return
	if not is_local and not is_bot:
		_forward(&"down", [])
		return
	downed = true
	sprinting = false
	sliding = false
	mantling = false
	prone = false
	_cancel_dive()   # T-351
	_slide_k = 0.0
	velocity = Vector3.ZERO
	_set_heartbeat(false)
	_hold_t = 0.0
	interact_progress = 0.0
	_set_hold_node(null)
	if not GameState.is_solo() or is_companion:
		_enter_last_stand()
	else:
		var tw: Tween = create_tween()
		tw.tween_property(head, "position:y", 0.35, 0.6).set_trans(Tween.TRANS_QUAD)
		tw.parallel().tween_property(camera, "rotation:z", 0.5, 0.6)
	if Net.is_client():
		if Net.session != null:
			Net.session.report_downed()   # the host decides, then relays player_downed to everyone
	else:
		GLBus.player_downed.emit(player_id)


## Co-op last stand: crawl, keep shooting with a pistol, wait for a teammate (GDD §3).
func _enter_last_stand() -> void:
	last_stand = true
	crouching = false
	weapons.enter_last_stand()
	if is_bot:
		AudioDirector.play_3d("player_hurt", global_position + Vector3.UP, -2.0, 0.0)
	else:
		AudioDirector.play_2d("player_hurt", 0.0, 0.0)


func _last_stand_tick(delta: float) -> void:
	var dcfg: Dictionary = _cfg.get("downed", {})
	_set_crouch_shape(true, delta, float(dcfg.get("eye_height", 0.45)))
	var input: Vector2 = Vector2.ZERO
	if not GameState.input_blocked:
		_pad_look(delta)
		input = Input.get_vector(&"move_left", &"move_right", &"move_forward", &"move_back", float(_gf("pad").get("move_deadzone", 0.2)))
	var wish: Vector3 = global_basis * Vector3(input.x, 0, input.y)
	wish.y = 0.0
	if wish.length_squared() > 1.0:
		wish = wish.normalized()
	var spd: float = float(dcfg.get("crawl_speed", 0.9))
	velocity.x = wish.x * spd
	velocity.z = wish.z * spd
	velocity.y = -0.5 if is_on_floor() else velocity.y - GameState.g_player() * delta
	move_and_slide()
	for e: Variant in _status.keys():
		_status[e] = maxf(0.0, float(_status[e]) - delta)
	if GameState.input_blocked:
		_update_camera(delta)
		return
	var intent: Dictionary = _gather_intent()
	for k: String in ["melee", "lethal_held", "tactical", "swap", "alt_fire"]:
		intent[k] = false
	intent["slot"] = -1
	intent["sprinting"] = false
	weapons.tick(delta, intent)
	_update_camera(delta)
func health_fraction() -> float:
	return hp / max_hp


## Second Wind (solo): lie downed for `seconds`, then get up at full health with nearby zombies knocked back.
func begin_self_revive(seconds: float) -> void:
	get_tree().create_timer(seconds).timeout.connect(_finish_self_revive)


func _finish_self_revive() -> void:
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir != null:
		for z: Zombie in dir.active_zombies():
			if z.global_position.distance_to(global_position) < 4.0:
				z.take_damage(0.0, &"torso", &"second_wind", 0, &"melee")
	revive(player_id)


func revive(by_player: int) -> void:
	if not downed:
		return
	_get_up()
	# A client's revive was decided (and announced) by the host; offline / host-local it's announced here.
	if not Net.is_client():
		GLBus.player_revived.emit(player_id, by_player)


func _get_up() -> void:
	var pt: int = BotProf.t()   # T-385: a measured site (hitch_probe)
	_get_up_now()
	BotProf.add(&"revive.get_up", pt)


func _get_up_now() -> void:
	downed = false
	hp = max_hp
	_since_hit = 99.0
	_enemy_grace_t = 0.0
	if last_stand:
		last_stand = false
		weapons.exit_last_stand()
		_eye = EYE_CROUCH
		crouching = true   # stands up out of the crawl next frame (or stays crouched under a low roof)
		return
	var tw: Tween = create_tween()
	tw.tween_property(head, "position:y", _eye, 0.5).set_trans(Tween.TRANS_QUAD)
	tw.parallel().tween_property(camera, "rotation:z", 0.0, 0.5)


## Co-op: the bleed-out timer ran out. Everything is lost; watch a teammate until the next round.
func bleed_out() -> void:
	if spectating:
		return
	downed = true
	last_stand = false
	spectating = true
	velocity = Vector3.ZERO
	weapons.clear_for_spectate()
	collision_layer = 0
	_set_heartbeat(false)


## Co-op: back in at the start of a round with the starting loadout (GDD §3).
func respawn_at(xf: Transform3D) -> void:
	spectating = false
	downed = false
	last_stand = false
	collision_layer = LAYER_PLAYER
	global_transform = xf
	velocity = Vector3.ZERO
	max_hp = float(PerkManager.stat(player_id, "max_health", float(_cfg["max_health"]))) * hp_scale
	hp = max_hp
	_since_hit = 99.0
	_enemy_grace_t = 0.0
	_status.clear()
	_eye = EYE_STAND
	crouching = false
	prone = false
	mantling = false
	_cancel_dive()   # T-351
	camera.rotation.z = 0.0
	weapons.reset_loadout()
	if is_local:
		camera.current = true


## Online (T-138): a teammate's puppet on the host becomes a bot (its owner dropped and the lobby fills slots with
## bots), or hands the body back when the owner rejoins. Same setup as a bot spawned at the start (_ready_remote).
func become_bot(on: bool) -> void:
	if is_local or is_bot == on:
		return
	is_bot = on
	if on:
		add_to_group(&"bots")
		collision_mask = MASK_MOVE
		floor_max_angle = deg_to_rad(46.0)
		floor_snap_length = 0.35
		if not GLBus.player_status.is_connected(_on_player_status):
			GLBus.player_status.connect(_on_player_status)
	else:
		remove_from_group(&"bots")
		collision_mask = 0
		velocity = Vector3.ZERO
		if GLBus.player_status.is_connected(_on_player_status):
			GLBus.player_status.disconnect(_on_player_status)
	if interp == null:
		interp = InterpBuffer.new()


## Online (T-138): a dropped player's body steps out of the match while its owner may still rejoin: hidden, no
## collision, out of the "players" group the zombies hunt. `false` brings it back.
func set_away(on: bool) -> void:
	away = on
	visible = not on
	if on:
		remove_from_group(&"players")
		collision_layer = 0
	else:
		if not is_in_group(&"players"):
			add_to_group(&"players")
		collision_layer = LAYER_PLAYER
	set_physics_process(not on)


## Host -> owner: a call that has to run on the player's own machine (see take_hit / apply_status).
func _forward(op: StringName, args: Array) -> void:
	if Net.session != null:
		Net.session.send_player_op(player_id, op, args)


# ---------------------------------------------------------------- remote (puppet) update

func _remote_tick(delta: float) -> void:
	if interp == null or not interp.sample(Net.session.render_time_ms() if Net.session != null else float(Time.get_ticks_msec())):
		return
	var prev: Vector3 = _net_at if _net_at.is_finite() else global_position   # (T-588: the last place the network gave: a train draws a rider's body between ticks, Train._draw_guests)
	global_position = interp.pos
	_net_at = interp.pos
	rotation.y = interp.yaw
	head.rotation.x = interp.pitch
	net_flags = interp.flags
	var crouched: bool = (net_flags & NetMatch.PF_CROUCH) != 0
	head.position.y = EYE_CROUCH if crouched else EYE_STAND
	if NetMatch.flags_prone(net_flags):   # T-351: lying (prone) or in a dive's flight
		head.position.y = float((_mv.get("prone", {}) as Dictionary).get("eye", 0.6))
	elif NetMatch.flags_diving(net_flags):
		head.position.y = float(_dive_cfg().get("eye", 0.85))
	velocity = (global_position - prev) / maxf(delta, 0.0001)   # literal-ok: an epsilon (no division by zero / a near-zero test), not a tunable
	if not Net.is_host():
		downed = (net_flags & (NetMatch.PF_DOWNED | NetMatch.PF_SPECTATE)) != 0
	spectating = (net_flags & NetMatch.PF_SPECTATE) != 0
	collision_layer = 0 if spectating else LAYER_PLAYER
	if remote_body != null:
		remote_body.update_pose(delta, Vector2(velocity.x, velocity.z).length(), interp.pitch, net_flags)


## Remote: one shot/use seen on the owner's machine (muzzle flash, 3D sound, tracer).
func remote_fire(kind: int, weapon_id: StringName, origin: Vector3, end: Vector3) -> void:
	if remote_body != null:
		remote_body.fire(kind, weapon_id, origin, end)


func flash_prompt_denied() -> void:
	if not is_local:
		if not is_bot:
			_forward(&"deny", [])
		return
	prompt_denied.emit()


func _on_explosion(pos: Vector3, radius: float) -> void:
	var d: float = global_position.distance_to(pos)
	if d < radius * 3.0:
		_shake = maxf(_shake, lerpf(0.9, 0.1, d / (radius * 3.0)))


func _exit_tree() -> void:
	if is_local and not is_bot:
		if GameState.map_id == &"test_range" and get_parent() is MapRoot:
			GameState.range_end()
		RocketJump.local_armed = false   # T-294
	if _vac_fx:
		_set_vacuum_mix(false)


# ================================================================== T-294 Rocket Man: the rocket jump
# (RocketJump holds the rules and the numbers; this is the holder's state and tick. Kept apart from the movement
# code: one call from _physics_process, one signal from _ready.)

var rj_max: int = 0               # charges Rocket Man gives now (0: no rocket jump)
var rj_charges: int = 0           # charges ready
var rj_cd: float = 0.0            # seconds until the next charge comes back
var rj_fired: int = 0             # rocket jumps made this match (tests, the HUD)
var rj_test_press: bool = false   # tests: one press without Input
var _rj_air_used: bool = false    # the one air use this airtime is spent
var _rj_ready_hints: int = 0      # "ready" reminders shown this match


## The holder's tick: the charges follow the perk (bought, a tier, lost), recharge, and a press launches.
func rocket_jump_tick(delta: float) -> void:
	var human: bool = (is_local and not is_bot and not bot_driven) or pk_test
	var n: Dictionary = RocketJump.numbers(player_id) if human else {}
	var want: int = int(n.get("charges", 0))
	if want != rj_max:
		rj_charges = want if rj_max <= 0 else clampi(rj_charges + (want - rj_max), 0, want)
		rj_max = want
		if rj_charges >= rj_max:
			rj_cd = 0.0
	if is_local and not is_bot and not bot_driven:
		RocketJump.local_armed = rj_max > 0
	if rj_max <= 0:
		rj_test_press = false
		return
	if rj_charges < rj_max:
		var before: int = rj_charges
		var r: Array = RocketJump.recharge(rj_charges, rj_max, rj_cd, float(n["cooldown"]), delta)
		rj_charges = int(r[0])
		rj_cd = float(r[1])
		if rj_charges > before and before == 0:
			_rocket_hint_ready()
	if is_on_floor():
		_rj_air_used = false
	var pressed: bool = rj_test_press or (InputMap.has_action(RocketJump.ACTION) and Input.is_action_just_pressed(RocketJump.ACTION))
	rj_test_press = false
	if pressed:
		try_rocket_jump()


## A rocket jump now, if a charge is ready and the body may fly: true when it launched.
func try_rocket_jump() -> bool:
	var n: Dictionary = RocketJump.numbers(player_id)
	if n.is_empty() or rj_charges <= 0 or carry != null or mantling or downed or noclip or diving or _getup_t > 0.0 or not (_pk_on() or bot_driven):
		return false   # (T-351: not out of a dive's flight or its get-up; T-406: the bot-mode agent's press, BotRocketJump, which guards its own landing)
	if GameState.phase != GameState.Phase.PLAYING and not pk_test:
		return false
	var grounded: bool = is_on_floor() or _coyote_t > 0.0
	if not grounded and _rj_air_used:
		AudioDirector.play_2d("deny", -8.0)
		return false
	if sliding:
		_end_slide(false)
	if prone:
		_set_prone(false)
	crouching = false
	if wallrunning:
		_end_wallrun(true)
	var input: Vector2 = _mi.move if _mi != null else Vector2.ZERO
	var wish: Vector3 = global_basis * Vector3(input.x, 0.0, input.y)
	var v: Vector3 = RocketJump.launch_velocity(wish, -global_basis.z, n, not grounded)
	var h: Vector3 = Vector3(v.x, 0.0, v.z)
	# the horizontal throw holds through the lift-off (the lunge runs before the floor's friction), then air control
	_lunge_t = 0.22
	_lunge_vel = h
	_air_cap = maxf(_air_cap, h.length())
	velocity.x = h.x
	velocity.z = h.z
	velocity.y = maxf(velocity.y, v.y)
	_coyote_t = 0.0
	_jump_buf = 0.0
	_mantle_air = true   # a rocket jump forward into a ledge still catches it
	if not grounded:
		_rj_air_used = true
	rj_charges -= 1
	if rj_cd <= 0.0:
		rj_cd = float(n["cooldown"])
	rj_fired += 1
	pk_mark_chain()   # T-292's guard: a roof or a shut zone sends the landing back
	_shake = maxf(_shake, 0.35)
	weapons.on_jump()
	GLBus.player_jumped.emit(player_id, global_position)
	PerkManager.note_proc(player_id, &"rocket_man", &"rocket_jump")
	AudioDirector.play_2d("gun_launcher", -4.0, 0.06)
	_rocket_blast(n)
	if not pk_test and not bot_driven:
		RocketJump.count_use()   # (T-406: the agent's presses don't use up the owner's "ready" reminders)
	return true


## The take-off: a blast of the holder's own at their feet (their Rocket Man immunity keeps it off them); what it
## leaves standing reels (not the bosses). A co-op guest's hits go to the host as every explosion's do.
func _rocket_blast(n: Dictionary) -> void:
	var at: Vector3 = global_position + Vector3.UP * 0.15
	var cfg: Dictionary = RocketJump.blast_cfg(n, float(RoundManager.current_health()))
	Explosion.detonate(self, at, cfg, player_id, &"rocket_jump")
	var reach: float = float(cfg["radius"]) * PerkManager.explosive_mults(player_id).y
	var dir: ZombieDirector = get_tree().get_first_node_in_group(&"director") as ZombieDirector
	if dir == null:
		return
	for z: Zombie in dir.active_zombies():
		if z.is_active() and not PerkManager.OVERCLOCK_BOSSES.has(String(z.enemy_id)) and z.global_position.distance_to(global_position) <= reach:
			z.force_stagger()


func _rocket_hud() -> Hud:
	return get_tree().get_first_node_in_group(&"hud") as Hud


## Bought: the how-to, with the key bound now on the device in use.
func _on_perk_bought_rj(pid: int, perk_id: StringName) -> void:
	if pid != player_id or perk_id != &"rocket_man" or not is_local or is_bot:
		return
	var hud: Hud = _rocket_hud()
	if hud != null:
		hud.show_banner(RocketJump.howto_text(GLSettings.using_pad), 7.0)


## A charge is back after the holder ran dry: a short reminder, the first few times.
func _rocket_hint_ready() -> void:
	if not is_local or is_bot or bot_driven or _rj_ready_hints >= RocketJump.READY_HINTS_PER_MATCH or RocketJump.uses() >= RocketJump.READY_HINT_USES:
		return
	_rj_ready_hints += 1
	var hud: Hud = _rocket_hud()
	if hud != null:
		hud.show_banner(RocketJump.ready_text(GLSettings.using_pad), 2.5)
