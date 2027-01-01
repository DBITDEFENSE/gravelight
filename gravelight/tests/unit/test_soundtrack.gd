extends GutTest
## T-631: the album on the radios, the jukebox and the music easter eggs (Soundtrack, soundtrack.json).


func before_each() -> void:
	Soundtrack._bag.clear()
	Soundtrack._last = ""


func test_every_song_in_the_table_is_in_the_build() -> void:
	var songs: Array = Soundtrack.cfg()["songs"]
	assert_eq(songs.size(), 25, "the album's 25 songs")
	assert_eq(Soundtrack.ids().size(), songs.size(), "every row has its file")
	for s: Dictionary in songs:
		assert_ne(str(s["title"]), "", str(s["id"]) + " has a name for the screen")
		var a: AudioStreamOggVorbis = load(Soundtrack.path_of(str(s["id"]))) as AudioStreamOggVorbis
		assert_not_null(a, str(s["id"]))
		if a != null:
			assert_false(a.loop, str(s["id"]) + " ends, so the next one can start")
			assert_gt(a.get_length(), 60.0, str(s["id"]) + " is a whole song")


func test_the_shuffle_plays_them_all_before_one_comes_back() -> void:
	var n: int = Soundtrack.ids().size()
	var last: String = ""
	for deal: int in 6:
		var seen: Dictionary = {}
		for i: int in n:
			var id: String = Soundtrack.pick()
			assert_ne(id, last, "never the same song twice in a row")
			last = id
			seen[id] = true
		assert_eq(seen.size(), n, "deal %d: all of them once" % deal)


func test_the_placed_rows_are_whole() -> void:
	var c: Dictionary = Soundtrack.cfg()
	for k: String in c["records"]:
		assert_eq((c["records"][k] as Array).size(), 3, k + ": three records")
	for field: String in ["radios", "records"]:
		for k: String in c[field]:
			for r: Dictionary in c[field][k]:
				assert_eq((r["at"] as Array).size(), 3, field + " " + k)
				assert_true(r.has("yaw") and str(r.get("where", "")) != "", "%s %s says where it stands" % [field, k])


func test_a_set_turns_on_and_off_and_silences_its_neighbour() -> void:
	var a: Node3D = Node3D.new()
	var b: Node3D = Node3D.new()
	add_child_autofree(a)
	add_child_autofree(b)
	b.position = Vector3(10, 0, 0)
	var sa: SongSet = SongSet.attach(a, Vector3.ZERO)
	var sb: SongSet = SongSet.attach(b, Vector3.ZERO)
	sa.toggle()
	assert_true(sa.on and sa.song != "", "on, with a song")
	sb.toggle()
	assert_true(sb.on and not sa.on, "one set at a time within earshot")
	sb.toggle()
	assert_false(sb.on, "off again")
	assert_string_contains(sb.prompt(), "turn on the radio")


func test_a_song_for_everyone_stops_the_radios_and_ends_with_the_match() -> void:
	var a: Node3D = Node3D.new()
	add_child_autofree(a)
	var s: SongSet = SongSet.attach(a, Vector3.ZERO)
	s.toggle()
	assert_gt(Soundtrack.play_for_everyone(get_tree(), Soundtrack.pick()), 60.0)
	assert_false(s.on, "the radio gives way")
	assert_true(AudioDirector.song_playing())
	AudioDirector.stop_all_music()
	assert_false(AudioDirector.song_playing(), "a match's end stops it")


func test_the_third_record_plays_the_song() -> void:
	var egg: SongEgg = SongEgg.new()
	egg.spots = [{"at": [0, 0, 0], "yaw": 0}, {"at": [3, 0, 0], "yaw": 0}, {"at": [6, 0, 0], "yaw": 0}]
	add_child_autofree(egg)
	egg.found(egg.records[1])
	egg.found(egg.records[1])
	assert_eq(egg.got, 1, "a record counts once")
	egg.found(egg.records[0])
	assert_true(egg.song == "" and not egg.done())
	egg.found(egg.records[2])
	assert_true(egg.done() and Soundtrack.ids().has(egg.song), "the third one draws a song off the album")
	AudioDirector.stop_all_music()
