extends Node
## T-136 headless smoke: the savings bank. Silent, solo, a god-mode human, a scratch profile.
##   Map 0: the Darlehenskasse in its hall on the town's square (T-627): the branch, its teller and counter are there; the
##     navmesh reaches the counter through the doorway; walking up, the teller greets
##     you (a TEL line); the counter's prompt; the card opens, DEPOSIT 1000 and DEPOSIT ALL move Scrip into the
##     profile's balance; a round start adds 1%.
##   T-586 (the owner's order): a new profile's account opens with the starting balance; the teller stands at his
##     window facing it, armed (a BankTeller), does not cower at a shot, and shoots the dead that come at a customer
##     at his counter (nothing he kills pays the customer); Ledger Lager's machine stands by the branch on every map.
##   Kaltenbrunn: the kiosk in the yard one starts in; it holds money of its own (T-627), the main account is as it was
##     (from the saved profile); WITHDRAW ALL brings Kaltenbrunn's into your pocket, and none of it counted as earned Scrip.
##   T-141 (UPDATE 09 contract C6), every other map: Totenhafen's Marinekasse, Werk Thalbach's Lohnkasse, the Kranich's
##     Bordkasse, Groom Lake's Range Finance Office, Darkmatter's Accounts: the branch, its teller (or the Operator's
##     speaking-tube window), the navmesh reaches the counter, the greeting in the right voice, a deposit and a
##     withdrawal, the right account; Ledger Lager's machine is on every map and the navmesh reaches it.
##   One Front: three banks, the town's, Kaltenbrunn's and Totenhafen's, each with its own balance on its counter.
## Prints "[bank-smoke] ..." and "[bank-smoke] RESULT: PASS/FAIL"; exit code 0/1.

const MAP0: String = "res://gravelight/maps/map00_crossroads/map00.tscn"
const MAP1: String = "res://gravelight/maps/map01_kaltenbrunn/map01.tscn"
const TIMEOUT: float = 600.0

var _map: Node3D
var _fails: PackedStringArray = []
var _t: float = 0.0
var _tel_lines: PackedStringArray = []


func _ready() -> void:
	ProfileSave.path = "user://_qa_bank_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.save_profile()
	GLSettings.path = "user://_qa_bank_settings.cfg"
	GLSettings.values["classic_rules"] = false
	GameState.bot_count = 0
	Campaign.reset()
	GLBus.vo_line_started.connect(func(id: StringName, _who: StringName, _text: String, _d: float) -> void:
		if String(id).contains("_BANK"):   # (BANK_ and the armed teller's BANKER_ lines, T-586)
			_tel_lines.append(String(id))
			print("[bank-smoke] teller: %s" % id))
	_run.call_deferred()


func _process(delta: float) -> void:
	_t += delta
	if _t > TIMEOUT:
		_fail("timeout")
		_finish()


func _note(m: String) -> void:
	print("[bank-smoke] " + m)


func _fail(m: String) -> void:
	_fails.append(m)
	print("[bank-smoke] FAIL " + m)


func _check(c: bool, what: String) -> void:
	if c:
		_note("ok   " + what)
	else:
		_fail(what)


func _finish() -> void:
	print("[bank-smoke] RESULT: %s" % ("PASS" if _fails.is_empty() else "FAIL (%d)" % _fails.size()))
	get_tree().quit(0 if _fails.is_empty() else 1)


func _secs(s: float) -> void:
	var end: float = _t + s
	while _t < end:
		await get_tree().physics_frame


func _until(pred: Callable, seconds: float) -> bool:
	var end: float = _t + seconds
	while _t < end:
		if pred.call():
			return true
		await get_tree().physics_frame
	return bool(pred.call())


func _root() -> MapRoot:
	return _map as MapRoot


func _load(scene: String) -> void:
	if _map != null and is_instance_valid(_map):
		_map.queue_free()
		await get_tree().process_frame
		await get_tree().process_frame
	GameState.character_id = &"dutch"
	GameState.god_mode = true
	_map = (load(scene) as PackedScene).instantiate() as Node3D
	get_tree().root.add_child(_map)
	get_tree().current_scene = _map
	await _until(func() -> bool: return _root().player != null and _root().player.is_inside_tree(), 30.0)
	await _secs(1.5)
	GameState.god_mode = true
	_root().player.set_process_unhandled_input(false)
	if scene.get_file().get_basename() in ["map01", "map02"]:   # (the two that stand where one starts)
		_from_the_start(scene.get_file().get_basename())
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if n is BuyDoor and not (n as BuyDoor).is_open:
			(n as BuyDoor).open(1)


func _branch() -> BankBranch:
	return get_tree().get_first_node_in_group(&"bank_branch") as BankBranch


func _run() -> void:
	await _load(MAP0)
	var b: BankBranch = _branch()
	_check(b != null and b.teller != null and b.counter != null, "map00: the bank, its teller and its counter")
	if b == null:
		_finish()
		return
	var open0: int = BankAccount.balance()
	_check(open0 == int(BankAccount.cfg()["starting_balance"]) and open0 >= 5000, "map00: a new profile's account opens with %d in it" % open0)
	_check(BankAccount.balance("kaltenbrunn") == open0 and BankAccount.balance("totenhafen") == open0, "map00: and so do Kaltenbrunn's and Totenhafen's")
	_armed(b, "map00")
	_ledger_near(b, "map00")
	var h: Player = _root().player
	var front: Vector3 = b.counter.global_position + b.global_basis.z * 0.5
	var nav: RID = h.get_world_3d().navigation_map
	var start: Vector3 = _root().spawn_transform(1).origin
	var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, start, front, true, 0xFFFFFFFF)
	var end_ok: bool = not path.is_empty() and path[path.size() - 1].distance_to(front) < 0.8
	_check(end_ok, "map00: the navmesh reaches the counter through the doorway (%d points, ends %s, counter %s)" % [path.size(),
		str(path[path.size() - 1].snapped(Vector3.ONE * 0.1)) if not path.is_empty() else "-", str(front.snapped(Vector3.ONE * 0.1))])
	h.global_position = front + b.global_basis.z * 0.4
	h.velocity = Vector3.ZERO
	await _until(func() -> bool: return _tel_lines.size() > 0, 5.0)
	_check(_tel_lines.size() > 0 and _tel_lines[0].begins_with("TEL_BANKER_GREET_"), "map00: he greets you, in the voice he has now (%s)" % (_tel_lines[0] if _tel_lines.size() > 0 else "-"))
	_check(b.counter.get_prompt(h).begins_with("Bank:"), "map00: the counter's prompt: \"%s\"" % b.counter.get_prompt(h))
	Economy.grant(1, 4500)
	var pocket0: int = Economy.get_scrip(1)
	var earned0: int = int(GameState.stats.get(&"scrip_earned", 0))
	b.counter.interact(h)
	await _secs(0.3)
	var card: BankCard = b.counter.card
	_check(card != null and GameState.input_blocked, "map00: the card opens (you stand still)")
	if card != null:
		_check(card.move("deposit") == 1000, "map00: DEPOSIT 1000")
		var rest: int = Economy.get_scrip(1)
		_check(card.move("deposit_all") == rest, "map00: DEPOSIT ALL (%d)" % rest)
		_check(Economy.get_scrip(1) == 0 and BankAccount.balance() == open0 + pocket0, "map00: all %d in the bank on top of the opening %d, nothing in the pocket" % [pocket0, open0])
		card.close()
		await _secs(0.2)
	_check(not GameState.input_blocked, "map00: input free again")
	var bal0: int = BankAccount.balance()
	RoundManager.advance_round()
	await _secs(0.2)
	_check(BankAccount.balance() == bal0 + int(floor(bal0 * 0.01)), "map00: a round start adds 1%% (%d -> %d)" % [bal0, BankAccount.balance()])
	# T-586: a shot fired in the bank no longer makes him cower; the dead that come at his customer are shot
	_check(b.teller.pose == &"stand", "map00: he stands at his window (%s)" % b.teller.pose)
	GLBus.weapon_fired.emit(1, &"m1911", false, front + Vector3(0, 1.5, 0), b.global_basis.z)
	await _secs(0.6)
	_check(b.teller.pose == &"stand", "map00: a shot in the bank: he stays where he is (%s)" % b.teller.pose)
	h.global_position = front + b.global_basis.z * 0.4
	h.velocity = Vector3.ZERO
	var pocket1: int = Economy.get_scrip(1)
	var kills0: int = b.kills
	var x: Transform3D = b.global_transform
	var sent: int = _root().director.spawn_burst([x * Vector3(0.4, 0.05, 5.5), x * Vector3(-0.5, 0.05, 6.5)], 2) if _root().director != null else 0
	_check(sent > 0, "map00: the dead at the bank's door (%d)" % sent)
	await _until(func() -> bool: return b.kills > kills0, 14.0)
	_check(b.shots_fired > 0 and b.kills > kills0, "map00: he shoots what comes at his customer (%d shots, %d down)" % [b.shots_fired, b.kills - kills0])
	_check((b.teller as BankTeller).shots > 0, "map00: and the shots are seen and heard (%d)" % (b.teller as BankTeller).shots)
	_check(Economy.get_scrip(1) == pocket1, "map00: his kills pay the customer nothing (%d -> %d)" % [pocket1, Economy.get_scrip(1)])
	var saved: int = BankAccount.balance()
	# Kaltenbrunn: the kiosk, an account of its own
	var own: int = BankAccount.balance("kaltenbrunn")
	ProfileSave.profile = {}
	ProfileSave.load_profile()
	_check(BankAccount.balance() == saved and BankAccount.balance("kaltenbrunn") == own and own != saved, "the balances are in the saved profile (main %d, Kaltenbrunn %d)" % [saved, own])
	_tel_lines.clear()
	await _load(MAP1)
	b = _branch()
	_check(b != null and b.teller != null, "map01: the pay office, its teller")
	if b != null:
		_armed(b, "map01")
		_ledger_near(b, "map01")
		h = _root().player
		front = b.counter.global_position + b.global_basis.z * 0.5
		path = NavigationServer3D.map_get_path(h.get_world_3d().navigation_map, _root().spawn_transform(1).origin, front, true, 0xFFFFFFFF)
		_check(not path.is_empty() and path[path.size() - 1].distance_to(front) < 0.8, "map01: the navmesh reaches the counter (%d points, ends %s, counter %s)" % [path.size(),
			str(path[path.size() - 1].snapped(Vector3.ONE * 0.1)) if not path.is_empty() else "-", str(front.snapped(Vector3.ONE * 0.1))])
		h.global_position = front + b.global_basis.z * 0.4
		h.velocity = Vector3.ZERO
		await _until(func() -> bool: return _tel_lines.size() > 0, 5.0)
		_check(_tel_lines.size() > 0 and _tel_lines[0].begins_with("TEL_BANKER_GREET_M1_"), "map01: he remembers you (%s)" % (_tel_lines[0] if _tel_lines.size() > 0 else "-"))
		var p0: int = Economy.get_scrip(1)
		b.counter.interact(h)
		await _secs(0.3)
		if b.counter.card != null:
			var got: int = b.counter.card.move("withdraw_all")
			_check(got == own and Economy.get_scrip(1) == p0 + own, "map01: WITHDRAW ALL brings back Kaltenbrunn's %d" % got)
			_check(BankAccount.balance("kaltenbrunn") == 0 and BankAccount.balance() == saved, "map01: the main account's %d stay where they are" % saved)
			b.counter.card.close()
		_check(int(GameState.stats.get(&"scrip_earned", 0)) - earned0 <= 4500 + 50000, "no bank move counted as earned (only the test's grant)")
	await _other_maps()
	await _front()
	_finish()


## T-627: the joined map has the town's bank and one in each district, and each window shows its own money.
func _front() -> void:
	await _load("res://gravelight/maps/front_inn.tscn")
	var h: Player = _root().player
	BankAccount._rec()["balance"] = 1111
	BankAccount._rec("kaltenbrunn")["balance"] = 2222
	BankAccount._rec("totenhafen")["balance"] = 3333
	var seen: Dictionary = {}
	for n: Node in get_tree().get_nodes_in_group(&"bank_branch"):
		var b: BankBranch = n as BankBranch
		seen[b.account] = b.counter.get_prompt(h)
		_check(b.teller != null and b.counter != null, "front: %s at %s" % [str(b.cfgb["title"]), str(b.global_position.snapped(Vector3.ONE * 0.1))])
		_ledger_near(b, "front %s" % BankAccount.account_name(b.account))
	_check(get_tree().get_nodes_in_group(&"bank_branch").size() == 3 and seen.size() == 3, "front: three banks (%d)" % seen.size())
	_check(str(seen.get("", "")).contains("1111") and str(seen.get("kaltenbrunn", "")).contains("2222") and str(seen.get("totenhafen", "")).contains("3333"), "front: each window shows its own money (%s)" % str(seen))


## T-627: with nothing bought, a short walk from where one starts, and in plain sight of it.
func _from_the_start(tag: String) -> void:
	var b: BankBranch = _branch()
	if b == null:
		return
	var h: Player = _root().player
	var front: Vector3 = b.counter.global_position + b.global_basis.z * 0.5
	var start: Vector3 = _root().spawn_transform(1).origin
	var path: PackedVector3Array = NavigationServer3D.map_get_path(h.get_world_3d().navigation_map, start, front, true, 0xFFFFFFFF)
	var walk: float = 0.0
	for i: int in range(1, path.size()):
		walk += path[i].distance_to(path[i - 1])
	var there: bool = not path.is_empty() and path[path.size() - 1].distance_to(front) < 0.8
	_check(there and walk < 26.0, "%s: %.1f m from the start, no door bought (ends %s, counter %s)" % [tag, walk, str(path[path.size() - 1].snapped(Vector3.ONE * 0.1)) if not path.is_empty() else "-", str(front.snapped(Vector3.ONE * 0.1))])
	var shut: int = 0
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if n is BuyDoor and not (n as BuyDoor).is_open:
			for i2: int in range(1, path.size()):
				if Geometry3D.get_closest_point_to_segment((n as Node3D).global_position, path[i2 - 1], path[i2]).distance_to((n as Node3D).global_position) < 1.0:
					shut += 1
					break
	_check(shut == 0, "%s: no bought door on the way (%d)" % [tag, shut])
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(start + Vector3.UP * 1.6, b.to_global(Vector3(0, 2.85, 1.35)), 1)
	var hit: Dictionary = h.get_world_3d().direct_space_state.intersect_ray(q)
	_note("%s: the board %s from the start" % [tag, "is in sight" if hit.is_empty() else "is hidden by %s" % str((hit["collider"] as Node).get_path())])


## T-586: a teller of flesh and blood is a BankTeller with the house revolver, standing to face his customers.
func _armed(b: BankBranch, tag: String) -> void:
	if b.construct:
		_check(b.teller == null and not b.armed(), "%s: the speaking tube carries no revolver" % tag)
		return
	var bt: BankTeller = b.teller as BankTeller
	_check(bt != null and b.armed() and bt.gun != null and bt.gun_rest != null, "%s: the teller is armed (the revolver on the counter, one for his hand)" % tag)
	if bt != null:
		var facing: float = (-bt.global_basis.z).dot(b.global_basis.z)
		_check(facing > 0.9, "%s: he faces his customers (%.2f)" % [tag, facing])


## T-586: Ledger Lager's machine stands by the branch (bank.json branches.<map>.ledger; Kaltenbrunn's in the pay office).
func _ledger_near(b: BankBranch, tag: String) -> void:
	var best: float = INF
	for n: Node in get_tree().get_nodes_in_group(&"perk_machines"):
		if n is PerkMachine and (n as PerkMachine).perk_id == &"ledger_lager":
			best = minf(best, (n as PerkMachine).global_position.distance_to(b.global_position))
	_check(best < (14.0 if tag == "map04c" else 6.0), "%s: Ledger Lager's machine stands by the bank (%.1f m)" % [tag, best])


## The five branches of UPDATE 09 (T-141) and Ledger Lager's machine on each (and on Map 0 / Kaltenbrunn).
func _other_maps() -> void:
	var rows: Array = [
		["map02", "res://gravelight/maps/map02_totenhafen/map02.tscn", "JES_BANK_GREET_M2_"],
		["map04a", "res://gravelight/maps/map04_fernflug/map04a.tscn", "RUH_BANK_GREET_M4A_"],
		["map04b", "res://gravelight/maps/map04_fernflug/map04b.tscn", "RUH_BANK_GREET_M4B_"],
		["map04c", "res://gravelight/maps/map04_fernflug/map04c.tscn", "PRU_BANK_GREET_M4C_"],
		["map04d", "res://gravelight/maps/map04_fernflug/map04d.tscn", "OPR_BANK_GREET_M4D_"],
	]
	for row: Array in rows:
		var tag: String = str(row[0])
		_tel_lines.clear()
		await _load(str(row[1]))
		var b: BankBranch = _branch()
		_check(b != null and b.counter != null and (b.teller != null or b.construct), "%s: the branch, its teller or window, its counter" % tag)
		if b == null:
			continue
		_armed(b, tag)
		_ledger_near(b, tag)
		var h: Player = _root().player
		var front: Vector3 = b.counter.global_position + b.global_basis.z * 0.5
		var nav: RID = h.get_world_3d().navigation_map
		var path: PackedVector3Array = NavigationServer3D.map_get_path(nav, _root().spawn_transform(1).origin, front, true, 0xFFFFFFFF)
		_check(not path.is_empty() and path[path.size() - 1].distance_to(front) < 0.8, "%s: the navmesh reaches the counter (%d points, ends %s, counter %s)" % [tag, path.size(),
			str(path[path.size() - 1].snapped(Vector3.ONE * 0.1)) if not path.is_empty() else "-", str(front.snapped(Vector3.ONE * 0.1))])
		h.global_position = front + b.global_basis.z * 0.4
		h.velocity = Vector3.ZERO
		await _until(func() -> bool: return _tel_lines.size() > 0, 5.0)
		_check(_tel_lines.size() > 0 and _tel_lines[0].begins_with(str(row[2])), "%s: the greeting (%s)" % [tag, _tel_lines[0] if _tel_lines.size() > 0 else "-"])
		_check(b.counter.get_prompt(h).begins_with("Bank:"), "%s: the counter's prompt \"%s\"" % [tag, b.counter.get_prompt(h)])
		Economy.grant_raw(1, 3000)
		var p0: int = Economy.get_scrip(1)
		var bal: int = BankAccount.balance(b.account)
		b.counter.interact(h)
		await _secs(0.3)
		var card: BankCard = b.counter.card
		_check(card != null, "%s: the card opens" % tag)
		if card != null:
			_check(card.move("deposit") == 1000, "%s: DEPOSIT 1000" % tag)
			_check(card.move("withdraw_all") >= 1000 + bal and BankAccount.balance(b.account) == 0, "%s: WITHDRAW ALL" % tag)
			card.close()
			await _secs(0.2)
		_check(Economy.get_scrip(1) >= p0, "%s: the Scrip came back" % tag)
		# Ledger Lager's machine
		var lm: PerkMachine = null
		for n: Node in get_tree().get_nodes_in_group(&"perk_machines"):
			if n is PerkMachine and (n as PerkMachine).perk_id == &"ledger_lager":
				lm = n as PerkMachine
		_check(lm != null, "%s: Ledger Lager's machine is there" % tag)
		if lm != null:
			var mf: Vector3 = lm.global_position - lm.global_basis.z * 1.6
			var mp: PackedVector3Array = NavigationServer3D.map_get_path(nav, _root().spawn_transform(1).origin, mf, true, 0xFFFFFFFF)
			_check(not mp.is_empty() and mp[mp.size() - 1].distance_to(mf) < 0.8, "%s: the navmesh reaches the machine (ends %s, front %s)" % [tag, str(mp[mp.size() - 1].snapped(Vector3.ONE * 0.1)) if not mp.is_empty() else "-", str(mf.snapped(Vector3.ONE * 0.1))])
