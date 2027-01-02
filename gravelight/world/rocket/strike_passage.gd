extends Interactable
## One mouth of a breached shortcut. Both ends share one salvage flag.
## The host validates the nearby rider and landing before committing the trip.
const SETTINGS := "res://data/gravelight/strike_passage.json"
const NEXT := &"strike_passage_next_tick"
static var _cfg: Dictionary = {}
static var _art: Array[Array] = []
var map: MapRoot
var site: String
var exit_name: String
var zone: StringName = &""   # zone at the opposite end
var destination := Vector3.INF


func _ready() -> void:
	if _cfg.is_empty():
		_cfg = GLData.load_json(SETTINGS)
	interact_size = Vector3(1.85, 1.28, 1.85)
	interact_offset = Vector3.UP * 0.64
	super._ready()
	add_to_group(&"strike_passages")


func salvage_flag() -> StringName:
	return StringName("strike_salvage_" + site.to_lower().replace(" ", "_"))


func hold_time(_player: Player) -> float:
	return float(_cfg.hold_s)


func get_prompt(p: Player) -> String:
	if not _eligible(p):
		return ""
	var route := exit_name if not exit_name.is_empty() else site
	if zone != &"" and not GameState.is_zone_open(zone):
		return "Passage sealed   •   Open %s first" % route
	if not landing(p).is_finite():
		return "Passage to %s   •   Exit blocked" % route
	var loot := "" if GameState.has_flag(salvage_flag()) else "   •   +%d Scrip" % int(_cfg.reward)
	return "Hold [%s]   Secret passage to %s%s" % [prompt_key(&"interact"), route, loot]


func _eligible(p: Player) -> bool:
	return is_instance_valid(p) and not p.downed and p.can_be_caught() and destination.is_finite() \
		and Engine.get_physics_frames() >= int(p.get_meta(NEXT, 0))


func can_interact(p: Player) -> bool:
	if not _eligible(p) or not is_instance_valid(map) or map.players.get(p.player_id) != p:
		return false
	if zone != &"" and not GameState.is_zone_open(zone):
		return false
	var off := p.global_position - global_position
	if absf(off.y) > 1.25 or off.length() > float(_cfg.reach_m):
		return false
	if Horse.riding_or_carried(p):
		return false
	var hub := JetHub.find(get_tree())
	if hub != null and hub.is_flying(p.player_id):
		return false
	var ray := PhysicsRayQueryParameters3D.create(p.global_position + Vector3.UP, global_position + Vector3.UP * 0.7, 1 | (1 << 8))
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


## The other hatch may be occupied since placement. Never move a player
## through a door to an alternate landing or spend the reward on a failed use.
func landing(p: Player) -> Vector3:
	if not destination.is_finite():
		return Vector3.INF
	var space := get_world_3d().direct_space_state
	var ray := PhysicsRayQueryParameters3D.create(destination + Vector3.UP * 0.32, destination + Vector3.DOWN * 0.45, 1)
	var floor_hit := space.intersect_ray(ray)
	if floor_hit.is_empty() or floor_hit.normal.y < 0.85:
		return Vector3.INF
	var feet: Vector3 = floor_hit.position + Vector3.UP * 0.04
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.36
	capsule.height = Player.STAND_HEIGHT
	var query := PhysicsShapeQueryParameters3D.new()
	query.shape = capsule
	query.transform.origin = feet + Vector3.UP * capsule.height * 0.5
	query.exclude = [p.get_rid()]
	query.collision_mask = Player.MASK_MOVE | Player.LAYER_PLAYER
	return feet if space.intersect_shape(query, 1).is_empty() else Vector3.INF


func interact(p: Player) -> void:
	if not Net.is_authority() or not can_interact(p):
		return
	var at := landing(p)
	if not at.is_finite():
		feedback_2d(p, "deny", -3.0)
		_blocked(p.player_id)
		Net.mirror(self, &"_blocked", [p.player_id])
		return
	var reward := 0
	var flag := salvage_flag()
	if not GameState.has_flag(flag):
		GameState.set_flag(flag)
		reward = Economy.grant(p.player_id, int(_cfg.reward))
	_net_trip(p.player_id, at, reward)
	Net.mirror(self, &"_net_trip", [p.player_id, at, reward])


func _blocked(pid: int) -> void:
	var p := (map.players.get(pid) if is_instance_valid(map.players.get(pid)) else null) as Player
	if is_instance_valid(p) and p.is_local:
		map.hud.show_banner("Passage exit blocked", 1.65)


func _net_trip(pid: int, at: Vector3, reward: int) -> void:
	var p := (map.players.get(pid) if is_instance_valid(map.players.get(pid)) else null) as Player
	if not is_instance_valid(p):
		return
	p.set_meta(NEXT, Engine.get_physics_frames() + ceili(float(_cfg.reuse_s) * Engine.physics_ticks_per_second))
	if not (p.is_local or (p.is_bot and Net.is_authority())) or p.downed or not p.is_alive() or p.carry != null:
		return
	p.begin_carry(self)
	p.global_position = at
	p.end_carry(self)
	p.reset_physics_interpolation()
	if not p.is_local:
		return
	AudioDirector.play_2d("cart_bell", -10.0)
	var found := "   •   Salvage +%d Scrip" % reward if reward > 0 else ""
	map.hud.show_banner("SECRET PASSAGE   /   %s%s" % [exit_name if not exit_name.is_empty() else site, found], 2.3)
	var veil := CanvasLayer.new()
	veil.layer = 6
	add_child(veil)
	var shade := ColorRect.new()
	shade.color = Color("181512")
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.add_child(shade)
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var tween := veil.create_tween()
	tween.tween_property(shade, "modulate:a", 0.0, 0.24)
	tween.tween_callback(veil.queue_free)


## Keep the surface walkable for the rest of the squad. The stepped
## surround and bent cover sit above the scorched decal, just off the path.
func build_greybox() -> void:
	var frame := Props.group(self, "Breach", Vector3.ZERO)
	if _art.is_empty():
		_build_hatch(frame)
		Props.bake(frame)
		for child in frame.get_children():
			if child is MeshInstance3D:
				_art.append([child.mesh, child.material_override])
	else:
		for row in _art:
			var part := MeshInstance3D.new()
			part.mesh = row[0]
			part.material_override = row[1]
			frame.add_child(part)
	for part in frame.get_children():
		if part is MeshInstance3D:
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.visibility_range_end = float(_cfg.label_m) * 1.4
	var bulb := OmniLight3D.new()
	bulb.name = "Signal"
	bulb.position = Vector3(0.58, 0.65, 0.38)
	bulb.light_color = Color("ffb95e")
	bulb.light_energy = 2.3
	bulb.omni_range = float(_cfg.light_m)
	bulb.distance_fade_enabled = true
	bulb.distance_fade_begin = 19.0
	bulb.distance_fade_length = 9.0
	add_child(bulb)
	var cue := add_label(self, "SECRET PASSAGE", Vector3.UP * 1.95, 46, Color("ffdf85"), SurfaceText.FLOAT)
	cue.name = "PassageSign"
	cue.billboard = BaseMaterial3D.BILLBOARD_ENABLED
	cue.outline_size = 9
	cue.visibility_range_end = float(_cfg.label_m)
	cue.visibility_range_end_margin = 4.0


static func _build_hatch(g: Node3D) -> void:
	var dark := greybox_mat(Color("090706"))
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	add_box(g, Vector3(1.2, 0.075, 1.22), Vector3(0, 0.066, 0), dark)
	for side: float in [-1.0, 1.0]:
		Props.obox(g, Vector3(0.642 * side, 0.077, 0), Vector3(0.16, 0.205, 1.46), "rust")
		Props.obox(g, Vector3(0, 0.077, 0.646 * side), Vector3(1.13, 0.205, 0.16), "iron")
		Props.obox(g, Vector3(0.57 * side, 0.184, 0), Vector3(0.026, 0.018, 1.12), "yellow_paint")
		for z: float in [-0.57, 0.0, 0.57]:
			Props.cyl(g, Vector3(0.676 * side, 0.183, z), 0.03, 0.03, "iron")
		Props.cyl(g, Vector3(side * 0.36, 0.222, -0.55), 0.046, 0.23, "iron", Vector3(0,0,90))
		# Top rung of the service ladder recessed into the near edge.
		Props.cyl(g, Vector3(side * 0.24, 0.155, 0.49), 0.023, 0.10, "yellow_paint")
	Props.cyl(g, Vector3(0, 0.185, 0.49), 0.023, 0.48, "yellow_paint", Vector3(0,0,90))
	var cover := Props.group(g, "TornPlate", Vector3(0, 0.21, -0.55), 3.0)
	cover.rotation_degrees.x = -23.0
	Props.obox(cover, Vector3(0, 0.31, 0), Vector3(1.08, 0.62, 0.074), "machine_grey")
	for x: float in [-0.43, 0.0, 0.43]:
		Props.obox(cover, Vector3(x, 0.31, 0.055), Vector3(0.055, 0.58, 0.055), "iron")
	for y: float in [0.12, 0.52]:
		Props.obox(cover, Vector3(0, y, 0.09), Vector3(1.09, 0.054, 0.026), "yellow_paint")
	Props.obox(g, Vector3(-0.84, 0.08, 0.1), Vector3(0.14, 0.11, 0.94), "char", Vector3(7, -12, 4))
	Props.obox(g, Vector3(-0.46, 0.105, 0.82), Vector3(0.7, 0.09, 0.12), "char", Vector3(-3, 8, -12))
	for i in 8:
		var angle := i * 2.1
		Props.obox(g, Vector3(0.89 * cos(angle), 0.07, 0.89 * sin(angle)), Vector3(0.14 + (i % 3) * 0.08, 0.15, 0.18), "rock_dark", Vector3(i * 17, i * 43, 15))
	for y: float in [0.21, 0.49]:
		Props.cyl(g, Vector3(0.65, y, 0.57), 0.112, 0.065, "iron")
	Props.cyl(g, Vector3(0.65, 0.35, 0.57), 0.078, 0.235, "sodium")
	for i in 4:
		var offset := Vector3(0.097, 0, 0).rotated(Vector3.UP, i * PI * 0.5)
		Props.cyl(g, Vector3(0.65, 0.35, 0.57) + offset, 0.009, 0.27, "iron")
