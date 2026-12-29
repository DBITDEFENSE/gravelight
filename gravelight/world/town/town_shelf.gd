class_name TownShelf
extends Interactable
## T-603: what the town behind the Inn sells: a power-up off the general store's shelf, or a pull on the town hall's
## bell (every zombie on the map stands stunned). Each once a round, for the squad.

var row: Dictionary = {}
var used_round: int = -1
var _swing: float = 9.0
var bell: Node3D


func _ready() -> void:
	if interact_size == Vector3(1.2, 1.6, 0.6):
		interact_size = Vector3(1.1, 1.3, 1.2)
	super._ready()


func price() -> int:
	var c: Dictionary = InnTown.table()
	return int(row.get("price", 1000)) + int(c.get("price_step", 500)) * int(RoundManager.current_round / int(c.get("round_step", 5)))


func get_prompt(player: Player) -> String:
	if used_round == RoundManager.current_round:
		return "Sold out until the next round" if row.has("powerup") else "The bell is still humming"
	return "Hold [%s]: %s [%s]" % [prompt_key(&"interact"), row.get("label", "Ring the town bell: the dead stop where they stand"), price_str(player, price())]


func can_interact(_player: Player) -> bool:
	return used_round != RoundManager.current_round


func interact(player: Player) -> void:
	if used_round == RoundManager.current_round or not try_purchase(player, StringName(String(name).to_lower()), price()):
		return
	_net_used(RoundManager.current_round)
	Net.mirror(self, &"_net_used", [RoundManager.current_round])
	if row.has("powerup"):
		PowerupManager.spawn(StringName(str(row["powerup"])), global_position * Vector3(1, 0, 1) + global_basis * Vector3(0, 0.3, -1.3))
		return
	for z: Zombie in (get_tree().get_first_node_in_group(&"director") as ZombieDirector).active_zombies():
		if not z.apply_freeze(float(row.get("stun_s", 6.0))):
			z.force_stagger()


func _net_used(r: int) -> void:
	used_round = r
	if not row.has("powerup"):
		_swing = 0.0
		for i: int in 3:
			get_tree().create_timer(0.9 * float(i)).timeout.connect(func() -> void: AudioDirector.play_3d("bell_toll", global_position + Vector3.UP * 9.0, 4.0))


func _process(delta: float) -> void:
	if bell != null and _swing < 6.0:
		_swing += delta
		bell.rotation.x = 0.55 * sin(_swing * 6.0) * exp(-_swing * 0.6)
