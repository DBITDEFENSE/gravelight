class_name MusicRadio
extends Interactable
## T-631: a wooden floor radio against a wall (data/gravelight/soundtrack.json "radios": at = the floor point on the
## wall's face, yaw = where it faces, as the weapon locker). Hold [interact] to turn it on: it plays the album, one
## song after another, until somebody turns it off. Nothing else hangs on it: no Scrip, no quest, and the dead do not
## hear it. The host decides, every peer plays the same song. Origin: that floor point; local -Z is the front.

const BODY: Vector3 = Vector3(0.62, 0.94, 0.32)   # width, height, depth (the collider and the art)

var songs: SongSet
var _dial: StandardMaterial3D
var _glow: OmniLight3D


func _ready() -> void:
	interact_size = Vector3(0.9, 1.1, 0.7)
	interact_offset = Vector3(0, 0.55, -0.3)
	super._ready()
	add_to_group(&"music_radios")
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "Body"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var bs: BoxShape3D = BoxShape3D.new()
	bs.size = BODY
	cs.shape = bs
	cs.position = Vector3(0, BODY.y * 0.5, -BODY.z * 0.5)
	body.add_child(cs)
	add_child(body)
	songs = SongSet.attach(self, Vector3(0, 0.45, -BODY.z))
	songs.changed.connect(_lit)
	_lit(false)


func build_greybox() -> void:
	InteractableArt.place(self, "console_radio", func(r: Node3D) -> void: InteractableArt.console_radio(r))
	_dial = greybox_mat(Color(1.0, 0.72, 0.36))
	_dial.emission_enabled = true
	_dial.emission = Color(1.0, 0.66, 0.3)
	var face: MeshInstance3D = add_box(self, Vector3(0.3, 0.1, 0.008), Vector3(0, 0.7, -BODY.z - 0.004), _dial)
	face.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_glow = OmniLight3D.new()
	_glow.light_color = Color(1.0, 0.7, 0.38)
	_glow.omni_range = 2.2
	_glow.shadow_enabled = false
	_glow.position = Vector3(0, 0.72, -BODY.z - 0.3)
	add_child(_glow)


func _lit(is_on: bool) -> void:
	_dial.emission_energy_multiplier = 2.4 if is_on else 0.25
	_dial.albedo_color = Color(1.0, 0.72, 0.36) * (1.0 if is_on else 0.35)
	_glow.light_energy = 0.7 if is_on else 0.0


func get_prompt(_player: Player) -> String:
	return songs.prompt()


func hold_time(_player: Player) -> float:
	return float(SongSet.cfg().get("hold_s", 0.3))


func interact(_player: Player) -> void:
	if Net.is_authority():
		songs.toggle()
