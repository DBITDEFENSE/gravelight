class_name SongSet
extends Node3D
## T-631: what makes a thing in the world play the album: a child of a radio or the jukebox (attach()). The owner calls
## toggle() on the deciding machine only (offline, or the host); the song's id goes to every peer, and when a song ends
## the same machine draws the next one. Tuning static covers the load, so turning a dial never stalls a frame.

signal changed(on: bool)

const GROUP: StringName = &"song_sets"

var on: bool = false
var song: String = ""
var _wait: float = 0.0          # static left before the song starts
var _want: String = ""          # being loaded
var _static: AudioStreamPlayer3D
var _voice: AudioStreamPlayer3D


static func attach(owner_node: Node3D, at: Vector3) -> SongSet:
	var s: SongSet = SongSet.new()
	s.name = "SongSet"
	s.position = at
	owner_node.add_child(s)
	return s


static func cfg() -> Dictionary:
	return Soundtrack.cfg().get("set", {})


func _ready() -> void:
	add_to_group(GROUP)
	set_process(false)


func _build() -> void:
	if _voice != null:
		return
	var c: Dictionary = cfg()
	_voice = AudioStreamPlayer3D.new()
	_voice.name = "Voice"
	_voice.bus = &"Music"
	_voice.unit_size = float(c.get("unit_size", 5.0))
	_voice.max_distance = float(c.get("max_distance", 34.0))
	add_child(_voice)
	_static = AudioDirector.make_loop_3d("radio_static", self, float(c.get("static_db", -6.0)))


## The prompt of a set whose own job is done ("" in a build without the songs).
func prompt() -> String:
	return "" if not Soundtrack.available() else "Hold [%s] to turn %s the radio" % [Interactable.prompt_key(&"interact"), "off" if on else "on"]


## The deciding machine: off goes off, on plays a song nobody has heard lately.
func toggle() -> void:
	if on:
		turn_off()
	else:
		next_song()


func next_song() -> void:
	var id: String = Soundtrack.pick()
	if id == "":
		return
	# one set at a time within earshot
	for n: Node in get_tree().get_nodes_in_group(GROUP):
		var other: SongSet = n as SongSet
		if other != self and other.on and other.global_position.distance_to(global_position) < float(cfg().get("one_within_m", 70.0)):
			other.turn_off()
	AudioDirector.stop_song()
	var gap: float = float(cfg().get("gap_s" if on else "tune_s", 1.0))
	net_play(id, gap)
	Net.mirror(self, &"net_play", [id, gap])


func turn_off() -> void:
	net_stop()
	Net.mirror(self, &"net_stop")


## Every peer.
func net_play(id: String, gap: float) -> void:
	_build()
	AudioDirector.stop_song()
	Soundtrack.wind_down_records(get_tree(), global_position, float(cfg().get("max_distance", 34.0)))
	_voice.stop()
	var was: bool = on
	on = true
	song = id
	_want = id
	_wait = gap
	Soundtrack.ready_up(id)
	if _static != null:
		_static.play()
	set_process(true)
	if not was:
		changed.emit(true)


## Every peer.
func net_stop() -> void:
	hush()


func hush() -> void:
	if not on:
		return
	on = false
	song = ""
	_want = ""
	set_process(false)
	_voice.stop()
	_voice.stream = null   # the song's file is let go
	if _static != null:
		_static.stop()
	changed.emit(false)


func playing() -> bool:
	return on and _voice != null and _voice.playing


func _process(delta: float) -> void:
	if _want != "":
		_wait -= delta
		if _wait > 0.0:
			return
		var path: String = Soundtrack.path_of(_want)
		var st: ResourceLoader.ThreadLoadStatus = ResourceLoader.load_threaded_get_status(path)
		if st == ResourceLoader.THREAD_LOAD_IN_PROGRESS:
			return
		var stream: AudioStream = ResourceLoader.load_threaded_get(path) as AudioStream if st == ResourceLoader.THREAD_LOAD_LOADED else null
		_want = ""
		if _static != null:
			_static.stop()
		if stream == null:
			hush()
			return
		_voice.stream = stream
		_voice.play()
		var p: Player = Net.session.local_player if Net.session != null else get_tree().get_first_node_in_group(&"players") as Player
		if p != null and p.global_position.distance_to(global_position) < float(cfg().get("caption_m", 14.0)):
			Soundtrack.caption(song)
		return
	_voice.volume_db = float(cfg().get("volume_db", 0.0)) + AudioDirector.song_vo_db()
	if not _voice.playing and not _voice.stream_paused and Net.is_authority():
		next_song()
