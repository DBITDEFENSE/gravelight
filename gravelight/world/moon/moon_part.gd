class_name MoonPart
extends Interactable
## T-626: one of the three things the Suncatcher is made of: the MIRROR (out of a telescope that was to come), the LENS
## (ground from the Moon's own ice) and the CELL (what fed the lander). Found in one of two places each
## (MoonRing.PLACES, dealt by the match seed); taken for the whole squad.

const NAMES: Dictionary = {"mirror": "a mirror without a scratch on it", "lens": "a lens ground out of ice", "cell": "a cell that is still warm"}

@export var part_id: StringName = &"mirror"
var taken: bool = false: set = _set_taken
var _turn: Node3D


func _ready() -> void:
	interact_size = Vector3(1.0, 1.1, 1.0)
	interact_offset = Vector3(0, 0.5, 0)
	super._ready()


func _set_taken(v: bool) -> void:
	taken = v
	visible = not v


func build_greybox() -> void:
	_turn = Node3D.new()
	_turn.name = "Visual"
	_turn.position.y = 0.55
	add_child(_turn)
	art(_turn, String(part_id))
	var l: OmniLight3D = MoonKit.lamp(self, "Glint", Vector3(0, 0.9, 0), {"mirror": Color(1.0, 0.9, 0.65), "lens": Color(0.5, 0.85, 1.0), "cell": Color(1.0, 0.55, 0.2)}[String(part_id)], 1.3, 3.2, &"C_YARD", 50.0)
	l.set_meta("no_dim", true)


## The part itself, about half a metre across, round `on`'s middle.
static func art(on: Node3D, id: String) -> void:
	var g: Node3D = Props.group(on, "Part", Vector3.ZERO)
	match id:
		"mirror":
			MoonKit.cyl(g, Vector3.ZERO, 0.27, 0.05, "gold", Vector3(78, 0, 0))
			MoonKit.cyl(g, Vector3(0, 0.005, -0.028), 0.235, 0.02, "chrome", Vector3(78, 0, 0))
			for i: int in 6:
				var a: float = TAU * i / 6.0
				MoonKit.obox(g, Vector3(cos(a) * 0.27, sin(a) * 0.265, sin(a) * 0.056), Vector3(0.07, 0.07, 0.09), "dark", Vector3(-12, 0, rad_to_deg(a)))
			MoonKit.strut(g, Vector3(0, -0.25, 0.05), Vector3(0, -0.5, 0.14), 0.045, "steel")
		"lens":
			MoonKit.cyl(g, Vector3.ZERO, 0.21, 0.07, "copper", Vector3(80, 0, 0))
			MoonKit.ball(g, Vector3.ZERO, Vector3(0.38, 0.38, 0.16), "ice_clear")
			MoonKit.ball(g, Vector3.ZERO, Vector3(0.2, 0.2, 0.1), "glow_ice")
			for s: float in [-1.0, 1.0]:
				MoonKit.strut(g, Vector3(s * 0.2, 0, 0), Vector3(s * 0.24, -0.42, 0.06), 0.03, "copper")
		_:
			MoonKit.cyl(g, Vector3.ZERO, 0.13, 0.42, "dark")
			for y: float in [-0.21, 0.0, 0.21]:
				MoonKit.cyl(g, Vector3(0, y, 0), 0.155, 0.05, "gold")
			for i: int in 4:
				var a: float = TAU * i / 4.0
				for y: float in [-0.1, 0.1]:
					MoonKit.obox(g, Vector3(cos(a) * 0.128, y, sin(a) * 0.128), Vector3(0.02, 0.12, 0.1), "glow_orange", Vector3(0, -rad_to_deg(a), 0))
			MoonKit.cyl(g, Vector3(0, 0.29, 0), 0.05, 0.12, "copper")
	Props.bake(g)


func get_prompt(_player: Player) -> String:
	return "" if taken else "Hold [%s] to take %s" % [prompt_key(&"interact"), NAMES[String(part_id)]]


func can_interact(player: Player) -> bool:
	return not taken and player != null and player.is_alive()


func hold_time(_player: Player) -> float:
	return 0.3


func interact(player: Player) -> void:
	if taken or not Net.is_authority():
		return
	if QuestManager.collect(&"suncatcher", part_id, player.player_id):
		taken = true
		feedback_2d(player, "buy", -4.0)


func _process(delta: float) -> void:
	if visible and _turn != null:
		_turn.rotate_y(delta * 0.6)
