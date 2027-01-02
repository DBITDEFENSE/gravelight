class_name TheaterDevice
extends Interactable
## What the hands do in the Hollow Theater (T-641): the house board's breaker, the three cans of film, the projector, the
## four fly lines and the winter king's chair. Together they are the theatre's own story, "The Winter King"
## (data/gravelight/quests/map00_theater.json): light the house, find the reels, run them, hang the star in the order
## the film shows, sit through the third act.

const KINDS: PackedStringArray = ["breaker", "reel", "projector", "line", "throne"]
const QUEST := &"map00_theater"

@export var kind: String = "breaker"
@export var key: String = ""        # a reel's or a line's own number

var house: HollowTheater
var done: bool = false
var _arm: Node3D
var _line: Node3D
var _beam: SpotLight3D
var _glint: OmniLight3D
var _home: Transform3D


## The story's next step in a few words.
static func task() -> String:
	if not QuestManager.has_quest(QUEST):
		return ""
	if QuestManager.is_active(QUEST, &"s1_house"):
		return "Light the house from the power room" if GameState.power_on else "The power has to be on before the house will light"
	if QuestManager.is_active(QUEST, &"s2_reels"):
		var got: Variant = QuestManager.progress(QUEST, &"s2_reels")
		return "Find the reels of film  %d / 3" % ((got as Array).size() if got is Array else 0)
	if QuestManager.is_active(QUEST, &"s3_film"):
		return "Run the film in the projection booth"
	if QuestManager.is_active(QUEST, &"s4_lines"):
		return "Hang the star: haul the fly lines as the film shows"
	if QuestManager.is_active(QUEST, &"s5_act"):
		return "Hold the stage" if not QuestManager.holdout_state(QUEST, &"s5_act").is_empty() else "Sit in the king's chair"
	return ""


static func install(h: HollowTheater) -> void:
	var q: Dictionary = h.cfg["quest"]
	_add(h, "breaker", "", h.cfg["power"]["lever"], "HouseBreaker", Vector3(1.1, 1.9, 0.8), Vector3(0, 1.0, -0.2))
	for r: Dictionary in q["reels"]:
		_add(h, "reel", str(r["id"]), r, "Reel_" + str(r["id"]), Vector3(0.7, 0.5, 0.7), Vector3(0, 0.1, 0))
	_add(h, "projector", "", q["projector"], "Projector", Vector3(1.0, 1.7, 1.5), Vector3(0, 1.0, 0))
	for l: Dictionary in q["lines"]:
		_add(h, "line", str(l["id"]), l, "Line_" + str(l["id"]), Vector3(0.62, 1.6, 0.7), Vector3(0, 0.95, -0.15))
	_add(h, "throne", "", q["throne"], "Throne", Vector3(1.3, 1.6, 1.3), Vector3(0, 0.9, 0))
	var play: Node3D = (load("res://gravelight/world/theater/theater_play.gd") as GDScript).new()
	play.name = "Play"
	h.add_child(play)
	play.call(&"setup", h)


static func _add(h: HollowTheater, k: String, id: String, row: Dictionary, nm: String, size: Vector3, off: Vector3) -> TheaterDevice:
	var d: TheaterDevice = TheaterDevice.new()
	d.kind = k
	d.key = id
	d.house = h
	d.interact_size = size
	d.interact_offset = off
	d.name = nm
	d.position = h.v3(row["pos"])
	d.rotation.y = deg_to_rad(float(row.get("yaw", 0.0)))
	h.add_child(d)
	return d


func _ready() -> void:
	super._ready()
	add_to_group(&"theater_devices")
	GLBus.flag_changed.connect(func(_f: StringName, _v: Variant) -> void: refresh())
	GLBus.quest_step_completed.connect(func(_q: StringName, _s: StringName) -> void: refresh())
	GLBus.power_activated.connect(refresh)
	refresh.call_deferred()


func _bit(part: String) -> MeshInstance3D:
	var m: Mesh = WorldArt.part_mesh(HollowTheater.BITS, part)
	if m == null:
		return null
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.name = part
	mi.mesh = m
	for s: int in m.get_surface_count():
		var cur: Material = m.surface_get_material(s)
		if cur != null and cur.resource_name.begins_with("th_"):
			mi.set_surface_override_material(s, HollowTheater.material(cur.resource_name, 0.0))
	return mi


func build_greybox() -> void:
	match kind:
		"breaker":
			var stand: MeshInstance3D = _bit("LeverStand")
			_arm = _bit("LeverArm")
			if stand != null and _arm != null:
				add_child(stand)
				add_child(_arm)
				_arm.position = Vector3(0, 0.95, -0.05)
				_arm.rotation.x = deg_to_rad(-62.0)
			var plate: Label3D = add_label(self, "HOUSE LIGHTS", Vector3(0, 1.59, 0.012), 15, Color(0.16, 0.1, 0.05), SurfaceText.PRINT)
			plate.rotation.y = PI
			_solid(Vector3(0.9, 1.75, 0.34), Vector3(0, 0.87, 0.14))
		"reel":
			var can: MeshInstance3D = _bit("Reel")
			if can != null:
				add_child(can)
				can.rotation.y = float(hash(key) % 628) * 0.01
			var n: Label3D = add_label(self, key, Vector3(0, 0.076, 0), 20, Color(0.15, 0.1, 0.05), SurfaceText.PRINT)
			n.rotation = Vector3(-PI * 0.5, PI, 0)
			_glint = OmniLight3D.new()
			_glint.light_color = Color(0.85, 0.9, 1.0)
			_glint.light_energy = 0.35
			_glint.omni_range = 1.5
			_glint.position = Vector3(0, 0.35, 0)
			add_child(_glint)
		"projector":
			_beam = SpotLight3D.new()
			_beam.light_color = Color(1.0, 0.95, 0.84)
			_beam.light_energy = 0.0
			_beam.visible = false
			_beam.spot_range = 62.0
			_beam.spot_angle = 9.0
			_beam.light_volumetric_fog_energy = 3.0
			_beam.position = Vector3(0, 1.35, 1.6)
			_beam.rotation = Vector3(deg_to_rad(-3.2), PI, 0)
			add_child(_beam)
		"line":
			var rail: MeshInstance3D = _bit("RopeSet")
			_line = _bit("RopeLine")
			if rail != null and _line != null:
				add_child(rail)
				add_child(_line)
				_line.position = Vector3(0, 1.1, -0.1)
				_home = _line.transform
			var tag: Label3D = add_label(self, key, Vector3(0, 0.89, -0.056), 34, Color(0.93, 0.78, 0.42), SurfaceText.PRINT)
			tag.rotation.y = PI
			_solid(Vector3(0.6, 0.96, 0.12), Vector3(0, 0.48, 0))


func _solid(size: Vector3, at: Vector3) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var b: BoxShape3D = BoxShape3D.new()
	b.size = size
	cs.shape = b
	cs.position = at
	body.add_child(cs)
	add_child(body)


## Where the thing stands in the story (every peer, from the flags and the quest it is sent).
func refresh() -> void:
	match kind:
		"breaker":
			var on: bool = GameState.has_flag(StringName(str(house.cfg["power"]["flag"])))
			if on and not done:
				done = true
				if _arm != null:
					create_tween().tween_property(_arm, "rotation:x", 0.0, 0.34).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_IN)
				AudioDirector.play_3d("power_on", global_position + Vector3.UP, 0.0)
		"reel":
			visible = not done and QuestManager.has_quest(QUEST) and not QuestManager.is_step_done(QUEST, &"s2_reels")
			area.collision_layer = LAYER_INTERACTABLE if visible else 0
			if _glint != null:
				_glint.visible = visible
		"projector":
			var run: bool = QuestManager.is_step_done(QUEST, &"s3_film") and not QuestManager.is_step_done(QUEST, &"s5_act")
			_beam.visible = run
			_beam.light_energy = 9.0 if run else 0.0


func get_prompt(_player: Player) -> String:
	var k: String = prompt_key(&"interact")
	match kind:
		"breaker":
			if done:
				return ""
			return "Hold [%s] to light the house" % k if GameState.power_on else "The line is dead. The power has to be on first"
		"reel":
			return "Hold [%s] to take reel %s" % [k, key] if visible else ""
		"projector":
			if QuestManager.is_active(QUEST, &"s3_film"):
				return "Hold [%s] to run the three reels" % k
			if QuestManager.is_active(QUEST, &"s2_reels"):
				var got: Variant = QuestManager.progress(QUEST, &"s2_reels")
				return "No film in the gate. Reels found: %d of 3" % ((got as Array).size() if got is Array else 0)
			return "No light in the lamp house" if not house.lights.lit else ""
		"line":
			return "Hold [%s] to haul line %s" % [k, key] if QuestManager.is_active(QUEST, &"s4_lines") else ""
		"throne":
			return "Hold [%s] to begin the third act" % k if QuestManager.interact_ready(&"theater_throne") else ""
	return ""


func can_interact(_player: Player) -> bool:
	match kind:
		"breaker": return not done and GameState.power_on
		"reel": return visible and not done
		"projector": return QuestManager.interact_ready(&"theater_projector")
		"line": return QuestManager.is_active(QUEST, &"s4_lines")
		"throne": return QuestManager.interact_ready(&"theater_throne")
	return false


func hold_time(_player: Player) -> float:
	return 0.9 if kind in ["breaker", "projector", "throne"] else 0.35


func interact(player: Player) -> void:
	if not can_interact(player) or not Net.is_authority():
		return
	match kind:
		"breaker":
			GameState.set_flag(StringName(str(house.cfg["power"]["flag"])))
		"reel":
			_net_taken()
			Net.mirror(self, &"_net_taken")
			feedback_2d(player, "item_pickup")
			QuestManager.collect(&"theater_reel", StringName("reel_" + key), player.player_id)
		"projector":
			QuestManager.interact(&"theater_projector", player.player_id)
		"line":
			var out: Dictionary = QuestManager.submit(&"theater_lines", key)
			_net_haul(str(out.get("result", "")) != "wrong")
			Net.mirror(self, &"_net_haul", [str(out.get("result", "")) != "wrong"])
		"throne":
			QuestManager.interact(&"theater_throne", player.player_id)


func _net_taken() -> void:
	done = true
	refresh()


func _net_haul(ok: bool) -> void:
	AudioDirector.play_3d("lift_winch" if ok else "amb_m1_chain_clank", global_position + Vector3(0, 1.4, 0), -4.0)
	if _line == null:
		return
	var tw: Tween = create_tween()
	tw.tween_property(_line, "position:y", _home.origin.y - 0.5, 0.25).set_trans(Tween.TRANS_QUAD)
	tw.tween_property(_line, "position:y", _home.origin.y + (0.35 if ok else 0.0), 0.5).set_trans(Tween.TRANS_BOUNCE if not ok else Tween.TRANS_QUAD)
	if ok:
		tw.tween_property(_line, "position:y", _home.origin.y, 4.0)
