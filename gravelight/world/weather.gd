class_name Weather
extends Node3D
## T-600: weather that changes during a match (the owner, 28 December: "Add dynamic weather"). Each round has one
## kind (clear, flurries, snow, mist, gale, blizzard) and the sky moves from the last one to it over `ease_seconds`.
## Which kind follows which is a chain in data/gravelight/weather.json (a blizzard comes out of a gale and blows
## itself out), dealt from the match seed and the round alone, so every co-op peer has the same weather and nothing
## is sent. Round 1 is the map as it was built.
##
## Presentation only: no rule, zombie or bot reads it. What it moves:
##   snow    how much of the map's own Snowfall is drawn, and of the flakes round the camera (VfxAtmosphere)
##   storm   driven snow and low drift round the camera, out of doors only (built here)
##   wind    MapAmbience.weather_wind: harder and more frequent gusts, the sign, doors, curtains; and a wind's sound
##   fog     the Environment's fog times the kind's factor, held under `fog_cap` so a player still sees what comes.
##           Other scripts own the fog (LookZones, CombatFog, a boss): `clean_fog` gives them their own value back
##   light   DayCycle.overcast (the cloud takes part of the moon or sun) and the sky dome's cloud cover
## Dev: the console's `weather <kind|auto>`, or `-- --weather=<kind>`.

const CONFIG: String = "res://data/gravelight/weather.json"
const NODE_NAME: String = "Weather"
const CHANNELS: PackedStringArray = ["snow", "wind", "fog", "dark", "cover", "storm"]
const STEP: float = 0.01            # the blend is written in steps of this, not every frame
const WIND_DIR: Vector3 = Vector3(1.0, 0.0, 0.3)   # as MapAmbience's gusts lean the snow
const SKY_Y: float = 60.0           # a camera higher than this is flying: FlightView has the sky then

## Environment instance id -> {"base": the fog other scripts want, "wrote": what is on it} (Vector2: fog, volumetric).
static var _fog: Dictionary = {}

var cfg: Dictionary = {}
var rules: Dictionary = {}
var map: Node
var env: Environment
var cycle: DayCycle
var kind: String = ""
var held: String = ""               # dev: this kind whatever the round
var now: Dictionary = {}            # channel -> value in use
var _from: Dictionary = {}
var _to: Dictionary = {}
var _k: float = 1.0
var _applied_k: float = -1.0
var _round: int = -1
var _streaks: GPUParticles3D
var _drift: GPUParticles3D
var _wind: AudioStreamPlayer
var _air: VfxAtmosphere
var _look_t: float = 0.0
var _sky: ShaderMaterial


# ================================================================== pure rules (unit-tested)

## The chain for `map_id` ({} when that map has no weather); `like` borrows another map's.
static func rules_for(c: Dictionary, map_id: String) -> Dictionary:
	var maps: Dictionary = c.get("maps", {})
	var r: Dictionary = maps.get(map_id, {})
	if r.has("like"):
		return (maps.get(str(r["like"]), {}) as Dictionary).merged(r)
	return r


## 0..1 from the seed and the round, the same on every machine.
static func roll(match_seed: int, round_number: int) -> float:
	var x: int = (match_seed & 0x7fffffff) ^ (round_number * 0x9e3779b1 & 0xffffffff)
	x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff
	x = ((x ^ (x >> 16)) * 0x45d9f3b) & 0xffffffff
	x = x ^ (x >> 16)
	return float(x & 0xffffff) / float(0x1000000)


## The kind of round `r`: the chain walked from round 1. A storm that may not come yet leaves its place to the others.
static func kind_for(match_seed: int, r: int, m: Dictionary, storms: Array) -> String:
	var k: String = str(m.get("first", ""))
	for i: int in range(int(m.get("calm_rounds", 1)) + 1, r + 1):
		var next: Dictionary = (m.get("next", {}) as Dictionary).get(k, {})
		var sum: float = 0.0
		var open: Dictionary = {}
		for n: Variant in next:
			if not (storms.has(n) and i < int(m.get("storm_from_round", 1))):
				open[n] = float(next[n])
				sum += float(next[n])
		var at: float = roll(match_seed, i) * sum
		for n: Variant in open:
			at -= float(open[n])
			if at < 0.0:
				k = str(n)
				break
	return k


## The fog for a map's own `base` under a factor, never thicker than `cap` (or than the map had it).
static func fog_at(base: Vector2, factor: float, cap: Vector2) -> Vector2:
	return (base * factor).min(cap.max(base))


## The fog the map's other scripts put on `e`, without the weather's share.
static func clean_fog(e: Environment) -> Vector2:
	var actual: Vector2 = Vector2(e.fog_density, e.volumetric_fog_density)
	var f: Dictionary = _fog.get(e.get_instance_id(), {})
	return f["base"] if not f.is_empty() and actual == f["wrote"] else actual


# ================================================================== the node

static func attach(map_root: Node) -> Weather:
	if map_root == null or map_root.get_node_or_null(NODE_NAME) != null:
		return null
	var c: Dictionary = GLData.load_json(CONFIG)
	var r: Dictionary = rules_for(c, str(map_root.get("map_id")))
	if r.is_empty():
		return null
	var w: Weather = Weather.new()
	w.name = NODE_NAME
	w.cfg = c
	w.rules = r
	w.map = map_root
	map_root.add_child(w)
	return w


static func of(map_root: Node) -> Weather:
	return map_root.get_node_or_null(NODE_NAME) as Weather if map_root != null else null


func _ready() -> void:
	add_to_group(&"weather")
	process_priority = 990   # after the scripts that own the fog, before DayCycle reads `overcast`
	cycle = DayCycle.of(map)
	var we: WorldEnvironment = map.find_child("WorldEnvironment", true, false) as WorldEnvironment
	env = we.environment if we != null else null
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--weather="):
			hold(a.substr(10))
	var s: Dictionary = cfg.get("storm", {})
	var q: float = float(Effects.quality().get("near_snow", 1.0)) * Snowfall.density_scale
	_streaks = _driven("Streaks", int(float(s["amount"]) * q), float(s["flake"]), 0.0, Color(0.88, 0.9, 0.96, 0.85), Vector2(1.2, 3.0), 0.0055)
	((_streaks.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("streak", (WIND_DIR.normalized() + Vector3(0, -0.14, 0)) * float(s.get("streak", 8.0)))
	_drift = _driven("Drift", int(float(s["drift_amount"]) * q), float(s["drift_flake"]), 1.0, Color(0.8, 0.84, 0.92, float(s.get("drift_alpha", 0.16))), Vector2(3.5, 8.0), 0.2)
	((_drift.draw_pass_1 as QuadMesh).material as ShaderMaterial).set_shader_parameter("streak", WIND_DIR.normalized() * float(s.get("drift_streak", 3.0)))


func _exit_tree() -> void:
	if env != null:
		var base: Vector2 = clean_fog(env)
		env.fog_density = base.x
		env.volumetric_fog_density = base.y
		_fog.erase(env.get_instance_id())
	if is_instance_valid(cycle):
		cycle.overcast = 0.0


## Dev: holds `k` ("" or "auto" gives the rounds their weather back).
func hold(k: String) -> bool:
	if k == "" or k == "auto":
		held = ""
		_round = -1
		return true
	if not (cfg.get("kinds", {}) as Dictionary).has(k):
		return false
	held = k
	_round = -1
	return true


## Lands on the kind at once (captures, a join in progress).
func snap() -> void:
	_k = 1.0
	_applied_k = -1.0


func _process(delta: float) -> void:
	var r: int = maxi(1, RoundManager.current_round)
	if r != _round:
		_round = r
		_turn_to(held if held != "" else kind_for(QuestManager.match_seed, r, rules, cfg.get("storms", [])))
	if _k < 1.0:
		_k = minf(1.0, _k + delta / maxf(0.1, float(cfg.get("ease_seconds", 40.0))))
	if _k != _applied_k and (_k == 1.0 or absf(_k - _applied_k) >= STEP):
		_applied_k = _k
		var u: float = smoothstep(0.0, 1.0, _k)
		for c: String in CHANNELS:
			now[c] = lerpf(float(_from[c]), float(_to[c]), u)
		_apply()
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 0.5
		_look_again()
	_write_fog()
	_follow(delta)


func _turn_to(k: String) -> void:
	if k == kind:
		return
	var first: bool = kind == ""
	kind = k
	_to = ((cfg["kinds"] as Dictionary)[k] as Dictionary).duplicate()
	_from = _to if first else now.duplicate()
	_k = 1.0 if first else 0.0
	_applied_k = -1.0
	print("[weather] round %d: %s" % [_round, k])


## The values that hold until the next step.
func _apply() -> void:
	get_tree().call_group(&"snowfall", &"set_fall", float(now["snow"]))
	if is_instance_valid(_air):
		_air.set_fall(float(now["snow"]))
	if is_instance_valid(cycle):
		cycle.overcast = float(now["dark"])
	for a: Node in get_tree().get_nodes_in_group(&"map_ambience"):
		if a is MapAmbience and map.is_ancestor_of(a):
			(a as MapAmbience).weather_wind = float(now["wind"])
	_cover()


## Twice a second: what was built or streamed in since the last step gets the weather too.
func _look_again() -> void:
	if not is_instance_valid(_air):
		_air = map.get_node_or_null("VfxAtmosphere") as VfxAtmosphere
		if _air != null:
			_air.set_fall(float(now["snow"]))
	get_tree().call_group(&"snowfall", &"set_fall", float(now["snow"]))
	_cover()


func _cover() -> void:
	if _sky == null:
		var land: Landscape = Landscape.find(get_tree())
		if land == null or not land.sky_mat is ShaderMaterial:
			return
		_sky = land.sky_mat as ShaderMaterial
	var cam: Camera3D = get_viewport().get_camera_3d()
	if cam != null and cam.global_position.y < SKY_Y and _sky.get_shader_parameter(&"cloud_cover") != now["cover"]:
		_sky.set_shader_parameter(&"cloud_cover", now["cover"])


## How much of the open air the camera is in: 1 under the sky, `indoor_share` in a room, 0 below ground.
func open_share() -> float:
	if not is_instance_valid(cycle):
		return 1.0
	return lerpf(1.0, float(cfg.get("indoor_share", 0.4)), cycle.indoor) * (1.0 - cycle.depth)


func _write_fog() -> void:
	if env == null or env.fog_mode == Environment.FOG_MODE_DEPTH:
		return
	var base: Vector2 = clean_fog(env)
	var cap: Array = cfg.get("fog_cap", [0.034, 0.042])
	var want: Vector2 = fog_at(base, snappedf(lerpf(1.0, float(now["fog"]), open_share()), STEP), Vector2(float(cap[0]), float(cap[1])))
	var f: Dictionary = _fog.get(env.get_instance_id(), {})
	if not f.is_empty() and f["base"] == base and f["want"] == want and Vector2(env.fog_density, env.volumetric_fog_density) == f["wrote"]:
		return
	env.fog_density = want.x
	env.volumetric_fog_density = want.y
	_fog[env.get_instance_id()] = {"base": base, "want": want, "wrote": Vector2(env.fog_density, env.volumetric_fog_density)}


# ================================================================== driven snow and the wind's sound

func _driven(node_name: String, amount: int, flake: float, low: float, tint: Color, fade: Vector2, angle: float) -> GPUParticles3D:
	var s: Dictionary = cfg["storm"]
	var e: Array = s["extents"]
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = node_name
	p.amount = maxi(8, amount)
	p.lifetime = float(s["lifetime"])
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-40, -15, -40), Vector3(80, 30, 80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.emitting = false
	p.set_meta(&"low", low)
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(float(e[0]), float(e[1]) if low <= 0.0 else 0.25, float(e[2]))
	pm.direction = WIND_DIR.normalized() + (Vector3(0, -0.14, 0) if low <= 0.0 else Vector3.ZERO)
	pm.spread = 7.0 if low <= 0.0 else 4.0
	pm.initial_velocity_min = float((s["speed"] as Array)[0])
	pm.initial_velocity_max = float((s["speed"] as Array)[1])
	pm.gravity = Vector3(0, -0.8, 0) if low <= 0.0 else Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.8
	pm.turbulence_noise_scale = 5.0
	pm.scale_min = 0.6
	pm.scale_max = 1.5
	p.process_material = pm
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(flake, flake)
	quad.material = Snowfall.flake_material(tint, flake, fade, angle)
	p.draw_pass_1 = quad
	add_child(p)
	return p


func _follow(delta: float) -> void:
	var cam: Camera3D = get_viewport().get_camera_3d()
	var storm: float = float(now["storm"])
	var out: bool = cam != null and storm > 0.02 and is_instance_valid(_air) and _air.outdoors() and cam.global_position.y < SKY_Y
	for p: GPUParticles3D in [_streaks, _drift]:
		if p.emitting != out:
			p.emitting = out
		if not out:
			continue
		p.amount_ratio = clampf(storm, 0.05, 1.0)
		# upwind of the camera, so the flakes are crossing it halfway through their life
		p.global_position = cam.global_position - WIND_DIR.normalized() * 8.0 + Vector3.UP * (1.5 if float(p.get_meta(&"low")) <= 0.0 else -1.45)
	var db: Array = cfg.get("wind_db", [-34.0, -15.0])
	var w: float = float(now["wind"]) * (1.0 - (cycle.depth if is_instance_valid(cycle) else 0.0))
	if w > 0.3:
		if _wind == null:
			_wind = AudioDirector.make_loop_2d("weather_wind", self, -60.0)
		if _wind != null:
			if not _wind.playing:
				_wind.play()
			var want: float = lerpf(float(db[0]), float(db[1]), (w - 0.3) / 0.7)
			if is_instance_valid(cycle):
				want += float(cfg.get("indoor_db", -9.0)) * cycle.indoor
			_wind.volume_db = move_toward(_wind.volume_db, want, delta * 12.0)
	elif _wind != null and _wind.playing:
		_wind.volume_db = move_toward(_wind.volume_db, -60.0, delta * 8.0)
		if _wind.volume_db <= -59.0:
			_wind.stop()


## The dev overlay, the console, the tests.
func describe() -> String:
	return "%s%s, snow %.2f wind %.2f fog x%.2f storm %.2f" % [kind, " (held)" if held != "" else "", now.get("snow", 0.0), now.get("wind", 0.0), now.get("fog", 1.0), now.get("storm", 0.0)]
