class_name Soundtrack
extends RefCounted
## T-631: the owner's album (data/gravelight/soundtrack.json), for the radios, the jukebox and the music easter eggs.
## The machine that decides (offline, or the host) draws a song with pick() and sends its id; every machine plays its
## own file. pick() deals all the songs once in a random order before one comes round again, never the same twice in a
## row. A build without the files (they are left out of the browser build) has no songs and the callers keep the sound
## they had before.

static var _bag: PackedStringArray = []
static var _last: String = ""
static var _ids: PackedStringArray = []
static var _looked: bool = false


static func cfg() -> Dictionary:
	return GLData.table("soundtrack")


static func path_of(id: String) -> String:
	return str(cfg().get("dir", "")) + id + ".ogg"


## The songs this build has.
static func ids() -> PackedStringArray:
	if not _looked:
		_looked = true
		_ids.clear()
		for s: Variant in cfg().get("songs", []):
			var id: String = str((s as Dictionary).get("id", ""))
			if id != "" and ResourceLoader.exists(path_of(id)):
				_ids.append(id)
	return _ids


static func available() -> bool:
	return not ids().is_empty()


## The next song ("" = this build has none).
static func pick() -> String:
	if _bag.is_empty():
		_bag = ids().duplicate()
		for i: int in range(_bag.size() - 1, 0, -1):
			var j: int = randi() % (i + 1)
			var t: String = _bag[i]
			_bag[i] = _bag[j]
			_bag[j] = t
		if _bag.size() > 1 and _bag[_bag.size() - 1] == _last:   # a new deal never opens with the song that just ended
			_bag[_bag.size() - 1] = _bag[0]
			_bag[0] = _last
	if _bag.is_empty():
		return ""
	_last = _bag[_bag.size() - 1]
	_bag.remove_at(_bag.size() - 1)
	return _last


static func title_of(id: String) -> String:
	for s: Variant in cfg().get("songs", []):
		if str((s as Dictionary).get("id", "")) == id:
			return str((s as Dictionary).get("title", ""))
	return ""


## "♪ Orange Juice, by lil bambi" on the subtitle line.
static func caption(id: String) -> void:
	var t: String = title_of(id)
	if t != "":
		GLBus.vo_line_started.emit(&"SONG_ALBUM", &"SONG", "♪ %s, by %s" % [t, str(cfg().get("artist", ""))], float(cfg().get("caption_s", 5.0)))


## Starts loading a song in the background, so the frame that plays it does not.
static func ready_up(id: String) -> void:
	if ResourceLoader.exists(path_of(id)):
		ResourceLoader.load_threaded_request(path_of(id))


static func _take(id: String) -> AudioStream:
	var path: String = path_of(id)
	if not ResourceLoader.exists(path):
		return null
	var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
	if st == ResourceLoader.THREAD_LOAD_LOADED or st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		return ResourceLoader.load_threaded_get(path) as AudioStream
	return load(path) as AudioStream


## The song for the whole squad (a completed music easter egg), on this machine. Every radio goes quiet for it.
static func play_for_everyone(tree: SceneTree, id: String) -> float:
	var stream: AudioStream = _take(id)
	if stream == null:
		return 0.0
	for n: Node in tree.get_nodes_in_group(SongSet.GROUP):
		(n as SongSet).hush()
	wind_down_records(tree)
	var e: Dictionary = cfg().get("egg", {})
	AudioDirector.play_song(stream, float(e.get("volume_db", 0.0)), float(e.get("score_db", 0.0)))
	caption(id)
	return stream.get_length()


## The Inn's old gramophone runs down under a song: every one, or those within `m` of `at`.
static func wind_down_records(tree: SceneTree, at: Vector3 = Vector3.ZERO, m: float = -1.0) -> void:
	for n: Node in tree.get_nodes_in_group(&"gramophones"):
		if m < 0.0 or (n as Node3D).global_position.distance_to(at) < m:
			n.call(&"wind_down")


## MapRoot: this map's radios and hidden records (the "radios" and "records" rows, matched by map id prefix like the
## weapon locker's; a joined map's districts bring theirs).
static func attach(m: MapRoot) -> void:
	if not available():
		return
	_place(m, String(m.map_id))
	for id: String in m.districts:
		var d: Node3D = m.districts[id]
		if d != null:
			_place(d, str(preload("res://gravelight/world/front_world.gd").by_id(m.links, id).get("place", "")))


static func rows(field: String, map_id: String) -> Array:
	var all: Dictionary = cfg().get(field, {})
	for k: Variant in all.keys():
		if map_id.begins_with(str(k)):
			return all[k]
	return []


static func _place(parent: Node3D, map_id: String) -> void:
	var n: int = 0
	for r: Variant in rows("radios", map_id):
		n += 1
		var radio: MusicRadio = MusicRadio.new()
		radio.name = "MusicRadio%d" % n
		parent.add_child(radio)
		radio.transform = WeaponLocker.row_transform(r)
		radio.reset_physics_interpolation()
	var recs: Array = rows("records", map_id)
	if recs.is_empty():
		return
	var egg: SongEgg = SongEgg.new()
	egg.name = "SongEgg"
	egg.spots = recs
	parent.add_child(egg)
