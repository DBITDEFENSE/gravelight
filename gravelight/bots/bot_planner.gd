class_name BotPlanner
extends Node
## The objective planner of one AI teammate (bots.json "local_ai"), a child of its BotBrain. Every
## `decide_every_s` it lists what the bot could set out to do right now (BotPlanner.gather): the power, the usual
## shopping (perks, wall guns, ammo, doors, the Crucible, boards), and sticking with the team. The easter egg moved
## out in Update 04 (T-067): every bot can work it now through BotEE / BotEEHub under the "Bot Easter-Egg Help"
## setting (the step list became the quest data's bot_task blocks), so this planner no longer lists egg steps.
## Each option has a score. In mode "local" a local LLM (LocalAI, Ollama) reads a short summary of the match and
## the option list and picks one id (structured output, the ids as an enum); otherwise, and whenever the model is
## offline, busy past its timeout or answers nonsense, the highest score wins. The pick becomes `directive`, which
## the brain turns into an errand (BotBrain._planner_errand) and executes; it reports back through
## on_errand_finished. Fights, revives and fleeing still come first in the brain.
## T-217: the brain is a setting (bot_ai_brain, BotConfig.resolve_brain): "builtin" runs no model at all and picks
## with learned_index (each option's score plus the adjustments trained from logged model answers, LEARNED_PATH);
## the Ollama tiers (small / small_cpu / large) ask a model and fall back to learned_index. Every model answer is
## logged (DECISIONS_PATH) so tools/bot_ai/train_planner.py can train the builtin brain from it.

const LEARNED_PATH: String = "res://data/gravelight/bot_planner_learned.json"
const DECISIONS_PATH: String = "user://bot_ai/decisions.jsonl"
static var _learned: Dictionary = {}

var brain: BotBrain
var squad: BotSquad
var use_llm: bool = false
var ai: LocalAI = null
var directive: Dictionary = {}
var options: Array[Dictionary] = []
var decisions: int = 0
var llm_picks: int = 0
var scripted_picks: int = 0
var history: PackedStringArray = []   # the last picks, "t source id"
var brain_name: String = "builtin"    # T-217: builtin / small / small_cpu / large

var _cfg: Dictionary = {}
var _t: float = 1.0
var _failed: Dictionary = {}          # option id -> squad time until it may be picked again
var _speak_t: float = 0.0
var _announced: bool = false
## T-237: what the model was last asked (the option ids and the built-in brain's pick then) and when (squad time).
var _asked_ids: Array = []
var _asked_fb: String = ""
var _asked_t: float = -INF
var asks_skipped: int = 0


func setup(b: BotBrain, s: BotSquad, llm: bool) -> void:
	brain = b
	squad = s
	use_llm = llm
	_cfg = BotConfig.cfg().get("local_ai", {})
	brain_name = "builtin"
	if use_llm:
		var machine: String = "medium" if DisplayServer.get_name() == "headless" else GLSettings.auto_detect_preset()
		brain_name = BotConfig.resolve_brain(str(GLSettings.values.get("bot_ai_brain", _cfg.get("brain_default", "auto"))), machine, GLSettings.is_web())
		use_llm = brain_name != "builtin"
	if use_llm:
		ai = LocalAI.new()
		ai.name = "LocalAI"
		add_child(ai)
		ai.setup(BotConfig.brain_cfg(_cfg, brain_name))
		ai.start()
	print("[planner] %s plans its own objectives (%s)" % [Net.display_name(brain.player.player_id), "local AI, brain %s" % brain_name if use_llm else "built-in brain"])


func _physics_process(delta: float) -> void:
	if brain == null or GameState.phase != GameState.Phase.PLAYING:
		return
	if brain.action == "crossroads" or brain.player.carry is LadderClimb:
		return # No competing shop searches across the map or between disconnected levels.
	if brain.player.downed or brain.player.spectating:
		directive = {}   # nothing to plan from the floor; a fresh pick once it is up again
		_t = 0.5
		return
	_speak_t -= delta
	_t -= delta
	if ai != null and not _announced and (ai.is_ready() or ai.state == LocalAI.State.OFFLINE):
		_announced = true
		_announce()
	var gone: bool = not directive.is_empty() and not is_instance_valid(directive.get("node"))
	if _t <= 0.0 or gone:
		_t = float(_cfg.get("decide_every_s", 4.0))
		_decide(gone)


## The brain's errand for `id` is over; a failure keeps that option out for fail_cooldown_s.
func on_errand_finished(id: String, ok: bool) -> void:
	if not ok:
		_failed[id] = squad.time() + float(_cfg.get("fail_cooldown_s", 25.0))
	if str(directive.get("id", "")) == id:
		directive = {}
	_t = minf(_t, 0.05)


func status_line() -> String:
	var src: String = ai.status_text() if ai != null else "scripted"
	return "planner [%s] picks: %d LLM / %d scripted, asks skipped %d, objectives done %d: %s" % [src, llm_picks, scripted_picks,
		asks_skipped, brain.objectives_done, str(directive.get("label", "-"))]


# ------------------------------------------------------------------ deciding

func _decide(force: bool) -> void:
	options = gather()
	decisions += 1
	if options.is_empty():
		directive = {}
		return
	var cur: String = str(directive.get("id", ""))
	var feats: Array = features(options, cur)
	var fb: int = learned_index(feats, learned())
	if ai != null and ai.is_ready() and options.size() > 1:   # T-217: one option is no choice: no model call
		var ids: Array = _ids(options)
		# T-237: the model is asked when there is something new to decide, not every decide_every_s. Each call runs
		# the model for about a second on the GPU the game is drawing with (the owner's log: 0.9 to 1.1 s an answer
		# in a match against 0.5 s idle), every 4 s, mostly to hear the same pick again.
		var now: float = squad.time()
		if not ask_due(force or directive.is_empty(), ids, _asked_ids, str(options[fb]["id"]), _asked_fb, now - _asked_t, float(_cfg.get("reask_every_s", 20.0)),
				float(_cfg.get("ask_gap_s", 8.0))):
			asks_skipped += 1
			if not ids.has(cur):
				_set_directive(options[fb], "scripted (the objective is gone)", "")
			return
		_asked_ids = ids.duplicate()
		_asked_fb = str(options[fb]["id"])
		_asked_t = now
		var row: Dictionary = _decision_row(feats, cur)
		var sent: bool = ai.ask(_messages(cur), reply_schema(ids), func(reply: Variant, ms: int) -> void: _on_reply(reply, ms, ids, row))
		if not sent and (force or directive.is_empty()):
			_set_directive(options[fb], "scripted (model busy)", "")
		elif sent and (force or directive.is_empty()):
			_set_directive(options[fb], "scripted (while the model thinks)", "")
		return
	_set_directive(options[fb], "scripted", "")


## T-237 (pure, unit-tested): is the model asked at this decision? Yes when the bot has no objective (or lost
## it). Otherwise not within `gap_s` of the last ask; after that, when the options on offer changed (an id came or
## went), when the built-in brain's own pick changed since the last ask (the situation moved enough to change its
## mind), or `reask_s` after the last ask. Between asks the model's last pick stands.
static func ask_due(need_now: bool, ids: Array, asked_ids: Array, fb_id: String, asked_fb: String, since_s: float, reask_s: float, gap_s: float = 0.0) -> bool:
	if need_now:
		return true
	if since_s < gap_s:
		return false
	if since_s >= reask_s or fb_id != asked_fb or ids.size() != asked_ids.size():
		return true
	for id: Variant in ids:
		if not asked_ids.has(id):
			return true
	return false


func _on_reply(reply: Variant, ms: int, ids: Array, row: Dictionary = {}) -> void:
	if brain == null or not is_instance_valid(brain):
		return
	var i: int = choice_index(reply, ids)
	if i < 0:
		return   # nonsense: the scripted pick stands until the next decision
	if not row.is_empty() and bool(_cfg.get("log_decisions", true)):
		row["pick"] = i
		row["ms"] = ms
		log_decision(row, DECISIONS_PATH, int(_cfg.get("log_max_mb", 20)))
	var id: String = str(ids[i])
	for o: Dictionary in options:
		if str(o["id"]) == id and is_instance_valid(o.get("node")):
			var say: String = str((reply as Dictionary).get("say", "")).strip_edges() if reply is Dictionary else ""
			_set_directive(o, "local AI %d ms" % ms, say)
			return


func _set_directive(o: Dictionary, source: String, say: String) -> void:
	if source.begins_with("local AI"):
		llm_picks += 1
	else:
		scripted_picks += 1
	var changed: bool = str(o.get("id", "")) != str(directive.get("id", ""))
	directive = o
	if not changed:
		return
	var line: String = "%.0fs %s -> %s (%s)" % [squad.time(), source, str(o["id"]), str(o.get("label", ""))]
	history.append(line)
	if history.size() > 24:
		history.remove_at(0)
	print("[planner] %s: %s" % [Net.display_name(brain.player.player_id), line])
	if say != "" and bool(_cfg.get("speak", true)) and _speak_t <= 0.0:
		_speak_t = float(_cfg.get("speak_cooldown_s", 22.0))
		_say(say.left(90))


func _say(text: String) -> void:
	var spk: StringName = GLVO.CHARACTER_SPEAKERS.get(brain.player.character_id, &"DUT")
	GLBus.vo_line_started.emit(&"BOT_AI", spk, text, maxf(2.2, float(text.length()) * 0.07))


func _announce() -> void:
	if ai == null:
		return
	var who: String = Net.display_name(brain.player.player_id)
	if ai.is_ready():
		_say("[%s is on local AI: %s]" % [who, ai.model])
	else:
		_say("[Local AI offline (%s): %s plans on its own]" % [ai.last_error.left(40), who])


static func _scores(opts: Array[Dictionary]) -> Array:
	var out: Array = []
	for o: Dictionary in opts:
		out.append(float(o.get("score", 0.0)))
	return out


static func _ids(opts: Array[Dictionary]) -> Array:
	var out: Array = []
	for o: Dictionary in opts:
		out.append(str(o["id"]))
	return out


## The scripted pick: the best score, the current objective with a small bonus so it isn't dropped for a near
## tie (pure, unit-tested). -1 when empty.
static func fallback_index(scores: Array, ids: Array, current: String, stickiness: float = 8.0) -> int:
	var best: int = -1
	var best_s: float = -INF
	for i: int in scores.size():
		var s: float = float(scores[i]) + (stickiness if i < ids.size() and str(ids[i]) == current else 0.0)
		if s > best_s:
			best_s = s
			best = i
	return best


## T-217: what the builtin brain sees of each option (pure): its kind, its score, its distance, and whether it is
## the current objective.
static func features(opts: Array[Dictionary], current: String) -> Array:
	var out: Array = []
	for o: Dictionary in opts:
		out.append({"id": str(o.get("id", "")), "kind": str(o.get("kind", "")), "score": snappedf(float(o.get("score", 0.0)), 0.01),
			"dist": snappedf(float(o.get("dist", 0.0)), 0.1), "cur": str(o.get("id", "")) == current})
	return out


## The builtin brain's pick (pure, unit-tested): the best of score_scale * score + kind_bias[kind] + dist_w * dist
## (+ current_bonus for the current objective). With no trained file (score_scale 1, no biases, current_bonus 8)
## this is exactly fallback_index. -1 when empty.
static func learned_index(feats: Array, w: Dictionary) -> int:
	var scale: float = float(w.get("score_scale", 1.0))
	var bias: Dictionary = w.get("kind_bias", {})
	var dist_w: float = float(w.get("dist_w", 0.0))
	var cur_bonus: float = float(w.get("current_bonus", 8.0))
	var best: int = -1
	var best_u: float = -INF
	for i: int in feats.size():
		var f: Dictionary = feats[i]
		var u: float = scale * float(f["score"]) + float(bias.get(str(f["kind"]), 0.0)) + dist_w * float(f["dist"]) + (cur_bonus if bool(f["cur"]) else 0.0)
		if u > best_u:
			best_u = u
			best = i
	return best


## The trained adjustments (LEARNED_PATH), loaded once; the plain scores when the file is missing.
static func learned() -> Dictionary:
	if _learned.is_empty():
		var f: FileAccess = FileAccess.open(LEARNED_PATH, FileAccess.READ)
		var d: Variant = JSON.parse_string(f.get_as_text()) if f != null else null
		_learned = d as Dictionary if d is Dictionary else {"score_scale": 1.0}
	return _learned


## One training row: the match state now and every option's features; the pick and the latency come with the reply.
func _decision_row(feats: Array, current: String) -> Dictionary:
	var p: Player = brain.player
	var dir: ZombieDirector = squad.director()
	return {"v": 1, "t": snappedf(squad.time(), 0.1), "map": str(squad.map.name) if squad.map != null else "",
		"round": RoundManager.current_round, "fighting": RoundManager.state == RoundManager.State.ROUND,
		"zombies": dir.active_zombies().size() if dir != null else 0, "power": GameState.power_on,
		"hp": snappedf(p.hp / maxf(1.0, p.max_hp), 0.01), "scrip": Economy.get_scrip(p.player_id),
		"player_bot": brain.is_player_bot, "model": ai.model if ai != null else "", "brain": brain_name,
		"cur": current, "opts": feats}


## Appends `row` as one JSON line to `path` (made if missing); skipped once the file holds `max_mb`. True when written.
static func log_decision(row: Dictionary, path: String, max_mb: int) -> bool:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(path.get_base_dir()))
	var f: FileAccess = FileAccess.open(path, FileAccess.READ_WRITE) if FileAccess.file_exists(path) else FileAccess.open(path, FileAccess.WRITE)
	if f == null:
		return false
	if f.get_length() > max_mb * 1024 * 1024:
		return false
	f.seek_end()
	f.store_line(JSON.stringify(row))
	return true


## The option a model reply names: {"choice": "<id>"} exactly, case-insensitively, or by its 1-based number
## (pure, unit-tested). -1 when it names nothing on the list.
static func choice_index(reply: Variant, ids: Array) -> int:
	if not reply is Dictionary:
		return -1
	var c: String = str((reply as Dictionary).get("choice", "")).strip_edges()
	if c == "":
		return -1
	var i: int = ids.find(c)
	if i >= 0:
		return i
	for k: int in ids.size():
		if str(ids[k]).to_lower() == c.to_lower():
			return k
	if c.is_valid_int() and int(c) >= 1 and int(c) <= ids.size():
		return int(c) - 1
	return -1


## The JSON schema for a reply: the option ids as an enum, and a short remark.
static func reply_schema(ids: Array) -> Dictionary:
	return {"type": "object", "properties": {"choice": {"type": "string", "enum": ids}, "say": {"type": "string"}},
		"required": ["choice", "say"]}


const SYSTEM_PROMPT: String = """You are %s, a survivor in GRAVELIGHT, a round-based co-op zombie game like Call of Duty Zombies, fighting next to a human teammate. You decide what you set out to do next; your body handles walking, aiming and shooting, and always fights back, revives and flees on its own.
Your goals, in order: stay alive and keep the team alive; turn the power on; buy perks and better guns with your own Scrip; rebuild boards. The easter egg is handled by the squad's easter-egg help, not by you.
Keep your current objective unless it is finished, impossible, or a clearly better one appeared. Regroup with the team when the human is hurt or swarmed. Do not spend Scrip the next quest step needs.
Each option shows a suggested priority score; higher is usually better.
Reply only with JSON: {"choice": "<one option id>", "say": "<a short in-character remark, at most 12 words>"}."""


## T-071: the system prompt when the planner plans for the player bot (the human handed their survivor over).
const PLAYER_BOT_PROMPT: String = """You are %s, the survivor a human handed to you in GRAVELIGHT, a round-based zombie game like Call of Duty Zombies; they watch while you play. You decide what to set out to do next between fights; your body trains the horde round the map's loop, aims, shoots, revives and flees on its own. The AI teammates follow you.
Your goals, in order: stay alive (you are the one the run depends on); turn the power on; buy perks (Ironhide first), a better gun, Crucible upgrades and ammo with your own Scrip; open only the doors you need. The easter egg is handled by the squad's easter-egg help, not by you.
Keep your current objective unless it is finished, impossible, or a clearly better one appeared. Never leave a big horde to shop. Each option shows a suggested priority score; higher is usually better.
Reply only with JSON: {"choice": "<one option id>", "say": "<a short in-character remark, at most 12 words>"}."""


func _messages(current: String) -> Array:
	var who: String = Net.display_name(brain.player.player_id)
	return [
		{"role": "system", "content": (PLAYER_BOT_PROMPT if brain.is_player_bot else SYSTEM_PROMPT) % who},
		{"role": "user", "content": build_prompt(_state_lines(), options, current)},
	]


## The user turn: the match state, then the options (pure, unit-tested).
static func build_prompt(state_lines: PackedStringArray, opts: Array[Dictionary], current: String) -> String:
	var lines: PackedStringArray = state_lines.duplicate()
	lines.append("Current objective: %s" % (current if current != "" else "none"))
	lines.append("Options:")
	for o: Dictionary in opts:
		lines.append("- %s: %s [score %d]" % [str(o["id"]), str(o.get("label", "")), int(round(float(o.get("score", 0.0))))])
	lines.append("Pick one option id.")
	return "\n".join(lines)


func _state_lines() -> PackedStringArray:
	var out: PackedStringArray = []
	var p: Player = brain.player
	var dir: ZombieDirector = squad.director()
	var alive: int = dir.active_zombies().size() if dir != null else 0
	var phase: String = "fighting" if RoundManager.state == RoundManager.State.ROUND else "break between rounds"
	out.append("Map: %s. Round %d (%s, %d zombies up, %d still to come). Power: %s." % [squad.map.display_name,
		RoundManager.current_round, phase, alive, RoundManager.to_spawn, "on" if GameState.power_on else "off"])
	var guns: PackedStringArray = []
	for w: WeaponInstance in p.weapons.slots:
		guns.append("%s (%d/%d)" % [w.display_name(), w.mag, w.reserve])
	var perks: PackedStringArray = []
	for pk: Variant in PerkManager.owned(p.player_id):
		perks.append(PerkManager.display_name(StringName(pk)))
	out.append("You: health %d/%d, Scrip %d, guns %s, perks %s." % [int(p.hp), int(p.max_hp), Economy.get_scrip(p.player_id),
		", ".join(guns), ", ".join(perks) if not perks.is_empty() else "none"])
	for q: Player in squad.all_players():
		if q == p:
			continue
		var st: String = "spectating" if q.spectating else ("DOWN" if q.downed else "standing")
		out.append("%s (%s): %s, health %d, %d m away." % [Net.display_name(q.player_id), "bot" if q.is_bot else "human",
			st, int(q.hp), int(brain.flat_distance(q.global_position))])
	for qid: StringName in QuestManager.quest_ids():
		var done: int = 0
		var total: int = 0
		var active: PackedStringArray = []
		for step: Variant in QuestManager.steps_of(qid):
			var sid: StringName = StringName(str((step as Dictionary)["id"]))
			total += 1
			if QuestManager.is_step_done(qid, sid):
				done += 1
			elif QuestManager.is_active(qid, sid):
				active.append(String(sid))
		var state: String = "complete" if QuestManager.is_complete(qid) else "%d/%d steps done, active: %s" % [done, total, ", ".join(active) if not active.is_empty() else "none"]
		out.append("Quest \"%s\": %s." % [QuestManager.display_name_of(qid), state])
	return out


# ------------------------------------------------------------------ the options

## Everything the bot could set out to do now, best score first, at most max_options (the current one kept).
func gather() -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	_power_option(out)
	var me: Vector3 = brain.player.global_position
	# Crossroads spans nearly 500 m. Use the configured squad shopping
	# radius there. The power, marked tasks and missions plan separately.
	var radius_mult := 1.0 if brain.player.has_meta(&"deep") else 6.0
	for c: Dictionary in brain.errand_candidates(me, radius_mult):
		var o: Dictionary = c.duplicate()
		o["id"] = "%s:%s" % [str(c["kind"]), String((c["node"] as Node).name)]
		out.append(o)
	out.append(_follow_option())
	# drop the ones that just failed, keep the best of any duplicate id, best first
	var by_id: Dictionary = {}
	for o2: Dictionary in out:
		var id: String = str(o2["id"])
		if float(_failed.get(id, -INF)) > squad.time():
			continue
		if not by_id.has(id) or float(o2["score"]) > float((by_id[id] as Dictionary)["score"]):
			by_id[id] = o2
	var sorted: Array[Dictionary] = []
	for v: Variant in by_id.values():
		sorted.append(v as Dictionary)
	sorted.sort_custom(func(a: Dictionary, b: Dictionary) -> bool: return float(a["score"]) > float(b["score"]))
	var cap: int = int(_cfg.get("max_options", 9))
	if sorted.size() > cap:
		var cur: String = str(directive.get("id", ""))
		var keep: Array[Dictionary] = sorted.slice(0, cap)
		for o3: Dictionary in sorted.slice(cap):
			if str(o3["id"]) == cur:
				keep[cap - 1] = o3
		sorted = keep
	for o4: Dictionary in sorted:
		var n: Node3D = (o4.get("node") if is_instance_valid(o4.get("node")) else null) as Node3D
		o4["dist"] = brain.flat_distance(n.global_position) if n != null and is_instance_valid(n) else 0.0
		if n != null and str(o4["kind"]) != "follow":
			o4["label"] = "%s (%d m)" % [str(o4.get("label", "")), int(float(o4["dist"]))]
	return sorted


func _egg_score() -> float:
	return float(_cfg.get("egg_score", 70.0))


func _dist_cost(n: Node3D) -> float:
	return brain.flat_distance(n.global_position) * 0.25


## A use/radio/switchboard/crate option at `node` (reachable stand point required), or the door in the way.
func _use_option(out: Array[Dictionary], id: String, node: Node3D, score: float, label: String, ctx: Dictionary, kind: String = "use") -> void:
	var sp: Vector3 = brain.stand_point(node)
	if sp == Vector3.INF:
		_blocked(out, node, score - 4.0, label)
		return
	var o: Dictionary = {"id": id, "kind": kind, "node": node, "stand": sp, "score": score - _dist_cost(node), "label": label}
	o.merge(ctx)
	out.append(o)


## The closed door that most likely stands between the bot and `goal`: affordable, usable now, its near side
## reachable, and nearest the goal. Offered just under the objective it unblocks.
func _blocked(out: Array[Dictionary], goal: Node3D, score: float, why: String) -> void:
	if brain.is_player_bot:
		return   # T-071: the player bot's doors are the economy's (the power's door, the doors its loops need)
	var me: Player = brain.player
	var scrip: int = Economy.get_scrip(me.player_id)
	var best: BuyDoor = null
	var best_d: float = INF
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		var d: BuyDoor = n as BuyDoor
		if d == null or d.is_open or not d.can_interact(me) or scrip < d.cost:
			continue
		if not brain.reachable(BotBrain._door_side(d, me.global_position)):
			continue
		var dd: float = Vector2(d.global_position.x - goal.global_position.x, d.global_position.z - goal.global_position.z).length()
		if dd < best_d:
			best_d = dd
			best = d
	if best != null:
		out.append({"id": "door:%s" % best.name, "kind": "door", "node": best, "score": score - _dist_cost(best),
			"label": "open the %s (%d Scrip): it is in the way to: %s" % [BotBrain.door_label(best), best.cost, why]})


func _power_option(out: Array[Dictionary]) -> void:
	if GameState.power_on:
		return
	var egg_needs: bool = false
	for qid: StringName in QuestManager.quest_ids():
		for step: Variant in QuestManager.steps_of(qid):
			var sd: Dictionary = step as Dictionary
			if str(sd.get("type", "")) == "flag" and str((sd.get("params", {}) as Dictionary).get("flag", "")) == "power_on" \
					and QuestManager.is_active(qid, StringName(str(sd["id"]))):
				egg_needs = true
	var score: float = _egg_score() + 10.0 if egg_needs else (52.0 if RoundManager.current_round >= 2 else 34.0)
	for n: Node in get_tree().get_nodes_in_group(&"power_switch"):
		var ps: PowerSwitch = n as PowerSwitch
		if ps != null and ps.can_interact(brain.player):
			_use_option(out, "power:%s" % ps.name, ps, score, "throw the power switch (perks, the Crucible and powered doors need it)", {})


func _follow_option() -> Dictionary:
	var h: Player = squad.human()
	var score: float = float(_cfg.get("follow_score", 12.0))
	var label: String = "stick with the team and fight"
	if brain.is_player_bot:
		return {"id": "follow", "kind": "follow", "node": brain.player, "score": score + 10.0, "label": "keep training the horde round the loop"}
	if h != null and not h.spectating:
		var near: int = 0
		var dir: ZombieDirector = squad.director()
		if dir != null:
			for z: Zombie in dir.active_zombies():
				if z.global_position.distance_to(h.global_position) < 7.0:
					near += 1
		score += minf(float(near) * 7.0, 55.0)
		if h.hp < h.max_hp * 0.5:
			score += 20.0
		label = "regroup with %s and fight (%d zombies near them, health %d)" % [Net.display_name(h.player_id), near, int(h.hp)]
	return {"id": "follow", "kind": "follow", "node": h if h != null else brain.player, "score": score, "label": label}
