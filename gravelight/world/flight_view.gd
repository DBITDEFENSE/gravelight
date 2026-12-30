class_name FlightView
extends Node
## T-334 (UPDATE 23 §4; the owner: "the map despawns"): the flight render profile. Every culling and look system of
## the maps was tuned for a camera on the ground; from the Ho 229 they cut the world out from under the jet. MapRoot
## attaches one of these to every map; while the current camera is in group `flight_camera` (JetCamera) the map is
## drawn for the air, and the moment it is not (a landing, a crash, a bail, the flight node freed, the map left) every
## value the profile changed is put back exactly. Numbers: data/gravelight/flight_view.json.
##
## What changes in flight (the census in docs/u23/t334_world_from_air.md found each cause):
##   fog         the map's fog is opaque at ~125 m (exponential 0.022 + 40 m of volumetric fog): the flight camera
##               gets its own copy of the Environment (DayCycle's colours copied into it every frame) with depth fog
##               from fog.begin_m to fog.end_m and no volumetric fog, SDFGI or SSIL; the Landscape's far shaders
##               take the same curve (no seam where the near terrain's built-in fog met their capped far fog)
##   cut-offs    the generators' detail cut-offs (DetailRange's containers) are lifted; any other plain cut-off is
##               kept only for what would be under min_pixels on screen
##   ViewCells   every group shown (the camera counts as in no cell)
##   sun         its shadow stretched for altitude: per Shadows setting, cascades and reach from `sun`
##   lamps       an emissive glow card per lamp, fading in where the lamp's own pool stops reading (LightRange's
##               fade on Low / Medium leaves them their card)
##   Landscape   its mist cards hidden (they lay over the ground like sheets from above), the sky dome's lower half
##               the haze colour, the far country (FarCountry) and the cloud deck (FlightClouds) shown, the burning
##               town's fires set on its roofs
##   camera      far plane far_m; the viewport's mesh LOD threshold
## Presentation only: nothing here touches physics, navigation, AI or gameplay; the co-op partner's view of a jet
## (JetHub.JetFollower) is their own ground camera and keeps the ground profile.
##
## Hooks: none are needed (it follows the current camera). FlightView.cloud_at(tree, pos) tells how deep in cloud a
## point is (0..1) for the jet's effects; FlightView.of(tree).active says whether the profile is on.

const NAME: String = "FlightView"
const CONFIG: String = "res://data/gravelight/flight_view.json"
const GLOW_SHADER: String = "res://gravelight/world/shaders/lamp_glow_card.gdshader"
## The Environment values DayCycle / LookZones / LookGrade drive on the map's Environment, copied into the flight's.
const ENV_COPY: PackedStringArray = ["ambient_light_color", "ambient_light_energy", "ambient_light_sky_contribution", "tonemap_exposure",
	"fog_light_color", "fog_light_energy", "background_color", "background_energy_multiplier", "adjustment_brightness",
	"adjustment_contrast", "adjustment_saturation", "glow_intensity"]
const REF_HEIGHT_PX: float = 720.0

## Tools: hold the ground profile whatever the camera (flight_capture --profile=off, the A/B).
static var disabled: bool = false
static var _cfg: Dictionary = {}

var map: Node3D
var cfg: Dictionary = {}
var active: bool = false
var cam: Camera3D = null
var enters: int = 0
var clouds: FlightClouds = null
var far_country: FarCountry = null
var glow: MultiMeshInstance3D = null
var flight_env: Environment = null
var in_cloud: float = 0.0
var lifted: int = 0                 # cut-offs changed on the last enter (the note, the tests)
var small_cut: int = 0              # T-373: small things given a flight cut-off on the last enter (JetPerf.small_cut)
var enter_cut_us: int = 0          # T-373: what the cut-off walk cost on the last enter (one frame, at boarding)
var _small: Array = []              # T-373: [GeometryInstance3D, the value before the small cut, the cut] (the tool's A/B)
var _small_next: int = 0            # T-373: the first of _small not written yet (small_props.per_frame a frame)
var _saved: Array = []              # [Object, property, original, written]
var _saved_ix: Dictionary = {}      # T-373: instance id -> indices into _saved (_put was a scan of _saved per call)
var _params: Array = []             # [ShaderMaterial, parameter, original, written]
var _world_env: Environment = null
var _land: Landscape = null
var _glow_lamps: Array = []         # [Light3D, base energy]
var _glow_t: float = 0.0
var _key: DirectionalLight3D = null
var _builder: FarCountry.Builder = null
var _air_sea: StandardMaterial3D = null   # T-610
var _sun_off: Array = []           # suns whose shadow the flight keeps off (ViewCells' moon switch may turn it back on)


static func config() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json(CONFIG)
	return _cfg


static func attach(m: Node3D) -> FlightView:
	var fv: FlightView = FlightView.new()
	fv.name = NAME
	fv.map = m
	m.add_child(fv)
	return fv


static func of(tree: SceneTree) -> FlightView:
	return tree.get_first_node_in_group(&"flight_view") as FlightView if tree != null else null


## How deep in cloud `p` is, 0..1 (0 before the first flight built the deck, or with no deck on the map).
static func cloud_at(tree: SceneTree, p: Vector3) -> float:
	var fv: FlightView = of(tree)
	if fv == null or fv.clouds == null:
		return 0.0
	return fv.clouds.density(p)


func _ready() -> void:
	add_to_group(&"flight_view")
	cfg = config()
	process_priority = 1100   # after DayCycle (1000): the flight's Environment copies what it wrote this frame
	if map == null:
		map = get_parent() as Node3D
	# a map the jet flies over: the far country and the clouds' noise made a few milliseconds a frame once the map has
	# loaded (~0.7 s of maths that would otherwise stall the first take-off)
	if map != null and (GLData.table("jet").get("maps", []) as Array).has(String(GameState.map_id)):
		get_tree().create_timer(float(cfg.get("prepare_after_s", 3.0))).timeout.connect(_start_prepare)


func _start_prepare() -> void:
	if is_inside_tree() and _builder == null and far_country == null and map.get_node_or_null("Landscape") != null:
		_builder = FarCountry.Builder.new(cfg.get("far_country", {}))


## The far country's data, finished now if the Builder is not done (a flight within seconds of load), else made now.
func _take_prepared() -> Dictionary:
	if _builder == null:
		return {}
	_builder.step(1 << 62)
	var d: Dictionary = _builder.data
	_builder = null
	return d


func _process(delta: float) -> void:
	var vp: Viewport = get_viewport()
	var c: Camera3D = vp.get_camera_3d() if vp != null else null
	var want: bool = not disabled and c != null and is_flight_camera(c)
	if active and (not want or not is_instance_valid(cam) or c != cam):
		exit_profile()
	if want and not active:
		enter_profile(c)
	if active:
		tick(delta)
	elif _builder != null and not _builder.done():
		_builder.step(int(float(cfg.get("prepare_budget_ms", 2.0)) * 1000.0))


func _exit_tree() -> void:
	if active:
		exit_profile()


func is_flight_camera(c: Camera3D) -> bool:
	return c.is_in_group(StringName(str(cfg.get("camera_group", "flight_camera"))))


# ================================================================== enter / exit

func enter_profile(c: Camera3D) -> void:
	print("[FlightView] entering the flight profile")   # T-380: breadcrumbs, each BEFORE its step (JetMods.attach)
	active = true
	cam = c
	enters += 1
	_saved.clear()
	_saved_ix.clear()
	_params.clear()
	_sun_off.clear()
	_put(c, &"far", float(cfg.get("far_m", 2100.0)))
	_put(get_viewport(), &"mesh_lod_threshold", float(cfg.get("mesh_lod_threshold", 1.0)))
	for vc: Node in _all(map, func(n: Node) -> bool: return n is ViewCells):
		_put(vc, &"show_all", true)
	var t0: int = Time.get_ticks_usec()
	print("[FlightView] the cut-offs")
	lifted = _lift_cutoffs(c)
	enter_cut_us = Time.get_ticks_usec() - t0
	print("[FlightView] the sun, the sky, the far country (%d lifted, %d small)" % [lifted, small_cut])
	_stretch_sun()
	_world_env = _map_env()
	if _world_env != null:
		flight_env = _world_env.duplicate() as Environment
		_flight_fog(flight_env, 0.0)
		for k: Variant in cfg.get("env_off", []):
			flight_env.set(str(k), false)
		_put(c, &"environment", flight_env)
	_land = map.get_node_or_null("Landscape") as Landscape
	if _land != null:
		_enter_landscape()
	_enter_sea()
	_enter_glow()
	tick(0.0)
	print("[FlightView] flight profile on: %d cut-offs lifted, %d small things cut (T-373; the walk %.1f ms), %d values held, %d lamp glow cards" % [lifted, small_cut, enter_cut_us / 1000.0, _saved.size(), _glow_lamps.size()])


func exit_profile() -> void:
	for i: int in range(_saved.size() - 1, -1, -1):
		var e: Array = _saved[i]
		var o: Object = e[0] if is_instance_valid(e[0]) else null
		if o != null and _same(o.get(e[1]), e[3]):
			o.set(e[1], e[2])   # (a value someone else changed since is theirs now: left as it is)
	for j: int in range(_params.size() - 1, -1, -1):
		var p: Array = _params[j]
		var m: ShaderMaterial = p[0] if is_instance_valid(p[0]) else null
		if m != null and _same(m.get_shader_parameter(p[1]), p[3]):
			m.set_shader_parameter(p[1], p[2])
	_saved.clear()
	_saved_ix.clear()
	_params.clear()
	_small.clear()
	for n: Variant in [far_country, clouds, glow]:
		if n != null and is_instance_valid(n):
			(n as Node3D).visible = false
	if _land != null and is_instance_valid(_land):
		_land.set("_last_fog", Color(-1, -1, -1))   # the Landscape writes its haze colours again on its next sync
	active = false
	cam = null
	in_cloud = 0.0


## `o.prop` = `v`, remembering the first value it had this flight.
func _put(o: Object, prop: StringName, v: Variant) -> void:
	if o == null:
		return
	var found: bool = false
	var id: int = o.get_instance_id()
	var ix: Array = _saved_ix.get(id, [])
	for i: int in ix:
		var e: Array = _saved[i]
		if e[0] == o and e[1] == prop:
			e[3] = v
			found = true
			break
	if not found:
		ix.append(_saved.size())
		_saved_ix[id] = ix
		_saved.append([o, prop, o.get(prop), v])
	o.set(prop, v)


func _param(m: ShaderMaterial, pname: StringName, v: Variant) -> void:
	if m == null:
		return
	var found: bool = false
	for e: Array in _params:
		if e[0] == m and e[1] == pname:
			e[3] = v
			found = true
			break
	if not found:
		_params.append([m, pname, m.get_shader_parameter(pname), v])
	m.set_shader_parameter(pname, v)


static func _same(a: Variant, b: Variant) -> bool:
	if typeof(a) == TYPE_FLOAT and typeof(b) == TYPE_FLOAT:
		return is_equal_approx(float(a), float(b))
	if typeof(a) != typeof(b):
		return false
	return a == b


## The values the profile has changed now: [[Object, property, original, written]] (the tests).
func saved() -> Array:
	return _saved.duplicate()


# ================================================================== the parts

## Lifts the generators' detail cut-offs and keeps any other plain cut-off only for what is under min_pixels.
## T-373: then a small thing (JetPerf.small_cut, data/gravelight/jet_perf.json small_props) is drawn only while it is
## over a few pixels on screen, cut-off or none: from the air the map gave the camera ~3,400 instances, two thirds of
## them under 3 m and hundreds of metres away. Never what the pilot fights (JetPerf.fought) or the players and jets.
func _lift_cutoffs(c: Camera3D) -> int:
	var n: int = 0
	small_cut = 0
	_small.clear()
	_small_next = 0
	var k: float = pixel_reach(c.fov, float(cfg.get("min_pixels", 1.5)))
	var ks: float = JetPerf.small_reach(c.fov)
	var lit: Dictionary = {}   # (the burning town's fires: seen from the air on purpose, never cut)
	var land: Landscape = map.get_node_or_null("Landscape") as Landscape
	if land != null:
		for f: MeshInstance3D in land.town_fires:
			lit[f] = true
	var stack: Array[Node] = [map]
	var fought: Array[bool] = [false]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		var keep: bool = fought.pop_back() or JetPerf.fought(node)
		if node is Player or node.is_in_group(&"jet_flights"):
			continue
		for ch: Node in node.get_children():
			stack.append(ch)
			fought.append(keep)
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if gi == null or gi.visibility_range_begin > 0.0:
			continue
		var end: float = gi.visibility_range_end
		# T-380: with the small cut off (ks 0) this is the walk as it was before T-373, call for call: a box is asked
		# only of a thing that has a cut-off to lift, is no shadow proxy and is in no container. T-373 asked every
		# geometry instance on the map for its box in the boarding frame (5,300 on Map 0, 162 multimeshes among them).
		var ranged: bool = end > 0.0 and not String(gi.name).begins_with("ShadowProxy_")
		var cut: bool = ks > 0.0 and not keep and not lit.has(gi)
		if ranged and _in_container(gi):
			end = 0.0
			_put(gi, &"visibility_range_end", end)
			n += 1
			ranged = false
		if not ranged and not cut:
			continue
		var box: AABB = gi.global_transform * (gi as VisualInstance3D).get_aabb()
		if ranged:
			var want: float = box.get_longest_axis_size() * k
			if want > end:
				end = want
				_put(gi, &"visibility_range_end", end)
				n += 1
		if cut:
			var r: float = JetPerf.small_cut(box, ks)
			if r > 0.0 and (end <= 0.0 or r < end):
				_small.append([gi, end, r])   # (written a share a frame from tick: _drain_small)
				small_cut += 1
	return n


## T-610: a piece the joined map's streamer brings back while the flight looks (FrontStream): it was out of the tree when
## the cut-offs were lifted, so it is given the air's here, the same way. Two whole districts come back like this, some
## 3,500 things, most of them under 3 m: such a small one is drawn only while it is over a few pixels tall and casts no
## moon shadow. This is not T-373's small cut, which stays off for T-380: that wrote
## every thing on the map in the boarding frame; this touches a streamer's share a frame, and only what comes back.
func take_in(n: Node) -> void:
	if not active or cam == null or not is_instance_valid(cam) or n == null:
		return
	var ks: float = pixel_reach(cam.fov, float((cfg.get("streamed", {}) as Dictionary).get("min_px", 2.0)))
	var keep: bool = false
	var up: Node = n
	while up != null and up != map and not keep:
		keep = JetPerf.fought(up)
		up = up.get_parent()
	var stack: Array[Node] = [n]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		stack.append_array(node.get_children())
		var gi: GeometryInstance3D = node as GeometryInstance3D
		if gi == null or gi.visibility_range_begin > 0.0 or _saved_ix.has(gi.get_instance_id()):
			continue
		var end: float = gi.visibility_range_end
		var ranged: bool = end > 0.0 and not String(gi.name).begins_with("ShadowProxy_")
		if not ranged and keep:
			continue
		var box: AABB = gi.global_transform * (gi as VisualInstance3D).get_aabb()
		if ranged:
			var want: float = 0.0 if _in_container(gi) else maxf(end, box.get_longest_axis_size() * pixel_reach(cam.fov, float(cfg.get("min_pixels", 1.5))))
			if want != end:
				_put(gi, &"visibility_range_end", want)
				lifted += 1
				end = want
		var r: float = JetPerf.small_cut(box, ks) if not keep else -1.0
		if r <= 0.0:
			continue
		if end <= 0.0 or r < end:
			_put(gi, &"visibility_range_end", r)
		if gi.cast_shadow == GeometryInstance3D.SHADOW_CASTING_SETTING_ON:
			_put(gi, &"cast_shadow", GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)


## T-373: writes the next small_props.per_frame small cuts (all of them in a few frames after the flight camera comes
## on: written in one go they made the boarding frame ~50 ms longer on Map 0).
func _drain_small() -> void:
	var n: int = maxi(1, int((JetPerf.cfg().get("small_props", {}) as Dictionary).get("per_frame", 500)))
	var end: int = mini(_small.size(), _small_next + n)
	while _small_next < end:
		var e: Array = _small[_small_next]
		_small_next += 1
		if is_instance_valid(e[0]):
			_put(e[0] as Object, &"visibility_range_end", float(e[2]))


## T-373: the small things' flight cut-offs as they are now: [[GeometryInstance3D, the value before, the cut]] (tools).
func small_cuts() -> Array:
	return _small.duplicate()


## Metres of distance per metre of size at which a thing is `px` pixels tall at REF_HEIGHT_PX under `fov_deg` (pure).
static func pixel_reach(fov_deg: float, px: float) -> float:
	return REF_HEIGHT_PX / (2.0 * tan(deg_to_rad(fov_deg) * 0.5) * maxf(0.1, px))


func _in_container(n: Node) -> bool:
	var p: Node = n
	while p != null and p.get_parent() != map:
		p = p.get_parent()
	return p != null and DetailRange.CONTAINERS.has(String(p.name))


func _stretch_sun() -> void:
	var lvl: String = str(GLSettings.gfx("gfx_shadows"))
	var rows: Dictionary = cfg.get("sun", {})
	var row: Array = rows.get(lvl, rows.get("high", [2, 900.0, 0.25]))
	for n: Node in _all(map, func(x: Node) -> bool: return x is DirectionalLight3D):
		var sun: DirectionalLight3D = n as DirectionalLight3D
		if not sun.shadow_enabled:
			continue
		var splits: int = int(row[0])
		if splits <= 0:
			_put(sun, &"shadow_enabled", false)   # (a setting may drop the sun's shadow in flight: cheaper than any cascade)
			_sun_off.append(sun)
			continue
		var mode: int = DirectionalLight3D.SHADOW_ORTHOGONAL if splits <= 1 else (DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS if splits == 2 else DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS)
		_put(sun, &"directional_shadow_mode", mode)
		# (T-610: the joined map has every district in the light at once, and past 600 m a shadow is lost in the haze)
		var reach: float = minf(float(row[1]), float(cfg.get("sun_joined_m", 600.0))) if map.has_node("FrontStream") else float(row[1])
		_put(sun, &"directional_shadow_max_distance", reach)
		_put(sun, &"directional_shadow_split_1", float(row[2]))
		if _key == null:
			_key = sun


func _map_env() -> Environment:
	var we: WorldEnvironment = map.find_child("WorldEnvironment", false, false) as WorldEnvironment
	return we.environment if we != null else null


## The flight fog on `env`, `cloud` 0..1 deep in a cloud.
func _flight_fog(env: Environment, cloud: float) -> void:
	var f: Dictionary = cfg.get("fog", {})
	var d: Vector3 = fog_depth(cloud)
	env.fog_enabled = true
	env.fog_mode = Environment.FOG_MODE_DEPTH
	env.fog_density = float(f.get("density", 1.0))
	env.fog_depth_begin = d.x
	env.fog_depth_end = d.y
	env.fog_depth_curve = d.z
	env.fog_sky_affect = float(f.get("sky_affect", 0.0))
	env.fog_height_density = 0.0


## [begin, end, curve] of the flight fog, `cloud` 0..1 deep in a cloud.
func fog_depth(cloud: float) -> Vector3:
	var f: Dictionary = cfg.get("fog", {})
	var b: float = float(f.get("begin_m", 260.0))
	var e: float = float(f.get("end_m", 2000.0))
	var c: float = float(f.get("curve", 1.7))
	var in_e: float = float((cfg.get("clouds", {}) as Dictionary).get("in_fog_m", 80.0))
	return Vector3(lerpf(b, 0.0, cloud), lerpf(e, in_e, cloud), lerpf(c, 1.0, cloud))


func _enter_landscape() -> void:
	for n: Node in mist_cards(_land):
		_put(n, &"visible", false)
	if _land.sky_mat != null:
		_param(_land.sky_mat, &"ground_haze", 1.0)
	# the near ring (the slab's snow, built-in fog) and the mid ring (procedural snow, the far fog) meet at 140 m in a
	# ring that the ground never sees; from the air the mid ring takes the near ring's material, so there is none
	var terrain: MeshInstance3D = _land.get_node_or_null("Terrain") as MeshInstance3D
	if terrain != null and terrain.mesh != null and terrain.mesh.get_surface_count() > 1 and bool(cfg.get("one_terrain_material", true)):
		_put(terrain, &"surface_material_override/1", terrain.mesh.surface_get_material(0))
	var prepared: Dictionary = _take_prepared() if far_country == null else {}
	if far_country == null:
		far_country = FarCountry.build_for(_land, cfg.get("far_country", {}), prepared)
	far_country.visible = true
	if clouds == null:
		clouds = FlightClouds.build(map, cfg.get("clouds", {}), GLSettings.is_compat(), prepared.get("cloud_images", []))
	clouds.visible = true
	# the burning town's fires on its roofs (from the ground they peek over the ridge's crest)
	var spots: Array[Vector3] = far_country.fire_spots
	for i: int in mini(_land.town_fires.size(), spots.size()):
		var fire: MeshInstance3D = _land.town_fires[i]
		if is_instance_valid(fire):
			var q: QuadMesh = fire.mesh as QuadMesh
			var lift: float = q.size.y * 0.3 if q != null else 5.0
			_put(fire, &"global_position", spots[spots.size() - 1 - i] + Vector3.UP * lift)


## T-610: the joined map's sea (front_harbour.gd: SeaWater, TideWater, FarSea). Its ground materials are made to be seen
## from a quay: from above the reflection they fake is gone and the far sheet is near black, so the cove read as a hole in
## the world, and the small ripples broke up into a grid. The flight lays one plain moonlit water on all three.
func _enter_sea() -> void:
	for n: Node in _all(map, func(x: Node) -> bool: return x is MeshInstance3D and String(x.name) in ["SeaWater", "TideWater", "FarSea"]):
		if _air_sea == null:
			_air_sea = _make_air_sea(cfg.get("sea", {}))
		_put(n, &"material_override", _air_sea)


static func _make_air_sea(c: Dictionary) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(str(c.get("color", "#3b4d59")))
	m.roughness = float(c.get("roughness", 0.42))
	m.metallic_specular = 0.6
	m.emission_enabled = true
	m.emission = Color(str(c.get("glow", "#1b2a36")))
	m.emission_energy_multiplier = float(c.get("glow_energy", 0.35))
	var noise: FastNoiseLite = FastNoiseLite.new()
	noise.seed = 610
	noise.frequency = 0.012
	noise.fractal_octaves = 3
	var tex: NoiseTexture2D = NoiseTexture2D.new()
	tex.width = 256
	tex.height = 256
	tex.seamless = true
	tex.as_normal_map = true
	tex.bump_strength = 6.0
	tex.noise = noise
	m.normal_enabled = true
	m.normal_scale = float(c.get("swell", 0.7))
	m.normal_texture = tex
	m.uv1_triplanar = true
	m.uv1_world_triplanar = true
	m.uv1_scale = Vector3.ONE / float(c.get("swell_m", 60.0))
	return m


func _enter_glow() -> void:
	if glow == null:
		_build_glow()
	if glow != null:
		glow.visible = true
		var g: Dictionary = cfg.get("glow", {})
		var m: ShaderMaterial = glow.material_override as ShaderMaterial
		m.set_shader_parameter("near_m", float(g.get("near_m", 70.0)))
		m.set_shader_parameter("fade_m", float(g.get("fade_m", 80.0)))
		m.set_shader_parameter("min_angle", float(g.get("min_angle", 0.004)))
		m.set_shader_parameter("max_size_m", float(g.get("max_size_m", 14.0)))
		m.set_shader_parameter("day_gain", float(g.get("day_gain", 0.15)))
		m.set_shader_parameter("gain", float(g.get("gain", 1.0)))
		_update_glow()


## One MultiMesh of glow cards, one per lamp of the map (the carried ones and the jet's own left out).
func _build_glow() -> void:
	var g: Dictionary = cfg.get("glow", {})
	_glow_lamps.clear()
	var stack: Array[Node] = [map]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if n is Player or n.is_in_group(&"jet_flights") or n is FlightView:
			continue
		for ch: Node in n.get_children():
			stack.append(ch)
		if (n is OmniLight3D or n is SpotLight3D) and not WebProfile._on_actor(n as Light3D):
			_glow_lamps.append([n, maxf(0.05, LampGlow.energy_of(n as Light3D)), null])
	# T-336's emissive airfield lamps (runway edge, approach, beacon; group airfield_glow): a card each, as lit as the
	# lamp's material is (AirfieldLights switches them by its emission energy)
	for n2: Node in get_tree().get_nodes_in_group(&"airfield_glow"):
		var gi: GeometryInstance3D = n2 as GeometryInstance3D
		var gm: StandardMaterial3D = _emissive_of(gi)
		if gi != null and gm != null and map.is_ancestor_of(gi):
			var e: float = gm.emission_energy_multiplier
			var mmi: MultiMeshInstance3D = gi as MultiMeshInstance3D
			if mmi != null and mmi.multimesh != null and mmi.multimesh.instance_count > 1:
				# T-364: a MultiMesh of lamps (the runway's edge rows, the approach lanes) gets a card a lamp, not one
				# for the whole row: [node, energy, material, the lamp's place, its card's size]
				var lamp_d: float = mmi.multimesh.mesh.get_aabb().get_longest_axis_size() if mmi.multimesh.mesh != null else 0.3
				for k: int in mmi.multimesh.instance_count:
					_glow_lamps.append([gi, e if e > 0.05 else float(g.get("airfield_on_energy", 4.0)), gm,
						mmi.global_transform * mmi.multimesh.get_instance_transform(k).origin, lamp_d * float(g.get("airfield_size_k", 3.0))])
			else:
				_glow_lamps.append([gi, e if e > 0.05 else float(g.get("airfield_on_energy", 4.0)), gm])
	if _glow_lamps.is_empty():
		return
	var mm: MultiMesh = MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.use_custom_data = true
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(1, 1)
	mm.mesh = q
	mm.instance_count = _glow_lamps.size()
	var aabb: AABB = AABB()
	for i: int in _glow_lamps.size():
		var node: Node3D = _glow_lamps[i][0]
		var size: float
		var col: Color
		var at: Vector3 = node.global_position
		if node is Light3D:
			var l: Light3D = node as Light3D
			var reach: float = (l as OmniLight3D).omni_range if l is OmniLight3D else (l as SpotLight3D).spot_range
			size = clampf(float(g.get("size_k", 0.55)) * sqrt(float(_glow_lamps[i][1]) * reach), float(g.get("min_size_m", 1.2)), float(g.get("max_size_m", 14.0)))
			col = l.light_color
		elif _glow_lamps[i].size() > 3:
			at = _glow_lamps[i][3]
			size = clampf(float(_glow_lamps[i][4]), float(g.get("min_size_m", 1.2)), float(g.get("max_size_m", 14.0)))
			col = (_glow_lamps[i][2] as StandardMaterial3D).emission
		else:
			var box: AABB = node.global_transform * (node as VisualInstance3D).get_aabb()
			at = box.get_center()
			size = clampf(box.get_longest_axis_size() * float(g.get("airfield_size_k", 3.0)), float(g.get("min_size_m", 1.2)), float(g.get("max_size_m", 14.0)))
			col = (_glow_lamps[i][2] as StandardMaterial3D).emission
		mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, at))
		mm.set_instance_color(i, col)
		mm.set_instance_custom_data(i, Color(size, 1.0, 0.0, 0.0))
		aabb = AABB(at, Vector3.ZERO) if i == 0 else aabb.expand(at)
	glow = MultiMeshInstance3D.new()
	glow.name = "FlightLampGlow"
	glow.multimesh = mm
	var m: ShaderMaterial = ShaderMaterial.new()
	m.shader = load(GLOW_SHADER) as Shader
	glow.material_override = m
	glow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glow.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	glow.custom_aabb = aabb.grow(40.0)
	glow.visible = false
	add_child(glow)


## The emissive StandardMaterial3D a glow mesh shows (its override, else its first surface's), or null.
static func _emissive_of(gi: GeometryInstance3D) -> StandardMaterial3D:
	if gi == null:
		return null
	var m: Material = gi.material_override
	if m == null and gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null and (gi as MeshInstance3D).mesh.get_surface_count() > 0:
		m = (gi as MeshInstance3D).get_active_material(0)
	var sm: StandardMaterial3D = m as StandardMaterial3D
	return sm if sm != null and sm.emission_enabled else null


## Each card as lit as its lamp is now (off, hidden by its room or a ViewCells group: 0).
func _update_glow() -> void:
	if glow == null:
		return
	var mm: MultiMesh = glow.multimesh
	for i: int in _glow_lamps.size():
		var l: Variant = _glow_lamps[i][0]
		var k: float = 0.0
		if is_instance_valid(l) and (l as Node3D).is_visible_in_tree():
			if l is Light3D:
				k = clampf(LampGlow.energy_of(l as Light3D) / float(_glow_lamps[i][1]), 0.0, 1.5)
				mm.set_instance_transform(i, Transform3D(Basis.IDENTITY, (l as Light3D).global_position))
			elif is_instance_valid(_glow_lamps[i][2]):
				k = clampf((_glow_lamps[i][2] as StandardMaterial3D).emission_energy_multiplier / float(_glow_lamps[i][1]), 0.0, 1.5)
		var cd: Color = mm.get_instance_custom_data(i)
		if not is_equal_approx(cd.g, k):
			cd.g = k
			mm.set_instance_custom_data(i, cd)


# ================================================================== every frame

func tick(delta: float) -> void:
	if cam == null or not is_instance_valid(cam):
		return
	_drain_small()
	for sun: Variant in _sun_off:
		if is_instance_valid(sun) and (sun as DirectionalLight3D).shadow_enabled:
			_put(sun as DirectionalLight3D, &"shadow_enabled", false)
	var p: Vector3 = cam.global_position
	var target: float = clouds.density(p) if clouds != null else 0.0
	in_cloud = lerpf(in_cloud, target, 1.0 - exp(-6.0 * delta)) if delta > 0.0 else target
	var fd: Vector3 = fog_depth(in_cloud)
	var fog_col: Color = Color(0.07, 0.09, 0.15)
	var linear: bool = false
	var amb: Color = Color(0.1, 0.12, 0.18)
	if _world_env != null and flight_env != null:
		for k: String in ENV_COPY:
			var v: Variant = _world_env.get(k)
			if flight_env.get(k) != v:
				flight_env.set(k, v)
		if flight_env.sky != _world_env.sky:
			flight_env.sky = _world_env.sky
		fog_col = _world_env.fog_light_color * _world_env.fog_light_energy
		amb = _world_env.ambient_light_color * _world_env.ambient_light_energy
	var key: Color = Color(0.3, 0.33, 0.45)
	if _key == null:
		_key = map.find_child("Moon", false, false) as DirectionalLight3D
	if _key != null and is_instance_valid(_key):
		key = _key.light_color * _key.light_energy * (1.0 if _key.visible else 0.0)
	# the haze: in flight the land fades into the sky dome's own horizon colour (aerial perspective), so the far
	# country meets the sky without an edge; the dome's under-horizon half, the far shaders and the clouds take it too
	if _land != null and _land.sky_mat != null and _land.sky_mat.get_shader_parameter("horizon") is Vector3:
		var hv: Vector3 = _land.sky_mat.get_shader_parameter("horizon")
		fog_col = Color(hv.x, hv.y, hv.z)
		linear = true
	var cloud_col: Color = amb * 0.95 + key * 0.75
	if flight_env != null:
		_flight_fog(flight_env, in_cloud)
		# (T-610: the dome's horizon is a linear colour, as its shader takes it; an Environment's is not. Unconverted the
		# built-in fog was all but black, and the runways, the roofs and the sea went dark with distance, not hazy)
		flight_env.fog_light_color = (fog_col.linear_to_srgb() if linear else fog_col).lerp(cloud_col, in_cloud)
		flight_env.fog_light_energy = 1.0
	if clouds != null and clouds.visible:
		clouds.tick(delta, p, key, amb, fog_col, fd)
	if _land != null:
		var fogv: Vector3 = Vector3(fog_col.r, fog_col.g, fog_col.b)
		var rid: Dictionary = cfg.get("ridges", {})
		for m: ShaderMaterial in _land.far_mats:
			_param(m, &"depth_mix", 1.0)
			_param(m, &"depth_fog", fd)
			_param(m, &"fog_color", fogv)
			if m.get_shader_parameter("ridge") != null and float(m.get_shader_parameter("ridge")) > 0.5:
				_param(m, &"wood_mul", float(rid.get("wood_mul", 0.35)))
				_param(m, &"snow_bias", float(rid.get("snow_bias", 0.3)))
		if _land.sky_mat != null:
			var c: Dictionary = cfg.get("clouds", {})
			var above: float = smoothstep(float(c.get("top_m", 500.0)) - 20.0, float(c.get("top_m", 500.0)) + 80.0, p.y)
			var base_cover: float = 0.62
			for e: Array in _params:
				if e[0] == _land.sky_mat and e[1] == &"cloud_cover" and e[2] != null:
					base_cover = float(e[2])
			_param(_land.sky_mat, &"cloud_cover", lerpf(base_cover, float(c.get("above_cover", 0.18)), above))
			_param(_land.sky_mat, &"haze_color", Vector3(fog_col.r, fog_col.g, fog_col.b) * 1.0)
	if glow != null:
		var gm: ShaderMaterial = glow.material_override as ShaderMaterial
		gm.set_shader_parameter("fog_depth", fd)
		_glow_t -= delta
		if _glow_t <= 0.0:
			_glow_t = 0.25
			_update_glow()


## The Landscape's mist cards (told by their material: Godot renames all but the first "Mist" sibling).
static func mist_cards(land: Landscape) -> Array[Node]:
	var out: Array[Node] = []
	if land == null:
		return out
	for n: Node in land.get_children():
		if n is MeshInstance3D and (n as MeshInstance3D).material_override is ShaderMaterial \
				and land.mist_mats.has((n as MeshInstance3D).material_override as ShaderMaterial):
			out.append(n)
	return out


static func _all(root: Node, pred: Callable) -> Array[Node]:
	var out: Array[Node] = []
	if root == null:
		return out
	var stack: Array[Node] = [root]
	while not stack.is_empty():
		var n: Node = stack.pop_back()
		if bool(pred.call(n)):
			out.append(n)
		for c: Node in n.get_children():
			stack.append(c)
	return out
