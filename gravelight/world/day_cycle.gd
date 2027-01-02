class_name DayCycle
extends Node3D
## The day (T-259; the owner: "have the map slowly become daytime, one day is 24 rounds on all maps").
## Every round is one hour: round 1 is the map as it was authored (the night), the sky greys from round 6, the sun
## rises in round 7, stands at noon in round 13, sets in round 19, and round 25 is round 1's night again. The hour on
## screen follows the round's hour slowly (`seconds_per_hour`), so a new round never snaps the light.
## Presentation only: nothing here is read by gameplay, and every co-op peer runs its own from the shared round.
##
## What it drives, all from data/gravelight/day_cycle.json (`defaults`, then `maps.<map id>`):
##   the key light   the map's "Moon" DirectionalLight3D is the moon at night (its authored direction, colour and
##                   energy, untouched) and the sun by day (on an arc east -> south -> west, warm at the horizon);
##                   the swap happens in the dark between moonset and first light
##   the air         ambient colour and energy, fog colour and exposure of the map's Environment, blended OVER
##                   whatever the map's other lighting scripts write (DepthGrade, LookZones, LookGrade): each frame
##                   the value found is taken as the night value unless it is the one this node wrote last. Under a
##                   roof the camera gets `indoor_share` of the daylight, below `below_y` none (cellars, the mine)
##   the sky         the Environment's sky material and the cloud domes (Landscape.sky_mat, NightSkyDome): day
##                   colours, the moon's disc becoming the sun's, the stars, the searchlights and the town's glow
##                   fading (shader globals gl_daylight / gl_day_sky, declared in project.godot)
## The pure rules are static for the unit tests (test_day_cycle.gd).

const CONFIG: String = "res://data/gravelight/day_cycle.json"
const NODE_NAME: String = "DayCycle"
const G_DAY: StringName = &"gl_daylight"
const G_SKY: StringName = &"gl_day_sky"
const G_RIM: StringName = &"gl_night_rim"   # T-337: registered by ZombieBody.ensure_globals
## sky_dome.gdshader's defaults (a headless run cannot ask the server for them).
const DOME_DEFAULTS: Dictionary = {"moon_color": Vector3(0.55, 0.62, 0.85), "moon_gain": 1.9, "deck_light": 0.05,
	"moon_size": 0.021, "moon_dir": Vector3(0.36, 0.64, 0.68), "high_veil": 0.4}

static var _cfg_cache: Dictionary = {}

var cfg: Dictionary = {}
var map: Node
var env: Environment
var key: DirectionalLight3D
## The hour on screen, 0..24 (0 = midnight, 12 = noon).
var hour: float = 0.0
## Dev / captures: >= 0 holds the hour there (hold_hour).
var held_hour: float = -1.0
## What the last frame used (the dev overlay, the tests): day, sun, moon, twilight 0..1.
var now: Dictionary = {"day": 0.0, "sun": 0.0, "moon": 1.0, "twilight": 0.0}
var indoor: float = 0.0
var depth: float = 0.0
## T-337: how far the camera is in the night table's below-ground tier (0..1, followed like `depth`).
var cellar: float = 0.0
## T-600: the share of the moon's or sun's light the cloud takes (Weather).
var overcast: float = 0.0
var _in_overcast: float = 0.0
var _in_cellar: float = -1.0
## T-566: the joined map's districts keep their own air (FrontAir). Each place: {origin, rect (its own frame, XZ),
## margin, cfg (its day-cycle table), levels (its night values, top level first), steps ([top, full] camera heights
## between one level and the next), fog_share}. `place` is the one the camera is at, `place_share` how much of its
## air is in (1 inside its rect, 0 `margin` metres outside), `place_y` the camera's height in it.
var places: Array[Dictionary] = []
var place: int = -1
var place_share: float = 0.0
var place_y: float = 0.0
var _in_place: Vector3 = Vector3(-1, 0, 0)

var _round_base: int = -1
var _key_basis: Basis
var _key_color: Color
var _key_energy: float = 0.0
var _key_fog: float = 1.0
var _key_wrote: float = -1.0
var _key_muted: bool = false
var _tracks: Dictionary = {}          # property -> {"base": Variant, "wrote": Variant}
var _amb_mult: float = 1.0
var _expo_mult: float = 1.0
var _skies: Array = []                # {mat, night: {name: value}, dome: bool, synced: bool}
var watch: Dictionary = {}
var _applied_hour: float = -99.0
var _roof_t: float = 0.0
var _roofed: bool = false
var _snap: bool = true
## T-265: a frame whose inputs are last frame's writes nothing. The hour stands still for the whole of a round once
## it has reached the round's hour, and the camera's share of roof and depth settles within a second or two; until
## now every frame still built the factors, parsed the file's colours, wrote five Environment values, two global
## shader values and the key light's four, and read each one back. `_settled()` is true when the hour, the roof
## and depth shares are the ones last applied and every value this node wrote is still there (another script
## writing one of them, a zone's night value or a room switching the moon off, makes the next frame a full one).
## ENV_PROPS: the Environment values _apply_air drives. SETTLE_EPS: the roof / depth share lands on its target
## once it is this near (an exponential approach never arrives by itself). HOUR_STEP: while the hour walks to the
## round's hour (80 s of every round) the light and the air follow it in steps of this many hours (0.002 h: six
## steps a second, 0.03 degrees of sun each; the sky's own step, _apply_sky, was always this), and exactly once
## more when it arrives.
const ENV_PROPS: PackedStringArray = ["ambient_light_color", "ambient_light_energy", "tonemap_exposure", "fog_light_color", "background_color"]
const SETTLE_EPS: float = 0.001
const HOUR_STEP: float = 0.002
var _at_target: bool = true
var _in_hour: float = -99.0
var _in_indoor: float = -1.0
var _in_depth: float = -1.0
var _key_basis_wrote: Basis = Basis.IDENTITY
var _key_color_wrote: Color = Color.BLACK
var _key_fog_wrote: float = -1.0
## Frames that wrote everything / frames that found nothing to write (the measuring tools, the tests).
var full_frames: int = 0
var skipped_frames: int = 0


# ================================================================== pure rules (unit-tested)

## The settings for `map_id`: the file's `defaults` with `maps.<map_id>` over them ({} when the file is missing).
static func config_for(map_id: String) -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = GLData.load_json(CONFIG)
	var out: Dictionary = (_cfg_cache.get("defaults", {}) as Dictionary).duplicate(true)
	var own: Dictionary = (_cfg_cache.get("maps", {}) as Dictionary).get(map_id, {})
	for k: Variant in own.keys():
		if str(k) == "night" and out.get(k) is Dictionary and own[k] is Dictionary:
			out[k] = (out[k] as Dictionary).merged(own[k] as Dictionary, true)   # T-337: a map's night keys over the defaults'
		else:
			out[k] = own[k]
	if nights_off():
		out.erase("night")   # T-337: `-- --nights=off` plays the authored night (the BEFORE frames, an A/B)
	return out


static var _nights_off: int = -1


## T-337: `--nights=off` among the user args (after `--`): the night table is not applied (the night as it was
## before UPDATE 23 section 7); with `--gl=night_visibility=off` on a capture that is the old look exactly.
static func nights_off() -> bool:
	if _nights_off < 0:
		_nights_off = 1 if OS.get_cmdline_user_args().has("--nights=off") else 0
	return _nights_off == 1


## T-337: is `map_id` named in the file's `maps` (the maps the day and the night table know)?
static func knows_map(map_id: String) -> bool:
	if _cfg_cache.is_empty():
		_cfg_cache = GLData.load_json(CONFIG)
	return (_cfg_cache.get("maps", {}) as Dictionary).has(map_id)


# ------------------------------------------------------------------ T-337: the night table

## The night (UPDATE 23 section 7: "it's way too dark at night"): the file's `night` block lifts the authored night
## per map instead of the scenes and the grades being edited one by one. What it does, each a pure rule:
##   moon_energy / moon_tint (+ moon_tint_amount) / moon_fog   the key light at night: energy x, colour toward a
##                         cooler moonlight, its volumetric in-scatter x (the lamp halos stay the lamps')
##   ambient_scale / ambient_floor / ambient_tint (+ amount)   the ambient: x, then never under the floor, the
##                         colour a little cooler
##   exposure_scale        the tonemap exposure x
##   fog_scale / fog_add   the fog's colour x then + (its in-scatter: the far field and the sky read as air, not as black)
## Every value blends out with the daylight exactly as the night it replaces did (the day keeps T-259's numbers), so
## dusk and dawn have no step. A missing key changes nothing.
static func night_air(prop: String, v: Variant, n: Dictionary, inside: float = 0.0, below: float = 0.0) -> Variant:
	if n.is_empty():
		return v
	match prop:
		"ambient_light_energy":
			return maxf(float(v) * float(n.get("ambient_scale", 1.0)), tiered(n, "ambient_floor", 0.0, inside, below))
		"ambient_light_color":
			# the tint and its amount in the same three tiers (a cellar has no moon: its fill may be a neutral one)
			var t_out: Color = col(n.get("ambient_tint", "#384566"), v as Color)
			var t_in: Color = col(n.get("ambient_tint_indoor", n.get("ambient_tint", "#384566")), t_out)
			var t_lo: Color = col(n.get("ambient_tint_below", n.get("ambient_tint_indoor", n.get("ambient_tint", "#384566"))), t_in)
			var tint: Color = t_out.lerp(t_in, clampf(inside, 0.0, 1.0)).lerp(t_lo, clampf(below, 0.0, 1.0))
			return (v as Color).lerp(tint, clampf(tiered(n, "ambient_tint_amount", 0.0, inside, below), 0.0, 1.0))
		"tonemap_exposure":
			return float(v) * tiered(n, "exposure_scale", 1.0, inside, below)
		"fog_light_color":
			var c: Color = (v as Color) * float(n.get("fog_scale", 1.0))
			var a: Color = col(n.get("fog_add", [0.0, 0.0, 0.0]), Color.BLACK)
			return Color(c.r + a.r, c.g + a.g, c.b + a.b, 1.0)
	return v


## The moon's orientation at night: the authored one, or (night table `moon_elevation`, degrees above the horizon)
## the same bearing at that height: a lower moon gives walls a lit and a shadow side and long shadows. The swap to
## the sun happens in the dark between moonset and first light (the moon's energy is 0 there), so no step shows.
static func night_moon_basis(authored: Basis, n: Dictionary) -> Basis:
	if not n.has("moon_elevation") and not n.has("moon_turn"):
		return authored
	var to_moon: Vector3 = authored.z   # a DirectionalLight3D shines along -Z: the moon is toward +Z
	var h: Vector3 = Vector3(to_moon.x, 0.0, to_moon.z)
	if h.length() < 0.001:
		h = Vector3(0.0, 0.0, 1.0)
	# `moon_turn`: degrees the bearing turns (about +Y), so a wall the moon lit flat on gets a raking light
	h = h.normalized().rotated(Vector3.UP, deg_to_rad(float(n.get("moon_turn", 0.0))))
	var auth_el: float = rad_to_deg(asin(clampf(to_moon.y, -1.0, 1.0)))
	var el: float = deg_to_rad(clampf(float(n.get("moon_elevation", auth_el)), 5.0, 85.0))
	var dir: Vector3 = (h * cos(el) + Vector3.UP * sin(el)).normalized()
	return Basis.looking_at(-dir, Vector3.UP)


## The zombies' night rim (`zombie_rim`, the gl_night_rim the skin and kit shaders add as a cold edge light) for a
## daylight of `day`: full at night, none by day.
static func night_rim(n: Dictionary, day: float) -> float:
	return maxf(0.0, float(n.get("zombie_rim", 0.0))) * (1.0 - clampf(day, 0.0, 1.0))


## A night value in three tiers: `<key>` out of doors, `<key>_indoor` under a roof (`inside` 0..1), `<key>_below`
## below ground (`below` 0..1: the camera under the night table's `below_y`, a cellar, the mine); a missing tier
## takes the one above it.
static func tiered(n: Dictionary, key: String, fallback: float, inside: float, below: float) -> float:
	var out_v: float = float(n.get(key, fallback))
	var in_v: float = float(n.get(key + "_indoor", out_v))
	var lo_v: float = float(n.get(key + "_below", in_v))
	return lerpf(lerpf(out_v, in_v, clampf(inside, 0.0, 1.0)), lo_v, clampf(below, 0.0, 1.0))


## The key light at night from its authored energy, colour and fog energy: [energy, colour, fog energy].
static func night_key(energy: float, c: Color, fog: float, n: Dictionary) -> Array:
	if n.is_empty():
		return [energy, c, fog]
	return [energy * float(n.get("moon_energy", 1.0)),
		c.lerp(col(n.get("moon_tint", "#8099f2"), c), clampf(float(n.get("moon_tint_amount", 0.0)), 0.0, 1.0)),
		fog * float(n.get("moon_fog", 1.0))]


## One Environment value as `_apply_air` writes it: the night value `base` (the authored one, lifted by the night
## table) moved toward the day by `k` (the daylight share in the air, 0..1). `amb_mult` / `expo_mult` are the day's
## ambient / exposure over the authored ones. Pure: the unit test samples it over dusk and dawn.
static func air_value(prop: String, base: Variant, k: float, c: Dictionary, amb_mult: float = 1.0, expo_mult: float = 1.0, inside: float = 0.0, below: float = 0.0) -> Variant:
	var n: Dictionary = c.get("night", {})
	var nv: Variant = night_air(prop, base, n, inside, below)
	match prop:
		"ambient_light_color":
			return (nv as Color).lerp(col(c.get("ambient_day", "#9eb3d1")), k)
		"ambient_light_energy":
			return lerpf(float(nv), float(base) * amb_mult, k)
		"tonemap_exposure":
			return lerpf(float(nv), float(base) * expo_mult, k)
	return nv


## T-337 night visibility (Settings > Video): the table for `level` (off / low / high) from the file's
## `night_visibility` block: {"lift": the most it adds to a black pixel (0..1 display), "knee": the display luma above
## which nothing changes, "tint": the colour of the lift}. Off (or a level the file does not have) lifts nothing.
static func night_visibility(level: String) -> Dictionary:
	if _cfg_cache.is_empty():
		_cfg_cache = GLData.load_json(CONFIG)
	var t: Dictionary = (_cfg_cache.get("night_visibility", {}) as Dictionary)
	var row: Dictionary = (t.get("levels", {}) as Dictionary).get(level, {})
	var tint: Color = col(t.get("tint", [1.0, 1.0, 1.0]), Color.WHITE)
	var tl: float = maxf(0.05, tint.r * 0.299 + tint.g * 0.587 + tint.b * 0.114)
	tint = Color(tint.r / tl, tint.g / tl, tint.b / tl)   # luma 1: `lift` is what a black pixel gains in luma
	return {"lift": float(row.get("lift", 0.0)), "knee": maxf(0.01, float(row.get("knee", 0.25))), "tint": tint}


## How much it is night for the post's night lift (0 = full day .. 1 = night): one minus the daylight on a map with a
## running day; the file's `night_fixed` on a map it names without one (der Kranich's flight, Groom Lake's first
## light, the Moon); 0 anywhere else (the menu, the reels, a map the file does not know).
static func night_weight(tree: SceneTree, map_id: String) -> float:
	if tree != null:
		for nd: Node in tree.get_nodes_in_group(&"day_cycle"):
			var d: DayCycle = (nd if is_instance_valid(nd) else null) as DayCycle
			if d == null or not is_instance_valid(d):
				continue
			if map_id != "" and is_instance_valid(d.map) and str(d.map.get("map_id")) != map_id:
				continue
			return clampf(1.0 - float(d.now.get("day", 0.0)), 0.0, 1.0)
	if map_id == "" or not knows_map(map_id):
		return 0.0
	return clampf(float(config_for(map_id).get("night_fixed", 0.0)), 0.0, 1.0)


static func reset_cache() -> void:
	_cfg_cache = {}


## The hour of round `r` (1 = the first): `start_hour`, then one day every `rounds_per_day` rounds.
static func hour_for_round(r: int, c: Dictionary) -> float:
	var per: float = maxf(1.0, float(c.get("rounds_per_day", 24)))
	return fposmod(float(c.get("start_hour", 0.0)) + float(maxi(1, r) - 1) * 24.0 / per, 24.0)


## The sun's height in degrees at `h`: `noon_elevation` at noon, the same below the horizon at midnight, on the
## horizon at 6 and 18.
static func sun_elevation(h: float, c: Dictionary) -> float:
	return -cos(h / 24.0 * TAU) * float(c.get("noon_elevation", 38.0))


## The direction TO the sun at `h` (0 = +Z north, 90 = +X east: it rises in the east, stands in the south at noon).
## The height never drops under `min_light_elevation` (a light along the ground only makes shadow noise).
static func sun_dir(h: float, c: Dictionary) -> Vector3:
	var el: float = deg_to_rad(maxf(sun_elevation(h, c), float(c.get("min_light_elevation", 4.0))))
	var az: float = h / 24.0 * TAU
	return Vector3(sin(az) * cos(el), sin(el), cos(az) * cos(el)).normalized()


## How much of each there is at `h`: `day` (the sky and the air), `sun` (the key light as the sun), `moon` (the key
## light as the authored moon), `twilight` (the warm band while the sun is on the horizon).
static func factors(h: float, c: Dictionary) -> Dictionary:
	var el: float = sun_elevation(h, c)
	var d: Array = c.get("day_span", [-12.0, 20.0])
	var s: Array = c.get("sun_span", [-1.0, 12.0])
	var m: Array = c.get("moon_span", [-14.0, -4.0])
	var tw: float = float(c.get("twilight_width", 9.0))
	var day: float = smoothstep(float(d[0]), float(d[1]), el)
	return {
		"day": day,
		"sun": smoothstep(float(s[0]), float(s[1]), el),
		"moon": 1.0 - smoothstep(float(m[0]), float(m[1]), el),
		"twilight": exp(-(el * el) / maxf(0.01, tw * tw)) * smoothstep(0.02, 0.3, day),
	}


## The next hour on screen: `cur` moves forward toward `target` by `step` hours; a gap of more than `snap_hours`
## (a join in progress, a restart, a debug jump) lands on the target at once.
static func step_hour(cur: float, target: float, step: float, snap_hours: float = 2.5) -> float:
	var gap: float = fposmod(target - cur, 24.0)
	if gap > snap_hours:
		return target
	return fposmod(cur + minf(gap, maxf(0.0, step)), 24.0)


## T-566: how much of a place's air a camera at `p` (the place's frame, XZ) gets: all of it inside `rect`, none
## `margin` metres outside it.
static func place_share_at(rect: Rect2, margin: float, p: Vector2) -> float:
	var dx: float = maxf(0.0, maxf(rect.position.x - p.x, p.x - rect.end.x))
	var dz: float = maxf(0.0, maxf(rect.position.y - p.y, p.y - rect.end.y))
	return 1.0 - smoothstep(0.0, maxf(0.01, margin), sqrt(dx * dx + dz * dz))


## T-566: a place's own night values for a camera at height `y`: its first level, blended into each next one between
## that step's two heights (Kaltenbrunn: the yard, the salt depths, the vault).
static func place_air(levels: Array, steps: Array, y: float) -> Dictionary:
	var out: Dictionary = (levels[0] as Dictionary).duplicate()
	for i: int in range(1, levels.size()):
		var step: Array = steps[i - 1]
		var k: float = smoothstep(0.0, 1.0, clampf(inverse_lerp(float(step[0]), float(step[1]), y), 0.0, 1.0))
		if k <= 0.0:
			break
		for prop: Variant in out.keys():
			out[prop] = mix_value(out[prop], (levels[i] as Dictionary)[prop], k)
	return out


## The share of the daylight the air gets for a camera `under_roof` (0..1) and `below_ground` (0..1).
static func air_share(under_roof: float, below_ground: float, c: Dictionary) -> float:
	return lerpf(1.0, float(c.get("indoor_share", 0.3)), clampf(under_roof, 0.0, 1.0)) * (1.0 - clampf(below_ground, 0.0, 1.0))


## A colour value from the file: "#rrggbb" or [r, g, b].
static func col(v: Variant, fallback: Color = Color.WHITE) -> Color:
	if v is Color:
		return v
	if v is String:
		return Color(v as String)
	if v is Array and (v as Array).size() >= 3:
		return Color(float(v[0]), float(v[1]), float(v[2]), 1.0)
	return fallback


# ================================================================== attach

## Adds the map's DayCycle (MapRoot). Nothing when the file turns the map off or the map has no key light or
## Environment of its own.
static func attach(map_root: Node) -> DayCycle:
	if map_root == null:
		return null
	var old: Node = map_root.get_node_or_null(NODE_NAME)
	if old is DayCycle:
		return old as DayCycle
	var id: String = str(map_root.get("map_id")) if map_root.get("map_id") != null else ""
	var c: Dictionary = config_for(id)
	if c.is_empty() or not bool(c.get("enabled", false)):
		return null
	var we: WorldEnvironment = map_root.find_child("WorldEnvironment", true, false) as WorldEnvironment
	var light: DirectionalLight3D = map_root.find_child(str(c.get("key_light", "Moon")), true, false) as DirectionalLight3D
	if we == null or we.environment == null or light == null:
		return null
	var d: DayCycle = DayCycle.new()
	d.name = NODE_NAME
	d.cfg = c
	d.map = map_root
	d.env = we.environment
	d.key = light
	if id == "map00_crossroads" and not nights_off():
		var style: Dictionary = GLData.load_json("res://data/gravelight/crossroads.json").lighting
		if style.night_watch and not "--day-cycle" in OS.get_cmdline_user_args():
			d.watch = style
			d.cfg.night = (c.night as Dictionary).merged(style.night, true)
			d.env.adjustment_enabled = true
			d.env.adjustment_brightness = style.grade.brightness
			d.env.adjustment_contrast = style.grade.contrast
			d.env.adjustment_saturation = style.grade.saturation
	map_root.add_child(d)
	return d


## The map's DayCycle (null when it has none).
static func of(map_root: Node) -> DayCycle:
	return map_root.get_node_or_null(NODE_NAME) as DayCycle if map_root != null else null


func _ready() -> void:
	add_to_group(&"day_cycle")
	process_priority = 1000   # after the map's other lighting scripts: they write the night, this blends the day over it
	if env == null or key == null:
		set_process(false)
		set_physics_process(false)
		return
	_key_basis = key.global_basis.orthonormalized() if key.is_inside_tree() else key.basis.orthonormalized()
	_key_color = key.light_color
	_key_energy = key.light_energy
	_key_fog = key.light_volumetric_fog_energy
	_amb_mult = float(cfg.get("ambient_energy_day", 0.9)) / maxf(0.01, env.ambient_light_energy)
	_expo_mult = float(cfg.get("exposure_day", 1.0)) / maxf(0.01, env.tonemap_exposure)
	_find_skies.call_deferred()
	hour = _match_hour()


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(G_DAY, 0.0)
	ZombieBody.ensure_globals()
	RenderingServer.global_shader_parameter_set(G_RIM, 0.0)


## Dev / captures ("callv:DayCycle:hold_hour:12"): holds the day at `h` (negative lets the rounds run it again).
func hold_hour(h: float) -> void:
	held_hour = h
	_snap = true


## The round the day counts: the match round, or the rounds on this map (`from`: "arrival", a campaign act).
func _round() -> int:
	var r: int = maxi(1, RoundManager.current_round)
	if str(cfg.get("from", "match")) != "arrival":
		return r
	if _round_base < 0:
		_round_base = r - 1
	return maxi(1, r - _round_base)


# ================================================================== the frame

func _physics_process(delta: float) -> void:
	_roof_t -= delta
	if _roof_t > 0.0:
		return
	_roof_t = 0.2
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	if cam == null or get_world_3d() == null:
		return
	var from: Vector3 = cam.global_position
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + Vector3.UP * float(cfg.get("roof_ray", 45.0)), 1)
	var over: Dictionary = get_world_3d().direct_space_state.intersect_ray(q)
	# T-592: a roof over open air is no room (the Express's snow gallery, open all along one side; its body carries
	# the meta "open_air"): the day stays the day under it. The picture under a roof is a lit room's, brighter than
	# the open at noon, and a rider's eye darkens the gallery itself (RideLight).
	_roofed = not over.is_empty() and not (over.collider is Object and (over.collider as Object).has_meta(&"open_air"))


# Gradually move from late evening to pre-dawn. A held preview still wins.
func _match_hour() -> float:
	if watch.is_empty():
		return hour_for_round(_round(), cfg)
	var u := clampf(float(_round()-1)/maxf(float(watch.rounds)-1.0,1.0),0.0,1.0)
	var span := fposmod(float(watch.end)-float(watch.start),24.0)
	return fposmod(float(watch.start)+span*u,24.0)


func _process(delta: float) -> void:
	var target: float = held_hour if held_hour >= 0.0 else _match_hour()
	var step: float = delta / maxf(1.0, float(cfg.get("seconds_per_hour", 80.0)))
	hour = target if _snap else step_hour(hour, target, step)
	_at_target = hour == target
	var cam: Camera3D = get_viewport().get_camera_3d() if get_viewport() != null else null
	# T-566: which district's air the camera is in, and that district's own heights for "below ground"
	# (a plane high over a district keeps the Inn's air: the share fades out above the place's ceiling; and the share
	# follows the camera at the roof's rate, so nothing pops when a fast camera crosses the edge)
	var want: float = 0.0
	var at: int = -1
	if cam != null:
		for i: int in places.size():
			var local: Vector3 = cam.global_position - (places[i]["origin"] as Vector3)
			var margin: float = places[i]["margin"]
			var rect: Rect2 = places[i]["deep_rect"] if local.y < float(places[i].get("deep_y", -INF)) else places[i]["rect"]
			var share: float = place_share_at(rect, margin, Vector2(local.x, local.z)) \
				* (1.0 - smoothstep(float(places[i]["ceiling"]), float(places[i]["ceiling"]) + margin, local.y))
			if i == place:
				place_y = local.y
			if share > want:
				want = share
				at = i
	if place != at and (place_share <= 0.0 or _snap):
		place = at
		if place >= 0:
			place_y = cam.global_position.y - (places[place]["origin"] as Vector3).y
	var share_to: float = want if place == at else 0.0
	place_share = share_to if _snap else lerpf(place_share, share_to, 1.0 - exp(-delta * float(cfg.get("follow", 1.6))))
	if absf(place_share - share_to) < SETTLE_EPS:
		place_share = share_to
	if place_share <= 0.0:
		place = -1
	var tiers: Dictionary = places[place]["cfg"] if place_share >= 0.5 else cfg
	var below: float = 1.0 if cam != null and cam.global_position.y < float(tiers.get("below_y", -2.5)) else 0.0
	var k: float = 1.0 if _snap else 1.0 - exp(-delta * float(cfg.get("follow", 1.6)))
	var roof: float = 1.0 if _roofed else 0.0
	indoor = lerpf(indoor, roof, k)
	depth = lerpf(depth, below, k)
	if absf(indoor - roof) < SETTLE_EPS:
		indoor = roof
	if absf(depth - below) < SETTLE_EPS:
		depth = below
	# T-337: the night table's "below ground" tier (a cellar, the mine), by its own camera height
	var cel: float = 1.0 if cam != null and cam.global_position.y < float((tiers.get("night", {}) as Dictionary).get("below_y", -0.5)) else 0.0
	cellar = lerpf(cellar, cel, k)
	if absf(cellar - cel) < SETTLE_EPS:
		cellar = cel
	_snap = false
	if _settled():
		skipped_frames += 1
	else:
		full_frames += 1
		now = factors(hour, cfg)
		_apply_key()
		_apply_air()
		_in_hour = hour
		_in_indoor = indoor
		_in_depth = depth
		_in_cellar = cellar
		_in_overcast = overcast
		_in_place = Vector3(place, place_share, place_y)
	if absf(hour - _applied_hour) > 0.002:
		_applied_hour = hour
		_apply_sky()


## Pure: may the hour `h` go unapplied, the light and air standing as they were written for `applied`? Yes within
## HOUR_STEP of it, unless the hour has arrived at its target (then only when it is the applied one exactly).
static func hour_settled(h: float, applied: float, at_target: bool, step: float = HOUR_STEP) -> bool:
	if at_target:
		return h == applied
	var gap: float = absf(h - applied)
	return minf(gap, 24.0 - gap) < step


## T-265: nothing this frame would write differs from what is there (see ENV_PROPS above).
func _settled() -> bool:
	if not hour_settled(hour, _in_hour, _at_target) or indoor != _in_indoor or depth != _in_depth or cellar != _in_cellar or overcast != _in_overcast:
		return false
	if _in_place != Vector3(place, place_share, place_y if place_share > 0.0 and (places[place]["levels"] as Array).size() > 1 else _in_place.z):
		return false
	if is_instance_valid(key):
		if not is_equal_approx(key.light_energy, _key_wrote) or key.light_color != _key_color_wrote 				or key.light_volumetric_fog_energy != _key_fog_wrote or not key.global_basis.is_equal_approx(_key_basis_wrote):
			return false
	for prop: String in ENV_PROPS:
		var t: Variant = _tracks.get(prop)
		if t == null or env.get(prop) != (t as Dictionary)["wrote"]:
			return false
	return true


## The key light: the authored moon, nothing in the dark before first light, then the sun on its arc.
func _apply_key() -> void:
	if not is_instance_valid(key):
		return
	# another script switching the moon off for a room (ViewCells) writes 0; its own value coming back lifts that
	if _key_wrote < 0.0 or not is_equal_approx(key.light_energy, _key_wrote):
		_key_muted = _key_wrote >= 0.0 and key.light_energy <= 0.0001
	var sun: float = float(now["sun"])
	var moon: float = float(now["moon"])
	var tw: float = float(now["twilight"])
	var is_sun: bool = sun > 0.0 and moon <= 0.0
	var nk: Array = night_key(_key_energy, _key_color, _key_fog, cfg.get("night", {}))   # T-337: the night table's moon
	var e: float = float(nk[0]) * moon
	var c: Color = nk[1]
	var fog: float = float(nk[2])
	if is_sun:
		e = float(cfg.get("sun_energy", 1.6)) * sun
		c = col(cfg.get("sun_color", "#fff1dc")).lerp(col(cfg.get("sun_low_color", "#ff9a52")), clampf(tw * 1.2, 0.0, 1.0))
		fog = _key_fog * float(cfg.get("sun_fog_mult", 0.5))
		key.global_basis = Basis.looking_at(-sun_dir(hour, cfg), Vector3.UP)
	else:
		key.global_basis = night_moon_basis(_key_basis, cfg.get("night", {}))   # T-337: the night table may lower the moon
	e *= 1.0 - clampf(overcast, 0.0, 1.0)
	key.light_color = c
	key.light_volumetric_fog_energy = fog
	key.light_energy = 0.0 if _key_muted else e
	_key_wrote = key.light_energy
	_key_color_wrote = key.light_color
	_key_fog_wrote = key.light_volumetric_fog_energy
	_key_basis_wrote = key.global_basis


## The value another script (or the scene) holds for `prop` now: what is there, unless it is what this node wrote.
func _base(prop: String) -> Variant:
	var cur: Variant = env.get(prop)
	var t: Dictionary = _tracks.get(prop, {})
	if t.is_empty() or cur != t["wrote"]:
		t = {"base": cur, "wrote": cur}
		_tracks[prop] = t
	return t["base"]


func _put(prop: String, v: Variant) -> void:
	env.set(prop, v)
	(_tracks[prop] as Dictionary)["wrote"] = env.get(prop)


## The night value of an Environment property this node drives (LookZones remembers "what the outside had": it must
## remember the night, not the hour it was read at).
func night_value(prop: String) -> Variant:
	if _tracks.has(prop):
		return (_tracks[prop] as Dictionary)["base"]
	return env.get(prop) if env != null else null


## The night value of `prop` on `e` whichever map it belongs to (the value itself when no DayCycle drives it).
static func night_of(tree: SceneTree, e: Environment, prop: String) -> Variant:
	if tree != null:
		for n: Node in tree.get_nodes_in_group(&"day_cycle"):
			var d: DayCycle = n as DayCycle
			if d != null and d.env == e:
				return d.night_value(prop)
	return e.get(prop) if e != null else null


## The fog colour out of doors at this hour (the Landscape's haze and sky follow it; the Environment's own copy is
## dimmed for a camera under a roof).
func outdoor_fog(night: Color) -> Color:
	var fog: Color = _fog_at(night_air("fog_light_color", night, cfg.get("night", {})) as Color, float(now["day"]))   # T-337: the lifted night
	if place_share > 0.0:   # T-566: the haze round a district is that district's
		var pl: Dictionary = places[place]
		var own: Color = (pl["levels"] as Array)[0]["fog_light_color"]   # out of doors: the place's top level
		fog = fog.lerp(_fog_of(night_air("fog_light_color", own, (pl["cfg"] as Dictionary).get("night", {})) as Color, float(now["day"]), pl["cfg"]),
			place_share * float(pl["fog_share"]))
	return fog


func outdoor_background(night: Color) -> Color:
	return night.lerp(col(cfg.get("background_day", "#5273ad")), float(now["day"])).lerp(col(cfg.get("twilight_sky", "#b06a4a")), float(now["twilight"]) * 0.35)


func _fog_at(night: Color, k: float) -> Color:
	return _fog_of(night, k, cfg)


func _fog_of(night: Color, k: float, c: Dictionary) -> Color:
	return night.lerp(col(c.get("fog_day", "#6b7887")), k).lerp(col(c.get("twilight_fog", "#80543f")), float(now["twilight"]) * k * 0.6)


func _apply_air() -> void:
	var day: float = float(now["day"])
	var k: float = day * air_share(indoor, depth, cfg)
	# T-337: the night value is the authored one lifted by the night table (air_value / night_air)
	var ins: float = maxf(indoor, depth)   # under a roof or below ground: the night table's indoor tier, then the cellar's
	var air: Dictionary = {}
	for prop: String in ["ambient_light_color", "ambient_light_energy", "tonemap_exposure"]:
		air[prop] = air_value(prop, _base(prop), k, cfg, _amb_mult, _expo_mult, ins, cellar)
	air["fog_light_color"] = _fog_at(night_air("fog_light_color", _base("fog_light_color"), cfg.get("night", {})) as Color, k)
	if place_share > 0.0:
		# T-566: a district's own air over the Inn's: its night values at the camera's level, lifted by its own night
		# table and brought to its own day
		var pl: Dictionary = places[place]
		var c2: Dictionary = pl["cfg"]
		var own: Dictionary = place_air(pl["levels"], pl["steps"], place_y)
		var k2: float = day * air_share(indoor, depth, c2)
		var amb2: float = float(c2.get("ambient_energy_day", 0.9)) / maxf(0.01, float(own["ambient_light_energy"]))
		var expo2: float = float(c2.get("exposure_day", 1.0)) / maxf(0.01, float(own["tonemap_exposure"]))
		for prop: String in ["ambient_light_color", "ambient_light_energy", "tonemap_exposure"]:
			air[prop] = mix_value(air[prop], air_value(prop, own[prop], k2, c2, amb2, expo2, ins, cellar), place_share)
		air["fog_light_color"] = (air["fog_light_color"] as Color).lerp(_fog_of(night_air("fog_light_color", own["fog_light_color"],
			c2.get("night", {})) as Color, k2, c2), place_share * float(pl["fog_share"]))
	for prop: String in air.keys():
		_put(prop, air[prop])
	# T-337: the sky's rim on the zombies' silhouettes (zombie_body.gd's skin and kit shaders), out with the daylight
	ZombieBody.ensure_globals()
	RenderingServer.global_shader_parameter_set(G_RIM, night_rim(cfg.get("night", {}), day))
	_put("background_color", outdoor_background(_base("background_color") as Color))
	RenderingServer.global_shader_parameter_set(G_DAY, day)
	RenderingServer.global_shader_parameter_set(G_SKY, col(cfg.get("cloud_day", "#8c98a8")).lerp(col(cfg.get("twilight_sky", "#b06a4a")), float(now["twilight"]) * 0.5))


# ================================================================== the sky

func _find_skies() -> void:
	_skies.clear()
	if env != null and env.sky != null and env.sky.sky_material != null:
		_add_sky(env.sky.sky_material, false, false)
	if map == null:
		return
	var land: Landscape = map.find_child("Landscape", true, false) as Landscape
	if land == null:
		for n: Node in map.find_children("*", "Node3D", true, false):
			if n is Landscape:
				land = n as Landscape
				break
	if land != null and land.sky_mat != null:
		_add_sky(land.sky_mat, true, true)
	var dome: NightSkyDome = map.get_node_or_null(NightSkyDome.NODE_NAME) as NightSkyDome
	if dome != null and dome.material_override is ShaderMaterial:
		_add_sky(dome.material_override as ShaderMaterial, true, false)
	_applied_hour = -99.0


## `dome`: a sky_dome.gdshader material (it has the moon's disc); `synced`: the Landscape keeps its zenith, horizon and
## cloud tint in step with the Environment, so those three are left to it.
func _add_sky(mat: Material, dome: bool, synced: bool) -> void:
	var night: Dictionary = {}
	var names: Array = (cfg.get("sky_day", {}) as Dictionary).keys()
	if dome:
		names = names + DOME_DEFAULTS.keys()
	for n: Variant in names:
		var name_: String = str(n)
		if name_.begins_with("_") or night.has(name_):
			continue
		var v: Variant = _sky_get(mat, name_, dome)
		if v != null:
			night[name_] = v
	_skies.append({"mat": mat, "night": night, "dome": dome, "synced": synced})


func _sky_get(mat: Material, name_: String, dome: bool) -> Variant:
	if mat is ShaderMaterial:
		var sm: ShaderMaterial = mat as ShaderMaterial
		var v: Variant = sm.get_shader_parameter(name_)
		if v == null and sm.shader != null:
			var has: bool = false
			for u: Dictionary in sm.shader.get_shader_uniform_list():
				if str(u["name"]) == name_:
					has = true
					break
			if not has:
				return null
			v = RenderingServer.shader_get_parameter_default(sm.shader.get_rid(), name_)
			if v == null and dome:
				v = DOME_DEFAULTS.get(name_)
		return v
	return mat.get(name_) if name_ in mat else null


func _sky_set(mat: Material, name_: String, v: Variant) -> void:
	if mat is ShaderMaterial:
		(mat as ShaderMaterial).set_shader_parameter(name_, v)
	else:
		mat.set(name_, v)


## A uniform's colour or direction as a Vector3 (a source_color uniform's default comes back as a Color).
static func _v3(v: Variant) -> Vector3:
	if v is Color:
		return Vector3((v as Color).r, (v as Color).g, (v as Color).b)
	return v as Vector3 if v is Vector3 else Vector3.ZERO


## The Landscape's dome colour `name_` ("zenith", "horizon", "cloud_tint") at this hour: its own night value (which it
## derives from the Environment) moved to the file's day sky.
func dome_color(name_: String, night: Vector3) -> Vector3:
	var day_vals: Dictionary = cfg.get("sky_day", {})
	if not day_vals.has(name_):
		return night
	var v: Vector3 = mix_value(night, day_vals[name_], float(now["day"]))
	var tw_vals: Dictionary = cfg.get("sky_twilight", {})
	if tw_vals.has(name_):
		v = mix_value(v, tw_vals[name_], float(now["twilight"]) * 0.6)
	return v


## A night value moved toward a day value by `k`, in the night value's own type (Color, Vector3 or number).
static func mix_value(night: Variant, day: Variant, k: float) -> Variant:
	if night is Color:
		return (night as Color).lerp(col(day, night), k)
	if night is Vector3:
		var dc: Color = col(day, Color((night as Vector3).x, (night as Vector3).y, (night as Vector3).z))
		return (night as Vector3).lerp(Vector3(dc.r, dc.g, dc.b), k)
	if night is float or night is int:
		return lerpf(float(night), float(day), k)
	return night


func _apply_sky() -> void:
	var day: float = float(now["day"])
	var tw: float = float(now["twilight"])
	var sun: float = float(now["sun"])
	var is_sun: bool = sun > 0.0 and float(now["moon"]) <= 0.0
	var day_vals: Dictionary = cfg.get("sky_day", {})
	var tw_vals: Dictionary = cfg.get("sky_twilight", {})
	for s: Dictionary in _skies:
		var mat: Material = s["mat"]
		var night: Dictionary = s["night"]
		for n: Variant in day_vals.keys():
			var name_: String = str(n)
			if not night.has(name_) or (bool(s["synced"]) and name_ in ["zenith", "horizon", "cloud_tint"]):
				continue
			var v: Variant = mix_value(night[name_], day_vals[n], day)
			if tw_vals.has(name_):
				v = mix_value(v, tw_vals[name_], tw * 0.6)
			_sky_set(mat, name_, v)
		if not bool(s["dome"]):
			continue
		# the disc: the authored moon, hidden in the dark before first light, then the sun where the key light is
		var mc: Vector3 = _v3(night.get("moon_color", DOME_DEFAULTS["moon_color"]))
		var gain: float = float(night.get("moon_gain", 1.9)) * float(now["moon"])
		var deck: float = float(night.get("deck_light", 0.05)) * float(now["moon"])
		var dir: Vector3 = _v3(night.get("moon_dir", DOME_DEFAULTS["moon_dir"]))
		if is_sun:
			var sc: Color = col(cfg.get("sun_color", "#fff1dc")).lerp(col(cfg.get("sun_low_color", "#ff9a52")), clampf(tw * 1.2, 0.0, 1.0))
			mc = Vector3(sc.r, sc.g, sc.b)
			gain = float(cfg.get("sun_disc_gain", 5.0)) * sun
			deck = float(cfg.get("deck_light_day", 0.3)) * maxf(sun, day * 0.5)
			dir = sun_dir(hour, cfg)
		else:
			deck = maxf(deck, float(cfg.get("deck_light_day", 0.3)) * day * 0.5)
		_sky_set(mat, "moon_color", mc)
		_sky_set(mat, "moon_gain", gain)
		_sky_set(mat, "deck_light", deck)
		_sky_set(mat, "moon_dir", dir)
		_sky_set(mat, "sun_k", 1.0 if is_sun else 0.0)
