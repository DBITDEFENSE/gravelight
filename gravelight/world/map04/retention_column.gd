class_name RetentionColumn
extends Interactable
## One of Funkstelle 7's shortwave transmitters. A Lodestone shot lifts the
## cutout cover, exposing the fuse. The same flags drive the host and the
## clients, including players who arrive after a fuse was already pulled.

@export var column_id: StringName = &"column_1"
@export var index: int = 1
@export var panel_key: String = "ADLER"

var dark: bool = false
var cap_lifted: bool = false
var cfg: Dictionary = {}
var _cap: Node3D
var _glow: OmniLight3D
var _lattice: Array[MeshInstance3D] = []
var _fuse: MeshInstance3D
var _number: Label3D
var _hum: AudioStreamPlayer3D = null


func _ready() -> void:
	interact_size = Vector3(2.4, 2.2, 2.4)
	interact_offset = Vector3(0, 1.1, 0)
	super._ready()
	add_to_group(&"retention_columns")
	cfg = _load_cfg()
	GLBus.weapon_fired.connect(_on_weapon_fired)
	GLBus.flag_changed.connect(_on_flag_changed)
	if AudioDirector.has_sound("hum"):
		_hum = AudioDirector.make_loop_3d("hum", self, -10.0)


func _on_flag_changed(flag: StringName, value: Variant) -> void:
	if flag == StringName("cap_lifted_%d" % index) and bool(value):
		_raise_cover()
	elif flag == StringName("column_%d_dark" % index) and bool(value):
		_power_down()


func _load_cfg() -> Dictionary:
	var path: String = "res://data/gravelight/%s.json" % String(GameState.map_id).get_slice("_", 0)
	if GameState.map_id == &"" or not FileAccess.file_exists(path):
		return {}
	return GLData.load_json(path).get("columns", {})


func build_greybox() -> void:
	var lat: Node3D = Node3D.new()
	lat.name = "Lattice"
	add_child(lat)
	var h: float = 6.0
	for c: Vector2 in [Vector2(-0.6, -0.6), Vector2(0.6, -0.6), Vector2(-0.6, 0.6), Vector2(0.6, 0.6)]:
		_lattice.append(Props.strut(lat, Vector3(c.x, 0.0, c.y), Vector3(c.x * 0.6, h, c.y * 0.6), 0.08, "steel"))
	for k: int in 5:
		var y: float = 1.0 + 1.1 * float(k)
		var s: float = 0.6 - 0.07 * float(k)
		_lattice.append(Props.strut(lat, Vector3(-s, y, -s), Vector3(s, y, s), 0.05, "steel"))
		_lattice.append(Props.strut(lat, Vector3(s, y, -s), Vector3(-s, y, s), 0.05, "steel"))
	Props.block(lat, Vector3(-0.9, 0.0, -0.9), Vector3(0.9, 0.25, 0.9), "steel")
	_cap = Node3D.new()
	_cap.name = "Cap"
	_cap.position = Vector3(0, h, 0)
	add_child(_cap)
	# Ceramic insulators stacked above the windings and their copper bands.
	for step in 5:
		Props.cyl(lat, Vector3(0, 1.5 + step * 0.8, 0), 0.24, 0.55, "machine_grey")
		for ring in 3:
			Props.cyl(lat, Vector3(0, 1.29 + step * 0.8 + ring * 0.19, 0), 0.27, 0.05, "brass")
	Props.block(_cap, Vector3(-0.62, 0.0, -0.62), Vector3(0.62, 0.12, 0.62), "chrome")
	Props.block(_cap, Vector3(-0.5, 0.12, -0.5), Vector3(0.5, 0.42, 0.5), "machine_grey")
	Props.block(_cap, Vector3(-0.56, 0.42, -0.56), Vector3(0.56, 0.52, 0.56), "chrome")
	for s: float in [-1.0, 1.0]:
		Props.obox(_cap, Vector3(s * 0.12, 0.27, 0.505), Vector3(0.03, 0.26, 0.01), "brass", Vector3(0, 0, s * 22.0))
	Props.block(_cap, Vector3(-0.2, 0.52, -0.2), Vector3(0.2, 0.62, 0.2), "steel")
	for i in 3:
		Props.cyl(_cap, Vector3(0, 0.68 + i * 0.15, 0), 0.18, 0.1, "chrome")
	_glow = OmniLight3D.new()
	_glow.position = Vector3(0, 3.0, 0)
	_glow.light_color = Color(1.0, 0.61, 0.23)
	_glow.light_energy = 1.8
	_glow.omni_range = 9.0
	_glow.light_volumetric_fog_energy = 1.0
	_glow.shadow_enabled = false
	add_child(_glow)
	Props.obox(self, Vector3(0, 0.82, 0.71), Vector3(0.94, 1.13, 0.38), "machine_grey")
	Props.obox(self, Vector3(0, 1.15, 0.916), Vector3(0.87, 0.36, 0.04), "brass")
	# The cabinet faces away from the coil light. A hooded pilot illuminates
	# the actual pull point, including during the hall's night phase.
	Props.obox(self, Vector3(0, 1.41, 0.94), Vector3(0.92, 0.08, 0.24), "steel")
	var pilot := OmniLight3D.new()
	pilot.position = Vector3(0, 1.34, 1.17)
	pilot.light_color = Color(1.0, 0.79, 0.49)
	pilot.light_energy = 0.48
	pilot.omni_range = 1.5
	pilot.set_meta("zone", &"E_HALL")
	add_child(pilot)
	var plate := add_label(self, "SENDER  %02d\n%s" % [index, panel_key], Vector3(0, 1.15, 0.94), 42,
		Color(0.12, 0.08, 0.04), SurfaceText.PRINT)
	plate.rotation.y = 0.0
	plate.pixel_size = 0.0028
	plate.outline_size = 0
	plate.shaded = false
	for side: float in [-1.0, 1.0]:
		Props.cyl(self, Vector3(side * 0.23, 0.71, 0.98), 0.07, 0.19, "brass", Vector3(90, 0, 0))
	_fuse = Props.cyl(self, Vector3(0, 0.71, 1.07), 0.06, 0.52, "chrome", Vector3(0, 0, 90))
	# Rivet the call sign to the steel frame, readable across the room.
	Props.obox(lat, Vector3(0, 4.2, 0.49), Vector3(1.84, 0.54, 0.11), "steel")
	add_box(lat, Vector3(1.76, 0.46, 0.02), Vector3(0, 4.2, 0.555), greybox_mat(Color(0.08, 0.1, 0.08)))
	for x: float in [-0.82, 0.82]:
		Props.cyl(lat, Vector3(x, 4.2, 0.57), 0.026, 0.02, "brass", Vector3(90, 0, 0))
	_number = add_label(self, panel_key, Vector3(0, 4.2, 0.575), 58, Color(1.0, 0.87, 0.59), SurfaceText.PRINT)
	_number.shaded = false
	_number.rotation.y = 0.0
	_number.pixel_size = 0.006


func get_prompt(player: Player) -> String:
	if dark or player == null or GameState.has_flag(&"renewed"):
		return ""
	if not GameState.has_flag(&"callsigns_known"):
		return "Intercept the call signs at the east air post"
	return "Hold [%s] to pull the %s fuse%s" % [prompt_key(&"interact"), panel_key, "   •   Cover lifted" if cap_lifted else ""]


func can_interact(_player: Player) -> bool:
	return not dark and GameState.has_flag(&"callsigns_known") and not GameState.has_flag(&"renewed")


func hold_time(_player: Player) -> float:
	return float(cfg.get("lifted_read_seconds", 1.0)) if cap_lifted else float(cfg.get("read_seconds", 4.0))


func interact(player: Player) -> void:
	if can_interact(player):
		disable_transmitter()


func disable_transmitter() -> void:
	if dark or not Net.is_authority():
		return
	lift_cap()
	GameState.set_flag(StringName("column_%d_dark" % index))


func _power_down() -> void:
	if dark:
		return
	dark = true
	if _fuse != null:
		_fuse.hide()
		_number.text = "AUS"
		_number.modulate = Color(0.54, 0.57, 0.48)
	for m: MeshInstance3D in _lattice:
		if is_instance_valid(m):
			m.material_override = Mats.get_mat("machine_grey")
	if _glow != null:
		var tw: Tween = create_tween()
		tw.tween_property(_glow, "light_energy", 0.0, 1.6)
	if _hum != null and is_instance_valid(_hum):
		_hum.stop()
	AudioDirector.play_3d("board_slam", global_position + Vector3.UP * 2.0, -2.0, 0.6)


func lift_cap() -> void:
	if not cap_lifted and Net.is_authority():
		GameState.set_flag(StringName("cap_lifted_%d" % index))


func _raise_cover() -> void:
	if cap_lifted:
		return
	cap_lifted = true
	if _cap != null:
		var tw: Tween = create_tween()
		tw.tween_property(_cap, "position:y", _cap.position.y + 1.4, 1.2).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


## True when a shot from `origin` along `dir` passes within `r` of the cap at `cap_pos` (the Lodestone's lift ray).
static func ray_near(origin: Vector3, dir: Vector3, cap_pos: Vector3, r: float, max_dist: float = 12.0) -> bool:
	var d: Vector3 = dir.normalized()
	var to: Vector3 = cap_pos - origin
	var t: float = to.dot(d)
	if t < 0.0 or t > max_dist:
		return false
	return (to - d * t).length() <= r


func _on_weapon_fired(_player: int, weapon_id: StringName, _upgraded: bool, origin: Vector3, direction: Vector3) -> void:
	if dark or cap_lifted or not String(weapon_id).begins_with("lodestone") or _cap == null:
		return
	if ray_near(origin, direction, _cap.global_position + Vector3.UP * 0.4, 1.4):
		lift_cap()
		AudioDirector.play_3d("door_open", _cap.global_position, -4.0, 0.3)
