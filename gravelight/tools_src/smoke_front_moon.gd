extends Node
## Headless smoke for the Moon line (DECISIONS T-585): a solo run with 2 bots on the joined map, begun in the
## valley so the squad and the Express are at Kaltenbrunn.
##   1. the lever stands on Kaltenbrunn's platform, shut: its prompt says until when, the gate's beam is down, the
##      engines carry no boosters; round 24 changes nothing
##   2. round 25 starts: the line opens (beam hoisted, boosters on both engines, the lever answers); a bot cannot
##      use it, a player too far cannot, and with the Express away it only says to call it
##   3. the human holds the lever with the Express idle at Kaltenbrunn: the round loop stops, everyone is frozen
##      and safe, the launch plays (speeded up) and the train leaves the rails and climbs
##   4. Mondlicht loads: a campaign run, the end of round 25 with round 26 next, every player's weapons, ammo,
##      Scrip and perks are back, input is free
## Usage: godot --headless --fixed-fps 60 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_front_moon.tscn
## Prints "[moon] ..." lines and RESULT PASS/FAIL (exit code 0/1). With -- --film, in a window, it records the
## launcher's film instead (see _film at the end of this file).
const MoonLine := preload("res://gravelight/world/front_moon_line.gd")
const TIMEOUT: float = 480.0

var _fails: PackedStringArray = []
var _t: float = 0.0
var _done: bool = false
var _expect: Dictionary = {}
var _rounds: Array[int] = []
var _film_run := "--film" in OS.get_cmdline_user_args()


func _ready() -> void:
	ProfileSave.path = "user://_qa_front_moon_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_front_moon_settings.cfg"   # never write the player's own settings file
	GLSettings.values["bot_local_ai"] = false
	GLSettings.values["homage_bosses"] = false
	Campaign.reset()
	GameState.character_id = &"peg"
	GameState.bot_count = 3 if _film_run else 2
	GameState.bot_skill = "regular"
	GameState.god_mode = true
	MoonLine.speed = 1.0 if _film_run else 6.0
	if _film_run:
		LoadingComic.disabled = true
		GLSettings.set_preset("high")
	GLBus.round_started.connect(func(r: int, _s: bool) -> void:
		_rounds.append(r)
		print("[moon] round %d started on %s t=%.0f" % [r, GameState.map_id, _t]))
	var map: Node3D = (load("res://gravelight/maps/front_valley.tscn") as PackedScene).instantiate() as Node3D
	get_tree().root.add_child.call_deferred(map)
	get_tree().set_deferred("current_scene", map)
	_run.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	if not _done and _t > (TIMEOUT * 3.0 if _film_run else TIMEOUT):
		_fail("timeout")
		_finish()


func _fail(msg: String) -> void:
	_fails.append(msg)
	print("[moon] FAIL: ", msg)


func _check(cond: bool, what: String) -> void:
	print("[moon] %-78s %s" % [what, "PASS" if cond else "FAIL"])
	if not cond:
		_fails.append(what)


func _secs(s: float) -> void:
	await get_tree().create_timer(s).timeout


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _map() -> MapRoot:
	return get_tree().current_scene as MapRoot


func _until(pred: Callable, seconds: float) -> bool:
	var t: float = 0.0
	while t < seconds:
		if pred.call():
			return true
		await get_tree().physics_frame
		t += get_physics_process_delta_time()
	return pred.call()


func _record(map: MapRoot) -> void:
	for pid: Variant in map.players.keys():
		var p: Player = map.players[pid] as Player
		var ws: Array = []
		var ups: Array = []
		for w: WeaponInstance in p.weapons.slots:
			ws.append([String(w.id), w.mag, w.reserve])
			ups.append(w.upgraded)
		_expect[int(pid)] = {"weapons": ws, "upgraded": ups, "scrip": Economy.get_scrip(int(pid)) + BankAccount.bot_balance(int(pid)), "perks": PerkManager.owned(int(pid)).duplicate(),
			"grenades": p.weapons.grenades, "character": String(p.character_id)}
		print("[moon] P%d (%s) leaves with %s, %d Scrip, perks %s" % [int(pid), p.character_id, str(ws), Economy.get_scrip(int(pid)), str(PerkManager.owned(int(pid)))])


static func _totals(ws: Array) -> Array:
	var out: Array = []
	for w: Variant in ws:
		out.append([str((w as Array)[0]), int((w as Array)[1]) + int((w as Array)[2])])
	return out


func _verify(map: MapRoot) -> void:
	for pid: Variant in _expect.keys():
		var e: Dictionary = _expect[pid]
		var p: Player = map.players.get(int(pid)) as Player
		if p == null:
			_fail("player %d missing on the Moon" % int(pid))
			continue
		var ws: Array = []
		var ups: Array = []
		for w: WeaponInstance in p.weapons.slots:
			ws.append([String(w.id), w.mag, w.reserve])
			ups.append(w.upgraded)
		if p.is_bot:   # a bot may reload in the arrival grace: the guns and their total rounds must match
			_check(_totals(ws) == _totals(e["weapons"]), "P%d (bot) weapons + total rounds restored: %s" % [int(pid), str(ws)])
		else:
			_check(ws == e["weapons"], "P%d weapons + ammo restored: %s" % [int(pid), str(ws)])
		_check(ups == e["upgraded"], "P%d upgraded state restored" % int(pid))
		var held: int = Economy.get_scrip(int(pid)) + BankAccount.bot_balance(int(pid))
		_check(held == int(e["scrip"]), "P%d Scrip restored (%d)" % [int(pid), held])
		_check(PerkManager.owned(int(pid)) == e["perks"], "P%d perks restored (%s)" % [int(pid), str(PerkManager.owned(int(pid)))])
		_check(String(p.character_id) == str(e["character"]), "P%d is still %s" % [int(pid), str(e["character"])])
		_check(p.is_alive() and not p.spectating and p.visible, "P%d is alive and seen on arrival" % int(pid))


func _finish() -> void:
	if _done:
		return
	_done = true
	print("[moon] rounds seen: %s" % str(_rounds))
	if _fails.is_empty():
		print("[moon] RESULT PASS")
	else:
		for f: String in _fails:
			print("[moon] FAIL: ", f)
		print("[moon] RESULT FAIL (%d)" % _fails.size())
	DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _run() -> void:
	await _secs(2.0)
	var map: MapRoot = _map()
	_check(map != null and map.map_id == &"map00_crossroads" and map.one_front, "the joined map loaded")
	if map == null:
		_finish()
		return
	var opening: Node = map.get_node_or_null("Gameplay/InnOpening")
	if opening != null:
		opening.call("cancel")
	await _secs(1.0)
	var human: Player = map.player
	var ex: Node = get_tree().get_first_node_in_group(&"front_express")
	var lever: Variant = ex.get("moon") if ex != null else null
	_check(lever != null and lever is Interactable, "the Express has its Moon line")
	if lever == null:
		_finish()
		return
	if _film_run:
		await _film(map, ex, lever)
		_finish()
		return
	var words: Dictionary = lever.spec.text
	var after: int = int(lever.spec.after_round)
	var lift: float = float(lever.spec.gate.lift_m)
	var beam: Node3D = ex.get_node_or_null("MoonGate/StopBeam") as Node3D
	var pods: Array = [ex.get("engine").get_node_or_null("MoonPods"), ex.get("tail").get_node_or_null("MoonPods")]
	_check(after == 24, "it waits for round 24 to be over")
	_check(int(ex.get("dock")) == 1 and ex.get("state") == &"idle", "the Express stands idle at Kaltenbrunn")
	_check((lever.global_position as Vector3).distance_to((ex.get("platforms") as Array)[1]) < 12.0, "the lever is on Kaltenbrunn's platform (%.1f m from its middle)" % (lever.global_position as Vector3).distance_to((ex.get("platforms") as Array)[1]))
	_check(ex.get_node_or_null("MoonRamp") != null and (ex.get_node_or_null("Buffer") == null or not (ex.get_node("Buffer") as Node3D).visible), "the ramp is built and the old buffer is gone")

	# ---- shut
	_check(not lever.open and not lever.can_interact(human), "round %d: the line is shut" % RoundManager.current_round)
	_check(str(lever.get_prompt(human)) == str(words.shut) % 24, "its prompt says until when: %s" % str(lever.get_prompt(human)))
	_check(beam != null and absf(beam.position.y) < 0.01, "the gate's beam is down")
	_check(pods[0] != null and pods[1] != null and not (pods[0] as Node3D).visible and not (pods[1] as Node3D).visible, "the engines carry no boosters")
	map.director.kill_all(true)
	RoundManager.debug_set_round(24)
	await _until(func() -> bool: return _rounds.has(24), 20.0)
	await _frames(5)
	_check(_rounds.has(24) and not lever.open and not lever.can_interact(human), "round 24: still shut")
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -1.2)
	human.velocity = Vector3.ZERO
	await _frames(3)
	human.use_interactable(lever)
	await _frames(2)
	_check(not lever.departing and lever.votes.is_empty(), "holding the lever in round 24 does nothing")

	# ---- round 25: open
	map.director.kill_all(true)
	RoundManager.debug_set_round(25)
	var opened: bool = await _until(func() -> bool: return lever.open, 20.0)
	_check(opened and _rounds.has(25), "round 25 starts: the line opens")
	_check((pods[0] as Node3D).visible and (pods[1] as Node3D).visible, "both engines carry their boosters")
	await _secs(float(lever.spec.gate.lift_s) + 0.6)
	_check(absf(beam.position.y - lift) < 0.05, "the gate's beam is hoisted (%.2f m)" % beam.position.y)
	var bot: Player = map.players[GameState.bot_ids[0]] as Player
	_check(not lever.can_interact(bot), "a bot cannot pull it")
	ex.set("dock", 0)
	_check(not lever.can_interact(human) and str(lever.get_prompt(human)) == str(words.away), "with the Express away it says to call it: %s" % str(lever.get_prompt(human)))
	ex.set("dock", 1)
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -12.0)
	await _frames(3)
	lever.interact(human)
	await _frames(2)
	_check(not lever.departing and lever.votes.is_empty(), "a player 12 m off cannot pull it")

	# ---- loot, then the squad at the lever
	human.weapons.give_weapon(&"kar98k")
	human.weapons.give_weapon(&"m1911_up")
	await _frames(2)
	for w: WeaponInstance in human.weapons.slots:
		w.mag = 2 if w.id == &"kar98k" else 3
		w.reserve = 17 if w.id == &"kar98k" else 29
	var j: int = 0
	for pid: int in GameState.bot_ids:
		var b: Player = map.players[pid] as Player
		b.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(1.2 * (j - 0.5), 0.1, -2.6)
		j += 1
	for pid2: int in GameState.player_ids:
		Economy.grant(pid2, 1000 + pid2 * 111)
		PerkManager.grant(pid2, &"ironhide_stout")
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -1.2)
	human.velocity = Vector3.ZERO
	await _frames(4)
	_check(lever.can_interact(human) and str(lever.get_prompt(human)).begins_with("Hold ["), "the lever answers: %s" % str(lever.get_prompt(human)))
	_record(map)
	var rail: float = float(lever.rail_m)
	var seen: Dictionary = {"y": -INF, "run": 0.0, "start": (ex.get("engine") as Node3D).global_position, "film": 0, "bad": 0, "black": 0.0, "words": {}}
	var flight: Dictionary = lever.spec.flight
	var flies: bool = MoonLine.clip_ready(str(flight.clip))
	print("[moon] the flight's film %s on this machine (%s)" % ["is" if flies else "is not", str(flight.clip)])
	human.use_interactable(lever)
	await _frames(2)
	_check(lever.departing, "the hold sends the train")
	_check(RoundManager.state == RoundManager.State.IDLE, "the round loop stopped")
	_check(GameState.input_blocked and GameState.god_mode, "players are frozen and safe")
	_check(not human.camera.current and not human.visible, "the launch's camera took over; the squad is aboard")
	_check(str(Campaign.carry.get("to", "")) == "map04d_mondlicht", "the squad's kit is packed for the Moon")
	_check((ex.get("engine") as Node3D).global_position.distance_to(seen["start"]) < 0.05, "nothing jumps when the lever is pulled")
	var swapped: bool = await _until(func() -> bool:
		if is_instance_valid(ex) and is_instance_valid(lever):
			seen["y"] = maxf(float(seen["y"]), (ex.get("engine") as Node3D).global_position.y)
			seen["run"] = maxf(float(seen["run"]), float(lever.run_m))
			var film: CinemaVideo = lever.get("_film")
			if film != null:
				seen["film"] = film.played.size()
				seen["bad"] = film.failed.size()
				seen["black"] = (lever.get("_white") as ColorRect).color.a if (lever.get("_white") as ColorRect).color.r < 0.5 else 0.0
				(seen["words"] as Dictionary)[(lever.get("_title") as Label).text] = true
		var m: MapRoot = _map()
		return m != null and m.map_id == &"map04d_mondlicht" and m.is_node_ready(), 240.0)
	_check(float(seen["run"]) > rail + 100.0, "the train ran off the end of the rails (%.0f m of run, %.0f m of rail)" % [float(seen["run"]), rail])
	_check(float(seen["y"]) > 80.0, "and climbed into the sky (%.0f m up)" % float(seen["y"]))
	if flies:
		_check(int(seen["film"]) == 1 and int(seen["bad"]) == 0, "the flight's film played after the white (%d clip, %d failed)" % [int(seen["film"]), int(seen["bad"])])
		# (the last look before the map is gone comes a tick or two before the film's end, at six times its speed)
		_check(float(seen["black"]) > 0.5, "and the picture was going to black when the map changed (%.2f at the last look)" % float(seen["black"]))
		_check((seen["words"] as Dictionary).has(str(words.crossing)) and (seen["words"] as Dictionary).has(str(words.arrive)), "with its words under it: %s" % str((seen["words"] as Dictionary).keys()))
	else:
		_check(int(seen["film"]) == 0, "no clip on this machine: the launch went from the white straight to the Moon")
	_check(swapped, "Mondlicht loaded after the launch")
	if not swapped:
		_finish()
		return

	# ---- arrival on the Moon
	await _secs(2.0)
	map = _map()
	_check(Campaign.active and Campaign.carry.is_empty(), "a campaign run now; the carry was used up")
	_check(not GameState.input_blocked, "input is free on the Moon")
	_check(RoundManager.current_round == 25 and RoundManager.state == RoundManager.State.BREAK, "the Moon starts at the end of round 25 (round %d, state %d)" % [RoundManager.current_round, RoundManager.state])
	_check(map.players.size() == 3 and get_tree().get_nodes_in_group(&"bots").size() == 2, "the same squad arrived (1 human + 2 bots)")
	_verify(map)
	_check(ProfileSave.is_map_unlocked(&"map04d_mondlicht"), "profile: Mondlicht unlocked by the trip")
	RoundManager.break_left = 1.0
	var r26: bool = await _until(func() -> bool: return RoundManager.current_round == 26 and RoundManager.state == RoundManager.State.ROUND, 12.0)
	_check(r26, "round 26 began on the Moon")
	_finish()


# ================================================================== --film
## The launcher's film of the Moon line (tools/trailer/moon_line.py cuts it): five pictures, each a folder of 24 fps
## JPEGs under .smoke_logs/film/. Run it in a window, never headless:
##   godot --fixed-fps 60 --resolution 1920x1080 --audio-driver Dummy --path . res://gravelight/tools_src/smoke_front_moon.tscn -- --film
## moon_ring: the Express leaves the Totenhafen quay; moon_conductor: the conductor in his coach at Kaltenbrunn;
## moon_gate: round 25 starts and the gate's beam is hoisted; moon_launch: the game's own launch from the lever to
## the white; moon_arrival: the squad on Mondlicht. The horde is held back: these are pictures of the line.
## T-589: a sixth, moon_flight, is the flight's film as the game shows it after the white (when the clip is on
## disk). With --takes=launch,flight (any of ring, conductor, gate, launch, flight, arrival) only those are
## recorded; the round still goes to 38 and the lever is still pulled. With --words the launch and the flight keep
## the game's own words under them, as a player sees them (the launcher's cut has its own, so they are off without).
const FILM := "res://.smoke_logs/film/"

var _eye: Camera3D


## Everything a film must not show. The root draws only canvas layer 2 from here on, so the whole HUD is gone and
## nothing new can pop up (a rank, a banner, the loading card); the launch's white is put on that layer when it
## comes. The marks in the world and the squad's pings are 3D and are put away one by one.
const FILM_LAYER := 2

func _clear_screen() -> void:
	get_tree().root.canvas_cull_mask = FILM_LAYER
	if MapState.current() != null:
		MapState.current().clear_markers()
	for node: Node in get_tree().root.find_children("*", "Node3D", true, false):
		if node is WorldMarks or node is BotPings:
			(node as Node3D).visible = false


## The film's camera on `map`, in the lens the other launcher films use.
func _film_eye(map: MapRoot) -> void:
	_eye = Camera3D.new()
	_eye.fov = 58.0
	_eye.far = 3000.0
	_eye.cull_mask &= ~WeaponHolder.VM_LAYER
	map.add_child(_eye)


## Stands the film's camera at `from` looking at `to` and lets the map draw what is round it (the districts and
## the cells are streamed to whoever looks).
func _frame_up(map: MapRoot, from: Vector3, to: Vector3) -> void:
	_eye.global_position = from
	_eye.look_at(to)
	_eye.make_current()
	_eye.reset_physics_interpolation()
	await get_tree().process_frame
	var stream: Node = map.get_node_or_null("FrontStream")
	if stream != null:
		stream.call("_refresh")
		for i: int in 400:
			stream.call("_stream_step")
	for i2: int in 40:
		await get_tree().process_frame


## Records `seconds` of the picture as 24 fps JPEGs in .smoke_logs/film/<tag>/. `each` is called with every tick's
## number (60 a second) before that tick is drawn; with `own` the film's own camera is kept on.
func _roll(tag: String, seconds: float, each: Callable, own: bool = true) -> void:
	var dir := FILM + tag
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	for old: String in DirAccess.get_files_at(dir):
		if old.ends_with(".jpg"):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(dir.path_join(old)))
	var want := int(round(seconds * 24.0))
	var frame := 0
	for i: int in int(round(seconds * 60.0)):
		await get_tree().physics_frame
		each.call(i)
		if own:
			_eye.make_current()
		if i == floori(frame * 2.5) and frame < want:
			await RenderingServer.frame_post_draw
			var pic := get_viewport().get_texture().get_image()
			if pic == null or pic.save_jpg(dir.path_join("%04d.jpg" % frame), 0.95) != OK:
				_fail("could not save a frame of " + tag)
				return
			frame += 1
	_check(frame == want, "filmed %s: %d frames" % [tag, frame])


## The point of the ring `u` metres round it.
func _on_line(ex: Node, u: float) -> Vector3:
	var at: Array = ex.call("place", fposmod(u, float(ex.get("lap_m"))))
	return (ex.call("_spot", at[0], at[1]) as Transform3D).origin


## Is the take `name` wanted (--takes=a,b; all of them without it)?
func _take(name: String) -> bool:
	for arg: String in OS.get_cmdline_user_args():
		if arg.begins_with("--takes="):
			return name in arg.trim_prefix("--takes=").split(",")
	return true


func _film(map: MapRoot, ex: Node, lever: Variant) -> void:
	var human: Player = map.player
	map.director.set_physics_process(false)
	_clear_screen()
	_film_eye(map)
	var lap: float = float(ex.get("lap_m"))

	# ---- the Express leaves the Totenhafen quay and passes the camera
	var from_u: float = float(ex.call("stop_u", 2)) - 21.0
	var by: Array = ex.call("place", from_u + 44.0)
	var beside: Transform3D = ex.call("_spot", by[0], by[1])
	ex.set("u_at", from_u)
	ex.call("_update_cars")
	if _take("ring"):
		await _frame_up(map, beside.origin + beside.basis.z * 8.5 + Vector3.UP * 1.7, _on_line(ex, from_u + 16.0) + Vector3.UP * 2.4)
		await _roll("moon_ring", 4.0, func(i: int) -> void:
			var k: float = float(i) / 239.0
			ex.set("u_at", fposmod(from_u + 62.0 * pow(k, 1.5), lap))
			ex.call("_update_cars")
			_eye.look_at(_on_line(ex, from_u + lerpf(16.0, 40.0, k)) + Vector3.UP * 2.5))

	# ---- the conductor in his coach, the train back at Kaltenbrunn
	ex.set("u_at", float(ex.call("stop_u", 1)))
	ex.call("_update_cars")
	var man: Node3D = ex.get("conductor")
	var head: Vector3 = man.global_position + Vector3.UP * 1.45
	var c0: Vector3 = man.global_position + man.global_basis * Vector3(0.9, 1.5, -3.6)
	var c1: Vector3 = man.global_position + man.global_basis * Vector3(0.45, 1.6, -2.4)
	if _take("conductor"):
		await _frame_up(map, c0, head)
		await _roll("moon_conductor", 4.0, func(i: int) -> void:
			_eye.global_position = c0.lerp(c1, float(i) / 239.0)
			_eye.look_at(head))

	# ---- round 25 starts: the gate's beam goes up and the engines carry their boosters
	var g0 := Vector3(258.0, 7.2, 148.2)
	var g1 := Vector3(256.4, 7.5, 147.3)
	var gate := Vector3(246, 9.4, 145)
	await _frame_up(map, g0, gate)
	RoundManager.debug_set_round(25)
	if _take("gate"):
		await _roll("moon_gate", 4.5, func(i: int) -> void:
			_eye.global_position = g0.lerp(g1, float(i) / 269.0)
			_eye.look_at(gate))
	else:
		await _secs(float(lever.spec.gate.lift_s) + 1.0)
	_check(bool(lever.open), "round 25 opened the line on film")

	# ---- the launch, as the game plays it
	human.global_position = (lever.global_position as Vector3) + (lever.global_basis as Basis) * Vector3(0, 0.1, -1.2)
	human.velocity = Vector3.ZERO
	await _frames(4)
	human.use_interactable(lever)
	await _frames(1)
	_check(bool(lever.departing), "the hold sent the train on film")
	# the launch's own layer (its white, and from T-589 the flight's film under it) is put on the film's layer;
	# its words are left off, as the launcher's cut has its own, unless --words asks for them
	var words_on: bool = "--words" in OS.get_cmdline_user_args()
	var keep_white := func(_i: int) -> void:
		if not is_instance_valid(lever):
			return
		if lever.get("_white") != null:
			(lever.get("_white") as CanvasItem).visibility_layer = FILM_LAYER
		if words_on and lever.get("_title") != null:
			(lever.get("_title") as CanvasItem).visibility_layer = FILM_LAYER
		if lever.get("_film") != null:
			for item: Node in (lever.get("_film") as Node).find_children("*", "CanvasItem", true, false):
				(item as CanvasItem).visibility_layer = FILM_LAYER
	var launch_s: float = float(lever.spec.launch.seconds)
	var flight: Dictionary = lever.spec.get("flight", {})
	var flies: bool = MoonLine.clip_ready(str(flight.get("clip", "")))
	if _take("launch"):
		await _roll("moon_launch", launch_s - 0.1, keep_white, false)
	else:
		await _secs(launch_s - 0.1)
	if flies:
		var on: bool = await _until(func() -> bool: return is_instance_valid(lever) and lever.get("_film") != null, 3.0)
		_check(on, "the flight's film took the picture on film")
		if on and _take("flight"):
			await _roll("moon_flight", float(flight.seconds) - 0.4, keep_white, false)
	if not _take("arrival"):
		return

	# ---- Mondlicht
	var landed: bool = await _until(func() -> bool:
		var m: MapRoot = _map()
		return m != null and m.map_id == &"map04d_mondlicht" and m.is_node_ready() and is_instance_valid(m.player), 600.0)
	_check(landed, "Mondlicht loaded for the film")
	if not landed:
		return
	await _secs(2.5)
	map = _map()
	_clear_screen()
	_film_eye(map)
	var p: Vector3 = map.player.global_position   # the squad stands round here, the landing dome's capsule behind it
	var a0: Vector3 = p + Vector3(5.8, 3.0, -5.8)
	var a1: Vector3 = p + Vector3(4.4, 2.3, -4.4)
	await _frame_up(map, a0, p + Vector3.UP * 1.3)
	await _roll("moon_arrival", 4.0, func(i: int) -> void:
		_eye.global_position = a0.lerp(a1, float(i) / 239.0)
		_eye.look_at(p + Vector3.UP * 1.3))
