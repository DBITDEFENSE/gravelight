class_name BossParade
extends Node
## A boss every round past the fifth (data/gravelight/bosses/parade.json; host / solo). It listens to the round start
## after every other boss event of the map: a round one of them holds is theirs. Otherwise the parade picks: its own
## order first, then a deck dealt from the match seed with a twist on each boss. The map's own encounters (the Cousins'
## round, DER KOLOSS) are started; the others come alone, near the squad, with a title card and a bar. The round
## waits for them (they count as alive); `failsafe_s` later one that is still up leaves.

const CONFIG: String = "res://data/gravelight/bosses/parade.json"
const NearSpawn := preload("res://gravelight/enemies/near_spawn.gd")

var cfg: Dictionary = {}
var map: Node
var director: ZombieDirector
var id: String = ""
var twist: Dictionary = {}
var up: Array = []                # [boss, key]
var hud: BossHud
var rounds: Dictionary = {}       # round -> the boss that came (tests, the town hall's board)
var kills: int = 0
var t: float = 0.0
var at_spot: Vector3 = Vector3.INF   # where the next one has to stand (the Ring's king); INF: near the squad
var _due: float = -1.0
var _tries: int = 0
var _paid: bool = false


static func table() -> Dictionary:
	return GLData.load_json(CONFIG)


## Which boss round `r` gets: [id, twist {} on its first visit]. `ok`: the ids this map and these settings allow.
static func pick(r: int, seed_v: int, c: Dictionary, ok: PackedStringArray) -> Array:
	var first: int = int(c.get("from_round", 6))
	if r < first or ok.is_empty():
		return ["", {}]
	var line: PackedStringArray = []
	for b: Variant in c.get("first", []):
		if ok.has(str(b)):
			line.append(str(b))
	var i: int = r - first
	if i < line.size():
		return [line[i], {}]
	i -= line.size()
	var n: int = ok.size()
	var last: String = line[line.size() - 1] if not line.is_empty() else ""
	var deck: Array = []
	for d: int in i / n + 1:
		deck = Array(ok)
		var rng: RandomNumberGenerator = RandomNumberGenerator.new()
		rng.seed = hash([seed_v, d, "parade"])
		for k: int in range(n - 1, 0, -1):
			var j: int = rng.randi_range(0, k)
			var tmp: Variant = deck[k]
			deck[k] = deck[j]
			deck[j] = tmp
		if n > 1 and deck[0] == last:
			deck.push_back(deck.pop_front())
		last = deck[n - 1]
	var tw: Array = c.get("twists", [])
	return [deck[i % n], tw[(i + seed_v % 97) % tw.size()] if not tw.is_empty() else {}]


static func hp_for(r: int, players: int, own: float, c: Dictionary) -> float:
	var h: Dictionary = c.get("hp", {})
	return (float(h.get("base", 4500)) + float(h.get("per_round", 1100)) * float(maxi(0, r - int(c.get("from_round", 6))))) * own * (1.0 + float(h.get("player_step", 0.6)) * float(maxi(1, players) - 1))


static func attach(m: Node) -> BossParade:
	var c: Dictionary = table()
	if not (c.get("maps", []) as Array).has(String(m.get("map_id"))):
		return null
	var p: BossParade = BossParade.new()
	p.name = "BossParade"
	p.cfg = c
	p.map = m
	p.director = m.get("director") as ZombieDirector
	m.add_child(p)
	return p


func _ready() -> void:
	if Net.is_client():
		return   # a client only shows the cards and the bars (_net_card)
	GLBus.round_started.connect(_on_round)
	GLBus.round_ended.connect(_on_end)


func allowed() -> PackedStringArray:
	var out: PackedStringArray = []
	var homage: bool = HomageBoss.homage_on()
	for k: Variant in cfg.get("entries", {}):
		var b: Dictionary = cfg["entries"][k]
		if bool(b.get("homage", false)) and not homage:
			continue
		if b.has("maps") and not (b["maps"] as Array).has(String(map.get("map_id"))):
			continue
		if str(b.get("event", "")) == "koloss" and map.get_node_or_null("KolossRound") == null:
			continue
		if not bool(b.get("deck", true)) or not own().is_empty() and not b.has("maps"):
			continue   # (the egg's boss is not dealt; a map with bosses of its own has only those)
		out.append(str(k))
	return out


## T-625: the block of a map with bosses of its own ({} none).
func own() -> Dictionary:
	return (cfg.get("by_map", {}) as Dictionary).get(String(map.get("map_id")), {})


## The table as this map deals from it: its own order, and quiet for the first rounds after the squad gets there.
func dealt() -> Dictionary:
	var o: Dictionary = own()
	return cfg if o.is_empty() else dealt_for(cfg, o, RoundManager.act_start)


static func dealt_for(c: Dictionary, o: Dictionary, arrived: int) -> Dictionary:
	var d: Dictionary = c.duplicate()
	d["first"] = o.get("first", [])
	d["from_round"] = maxi(int(c.get("from_round", 6)), arrived + int(o.get("after_arrival", 1)))
	return d


## The boss a coming round will bring, for the board in the town hall ("" none).
func forecast(r: int) -> String:
	if rounds.has(r):
		return str(rounds[r])
	var p: Array = pick(r, QuestManager.match_seed, dealt(), allowed())
	return title(str(p[0]), p[1]) if str(p[0]) != "" else ""


func title(b_id: String, tw: Dictionary) -> String:
	var b: Dictionary = (cfg["entries"] as Dictionary).get(b_id, {})
	var s: String = str(b.get("name", ""))
	if b.has("slot"):
		s = HomageEncounter.title_of(str(b["slot"]), HomageBoss.names_real(), b_id.to_upper())[0]
		if b.has("with_slot"):
			s += " & " + HomageEncounter.title_of(str(b["with_slot"]), HomageBoss.names_real(), "")[0]
	elif b.has("with_name"):
		s += " & " + str(b["with_name"])
	if b_id == "cousins":
		s = "THE COUSINS"
	elif b_id == "der_koloss":
		s = "DER KOLOSS"
	return (str(tw.get("title", "")) + " " + s).strip_edges()


func _busy(r: int) -> bool:
	if director.cousins != null and director.cousins.phase == CousinsRound.Phase.ACTIVE:
		return true
	if HomageEncounter._begun_round == r and is_instance_valid(HomageEncounter._begun_by) and HomageEncounter._begun_by.is_inside_tree():
		return true
	var mc: Node = map.find_child("MondlichtController", true, false)
	if mc != null and mc.get("boss") != null and is_instance_valid(mc.get("boss")) and (mc.get("boss") as HomageBoss).is_active():
		return true   # the Account Manager has the floor
	if fighting():
		return true   # last round's boss is still up (the Tide King outlives a round)
	return director._boss_pending >= 0.0


## A boss of the parade is on its way or on its feet.
func fighting() -> bool:
	return _due >= 0.0 or up.any(func(e: Array) -> bool: return is_instance_valid(e[0]) and (e[0] as Zombie).is_active())


func _on_round(r: int, _special: bool) -> void:
	if not Net.is_authority() or EggMode.on() or r < int(cfg.get("from_round", 6)):
		return
	if not fighting():
		_clear_bodies()
	if _busy(r):
		var who: HomageEncounter = HomageEncounter._begun_by if HomageEncounter._begun_round == r and is_instance_valid(HomageEncounter._begun_by) else null
		rounds[r] = "THE COUSINS" if who == null and director._boss_pending < 0.0 else (who.boss_id.to_upper().replace("_", " ") if who != null else "DER STEIGER")
		print("[parade] round %d: %s has it" % [r, rounds[r]])
		return
	var p: Array = pick(r, QuestManager.match_seed, dealt(), allowed())
	if str(p[0]) == "":
		return
	call_up(str(p[0]), p[1])


## Starts boss `b_id` now (the round, the console's `boss <id>`, the smoke).
func call_up(b_id: String, tw: Dictionary = {}) -> bool:
	var b: Dictionary = (cfg["entries"] as Dictionary).get(b_id, {})
	if b.is_empty():
		return false
	id = b_id
	twist = tw
	rounds[RoundManager.current_round] = title(b_id, tw)
	print("[parade] round %d: %s" % [RoundManager.current_round, rounds[RoundManager.current_round]])
	if str(b.get("kind", "")) == "event":
		var ev: Node = director.cousins if str(b["event"]) == "cousins" else map.get_node_or_null("KolossRound")
		if ev != null:
			ev.call("start_now")
			return true
		return false
	RoundManager.round_total = maxi(1, int(ceil(float(RoundManager.round_total) * float(cfg.get("horde_fraction", 0.7)))))
	RoundManager.to_spawn = mini(RoundManager.to_spawn, RoundManager.round_total)
	RoundManager.stage(self, true)
	GameState.set_flag(&"boss_fight", true)
	t = 0.0
	_paid = false
	_due = float(cfg.get("spawn_after_s", 6.0))
	_tries = 0
	AudioDirector.play_2d("boss_roar_low", -6.0, 0.0)
	return true


func _process(delta: float) -> void:
	if _due >= 0.0:
		_due -= delta
		if _due < 0.0:
			_tries += 1
			if not _bring():
				_due = 0.5
		return
	if up.is_empty() or _paid:
		return
	t += delta
	var left: int = 0
	var at: Vector3 = Vector3.INF
	for e: Array in up:
		var z: Zombie = e[0] as Zombie if is_instance_valid(e[0]) else null
		if z != null and z.is_active():
			left += 1
		elif z != null:
			at = z.global_position
	if left == 0:
		_paid = true
		_reward(at)
	elif t > float((cfg["entries"][id] as Dictionary).get("failsafe_s", cfg.get("failsafe_s", 240.0))):
		_paid = true
		for e: Array in up:
			if is_instance_valid(e[0]) and (e[0] as Zombie).is_active():
				if e[0] is HomageBoss:
					(e[0] as HomageBoss).retreat()
				else:
					(e[0] as Zombie).kill_silently()
			if hud != null:
				hud.strike(str(e[1]), false)
			Net.mirror(self, &"_net_down", [str(e[1]), false])
		print("[parade] %s leaves (fail-safe)" % id)


func _bring() -> bool:
	var b: Dictionary = cfg["entries"][id]
	var names: Array = [[str(b["actor"]), str(b.get("slot", ""))]]
	if b.has("with"):
		names.append([str(b["with"]), str(b.get("with_slot", ""))])
	for i: int in int(twist.get("count", 1)) - 1:
		names.append(names[0])
	var spots: Array = []
	for n: Array in names:
		var clear: Array = b.get("clear", [1.0 if str(n[0]).begins_with("totenross") else 0.5, 2.5])
		var at: Vector3 = at_spot if at_spot.is_finite() else director.boss_spawn_point(float(clear[0]), float(clear[1]))
		if not at.is_finite():
			at = director.boss_spawn_point(0.48, 1.95)
		if not at.is_finite() and _tries >= 5:   # T-625: a squad with its back to something (the Ring's stones): further off, in plain sight
			at = NearSpawn.find(director, 7.0, 30.0, 0.6, 2.2, false, true)
		if not at.is_finite():
			return false
		spots.append(at)
	if hud == null or not is_instance_valid(hud):
		hud = BossHud.new()
		map.add_child(hud)
	up.clear()
	var hp: float = hp_for(RoundManager.current_round, RoundManager.players, float(b.get("hp", 1.0)), cfg) * float(twist.get("hp", 1.0))
	for i: int in names.size():
		var z: Zombie = _make(str(names[i][0]), spots[i], hp)
		if z == null:
			continue
		if z is HomageBoss:
			(z as HomageBoss).set_squad_scale(1.0, float(twist.get("damage", 1.0)), float(twist.get("cooldown", 1.0)), float(twist.get("speed", 1.0)))
		if float(twist.get("size", 1.0)) != 1.0 and z._pivot != null:
			z._pivot.scale *= float(twist["size"])
		var tl: PackedStringArray = [str(b.get("name", "")), str(b.get("small", ""))]
		if i > 0 and b.has("with_name") and int(twist.get("count", 1)) == 1:
			tl = [str(b["with_name"]), str(b.get("with_small", ""))]
		if str(names[i][1]) != "":
			tl = HomageEncounter.title_of(str(names[i][1]), HomageBoss.names_real(), str(names[i][0]).to_upper())
		var big: String = (str(twist.get("title", "")) + " " + tl[0]).strip_edges()
		var key: String = "parade_%d" % i
		if hud._rows.has(key):
			(hud._rows[key]["box"] as Control).queue_free()
			hud._rows.erase(key)
		hud.add_bar(key, z, big, tl[1])
		if i == 0:
			hud.title_card(big, tl[1], "ROUND %d" % RoundManager.current_round)
		Net.mirror(self, &"_net_card", [key, z.net_id, big, tl[1], RoundManager.current_round, i == 0])
		up.append([z, key])
		print("[parade] %s at %s, %d hp" % [big, str(z.global_position.snapped(Vector3.ONE * 0.1)), int(z.max_hp)])
	RoundManager.stage(self, false)
	at_spot = Vector3.INF
	return not up.is_empty()


## A co-op client: the card and the bar of the boss that came (its puppet may be a moment behind).
func _net_card(key: String, net_id: int, big: String, small: String, r: int, card: bool) -> void:
	if hud == null or not is_instance_valid(hud):
		hud = BossHud.new()
		map.add_child(hud)
	if card:
		hud.title_card(big, small, "ROUND %d" % r)
	for i: int in 20:
		var z: Zombie = Net.session.zombie_by_net_id(net_id) if Net.session != null else null
		if z != null and z.is_active():
			if hud != null:
				hud.add_bar(key, z, big, small)
			return
		await get_tree().create_timer(0.1).timeout
		if not is_inside_tree():
			return


func _net_down(key: String, dead: bool) -> void:
	if hud != null and is_instance_valid(hud):
		hud.strike(key, dead)
		get_tree().create_timer(6.0).timeout.connect(hud.queue_free)
		hud = null


func _make(actor: String, at: Vector3, hp: float) -> Zombie:
	var z: Zombie = null
	match actor:
		"hammer", "reach", "alix", "foreman":
			z = director.summon_boss(StringName(actor), at) as Zombie
			if z != null:
				z.max_hp = hp
				z.hp = hp
			return z
		"testpilot":
			var tp: TestPilot = TestPilot.new()
			tp._title_done = true   # the parade's own card
			director.add_extra(tp)
			RoundManager.take_extra_spawn()
			tp.spawn_testpilot(director._snap(at), hp)
			GLBus.boss_spawned.emit(&"testpilot")
			GLBus.enemy_spawned.emit(tp.enemy_id, tp.get_instance_id())
			return tp
		"hoellenhund":
			z = HoundBoss.new()
		"paul":
			z = Paul.new()
		"first_man":
			z = FirstMan.new()
		"weaver":
			z = Weaver.new()
		"tide_king":
			z = TideKing.new()
		"totenross", "totenross_fuhrmann":
			var h: HorseBoss = HorseBoss.new()
			h.boss_key = actor
			z = h
		_:
			return null
	director.add_extra(z)
	RoundManager.take_extra_spawn()
	(z as HomageBoss).spawn_homage(director._snap(at), hp)
	if z is HorseBoss:
		(z as HorseBoss).arrive_to(Vector3.INF)
	GLBus.boss_spawned.emit(StringName(actor))
	GLBus.enemy_spawned.emit(z.enemy_id, z.get_instance_id())
	return z


func _reward(at: Vector3) -> void:
	kills += 1
	var each: int = int(cfg.get("scrip_per_player", 750)) + int(cfg.get("scrip_per_round", 50)) * RoundManager.current_round
	for pid: int in GameState.player_ids:
		Economy.grant(pid, each)
	for e: Array in up:
		if hud != null:
			hud.strike(str(e[1]), true)
		Net.mirror(self, &"_net_down", [str(e[1]), true])
	var drops: Array = cfg.get("drops", [])
	if at.is_finite() and not drops.is_empty():
		PowerupManager.spawn(StringName(str(drops[RoundManager.current_round % drops.size()])), at + Vector3(1.2, 0.3, 0.8))
	print("[parade] %s down: %d Scrip each" % [id, each])


func _on_end(_r: int) -> void:
	if up.any(func(e: Array) -> bool: return is_instance_valid(e[0]) and (e[0] as Zombie).is_active()):
		return
	_due = -1.0
	RoundManager.stage(self, false)
	HomageBoss.sync_fight_flag(get_tree(), null)
	if hud != null and is_instance_valid(hud):
		var h: BossHud = hud
		hud = null
		get_tree().create_timer(4.0).timeout.connect(h.queue_free)


func _clear_bodies() -> void:
	for e: Array in up:
		if is_instance_valid(e[0]) and e[0] is HomageBoss and (e[0] as HomageBoss).state == Zombie.State.DEAD:
			(e[0] as HomageBoss).cleanup()
	up.clear()
