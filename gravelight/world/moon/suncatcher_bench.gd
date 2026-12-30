class_name SuncatcherBench
extends WallBuy
## T-626: the bench at the ice works where the SUNCATCHER is put together from its mirror, its lens and its cell. Once it
## is built every player takes one from it, the first for nothing; after that it sells them, and light for them, as a
## wall does. Local -Z is where one stands.

var found: Array = []
var built: bool = false
var _given: Dictionary = {}         # player id -> true: had the free one (host)
var _slots: Dictionary = {}         # part id -> its node on the bench
var _gun: Node3D


func _init() -> void:
	weapon_id = &"suncatcher"


func build_greybox() -> void:
	var g: Node3D = Props.group(self, "Visual", Vector3.ZERO)
	MoonKit.block(g, Vector3(-1.3, 0.82, -0.36), Vector3(1.3, 0.92, 0.42), "wood")
	MoonKit.block(g, Vector3(-1.3, 0.76, -0.4), Vector3(1.3, 0.82, 0.42), "steel")
	for x: float in [-1.2, 1.2]:
		for z: float in [-0.28, 0.34]:
			MoonKit.block(g, Vector3(x - 0.05, 0, z - 0.05), Vector3(x + 0.05, 0.78, z + 0.05), "steel")
	MoonKit.block(g, Vector3(-1.2, 0.2, -0.24), Vector3(1.2, 0.26, 0.34), "dark")
	MoonKit.block(g, Vector3(-1.3, 0.92, 0.36), Vector3(1.3, 2.0, 0.42), "navy")
	MoonKit.block(g, Vector3(-1.34, 2.0, 0.33), Vector3(1.34, 2.07, 0.45), "orange")
	for i: int in 5:   # tools on the board
		MoonKit.obox(g, Vector3(-1.05 + i * 0.13, 1.72, 0.34), Vector3(0.03, 0.26 + 0.05 * (i % 3), 0.03), "steel" if i % 2 else "orange", Vector3(0, 0, i * 4 - 8))
	for s: float in [-0.36, 0.36]:   # the cradle it lies in
		MoonKit.block(g, Vector3(s - 0.03, 0.92, -0.1), Vector3(s + 0.03, 1.12, 0.16), "copper")
	for i: int in 6:
		MoonKit.ball(g, Vector3(-1.1 + i * 0.09, 0.95, -0.2 + 0.07 * (i % 2)), Vector3.ONE * 0.05, "steel")
	Props.bake(g)
	add_label(self, "SUNCATCHER", Vector3(0.25, 1.74, 0.34), 36, Color(1.0, 0.86, 0.55))
	add_label(self, "a mirror, a lens, a cell", Vector3(0.25, 1.58, 0.34), 20, Color(0.8, 0.85, 0.95))
	var i: int = 0
	for id: String in MoonRing.PLACES:
		var n: Node3D = Node3D.new()
		n.name = "Slot_%s" % id
		n.position = Vector3(0.85 - i * 0.36, 1.2, 0.02)
		n.scale = Vector3.ONE * 0.7
		add_child(n)
		MoonPart.art(n, id)
		n.visible = false
		_slots[id] = n
		i += 1
	_gun = WeaponModels.build(weapon_id, false, &"", {}, true)
	add_child(_gun)
	_gun.basis = Basis(Vector3.UP, PI * 0.5)
	var box: AABB = _gun.transform * WorldArt.local_aabb(_gun)
	_gun.position += Vector3(0, 1.22, 0.02) - box.get_center()
	_gun.visible = false
	var l: OmniLight3D = MoonKit.lamp(self, "BenchLamp", Vector3(0, 2.2, -0.6), Color(1.0, 0.86, 0.62), 2.6, 5.0, &"C_YARD", 60.0)
	l.set_meta("no_dim", true)
	preload("res://gravelight/world/transit_site.gd").solid(self, Vector3(0, 0.5, 0.03), Vector3(2.6, 1.0, 0.8), false)
	interact_offset = Vector3(0, 0.95, -0.1)
	if area != null:
		var cs: CollisionShape3D = area.get_child(0) as CollisionShape3D
		cs.position = interact_offset
		(cs.shape as BoxShape3D).size = Vector3(2.6, 1.6, 1.1)


func show_parts(ids: Array, done: bool) -> void:
	found = ids
	built = done
	for id: String in _slots:
		(_slots[id] as Node3D).visible = found.has(id) and not built
	if _gun != null:
		_gun.visible = built


func price() -> int:
	return 6000


func _free(player: Player) -> bool:
	return built and not _given.has(player.player_id) and player.weapons.find_weapon_base(weapon_id) == null


func _prompt(player: Player) -> String:
	var key: String = prompt_key(&"interact")
	if not built:
		if found.size() < _slots.size():
			var miss: PackedStringArray = []
			for id: String in _slots:
				if not found.has(id):
					miss.append(id)
			return "Somebody never finished this. Missing: %s" % ", ".join(miss)
		return "Hold [%s] to put the Suncatcher together" % key
	if _free(player):
		return "Hold [%s] to take the Suncatcher" % key
	return super._prompt(player)


func can_interact(player: Player) -> bool:
	if not built:
		return found.size() >= _slots.size() and QuestManager.interact_ready(&"sun_bench")
	return _free(player) or super.can_interact(player)


func interact(player: Player) -> void:
	if not Net.is_authority():
		return
	if not built:
		if QuestManager.interact(&"sun_bench", player.player_id):
			show_parts(found, true)
			AudioDirector.play_3d("sun_drink", global_position + Vector3.UP, 2.0)
			Net.sfx_all("sun_drink", global_position + Vector3.UP, 2.0)
		return
	if _free(player):
		_given[player.player_id] = true
		player.weapons.give_weapon(weapon_id)
		GLBus.weapon_acquired.emit(player.player_id, weapon_id, &"wall")
		Net.mirror(self, &"_had", [player.player_id])
		return
	super.interact(player)


func _had(pid: int) -> void:
	_given[pid] = true
