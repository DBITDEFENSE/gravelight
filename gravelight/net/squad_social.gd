class_name SquadSocial
extends Node
## UPDATE 22 section 7 (T-304; docs/gravelight/MULTIPLAYER_PROGRESSION.md section 6): the in-match squad layer, one
## node per match, a child of the MapRoot named "SquadSocial" on every peer (so a client's request and the host's
## relay find it by the same path). Made by SquadSocial.attach(map).
##   Gestures, Chalk Marks, Quick Chat: the local player asks (request_*). Offline and on the host the ask is judged
##   at once; a client sends it to the host (NetMatch.request_call -> net_by_*, the host passes who asked). The host
##   checks the sender's own wheel (their identity's gestures / quick_chat lists and chalk id: a forged id is
##   refused), the cooldown and the sender's state (not downed / bled out / climbing / zip-lining / driving / mantling;
##   chalk also not on an Easter egg surface and not over a prompt, judged again on the host's own ray), then relays
##   the result to everyone (world_call -> _net_*). Every peer shows it: a gesture on the sender's RemoteBody, a chalk
##   Decal (one per player, dimmer after a round, gone after fade_rounds), a quick-chat line in the sender's
##   survivor's voice with a subtitle and their mini card (SquadFeed).
##   Per-player match numbers for the Scoreboard (kills, headshots, downs, revives, medals) are counted on every peer
##   from the relayed GLBus events and ProfileSave.medal_awarded; the host measures each client's round trip
##   (rtt_ms) and shares it in the state broadcast.
## Everything is cosmetic: nothing here touches a round, a price, a hitbox or an Easter egg.

signal gesture_played(pid: int, gesture_id: String)
signal chalk_placed(pid: int, chalk_id: String)
signal chalk_refused(reason: String)
signal quick_chat_said(pid: int, line_id: String, text: String)
signal stats_changed

const GROUP: StringName = &"squad_social"
const NODE_NAME: String = "SquadSocial"
const LOG_MAX: int = 32

var map: Node = null
## pid -> {kills, heads, downs, revives, medals}, counted on every peer.
var stats: Dictionary = {}
## Host-measured round trip in ms per client pid (a client reads it from the state broadcast); -1 / missing: unknown.
var rtt_ms: Dictionary = {}
## pid -> ChalkMark
var chalks: Dictionary = {}
## The last LOG_MAX things this peer relayed or showed: {kind, pid, id} (the smoke reads it).
var events: Array = []
var wheel: SquadWheel = null
var feed: SquadFeed = null
var lineup: SquadIntro = null
## Tests: bodies by pid when there is no MapRoot.
var test_bodies: Dictionary = {}
var _last: Dictionary = {}          # "pid|kind" -> seconds of the last accepted ask (host / offline)
var _local_last: Dictionary = {}    # kind -> seconds of this player's last ask (so a client doesn't flood the host)
var _rtt_t: float = 0.0
var _cfg: Dictionary = {}


static func cfg() -> Dictionary:
	return GLData.table("squad_social")


## Makes the match's SquadSocial (and its wheel, feed and lineup) under `map`. Safe to call once per match.
static func attach(map_node: Node) -> SquadSocial:
	var s: SquadSocial = SquadSocial.new()
	s.name = NODE_NAME
	s.map = map_node
	map_node.add_child(s)
	return s


## The match's SquadSocial (null outside a match).
static func of(tree: SceneTree) -> SquadSocial:
	return tree.get_first_node_in_group(GROUP) as SquadSocial if tree != null else null


func _ready() -> void:
	add_to_group(GROUP)
	_cfg = cfg()
	GLBus.enemy_killed.connect(_on_killed)
	GLBus.player_downed.connect(_on_downed)
	GLBus.player_revived.connect(_on_revived)
	GLBus.round_started.connect(_on_round_started)
	ProfileSave.medal_awarded.connect(_on_medal)
	feed = SquadFeed.new()
	feed.name = "SquadFeed"
	feed.social = self
	add_child(feed)
	wheel = SquadWheel.new()
	wheel.name = "SquadWheel"
	wheel.social = self
	add_child(wheel)
	# PracticeSetup marks the profile later, on match_started. Avoid
	# covering its first interaction while the player is already in reach.
	if map != null and not map.has_node("PracticeSetup"):
		lineup = SquadIntro.new()
		lineup.name = "SquadIntro"
		add_child(lineup)
		lineup.begin()


func _exit_tree() -> void:
	for c: Array in [[GLBus.enemy_killed, _on_killed], [GLBus.player_downed, _on_downed], [GLBus.player_revived, _on_revived],
			[GLBus.round_started, _on_round_started], [ProfileSave.medal_awarded, _on_medal]]:
		var sig: Signal = c[0]
		if sig.is_connected(c[1] as Callable):
			sig.disconnect(c[1] as Callable)


# ================================================================== pure rules (unit-tested)

## Why a player can't gesture / chalk right now ("" = can). `s` = state_of(): downed, dead, spectating, carry, mantling.
static func block_reason(s: Dictionary) -> String:
	if bool(s.get("spectating", false)) or bool(s.get("dead", false)):
		return "out"
	if bool(s.get("downed", false)):
		return "downed"
	if bool(s.get("carry", false)):
		return "busy"   # a ladder, a zip line, a horse, the Sherman, the jet: the carrier has the body
	if bool(s.get("mantling", false)):
		return "busy"
	return ""


## The state block_reason() reads, from a body (a puppet on the host knows downed / spectating; the local body knows all).
static func state_of(p: Player, coop: CoopState = null) -> Dictionary:
	if p == null:
		return {"dead": true}
	var dead: bool = false
	var downed: bool = p.downed
	if coop != null and coop.players.has(p.player_id):
		dead = coop.is_dead(p.player_id)
		downed = downed or coop.is_downed(p.player_id)
	return {"downed": downed, "dead": dead, "spectating": p.spectating, "carry": p.carry != null, "mantling": p.mantling}


## Seconds left of a cooldown.
static func cooldown_left(last_t: float, now: float, cooldown: float) -> float:
	return maxf(0.0, last_t + cooldown - now)


## Whether `id` is on this identity's gesture wheel (and a known gesture).
static func gesture_allowed(identity: Dictionary, id: String) -> bool:
	return Cosmetics.known("gesture", id) and (identity.get("gestures", []) as Array).has(id)


## Whether `id` is one of this identity's quick-chat slots (and a known line). Never free text.
static func line_allowed(identity: Dictionary, id: String) -> bool:
	return Cosmetics.known("quick_chat", id) and (identity.get("quick_chat", []) as Array).has(id)


## The VO key a survivor speaks a quick-chat line with: qc_on_me + dutch -> qc_on_me_dutch.
static func vo_key(line_id: String, survivor: String) -> String:
	return "%s_%s" % [line_id, survivor]


static func line_text(line_id: String) -> String:
	return str(Cosmetics.row("quick_chat", line_id).get("text", ""))


static func gesture_row(id: String) -> Dictionary:
	return Cosmetics.row("gesture", id)


## "42 ms" / "-" for the scoreboard.
static func ping_text(ms: int) -> String:
	return "%d ms" % ms if ms >= 0 else "-"


## What a Vector3 from the wire has to be before anything uses it.
static func finite3(v: Variant) -> bool:
	return v is Vector3 and (v as Vector3).is_finite()


# ================================================================== numbers for the scoreboard

func row(pid: int) -> Dictionary:
	if not stats.has(pid):
		stats[pid] = {"kills": 0, "heads": 0, "downs": 0, "revives": 0, "medals": 0}
	return stats[pid]


func _on_killed(_enemy: StringName, limb: StringName, _weapon: StringName, by: int) -> void:
	if by <= 0:
		return
	var r: Dictionary = row(by)
	r["kills"] = int(r["kills"]) + 1
	if limb == &"head":
		r["heads"] = int(r["heads"]) + 1
	stats_changed.emit()


func _on_downed(pid: int) -> void:
	var r: Dictionary = row(pid)
	r["downs"] = int(r["downs"]) + 1
	stats_changed.emit()


func _on_revived(pid: int, by: int) -> void:
	if by > 0 and by != pid:
		var r: Dictionary = row(by)
		r["revives"] = int(r["revives"]) + 1
		stats_changed.emit()


func _on_medal(pid: int, _id: String) -> void:
	var r: Dictionary = row(pid)
	r["medals"] = int(r["medals"]) + 1
	stats_changed.emit()


## The Scoreboard's numbers for a pid ({} counts for anyone not seen yet).
func numbers(pid: int) -> Dictionary:
	return stats.get(pid, {"kills": 0, "heads": 0, "downs": 0, "revives": 0, "medals": 0})


## The ping to show for a pid: the host reads "host", a bot or an offline match nothing (-1), a client its measured ms.
func ping_of(pid: int) -> int:
	return int(rtt_ms.get(pid, -1))


func _process(delta: float) -> void:
	if Net.is_host() and Net.session != null:
		_rtt_t -= delta
		if _rtt_t <= 0.0:
			_rtt_t = float((_cfg.get("ping", {}) as Dictionary).get("rtt_every_s", 2.0))
			for pid: int in Net.human_pids():
				if pid != Net.local_player_id():
					var peer: int = Net.peer_of(pid)
					if peer > 1:
						Net._rpc_rtt_ping.rpc_id(peer, Time.get_ticks_msec())


## Host: a client answered a ping (Net._rpc_rtt_pong).
func on_rtt(pid: int, ms: int) -> void:
	var cap: int = int((_cfg.get("ping", {}) as Dictionary).get("rtt_cap_ms", 999))
	rtt_ms[pid] = clampi(ms, 0, cap)


## Client: the host's shared numbers.
func apply_rtt(d: Variant) -> void:
	if d is Dictionary:
		rtt_ms = {}
		for k: Variant in (d as Dictionary).keys():
			rtt_ms[int(k)] = int((d as Dictionary)[k])


## Host: the match numbers and the live chalk marks, for the state broadcast (a client that rejoined has counted and
## seen nothing: the numbers come from the host, the marks are made on any client that lacks one).
func net_state() -> Dictionary:
	var marks: Array = []
	for pid: Variant in chalks.keys():
		var m: ChalkMark = (chalks[pid] if is_instance_valid(chalks[pid]) else null) as ChalkMark
		if m != null and is_instance_valid(m) and not m.is_queued_for_deletion():
			marks.append([int(pid), m.chalk_id, m.spot, m.facing, m.rounds_seen])
	return {"s": stats, "c": marks}


## Client: the host's numbers (the host's count wins) and the marks this client has not got.
func apply_net(d: Variant) -> void:
	if not (d is Dictionary):
		return
	var shared: Variant = (d as Dictionary).get("s", null)
	if shared is Dictionary:
		var fresh: Dictionary = {}
		for k: Variant in (shared as Dictionary).keys():
			var src: Variant = (shared as Dictionary)[k]
			if src is Dictionary:
				var r: Dictionary = {}
				for f: String in ["kills", "heads", "downs", "revives", "medals"]:
					r[f] = int((src as Dictionary).get(f, 0))
				fresh[int(k)] = r
		if fresh != stats:
			stats = fresh
			stats_changed.emit()
	var marks: Variant = (d as Dictionary).get("c", null)
	if marks is Array:
		for e: Variant in marks:
			if not (e is Array) or (e as Array).size() < 5:
				continue
			var pid: int = int((e as Array)[0])
			var have: ChalkMark = (chalks.get(pid) if is_instance_valid(chalks.get(pid)) else null) as ChalkMark
			if have != null and is_instance_valid(have) and not have.is_queued_for_deletion():
				continue
			var m: ChalkMark = _make_chalk(pid, str((e as Array)[1]), (e as Array)[2] if (e as Array)[2] is Vector3 else Vector3.INF,
				(e as Array)[3] if (e as Array)[3] is Vector3 else Vector3.INF)
			if m != null:
				m.age_to(int((e as Array)[4]))


func _on_round_started(_n: int, _special: bool) -> void:
	for pid: Variant in chalks.keys():
		var m: ChalkMark = (chalks[pid] if is_instance_valid(chalks[pid]) else null) as ChalkMark
		if m == null or not is_instance_valid(m):
			chalks.erase(pid)
		elif not m.round_passed():
			chalks.erase(pid)


# ================================================================== the local player asks

func _me() -> int:
	return Net.local_player_id() if Net.is_online() else 1


func _local_body() -> Player:
	var m: MapRoot = map as MapRoot
	return m.player if m != null else null


func _now() -> float:
	return float(Time.get_ticks_msec()) / 1000.0


## The identity wheel of the local player (what the wheel shows and the host will accept).
func my_identity() -> Dictionary:
	return Net.identity(_me())


func _local_ready(kind: String, cd: float) -> String:
	var body: Player = _local_body()
	if body != null:
		var why: String = block_reason(state_of(body, Net.session.coop if Net.session != null else null))
		if why != "" and not (kind == "quick_chat" and why == "downed"):   # a downed player may still call for help
			return why
	if cooldown_left(float(_local_last.get(kind, -1000.0)), _now(), cd) > 0.0:
		return "cooldown"
	return ""


## Gesture `id` from the local player's wheel. Returns {ok, reason}.
func request_gesture(id: String) -> Dictionary:
	var gc: Dictionary = _cfg.get("gesture", {})
	if not gesture_allowed(my_identity(), id):
		return {"ok": false, "reason": "not on your wheel"}
	var why: String = _local_ready("gesture", float(gc.get("cooldown_s", 2.5)))
	if why != "":
		return {"ok": false, "reason": why}
	_local_last["gesture"] = _now()
	_send(&"net_by_gesture", [id], func() -> void: net_by_gesture(_me(), id))
	return {"ok": true, "reason": ""}


## Quick-chat line `id` from the local player's wheel.
func request_quick_chat(id: String) -> Dictionary:
	var qc: Dictionary = _cfg.get("quick_chat", {})
	if not line_allowed(my_identity(), id):
		return {"ok": false, "reason": "not on your wheel"}
	var why: String = _local_ready("quick_chat", float(qc.get("cooldown_s", 3.0)))
	if why != "":
		return {"ok": false, "reason": why}
	_local_last["quick_chat"] = _now()
	_send(&"net_by_quick_chat", [id], func() -> void: net_by_quick_chat(_me(), id))
	return {"ok": true, "reason": ""}


## Chalk the local player's equipped mark where they look. {ok, reason} (reason "egg" / "prompt" reads as the same
## "can't chalk here" to the player).
func request_chalk() -> Dictionary:
	var cc: Dictionary = _cfg.get("chalk", {})
	var why: String = _local_ready("chalk", float(cc.get("cooldown_s", 1.5)))
	if why != "":
		return {"ok": false, "reason": why}
	var body: Player = _local_body()
	if body == null or body.camera == null:
		return {"ok": false, "reason": "no view"}
	var h: Dictionary = view_hit(body.camera.global_position, -body.camera.global_basis.z, float(cc.get("range_m", 5.0)), body)
	if h.is_empty():
		_refuse("nothing")
		return {"ok": false, "reason": "nothing"}
	var verdict: String = ChalkRules.verdict(get_tree(), h["collider"] as Node, h["position"] as Vector3, cc)
	if verdict != "":
		_refuse(verdict)
		return {"ok": false, "reason": verdict}
	_local_last["chalk"] = _now()
	var pos: Vector3 = h["position"]
	var nrm: Vector3 = h["normal"]
	_send(&"net_by_chalk", [pos, nrm], func() -> void: net_by_chalk(_me(), pos, nrm))
	return {"ok": true, "reason": ""}


func _refuse(reason: String) -> void:
	chalk_refused.emit(reason)
	var hud: Node = get_tree().get_first_node_in_group(&"hud") if is_inside_tree() else null
	if hud != null and hud.has_method("show_banner"):
		hud.call("show_banner", "You can't chalk here." if reason != "nothing" else "Nothing close enough to chalk.", 1.4)
	AudioDirector.play_2d("deny", -8.0)


## A world ray: {position, normal, collider} or {}. The solid world only (an Interactable's area is not a surface).
func view_hit(from: Vector3, dir: Vector3, range_m: float, who: Node = null) -> Dictionary:
	var space: PhysicsDirectSpaceState3D = (map as Node3D).get_world_3d().direct_space_state if map is Node3D else null
	if space == null:
		return {}
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, from + dir.normalized() * range_m, int((_cfg.get("chalk", {}) as Dictionary).get("mask_world", 1)))
	if who is CollisionObject3D:
		q.exclude = [(who as CollisionObject3D).get_rid()]
	var r: Dictionary = space.intersect_ray(q)
	return r


## Client: ask the host. Host / offline: judge it here (`local`).
func _send(method: StringName, args: Array, local: Callable) -> void:
	if Net.is_online() and Net.is_client() and Net.session != null:
		Net.session.request_call(self, method, args)
	else:
		local.call()


# ================================================================== the host judges (net_by_*: the first argument is who asked)

func net_callable() -> Array:
	return ["net_by_gesture", "net_by_chalk", "net_by_quick_chat"]


func _body_of(pid: int) -> Player:
	if test_bodies.has(pid):
		return test_bodies[pid] as Player
	var m: MapRoot = map as MapRoot
	return m.players.get(pid) as Player if m != null else null


## Host / offline: `pid` asks for gesture `id`.
func net_by_gesture(pid: int, id: Variant) -> void:
	if not (id is String) or not _accepts(pid, "gesture"):
		return
	var gid: String = id
	if not gesture_allowed(Net.identity(pid), gid):
		return
	if block_reason(state_of(_body_of(pid), Net.session.coop if Net.session != null else null)) != "":
		return
	if not _cooled(pid, "gesture", float((_cfg.get("gesture", {}) as Dictionary).get("cooldown_s", 2.5))):
		return
	_relay(&"_net_gesture", [pid, gid])


## Host / offline: `pid` asks for its quick-chat line `id`.
func net_by_quick_chat(pid: int, id: Variant) -> void:
	if not (id is String) or not _accepts(pid, "quick_chat"):
		return
	var lid: String = id
	if not line_allowed(Net.identity(pid), lid):
		return
	var st: Dictionary = state_of(_body_of(pid), Net.session.coop if Net.session != null else null)
	if bool(st.get("spectating", false)) or bool(st.get("dead", false)):
		return
	if not _cooled(pid, "quick_chat", float((_cfg.get("quick_chat", {}) as Dictionary).get("cooldown_s", 3.0))):
		return
	_relay(&"_net_quick_chat", [pid, lid])


## Host / offline: `pid` asks to chalk at `pos` (the client's claim; the host looks for itself).
func net_by_chalk(pid: int, pos: Variant, _normal: Variant = null) -> void:
	if not finite3(pos) or not _accepts(pid, "chalk"):
		return
	var cc: Dictionary = _cfg.get("chalk", {})
	if cooldown_left(float(_last.get("%d|chalk" % pid, -1000.0)), _now(), float(cc.get("cooldown_s", 1.5)) * 0.85) > 0.0:
		return   # (the cheap check first: no ray for a spammer; _cooled below stamps the ask that passes)
	var p: Player = _body_of(pid)
	if p == null or p.head == null:
		return
	if block_reason(state_of(p, Net.session.coop if Net.session != null else null)) != "":
		return
	var at: Vector3 = pos
	var eye: Vector3 = p.head.global_position
	var range_m: float = float(cc.get("range_m", 5.0)) + float(cc.get("host_tolerance_m", 1.2))
	if eye.distance_to(at) > range_m:
		return
	var dir: Vector3 = (at - eye).normalized()
	var h: Dictionary = view_hit(eye, dir, eye.distance_to(at) + 0.4, p)
	if h.is_empty() or (h["position"] as Vector3).distance_to(at) > float(cc.get("host_tolerance_m", 1.2)):
		return
	if ChalkRules.verdict(get_tree(), h["collider"] as Node, h["position"] as Vector3, cc) != "":
		return
	if not _cooled(pid, "chalk", float(cc.get("cooldown_s", 1.5))):
		return
	var chalk_id: String = str(Net.identity(pid).get("chalk", Cosmetics.default_of("chalk")))
	if not Cosmetics.known("chalk", chalk_id):
		chalk_id = Cosmetics.default_of("chalk")
	_relay(&"_net_chalk", [pid, chalk_id, h["position"], h["normal"]])


func _accepts(pid: int, _kind: String) -> bool:
	if Net.is_online() and not Net.is_host():
		return false
	if Net.is_online():
		return Net.roster.has(pid) and not Net.is_bot_pid(pid)
	return pid == 1


func _cooled(pid: int, kind: String, cd: float) -> bool:
	var key: String = "%d|%s" % [pid, kind]
	var now: float = _now()
	if cooldown_left(float(_last.get(key, -1000.0)), now, cd * 0.85) > 0.0:   # (a little slack against the client's own clock)
		return false
	_last[key] = now
	return true


## Runs a presentation call here and, on the host, on every client.
func _relay(method: StringName, args: Array) -> void:
	callv(method, args)
	if Net.is_host() and Net.session != null:
		Net.session.world_call(self, method, args)


# ================================================================== every peer shows it

func _note(kind: String, pid: int, id: String) -> void:
	events.append({"kind": kind, "pid": pid, "id": id})
	if events.size() > LOG_MAX:
		events.pop_front()


func _net_gesture(pid: int, id: String) -> void:
	if not Cosmetics.known("gesture", id):
		return
	var p: Player = _body_of(pid)
	if p != null and not p.is_local and p.remote_body != null:
		p.remote_body.play_gesture(id)
	_note("gesture", pid, id)
	gesture_played.emit(pid, id)


func _net_chalk(pid: int, id: String, pos: Vector3, normal: Vector3) -> void:
	if _make_chalk(pid, id, pos, normal) != null:
		_note("chalk", pid, id)
		chalk_placed.emit(pid, id)


func _make_chalk(pid: int, id: String, pos: Vector3, normal: Vector3) -> ChalkMark:
	if not Cosmetics.known("chalk", id) or not finite3(pos) or not finite3(normal) or map == null:
		return null
	var old: ChalkMark = (chalks.get(pid) if is_instance_valid(chalks.get(pid)) else null) as ChalkMark
	if old != null and is_instance_valid(old):
		old.queue_free()
	var m: ChalkMark = ChalkMark.new()
	map.add_child(m)
	m.place(id, pos, normal, _cfg.get("chalk", {}), pid)
	chalks[pid] = m
	return m


func _net_quick_chat(pid: int, id: String) -> void:
	if not Cosmetics.known("quick_chat", id):
		return
	var text: String = line_text(id)
	var survivor: String = String(Net.character_of(pid))
	GLVO.play_local(StringName(vo_key(id, survivor)), pid)   # a line with no recording yet is a timed silence and a subtitle
	_note("quick_chat", pid, id)
	quick_chat_said.emit(pid, id, text)
