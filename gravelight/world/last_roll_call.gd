extends Node
## The Last Roll Call. Existing district quests own their own steps. This
## observer reads them without writing to any of their flags or inventories.
const Routes := preload("res://gravelight/world/rocket/strike_routes.gd")
const KEY := &"roll_call_step"
const PARTS := &"ashlight_parts"
const BUILT := &"ashlight_built"
const COUNT := &"roll_call_count"
const FILE := "res://data/gravelight/last_roll_call.json"
var cfg: Dictionary
var map: MapRoot
var _display := -1
var _repeat := 0.0
var _elapsed := 0.0
var _both := 0.0
var _armed := false
var _pending := false
var _boss: Zombie
var _stations: Array[Interactable] = []
var _marker := -1

static func vec(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])


class Receiver extends Interactable:
	var relay: Node
	var label: String
	var part := -1
	var step_id := ""
	var prize := ""

	func build_greybox() -> void:
		var wood := greybox_mat(Color("543625"))
		var brass := greybox_mat(Color("e8a856"), 1.0)
		add_box(self, Vector3(0.12,0.8,0.12), Vector3.UP * 0.4, wood)
		add_box(self, Vector3(0.54,0.32,0.31), interact_offset, wood)
		for i in [-1,0,1]:
			add_box(self, Vector3(0.07,0.09,0.33), interact_offset + Vector3.RIGHT*i*0.13, brass)
		add_label(self, label, Vector3.UP * 1.35)

	func available() -> bool:
		if prize != "":
			return relay.index() == relay.cfg.steps.size()
		if part >= 0:
			return not (int(GameState.flags.get(PARTS, 0)) & (1 << part))
		if step_id == "":
			return GameState.has_flag(BUILT) or int(GameState.flags.get(PARTS, 0)) == (1 << relay.cfg.parts.size()) - 1
		return relay.current().get("id", "") == step_id

	func can_interact(p: Player) -> bool:
		return is_instance_valid(p) and p.is_alive() and not p.downed and available() and (
			part >= 0 or step_id != "" or p.weapons.find_weapon_base(&"ashlight") == null)

	func get_prompt(_p: Player) -> String:
		return "Hold [%s]   %s" % [prompt_key(&"interact"), label]

	func hold_time(_p: Player) -> float:
		return float(relay.cfg.hold_s)

	func interact(p: Player) -> void:
		if not Net.is_authority() or not can_interact(p) or p.global_position.distance_to(global_position) > float(relay.cfg.reach_m):
			return
		if prize != "":
			var id := StringName(relay.cfg.weapons[prize].up)
			if p.weapons.find_weapon(id) == null:
				p.weapons.give_weapon(id)
				if p.weapons.find_weapon(id) != null:
					GLBus.weapon_acquired.emit(p.player_id, id, &"roll_call")
		elif part >= 0:
			GameState.set_flag(PARTS, int(GameState.flags.get(PARTS, 0)) | (1 << part))
		elif step_id == "":
			p.weapons.give_weapon(&"ashlight")
			GameState.set_flag(BUILT)
			GLBus.weapon_acquired.emit(p.player_id, &"ashlight", &"hearth")
		else:
			relay.advance(step_id)


func _station(at: Array, label: String, part := -1, step_id := "") -> void:
	var node := Receiver.new()
	node.relay = self
	node.label = label
	node.part = part
	node.step_id = step_id
	node.name = "Receiver%d" % _stations.size()
	node.interact_offset = Vector3.UP * 0.88
	node.interact_size = Vector3(0.66,0.65,0.45)
	node.position = vec(at)
	add_child(node)
	_stations.append(node)
	node.visible = node.available()
	node.area.collision_layer = Interactable.LAYER_INTERACTABLE if node.visible else 0


func _ready() -> void:
	map = get_parent() as MapRoot
	cfg = GLData.load_json(FILE)
	if Net.is_authority() and bool(ProfileSave.profile.get("egg_rewards", {}).get("watch_lamp", false)):
		GameState.set_flag(PARTS, (1 << cfg.parts.size()) - 1)
	for i in cfg.parts.size():
		_station(cfg.parts[i].point, cfg.parts[i].name, i)
	_station(cfg.bench, "Build Ashlight")
	if not map.one_front:
		return
	for row: Dictionary in cfg.steps:
		if row.has("station"):
			_station(row.station, row.text, -1, row.id)
	for key: String in cfg.weapons:
		_station(cfg.weapons[key].rack, cfg.weapons[key].name, -1, "reward")
		_stations.back().prize = key
	if Net.is_authority():
		GLBus.enemy_killed.connect(_kill)


func index() -> int:
	return int(GameState.flags.get(KEY, 0))


func current() -> Dictionary:
	var i := index()
	return cfg.steps[i] if map.one_front and i >= 0 and i < cfg.steps.size() else {}


func advance(id: String) -> void:
	if not Net.is_authority() or current().get("id", "") != id:
		return
	_both = 0.0
	_armed = false
	GameState.set_flag(COUNT, 0)
	GameState.set_flag(KEY, index() + 1)


func arrived(service: StringName, station: int) -> void:
	var row := current()
	if row.get("service", "") == String(service) and int(row.stop) == station:
		advance(row.id)


func launched() -> void:
	_armed = Net.is_authority() and current().has("target")


func landed(hit: Vector3, automatic: bool) -> void:
	if automatic or not _armed:
		return
	_armed = false
	var row := current()
	if row.has("target") and Vector2(hit.x,hit.z).distance_to(Vector2(row.target[0],row.target[1])) <= float(row.radius):
		advance(row.id)


func _kill(_enemy: StringName, _limb: StringName, weapon: StringName, pid: int) -> void:
	var row := current()
	var p := JetHub.player_by_id(get_tree(), pid)
	if not is_instance_valid(p):
		return
	if index() == cfg.steps.size():
		_resonance(p, weapon)
		return
	if not row.has("weapon"):
		return
	if String(weapon) not in [row.weapon, cfg.weapons[row.weapon].up] or String(Routes.place(map,p.global_position).id) != row.place:
		return
	var count := int(GameState.flags.get(COUNT, 0)) + 1
	if count >= int(row.count):
		advance(row.id)
	else:
		GameState.set_flag(COUNT, count)


func _physics_process(delta: float) -> void:
	_elapsed += delta
	if _elapsed < float(cfg.tick_s):
		return
	var dt := _elapsed
	_elapsed = 0.0
	for node: Receiver in _stations:
		var active := node.available()
		if node.visible != active:
			node.visible = active
			node.area.collision_layer = Interactable.LAYER_INTERACTABLE if active else 0
	if not map.one_front or GameState.phase != GameState.Phase.PLAYING:
		return
	var row := current()
	if _display != index():
		_display = index()
		_repeat = 0.0
		if _marker >= 0 and MapState.current() != null:
			MapState.current().remove_marker(_marker)
			_marker = -1
		if _display == cfg.steps.size():
			_finish()
		elif row.has("station") or row.has("near"):
			var point := vec(row.get("station", row.get("near", [])))
			_marker = Minimap.add_marker({"pos":point,"kind":"note","label":cfg.name,"color":Color("ffd678"),"owner":0,"target":"any"})
	if row.is_empty():
		return
	_repeat -= dt
	if _repeat <= 0 and index() > 0 and map.hud != null:
		map.hud.show_banner(str(cfg.name) + "  /  " + str(row.text), float(cfg.marker_s))
		_repeat = float(cfg.repeat_s)
	if Net.is_authority():
		_tick(row, dt)


func _tick(row: Dictionary, dt: float) -> void:
	if row.has("quest"):
		var quest := StringName(row.quest)
		var done := QuestManager.is_step_done(quest, StringName(row.step)) if row.has("step") else QuestManager.is_complete(quest)
		if done:
			advance(row.id)
	elif row.has("built") and GameState.has_flag(BUILT):
		advance(row.id)
	elif row.has("places") or row.has("near"):
		var occupied := {}
		for p: Player in get_tree().get_nodes_in_group(&"players"):
			if not is_instance_valid(p) or not p.is_alive() or p.downed or p.spectating:
				continue
			# A reserve body is parked while its new owner loads. Count it
			# only once the guest has a world and can control the survivor.
			if Net.replicating() and Net.peer_of(p.player_id) > 1 and not Net.session._loaded.has(p.player_id):
				continue
			if row.has("near") and p.global_position.distance_to(vec(row.near)) <= float(row.radius):
				advance(row.id)
				return
			occupied[String(Routes.place(map,p.global_position).id)] = true
		if row.has("places"):
			_both = _both + dt if occupied.has_all(row.places) else 0.0
			if _both >= float(row.seconds):
				advance(row.id)
	elif row.has("boss"):
		if is_instance_valid(_boss) and _boss.state == Zombie.State.DEAD:
			advance(row.id)
		elif not _pending and (not is_instance_valid(_boss) or not _boss.is_active()):
			_pending = true
			map.director.summon_mobile(StringName(row.boss), self, _spawned, vec(cfg.steps[index()-1].station))


func _spawned(actor: Node3D) -> void:
	_pending = false
	_boss = actor as Zombie
	if _boss:
		_boss.max_hp *= float(current().health_mult)
		_boss.hp = _boss.max_hp


func _finish() -> void:
	QuestManager.run_client_actions({"profile_list":["calling_cards","CARD_LAST_ROLL_CALL"], "egg_reward":"watch_lamp"})
	Citations.award("last_roll_call")
	if DisplayServer.get_name() == "headless":
		return
	var film := _insert()
	for shot: Dictionary in cfg.ending:
		film.get_node("Subtitle").text = shot.line
		AudioDirector.play_2d("totenglocke_toll", float(cfg.pulse_db))
		await get_tree().create_timer(float(shot.seconds)).timeout
	film.queue_free()
	map.hud.show_banner("Watch lamp unlocked. Collect three resonant weapons in the Inn yard.", float(cfg.marker_s))


## The original weapon IDs, kills and challenges stay intact. A returned
## crew can collect the three taught variants from the receiving station.
func _resonance(p: Player, weapon: StringName) -> void:
	for key: String in cfg.weapons:
		var spec: Dictionary = cfg.weapons[key]
		if String(weapon) != spec.up:
			continue
		var at := p.global_position
		for z: Zombie in map.director.active_zombies():
			if z.hp <= 0 or z.global_position.distance_to(at) > float(cfg.pulse_m):
				continue
			match spec.effect:
				"fire": z.set_lit(true, float(cfg.slow), float(cfg.exposure), float(cfg.pulse_s))
				"echo": z.stun(float(cfg.pulse_s))
				"tide": z.apply_frost(float(cfg.slow), float(cfg.pulse_s))
		_pulse(at, key)
		Net.mirror(self, &"_pulse", [at, key])


func _pulse(at: Vector3, key: String) -> void:
	var spec: Dictionary = cfg.weapons[key]
	AudioDirector.play_3d(spec.sound, at, float(cfg.pulse_db))
	if DisplayServer.get_name() == "headless":
		return
	var ring := MeshInstance3D.new()
	var torus := TorusMesh.new()
	torus.inner_radius = 0.94
	torus.outer_radius = 1.0
	ring.mesh = torus
	ring.material_override = Interactable.greybox_mat(Color(spec.color), 1.0)
	ring.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(ring)
	ring.global_position = at + Vector3.UP * 0.25
	var tween := ring.create_tween()
	tween.tween_property(ring, "scale", Vector3.ONE * float(cfg.pulse_m), float(cfg.pulse_s))
	tween.tween_callback(ring.queue_free)


## An insert in a separate world leaves every survivor's camera and input
## alone. The empty launch crosses the harbour as the three beacons answer.
func _insert() -> CanvasLayer:
	var overlay := CanvasLayer.new()
	overlay.layer = 30
	add_child(overlay)
	var frame := SubViewportContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	frame.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame.stretch = true
	overlay.add_child(frame)
	var world := SubViewport.new()
	world.own_world_3d = true
	world.transparent_bg = false
	frame.add_child(world)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(0, 2, 6)
	camera.environment = Environment.new()
	camera.environment.background_mode = Environment.BG_COLOR
	camera.environment.background_color = Color("121d2c")
	camera.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	camera.environment.ambient_light_color = Color("687e97")
	var moon := DirectionalLight3D.new()
	world.add_child(moon)
	moon.rotation_degrees = Vector3(-22,-38,0)
	var scene := Node3D.new()
	world.add_child(scene)
	Props.block(scene, Vector3(-70,-1,-70), Vector3(70,0,12), "rock_dark")
	var launch := Node3D.new()
	scene.add_child(launch)
	Props.obox(launch, Vector3.ZERO, Vector3(4,0.55,1.3), "char")
	for side in [-1,1]:
		Props.obox(launch, Vector3(2.3*side,0.1,0), Vector3(0.85,0.5,1.15), "beam", Vector3(0,0,side*16))
	Props.obox(launch, Vector3(0,0.62,0), Vector3(1.4,0.86,1.15), "beam")
	launch.position = Vector3(-4,0.2,-2)
	var duration := 0.0
	for shot: Dictionary in cfg.ending:
		duration += float(shot.seconds)
	launch.create_tween().tween_property(launch, "position", Vector3(6,0.2,-9), duration)
	camera.create_tween().tween_property(camera, "position", Vector3(2,1,3), duration)
	var delay := 0.0
	for i in cfg.ending.size():
		var x := float(i-1)*7
		Props.strut(scene, Vector3(x,0,-18), Vector3(x,4,-18), 0.35, "char")
		var light := Interactable.add_box(scene, Vector3.ONE*0.7, Vector3(x,4,-18), Interactable.greybox_mat(Color("ffd582"), 3.0))
		light.hide()
		light.create_tween().tween_callback(light.show).set_delay(delay)
		delay += float(cfg.ending[i].seconds)
	var subtitle := Label.new()
	subtitle.name = "Subtitle"
	overlay.add_child(subtitle)
	subtitle.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	subtitle.offset_top = -120
	subtitle.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	subtitle.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	subtitle.add_theme_font_size_override("font_size", 24)
	subtitle.add_theme_constant_override("outline_size", 6)
	return overlay
