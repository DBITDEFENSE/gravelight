class_name DogPet
extends Interactable
## T-644: a hand on Bruno's head. Anyone may; his master also reads here how to ask him for a trick.

var dog: FarmDog


func _ready() -> void:
	interact_size = Vector3(0.7, 0.8, 1.1)
	interact_offset = Vector3(0, 0.45, -0.15)
	super._ready()


func build_greybox() -> void:
	pass


func get_prompt(player: Player) -> String:
	if dog == null or dog.trick != "" or dog.state == FarmDog.S.HUNT or dog.owner_pid <= 0:
		return ""
	var pet: String = "Hold [%s] to pet %s" % [prompt_key(&"interact"), dog.cfg["name"]]
	return pet + "  ·  hold [%s] for a trick" % prompt_key(&"gesture_wheel") if dog.owner_pid == player.player_id else pet


func hold_time(_player: Player) -> float:
	return 0.25


func interact(_player: Player) -> void:
	dog.petted()
	Net.mirror(dog, &"petted", [])
