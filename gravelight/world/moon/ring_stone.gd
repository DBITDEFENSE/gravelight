class_name RingStone
extends Interactable
## T-626: one face of the Ring of Nine: a medallion let into the inner side of a stone, with a face of the Moon on it. A
## hand on it is an input of the quest's sequence (MoonRing.touch, host). Local -Z faces the basin.

@export var index: int = 0
var ring: MoonRing
var lit: bool = false
var gold: bool = false
var _mat: StandardMaterial3D
var _lamp: OmniLight3D
var _flare: float = 0.0
var _flare_c: Color = Color.WHITE
var _e: float = -1.0


func _ready() -> void:
	interact_size = Vector3(1.5, 1.9, 0.7)
	interact_offset = Vector3(0, -0.35, -0.15)
	super._ready()


func build_greybox() -> void:
	var g: Node3D = Props.group(self, "Visual", Vector3.ZERO)
	MoonKit.cyl(g, Vector3(0, 0, 0.02), 0.62, 0.2, "ring_slab", Vector3(90, 0, 0))
	MoonKit.cyl(g, Vector3(0, 0, -0.03), 0.55, 0.16, "ring_slab_dark", Vector3(90, 0, 0))
	Props.bake(g)
	_mat = MoonRing.glow_paint(MoonRing.VIOLET, 0.22)
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = "Face"
	mi.mesh = MoonRing.face_mesh(index, 0.4 if index != 8 else 0.33)
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.position.z = -0.118
	add_child(mi)
	_lamp = MoonKit.lamp(self, "Lamp", Vector3(0, 0, -0.7), MoonRing.VIOLET, 0.0, 7.5, &"C_YARD", 70.0)
	_lamp.set_meta("no_dim", true)


func awake() -> bool:
	return QuestManager.is_active(MoonRing.QUEST, &"s3_ring")


func get_prompt(_player: Player) -> String:
	if not awake() or lit:
		return ""
	return "Hold [%s] to lay a hand on the stone: %s" % [prompt_key(&"interact"), MoonRing.FACES[index]]


func can_interact(player: Player) -> bool:
	return awake() and not lit and player != null and player.is_alive()


func hold_time(_player: Player) -> float:
	return 0.35


func interact(_player: Player) -> void:
	if Net.is_authority() and awake() and not lit:
		ring.touch(index)


func flare(c: Color) -> void:
	_flare = 1.0
	_flare_c = c


func _process(delta: float) -> void:
	var to: float = 3.6 if lit else (0.55 if awake() else 0.2)
	if _flare <= 0.0 and absf(_e - to) < 0.004:
		return
	_flare = maxf(0.0, _flare - delta * 0.9)
	_e = lerpf(maxf(_e, 0.0), to, 1.0 - exp(-delta * 4.0))
	var c: Color = MoonRing.GOLD if gold else MoonRing.VIOLET
	_mat.emission = c.lerp(_flare_c, _flare)
	_mat.emission_energy_multiplier = _e + _flare * 5.0
	_lamp.light_color = _mat.emission
	_lamp.light_energy = (3.2 if lit else 0.0) * clampf(_e / 3.6, 0.0, 1.0) + _flare * 4.0
