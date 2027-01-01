class_name SongEgg
extends Node3D
## T-631: a map's music easter egg: three hidden records (data/gravelight/soundtrack.json "records"). The third one
## found plays a random song off the album for the whole squad, once a match. Nothing tells the player but the records'
## own hum. The host decides and every peer hears the same song. Kaltenbrunn has its own (Phonograph: the miners' three
## cylinders).

var spots: Array = []
var records: Array[SongRecord] = []
var got: int = 0
var song: String = ""


func _ready() -> void:
	add_to_group(&"song_eggs")
	for i: int in spots.size():
		var r: SongRecord = SongRecord.new()
		r.name = "Record%d" % (i + 1)
		r.egg = self
		add_child(r)
		r.transform = WeaponLocker.row_transform(spots[i])
		r.reset_physics_interpolation()
		records.append(r)


func done() -> bool:
	return got >= spots.size()


## The deciding machine.
func found(r: SongRecord) -> void:
	var i: int = records.find(r)
	if i < 0 or r.taken:
		return
	var id: String = Soundtrack.pick() if got + 1 >= spots.size() else ""
	net_found(i, id)
	Net.mirror(self, &"net_found", [i, id])


## Every peer.
func net_found(i: int, id: String) -> void:
	records[i].take()
	got += 1
	GLBus.vo_line_started.emit(&"SONG_RECORD", &"SONG", "♪ Record %d of %d" % [got, spots.size()], 2.5)
	if id == "":
		return
	song = id
	Soundtrack.ready_up(id)
	get_tree().create_timer(float((Soundtrack.cfg().get("egg", {}) as Dictionary).get("delay_s", 1.4)), false).timeout.connect(_play)


func _play() -> void:
	Soundtrack.play_for_everyone(get_tree(), song)
