class_name MoonRing
extends Node3D
## T-626 (the owner, 30 December: "create an Easter egg ... to the moon map"): the Ring of Nine wakes. What is seen of the
## quest map04d_ring (data/gravelight/quests/map04d_ring.json) and the rules of its own:
##   the log    in the cockpit of Wiederkehr 1                                       (s1, a QuestInteract)
##   the Ear    its desk turns the dish to the Ring; five faces of the Moon on the screen, five tones   (s2)
##   the Ring   nine stones, each with a face; touched in the Ear's order they stay lit; a wrong one and the dead come (s3)
##   the basin  drinks whoever dies between the stones                               (s4)
##   the gun    a mirror, a lens and a cell, put together at the ice works: the SUNCATCHER (s5, s6)
##   the Sun    let into the full basin                                               (s7)
##   the king   DER GEZEITENKÖNIG comes up out of it (BossParade, TideKing)          (s8)
## The host owns the quest; every machine draws the same picture from one small state (_state, sent when it changes).

const QUEST: StringName = &"map04d_ring"
const FACES: PackedStringArray = ["NEW MOON", "WAXING CRESCENT", "FIRST QUARTER", "WAXING GIBBOUS", "FULL MOON", "WANING GIBBOUS", "LAST QUARTER", "WANING CRESCENT", "ECLIPSE"]
const INNER_M: float = 12.5            # how far from the middle a death still counts for the basin
const BURN_TICKS: int = 45             # of the Suncatcher's beam
const VIOLET := Color(0.66, 0.38, 1.0)
const GOLD := Color(1.0, 0.72, 0.3)
## part -> the two places it may lie (x, z)
const PLACES: Dictionary = {
	"mirror": [[-130.6, 154.6], [-41.0, 109.0]],
	"lens": [[-104.0, 128.5], [83.6, 162.2]],
	"cell": [[78.6, 128.6], [17.2, 139.0]]}
const AIR_M: float = 13.0              # awake, the Ring holds air as far as its stones and a step outside
const LOG_AT := Vector3(-143.4, 0.0, 86.2)
const BENCH_AT := Vector3(82.4, 0.0, 154.9)

var map: MapRoot
var west: MoonWest
var stones: Array[RingStone] = []
var parts: Array[MoonPart] = []
var bench: SuncatcherBench
var shown: Array = []                  # the state that is drawn now
var air: RingAir
var _burn: int = 0
var _t: float = 0.0
var _king_t: float = 0.0
var _liquid: MeshInstance3D
var _liquid_mat: StandardMaterial3D
var _basin_light: OmniLight3D
var _screen: Array[MeshInstance3D] = []
var _screen_mat: Array[StandardMaterial3D] = []
var _beams: Array[MeshInstance3D] = []
var _beam_mat: StandardMaterial3D
var _beam_a: float = 0.0
var _beam_to: float = 0.0
var _song_t: float = 3.0
var _song_i: int = -1
var _level: float = 0.0
var _life: float = 0.0


static func build(root: MapRoot, w: MoonWest) -> MoonRing:
	var r: MoonRing = MoonRing.new()
	r.name = "MoonRing"
	r.map = root
	r.west = w
	root.add_child(r)
	r._build()
	return r


# ---------------------------------------------------------------- the faces of the Moon

## Face `i` as a flat figure of radius `r`, lit part only, seen from -Z.
static func face_mesh(i: int, r: float) -> ArrayMesh:
	var st: SurfaceTool = SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	const N: int = 28
	var ring_w: float = 0.9 if i != 8 else 0.8
	for k: int in 40:   # the rim every face has
		var a: float = TAU * k / 40.0
		var b: float = TAU * (k + 1) / 40.0
		_quad(st, _on(a, r), _on(b, r), _on(b, r * ring_w), _on(a, r * ring_w))
	if i == 8:   # the eclipse: twelve rays outside a dark disc
		for k: int in 12:
			var a: float = TAU * k / 12.0
			var long: float = 1.42 if k % 3 == 0 else 1.24
			_quad(st, _on(a - 0.07, r * 1.06), _on(a + 0.07, r * 1.06), _on(a + 0.02, r * long), _on(a - 0.02, r * long))
	elif i > 0:
		var c: float = [0.0, 0.62, 0.0, -0.62, -1.0, -0.62, 0.0, 0.62][i]   # where the shadow's edge runs, of the disc's half width
		var side: float = -1.0 if i <= 4 else 1.0                          # (the waxing Moon is lit on the right of who looks)
		var q: float = r * 0.82
		for k: int in N:
			var y0: float = lerpf(-q, q, float(k) / N)
			var y1: float = lerpf(-q, q, float(k + 1) / N)
			var w0: float = sqrt(maxf(0.0, q * q - y0 * y0))
			var w1: float = sqrt(maxf(0.0, q * q - y1 * y1))
			_quad(st, Vector3(side * c * w0, y0, 0), Vector3(side * w0, y0, 0), Vector3(side * w1, y1, 0), Vector3(side * c * w1, y1, 0))
	st.generate_normals()
	return st.commit()


static func _on(a: float, r: float) -> Vector3:
	return Vector3(cos(a) * r, sin(a) * r, 0)


static func _quad(st: SurfaceTool, a: Vector3, b: Vector3, c: Vector3, d: Vector3) -> void:
	for v: Vector3 in [a, b, c, a, c, d]:
		st.add_vertex(v)


static func glow_paint(col: Color, energy: float) -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.albedo_color = Color(col.r * 0.4, col.g * 0.4, col.b * 0.4)
	m.emission_enabled = true
	m.emission = col
	m.emission_energy_multiplier = energy
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	return m


# ---------------------------------------------------------------- what stands there

func _build() -> void:
	var c: Vector3 = MoonWest.RING
	for i: int in 9:
		var s: RingStone = RingStone.new()
		s.name = "RingStone%d" % i
		s.index = i
		s.ring = self
		var out: Vector3 = (MoonWest.stone_at(i) - c).normalized()
		s.position = c + out * (MoonWest.RING_R - 0.84) + Vector3.UP * 1.7
		s.rotation.y = atan2(out.x, out.z)
		add_child(s)
		stones.append(s)
	# what the basin holds, and what the Sun has to be let into
	_liquid = MeshInstance3D.new()
	var cm: CylinderMesh = CylinderMesh.new()
	cm.top_radius = 2.12
	cm.bottom_radius = 2.12
	cm.height = 0.04
	cm.radial_segments = 40
	_liquid.mesh = cm
	_liquid_mat = glow_paint(VIOLET, 1.6)
	_liquid_mat.roughness = 0.08
	_liquid_mat.normal_enabled = true
	var nt: NoiseTexture2D = NoiseTexture2D.new()
	nt.width = 128
	nt.height = 128
	nt.seamless = true
	nt.as_normal_map = true
	nt.noise = FastNoiseLite.new()
	_liquid_mat.normal_texture = nt
	_liquid_mat.uv1_scale = Vector3.ONE * 3.0
	_liquid.material_override = _liquid_mat
	_liquid.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_liquid.position = c + Vector3.UP * 0.18
	_liquid.visible = false
	add_child(_liquid)
	_basin_light = MoonKit.lamp(self, "BasinLight", c + Vector3.UP * 1.2, VIOLET, 0.0, 13.0, &"C_YARD")
	_basin_light.set_meta("no_dim", true)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Basin"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var cy: CylinderShape3D = CylinderShape3D.new()
	cy.radius = 2.62
	cy.height = 0.7
	cs.shape = cy
	body.add_child(cs)
	body.position = c + Vector3.UP * 0.18
	add_child(body)
	_beam_mat = StandardMaterial3D.new()
	_beam_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_beam_mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_beam_mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	_beam_mat.cull_mode = BaseMaterial3D.CULL_DISABLED
	_beam_mat.albedo_color = Color(VIOLET.r, VIOLET.g, VIOLET.b, 0.0)
	for i: int in 10:
		var bm: MeshInstance3D = MeshInstance3D.new()
		var m: CylinderMesh = CylinderMesh.new()
		m.top_radius = 0.26 if i < 9 else 1.0
		m.bottom_radius = 0.4 if i < 9 else 1.9
		m.height = 90.0
		m.radial_segments = 14
		m.cap_top = false
		m.cap_bottom = false
		bm.mesh = m
		bm.material_override = _beam_mat
		bm.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		bm.position = (MoonWest.stone_at(i) if i < 9 else c) + Vector3.UP * (49.0 if i < 9 else 45.0)
		bm.visible = false
		add_child(bm)
		_beams.append(bm)
	air = RingAir.new()
	air.name = "RingAir"
	air.position = c
	add_child(air)
	_the_ear()
	_the_log()
	for id: String in PLACES:
		var p: MoonPart = MoonPart.new()
		p.name = "MoonPart_%s" % id
		p.part_id = StringName(id)
		p.position = _spot(id, 0)
		add_child(p)
		parts.append(p)
	bench = SuncatcherBench.new()
	bench.name = "SuncatcherBench"
	bench.position = MoonGround.on(BENCH_AT.x, BENCH_AT.z)
	add_child(bench)
	for e: Array in [["FrostFanStand", &"frost_fan", "rack", Vector2(76.0, 155.0), -14.0], ["MoonSickleStand", &"moon_sickle", "rock", Vector2(-127.4, 87.6), 60.0]]:
		var g: MoonGunStand = MoonGunStand.new()
		g.name = str(e[0])
		g.weapon_id = e[1]
		g.look = str(e[2])
		g.position = MoonGround.on((e[3] as Vector2).x, (e[3] as Vector2).y)
		g.rotation.y = deg_to_rad(float(e[4]))
		add_child(g)


func _spot(id: String, which: int) -> Vector3:
	var a: Array = PLACES[id][which]
	return MoonGround.on(float(a[0]), float(a[1]))


## The desk in the Ear's cabin and its screen.
func _the_ear() -> void:
	var k: Vector3 = MoonGround.on(-133.6, 151.6)
	k.y = MoonWest.EAR.y
	var q: QuestInteract = QuestInteract.new()
	q.name = "EarDesk"
	q.target = &"ear_desk"
	q.prompt_text = "turn the Ear to what the pilot heard"
	q.size = Vector3(2.4, 1.6, 0.9)
	q.position = k + Vector3(0, 0.1, 0.5)
	q.add_child(_named("Visual"))   # (the desk is the cabin's own)
	add_child(q)
	for i: int in 5:
		var mi: MeshInstance3D = MeshInstance3D.new()
		var m: StandardMaterial3D = glow_paint(Color(0.5, 0.95, 0.9), 0.0)
		mi.material_override = m
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.position = k + Vector3(0.88 - i * 0.44, 1.5, 0.93)   # (the first one on the left of who looks)
		mi.visible = false
		add_child(mi)
		_screen.append(mi)
		_screen_mat.append(m)


func _the_log() -> void:
	var q: QuestInteract = QuestInteract.new()
	q.name = "WreckLog"
	q.target = &"wreck_log"
	q.prompt_text = "take the wire out of the cockpit's recorder"
	q.size = Vector3(1.0, 1.2, 0.8)
	q.position = MoonGround.on(LOG_AT.x, LOG_AT.z)
	q.rotation.y = PI
	var v: Node3D = _named("Visual")
	q.add_child(v)
	add_child(q)
	var g: Node3D = Props.group(v, "Recorder", Vector3.ZERO)   # torn out of the panel, its spools still in it
	MoonKit.block(g, Vector3(-0.5, 0, -0.26), Vector3(0.5, 0.14, 0.26), "steel")
	MoonKit.obox(g, Vector3(0, 0.42, 0.02), Vector3(0.78, 0.5, 0.36), "dark", Vector3(-12, 0, 3))
	for s: float in [-0.18, 0.18]:
		MoonKit.cyl(g, Vector3(s, 0.5, -0.19), 0.13, 0.05, "steel", Vector3(78, 0, 0))
		MoonKit.cyl(g, Vector3(s, 0.505, -0.215), 0.05, 0.05, "copper", Vector3(78, 0, 0))
	MoonKit.obox(g, Vector3(0, 0.29, -0.2), Vector3(0.5, 0.05, 0.03), "glow_orange", Vector3(-12, 0, 3))
	MoonKit.strut(g, Vector3(0.4, 0.4, 0.1), Vector3(0.9, 0.05, 0.6), 0.04, "copper")
	MoonKit.strut(g, Vector3(0.36, 0.5, 0.12), Vector3(0.7, 0.03, 0.9), 0.03, "rubber")
	Props.bake(g)


static func _named(n: String) -> Node3D:
	var v: Node3D = Node3D.new()
	v.name = n
	return v


func _ready() -> void:
	add_to_group(&"moon_ring")
	GLBus.enemy_killed_at.connect(_on_killed)


# ---------------------------------------------------------------- the host's part

## The five faces the Ear hears, as numbers ([] when the quest is not on this map).
static func order() -> Array:
	var out: Array = []
	for v: Variant in QuestManager.sequence_inputs(QUEST, &"s3_ring") if QuestManager.has_quest(QUEST) else []:
		out.append(int(str(v)))
	return out


## [the Ear is turned, order, lit stones, how full the basin is, parts found, built, the Sun is in it 0..1, over, places]
func now() -> Array:
	if not QuestManager.has_quest(QUEST):
		return [false, [], [], 0.0, [], false, 0.0, false, {}]
	var seq: Array = order()
	var lit: Array = []
	if QuestManager.is_step_done(QUEST, &"s3_ring"):
		lit = range(9)
	elif QuestManager.is_active(QUEST, &"s3_ring"):
		lit = seq.slice(0, int(QuestManager.progress(QUEST, &"s3_ring")) if QuestManager.progress(QUEST, &"s3_ring") != null else 0)
	var fill: float = 0.0
	if QuestManager.is_step_done(QUEST, &"s4_fill"):
		fill = 1.0
	elif QuestManager.is_active(QUEST, &"s4_fill"):
		fill = float(QuestManager.progress(QUEST, &"s4_fill") if QuestManager.progress(QUEST, &"s4_fill") != null else 0) / maxf(1.0, float(QuestManager.kill_target(QuestManager.step_def(QUEST, &"s4_fill"))))
	var found: Array = []
	if QuestManager.is_step_done(QUEST, &"s5_parts"):
		found = PLACES.keys()
	elif QuestManager.progress(QUEST, &"s5_parts") is Array:
		for v: Variant in QuestManager.progress(QUEST, &"s5_parts"):
			found.append(str(v))
	var called: bool = QuestManager.is_step_done(QUEST, &"s7_sun")
	return [QuestManager.is_step_done(QUEST, &"s2_ear"), seq, lit, snappedf(fill, 0.001), found, QuestManager.is_step_done(QUEST, &"s6_build"),
		1.0 if called else snappedf(_burn / float(BURN_TICKS), 0.01), QuestManager.is_complete(QUEST), QuestManager.random_value(QUEST, "places")]


func _physics_process(delta: float) -> void:
	if not Net.is_authority():
		return
	_t -= delta
	_tick_king(delta)
	if _t > 0.0:
		return
	_t = 0.25
	var s: Array = now()
	if s != shown:
		Net.mirror(self, &"_state", [s])
		_state(s)


## A stone was touched (host).
func touch(i: int) -> void:
	var r: Dictionary = QuestManager.submit(&"moon_ring", str(i))
	var what: String = str(r["result"])
	if what == "inactive" or what == "repeat":
		return
	Net.mirror(self, &"_touched", [i, what])
	_touched(i, what)
	if what == "wrong" and map.director != null:
		var pts: Array = []
		for k: int in 5:
			var a: float = TAU * k / 5.0
			pts.append(MoonWest.RING + Vector3(cos(a), 0, sin(a)) * 13.0)
		map.director.spawn_special(&"ganger", 5, pts)


func _on_killed(id: StringName, pos: Vector3, by_player: int) -> void:
	if not Net.is_authority():
		return
	if id == &"tide_king" and QuestManager.is_active(QUEST, &"s8_king"):
		GameState.set_flag(&"tide_king_dead")
	if by_player > 0 and QuestManager.is_active(QUEST, &"s4_fill") and pos.distance_to(MoonWest.RING) <= INNER_M:
		Net.mirror(self, &"_soul", [pos])
		_soul(pos)


## The Suncatcher's beam on the basin (WeaponHolder.shootable_of finds this through the basin's body).
func on_shot(weapon_id: StringName, upgraded: bool, _by: int) -> void:
	if not String(weapon_id).begins_with("suncatcher") or not QuestManager.is_active(QUEST, &"s7_sun"):
		return
	_burn += 2 if upgraded else 1
	if _burn >= BURN_TICKS:
		GameState.set_flag(&"tide_called")


## The king comes when the basin burns, as soon as nobody else holds the floor; if he ever leaves, he comes again.
func _tick_king(delta: float) -> void:
	if not QuestManager.is_active(QUEST, &"s8_king"):
		_king_t = 0.0
		return
	var bp: BossParade = map.get_node_or_null("BossParade") as BossParade
	if bp == null or bp.fighting() or GameState.has_flag(&"boss_fight") or RoundManager.state != RoundManager.State.ROUND:
		return
	_king_t += delta
	if _king_t < 5.0:
		return
	_king_t = -20.0
	bp.at_spot = MoonWest.RING + Vector3(5.6, 0.1, 0.0)
	bp.call_up("tide_king")


# ---------------------------------------------------------------- what every machine sees

func _state(s: Array) -> void:
	var was: Array = shown
	shown = s
	var first: bool = was.is_empty()
	if bool(s[0]) and (first or not bool(was[0])):
		if not first:
			AudioDirector.play_3d("ring_tide", MoonWest.EAR + Vector3.UP * 4.0, 0.0)
		west.turn_ear(-2.35, -1.12, 0.1 if first else 6.0)
		_song_t = 0.5 if first else 6.5
	for i: int in mini(5, (s[1] as Array).size()):
		_screen[i].mesh = face_mesh(int(s[1][i]), 0.15)
		_screen[i].visible = bool(s[0])
	for i: int in stones.size():
		stones[i].lit = (s[2] as Array).has(i)
		stones[i].gold = bool(s[7])
	air.wake((s[2] as Array).size() >= 9)
	var fill: float = float(s[3])
	_liquid.visible = fill > 0.0
	for p: MoonPart in parts:
		var pl: Variant = s[8]
		if pl is Dictionary and (pl as Dictionary).has(String(p.part_id)):
			p.position = _spot(String(p.part_id), 1 if str(pl[String(p.part_id)]) == "b" else 0)
		p.taken = (s[4] as Array).has(String(p.part_id)) or bool(s[5])
	bench.show_parts(s[4], bool(s[5]))
	var called: bool = float(s[6]) >= 1.0
	_beam_to = 0.0 if not called else (0.1 if bool(s[7]) else 0.5)
	if called and not first and float(was[6]) < 1.0:
		AudioDirector.play_3d("king_roar", MoonWest.RING, 4.0)
		AudioDirector.play_3d("ring_tide", MoonWest.RING + Vector3.UP * 3.0, 4.0)
		for i: int in 5:
			BossFx.burst("motes", MoonWest.RING + Vector3(randf_range(-1.5, 1.5), 0.8, randf_range(-1.5, 1.5)), get_tree(), 3.0, 2.4)
	if bool(s[7]) and not first and not bool(was[7]):
		for i: int in 9:
			get_tree().create_timer(0.16 * i, false).timeout.connect(func() -> void: AudioDirector.play_3d("ring_tone_%d" % i, MoonWest.stone_at(i) + Vector3.UP * 2.0, 0.0, 0.0))


func _touched(i: int, what: String) -> void:
	var at: Vector3 = MoonWest.stone_at(i) + Vector3.UP * 2.0
	if what == "wrong":
		AudioDirector.play_3d("ring_wrong", at, 2.0, 0.0)
		for s: RingStone in stones:
			s.flare(Color(1.0, 0.16, 0.1))
		return
	AudioDirector.play_3d("ring_tone_%d" % i, at, 3.0, 0.0)
	stones[i].flare(Color.WHITE)
	BossFx.burst("motes", stones[i].global_position, get_tree(), 1.4, 1.2)
	if what == "done":
		get_tree().create_timer(0.7, false).timeout.connect(func() -> void: AudioDirector.play_3d("ring_tide", MoonWest.RING + Vector3.UP * 2.0, 4.0))


## What is left of somebody goes into the basin.
func _soul(from: Vector3) -> void:
	var mi: MeshInstance3D = MoonKit.ball(self, from + Vector3.UP * 1.0, Vector3.ONE * 0.26, "glow_violet")
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var tw: Tween = mi.create_tween()
	tw.tween_property(mi, "position", from + Vector3.UP * 2.4, 0.35).set_ease(Tween.EASE_OUT)
	tw.tween_property(mi, "position", MoonWest.RING + Vector3.UP * 0.4, 0.55).set_ease(Tween.EASE_IN)
	tw.tween_callback(func() -> void:
		BossFx.burst("motes", mi.position, get_tree(), 1.0, 0.8)
		AudioDirector.play_3d("crystal_pick" if AudioDirector.has_sound("crystal_pick") else "sickle_ring", mi.position, -12.0, 0.2)
		mi.queue_free())


func _process(delta: float) -> void:
	_life += delta
	if shown.is_empty():
		return
	var k: float = 1.0 - exp(-delta * 2.0)
	_level = lerpf(_level, float(shown[3]), k)
	var heat: float = float(shown[6]) if not bool(shown[7]) else 0.25
	if _liquid.visible:
		_liquid.position.y = MoonWest.RING.y + lerpf(0.17, 0.47, _level) + 0.008 * sin(_life * 1.7)
		_liquid_mat.uv1_offset = Vector3(_life * 0.03, _life * 0.05, 0)
		var c: Color = VIOLET.lerp(GOLD, clampf(heat * 1.6, 0.0, 1.0))
		_liquid_mat.emission = c
		_liquid_mat.emission_energy_multiplier = 0.9 + _level * 0.5 + heat * 1.5
		_basin_light.light_color = c
		_basin_light.light_energy = _level * 2.4 + heat * 6.0
	_beam_a = move_toward(_beam_a, _beam_to, delta * 0.35)
	if _beam_a > 0.001 or _beams[0].visible:
		var c2: Color = GOLD if bool(shown[7]) else VIOLET
		_beam_mat.albedo_color = Color(c2.r, c2.g, c2.b, _beam_a * (0.85 + 0.15 * sin(_life * 5.0)))
		for b: MeshInstance3D in _beams:
			b.visible = _beam_a > 0.001
	_sing(delta)


## The Ear plays what it hears, face by face, while somebody is near enough to look.
func _sing(delta: float) -> void:
	if not bool(shown[0]) or (shown[1] as Array).is_empty():
		return
	_song_t -= delta
	if _song_t <= 0.0:
		_song_i += 1
		_song_t = 0.75
		if _song_i >= 5:
			_song_i = -1
			_song_t = 5.0
		elif map.player != null and map.player.global_position.distance_to(_screen[2].global_position) < 22.0 and not bool(shown[7]):
			AudioDirector.play_3d("ring_tone_%d" % int(shown[1][_song_i]), _screen[_song_i].global_position, -3.0, 0.0)
	for i: int in 5:
		_screen_mat[i].emission_energy_multiplier = lerpf(_screen_mat[i].emission_energy_multiplier, 5.0 if i == _song_i else 1.1, 1.0 - exp(-delta * 9.0))


## Awake, the Ring gives air (a post without a post): the fights it asks for are longer than a suit's bottle.
class RingAir:
	extends AirPost
	var _awake: bool = false

	func _init() -> void:
		radius = MoonRing.AIR_M
		active = false

	func _build() -> void:
		pass

	func wake(on: bool) -> void:
		if on != _awake:
			_awake = on
			active = on

	func set_active(on: bool) -> void:   # (a solar flare fails it like the others)
		active = on and _awake
