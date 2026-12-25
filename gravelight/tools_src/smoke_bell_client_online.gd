extends "res://gravelight/tools_src/smoke_evac_online.gd"
## Loopback, the joined One Front map: the CLIENT rings the Chapel bell (the egg's first step), not the host.
## The owner (2026-12-19): "the game freezes when they try to ring the bell for the first step of the Easter egg or any
## steps of the Easter egg, at least in an online match". Both peers must keep ticking through the toll, the guardian's
## arrival and the fight (the longest gap between two frames is logged and capped), the client must end with ONE
## presence on the guardian's puppet (not one per frame), and the step must clear on both.

const Guardian := preload("res://gravelight/world/bell_guardian.gd")
const FRONT: String = "res://gravelight/maps/front_inn.tscn"
const STALL_MS: int = 1500
const GAP_NOTE_MS: int = 120

var station: Node
var seen_warning := false
var seen_fight := false
var _last_ms := -1
var _gaps: PackedStringArray = []
var _draws := 0
var _surfaces := 0
var _gap_ms := 0
var _watch := false
var _live := OS.get_environment("BELL_LIVE") != ""
var _presence_ids := {}
var _puppet_ids := {}
var _last_prompt := ""
var _presences_max := 0
var _echoes_max := 0


## QA: BELL_RENDER=client starts the client with a window (under xvfb: software rendering), to catch a stall that only
## a drawn frame has; the default is the headless client every online smoke uses.
func _start_host() -> void:
	if not OS.get_environment("BELL_RENDER").contains("client"):
		super._start_host()
		return
	GameState.character_id = &"dutch"
	if Net.host_game(_port, "127.0.0.1") != OK:
		_fail("couldn't host on 127.0.0.1:%d (%s)" % [_port, Net.last_error])
		_finish()
		return
	var args: PackedStringArray = ["--audio-driver", "Dummy", "--rendering-driver", "opengl3", "--resolution", "480x270", "--path",
		ProjectSettings.globalize_path("res://"), (get_script() as Script).resource_path.get_basename() + ".tscn", "--", "--role=client", "--port=%d" % _port]
	_child_pid = OS.create_process(OS.get_executable_path(), args)
	_log("hosting on 127.0.0.1:%d, rendered client process %d" % [_port, _child_pid])


func _process(_delta: float) -> void:
	var now := Time.get_ticks_msec()
	if _watch and _last_ms >= 0:
		var gap := now - _last_ms
		_gap_ms = maxi(_gap_ms, gap)
		var draws := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
		var surfaces := int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE))
		if gap >= GAP_NOTE_MS and _gaps.size() < 24:
			var duel: Dictionary = GameState.flags.get(Guardian.DUEL, {})
			var note := "%d ms in %s/%s at %.1f s, new draw/surface pipelines %d/%d" % [
				gap, _step, duel.get("state", "waiting"), _step_t, draws - _draws, surfaces - _surfaces]
			_gaps.append(note)
			if gap > STALL_MS:
				_log(note)
		_draws = draws
		_surfaces = surfaces
	elif not _watch:
		_draws = int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_DRAW))
		_surfaces = int(Performance.get_monitor(Performance.PIPELINE_COMPILATIONS_SURFACE))
	_last_ms = now


## The long frames of this peer, for the log (a drawn run on a real GPU is where a stall would show).
func _gap_report() -> String:
	return "none over %d ms" % GAP_NOTE_MS if _gaps.is_empty() else "; ".join(_gaps)


func _host_tick(dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	match _step:
		"lobby":
			if Net.roster.size() >= 2 and Net.all_ready():
				Net.fill_bots = _live   # BELL_LIVE=1: the squad's bots too, and the rounds keep running
				Net.start_match(MAP if OS.get_environment("BELL_MAP") == "map00" else FRONT)
				_goto("loading")
			elif _step_t > 60.0:
				_fail("the client never joined (roster %d)" % Net.roster.size())
				_finish()
		"loading":
			if map != null and map.session != null and map.session.begun:
				GameState.god_mode = true
				if not _live:
					RoundManager.stop()
				GameState.open_zone(&"GALLERIES")
				station = map.get_node("TheDeep").bells[0]
				_check_crates(map)
				_watch = true
				_goto("wait_ring")
		"wait_ring":
			if is_instance_valid(station.encounter):
				_log("the client's ring started the duel on the host (ringer %s)" % str(station.encounter.actor.forced_target))
				_goto("fight")
			elif _step_t > 60.0:
				_fail("the client's ring never reached the host")
				_finish()
		"fight":
			if _step_t > 12.0:
				if is_instance_valid(station.encounter):
					var z: Zombie = station.encounter.actor
					z.take_damage(z.max_hp * 10.0, &"torso", &"thompson", 2)
				_goto("confirm")
		"confirm":
			if not _client_result.is_empty():
				_watch = false
				_log("host longest frame gap %d ms (%s)" % [_gap_ms, _gap_report()])
				if _gap_ms > STALL_MS:
					_fail("the host stalled %d ms" % _gap_ms)
				if not GameState.has_flag(Guardian.CLEARED[0]):
					_fail("the step did not clear on the host")
				_host_report()
			elif _step_t > 30.0:
				_fail("duel replication timeout")
				_finish()
		_:
			super._host_tick(dt)


## The owner (2026-12-19): the second district's crate hands out Crucible guns; the Inn's are as they were.
func _check_crates(map: MapRoot) -> void:
	if not map.one_front:
		return
	var valley: Node = map.get_node_or_null("Kaltenbrunn")
	var harbour: Node = map.get_node_or_null("Totenhafen")   # T-565: the third district's spots stay ordinary
	var there := 0
	var here := 0
	var quay := 0
	for n: Node in get_tree().get_nodes_in_group(&"crate_spots"):
		var crate := n as MysteryCrate
		var under: bool = valley != null and valley.is_ancestor_of(crate)
		var at_sea: bool = harbour != null and harbour.is_ancestor_of(crate)
		there += int(under)
		quay += int(at_sea)
		here += int(not under and not at_sea)
		if crate.gives_upgraded() != under:
			_fail("crate %s: gives_upgraded %s, in the valley %s" % [str(map.get_path_to(crate)), str(crate.gives_upgraded()), str(under)])
		elif under and crate.granted_id(&"mp40") != &"mp40_up":
			_fail("a valley crate does not hand out the Crucible row")
	if there == 0 or here == 0 or quay == 0:
		_fail("expected crate spots in all three districts (valley %d, Inn %d, harbour %d)" % [there, here, quay])
	else:
		_log("crates: %d in the valley hand out Crucible guns, %d at the Inn and %d at the harbour do not" % [there, here, quay])


func _client_tick(_dt: float) -> void:
	var map := get_tree().current_scene as MapRoot
	if map == null or map.session == null or not map.session.begun or map.player == null:
		return
	if _step == "lobby":
		_goto("walk")
	var bell: Node = map.get_node("TheDeep").bells[0]
	match _step:
		"walk":
			if not GameState.is_zone_open(&"GALLERIES"):
				_step_t = 0.0
				return
			map.player.global_position = bell.global_position + bell.global_basis.z * 1.15
			map.player.velocity = Vector3.ZERO
			if _step_t > 1.5:
				_watch = true
				if not bell.can_interact(map.player):
					_fail("the bell refuses the client: %s" % bell.get_prompt(map.player))
					_client_finish()
					return
				if OS.get_environment("BELL_HOLD") == "":
					map.player.use_interactable(bell)   # what the finished hold does on a client
					_log("client rang the Chapel bell")
					_goto("duel")
				else:
					_goto("hold")   # BELL_HOLD=1: the real key, held on the bell through the player's own use code
		"hold":
			var me: Player = map.player
			me.global_position = bell.global_position + bell.global_basis.z * 1.15
			me.velocity = Vector3.ZERO
			var aim: Vector3 = bell.global_transform * bell.interact_offset
			var to: Vector3 = aim - me.camera.global_position
			me.rotation.y = atan2(-to.x, -to.z)
			me.set_look_pitch(atan2(to.y, Vector2(to.x, to.z).length()))
			Input.action_press(&"interact")
			if is_instance_valid(bell.get("_remote_fx")) or not (GameState.flags.get(Guardian.DUEL, {}) as Dictionary).is_empty():
				Input.action_release(&"interact")
				_log("client held Use on the bell: prompt was '%s'" % _last_prompt)
				_goto("duel")
			elif _step_t > 20.0:
				Input.action_release(&"interact")
				_fail("holding Use on the bell did nothing (target %s, prompt '%s', progress %.2f)" % [str(me.interact_target), me.prompt_text, me.interact_progress])
				_client_finish()
			elif me.prompt_text != "":
				_last_prompt = me.prompt_text
		"duel":
			var info: Dictionary = GameState.flags.get(Guardian.DUEL, {})
			var presences := 0
			if not info.is_empty():
				var puppet: Zombie = map.session.zombie_by_net_id(int(info.actor))
				if is_instance_valid(puppet):
					for c: Node in puppet.get_children():
						if String(c.name).contains("BellPresence"):
							presences += 1
							_presence_ids[c.get_instance_id()] = true
					_puppet_ids[puppet.get_instance_id()] = true
					_presences_max = maxi(_presences_max, presences)
					var echoes := 0
					for c2: Node in puppet.get_parent().get_children():
						if String(c2.name).contains("BellEcho"):
							echoes += 1
					_echoes_max = maxi(_echoes_max, echoes)
					if presences > 0 and info.state == &"arriving" and not puppet.visible:
						seen_warning = true
					if presences > 0 and info.state == &"tell" and puppet.visible:
						seen_fight = true
			elif GameState.has_flag(Guardian.CLEARED[0]):
				_watch = false
				_log("client longest frame gap %d ms, presences %d, echoes %d, presences built %d, puppets %d (%s)" % [_gap_ms, _presences_max, _echoes_max, _presence_ids.size(), _puppet_ids.size(), _gap_report()])
				if _presence_ids.size() > 1:
					_fail("the client rebuilt the guardian's presence %d times in one fight" % _presence_ids.size())
				if not seen_warning:
					_fail("missing first warning")
				if not seen_fight:
					_fail("missing actor or attack tell")
				if _presences_max > 1 or _echoes_max > 2:
					_fail("the client built the guardian's presence more than once (%d presences, %d echoes)" % [_presences_max, _echoes_max])
				if _gap_ms > STALL_MS:
					_fail("the client stalled %d ms" % _gap_ms)
				_client_finish()
			elif _step_t > 45.0:
				_fail("the client never saw the duel (flags %s)" % str(GameState.flags.keys()))
				_client_finish()
