extends Node
## T-631: the album in the running maps: every floor radio and hidden record can be stood in front of and used, a
## radio changes song by itself, a music easter egg plays for everyone, and the quest radios play once their job is
## done. One map a run:
##   godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_soundtrack.tscn -- --map=front|04a|04c|04d
## With a renderer and --shots=<folder> it also takes a picture of every radio and record from where a player stands.

const SCENES: Dictionary = {"front": "res://gravelight/maps/front_inn.tscn", "04a": "res://gravelight/maps/map04_fernflug/map04a.tscn",
	"04c": "res://gravelight/maps/map04_fernflug/map04c.tscn", "04d": "res://gravelight/maps/map04_fernflug/map04d.tscn"}
var failed: int = 0
var _map: MapRoot
var _p: Player
var _shots: String = ""


func _ready() -> void:
	ProfileSave.path = "user://_qa_soundtrack.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_soundtrack.cfg"
	Campaign.reset()
	_run.call_deferred()


func _check(ok: bool, label: String) -> void:
	failed += 0 if ok else 1
	print("[soundtrack] ", "PASS " if ok else "FAIL ", label)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _wait_for(f: Callable, s: float) -> bool:
	var t: float = 0.0
	while t < s and not bool(f.call()):
		await get_tree().process_frame
		t += get_process_delta_time()
	return bool(f.call())


func _run() -> void:
	var which: String = "front"
	for a: String in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			which = a.substr(6)
		elif a.begins_with("--shots="):
			_shots = a.substr(8)
	_map = (load(SCENES[which]) as PackedScene).instantiate() as MapRoot
	_map.auto_rounds = false
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	GameState.god_mode = true
	if _map.has_node("Gameplay/InnOpening"):
		_map.get_node("Gameplay/InnOpening").call("cancel")
	await _frames(60)
	RoundManager.stop()
	_p = _map.player
	await _floor_radios()
	await _records()
	if which == "front":
		await _quest_sets()
	elif which == "04c":
		await _groom()
	print("[soundtrack] %s: %s" % [which, "ALL PASS" if failed == 0 else "%d FAILED" % failed])
	get_tree().quit(0 if failed == 0 else 1)


## Stands the player in front of `n`, looking at it, and says whether the game offers it to them.
func _stand(n: Interactable, name_: String) -> bool:
	var front: Vector3 = -n.global_basis.z
	_p.respawn_at(Transform3D(Basis.looking_at(-front, Vector3.UP), n.global_position + front * 1.15 + Vector3.UP * 0.05))
	_p.velocity = Vector3.ZERO
	await _frames(12)
	var at: Vector3 = n.to_global(n.interact_offset)
	_p.mouse_look(Vector2.ZERO)
	_p.camera.look_at(at)
	await _frames(3)
	var dist: float = Vector2(_p.global_position.x - n.global_position.x, _p.global_position.z - n.global_position.z).length()
	var ok: bool = dist < 1.7 and absf(_p.global_position.y - n.global_position.y) < 0.4
	# a clear line from the eye to it, and floor a walker can reach under the player's feet
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(_p.camera.global_position, at, 1)
	var hit: Dictionary = _map.get_world_3d().direct_space_state.intersect_ray(q)
	var clear: bool = hit.is_empty() or n.is_ancestor_of(hit["collider"] as Node)
	var nav: Vector3 = NavigationServer3D.map_get_closest_point(_map.get_world_3d().navigation_map, _p.global_position)
	if _shots != "":
		await _picture(n, name_)
	if not (ok and clear and nav.distance_to(_p.global_position) < 0.8):
		print("    stood %.2f m off, clear %s (%s), walkable %.2f m away" % [dist, clear, hit.get("collider", null), nav.distance_to(_p.global_position)])
		return false
	return true


func _picture(n: Interactable, name_: String) -> void:
	var cam: Camera3D = Camera3D.new()
	cam.fov = 70.0
	_map.add_child(cam)
	var front: Vector3 = -n.global_basis.z
	# from whichever side sees it
	for side: float in [0.8, -0.8, 0.0]:
		cam.global_position = n.global_position + front * 2.2 + n.global_basis.x * side + Vector3.UP * 1.5
		var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(cam.global_position, n.global_position + front * 0.4 + Vector3.UP * 0.6, 1)
		q.hit_from_inside = true
		if _map.get_world_3d().direct_space_state.intersect_ray(q).is_empty():
			break
	cam.look_at(n.global_position + Vector3.UP * 0.45)
	cam.make_current()
	_p.visible = false
	for i: int in 30:
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg(_shots.path_join(name_ + ".jpg"), 0.92)
	_p.visible = true
	_p.camera.make_current()
	cam.queue_free()


func _place_of(n: Node) -> String:
	var p: Node = n.get_parent() if n is MusicRadio else n.get_parent().get_parent()
	return "inn" if p == _map and not _map.districts.is_empty() else String(p.name)


func _floor_radios() -> void:
	var all: Array[Node] = get_tree().get_nodes_in_group(&"music_radios")
	_check(not all.is_empty(), "%d floor radios stand on the map" % all.size())
	var first: bool = true
	for n: Node in all:
		var r: MusicRadio = n as MusicRadio
		var nm: String = "radio_%s_%s" % [_place_of(r), r.name]
		_check(await _stand(r, nm), nm + ": a player can stand at it")
		_check(r.get_prompt(_p).contains("turn on the radio"), "its prompt: " + r.get_prompt(_p))
		r.interact(_p)
		_check(await _wait_for(r.songs.playing, 6.0), "it plays \"%s\"" % Soundtrack.title_of(r.songs.song))
		if first:
			first = false
			var was: String = r.songs.song
			await _frames(60)   # (a voice that has not been mixed yet drops a seek)
			r.songs._voice.seek(r.songs._voice.stream.get_length() - 0.3)
			_check(await _wait_for(func() -> bool: return r.songs.song != was and r.songs.playing(), 8.0), "the song ends and the next one starts: \"%s\"" % Soundtrack.title_of(r.songs.song))
		r.interact(_p)
		_check(not r.songs.on, "and off")


func _records() -> void:
	for e: Node in get_tree().get_nodes_in_group(&"song_eggs"):
		var egg: SongEgg = e as SongEgg
		var place: String = "inn" if egg.get_parent() == _map and not _map.districts.is_empty() else String(egg.get_parent().name)
		for r: SongRecord in egg.records:
			_check(await _stand(r, "record_%s_%s" % [place, r.name]), "%s %s: a player can stand at it" % [place, r.name])
		for r2: SongRecord in egg.records:
			r2.interact(_p)
		_check(egg.done() and await _wait_for(AudioDirector.song_playing, 6.0), "%s: three records, and \"%s\" plays for everyone" % [place, Soundtrack.title_of(egg.song)])
		_check(AudioDirector._song_duck_db < -1.0, "the dread score steps back under it")
		AudioDirector.stop_song()


func _quest_sets() -> void:
	var gram: InnGramophone = _map.get_node("Gameplay/InnGramophone") as InnGramophone
	_check(not gram.playing, "the taproom's gramophone has wound down under the music (%s)" % gram.stopped_by)
	# the field set behind the bar: the dial until the quest is done, then music
	var radio: FieldRadio = _map.get_node("Gameplay/FieldRadio") as FieldRadio
	_check(radio.get_prompt(_p).contains("use the radio") and radio.net_local(), "the field set is the quest's until it is done")
	for s: Dictionary in QuestManager.steps_of(&"map00_radio"):
		QuestManager.debug_complete(&"map00_radio", StringName(str(s["id"])))
	_check(QuestManager.is_complete(&"map00_radio") and radio.get_prompt(_p).contains("turn on"), "done: " + radio.get_prompt(_p))
	radio.interact(_p)
	_check(await _wait_for(radio.songs.playing, 6.0), "and it plays \"%s\"" % Soundtrack.title_of(radio.songs.song))
	# Kaltenbrunn: a candidate radio plays until the quest calls on it
	var live: QuestRadio = null
	for n: Node in get_tree().get_nodes_in_group(&"quest_radios"):
		if (n as QuestRadio).live:
			live = n as QuestRadio
	live.interact(_p)
	_check(await _wait_for(live.songs.playing, 6.0) and not radio.songs.on == (radio.songs.global_position.distance_to(live.songs.global_position) < 70.0), "a silent quest radio plays music")
	for sid: String in ["s0_power", "s1_vault"]:
		QuestManager.debug_complete(&"map01_requiem", StringName(sid))
	await _frames(20)
	_check(live._calling() and not live.songs.on and live.get_prompt(_p).contains("listen"), "its call cuts the music off")
	# the phonograph: the miners' cylinders play a song off the album, and another after that
	var ph: Phonograph = _map.districts["valley"].get_node("Gameplay/Phonograph") as Phonograph
	QuestManager.debug_complete(&"map01_song", &"s1_cylinders")
	_check(ph.can_interact(_p) and ph.get_prompt(_p).contains("play the cylinders"), "three cylinders: " + ph.get_prompt(_p))
	ph.interact(_p)
	_check(QuestManager.is_complete(&"map01_song") and AudioDirector.song_playing() and ph._playing, "the phonograph plays for everyone")
	_check(not ph.can_interact(_p), "not twice at once")
	AudioDirector.stop_song()
	ph._playing = false
	_check(ph.can_interact(_p) and ph.get_prompt(_p).contains("another song"), "and again later: " + ph.get_prompt(_p))
	# Totenhafen's code sets
	var lf: LfRadio = get_tree().get_nodes_in_group(&"lf_radios")[0] as LfRadio
	_check(lf.get_prompt(_p).contains("listen"), "a code radio gives its code first")
	for sid2: String in ["s0a_load", "s0_power", "s2a_radios", "s2_cipher"]:
		QuestManager.debug_complete(&"map02_letzte_fahrt", StringName(sid2))
	lf.interact(_p)
	_check(await _wait_for(lf.songs.playing, 6.0), "with the cipher keyed it plays music")
	lf.songs.turn_off()


func _groom() -> void:
	var jb: Jukebox = get_tree().get_first_node_in_group(&"jukebox") as Jukebox
	GameState.power_on = true
	GLBus.power_activated.emit()
	_check(await _wait_for(jb.songs.playing, 6.0) and jb.playing, "the power starts the jukebox on \"%s\"" % Soundtrack.title_of(jb.songs.song))
	jb.interact(_p)
	_check(not jb.playing and not jb.songs.on, "and it can be stopped")
	for n: Node in get_tree().get_nodes_in_group(&"story_radios"):
		var sr: StoryRadio = n as StoryRadio
		sr.answer(1)
		sr.interact(_p)
		_check(await _wait_for(sr.songs.playing, 6.0), "%s has answered and plays music" % sr.radio_id)
		sr.songs.turn_off()
