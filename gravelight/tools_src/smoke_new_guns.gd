extends Node
## T-628: the eight new guns in a real Map 0 match, played with the real keys: each is given, raised, fired (a round
## gone, its own shot heard), emptied, reloaded to a full magazine, and the same for the Crucible one; the ones for sale
## on Map 0 are bought off their walls; the bazooka's rocket goes off where it lands.
##   godot --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_new_guns.tscn

const MAP0: String = "res://gravelight/maps/map00_crossroads/map00.tscn"
const GUNS: Array[StringName] = [&"schnellfeuer", &"auto5", &"drilling", &"owen", &"grease_gun", &"svt40", &"dp28", &"bazooka"]

var _map: Node3D
var _p: Player
var _fails: PackedStringArray = []
var _shots: int = 0
var _bangs: Array = []


func _ready() -> void:
	ProfileSave.path = "user://_qa_new_guns_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_new_guns_settings.cfg"
	Campaign.reset()
	GameState.bot_count = 0
	_run.call_deferred()


func _check(cond: bool, what: String) -> void:
	print("[new_guns] %-100s %s" % [what, "ok" if cond else "FAIL"])
	if not cond:
		_fails.append(what)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _until(pred: Callable, frames: int) -> bool:
	for i: int in frames:
		if pred.call():
			return true
		await get_tree().physics_frame
	return pred.call()


func _run() -> void:
	_map = (load(MAP0) as PackedScene).instantiate() as Node3D
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	await _until(func() -> bool: return (_map as MapRoot).player != null, 900)
	_p = (_map as MapRoot).player
	var op: InnOpening = _map.find_child("InnOpening", true, false) as InnOpening
	if op != null:
		op.cancel()
	GameState.god_mode = true
	RoundManager.set_hold(&"smoke_new_guns", true)
	(_map as MapRoot).director.set_physics_process(false)
	(_map as MapRoot).director.kill_all(true)
	_p.set_process_unhandled_input(false)
	GLBus.weapon_fired.connect(func(_pl: int, _id: StringName, _up: bool, _o: Vector3, _d: Vector3) -> void: _shots += 1)
	GLBus.explosion.connect(func(at: Vector3, _r: float) -> void: _bangs.append(at))
	await _frames(60)
	# out in the open, facing down the meadow
	_p.global_position = Vector3(8.0, 0.4, 70.0)
	_p.rotation.y = PI
	await _frames(30)
	for id: StringName in GUNS:
		await _gun(id)
		await _gun(StringName(str(id) + "_up"))
	await _buy()
	print("[new_guns] RESULT %s (%d failed)" % ["PASS" if _fails.is_empty() else "FAIL", _fails.size()])
	for f: String in _fails:
		print("[new_guns]   - " + f)
	get_tree().quit(0 if _fails.is_empty() else 1)


func _gun(id: StringName) -> void:
	var h: WeaponHolder = _p.weapons
	var w: WeaponInstance = WeaponInstance.create(id)
	h._cancel_reload()
	h.slots = [w]
	h.current_index = 0
	h._rebuild_gun()
	h._swap_t = 0.0
	h._fire_cd = 0.0
	_p.rotation.y = PI   # (the kick of the guns before it is not in its aim: at the snow, some twenty metres out)
	_p.set_look_pitch(-0.08)
	await _frames(4)
	var full: int = w.mag
	var before: int = _shots
	var bangs: int = _bangs.size()
	Input.action_press(&"fire")
	await _frames(2)
	Input.action_release(&"fire")
	await _frames(3)
	_check(_shots > before and w.mag < full, "%s fires (%d of %d left)" % [id, w.mag, full])
	if str(w.data["class"]) == "launcher":
		var went: bool = await _until(func() -> bool: return _bangs.size() > bangs, 600)
		_check(went, "%s: the rocket goes off%s" % [id, (" %.0f m out" % (_bangs[-1] as Vector3).distance_to(_p.global_position)) if went else ""])
	w.mag = 0
	var spare: int = w.reserve
	h._fire_cd = 0.0
	await _frames(30)
	h.start_reload()
	var done: bool = await _until(func() -> bool: return w.mag >= full and not h.is_reloading(), 1500)
	_check(done, "%s reloads from empty (%d in it, reserve %d -> %d)" % [id, w.mag, spare, w.reserve])
	_check(w.reserve <= spare - full or w.reserve == spare - w.mag, "... out of the reserve")
	await _frames(4)


## Off the wall, for Scrip: every new gun's board on Map 0.
func _buy() -> void:
	var seen: Dictionary = {}
	for n: Node in _map.find_children("*", "WallBuy", true, false):
		var wb: WallBuy = n as WallBuy
		if not GUNS.has(wb.weapon_id):
			continue
		seen[wb.weapon_id] = true
		_p.weapons.slots = [WeaponInstance.create(&"m1911"), WeaponInstance.create(&"mp40")]
		_p.weapons.current_index = 1
		_p.weapons._rebuild_gun()
		Economy.award(_p.player_id, 20000)
		_p.global_position = wb.global_position - wb.global_basis.z * 1.2 - Vector3.UP * 1.4
		await _frames(4)
		var purse: int = Economy.get_scrip(_p.player_id)
		wb.interact(_p)
		await _frames(4)
		_check(_p.weapons.find_weapon(wb.weapon_id) != null and Economy.get_scrip(_p.player_id) < purse, "%s bought off the wall at %s for %d" % [wb.weapon_id, str(wb.global_position.snapped(Vector3.ONE * 0.1)), purse - Economy.get_scrip(_p.player_id)])
	for id: StringName in [&"schnellfeuer", &"bazooka", &"owen", &"svt40", &"auto5"]:
		_check(seen.has(id), "%s is on a wall of Map 0" % id)
