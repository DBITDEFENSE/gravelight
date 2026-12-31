class_name WorldMemory
extends RefCounted
## T-622 (the owner, 30 December: "Create a tele-porter between one front and the moon"): what One Front and the Moon
## were like when the squad left them, so that coming back finds the doors open that were paid for, the power on, the
## parts found, the buildings fallen. It is what a player who joins late is told about a match (NetMatch: flags, zones,
## open doors, the quests' steps), kept in the campaign's payload (Campaign.snapshot "worlds") and put back when the
## same squad arrives there again. Everyone has the payload, so every peer puts it back for itself.
##
## What goes on while the squad is there is not kept: the dead, a boss, a train under way, a rocket in the air.

## Flags about something under way, or counted for one ballot.
const PASSING: PackedStringArray = ["boss_fight", "holdout", "cutscene", "meteor_shower", "overwatch", "lights_out", "sailing", "manager_present",
	"manager_escalated", "manager_field_down", "tunnel_running", "rivet_line_running", "v2_strike", "v2_strike_on", "clearance", "deaths_door",
	"moon_count", "evac_count", "gate_count", "moon_gate_rest", "a1_raid_running", "a1_raid_warning", "deep_bell_guardian", "deep_bell_guardian_hp", "bell_duel",
	"solar_flare"]

static var worlds: Dictionary = {}
## True while a world is being put back: nobody announces a zone that was opened an hour ago.
static var restoring: bool = false
static var came_back: bool = false
static var _act_done: int = -1


## Worlds with a way back to them: the joined map and the Moon.
static func two_way(map: MapRoot) -> bool:
	return map.one_front or map.map_id == &"map04d_mondlicht"


static func has(map_id: StringName) -> bool:
	return worlds.has(String(map_id))


## Every kept world, this one as it is now (Campaign.snapshot).
static func pack(map: MapRoot) -> Dictionary:
	if two_way(map):
		worlds[String(map.map_id)] = keep(map)
	return worlds.duplicate(true)


## The flags worth keeping of `flags` (pure): plain values, nothing under way.
static func lasting(flags: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	for f: Variant in flags.keys():
		if PASSING.has(String(f)) or not typeof(flags[f]) in [TYPE_BOOL, TYPE_INT, TYPE_FLOAT, TYPE_STRING, TYPE_STRING_NAME, TYPE_ARRAY]:
			continue
		out[String(f)] = flags[f]
	return out


static func keep(map: MapRoot) -> Dictionary:
	var tree: SceneTree = map.get_tree()
	var d: Dictionary = {"scene": map.scene_file_path, "seed": QuestManager.match_seed, "round": RoundManager.current_round,
		"power": GameState.power_on, "flags": lasting(GameState.flags), "zones": [], "doors": [], "taken": [],
		"quests": QuestManager.carry_snapshot(map.map_id, true), "crate": CrateManager.location_index}
	for z: Variant in GameState.open_zones.keys():
		(d["zones"] as Array).append(String(z))
	for n: Node in tree.get_nodes_in_group(&"doors"):
		if bool(n.get("is_open")) and n.has_method("_net_open") and map.is_ancestor_of(n):
			(d["doors"] as Array).append(String(map.get_path_to(n)))
	for n: Node in tree.get_nodes_in_group(&"interactables"):
		if n is QuestNote and bool(n.get("_taken")) and map.is_ancestor_of(n):
			(d["taken"] as Array).append(String(map.get_path_to(n)))
	if RoundManager.has_act():
		d["act_done"] = maxi(0, RoundManager.act_round() - (0 if RoundManager.state == RoundManager.State.BREAK else 1))
	for c: Node in tree.get_nodes_in_group(&"mondlicht_controller"):
		var mc: MondlichtController = c as MondlichtController
		# Keep the exact time remaining. The replicated HUD flag is rounded up.
		if map.is_ancestor_of(mc) and mc.renewal_left >= 0.0:
			d["flags"]["signal_seconds"] = mc.renewal_left
	var desk: Node = map.get_node_or_null("LaunchDesk")
	if desk != null:
		d["impacts"] = desk.get("history")
	var house: DogHouse = _dog_house(map)
	if house != null and house.dog != null:
		d["dog"] = [house.dog.level, house.dog.owner_pid]
	return d


static func _dog_house(map: MapRoot) -> DogHouse:
	for n: Node in map.get_tree().get_nodes_in_group(&"interactables"):
		if n is DogHouse and map.is_ancestor_of(n):
			return n as DogHouse
	return null


# ---------------------------------------------------------------- putting it back

## MapRoot, before the match's systems read the flags (Campaign.restore_flags): the kept flags are there, silently.
static func restore_early(map: MapRoot) -> void:
	came_back = false
	_act_done = -1
	var pay: Dictionary = Campaign.arrival_payload(map.map_id)
	worlds = (pay.get("worlds", {}) as Dictionary).duplicate(true)
	var d: Dictionary = worlds.get(String(map.map_id), {})
	if d.is_empty():
		return
	came_back = true
	_act_done = int(d.get("act_done", -1))
	for f: Variant in (d["flags"] as Dictionary).keys():
		GameState.flags[StringName(str(f))] = d["flags"][f]
	GameState.power_on = bool(d["power"])


## MapRoot, after its quests loaded: the steps done here. A quest that runs on over several maps is the payload's.
static func restore_quests(map: MapRoot) -> void:
	var d: Dictionary = worlds.get(String(map.map_id), {}) if came_back else {}
	if d.is_empty():
		return
	var mine: Dictionary = (d["quests"] as Dictionary).duplicate(true)
	for q: Variant in (Campaign.arrival_payload(map.map_id).get("quests", {}) as Dictionary).keys():
		mine.erase(q)
	QuestManager.apply_carry(mine)


## MapRoot, when everything stands and before the first round: doors, zones, power, what the flags change.
static func restore(map: MapRoot) -> void:
	if not came_back:
		return
	var d: Dictionary = worlds.get(String(map.map_id), {})
	var tree: SceneTree = map.get_tree()
	restoring = true
	# Restore before opening the bunker. The fallback round can also start the
	# countdown while the bunker is still closed.
	var remaining := float((d["flags"] as Dictionary).get("signal_seconds", -1.0))
	if remaining >= 0.0 and Net.is_authority():
		for c: Node in tree.get_nodes_in_group(&"mondlicht_controller"):
			if map.is_ancestor_of(c):
				(c as MondlichtController).begin_renewal_clock(remaining)
	for z: Variant in d["zones"]:
		GameState.open_zone(StringName(str(z)))
	for p: Variant in d["doors"]:
		var door: Node = map.get_node_or_null(NodePath(str(p)))
		if door != null and door.has_method("_net_open"):
			door.call("_net_open")
	for p: Variant in d["taken"]:
		var note: Node = map.get_node_or_null(NodePath(str(p)))
		if note != null and note.has_method("_net_taken"):
			note.call("_net_taken")
	if bool(d["power"]):
		GameState.power_on = true
		GLBus.power_activated.emit()
	for f: Variant in (d["flags"] as Dictionary).keys():
		GLBus.flag_changed.emit(StringName(str(f)), d["flags"][f])
	var spots: Array = tree.get_nodes_in_group(&"crate_spots")
	if Net.is_authority() and int(d["crate"]) >= 0 and int(d["crate"]) < spots.size():
		CrateManager.location_index = int(d["crate"])
		for s: Node in spots:
			s.call("refresh")
	var desk: Node = map.get_node_or_null("LaunchDesk")
	if desk != null and d.has("impacts") and not (d["impacts"] as PackedVector3Array).is_empty():
		desk.call_deferred("_restore_impacts", d["impacts"], Vector3.ZERO, 0.0)
	var house: DogHouse = _dog_house(map)
	if house != null and house.dog != null and d.has("dog"):
		house.dog.apply_state(int(d["dog"][0]), int(d["dog"][1]))
	restoring = false
	print("[memory] %s as it was in round %d: %d doors, %d zones, %d flags, power %s" % [map.map_id, int(d["round"]), (d["doors"] as Array).size(),
		(d["zones"] as Array).size(), (d["flags"] as Dictionary).size(), str(d["power"])])


## Host, once the rounds go on: an act map's own count goes on too, instead of beginning again.
static func after_rounds() -> void:
	if came_back and _act_done >= 0 and RoundManager.has_act():
		RoundManager.act_start = RoundManager.current_round + 1 - _act_done
