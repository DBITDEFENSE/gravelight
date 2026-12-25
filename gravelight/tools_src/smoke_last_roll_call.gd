extends Node
## Integration smoke. Move a real crew between stops and stage the legacy
## quest checkpoints. Their full routes have their own independent smokes.
const Roll := preload("res://gravelight/world/last_roll_call.gd")
const FRONT := "res://gravelight/maps/front_inn.tscn"
var failed := false

func _ready() -> void:
	ProfileSave.path = "user://_qa_roll_call.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_roll_call.cfg"
	GLSettings.values["bot_local_ai"] = false
	Campaign.reset()
	GameState.bot_count = 1
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	if not ok:
		print("[roll_call] FAIL ", label)
		failed = true


func _run() -> void:
	var map := (load(FRONT) as PackedScene).instantiate() as MapRoot
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	map.get_node("Gameplay/InnOpening").cancel()
	GameState.god_mode = true
	for i in 30:
		await map.get_tree().physics_frame
	var p := map.player
	var bot: Player = map.squad.brains[0].player
	map.squad.process_mode = Node.PROCESS_MODE_DISABLED
	p.process_mode = Node.PROCESS_MODE_DISABLED
	bot.process_mode = Node.PROCESS_MODE_DISABLED
	var relay := map.get_node("RollCall") as Roll
	relay.set_physics_process(false)
	await stage(map, bot, 0, relay.cfg.steps.size())
	_check(relay.index() == relay.cfg.steps.size(), "completed")
	relay._physics_process(1.0)
	_check(Citations.earned("last_roll_call"), "citation")
	_check("CARD_LAST_ROLL_CALL" in ProfileSave.profile.get("calling_cards", []), "card")
	_check(ProfileSave.profile.get("egg_rewards", {}).get("watch_lamp", false), "permanent lamp")
	print("[roll_call] RESULT: ", "FAIL" if failed else "PASS")
	get_tree().quit(1 if failed else 0)


func stage(map: MapRoot, bot: Player, first: int, last: int) -> void:
	var p := map.player
	var relay := map.get_node("RollCall") as Roll
	for i in range(first, last):
		var row: Dictionary = relay.cfg.steps[i]
		if relay.index() != i:
			_check(false, "stuck at " + str(relay.current()))
			break
		if row.has("quest"):
			var q := StringName(row.quest)
			if row.has("step"):
				_check(QuestManager.debug_complete(q, StringName(row.step)), row.id)
			else:
				for note in ["NoteA","NoteB","NoteC"]:
					map.get_node("Gameplay/" + note).interact(p)
				var radio := map.get_node("Gameplay/FieldRadio") as FieldRadio
				for freq in ["3.120", "5.785", "7.440"]:
					radio.lock_frequency(freq)
			relay._tick(row, 1.0)
		elif row.has("built"):
			for part in 4:
				var node := relay._stations[part]
				p.global_position = node.global_position
				node.interact(p)
			_check(p.weapons.find_weapon_base(&"ashlight") != null, "hearth build")
			relay._tick(row, 1.0)
		elif row.has("station"):
			for node: Roll.Receiver in relay._stations:
				if node.step_id == row.id:
					p.global_position = node.global_position
					node.interact(p)
		elif row.has("near"):
			p.global_position = Roll.vec(row.near)
			relay._tick(row, 1.0)
		elif row.has("places"):
			bot.global_position = p.global_position
			relay._tick(row, float(row.seconds))
			_check(relay.index() == i, "one district does not count")
			p.global_position = Vector3(10,0,8)
			relay._tick(row, float(row.seconds))
		elif row.has("service"):
			relay.arrived(row.service, int(row.stop))
		elif row.has("weapon"):
			p.global_position = {"fire":Vector3(10,0,8), "toll":Vector3(210,0,158), "wake":Vector3(48,0,-230)}[row.id]
			for n in int(row.count):
				GLBus.enemy_killed.emit(&"ganger", &"torso", StringName(row.weapon), p.player_id)
		elif row.has("target"):
			relay.launched()
			relay.landed(Vector3(row.target[0],0,row.target[1]), false)
		elif row.has("boss"):
			# The real trip opens these gates before the party reaches the yard.
			GameState.open_zone(&"YARD")
			GameState.open_zone(&"GROUNDS")
			for frame in 5:
				await map.get_tree().physics_frame
			relay._tick(row, 1.0)
			for frame in 300:
				if is_instance_valid(relay._boss):
					break
				await map.get_tree().physics_frame
			_check(is_instance_valid(relay._boss), "Signal Keeper spawned on open ground")
			if is_instance_valid(relay._boss):
				relay._boss.take_damage(relay._boss.max_hp * 10, &"torso", &"thompson", p.player_id)
				relay._tick(row, 1.0)
		_check(relay.index() == i+1, row.id)
