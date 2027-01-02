extends Node3D
## What the stage shows of "The Winter King" (T-641): the film on the painted sky (the four lines' order, one numeral
## after the other), the star in the flies that comes down a quarter with each line hauled, and the snow and light of the
## third act. It reads the quest and never changes it; every peer draws its own.

const QUEST := &"map00_theater"
const Device := preload("res://gravelight/world/theater/theater_device.gd")

var house: HollowTheater
var star: MeshInstance3D
var glow: OmniLight3D
var screen: Label3D
var card: Label3D
var _y: float = 0.0
var _t: float = 0.0
var _act: float = 0.0
var _tick: float = 0.0
var _high: float = 0.0
var _low: float = 0.0


func setup(h: HollowTheater) -> void:
	house = h
	var q: Dictionary = h.cfg["quest"]["star"]
	_high = float(q["high_y"])
	_low = float(q["low_y"])
	star = MeshInstance3D.new()
	star.name = "Star"
	star.mesh = WorldArt.part_mesh(HollowTheater.BITS, "Star")
	if star.mesh != null:
		for s: int in star.mesh.get_surface_count():
			var cur: Material = star.mesh.surface_get_material(s)
			if cur != null and cur.resource_name == "th_star":
				star.set_surface_override_material(s, HollowTheater.material("th_star", 0.0))
	(h.rooms["Stage"] as Node3D).add_child(star)
	star.position = Vector3(float(q["at"][0]), _high, float(q["at"][1]))
	glow = OmniLight3D.new()
	glow.light_color = Color(1.0, 0.88, 0.62)
	glow.omni_range = 15.0
	glow.light_energy = 0.0
	glow.visible = false
	star.add_child(glow)
	_y = _high
	var f: Dictionary = h.cfg["quest"]["screen"]
	screen = _words(f, 3.4, load("res://assets/third_party/google_fonts/old-standard-tt/OldStandard-Bold.ttf") as Font)
	card = _words(f, 0.5, load("res://assets/third_party/google_fonts/old-standard-tt/OldStandard-Regular.ttf") as Font)
	card.position += Vector3(0, -2.35, 0)
	GLBus.quest_step_completed.connect(func(_q: StringName, _s: StringName) -> void: _act = 0.0)


func _words(f: Dictionary, h: float, font: Font) -> Label3D:
	var l: Label3D = Label3D.new()
	l.font = font
	l.font_size = 160
	l.pixel_size = h / 115.0
	l.outline_size = 0
	l.modulate = Color(1.0, 0.95, 0.82, 0.0)
	l.shaded = false
	l.double_sided = false
	l.rotation.y = PI
	l.position = HollowTheater.v3(f["at"])
	l.visible = false
	(house.rooms["Stage"] as Node3D).add_child(l)
	return l


## The film: a title, then the numerals in their order, then dark; over and over while the lines are still to be hauled.
func _film() -> void:
	var run: bool = QuestManager.is_active(QUEST, &"s4_lines")
	screen.visible = run
	card.visible = run
	if not run:
		return
	var order: Array = QuestManager.sequence_inputs(QUEST, &"s4_lines")
	var n: int = order.size()
	var loop: float = fmod(_t, 4.0 + 2.0 * n + 2.5)
	var flick: float = 0.72 + 0.2 * sin(_t * 61.0) * sin(_t * 17.0)
	var a: float = 0.0
	if loop < 4.0:
		card.text = "ACT THREE\nthe star is hung"
		screen.text = ""
		a = clampf(minf(loop, 4.0 - loop) * 2.5, 0.0, 1.0)
	elif loop < 4.0 + 2.0 * n:
		var i: int = int((loop - 4.0) / 2.0)
		var k: float = fmod(loop - 4.0, 2.0)
		screen.text = str(order[i])
		card.text = ["first", "then", "then", "and last"][mini(i, 3)]
		a = clampf(minf(k, 2.0 - k) * 4.0, 0.0, 1.0)
	else:
		screen.text = ""
		card.text = ""
	screen.modulate.a = a * flick
	card.modulate.a = a * flick * 0.9


func _process(delta: float) -> void:
	if house == null or not house.near:
		return
	_t += delta
	var hauled: float = 0.0
	if QuestManager.is_step_done(QUEST, &"s4_lines"):
		hauled = 1.0
	elif QuestManager.is_active(QUEST, &"s4_lines"):
		var p: Variant = QuestManager.progress(QUEST, &"s4_lines")
		hauled = float(p if p != null else 0) / float(maxi(1, QuestManager.sequence_inputs(QUEST, &"s4_lines").size()))
	var want: float = lerpf(_high, _low, hauled)
	_y = move_toward(_y, want, delta * 1.1)
	star.position.y = _y
	star.rotation = Vector3(0.0, sin(_t * 0.31) * 0.35, sin(_t * 0.7) * 0.03)
	var acting: bool = not QuestManager.holdout_state(QUEST, &"s5_act").is_empty()
	_act = move_toward(_act, 1.0 if acting or QuestManager.is_step_done(QUEST, &"s5_act") else 0.0, delta * 0.5)
	var k: float = clampf(hauled * 0.35 + _act * 0.65, 0.0, 1.0)
	glow.visible = k > 0.01
	glow.light_energy = 6.5 * k * (1.0 + 0.1 * sin(_t * 3.1))
	(HollowTheater._own("th_star") as StandardMaterial3D).emission_energy_multiplier = 4.0 * k
	_film()
