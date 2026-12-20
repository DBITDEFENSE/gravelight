class_name PerkFx
extends Node3D
## The owner (2026-12-19): "the tiers for the explosion one when you slide ... a little bit more powerful explosion the
## more tiers it goes up, along with different color explosions, or maybe even different effects. We just need more
## visual cues for what these perks do and how they do."
##
## Presentation only, pooled, owned by Effects (Effects.perk_fx). Two things are drawn here:
##   slide_blast(pos, radius, tier)   Blastproof Bock's shockwave in its tier's own look (perk_fx.json slide_blast):
##                                    a ring of the tier's colour racing out to the REAL radius (what it reaches is
##                                    what you see), a second ring from tier II, a core flash, sparks thrown higher
##                                    each tier, a lamp of the colour, the floor's dust at the rim from tier III;
##                                    the fireball itself is still Effects.explosion, a little bigger each tier
##   cue(pos, perk_id, effect)        a ring of the tonic's own colour round the feet when one of its effects fires
##                                    (perk_fx.json cues, the rows with ring_m above 0)
## The damage, the stagger and who is hit stay where they were (Player._shockwave, PerkManager).

const SLOTS: int = 6
const VM_LAYER: int = 1 << 19   # the viewmodel's layer: these lamps do not light the gun in your hands

static var _cfg: Dictionary = {}

var _roots: Array[Node3D] = []
var _ring_a: Array[MeshInstance3D] = []
var _ring_b: Array[MeshInstance3D] = []
var _core: Array[MeshInstance3D] = []
var _sparks: Array[CPUParticles3D] = []
var _lights: Array[OmniLight3D] = []
var _age: PackedFloat32Array = PackedFloat32Array()      # seconds since the pulse began; < 0 = waiting out its delay
var _life: PackedFloat32Array = PackedFloat32Array()     # the pulse's length; 0 = the slot is free
var _radius: PackedFloat32Array = PackedFloat32Array()
var _peak: PackedFloat32Array = PackedFloat32Array()     # the lamp's peak energy
var _two: PackedByteArray = PackedByteArray()            # 1 = the second ring runs too
var _col_a: PackedColorArray = PackedColorArray()
var _col_b: PackedColorArray = PackedColorArray()
var _next: int = 0
## What was drawn (tests, the dev overlay): pulses begun, the last slide blast's tier and radius.
var stats: Dictionary = {"pulses": 0, "blasts": 0, "cues": 0, "last_tier": 0, "last_radius": 0.0, "last_color": Color.BLACK}


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json("res://data/gravelight/perk_fx.json")
	return _cfg


## The look of a Blastproof Bock shockwave at `tier` (1..4; anything else reads as the nearest).
static func blast_look(tier: int) -> Dictionary:
	var rows: Dictionary = cfg().get("slide_blast", {})
	return rows.get(str(clampi(tier, 1, 4)), rows.get("1", {})) as Dictionary


## The cue row of `perk_id`'s `effect` ({} when that proc has none: the cap just pops).
static func cue_row(perk_id: StringName, effect: StringName) -> Dictionary:
	return (cfg().get("cues", {}) as Dictionary).get("%s.%s" % [perk_id, effect], {}) as Dictionary


## A tonic's own colour (the enamel of its cap; perks.json "color" for a tonic the caps do not list).
static func perk_color(perk_id: StringName) -> Color:
	var enamel: Array = PerkCap.ENAMEL.get(String(perk_id), [])
	if not enamel.is_empty():
		return Color(str(enamel[0]))
	var row: Dictionary = (GLData.table("perks")["perks"] as Dictionary).get(String(perk_id), {})
	return Color(str(row.get("color", "#d8c9a0")))


func _ready() -> void:
	var ring_mesh: TorusMesh = TorusMesh.new()
	ring_mesh.inner_radius = 0.93
	ring_mesh.outer_radius = 1.0
	ring_mesh.rings = 48
	ring_mesh.ring_segments = 6
	var sphere: SphereMesh = SphereMesh.new()
	sphere.radius = 0.5
	sphere.height = 1.0
	sphere.radial_segments = 16
	sphere.rings = 8
	var spark_mesh: BoxMesh = BoxMesh.new()
	spark_mesh.size = Vector3(0.035, 0.035, 0.22)
	for i: int in SLOTS:
		var root: Node3D = Node3D.new()
		root.name = "Pulse%d" % i
		var a: MeshInstance3D = _ring(ring_mesh)
		var b: MeshInstance3D = _ring(ring_mesh)
		var core: MeshInstance3D = MeshInstance3D.new()
		core.mesh = sphere
		core.material_override = _glow()
		core.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var sp: CPUParticles3D = CPUParticles3D.new()
		sp.emitting = false
		sp.one_shot = true
		sp.explosiveness = 1.0
		sp.lifetime = 0.5
		sp.mesh = spark_mesh
		sp.material_override = _glow()
		sp.spread = 86.0
		sp.direction = Vector3.UP
		sp.gravity = Vector3(0, -9.0, 0)
		sp.scale_amount_min = 0.5
		sp.scale_amount_max = 1.5
		sp.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var light: OmniLight3D = OmniLight3D.new()
		light.shadow_enabled = false
		light.omni_range = 8.0
		light.light_energy = 0.0
		light.light_cull_mask = 0xFFFFF & ~VM_LAYER
		light.position.y = 0.6
		for n: Node3D in [a, b, core, sp, light]:
			root.add_child(n)
		root.hide()
		add_child(root)
		_roots.append(root)
		_ring_a.append(a)
		_ring_b.append(b)
		_core.append(core)
		_sparks.append(sp)
		_lights.append(light)
		_age.append(0.0)
		_life.append(0.0)
		_radius.append(1.0)
		_peak.append(0.0)
		_two.append(0)
		_col_a.append(Color.WHITE)
		_col_b.append(Color.WHITE)
	set_process(false)


static func _glow() -> StandardMaterial3D:
	var m: StandardMaterial3D = StandardMaterial3D.new()
	m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	m.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	m.albedo_color = Color.WHITE
	return m


static func _ring(mesh: Mesh) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = mesh
	mi.material_override = _glow()
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return mi


## How many pulses are running or waiting (tests; 0 = this node sleeps).
func live_count() -> int:
	var n: int = 0
	for i: int in SLOTS:
		if _life[i] > 0.0:
			n += 1
	return n


## One pulse at `pos` out to `radius` m: `look` is a perk_fx.json slide_blast row (or the same keys for a cue). It
## starts after `delay` seconds (a tier's late ring). Returns the slot it took.
func pulse(pos: Vector3, radius: float, look: Dictionary, delay: float = 0.0) -> int:
	var i: int = _next
	_next = (_next + 1) % SLOTS
	var seconds: float = maxf(0.1, float(look.get("seconds", cfg().get("ring_seconds", 0.45))))
	var col: Color = Color(str(look.get("color", "#ffffff")))
	_col_a[i] = col
	_col_b[i] = Color(str(look.get("color2", look.get("color", "#ffffff"))))
	_two[i] = 1 if int(look.get("rings", 1)) >= 2 else 0
	_age[i] = -maxf(0.0, delay)
	_life[i] = seconds
	_radius[i] = maxf(0.2, radius)
	_peak[i] = float(look.get("light", 0.0))
	var root: Node3D = _roots[i]
	root.global_position = pos
	root.visible = delay <= 0.0
	(_core[i].material_override as StandardMaterial3D).albedo_color = Color(str(look.get("core", look.get("color", "#ffffff"))), 0.0)
	_lights[i].light_color = col
	_lights[i].omni_range = maxf(4.0, radius * 2.2)
	_lights[i].light_energy = 0.0
	var sp: CPUParticles3D = _sparks[i]
	var count: int = roundi(float(look.get("sparks", 0)) * Effects.particles_k())
	sp.emitting = false
	if count > 0:
		sp.amount = count
		var v: float = float(look.get("spark_speed", 8.0))
		sp.initial_velocity_min = v * 0.45
		sp.initial_velocity_max = v
		sp.lifetime = clampf(0.3 + float(look.get("lift_m", 0.3)) * 0.35, 0.3, 0.9)
		(sp.material_override as StandardMaterial3D).albedo_color = col
		sp.set_meta(&"armed", true)
	else:
		sp.set_meta(&"armed", false)
	_draw(i, 0.0)
	stats["pulses"] = int(stats["pulses"]) + 1
	set_process(true)
	return i


## Blastproof Bock's shockwave at `pos` reaching `radius` m, in the look of `tier`. `aftershock` true draws the late
## second ring of tier IV (its own colour) in place of the first blast.
func slide_blast(pos: Vector3, radius: float, tier: int, aftershock: bool = false) -> void:
	var look: Dictionary = blast_look(tier)
	if aftershock:
		look = look.duplicate()
		look["color"] = look.get("aftershock_color", look.get("color2", look.get("color", "#ffffff")))
		look["color2"] = look["color"]
		look["rings"] = 1
		look["sparks"] = int(float(look.get("sparks", 0)) * 0.5)
	pulse(pos + Vector3.UP * 0.08, radius, look)
	if bool(look.get("dust", false)) and not aftershock:
		# the floor answers at the rim: four puffs where the ring lands (cheap, pooled in Effects)
		for k: int in 4:
			var a: float = TAU * (float(k) + 0.5) / 4.0
			Effects.dust_puff(pos + Vector3(cos(a), 0.0, sin(a)) * radius * 0.8 + Vector3.UP * 0.1, "stone", 5)
	stats["blasts"] = int(stats["blasts"]) + 1
	stats["last_tier"] = clampi(tier, 1, 4)
	stats["last_radius"] = radius
	stats["last_color"] = Color(str(look.get("color", "#ffffff")))


## The ring round the feet for `perk_id`'s `effect` at `pos` (nothing when that cue has no ring).
func cue(pos: Vector3, perk_id: StringName, effect: StringName) -> void:
	var row: Dictionary = cue_row(perk_id, effect)
	var r: float = float(row.get("ring_m", 0.0))
	if r <= 0.0:
		return
	var col: Color = perk_color(perk_id)
	if col.get_luminance() < 0.22:
		col = col.lightened(0.45)   # (a dark enamel would not read as light: the magpie's charcoal, the cherry red)
	pulse(pos + Vector3.UP * 0.06, r, {"color": "#" + col.to_html(false), "rings": 1, "sparks": 0, "light": 1.6,
		"seconds": float(cfg().get("ring_seconds", 0.45))})
	stats["cues"] = int(stats["cues"]) + 1


func _process(delta: float) -> void:
	var live: bool = false
	for i: int in SLOTS:
		if _life[i] <= 0.0:
			continue
		live = true
		_age[i] += delta
		if _age[i] < 0.0:
			continue
		_roots[i].show()
		var sp: CPUParticles3D = _sparks[i]
		if bool(sp.get_meta(&"armed", false)):
			sp.set_meta(&"armed", false)
			sp.restart()
			sp.emitting = true
		var k: float = clampf(_age[i] / _life[i], 0.0, 1.0)
		_draw(i, k)
		# the sparks outlive the ring a little
		if _age[i] >= _life[i] + sp.lifetime:
			_life[i] = 0.0
			_roots[i].hide()
			_lights[i].light_energy = 0.0
	if not live:
		set_process(false)


## Slot `i` at `k` of its run (0 born .. 1 at the radius and gone).
func _draw(i: int, k: float) -> void:
	var grow: float = 1.0 - (1.0 - k) * (1.0 - k)          # fast out of the middle, easing onto the radius
	var fade: float = 1.0 - k
	var r: float = maxf(0.05, _radius[i] * grow)
	_ring_a[i].scale = Vector3(r, 1.0 + 2.0 * fade, r)      # a thick lip at birth, a thin line at the rim
	(_ring_a[i].material_override as StandardMaterial3D).albedo_color = Color(_col_a[i], fade * 0.95)
	_ring_b[i].visible = _two[i] == 1
	if _two[i] == 1:
		var k2: float = clampf((k - 0.18) / 0.82, 0.0, 1.0)   # the second ring leaves a beat later and runs to 72%
		var r2: float = maxf(0.05, _radius[i] * 0.72 * (1.0 - (1.0 - k2) * (1.0 - k2)))
		_ring_b[i].scale = Vector3(r2, 1.0 + 1.4 * (1.0 - k2), r2)
		(_ring_b[i].material_override as StandardMaterial3D).albedo_color = Color(_col_b[i], (1.0 - k2) * 0.8 if k > 0.18 else 0.0)
	var flash: float = clampf(1.0 - k * 3.2, 0.0, 1.0)
	_core[i].scale = Vector3.ONE * lerpf(0.3, minf(1.6, _radius[i] * 0.45), 1.0 - flash)
	var cm: StandardMaterial3D = _core[i].material_override
	cm.albedo_color.a = flash * 0.7
	_lights[i].light_energy = _peak[i] * fade * fade
