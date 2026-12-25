extends RefCounted
## One cumulative snapshot per human seat. Bot stints never own a row.
const COUNTERS := ["r","s","k","hs","ml","ex","ht","dd","dn","rv","de","se","ss","do","pk","cr","cu","bd"]
const TABLES := ["e","w","b","q"]
var _rows := {}
var _key := ""
var _ready := false
var _down := {}
var _void := {}
var _limits: Dictionary


static func limits() -> Dictionary:
	return GLData.load_json("res://data/gravelight/stat_limits.json")


static func count(value: Variant) -> int:
	if not (value is int or value is float) or not is_finite(float(value)):
		return 0
	return maxi(0, int(value))


static func sanitized(raw: Dictionary, cfg: Dictionary) -> Dictionary:
	var out := {"v":1, "pid":count(raw.get("pid")), "mk":str(raw.get("mk","")), "sus":[]}
	for field: String in COUNTERS:
		out[field] = count(raw.get(field))
	if out.s > cfg.match_max_s:
		out.s = int(cfg.match_max_s)
		out.sus.append("s")
	if out.r > 1 + floori(float(out.s) / cfg.round_floor_s):
		out.sus.append("r")
		out.r = 1 + floori(float(out.s) / cfg.round_floor_s)
	var minutes := maxi(1, ceili(float(out.s)/60.0))
	for field: String in cfg.per_minute:
		if out.has(field):
			var maximum := minutes * int(cfg.per_minute[field])
			if int(out[field]) > maximum:
				out.sus.append(field)
				out[field] = maximum
	for key: String in ["hs","ml","ex"]:
		if out[key] > out.k:
			out[key] = out.k
			out.sus.append(key)
	out.ex = mini(out.ex, out.k-out.ml)
	out.de = mini(out.de, out.r+1)
	for field: String in TABLES:
		var items := {}
		out[field] = items
		if not raw.get(field) is Dictionary:
			continue
		var left: int = out.k
		for key: Variant in raw[field]:
			if items.size() >= int(cfg.tables_max):
				out.sus.append(field)
				break
			if not (key is String or key is StringName) or str(key).length() > 64:
				continue
			var v: Variant = raw[field][key]
			if field == "e":
				items[str(key)] = mini(count(v),left)
				left -= int(items[str(key)])
			elif v is Array and field == "q" and v.size() == 4:
				items[str(key)] = [count(v[0]),mini(count(v[1]),1),mini(count(v[2]),out.s),int(bool(v[3]))]
			elif v is Array and field != "q" and v.size() == 2:
				var n := mini(count(v[0]),left)
				items[str(key)] = [n,mini(count(v[1]),n)]
				left -= n
	if raw.get("sus") is Array:
		for reason in raw.sus:
			if reason is String and reason.length() <= 32 and out.sus.size() < int(cfg.tables_max) and not out.sus.has(reason):
				out.sus.append(reason)
	return out


static func trim(raw: Dictionary, cfg: Dictionary) -> Dictionary:
	var out := sanitized(raw,cfg)
	for field: String in ["e","w","b","q"]:
		if var_to_bytes(out).size() <= int(cfg.row_max_bytes):
			break
		out[field] = {}
		if not out.sus.has("bytes"):
			out.sus.append("bytes")
	return out


static func _combine(a: Dictionary, b: Dictionary, subtract: bool) -> Dictionary:
	var out := {}
	for key: String in COUNTERS:
		var n := count(a.get(key))
		var m := count(b.get(key))
		out[key] = maxi(0,n-m) if subtract else maxi(n,m)
	for key: String in TABLES:
		var first: Dictionary = a.get(key,{})
		var second: Dictionary = b.get(key,{})
		var keys := first.duplicate()
		if not subtract:
			keys.merge(second)
		var table := {}
		for id in keys:
			var value: Variant = keys[id]
			if value is Array:
				var result := []
				for i in value.size():
					var n := count(first[id][i]) if first.has(id) else 0
					var m := count(second[id][i]) if second.has(id) else 0
					result.append(maxi(0,n-m) if subtract else maxi(n,m))
				table[id] = result
			else:
				var n := count(first.get(id))
				var m := count(second.get(id))
				table[id] = maxi(0,n-m) if subtract else maxi(n,m)
		out[key] = table
	out.sus = (a.get("sus",[]) as Array).duplicate()
	for reason in b.get("sus",[]):
		if not out.sus.has(reason):
			out.sus.append(reason)
	for key: String in ["v","pid","mk"]:
		out[key] = a.get(key,b.get(key))
	return out


static func merge_max(a: Dictionary,b: Dictionary) -> Dictionary:
	return _combine(a,b,false)


static func diff(a: Dictionary,base: Dictionary) -> Dictionary:
	return _combine(a,base,true)


func begin(key: String) -> void:
	_rows.clear()
	_down.clear()
	_void.clear()
	_key = key
	if _ready:
		return
	_ready = true
	_limits = limits()
	GLBus.enemy_killed.connect(_kill)
	GLBus.enemy_damaged.connect(_damage)
	GLBus.player_downed.connect(_downed)
	GLBus.player_revived.connect(_revived)
	GLBus.scrip_changed.connect(func(pid: int, _total: int, delta: int): add(pid,"se",delta))
	GLBus.purchase_made.connect(func(pid: int, _id: StringName, cost: int): add(pid,"ss",cost))
	GLBus.board_repaired.connect(func(_id: StringName, pid: int): add(pid,"bd"))
	GLBus.door_opened.connect(func(_id: StringName, pid: int): add(pid,"do"))
	GLBus.perk_bought.connect(func(pid: int, _id: StringName): add(pid,"pk"))
	GLBus.weapon_upgraded.connect(func(pid: int, _id: StringName): add(pid,"cu"))
	GLBus.crate_opened.connect(func(pid: int): add(pid,"cr"))
	GLBus.quest_step_completed.connect(func(q: StringName, _s: StringName): _quest(q,false))
	GLBus.quest_completed.connect(func(q: StringName): _quest(q,true))
	GLBus.round_ended.connect(func(_r: int): flush_all())


func tracking() -> bool:
	return Net.is_authority() and ProfileSave.cur_match.get("active",false) and ProfileSave.cur_match.get("key","") == _key


func row(pid: int) -> Dictionary:
	if not tracking() or pid not in GameState.player_ids or GameState.is_bot(pid) or Net.is_bot_pid(pid):
		return {}
	if not _rows.has(pid):
		_rows[pid] = sanitized({"pid":pid,"mk":_key},_limits)
	var data: Dictionary = _rows[pid]
	data.s = maxi(data.s, int(GameState.elapsed_seconds()))
	data.r = maxi(data.r, ProfileSave.match_round())
	return data


func reset_row(pid: int) -> void:
	_rows.erase(pid)
	_down.erase(pid)


func add(pid: int, field: String, amount := 1) -> void:
	if amount <= 0:
		return
	var data := row(pid)
	if not data.is_empty():
		data[field] += amount


func _damage(_enemy: StringName, _limb: StringName, amount: float, pid: int) -> void:
	if is_finite(amount):
		add(pid,"dd",mini(roundi(amount),int(_limits.per_event.dd)))


func _downed(pid: int) -> void:
	add(pid,"dn")
	if tracking():
		_down[pid] = true


func _revived(pid: int, by: int) -> void:
	_down.erase(pid)
	add(by,"rv")


func _kill(enemy: StringName, limb: StringName, weapon: StringName, pid: int) -> void:
	var data := row(pid)
	if data.is_empty():
		return
	var head := int(limb == &"head")
	data.k += 1
	data.hs += head
	data.e[String(enemy)] = int(data.e.get(String(enemy),0)) + 1
	var player := JetHub.player_by_id(ProfileSave.get_tree(),pid)
	var id := "other"
	if player != null and player.weapons != null:
		var gun := player.weapons.find_weapon(weapon)
		if gun != null:
			id = String(gun.base_id())
		elif weapon == player.weapons.melee_id or weapon == &"takedown":
			id = String(weapon)
			data.ml += 1
		elif weapon == &"frag":
			id = "frag"
			data.ex += 1
	var pair: Array = data.w.get(id,[0,0])
	data.w[id] = [int(pair[0])+1,int(pair[1])+head]


func _quest(q: StringName, done: bool) -> void:
	if not tracking():
		return
	for pid in GameState.player_ids:
		var data := row(pid)
		if data.is_empty():
			continue
		var item: Array = data.q.get(String(q),[0,0,0,0])
		if done:
			item[1] = 1
			item[2] = data.s
		else:
			item[0] += 1
		item[3] = int(_void.has(q))
		data.q[String(q)] = item


func skip_quest(q: StringName) -> void:
	_void[q] = true


func rows() -> Dictionary:
	var result := {}
	if tracking():
		for pid in GameState.player_ids:
			var data := row(pid)
			if not data.is_empty():
				result[pid] = trim(data,_limits)
	return result


func flush_all() -> void:
	if not tracking():
		return
	var snapshots := rows()
	for pid in snapshots:
		if pid == ProfileSave.local_id():
			ProfileSave.cur_match.row = snapshots[pid]
		elif Net.is_host():
			Net.send_ledger_row(pid,snapshots[pid])


func on_game_over() -> void:
	for pid in _down:
		add(pid,"de")
	_down.clear()
	flush_all()
