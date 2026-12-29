class_name DogHouse
extends Interactable
## T-604: Bruno's house beside the great barn. Call him to you, buy him his next piece of gear, or send him home once he
## has it all. The host decides; the level and his master go to every peer.

var dog: FarmDog


func _ready() -> void:
	interact_size = Vector3(1.9, 1.5, 1.9)
	interact_offset = Vector3(0, 0.75, -0.2)
	super._ready()


func build_greybox() -> void:
	var g: Node3D = Props.group(self, "House", Vector3.ZERO)
	for s: float in [-1.0, 1.0]:
		Props.block(g, Vector3(s * 0.6, 0.08, -0.65), Vector3(s * 0.54, 0.86, 0.65), "wood_red")
		Props.block(g, Vector3(s * 0.62, 0.0, -0.68), Vector3(s * 0.52, 0.9, -0.58), "paint_cream")
		Props.block(g, Vector3(s * 0.6, 0.08, -0.65), Vector3(s * 0.29, 0.86, -0.6), "wood_red")
	Props.block(g, Vector3(-0.6, 0.08, 0.6), Vector3(0.6, 0.86, 0.65), "wood_red")
	Props.block(g, Vector3(-0.29, 0.72, -0.65), Vector3(0.29, 0.86, -0.6), "wood_red")
	Props.block(g, Vector3(-0.6, 0.02, -0.65), Vector3(0.6, 0.08, 0.65), "planks")
	Props.block(g, Vector3(-0.5, 0.08, -0.5), Vector3(0.5, 0.14, 0.55), "hay")
	Props.block(g, Vector3(-0.33, 0.08, -0.69), Vector3(-0.28, 0.78, -0.64), "paint_cream")
	Props.block(g, Vector3(0.28, 0.08, -0.69), Vector3(0.33, 0.78, -0.64), "paint_cream")
	Props.block(g, Vector3(-0.33, 0.73, -0.69), Vector3(0.33, 0.79, -0.64), "paint_cream")
	Props.gable_roof(g, Vector3(-0.76, 0.86, -0.82), Vector3(0.76, 0.86, 0.74), 0.46, false)
	Props.block(g, Vector3(-0.26, 0.9, -0.88), Vector3(0.26, 1.08, -0.83), "board_wood")
	Props.cyl(g, Vector3(0.95, 0.05, -0.95), 0.17, 0.1, "tin")
	Props.cyl(g, Vector3(0.95, 0.09, -0.95), 0.14, 0.05, "leather")
	Props.cyl(g, Vector3(-0.95, 0.4, -0.7), 0.05, 0.8, "beam")
	TownSign.line(g, "BRUNO", Vector3(0, 0.99, -0.88), 0.095, "paint_cream", "serif", 0.44, 0.008)   # T-605
	Props.settle(g)
	Props.bake(g)


func get_prompt(player: Player) -> String:
	if dog == null:
		return ""
	var key: String = prompt_key(&"interact")
	if dog.owner_pid != player.player_id:
		return "Hold [%s] to call %s to you" % [key, dog.cfg["name"]]
	if dog.level < dog.max_level():
		var n: Dictionary = dog.lv(dog.level + 1)
		return "Hold [%s] for %s's %s: %s [%s]" % [key, dog.cfg["name"], str(n["title"]).to_lower().replace("nachtglas", "Nachtglas"), n["text"], price_str(player, int(n["price"]))]
	return "Hold [%s] to send %s home" % [key, dog.cfg["name"]]


func interact(player: Player) -> void:
	if dog == null:
		return
	var l: int = dog.level
	var pid: int = player.player_id
	if dog.owner_pid == pid:
		if l >= dog.max_level():
			pid = 0
		elif try_purchase(player, StringName("dog_%d" % (l + 1)), int(dog.lv(l + 1)["price"])):
			l += 1
		else:
			return
	dog.apply_state(l, pid)
	Net.mirror(dog, &"apply_state", [l, pid])
