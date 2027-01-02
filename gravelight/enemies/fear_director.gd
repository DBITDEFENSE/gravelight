extends Node
## T-419 (Claude Zombies UPDATE 36 §6): the Fear Director. Watches each player in the Deep and, when one of them has
## been calm too long, spends a scare budget on them: an ambush armed ahead of them, the Deep's power tripping, a
## cave-in that cuts a doorway (never the only way through), a sound from the wrong side, a silence. Never on someone
## already struggling, never twice in a row the same way, never more than the round's cap, always a relief after.
## Data: data/gravelight/fear.json. The host decides; the scares that are only sound run on the target's machine.
## It also owns the ambush grabs' fairness and their struggle (ScareSpot springs them; Zombie.ambush_grab holds).

const Spot := preload("res://gravelight/world/scare_spot.gd")
const Generator := preload("res://gravelight/tools_src/gen_map00_deep.gd")

var deep: Node
var spots: Array = []
## pid -> {budget, calm, last_big, last_kind, last_grab, hurt_at, kills: Array[float]}
var minds: Dictionary = {}
## the grabs in progress: pid -> {z, spot, t, presses, squad, tick}
var holds: Dictionary = {}
var round_big: int = 0
var portals: Dictionary = {}   # doorway centre -> NavigationLink3D (the cave-ins close them)
var caved: Dictionary = {}     # doorway centre -> {body, until}
var _pulse: float = 0.0
var _overlay: Label
var _hud: Control
var _hud_bar: ProgressBar
var _silence_until: float = 0.0
var _was_held: bool = false
var _breath: AudioStreamPlayer
var log_lines: PackedStringArray = []   # the last decisions (the F1 overlay; "logs every decision")


func setup(owner_deep: Node) -> void:
	deep = owner_deep
	name = "FearDirector"
	owner_deep.add_child(self)
	add_to_group(&"fear_director")
	for row: Dictionary in GLData.table("fear").get("spots", []):
		var s: Node3D = Spot.new()
		s.setup(owner_deep, row)
		spots.append(s)
	for c: Node in owner_deep.get_children():
		if c is NavigationLink3D:
			var l: NavigationLink3D = c
			portals[(l.start_position + l.end_position) * 0.5] = l
	GLBus.round_started.connect(_on_round_started)
	GLBus.enemy_killed.connect(_on_killed)
	GLBus.player_damaged.connect(_on_hurt)
	_build_hud()


# ---------------------------------------------------------------- settings

## The Fear setting: off | normal | nightmare (Gameplay). In co-op the host's decides what the host decides.
static func mode_name() -> String:
	var m: String = str(GLSettings.values.get("fear", "normal"))
	return m if (GLData.table("fear")["modes"] as Dictionary).has(m) else "normal"


static func mode() -> Dictionary:
	return GLData.table("fear")["modes"][mode_name()]


static func now_s() -> float:
	return Time.get_ticks_msec() * 0.001


# ---------------------------------------------------------------- pure rules (tests)

## The calm score: the weighted mean of factors 0..1 (health, perks, kpm, unhurt, squad, lights).
static func calm_score(f: Dictionary, weights: Dictionary) -> float:
	var total: float = 0.0
	var wsum: float = 0.0
	for k: String in weights:
		var w: float = float(weights[k])
		total += w * clampf(float(f.get(k, 0.0)), 0.0, 1.0)
		wsum += w
	return total / wsum if wsum > 0.0 else 0.0


## May the director spend on this player now? `mind` is their state, `struggling` true when hurt/downed/held.
static func may_scare(mind: Dictionary, kind: String, now: float, round_big_count: int, cfg: Dictionary, struggling: bool) -> bool:
	if struggling:
		return false
	var scare: Dictionary = cfg["scares"].get(kind, {})
	if scare.is_empty() or float(mind.get("budget", 0.0)) < float(scare.cost):
		return false
	if str(mind.get("last_kind", "")) == kind:
		return false   # never the same scare twice in a row
	var since: float = now - float(mind.get("last_big", -1e9))
	if since < float(cfg.min_gap_s):
		return false
	if now - float(mind.get("last_any", -1e9)) < float(cfg.get("small_gap_s", 0.0)):
		return false   # T-422: no scare of any kind right after another (the small ones came every 10 s)
	if bool(scare.big) and (since < float(cfg.relief_s) or round_big_count >= int(cfg.round_cap)):
		return false
	return true


## The fair-grab rule: nobody else on the squad is held, and this player has had their gap since their last.
static func grab_fair(pid: int, last_grab: float, now: float, others_held: int, cfg: Dictionary) -> bool:
	return others_held == 0 and now - last_grab >= float(cfg["ambush"].same_player_gap_s) and pid >= 0


## Presses that break the grip: the data's count times Mole Rat Rum III's grab_break_mult, never under 3.
static func presses_needed(base: int, mult: float) -> int:
	return maxi(3, ceili(float(base) * mult))


## The damage a hold may do on a mode that never downs you: it leaves at least 1 health.
static func capped_damage(amount: float, hp: float, lethal: bool) -> float:
	return amount if lethal else clampf(minf(amount, hp - 1.0), 0.0, amount)


## Pure: does closing the doorway at `mid` leave its two bays joined another way? (`bays`: centre -> title; sealed
## doorways count closed unless their id is in `open_seals`.) A cave-in only ever takes a doorway on a loop.
static func cave_ok(bays: Dictionary, seals: Dictionary, open_seals: Array, mid: Vector3) -> bool:
	var a: Vector3 = Vector3.INF
	var b: Vector3 = Vector3.INF
	for d: Vector3 in [Vector3.RIGHT, Vector3.BACK]:
		if bays.has(mid - d * 4.0) and bays.has(mid + d * 4.0):
			a = mid - d * 4.0
			b = mid + d * 4.0
	if not a.is_finite() or seals.has(mid):
		return false
	var seen: Dictionary = {a: true}
	var todo: Array = [a]
	while not todo.is_empty():
		var c: Vector3 = todo.pop_back()
		if c == b:
			return true
		for d: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			var door: Vector3 = c + d * 4.0
			var n: Vector3 = c + d * 8.0
			if not bays.has(n) or seen.has(n) or door == mid:
				continue
			if seals.has(door) and not open_seals.has(seals[door]):
				continue
			seen[n] = true
			todo.append(n)
	return false


# ---------------------------------------------------------------- the round

func _on_round_started(round_number: int, _special: bool) -> void:
	round_big = 0
	if not Net.is_authority():
		return
	var m: Dictionary = mode()
	var free: Array = []
	for s: Node in spots:
		if s.armed():
			continue
		if s.rest_done(round_number):
			free.append(s)
	free.shuffle()
	var want: int = int(m.get("max_armed", 3))
	var armed_now: int = 0
	for s: Node in spots:
		if s.armed():
			armed_now += 1
	for s: Node in free:
		if armed_now >= want:
			break
		if randf() < float(m.arm_chance):
			GameState.set_flag(s.flag())
			armed_now += 1


func _on_killed(_enemy: StringName, _limb: StringName, _weapon: StringName, by_player: int) -> void:
	# The calm factor saturates at kpm_full. An older kill can never
	# contribute again once that many newer kills are in the window.
	var recent: Array = _mind(by_player).kills
	var cap := maxi(1, ceili(float(GLData.table("fear").calm.kpm_full)))
	while recent.size() >= cap:
		recent.pop_front()
	recent.append(now_s())


func _on_hurt(pid: int, amount: float) -> void:
	if amount > 0.0:
		_mind(pid).hurt_at = now_s()


func _mind(pid: int) -> Dictionary:
	if not minds.has(pid):
		minds[pid] = {"budget": 0.0, "calm": 0.0, "last_big": -1e9, "last_kind": "", "last_grab": -1e9, "hurt_at": now_s(), "kills": []}
	return minds[pid]


# ---------------------------------------------------------------- the grabs

## Host: may an ambusher take hold of this player now?
func may_grab(p: Player) -> bool:
	if p == null or p.downed or not p.can_be_caught() or _reviving(p.player_id):
		return false
	var others: int = 0
	for pid: int in holds:
		if pid != p.player_id:
			others += 1
	return grab_fair(p.player_id, float(_mind(p.player_id).last_grab), now_s(), others, GLData.table("fear"))


func _reviving(pid: int) -> bool:
	if Net.session == null or Net.session.get("coop") == null:
		return false
	for row: Variant in (Net.session.coop.players as Dictionary).values():
		if int((row as Dictionary).get("reviver", 0)) == pid:
			return true
	return false


## Host: the clutch itself (ScareSpot.spring). True when it holds.
func ambush_grab(z: Zombie, p: Player, spot: Node) -> bool:
	if not may_grab(p):
		return false
	var A: Dictionary = GLData.table("fear")["ambush"]
	if not z.ambush_grab(p, float(A.hold_s), capped_damage(float(A.grip_damage), p.hp, bool(mode().fail_lethal))):
		return false
	var cb: Callable = _on_holder_hit.bind(p.player_id)
	holds[p.player_id] = {"z": z, "spot": spot, "t": 0.0, "presses": 0, "squad": 0.0, "tick": float(A.tick_s), "bot": 0.0, "cb": cb}
	if not z.damaged.is_connected(cb):
		z.damaged.connect(cb)
	_mind(p.player_id).last_grab = now_s()
	note_scare(p, &"ambush")
	var caller: int = GLVO.pick_squad_pid("SQ_MATE_GRABBED", p.player_id)
	Net.mirror(self, &"_net_grabbed", [p.player_id, caller])
	_net_grabbed(p.player_id, caller)
	return true


## Every peer (T-421): the held one cries out, a squadmate calls it.
func _net_grabbed(pid: int, caller: int) -> void:
	GLVO.say_as(pid, "DEEP_GRABBED", 1.0)
	if caller > 0:
		GLVO.say_as(caller, "SQ_MATE_GRABBED", 1.0)


## Host (or a client's request): one heave against the grip.
func struggle(pid: int) -> void:
	if Net.is_client():
		if Net.session != null:
			Net.session.request_call(self, &"net_by_struggle", [])
		return
	if holds.has(pid):
		holds[pid].presses = int(holds[pid].presses) + 1


func net_callable() -> Array:
	return ["net_by_struggle"]


func net_by_struggle(pid: int) -> void:
	if Net.is_authority() and holds.has(pid):
		holds[pid].presses = int(holds[pid].presses) + 1


## A hit on the one holding you: a bullet in its head frees you; a squadmate's fire adds up until it lets go.
func _on_holder_hit(amount: float, limb: StringName, by_player: int, kind: StringName, pid: int) -> void:
	if not holds.has(pid):
		return
	var h: Dictionary = holds[pid]
	var z: Zombie = h.z
	if limb == &"head" and kind == &"bullet":
		_free(pid, "head")
		return
	if by_player != pid:
		h.squad = float(h.squad) + amount
		if float(h.squad) >= float(GLData.table("fear")["ambush"].squad_break_damage):
			_free(pid, "squad")
			return
	if not is_instance_valid(z):
		holds.erase(pid)


func _free(pid: int, why: String) -> void:
	var h: Dictionary = holds.get(pid, {})
	holds.erase(pid)
	var z: Zombie = (h.get("z") if is_instance_valid(h.get("z")) else null) as Zombie
	if is_instance_valid(z):
		_unhook(z, h)
		if z.grab_holding() != null:
			z.ambush_let_go(true)
	note("freed %d: %s" % [pid, why])
	Net.mirror(self, &"_net_freed", [pid, why])
	_net_freed(pid, why)


func _unhook(z: Zombie, h: Dictionary) -> void:
	var cb: Callable = h.get("cb", Callable())
	if is_instance_valid(z) and cb.is_valid() and z.damaged.is_connected(cb):
		z.damaged.disconnect(cb)


func _net_freed(pid: int, why: String) -> void:
	GLVO.say_as(pid, "DEEP_FREED", 0.8)   # T-421
	var me: Player = deep.map.player if deep != null else null
	if me != null and me.player_id == pid:
		AudioDirector.play_2d("player_gasp", -6.0)
		deep.say({"head": "It lets go.", "squad": "They shot it off you.", "struggle": "You tear free."}.get(why, "Free."))


func _tick_holds(dt: float) -> void:
	var A: Dictionary = GLData.table("fear")["ambush"]
	var lethal: bool = bool(mode().fail_lethal)
	for pid: int in holds.keys():
		var h: Dictionary = holds[pid]
		var z: Zombie = (h.z if is_instance_valid(h.z) else null) as Zombie
		var p: Player = deep.map.players.get(pid) as Player
		h.t = float(h.t) + dt
		if p == null or not is_instance_valid(z):
			holds.erase(pid)
			continue
		if z.grab_holding() != p:
			# it let go by itself: a knife, its death, its arms, or it ran out the clock and threw you
			holds.erase(pid)
			_unhook(z, h)
			if float(h.t) >= float(A.hold_s) - 0.2 and z.is_active() and not p.downed:
				p.take_hit(capped_damage(float(A.fail_damage), p.hp, lethal), z)
			continue
		if p.is_bot:
			h.bot = float(h.bot) + dt * float(A.bot_mash_hz)
			while float(h.bot) >= 1.0:
				h.bot = float(h.bot) - 1.0
				h.presses = int(h.presses) + 1
		var need: int = presses_needed(int(A.mash_presses), float(PerkManager.stat(pid, "grab_break_mult", 1.0)))
		if int(h.presses) >= need:
			_free(pid, "struggle")
			continue
		h.tick = float(h.tick) - dt
		if float(h.tick) <= 0.0:
			h.tick = float(A.tick_s)
			var dmg: float = capped_damage(float(A.tick_damage), p.hp, lethal)
			if dmg > 0.0:
				p.take_hit(dmg, z)


# ---------------------------------------------------------------- the director

func _process(delta: float) -> void:
	if deep == null or deep.map == null:
		return
	if Net.is_authority():
		_tick_holds(delta)
	_hud_tick()
	_pulse -= delta
	if _pulse > 0.0:
		return
	_pulse = 0.15
	var me: Player = deep.map.player
	for s: Node in spots:
		s.update_local(me, 0.15)
	_tick_caves()
	if not Net.is_authority():
		return
	var playing: bool = GameState.phase == GameState.Phase.PLAYING and RoundManager.state != RoundManager.State.IDLE
	if not playing:
		return
	var players: Array = deep.map.players.values()
	for s: Node in spots:
		s.update_host(players)
	if not bool(mode().director):
		return
	for p: Player in players:
		_think(p, 0.15)


func _think(p: Player, dt: float) -> void:
	if p == null or not p.is_alive() or p.global_position.y > -6.0:
		return
	var cfg: Dictionary = GLData.table("fear")
	var mind: Dictionary = _mind(p.player_id)
	var now: float = now_s()
	var c: Dictionary = cfg.calm
	var kills: Array = mind.kills
	while not kills.is_empty() and now - float(kills[0]) > 60.0:
		kills.pop_front()
	var near: float = 0.5
	var nearest: float = INF
	for o: Player in deep.map.players.values():
		if o != p and o.is_alive():
			nearest = minf(nearest, o.global_position.distance_to(p.global_position))
	if nearest < INF:
		near = 1.0 - clampf((nearest - float(c.squad_near_m)) / (float(c.squad_far_m) - float(c.squad_near_m)), 0.0, 1.0)
	var f := {
		"health": p.hp / maxf(1.0, p.max_hp),
		"perks": float(PerkManager.owned(p.player_id).size()) / maxf(1.0, minf(6.0, float(PerkManager.cap_for(p.player_id)))),   # (six is a full kit: T-081's cap, gone since T-635)
		"kpm": float(kills.size()) / float(c.kpm_full),
		"unhurt": (now - float(mind.hurt_at)) / float(c.unhurt_full_s),
		"squad": near,
		"lights": 1.0 if GameState.has_flag(&"deep_light") else 0.0,
	}
	mind.calm = calm_score(f, c.weights)
	var B: Dictionary = cfg.budget
	if float(mind.calm) > float(B.calm_above):
		mind.budget = minf(float(B.max), float(mind.budget) + float(B.rate) * float(mode().rate_mult) * dt)
	var struggling: bool = p.hp < p.max_hp * float(B.struggling_hp) or p.downed or p.sprinter_held() or _reviving(p.player_id)
	var order: Array = ["lights", "cave_in", "ambush", "sound", "silence"]
	order.shuffle()
	for kind: String in order:
		if may_scare(mind, kind, now, round_big, cfg, struggling) and _do_scare(p, kind):
			mind.budget = float(mind.budget) - float(cfg.scares[kind].cost)
			return


## Host: carry out one scare on `p`. False when it can't here (no spot ahead, the lights already out...).
func _do_scare(p: Player, kind: String) -> bool:
	match kind:
		"ambush":
			var best: Node = null
			var best_d: float = 25.0
			for s: Node in spots:
				var d: float = s.global_position.distance_to(p.global_position)
				if not s.armed() and absf(s.global_position.y - p.global_position.y) < 2.0 and d > 6.0 and d < best_d \
						and s.rest_done(RoundManager.current_round):
					best = s
					best_d = d
			if best == null:
				return false
			GameState.set_flag(best.flag())
			note_scare(p, &"ambush")   # the ambush itself (it springs later) counts as the scare
			return true
		"lights":
			if not GameState.has_flag(&"deep_light"):
				return false
			GameState.set_flag(&"deep_light", false)
			Net.mirror(self, &"_net_scare", [p.player_id, "lights"])
			_net_scare(p.player_id, "lights")
			note_scare(p, &"lights")
			return true
		"cave_in":
			var mid: Vector3 = _cave_pick(p)
			if not mid.is_finite():
				return false
			var C: Dictionary = GLData.table("fear").cave_in
			var secs: float = randf_range(float(C.min_s), float(C.max_s))
			Net.mirror(self, &"_net_cave", [mid, secs])
			_net_cave(mid, secs)
			note_scare(p, &"cave_in")
			return true
		"sound", "silence":
			Net.mirror(self, &"_net_scare", [p.player_id, kind])
			_net_scare(p.player_id, kind)
			note_scare(p, StringName(kind))
			return true
	return false


## Host: the bookkeeping after any scare (also an ambush a spot sprang on its own).
func note_scare(p: Player, kind: StringName) -> void:
	note("%s on %d (calm %.2f)" % [kind, p.player_id, float(_mind(p.player_id).calm)])
	var mind: Dictionary = _mind(p.player_id)
	mind.last_kind = String(kind)
	mind.last_any = now_s()
	var scare: Dictionary = GLData.table("fear").scares.get(String(kind), {})
	if bool(scare.get("big", false)):
		mind.last_big = now_s()
		round_big += 1


## Every peer: the scares that are only for one player's ears (and the power trip's sound for everyone near).
func _net_scare(pid: int, kind: String) -> void:
	var me: Player = deep.map.player
	if me == null:
		return
	match kind:
		"lights":
			if me.global_position.y < -6.0:
				AudioDirector.play_2d("deep_power_trip", -3.0)
		"sound":
			if me.player_id != pid:
				return
			var back: Vector3 = me.global_basis.z
			back.y = 0.0
			var at: Vector3 = me.global_position + back.normalized() * float(GLData.table("fear").sound.dist_m) + Vector3.UP * 1.0
			AudioDirector.play_3d("deep_far_voice" if randf() < 0.5 else "emerge_dig_earth", at, -4.0)
		"silence":
			if me.player_id != pid:
				return
			var S: Dictionary = GLData.table("fear").silence
			_silence_until = now_s() + float(S.seconds)
			_duck(float(S.duck_db), float(S.seconds))


func _duck(db: float, seconds: float) -> void:
	for bus_name: String in ["Ambience", "Music"]:
		var i: int = AudioServer.get_bus_index(bus_name)
		if i < 0:
			continue
		var base: float = AudioServer.get_bus_volume_db(i)
		var t := create_tween()
		t.tween_method(func(v: float) -> void: AudioServer.set_bus_volume_db(i, v), base, base + db, 1.2)
		t.tween_interval(maxf(0.0, seconds - 2.4))
		t.tween_method(func(v: float) -> void: AudioServer.set_bus_volume_db(i, v), base + db, base, 1.2)


# ---------------------------------------------------------------- the cave-ins

func _cave_pick(p: Player) -> Vector3:
	var C: Dictionary = GLData.table("fear").cave_in
	var open: Array = []
	for k: String in deep.walls:
		if deep.walls[k].opened:
			open.append(k)
	var gen: RefCounted = deep.gen
	var best: Vector3 = Vector3.INF
	var best_d: float = INF
	# between you and the squad when there is one down here: the nearest squadmate pulls the choice their way
	var toward: Vector3 = Vector3.ZERO
	var mate_d: float = INF
	for o: Player in deep.map.players.values():
		if o != p and o.is_alive() and o.global_position.y < -6.0 and o.global_position.distance_to(p.global_position) < mate_d:
			mate_d = o.global_position.distance_to(p.global_position)
			toward = (o.global_position - p.global_position).normalized()
	for mid: Vector3 in portals:
		if caved.has(mid):
			continue
		var d: float = mid.distance_to(p.global_position)
		if d < float(C.clear_m) or d > float(C.near_m) or absf(mid.y - p.global_position.y) > 1.5:
			continue
		var score: float = d - 6.0 * maxf(0.0, (mid - p.global_position).normalized().dot(toward))
		if score >= best_d:
			continue
		if not cave_ok(gen.bays, Generator.SEALS, open, mid):
			continue
		var crowded: bool = false
		for o: Player in deep.map.players.values():
			if o.global_position.distance_to(mid) < 1.6:
				crowded = true
		for z: Zombie in deep.map.director.active_zombies():
			if z.global_position.distance_to(mid) < 1.3:
				crowded = true
		if crowded:
			continue
		best = mid
		best_d = score
	return best


## Every peer: the roof comes down into a doorway (collision on every machine: clients move themselves), its portal
## closes for the zombies, and it crumbles open again after `seconds`.
func _net_cave(mid: Vector3, seconds: float) -> void:
	if caved.has(mid):
		return
	var across_x: bool = deep.gen.bays.has(mid + Vector3.RIGHT * 4.0)
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.9, 2.6, 1.7) if across_x else Vector3(1.7, 2.6, 0.9)
	shape.shape = box
	body.add_child(shape)
	body.position = mid + Vector3.UP * 1.3
	deep.add_child(body)
	for i: int in 7:
		var s := Vector3(randf_range(0.5, 0.9), randf_range(0.35, 0.7), randf_range(0.5, 0.9))
		Props.obox(body, Vector3(randf_range(-0.35, 0.35), -1.0 + float(i) * 0.34, randf_range(-0.35, 0.35)), s,
				"dirt" if i % 3 else "rock_dark", Vector3(randf_range(-20, 20), randf_range(0, 90), randf_range(-20, 20)))
	Props.obox(body, Vector3(0, 0.9, 0), Vector3(1.6, 0.18, 0.22), "beam", Vector3(0, 0 if across_x else 90, 24))
	var link: NavigationLink3D = portals.get(mid) as NavigationLink3D
	if link != null:
		link.enabled = false
	caved[mid] = {"body": body, "until": now_s() + seconds}
	AudioDirector.play_3d("deep_cave_in", mid + Vector3.UP * 2.0, 0.0)
	deep.shock(mid, 2.5)
	var me: Player = deep.map.player
	if me != null and me.global_position.distance_to(mid) < 8.0:
		var k: float = 1.0 - me.global_position.distance_to(mid) / 8.0
		me.kick_camera(-2.0 * k * me.camera_motion_scale(), 0.0, 0.0, 8.0, 0.5 * k * me.camera_motion_scale(), 0.0)
		if not bool(PerkManager.stat(me.player_id, "dust_guard", false)):
			deep.dust_screen()


func _tick_caves() -> void:
	var now: float = now_s()
	for mid: Vector3 in caved.keys():
		if now < float(caved[mid].until):
			continue
		var body: Node3D = caved[mid].body
		caved.erase(mid)
		if is_instance_valid(body):
			AudioDirector.play_3d("blast_debris", mid + Vector3.UP, -6.0)
			body.queue_free()
		var link: NavigationLink3D = portals.get(mid) as NavigationLink3D
		if link != null:
			link.enabled = true


# ---------------------------------------------------------------- the struggle bar and the F1 overlay

func _build_hud() -> void:
	var layer := CanvasLayer.new()
	layer.layer = 8
	add_child(layer)
	_hud = VBoxContainer.new()
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)
	_hud.set_anchors_and_offsets_preset(Control.PRESET_CENTER)
	_hud.position += Vector2(-160, 90)
	_hud.custom_minimum_size = Vector2(320, 0)
	var l := Label.new()
	l.name = "Prompt"
	l.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	l.add_theme_font_size_override("font_size", 26)
	l.add_theme_constant_override("outline_size", 7)
	l.add_theme_color_override("font_outline_color", Color.BLACK)
	l.add_theme_color_override("font_color", Color("f1d9b5"))
	_hud.add_child(l)
	_hud_bar = ProgressBar.new()
	_hud_bar.show_percentage = false
	_hud_bar.custom_minimum_size = Vector2(320, 12)
	_hud.add_child(_hud_bar)
	_hud.visible = false
	_overlay = Label.new()
	_overlay.add_theme_font_size_override("font_size", 14)
	_overlay.add_theme_constant_override("outline_size", 4)
	_overlay.add_theme_color_override("font_outline_color", Color.BLACK)
	_overlay.position = Vector2(18, 120)
	_overlay.visible = false
	layer.add_child(_overlay)


## Local: the grip as you feel it (UPDATE 36 §6, "the camera is yanked toward the zombie's face... the screen tightens,
## audio drops to your breath and its noise"): the view turns onto it, the grip vignette and low-pass (status
## ambush_grip, the status FX), a fast breath that runs on while your hands still shake after. ADS is locked in
## Player while held. Camera motion scales the turn (off holds the view still).
func _grip_present(me: Player, delta: float) -> void:
	var held: bool = me.ambush_held and me.sprinter_held()
	var A: Dictionary = GLData.table("fear")["ambush"]
	if held and not _was_held:
		me.apply_status(&"ambush_grip", float(A.hold_s))
		AudioDirector.play_2d("ambush_grab_snarl", -6.0)
		if _breath == null:
			_breath = AudioDirector.make_loop_2d("player_breath_fast", self, float(A.breath_db))
		if _breath != null:
			_breath.volume_db = float(A.breath_db)
			_breath.play()
	_was_held = held
	if held:
		var k: float = me.camera_motion_scale()
		var to: Vector3 = me._sprinter_anchor - me.global_position
		if k > 0.0 and Vector2(to.x, to.z).length() > 0.05:
			var w: float = 1.0 - exp(-float(A.face_turn_rate) * k * delta)
			me.rotation.y = lerp_angle(me.rotation.y, atan2(-to.x, -to.z), w)
			me._pitch = lerpf(me._pitch, deg_to_rad(float(A.face_pitch_deg)), w)
	if not held and me.has_status(&"ambush_grip"):
		me._status[&"ambush_grip"] = 0.0   # let go: the screen calms down slowly
		if me._status_fx != null and is_instance_valid(me._status_fx):
			me._status_fx.call("pulse", &"ambush_grip", 1.6)
	if not held and _breath != null and _breath.playing:
		if me.shaken_t <= 0.0:
			_breath.stop()
		else:
			_breath.volume_db = float(A.breath_db) - 18.0 * (1.0 - clampf(me.shaken_t / float(A.shaken_s), 0.0, 1.0))


func note(text: String) -> void:
	log_lines.append("%5.1f  %s" % [now_s(), text])
	if log_lines.size() > 6:
		log_lines.remove_at(0)


func _hud_tick() -> void:
	var me: Player = deep.map.player
	if me == null:
		return
	_grip_present(me, get_process_delta_time())
	_hud.visible = me.ambush_held and me.sprinter_held()
	if _hud.visible:
		var need: int = presses_needed(int(GLData.table("fear").ambush.mash_presses), float(PerkManager.stat(me.player_id, "grab_break_mult", 1.0)))
		(_hud.get_node("Prompt") as Label).text = "MASH [%s] TO BREAK FREE" % Interactable.prompt_key(&"interact")
		_hud_bar.max_value = need
		_hud_bar.value = mini(me.struggle_presses, need)
	var panel: Node = get_tree().get_first_node_in_group(&"tuning_panel")
	_overlay.visible = panel != null and bool(panel.get("_open"))
	if _overlay.visible:
		_overlay.text = debug_text(me.player_id)


func debug_text(pid: int) -> String:
	var lines: PackedStringArray = ["FEAR · %s%s" % [mode_name(), "" if Net.is_authority() else " (the host decides)"]]
	var mind: Dictionary = minds.get(pid, {})
	if not mind.is_empty():
		var since: float = now_s() - float(mind.last_big)
		lines.append("calm %.2f   budget %.2f / %.1f" % [float(mind.calm), float(mind.budget), float(GLData.table("fear").budget.max)])
		lines.append("last scare %s · %s ago · round %d / %d" % [str(mind.last_kind) if str(mind.last_kind) != "" else "none",
				"never" if since > 1e8 else "%.0fs" % since, round_big, int(GLData.table("fear").round_cap)])
	var armed: PackedStringArray = []
	for s: Node in spots:
		if s.armed():
			armed.append(s.spot_id)
	lines.append("armed: %s" % (", ".join(armed) if not armed.is_empty() else "none"))
	lines.append("holds: %d   caved: %d" % [holds.size(), caved.size()])
	lines.append_array(log_lines)
	return "\n".join(lines)
