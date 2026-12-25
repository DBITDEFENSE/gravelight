extends Node
## Use the three actual benches. Only the dump event that drops the shard
## is staged here. Letzte Fahrt covers the disposal route separately.
const Roll := preload("res://gravelight/world/last_roll_call.gd")
var failed := false


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_signatures.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_front_signatures.cfg"
	GameState.bot_count = 0
	Campaign.reset()
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		print("[signatures] FAIL ", label)
		failed = true


func _run() -> void:
	var map := (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	map.get_node("Gameplay/InnOpening").cancel()
	GameState.god_mode = true
	for i in 30:
		await get_tree().physics_frame
	var p := map.player
	p.process_mode = Node.PROCESS_MODE_DISABLED
	var relay := map.get_node("RollCall") as Roll
	for i in 4:
		var site := relay._stations[i]
		p.global_position = site.global_position
		_check(site.can_interact(p), str(site.name))
		site.interact(p)
	_check(p.weapons.find_weapon_base(&"ashlight") != null, "hearth")
	UndertowParts.spawn_shard(Totenhafen.of(get_tree()))
	await get_tree().physics_frame
	for path in ["Kaltenbrunn/Gameplay/Workbench", "Totenhafen/Gameplay/Workbench_Undertow"]:
		var bench := map.get_node(path) as Workbench
		for part: BuildablePart in get_tree().get_nodes_in_group(&"buildable_parts"):
			if part.buildable_id == bench.buildable_id and part.is_live():
				p.global_position = part.global_position
				part.interact(p)
		p.global_position = bench.global_position
		_check(bench.can_interact(p), path)
		bench.interact(p)
		bench.interact(p)
		_check(bench.built and p.weapons.find_weapon_base(bench.buildable_id) != null, path)
		p.global_position = Vector3(12,0,8)
		await get_tree().physics_frame
		_check(p.weapons.find_weapon_base(bench.buildable_id) != null, "carry " + path)
	print("[signatures] RESULT: ", "FAIL" if failed else "PASS")
	get_tree().quit(1 if failed else 0)
