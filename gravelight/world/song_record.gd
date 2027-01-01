class_name SongRecord
extends Interactable
## T-631: one of a map's three hidden records (SongEgg): a shellac disc in a paper sleeve, leaning on a wall. It hums
## quietly to anyone close. Origin: the floor point on the wall's face; local -Z is the front.

var egg: SongEgg
var taken: bool = false
var _hum: AudioStreamPlayer3D


func _ready() -> void:
	interact_size = Vector3(0.6, 0.6, 0.5)
	interact_offset = Vector3(0, 0.25, -0.2)
	super._ready()
	add_to_group(&"song_records")
	var e: Dictionary = Soundtrack.cfg().get("egg", {})
	_hum = AudioDirector.make_loop_3d("gramophone_record", self, float(e.get("hum_db", -10.0)))
	if _hum != null:
		_hum.unit_size = 1.2
		_hum.max_distance = float(e.get("hum_m", 6.0))
		_hum.play()


func build_greybox() -> void:
	InteractableArt.place(self, "pickup_record", func(r: Node3D) -> void: InteractableArt.record_pickup(r))


func get_prompt(_player: Player) -> String:
	return "" if taken else "Hold [%s] to take the record" % prompt_key(&"interact")


func can_interact(_player: Player) -> bool:
	return not taken


func interact(player: Player) -> void:
	if taken or not Net.is_authority():
		return
	feedback_2d(player, "item_pickup")
	egg.found(self)


## Every peer.
func take() -> void:
	taken = true
	hide()
	area.collision_layer = 0
	if _hum != null:
		_hum.stop()
