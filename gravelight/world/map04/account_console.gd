class_name AccountConsole
extends Interactable
## The command set at Funkstelle 7. Starting a transmission calls the shared
## holdout system, so abandonment, waves, retries and co-op use the same rules
## as other defences. Keep the old node, quest and step IDs for saved runs.

const QUEST := &"map04_kuendigung"
const DEFENCE := &"s17_manager"
const RADIO := &"command_radio"
enum C { DARK, READY, TUNING, VOTE, DONE }

var state: C = C.DARK
var _lamp: OmniLight3D
var _dial: MeshInstance3D
var _key: MeshInstance3D


static func state_for(open: bool, tuning: bool, tuned: bool, finished: bool) -> C:
	if finished:
		return C.DONE
	if not open:
		return C.DARK
	if tuned:
		return C.VOTE
	return C.TUNING if tuning else C.READY


static func vote_complete(voted: Array, humans: Array) -> bool:
	if humans.is_empty():
		return false
	for pid: int in humans:
		if not voted.has(pid):
			return false
	return true


func _ready() -> void:
	interact_size = Vector3(2.2, 1.8, 1.6)
	interact_offset = Vector3(0, 0.9, 0.4)
	super._ready()
	add_to_group(&"account_console")
	GLBus.flag_changed.connect(func(_f: StringName, _v: Variant) -> void: _refresh())
	GLBus.zone_opened.connect(func(_z: StringName) -> void: _refresh())
	_refresh()


func build_greybox() -> void:
	# Steel desk, field radio with dial scale, twin meters, tuning knobs and a brass Morse key.
	Props.block(self, Vector3(-0.9, 0, -0.5), Vector3(0.9, 1.05, 0.5), "machine_grey")
	Props.block(self, Vector3(-0.94, 1.05, -0.54), Vector3(0.94, 1.12, 0.54), "steel")
	Props.obox(self, Vector3(0, 1.47, -0.15), Vector3(1.52, 0.7, 0.68), "machine_grey")
	Props.obox(self, Vector3(0, 1.47, 0.204), Vector3(1.43, 0.62, 0.032), "steel")
	_dial = add_box(self, Vector3(0.64, 0.14, 0.03), Vector3(0, 1.61, 0.22), greybox_mat(Color(0.91, 0.73, 0.4), 0.8))
	for i in range(-8, 9):
		Props.obox(self, Vector3(i * 0.035, 1.63, 0.239), Vector3(0.006, 0.07 if i % 4 == 0 else 0.035, 0.006), "steel")
	for side: float in [-1.0, 1.0]:
		Props.cyl(self, Vector3(side * 0.52, 1.6, 0.23), 0.108, 0.03, "brass", Vector3(90, 0, 0))
		Props.cyl(self, Vector3(side * 0.52, 1.6, 0.25), 0.087, 0.025, "machine_grey", Vector3(90, 0, 0))
		Props.obox(self, Vector3(side * 0.52, 1.6, 0.27), Vector3(0.012, 0.13, 0.01), "brass", Vector3(0, 0, side * 26))
		for i in 3:
			Props.cyl(self, Vector3(side * (0.14 + i * 0.2), 1.32, 0.26), 0.067, 0.1, "brass" if i == 2 else "machine_grey", Vector3(90, 0, 0))
	var plate := add_label(self, "FUNKSTELLE  7    •    BEFEHLSSTAND", Vector3(0, 0.88, 0.506), 39, Color(0.94, 0.84, 0.62))
	plate.rotation.y = 0.0
	plate.pixel_size = 0.0019
	Props.obox(self, Vector3(0.3, 1.15, 0.37), Vector3(0.34, 0.06, 0.21), "machine_grey")
	_key = Props.obox(self, Vector3(0.3, 1.21, 0.37), Vector3(0.27, 0.04, 0.05), "brass")
	Props.cyl(self, Vector3(0.4, 1.25, 0.37), 0.045, 0.05, "steel")
	_lamp = OmniLight3D.new()
	_lamp.position = Vector3(0, 1.88, 0.64)
	_lamp.light_color = Color(1.0, 0.72, 0.32)
	_lamp.light_energy = 0.3
	_lamp.omni_range = 4.0
	add_child(_lamp)


func _refresh() -> void:
	state = state_for(GameState.is_zone_open(&"F_CORE") and GameState.has_flag(&"account_open"),
		GameState.has_flag(&"holdout"), GameState.has_flag(&"radio_tuned"),
		GameState.has_flag(&"cancelled") or GameState.has_flag(&"renewed"))
	if _lamp != null:
		_lamp.light_energy = 0.2 if state in [C.DARK, C.DONE] else 1.4
		_lamp.light_color = Color(0.48, 1, 0.55) if state == C.VOTE else Color(1, 0.72, 0.32)
		_dial.visible = state != C.DARK and state != C.DONE
		_key.rotation.z = -0.12 if state == C.DONE else 0.12


func _humans() -> Array[int]:
	var out: Array[int] = []
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		var p := n as Player
		if p != null and not p.is_bot and not p.is_companion and p.is_alive():
			out.append(p.player_id)
	return out


func _votes(humans: Array[int]) -> Array[int]:
	var out: Array[int] = []
	for pid: int in humans:
		if GameState.has_flag(StringName("radio_key_%d" % pid)):
			out.append(pid)
	return out


func get_prompt(player: Player) -> String:
	if player == null or player.is_bot:
		return ""
	match state:
		C.DARK:
			return "Disable all three transmitters"
		C.READY:
			return "Hold [%s] to tune the command radio" % prompt_key(&"interact")
		C.TUNING:
			var params: Dictionary = QuestManager.step_def(QUEST, DEFENCE).get("params", {})
			var elapsed := float(QuestManager.holdout_state(QUEST, DEFENCE).get("t", 0))
			return "Defend the radio   •   %d s" % ceili(maxf(0, float(params.get("duration", 0)) - elapsed))
		C.VOTE:
			var humans := _humans()
			var votes := _votes(humans)
			if votes.has(player.player_id):
				return "Waiting for the squad   •   %d/%d" % [votes.size(), humans.size()]
			return "Hold [%s] to transmit the stand-down order" % prompt_key(&"interact")
	return ""


func can_interact(player: Player) -> bool:
	if player == null or player.is_bot or player.is_companion or not player.is_alive():
		return false
	if state == C.READY:
		return QuestManager.interact_ready(RADIO)
	return state == C.VOTE and not GameState.has_flag(StringName("radio_key_%d" % player.player_id))


func hold_time(_player: Player) -> float:
	return 2.0 if state == C.READY else 1.5


func interact(player: Player) -> void:
	if not Net.is_authority() or not can_interact(player):
		return
	if state == C.READY:
		if QuestManager.interact(RADIO, player.player_id):
			AudioDirector.play_3d("radio_tune", global_position + Vector3.UP, -4.0)
	else:
		GameState.set_flag(StringName("radio_key_%d" % player.player_id))
		AudioDirector.play_3d("radio_static", global_position, -9.0)
		_check_votes(player.player_id)


# A disconnect or a down can remove the last outstanding vote.
func _process(_delta: float) -> void:
	if state == C.VOTE and Net.is_authority():
		_check_votes()


func _check_votes(pid: int = 0) -> void:
	var humans := _humans()
	var votes := _votes(humans)
	if vote_complete(votes, humans):
		turn_key(pid if votes.has(pid) else votes.back())


func turn_key(pid: int) -> void:
	if state == C.DONE or not Net.is_authority():
		return
	AudioDirector.play_3d("radio_tune", global_position + Vector3.UP, -2.0, 0.0)
	var ctl := get_tree().get_first_node_in_group(&"mondlicht_controller")
	if ctl != null:
		ctl.call("start_cancel", pid)
