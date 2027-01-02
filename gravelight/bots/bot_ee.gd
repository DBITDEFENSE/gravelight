class_name BotEE
extends RefCounted
## One bot's easter-egg work (Update 04 section 5, T-067): at most one task at a time, a quest step's `bot_task`
## (BotEECatalog), started by the player (BotSquad.ee_assign: the Objectives tab, a map mark, the ping key, the dev
## console) or, in Full Partner mode, picked by BotEEHub. The brain's utility action "ee_task" (actions.json) runs it;
## its input is value(): 0 while paused (threat, a teammate down, the round ending, the player away from a final
## step) or waiting, so the bot fights / revives / follows meanwhile and comes back ("Back to it.").
##
## Each task type has a pure planner (plan_<type>: a world snapshot in, one move out, unit-tested with fakes in
## test_bot_ee.gd) and this class carries the move out with the brain's layers (BotTasks errands for walking and
## using, BotAim for shots, the locomotion layer for holding and escorting):
##   collect           take each eligible target (not counted yet, found, not claimed by a teammate), nearest first
##   interact_sequence one use (the power switch), or the step's ordered inputs (radio frequencies, switchboard
##                     jacks) from the quest itself, never a guess; commit "last_input" leaves the last one to the player
##   shoot_target      one target (the Chapel bell with an upgraded gun, then hold the Chapel while it is lit), a
##                     sequence (the Four Bells in the melody's order: only ever the bell the sequence expects next,
##                     unless the player marked that bell themselves), or a moving target (Herr Tamtam, then his shard)
##   hold_zone         stand in the zone: a charging pylon's ring (attuning one only with the player close), the
##                     Heartstorm while it runs (the start is the player's)
##   carry             fetch the item or the parts, then deliver them (the key to the altar, the shard to the
##                     Crucible, the parts to the workbench); the Crucible only when the quest is ready for it, so a
##                     bot never hands its gun to the forge by mistake
##   kill_with_weapon  take the weapon (the Totenglocke from the bench) and kill near the spot with it
##   escort            cover the player while they do a player-only step
##   turn_key          stand at its key and turn it only once the player is at (or has turned) the other one
## The never-sequence-break rule lives in the planners (BotEECatalog.safe_input / commit_blocked / is_risky) and in
## shot_allowed(): a quest shootable reacts to this bot's bullet only when it is the one the plan aims at this frame.

var brain: BotBrain
var player: Player
var hub: BotEEHub = null
## {qid, sid, def, type, ordered, source, focus, stage, t0, paused, paused_t, picked, inputs, cur, said}
var task: Dictionary = {}
var done_count: int = 0
var failed_count: int = 0
var history: PackedStringArray = []

var _plan: Dictionary = {}
var _errand: Dictionary = {}
var _claim_key: String = ""
var _shoot_target: Node = null
var _shoot_frame: int = -1
var _forced: Dictionary = {}          # {"weapon": [ids]} or {"upgraded": true}
var _last_tick: float = -INF
var _line_t: Dictionary = {}          # category -> squad time it was said
var _failed_nodes: Dictionary = {}    # instance id -> squad time it may be tried again
var _fail_count: Dictionary = {}      # instance id -> failures this task (3: given up)
var _hold_t: float = 0.0
var _vantage: Dictionary = {}         # instance id -> Vector3
var _replan: bool = true
var _round_end_skip: int = -1         # the round whose dragging end no longer pauses the task


func setup(b: BotBrain) -> void:
	brain = b
	player = b.player


## U08 (T-131): holding a zone that keeps the round open (a charging pylon, a running holdout): nothing may pull the
## bot off it (the agent's trainer would leave the pylon empty and the round could never end).
func holding_now() -> bool:
	if not active() or str(_plan.get("do", "")) != "hold":
		return false
	var n: Node = _plan.get("node") as Node
	if n is Pylon:
		return (n as Pylon).state == Pylon.State.CHARGING
	return true


func active() -> bool:
	return not task.is_empty()


func _now() -> float:
	return brain.squad.time()


func _cfg() -> Dictionary:
	return BotEECatalog.cfg()


# ================================================================== start / stop

## Takes on a step. `as_kind` "escort" = a player-only step: cover the player while they do it.
func start(qid: StringName, sid: StringName, t: Dictionary, ordered: bool, source: String, focus: Node = null, as_kind: String = "task") -> void:
	if active():
		_release()
	var escort: bool = as_kind == "escort"
	task = {"qid": qid, "sid": sid, "def": t, "type": "escort" if escort else str(t.get("type", "")), "ordered": ordered, "source": source,
		"focus": focus, "stage": "escort" if escort else "run", "t0": _now(), "paused": "", "paused_t": 0.0, "picked": 0, "inputs": 0, "said": {}}
	_plan = {}
	_errand = {}
	_replan = true
	_failed_nodes.clear()
	_fail_count.clear()
	_vantage.clear()   # T-181: a target's vantage (or its INF "none found") is this task's: it kept every later try "unreachable"
	_log("start %s/%s (%s, %s%s)" % [qid, sid, task["type"], source, ", ordered" if ordered else ""])
	_announce_start()


## Drops the task (`why` for the log; `say` the interrupted line).
func cancel(why: String = "cancelled", say: bool = false) -> void:
	if not active():
		return
	_log("cancel %s/%s: %s" % [task["qid"], task["sid"], why])
	if say:
		_say("EE_INTERRUPTED", true)
	_release()
	task = {}
	_plan = {}


func _finish(ok: bool, code: String = "") -> void:
	if not active():
		return
	var t: Dictionary = task
	if ok:
		done_count += 1
		_log("done %s/%s" % [t["qid"], t["sid"]])
		if QuestManager.is_step_done(t["qid"], t["sid"]) or int(t.get("picked", 0)) > 0 or int(t.get("inputs", 0)) > 0:
			_say("EE_DONE", true)
	else:
		failed_count += 1
		_log("stopped %s/%s: %s" % [t["qid"], t["sid"], code])
		if bool(t.get("ordered", false)) and code != "" and code != "locked":
			_say(BotEECatalog.cant_category(code), true)
	if hub != null:
		hub.on_task_finished(brain, t, ok, code)
	_release()
	task = {}
	_plan = {}


func _release() -> void:
	if _claim_key != "":
		brain.squad.blackboard.release(_claim_key, player.player_id)
		_claim_key = ""
	_errand = {}
	_shoot_target = null
	_forced = {}


## perf (Map 1): the same line again within LOG_REPEAT_S is not logged again. A Full Partner bot sent to Kaltenbrunn's
## power switch behind a door it can't pay for yet retries every physics tick ("can't reach Hauptschalter": 60 prints a
## second for minutes, ~0.4 ms each with the log file); the retries themselves are unchanged.
const LOG_REPEAT_S: float = 5.0
var _last_log: String = ""
var _last_log_t: float = -INF


static func log_due(s: String, last: String, last_t: float, now: float) -> bool:
	return s != last or now - last_t >= LOG_REPEAT_S


func _log(s: String) -> void:
	if not log_due(s, _last_log, _last_log_t, _now()):
		return
	_last_log = s
	_last_log_t = _now()
	history.append("%.0fs %s" % [_now(), s])
	if history.size() > 16:
		history.remove_at(0)
	print("[ee] %s: %s" % [Net.display_name(player.player_id), s])


# ================================================================== the brain's hooks

## The utility input (actions.json ee_task): 0 = nothing to do now.
func value() -> float:
	# T-181: the egg's final step (the Heartstorm, which the agent starts as the player) beats the plan's gates: the
	# squad stood at the heart for 25 game minutes while the agent, downed out of its Ironhide, kept walking off in
	# each break to a perk it never reached, so the egg never ended
	var final_step: bool = active() and bool((task.get("def", {}) as Dictionary).get("final", false))
	if brain != null and brain.is_player_bot and active() and not final_step and not AgentPlan.egg_may_work_now(brain):
		return 0.0   # T-086: the agent's egg work keeps to the breaks until its plan says it can afford a round
	if brain != null and brain.is_player_bot and active() and not final_step and not holding_now() and AgentPlan.buy_first(brain):
		return 0.0   # U10 (T-163): the plan's purchase takes this break (Ironhide before the next pylon)
	if not active() or str(task.get("paused", "")) != "":
		return 0.0
	var d: String = str(_plan.get("do", ""))
	if d == "wait" or d == "":
		return 0.0
	var ty: String = "hold_zone" if d == "hold" else str(task["type"])
	return BotEECatalog.task_value(ty, _cfg())


## Every think (~5 Hz): the step's state, the pause rule and a fresh plan.
func tick_think(now: float) -> void:
	if not active():
		return
	var resumed_from_down: bool = now - _last_tick > 2.0 and _last_tick > -INF
	_last_tick = now
	var qid: StringName = task["qid"]
	var sid: StringName = task["sid"]
	if QuestManager.is_step_done(qid, sid):
		_finish(true)
		return
	if not QuestManager.is_active(qid, sid):
		_finish(false, "locked")
		return
	var was: String = str(task.get("paused", ""))
	var ps: Dictionary = _pause_state()
	ps["was"] = was
	var why: String = BotEECatalog.pause_reason(ps, _cfg())
	if why == "" and was != "" and now - float(task.get("paused_t", now)) < float((_cfg().get("pause", {}) as Dictionary).get("min_pause_s", 3.0)):
		why = was   # a pause lasts a moment at least (no flicker between fighting and the task)
	if why != was:
		if was == "shopping":
			_shop_ended(now)   # U10 T-172: however it ended (a fight cut in), the cooldown starts now
		task["paused"] = why
		if why == "shopping":
			_shop_scrip0 = Economy.get_scrip(player.player_id)
		if why != "":
			task["paused_t"] = now
			_log("paused (%s)%s" % [why, (" to " + _shop_label) if why == "shopping" else ""])
			if why == "player_away":
				_say("EE_WAIT_PLAYER", false)
			else:
				_say("EE_INTERRUPTED", false)
		else:
			_log("resumed")
			_say("EE_RESUME", false)
	elif resumed_from_down and why == "":
		_say("EE_RESUME", false)
	if why != "" and str(task.get("source", "")) == "full" and now - float(task.get("paused_t", now)) > float((_cfg().get("pause", {}) as Dictionary).get("full_drop_after_s", 60.0)):
		cancel("paused too long")
		return
	# U10 (T-163): no errand finished for wait_timeout_s (not "a wait moment in a task older than that": the drummer's
	# crate pulls wait out each offered gun between pulls and were cancelled mid-series; nor "waiting the whole time":
	# a bot flipping between an unreachable cylinder and a wait kept a side quest for eight rounds)
	if now - float(task.get("prog_t", task.get("t0", now))) > float(_cfg().get("wait_timeout_s", 150.0)) and str(_plan.get("do", "")) == "wait" and str(task.get("source", "")) == "full":
		cancel("nothing to do")
		return
	if str(task["type"]) == "escort" and str(task.get("source", "")) == "full" and hub != null:
		# Full Partner covers the player at a player-only step while they are at it; they walked off: done
		var a: Vector3 = hub.step_anchor(qid, sid, task["def"])
		var h: Player = brain.squad.human()
		if a != Vector3.INF and (h == null or not is_instance_valid(h) or _flat(h.global_position, a) > float(_cfg().get("presence_m", 20.0))):
			cancel("the player left")
			return
	_refresh_plan()


## U10 T-172 + review fix: does a round stalled `stalled` s on its last zombies pause a Full Partner errand for the
## hunt? From ee_pause_after_s, for ee_pause_max_s at most (a hunt that never gets there, the hunters pacing a fence,
## no longer holds the errand all round; the round_end_max_s rule then lets it resume).
static func hunt_pause_on(stalled: float, hcfg: Dictionary) -> bool:
	var after: float = float(hcfg.get("ee_pause_after_s", 45.0))
	return stalled >= after and stalled < after + float(hcfg.get("ee_pause_max_s", 120.0))


func _pause_state() -> Dictionary:
	var down: bool = false
	if Net.session != null:
		for p: Player in brain.squad.all_players():
			if p != player and is_instance_valid(p) and not p.spectating and Net.session.coop.is_downed(p.player_id):
				down = true
	var left: int = -1
	# U10 T-172: a round stalled on its last zombies for hunt_pause_after_s: a Full Partner errand (not a hold) waits
	# while this bot joins the hunt (the egg errands kept every bot away while the agent alone failed to reach it)
	var hunt_pause: bool = str(task.get("source", "")) == "full" and str(task["type"]) != "hold_zone" and not brain.is_player_bot \
		and hunt_pause_on(brain.squad.hunt_stalled_s(), BotAIData.combat("hunt") as Dictionary)
	if hunt_pause:
		left = 1
	elif EggMode.on():
		pass   # T-181 Easter Egg Mode: every round "ends" with a crawler or two up; the work never pauses for it
	elif RoundManager.state == RoundManager.State.ROUND and RoundManager.to_spawn <= 0 and brain.squad.director() != null and _round_end_skip != RoundManager.current_round:
		left = brain.squad.director().active_zombies().size()
		# a round that drags on (the last zombie stuck somewhere): back to the task after round_end_max_s
		if str(task.get("paused", "")) == "round_end" and _now() - float(task.get("paused_t", _now())) > float((_cfg().get("pause", {}) as Dictionary).get("round_end_max_s", 20.0)):
			_round_end_skip = RoundManager.current_round
			left = -1
	var away: bool = false
	var t: Dictionary = task["def"]
	var wait_over: bool = hub != null and hub.final_wait_over(task["qid"], task["sid"])   # T-086
	if bool(t.get("final", false)) and not bool(task.get("ordered", false)) and str(task["type"]) != "escort" and not wait_over:
		var a: Vector3 = anchor()
		var h: Player = brain.squad.human()
		if a != Vector3.INF and h != null and is_instance_valid(h):
			away = h.spectating or _flat(h.global_position, a) > float(_cfg().get("presence_m", 20.0)) * 1.5
	var shop: bool = false
	var sb: Dictionary = _cfg().get("shop_break", {})
	if str(task.get("paused", "")) == "shopping":
		var el: float = _now() - float(task.get("paused_t", _now()))
		shop = (el < float(sb.get("seconds", 20.0)) or (_shop_errand() and el < float(sb.get("max_s", 50.0)))) and not _shop_idle_over()
	elif _pre_hold_shop_due(sb):
		shop = true   # (it probed the list itself)
		_shop_last_errand = _now()
	elif BotEECatalog.shop_break_due(Economy.get_scrip(player.player_id), str(_plan.get("do", "")), _now(), _shop_next, sb) and not bool(task.get("rally", false)) \
			and not brain.is_player_bot and brain.perception.pressure < float(sb.get("max_pressure", 0.5)):
		# (the agent spends by its own plan, AgentPlan.buy_first; a bot under pressure can't shop: buy_task wants calm)
		# U10 T-172: only when there is something to buy (a break with nothing on the list cost the egg 20 s)
		shop = shop_wanted()
		if not shop:
			_shop_next = _now() + 10.0
		else:
			_shop_last_errand = _now()
	return {"type": str(task["type"]) if str(_plan.get("do", "")) != "hold" else "hold_zone", "pressure": brain.perception.pressure,
		"teammate_down": down, "round_left": left, "player_away": away, "shop": shop, "pause_pressure": float(t.get("pause_pressure", -1.0)),
		"hunt": hunt_pause and str(task["type"]) == "kill_with_weapon",
		"apart": _apart(left)}


# ---------------------------------------------------------------- U10 T-172: shopping breaks that buy, the squad together

## Between two steps (ee.json shop_break.between_steps) the hub holds a free rich bot back from its next pick until then.
var free_shop_until: float = -INF
var _free_shop_t0: float = -INF
var _shop_probe: bool = false
var _shop_last_errand: float = -INF


## Is this bot on a shopping break (its egg task paused for "shopping", or held back between steps)? BotEconomy then
## shops around the bot itself (shop_break.range_m), as in a round break, perk_first first, and may buy the doors on
## the way to the main egg's open steps (route_doors).
func shopping() -> bool:
	if boarding() and GameState.has_flag(&"sailing"):
		return false
	if _shop_probe:
		return true
	if active() and str(task.get("paused", "")) == "shopping":
		return true
	return _now() < free_shop_until


## From the curtain opening, a distant shopping trip can strand a defender
## ashore. Explicit player orders and the player agent keep their own plans.
func boarding() -> bool:
	return GameState.map_id == &"map02_totenhafen" and not brain.is_player_bot and not player.is_companion \
		and hub != null and hub.mode() == "full" and brain.order_id() == &"" and QuestManager.is_active(UboatSail.QUEST, &"s9_sail")


## Would a shopping break buy anything now (the economy's buy / crate list with the break's ranges)? The answer is
## kept SHOP_PROBE_S while the bot's Scrip is the same: a due break that lost to a higher pause (a teammate down,
## the round's end) asked on every think and rebuilt the whole list twice each time.
const SHOP_PROBE_S: float = 2.0

func shop_wanted() -> bool:
	if brain.economy == null:
		return false
	var now: float = _now()
	var sc: int = Economy.get_scrip(player.player_id)
	if now - _shop_want_t < SHOP_PROBE_S and sc == _shop_want_scrip:
		return _shop_want
	_shop_want_t = now
	_shop_want_scrip = sc
	_shop_want = false
	_shop_probe = true
	brain.economy.invalidate()
	var b: Dictionary = brain.economy.best(now)
	_shop_probe = false
	brain.economy.invalidate()
	for k: String in (["resupply", "buy"] if boarding() else ["buy", "crate"]):
		if not (b.get(k, {}) as Dictionary).is_empty():
			_shop_label = str((b[k] as Dictionary).get("label", k))
			_shop_want = true
			break
	return _shop_want

var _shop_label: String = ""
var _shop_want: bool = false
var _shop_want_t: float = -INF
var _shop_want_scrip: int = -1


## A purchase errand is under way (the walk to a machine 50 m off outlasts a 20 s break: the break runs on, up to
## shop_break.max_s, or the next egg pick aborted the walk and nothing was ever bought).
func _shop_errand() -> bool:
	return brain.action in ["buy_task", "crate_task", "resupply_task"] and not brain.task.is_empty()


## The break is over early: nothing bought for idle_end_s and nothing left on the list.
func _shop_idle_over() -> bool:
	if brain.action in ["buy_task", "crate_task", "resupply_task"] or not brain.task.is_empty():
		_shop_last_errand = _now()
		return false
	var sb: Dictionary = _cfg().get("shop_break", {})
	if _now() - _shop_last_errand < float(sb.get("idle_end_s", 4.0)) or _now() < _shop_idle_check_t:
		return false
	_shop_idle_check_t = _now() + 1.0
	return not shop_wanted()

var _shop_idle_check_t: float = -INF


## U10 T-172 (shop_break.pre_hold): before a hold starts (the starter on its way, a joiner beside it), once per hold
## step, a bot with Scrip to spend stocks up first, whatever the cooldown: the Totenhafen squads met the x2 diesel
## holds with 5,000-9,000 Scrip each and untaught guns (a person buys before pulling the lever).
func _pre_hold_shop_due(sb: Dictionary) -> bool:
	if not bool(sb.get("pre_hold", false)) or brain.is_player_bot or str(task.get("type", "")) != "hold_zone" or bool(task.get("pre_shop", false)):
		return false
	if not str(_plan.get("do", "")) in ["use", "near"] or (not boarding() and Economy.get_scrip(player.player_id) < int(sb.get("scrip", 3000))):
		return false
	if brain.perception.pressure >= float(sb.get("max_pressure", 0.5)):
		return false
	task["pre_shop"] = true
	if not shop_wanted():
		return false
	_log("stocking up before the hold")
	return true


## A shopping break ended: the next one waits every_s, longer after breaks that bought nothing (x2, x3, x4: the
## soak's bots took 130 breaks in one match for a purchase they never made).
var _shop_scrip0: int = 0
var _shop_dry: int = 0

func _shop_ended(now: float) -> void:
	var sb: Dictionary = _cfg().get("shop_break", {})
	if Economy.get_scrip(player.player_id) >= _shop_scrip0:
		_shop_dry = mini(_shop_dry + 1, 3)
	else:
		_shop_dry = 0
	_shop_next = now + float(sb.get("every_s", 90.0)) * float(1 + _shop_dry)


## The hub asks for a free bot between two steps: true = it shops first (its next pick waits).
func between_steps_shop(now: float) -> bool:
	var sb: Dictionary = _cfg().get("shop_break", {})
	if not bool(sb.get("between_steps", false)) or brain.is_player_bot:
		return false
	if free_shop_until > -INF and now >= free_shop_until and _shop_errand() and now < _free_shop_t0 + float(sb.get("max_s", 50.0)):
		free_shop_until = now + 1.0   # still walking to it: the break runs on
	if now < free_shop_until:
		if _shop_idle_over():
			free_shop_until = -INF
			_shop_ended(now)
			return false
		return true
	if free_shop_until > -INF:
		free_shop_until = -INF
		_shop_ended(now)   # ran out its time
	if not BotEECatalog.shop_break_due(Economy.get_scrip(player.player_id), "", now, _shop_next, sb) or brain.perception.pressure >= float(sb.get("max_pressure", 0.5)):
		return false
	if not shop_wanted():
		_shop_next = now + 10.0
		return false
	free_shop_until = now + float(sb.get("seconds", 20.0))
	_free_shop_t0 = now
	_shop_scrip0 = Economy.get_scrip(player.player_id)
	_shop_last_errand = now
	_log("shopping before the next step (%d Scrip: %s)" % [Economy.get_scrip(player.player_id), _shop_label])
	return true


## Pure (ee.json together): is a bot "apart" from its squad mid-round? `nearest_m` / `nearest_dy`: to its nearest
## standing teammate (INF none); `hot`: the round is at together.from_round or later and under way (not its end, not
## a break); `holding`: it holds a running hold (never apart: the others rally to it); `exempt`: its task type.
static func apart_rule(tg: Dictionary, hot: bool, holding: bool, exempt: bool, nearest_m: float, nearest_dy: float) -> bool:
	if tg.is_empty() or not hot or holding or exempt:
		return false
	return nearest_m > float(tg.get("max_m", 24.0)) or nearest_dy > float(tg.get("storey_dy", 3.0))


## Is the round "hot" for the together rule (from together.from_round, under way, not its end)? `round_left`: the
## zombies left once nothing is left to spawn (-1 while it still spawns).
static func hot_round(tg: Dictionary, round_left: int) -> bool:
	if tg.is_empty() or RoundManager.current_round < int(tg.get("from_round", 9)) or RoundManager.state != RoundManager.State.ROUND:
		return false
	if RoundManager.to_spawn <= 0 and round_left >= 0 and round_left <= int((BotEECatalog.cfg().get("pause", {}) as Dictionary).get("round_end_left", 2)):
		return false
	return true


func _apart(round_left: int) -> bool:
	var tg: Dictionary = _cfg().get("together", {})
	if brain.is_player_bot or str(task.get("source", "")) != "full" or bool(task.get("rally", false)):
		return false
	if not hot_round(tg, round_left) or brain.in_break():
		return false
	var holding: bool = str(_plan.get("do", "")) == "hold"
	var exempt: bool = (tg.get("exempt_types", []) as Array).has(str(task["type"]))
	var near: Array = BotEEHub.nearest_teammate(brain.squad, player, player.global_position)
	# alone AND under threat (a dash across a quiet map is how a person does a far errand; the bots went down alone
	# with zombies on them, 24-60 m from the others)
	var threatened: bool = brain.perception.pressure >= float(tg.get("pressure", 0.25)) \
		or brain.perception.count_near(player.global_position, float(tg.get("threat_m", 12.0))) >= int(tg.get("threat_n", 2))
	if threatened and apart_rule(tg, true, holding, exempt, float(near[0]), float(near[1])):
		return true
	if str(task.get("paused", "")) == "apart" and _now() - float(task.get("paused_t", _now())) < float(tg.get("min_pause_s", 8.0)):
		return true   # back with the squad for a while at least (not hovering at max_m)
	return false


## The closed doors on the way to the main egg's open steps (a shopping break opens the way before the next step
## needs it, as a human does). Cached for 3 s.
var _route_doors_t: float = -INF
var _route_doors: Array = []

func route_doors() -> Array:
	if _now() - _route_doors_t < 3.0:
		return _route_doors
	_route_doors_t = _now()
	_route_doors = []
	if hub == null:
		return _route_doors
	var qids: Array[StringName] = QuestManager.quest_ids()
	if qids.is_empty() or QuestManager.is_complete(qids[0]):
		return _route_doors
	for st: Variant in QuestManager.steps_of(qids[0]):
		var sd: Dictionary = st as Dictionary
		var sid: StringName = StringName(str(sd["id"]))
		if not QuestManager.is_active(qids[0], sid):
			continue
		var td: Dictionary = BotEECatalog.task_def(sd)
		var a: Vector3 = hub.step_anchor(qids[0], sid, td)
		if a == Vector3.INF:
			continue
		var d: BuyDoor = _door_on_way(a, str(td.get("type", "")) == "shoot_target")
		if d != null and not _route_doors.has(d):
			_route_doors.append(d)
	return _route_doors


## The action "ee_task" was picked: carry the plan out this frame.
func run(delta: float) -> void:
	if not active():
		brain.loco.stop()
		if not brain.aim.update(delta, true):
			brain.idle_look(delta)
		return
	if _replan:
		var pt: int = BotProf.t()
		_refresh_plan()
		BotProf.add(&"ee.plan", pt)
	_execute(delta)


func on_exit() -> void:
	_shoot_target = null
	# T-086: the errand starts over when the action comes back (a fight, a round the trainer owns): its timeout
	# counted the whole time away and the agent's note runs ended in "couldn't use"
	_errand = {}


## The weapon slot the plan needs in hand (-1 none): the task's weapon, or any upgraded gun.
func forced_slot() -> int:
	if _forced.is_empty() or not active():
		return -1
	var ws: Array = _forced.get("weapon", [])
	if bool(_forced.get("gun", false)):
		# U10 T-172: a quest bell answers a bullet: the best regular gun (a wonder's toll or shard never rang one)
		var gi: int = -1
		for j: int in player.weapons.slots.size():
			var wj: WeaponInstance = player.weapons.slots[j]
			if wj.weapon_class() == &"wonder" or (wj.mag <= 0 and wj.reserve <= 0):
				continue
			if gi < 0 or (player.weapons.slots[gi].weapon_class() == &"pistol" and wj.weapon_class() != &"pistol") or (wj.upgraded and not player.weapons.slots[gi].upgraded):
				gi = j
		return gi
	for i: int in player.weapons.slots.size():
		var w: WeaponInstance = player.weapons.slots[i]
		if not ws.is_empty() and (ws.has(String(w.id)) or ws.has(String(w.base_id()))):
			return i
		if bool(_forced.get("upgraded", false)) and w.upgraded and w.weapon_class() != &"wonder":
			return i   # U10 (T-163): a gun's round; a taught wonder (the Totenglocke's toll) never rang the Chapel bell
	return -1


## The never-sequence-break gate for bullets: a quest shootable (a bell, the drummer) reacts to this bot's shot only
## when it is exactly what the plan aimed at this physics frame.
func shot_allowed(n: Node) -> bool:
	return active() and n != null and n == _shoot_target and _shoot_frame == Engine.get_physics_frames()


## Where the task is (for distances and the player-presence rule).
func anchor() -> Vector3:
	var n: Variant = _plan.get("node")
	if n is Node3D and is_instance_valid(n):
		return (n as Node3D).global_position
	if _plan.has("pos"):
		return _plan["pos"]
	return Vector3.INF


## The status for UI lines (BotSquad.ee_task_of).
func describe() -> Dictionary:
	if not active():
		return {}
	var t: Dictionary = task["def"]
	var d: String = str(_plan.get("do", ""))
	var stage: String = "escort" if str(task["type"]) == "escort" else ("handoff" if d == "handoff" else ("door" if d == "door" else ("wait" if d == "wait" else "")))
	var line: String = BotEECatalog.verb(t, stage)
	if str(task["type"]) == "collect":
		var got: Variant = QuestManager.progress(task["qid"], task["sid"])
		var p: Dictionary = QuestManager.step_def(task["qid"], task["sid"]).get("params", {})
		line += " (%d/%d)" % [(got as Array).size() if got is Array else 0, int(p.get("count", 1))]
	var paused: String = str(task.get("paused", ""))
	if paused != "":
		line += " - paused: %s" % {"threat": "too hot", "teammate_down": "someone's down", "round_end": "finishing the round", "player_away": "waiting for you", "shopping": "stocking up", "apart": "regrouping"}.get(paused, paused)
	return {"quest_id": task["qid"], "step_id": task["sid"], "type": task["type"], "label": line, "state": "paused" if paused != "" else (d if d != "" else "running"),
		"paused": paused, "source": task["source"], "ordered": task["ordered"], "pid": player.player_id}


# ================================================================== planning

func _refresh_plan() -> void:
	_replan = false
	if not active():
		return
	if str(_plan.get("do", "")) == "door":
		var dn: BuyDoor = (_plan.get("node") if is_instance_valid(_plan.get("node")) else null) as BuyDoor
		if dn != null and is_instance_valid(dn) and not dn.is_open and float(_failed_nodes.get(dn.get_instance_id(), -INF)) <= _now():
			return   # on the way to open a door: no second-guessing every think
	var w: Dictionary = snapshot(task["qid"], task["sid"], task["def"], task.get("focus"), bool(task["ordered"]), str(task["type"]))
	var was: String = "%s %s" % [str(_plan.get("do", "")), str((_plan.get("node") as Node).name) if is_instance_valid(_plan.get("node")) and _plan.get("node") is Node else ""]
	_plan = plan(str(task["type"]), task["def"], w)
	var d: String = str(_plan.get("do", ""))
	if OS.has_environment("EGG_DEBUG"):
		var now_s: String = "%s %s" % [d, str((_plan.get("node") as Node).name) if is_instance_valid(_plan.get("node")) and _plan.get("node") is Node else ""]
		if now_s != was:
			var anchors: String = ""
			for r: Variant in w.get("anchors", []):
				anchors += " %s:%s" % [str(((r as Dictionary)["node"] as Node).name), str((r as Dictionary)["state"])]
			_log("plan %s -> %s%s" % [was, now_s, (" |" + anchors) if anchors != "" else ""])
	if d == "done":
		_finish(true)
	elif d == "fail":
		_finish(false, str(_plan.get("code", "failed")))


## What this bot would do for a step right now, without starting it (the hub's Full Partner pick and ee_assign):
## {"ok", "code", "do", "node", "pos"}.
func preview(qid: StringName, sid: StringName, t: Dictionary, ordered: bool, focus: Node = null, as_kind: String = "task") -> Dictionary:
	var ty: String = "escort" if as_kind == "escort" else str(t.get("type", ""))
	var w: Dictionary = snapshot(qid, sid, t, focus, ordered, ty)
	var p: Dictionary = plan(ty, t, w)
	var d: String = str(p.get("do", ""))
	if d == "fail":
		return {"ok": false, "code": str(p.get("code", "failed")), "do": d}
	if d == "done":
		return {"ok": false, "code": "done", "do": d}
	if d == "use":
		var n: Node3D = p.get("node") as Node3D
		# Do not ask for a walking path between disconnected map halves.
		# Once both road gates are open the normal quest planner can cross.
		if n != null and brain.front != null and not brain.front.connected(n.global_position):
			return {"ok": false, "code": "unreachable", "do": d}
		if n != null and brain.stand_point(n) == Vector3.INF and _blocking_door(n.global_position) == null:
			return {"ok": false, "code": "unreachable", "do": d}
	var out: Dictionary = p.duplicate()
	out["ok"] = true
	out["code"] = "ok"
	return out


## A world snapshot for the planners (the live game state, read once).
## T-153: per quest step, when a thinking solver may make its first input (think_s in the bot_task).
var _think_until: Dictionary = {}
## T-153: the closed door last found between this bot and its egg target ({door, until}): BotEconomy holds its price
## back from other purchases until it is open (a bot walked the long way round to door_signal, spent its Scrip on the
## way during threat pauses, and could never buy it).
var _door_want: Dictionary = {}
## T-153: when the next shopping break may start (BotEECatalog.shop_break_due).
var _shop_next: float = 0.0

func snapshot(qid: StringName, sid: StringName, t: Dictionary, focus: Variant, ordered: bool, ty: String) -> Dictionary:
	var now: float = _now()
	var step: Dictionary = QuestManager.step_def(qid, sid)
	var params: Dictionary = step.get("params", {})
	var prog: Variant = QuestManager.progress(qid, sid)
	var w: Dictionary = {"step_done": QuestManager.is_step_done(qid, sid), "step_active": QuestManager.is_active(qid, sid), "ordered": ordered,
		"focus": focus if focus is Node and is_instance_valid(focus) else null, "picked": int(task.get("picked", 0)) if active() else 0, "me": player.global_position,
		"current": task.get("cur") if active() and is_instance_valid(task.get("cur")) else null}
	var hub_ok: bool = hub != null
	match ty:
		"collect":
			var got: Array = []
			if prog is Array:
				for g: Variant in prog:
					got.append(str(g))
			w["got"] = got
			var rows: Array = []
			if hub_ok:
				for n: Node in hub.resolve(t.get("targets", {})):
					var n3: Node3D = n as Node3D
					if n3 == null:
						continue
					rows.append({"node": n3, "id": BotEECatalog.target_id(n3, t), "ok": _eligible(n3, t) and not hub.targeted_by_other(n3, brain),
						"retry": _retry_later(n3), "d": _flat(n3.global_position, player.global_position)})
			w["nodes"] = rows
		"interact_sequence":
			w["node"] = _first(t.get("target", {}), focus)
			w["has_input"] = not (t.get("input", {}) as Dictionary).is_empty()
			w["expected"] = QuestManager.sequence_inputs(qid, sid) if w["has_input"] else []
			w["progress"] = int(prog) if prog != null and not prog is Array else 0
			w["commit_ok"] = _commit_ok()
			w["ready"] = str(t.get("ready", "")) == "" or QuestManager.interact_ready(StringName(str(t["ready"])))
			var nd: Interactable = w["node"] as Interactable
			w["usable"] = nd != null and nd.can_interact(player)
			if t.has("think_s"):   # T-153: a puzzle solver "thinks" a while before the first input (the cipher: 20-40 s)
				var tk: String = "%s:%s" % [qid, sid]
				var now_s: float = Time.get_ticks_msec() / 1000.0
				if not _think_until.has(tk):
					var ts: Variant = t["think_s"]
					var secs: float = randf_range(float(ts[0]), float(ts[1])) if ts is Array else float(ts)
					_think_until[tk] = now_s + secs
				w["think_left"] = float(_think_until[tk]) - now_s
		"shoot_target":
			w["expected"] = QuestManager.sequence_inputs(qid, sid) if t.has("sequence") else []
			w["progress"] = int(prog) if prog != null and not prog is Array else 0
			var seq: Dictionary = {}
			if t.has("sequence") and hub_ok:
				var vp: String = str((t["sequence"] as Dictionary).get("value_prop", "note"))
				for n2: Node in hub.resolve(t["sequence"]):
					seq[str(n2.get(StringName(vp)))] = n2
			w["sequence"] = seq
			w["single"] = _first(t.get("target", {}), null) if not bool(t.get("moving", false)) else null
			w["moving"] = _first(t.get("target", {}), null) if bool(t.get("moving", false)) else null
			w["lit"] = str(t.get("lit_flag", "")) != "" and GameState.has_flag(StringName(str(t["lit_flag"])))
			w["has_upgraded"] = _has_upgraded()
			w["pickup"] = _first(t.get("then_pickup", {}), null)
			var crate: MysteryCrate = _current_crate()
			w["crate"] = crate
			w["can_trigger"] = crate != null and (Economy.get_scrip(player.player_id) >= CrateManager.cost() or _my_roll(crate))
			w["mode"] = hub.mode() if hub_ok else ""   # U10 (T-163): Full Partner may do the task's full_partner stages
		"scout":
			w["known"] = hub_ok and hub.knowledge.knows(str(t.get("need", "")))
			if hub_ok and bool(t.get("find_step", false)):
				w["known"] = not hub.collect_scout_due(qid, sid, t.get("of", {}))   # T-181: something of the step found
			var visited: Dictionary = task.get("visited", {}) if active() else {}
			var pts: Array = []
			var n_all: int = 0
			var n_open: int = 0
			# U10 T-172: a big room is walked through at its quarters too (a little bell on a far rafter was out of
			# sight from the middle); the reachable spots are cached 6 s (path queries)
			var raw: Array = task.get("scout_raw", []) if active() and now - float(task.get("scout_raw_t", -INF)) < 6.0 else []
			if raw.is_empty():
				for zn: Node in brain.get_tree().get_nodes_in_group(&"zone_volumes"):
					var zv: ZoneVolume = zn as ZoneVolume
					n_all += 1
					if zv == null or not GameState.is_zone_open(zv.zone_id):
						continue
					n_open += 1
					var offs: Array[Vector3] = [Vector3.ZERO]
					var nx: int = clampi(int(ceil(zv.size.x / 14.0)), 1, 3)
					var nz: int = clampi(int(ceil(zv.size.z / 14.0)), 1, 3)
					for ix: int in nx:
						for iz: int in nz:
							var o2: Vector3 = Vector3(zv.size.x * ((float(ix) + 0.5) / float(nx) - 0.5), 0.0, zv.size.z * ((float(iz) + 0.5) / float(nz) - 0.5))
							if o2.length() > 1.0:
								offs.append(o2)
					for o: Vector3 in offs:
						var zp: Vector3 = brain.snap(zv.global_position + o)
						if zp == Vector3.INF or (o != Vector3.ZERO and not zv.contains(zp + Vector3.UP * 0.1)) or not brain.reachable(zp):
							continue
						raw.append({"pos": zp, "key": "%s@%d,%d" % [zv.zone_id, int(zp.x), int(zp.z)]})
				if active():
					task["scout_raw"] = raw
					task["scout_raw_t"] = now
			for rw: Variant in raw:
				var zp2: Vector3 = (rw as Dictionary)["pos"]
				var zk: String = str((rw as Dictionary)["key"])
				pts.append({"pos": zp2, "key": zk, "d": _flat(zp2, player.global_position) + absf(zp2.y - player.global_position.y) * 3.0, "visited": visited.has(zk)})
			w["points"] = pts
			if OS.has_environment("EGG_DEBUG") and pts.is_empty():
				_log("scout: no zone to walk (%d zones, %d open, none reachable)" % [n_all, n_open])
		"hold_zone":
			var running: bool = not QuestManager.holdout_state(qid, sid).is_empty()
			w["holdout_running"] = running
			w["is_agent"] = brain.is_player_bot   # U08 (T-131): the agent starts a holdout that is the player's to start
			var sn: Interactable = _first(t.get("target", {}), null) as Interactable
			w["start_node"] = sn if sn != null and sn.can_interact(player) else null
			# In Mondlicht the attackers spawn in the hall outside the defended bunker.
			if params.has("center"):
				var center: Array = params["center"]
				w["center"] = Vector3(float(center[0]), float(center[1]), float(center[2]))
			else:
				var pts: Array = params.get("points", [])
				var sum: Vector3 = Vector3.ZERO
				for pt: Variant in pts:
					sum += Vector3(float(pt[0]), float(pt[1]), float(pt[2]))
				w["center"] = sum / float(pts.size()) if not pts.is_empty() else player.global_position
			var arows: Array = []
			if t.has("anchors") and hub_ok:
				var near_m: float = float(t.get("start_needs_player_m", 0.0))
				if near_m > 0.0 and hub.start_wait_over(qid, sid):
					near_m = 0.0   # U10 T-172 (ee.json start_wait_s): the player didn't come: start it ourselves
				_start_blocked = false
				for a: Node in hub.resolve(t["anchors"]):
					var a3: Node3D = a as Node3D
					var st: String = _anchor_state(a3, t, near_m)
					arows.append({"node": a3, "state": st, "d": _flat(a3.global_position, player.global_position)})
				if _start_blocked:
					hub.note_start_wait(qid, sid)
				# U10 T-172: a rally (or a marked anchor) keeps to its one anchor while that one isn't done
				var fo: Variant = w.get("focus")
				if fo != null:
					var only: Array = arows.filter(func(r: Variant) -> bool: return (r as Dictionary)["node"] == fo and str((r as Dictionary)["state"]) != "done")
					if not only.is_empty():
						arows = only
			w["anchors"] = arows
			w["joiner"] = active() and bool(task.get("rally", false))
		"carry":
			var item: String = str(t.get("item", ""))
			w["has_item"] = item == "" or QuestManager.has_item(StringName(item))
			w["pickup"] = _first(t.get("pickup", {}), null)
			var prow: Array = []
			w["carrying"] = false
			if t.has("pickups") and hub_ok:
				for pn: Node in hub.resolve(t["pickups"]):
					var p3: Node3D = pn as Node3D
					if p3 != null and "carrier" in p3 and int(p3.get("carrier")) == player.player_id:
						w["carrying"] = true   # T-153: already holding one (a ballast coffin): deliver it
					if p3 != null and _eligible(p3, t) and not hub.targeted_by_other(p3, brain):
						prow.append({"node": p3, "d": _flat(p3.global_position, player.global_position)})
			w["pickups"] = prow
			var dn: Node = _first(t.get("deliver", {}), null)
			w["deliver"] = dn
			var dr: String = str(t.get("deliver_ready", ""))
			w["deliver_ready"] = dn != null and (dn as Interactable).can_interact(player) if dr == "" else (dn != null and QuestManager.interact_ready(StringName(dr)))
		"kill_with_weapon":
			var ws: Array = t.get("weapon", []) if t.get("weapon") is Array else [t.get("weapon", "")]
			var holding: bool = false
			for wi: WeaponInstance in player.weapons.slots:
				if ws.has(String(wi.id)) or ws.has(String(wi.base_id())):
					holding = true
			w["holding"] = holding
			var gn: Node = null
			if hub_ok:
				for g2: Node in hub.resolve(t.get("get_weapon", {})):
					if (g2 as Interactable).can_interact(player):
						gn = g2
						break
			w["get_node"] = gn
			var c: Array = params.get("center", [player.global_position.x, player.global_position.y, player.global_position.z])
			w["center"] = Vector3(float(c[0]), float(c[1]), float(c[2]))
			w["radius"] = float(params.get("radius", 15.0))
		"escort":
			w["human"] = brain.squad.human()
		"turn_key":
			var key: Node = _first(t.get("key", t.get("target", {})), null)
			var partner: Node = _first(t.get("partner_key", {}), null)
			w["key"] = key
			w["key_turned"] = key != null and key.has_method("is_turned") and bool(key.call("is_turned"))
			var h: Player = brain.squad.human()
			var pready: bool = partner != null and partner.has_method("is_turned") and bool(partner.call("is_turned"))
			if not pready and partner is Node3D and h != null and is_instance_valid(h) and not h.spectating:
				pready = (h.global_position - (partner as Node3D).global_position).length() <= float(t.get("partner_m", 1.8))
			w["partner_ready"] = pready
			w["at_key"] = key is Node3D and _flat((key as Node3D).global_position, player.global_position) <= float(t.get("reach_m", 1.6))
	return w


## The planners, by type (pure: w in, a move out).
static func plan(ty: String, t: Dictionary, w: Dictionary) -> Dictionary:
	if bool(w.get("step_done", false)):
		return {"do": "done"}
	match ty:
		"collect":
			return plan_collect(t, w)
		"interact_sequence":
			return plan_inputs(t, w)
		"shoot_target":
			return plan_shoot(t, w)
		"hold_zone":
			return plan_hold(t, w)
		"carry":
			return plan_carry(t, w)
		"kill_with_weapon":
			return plan_kill(t, w)
		"escort":
			return plan_escort(t, w)
		"turn_key":
			return plan_turn_key(t, w)
		"scout":
			return plan_scout(t, w)
	return {"do": "fail", "code": "no_task"}


## U10 (T-163): scout for a "seen" need (the Four Bells' four spots): done once the squad knows it; else the nearest
## open zone this bot hasn't walked through yet (a player looking round the map), and "not_found" once it has seen
## them all. No knowledge of where the things are: only the map's open zones.
static func plan_scout(_t: Dictionary, w: Dictionary) -> Dictionary:
	if bool(w.get("known", false)):
		return {"do": "done"}
	var best: Dictionary = {}
	for r: Variant in w.get("points", []):
		var row: Dictionary = r
		if bool(row.get("visited", false)):
			continue
		if best.is_empty() or float(row["d"]) < float(best["d"]):
			best = row
	if best.is_empty():
		return {"do": "fail", "code": "not_found"}
	return {"do": "scout_go", "pos": best["pos"], "key": str(best["key"])}


## Collect: the focus (a marked note) if it still counts, else the nearest eligible target not counted yet.
static func plan_collect(_t: Dictionary, w: Dictionary) -> Dictionary:
	var got: Array = w.get("got", [])
	var focus: Variant = w.get("focus")
	var best: Dictionary = {}
	var cur: Dictionary = {}
	for r: Variant in w.get("nodes", []):
		var row: Dictionary = r
		if not bool(row.get("ok", false)) or got.has(str(row.get("id", ""))):
			continue
		if focus != null and row.get("node") == focus:
			return {"do": "use", "node": row["node"]}
		if w.get("current") != null and row.get("node") == w["current"]:
			cur = row
		if best.is_empty() or float(row.get("d", 0.0)) < float(best.get("d", 0.0)):
			best = row
	if not cur.is_empty():
		return {"do": "use", "node": cur["node"]}   # stays with the one it set out for (no dithering between two)
	if not best.is_empty():
		return {"do": "use", "node": best["node"]}
	for r2: Variant in w.get("nodes", []):
		if bool((r2 as Dictionary).get("retry", false)) and not got.has(str((r2 as Dictionary).get("id", ""))):
			return {"do": "wait"}   # one it couldn't reach just now: tries again after a moment
	if int(w.get("picked", 0)) > 0:
		return {"do": "done"}
	return {"do": "fail", "code": "not_found"}


## Interact sequence: one use, or the next expected input; the last one is the player's (commit), never a guess.
static func plan_inputs(t: Dictionary, w: Dictionary) -> Dictionary:
	var n: Variant = w.get("node")
	if n == null:
		return {"do": "fail", "code": "not_found"}
	if not bool(w.get("has_input", false)):
		if not bool(w.get("ready", true)):
			return {"do": "wait", "node": n}
		if not bool(w.get("usable", true)):
			return {"do": "fail", "code": "locked"}
		return {"do": "use", "node": n, "guard_ready": str(t.get("ready", ""))}
	var expected: Array = w.get("expected", [])
	var idx: int = int(w.get("progress", 0))
	if expected.is_empty():
		return {"do": "fail", "code": "info"}
	if float(w.get("think_left", 0.0)) > 0.0 and idx == 0:
		return {"do": "wait", "node": n}   # T-153: still working the puzzle out
	if idx >= expected.size():
		return {"do": "done"}
	if BotEECatalog.commit_blocked(t, idx, expected.size()) and not bool(w.get("commit_ok", false)):
		return {"do": "handoff", "node": n}
	var value: String = str(expected[idx])
	if not BotEECatalog.safe_input(expected, idx, value, false):
		return {"do": "fail", "code": "info"}
	return {"do": "input", "node": n, "value": value, "index": idx}


## Shoot target: a sequence (only the expected bell), a moving target (then its drop), or one target (and the hold
## while it is lit).
static func plan_shoot(t: Dictionary, w: Dictionary) -> Dictionary:
	var ordered: bool = bool(w.get("ordered", false))
	if t.has("sequence"):
		var expected: Array = w.get("expected", [])
		var idx: int = int(w.get("progress", 0))
		if expected.is_empty():
			return {"do": "fail", "code": "info"}
		if idx >= expected.size():
			return {"do": "done"}
		var seq: Dictionary = w.get("sequence", {})
		var focus: Variant = w.get("focus")
		if focus != null and ordered:
			# the player marked this exact bell: their call, even out of order
			var fv: String = ""
			for k: Variant in seq.keys():
				if seq[k] == focus:
					fv = str(k)
			if fv != "" and BotEECatalog.safe_input(expected, idx, fv, true):
				return {"do": "shoot", "node": focus, "value": fv, "ordered_input": fv != str(expected[idx])}
		var want: String = str(expected[idx])
		var bell: Variant = seq.get(want)
		if bell == null:
			return {"do": "fail", "code": "not_found"}
		if not BotEECatalog.safe_input(expected, idx, want, false):
			return {"do": "fail", "code": "info"}
		return {"do": "shoot", "node": bell, "value": want}
	if bool(t.get("moving", false)):
		if w.get("moving") != null:
			return {"do": "shoot_moving", "node": w["moving"]}
		if w.get("pickup") != null:
			return {"do": "use", "node": w["pickup"]}
		if str(t.get("trigger", "")) == "crate":
			if not BotEECatalog.stage_allowed(t, "trigger", ordered, str(w.get("mode", ""))):
				return {"do": "wait"}
			if bool(w.get("can_trigger", false)):
				return {"do": "crate", "node": w.get("crate")}
		return {"do": "wait"}
	var target: Variant = w.get("single")
	if target == null:
		return {"do": "fail", "code": "not_found"}
	if bool(w.get("lit", false)):
		return {"do": "hold", "node": target, "vantage": true, "radius": float((t.get("then_hold", {}) as Dictionary).get("radius", 4.0))}
	if not BotEECatalog.stage_allowed(t, "shoot", ordered, str(w.get("mode", ""))):
		return {"do": "fail", "code": "risky"}
	if bool(t.get("need_upgraded", false)) and not bool(w.get("has_upgraded", false)):
		return {"do": "fail", "code": "no_upgraded"}
	return {"do": "shoot", "node": target, "need_upgraded": bool(t.get("need_upgraded", false))}


## Hold zone: a running holdout's centre (its start is the player's: cover them till then), or a charging anchor's
## ring (starting an idle one only when the snapshot says it may).
static func plan_hold(t: Dictionary, w: Dictionary) -> Dictionary:
	if str(t.get("while", "")) == "holdout":
		if bool(w.get("holdout_running", false)):
			return {"do": "hold", "pos": w.get("center", Vector3.ZERO), "radius": float(t.get("radius", 5.0))}
		if str(t.get("start", "")) == "player":
			if bool(w.get("is_agent", false)) and w.get("start_node") != null:
				return {"do": "use", "node": w["start_node"]}
			return {"do": "escort"}
		return {"do": "wait"}
	var charging: Dictionary = {}
	var startable: Dictionary = {}
	var pending: bool = false
	for r: Variant in w.get("anchors", []):
		var row: Dictionary = r
		match str(row.get("state", "")):
			"charging":
				if charging.is_empty() or float(row["d"]) < float(charging["d"]):
					charging = row
			"start_ok":
				if startable.is_empty() or float(row["d"]) < float(startable["d"]):
					startable = row
			"idle":
				pending = true
	if not charging.is_empty():
		return {"do": "hold", "node": charging["node"], "radius_mult": float(t.get("radius_mult", 0.45))}
	if bool(w.get("joiner", false)):
		# U10 T-172 (hold_rally): a joiner never starts a hold of its own: it goes to the one a teammate is about to
		# start (or holds) and waits beside it
		var rows: Array = w.get("anchors", [])
		for r2: Variant in rows:
			if str((r2 as Dictionary).get("state", "")) != "done":
				return {"do": "near", "node": (r2 as Dictionary)["node"]}
		return {"do": "done"}
	if not startable.is_empty():
		return {"do": "use", "node": startable["node"]}
	if pending:
		return {"do": "wait"}
	return {"do": "fail", "code": "not_found"}


## Carry: fetch (the item's pickup, or each part), then deliver once the target is ready for it.
static func plan_carry(t: Dictionary, w: Dictionary) -> Dictionary:
	if t.has("pickups") and not bool(w.get("carrying", false)):
		var best: Dictionary = {}
		for r: Variant in w.get("pickups", []):
			var row: Dictionary = r
			if w.get("current") != null and row["node"] == w["current"]:
				best = row
				break
			if best.is_empty() or float(row["d"]) < float(best["d"]):
				best = row
		if not best.is_empty():
			return {"do": "use", "node": best["node"]}
	elif not bool(w.get("has_item", true)):
		if w.get("pickup") != null:
			return {"do": "use", "node": w["pickup"]}
		return {"do": "fail", "code": "not_found"}
	var dn: Variant = w.get("deliver")
	if dn == null:
		return {"do": "fail", "code": "not_found"}
	if not bool(w.get("deliver_ready", false)):
		return {"do": "wait", "node": dn}
	return {"do": "use", "node": dn, "guard_ready": str(t.get("deliver_ready", ""))}


## Kill with weapon X near Y: the weapon first (the bench), then hold the spot with it in hand.
static func plan_kill(t: Dictionary, w: Dictionary) -> Dictionary:
	if bool(w.get("holding", false)):
		return {"do": "hold", "pos": w.get("center", Vector3.ZERO), "radius": minf(float(w.get("radius", 15.0)) * 0.4, 5.0),
			"weapon": t.get("weapon", []) if t.get("weapon") is Array else [t.get("weapon", "")]}
	if w.get("get_node") != null:
		return {"do": "use", "node": w["get_node"]}
	return {"do": "fail", "code": "no_weapon"}


static func plan_escort(_t: Dictionary, w: Dictionary) -> Dictionary:
	if not bool(w.get("step_active", true)):
		return {"do": "done"}
	return {"do": "escort"}


## Turn key: go to the key, wait there (covering) until the player is at the other key or has turned it, then turn.
static func plan_turn_key(_t: Dictionary, w: Dictionary) -> Dictionary:
	var key: Variant = w.get("key")
	if key == null:
		return {"do": "fail", "code": "not_found"}
	if bool(w.get("key_turned", false)):
		return {"do": "done"}
	if not bool(w.get("at_key", false)):
		return {"do": "goto", "node": key}
	if bool(w.get("partner_ready", false)):
		return {"do": "turn", "node": key}
	return {"do": "guard", "node": key}


# ================================================================== carrying the plan out

func _execute(delta: float) -> void:
	_forced = {}
	var d: String = str(_plan.get("do", ""))
	var nv: Variant = _plan.get("node")
	var n: Node3D = nv as Node3D if is_instance_valid(nv) else null   # T-153: the node can be freed under the plan (a picked-up key)
	if _plan.has("node") and (n == null or not is_instance_valid(n)) and d != "escort" and d != "wait" and d != "hold":
		_replan = true
		_idle(delta)
		return
	match d:
		"use":
			_do_use(n, delta)
		"input":
			_do_input(n, delta)
		"shoot":
			_do_shoot(n, delta)
		"shoot_moving":
			_shoot_target = n
			_shoot_frame = Engine.get_physics_frames()
			_run_errand({"kind": "shoot_moving", "node": n}, delta)
		"crate":
			var r: String = _run_errand({"kind": "crate", "id": "ee", "node": n, "stand": brain.stand_point(n)}, delta)
			if r != "running":
				_replan = true
				if OS.has_environment("EGG_DEBUG"):
					_log("crate %s (uses here %d of %d)" % [r, CrateManager.uses_at_location, CrateManager.uses_until_move])
		"hold":
			_do_hold(delta)
		"escort", "handoff", "wait":
			if d == "handoff" and not bool((task["said"] as Dictionary).get("handoff", false)):
				(task["said"] as Dictionary)["handoff"] = true
				task["handoff_t"] = _now()   # T-086: Full Partner waits full_commit_after_s from here, then commits
				_say("EE_HANDOFF", true, n.global_position + Vector3.UP if n != null else Vector3.INF)
			if d == "handoff" and _commit_ok():
				_replan = true   # the wait is over: the next plan makes the commit
			_escort(delta)
		"goto", "guard":
			if d == "goto":
				_walk(n.global_position, 1.2, delta)
			else:
				brain.loco.stop()
				if not brain.aim.update(delta, true):
					brain.idle_look(delta)
		"turn":
			if n.has_method("turn"):
				n.call("turn", player)
			elif n is Interactable:
				(n as Interactable).interact(player)
			task["inputs"] = int(task["inputs"]) + 1
			_replan = true
		"door":
			_do_door(delta)
		"near":
			if (n is DieselHoldout or n is UboatSail) and _flat(player.global_position, n.global_position) < 7.0 and absf(player.global_position.y - n.global_position.y) < 1.8:
				brain.actions.defend_hold(n, delta)   # cover the approaches before the starter begins using it
				return
			var ns: Vector3 = brain.stand_point(n)
			if _walk(ns if ns != Vector3.INF else n.global_position, 3.0, delta):
				_idle(delta)
		"scout_go":
			var sp: Vector3 = _plan.get("pos", player.global_position)
			var vk: String = str(_plan.get("key", ""))
			var vis: Dictionary = task.get("visited", {})
			if _walk(sp, 3.0, delta) or (brain.loco.is_stuck() and _now() - float(task.get("scout_t", _now())) > 25.0):
				vis[vk] = true   # walked through (or this one won't be reached: the next)
				task["visited"] = vis
				if OS.has_environment("EGG_DEBUG"):
					_log("scout: walked %s (%d so far)" % [vk, vis.size()])
				task["scout_t"] = _now()
				task["prog_t"] = _now()
				_replan = true
		_:
			_idle(delta)


func _idle(delta: float) -> void:
	brain.loco.stop()
	if not brain.aim.update(delta, true):
		brain.idle_look(delta)


## A BotTasks errand (walk, hold use, interact), kept across frames while it is the same node and kind.
func _run_errand(e: Dictionary, delta: float) -> String:
	if _errand.is_empty() or _errand.get("node") != e.get("node") or str(_errand.get("kind", "")) != str(e.get("kind", "")):
		_errand = e.duplicate()
		_errand["until"] = _now() + float(_cfg().get("errand_timeout_s", 45.0))
		_errand["hold"] = 0.0
		_errand["state"] = "running"
		_errand["qid"] = String(task["qid"])
		_errand["sid"] = String(task["sid"])
	# T-181: the errand's clock stands still while the task is paused (a fight, a shopping break): the shard's walk
	# into the Core Vault was paused and resumed until its 45 s ran out ("couldn't use Crucible" 165 times, T-172)
	var last: float = float(_errand.get("last_t", _now()))
	if _now() - last > 0.5:
		_errand["until"] = float(_errand["until"]) + (_now() - last)
	_errand["last_t"] = _now()
	var r: String = brain.tasks.run(_errand, delta)
	if r == "failed":
		_errand_failed = _errand.duplicate()
	if r != "running":
		_errand = {}
	if r == "done" and active():
		task["prog_t"] = _now()   # U10 (T-163): progress, for the "nothing to do" cancel
	return r


var _errand_failed: Dictionary = {}   # T-181: the last failed errand (the "couldn't use" log says why)


func _do_use(n: Node3D, delta: float) -> void:
	var guard: String = str(_plan.get("guard_ready", ""))
	if guard != "" and not QuestManager.interact_ready(StringName(guard)):
		_replan = true   # the quest isn't ready for it (never feed the Crucible a gun by mistake)
		_idle(delta)
		return
	if not brain.stand_ready(n, 1500):
		_idle(delta)   # T-638: still looking for where to stand (a few ticks at most)
		return
	var sp: Vector3 = brain.stand_point(n)
	if sp == Vector3.INF:
		if _try_door(n.global_position):
			return
		if float(_failed_nodes.get(n.get_instance_id(), -INF)) > _now():
			# the planner handed back the one it just failed to reach (it had no other: Requiem's power switch behind
			# a door the bot can't pay for yet): stop instead of a path query and a log line every physics tick
			_finish(false, "unreachable")
			return
		_log("can't reach %s" % n.name)
		_mark_failed(n, 20.0)
		_replan = true
		_idle(delta)
		return
	if not _claim(n):
		_failed_nodes[n.get_instance_id()] = _now() + 8.0
		_replan = true
		return
	task["cur"] = n
	if _gather_wait(n, sp, delta):
		return
	var r: String = _run_errand({"kind": "use", "node": n, "stand": sp}, delta)
	if r == "done":
		task["picked"] = int(task["picked"]) + 1
		task["cur"] = null
		_progress_line(n)
		_unclaim()
		_replan = true
	elif r == "failed":
		var why: String = ""
		if n is Crucible:
			why = " (phase %d, fed by p%d, usable %s)" % [int((n as Crucible).phase), int(n.get("_fed_by")), str((n as Crucible).can_interact(player))]
		why += " [%s, %.1f m from the stand point, no path %.1f s]" % ["timed out" if _now() > float(_errand_failed.get("until", INF)) else "failed",
			player.global_position.distance_to(sp), float(_errand_failed.get("nopath_t", 0.0))]
		_log("couldn't use %s%s" % [n.name, why])
		_mark_failed(n, 15.0)
		task["cur"] = null
		_unclaim()
		_replan = true


## U10 T-172 (ee.json hold_rally): a Full Partner bot about to start a hold (a diesel, a pylon) from gather_from_round
## waits at it until gather_need teammates (fewer if fewer stand) are within gather_m, gather_max_s at most; the hub
## sends the others to it (gathering_at). True = waiting this frame.
func _gather_wait(n: Node3D, sp: Vector3, delta: float) -> bool:
	var hr: Dictionary = _cfg().get("hold_rally", {})
	if hr.is_empty() or str(task.get("type", "")) != "hold_zone" or str(task.get("source", "")) != "full" or brain.is_player_bot:
		return false
	if RoundManager.current_round < int(hr.get("gather_from_round", 6)):
		return false
	if _flat(sp, player.global_position) > 2.5 or absf(sp.y - player.global_position.y) > 1.8:
		return false   # walk there first (the errand walks)
	var now: float = _now()
	# (the wait is per anchor: on a step with several, pylon 2 waits for the squad as pylon 1 did)
	if float(task.get("gather_t", -1.0)) < 0.0 or int(task.get("gather_n", 0)) != n.get_instance_id():
		task["gather_t"] = now
		task["gather_n"] = n.get_instance_id()
	if now - float(task["gather_t"]) > float(hr.get("gather_max_s", 45.0)):
		return false
	var need: int = mini(int(hr.get("gather_need", 3)), gather_count(brain.squad, player, n.global_position, INF))
	var rally_m: float = float(hr.get("gather_m", 12.0))
	# A teammate on the gangway directly above the battery can't cover a lift in the lower pens.
	var deck_or_diesel: bool = n is DieselHoldout or n is UboatSail
	if deck_or_diesel:
		rally_m = minf(rally_m, n.radius + 2.0 if n is DieselHoldout else 5.0)
	var ready: bool = gather_count(brain.squad, player, n.global_position, rally_m, 1.8 if deck_or_diesel else INF) >= need
	if ready and (not deck_or_diesel or _hold_ready(n, rally_m)):
		return false
	task["gathering"] = now
	_errand = {}   # the use errand starts afresh (its timeout) once they are here
	_idle(delta)
	return true


## Starting a boosted hold during a boss attack or while the squad is reloading
## costs lives. Wait for a local lull within the existing rally deadline. Don't
## interrupt an interaction already being held when a new attacker turns up.
func _hold_ready(station: Node3D, rally_m: float) -> bool:
	if float(_errand.get("hold", 0.0)) > 0.0:
		return true
	for b: BotBrain in brain.squad.brains:
		var p: Player = b.player
		if not is_instance_valid(p) or p.is_companion:
			continue
		if station is UboatSail and (p.downed or p.spectating or not UboatSail.aboard(p.global_position, station._aboard_box())):
			return false   # allow the next round to bring a lost teammate back
		if p.spectating or p.global_position.distance_to(station.global_position) > rally_m:
			continue
		if p.downed or p.hp < p.max_hp * 0.75 or b.perception.boss_near != null or b.perception.n5 > 0:
			return false
		if b.aim.reloading or b.aim.swap_t > 0.0:
			return false
	return true


## The squad bots standing (not down, not out, not this one) within `r` m of `p` (INF: all of them).
static func gather_count(squad: BotSquad, me: Player, p: Vector3, r: float, max_dy: float = INF) -> int:
	var n: int = 0
	for b: BotBrain in squad.brains:
		var q: Player = b.player
		if q == me or b.is_player_bot or not is_instance_valid(q) or q.downed or q.spectating or not q.is_alive() or q.is_companion:
			continue   # (the bot-mode agent is the player: it never joins a rally)
		if absf(q.global_position.y - p.y) <= max_dy and (r == INF or Vector2(q.global_position.x - p.x, q.global_position.z - p.z).length() <= r):
			n += 1
	return n


## The node this bot is about to start a hold at and is waiting for the others (null none).
func gathering_at() -> Node3D:
	if not active() or _now() - float(task.get("gathering", -INF)) > 1.0:
		return null
	return _plan.get("node") as Node3D if is_instance_valid(_plan.get("node")) else null


## The next ordered input: walk up, a short hold (like a player at the dial), then exactly the expected value.
func _do_input(n: Node3D, delta: float) -> void:
	var sp: Vector3 = brain.stand_point(n)
	if sp == Vector3.INF:
		if not _try_door(n.global_position):
			_finish(false, "unreachable")
		return
	if not _walk(sp, 0.6, delta):
		_hold_t = 0.0
		return
	brain.loco.look_at_dir(n.global_position + Vector3.UP * 0.3 - brain.aim.eye())
	brain.committed = true
	if GLVO.current_speaker(GLVO.GROUP_STORY) == &"FAS":
		_hold_t = 0.0   # T-086: the radio is answering the last input: a person listens before the next one
		return
	if player.remote_body != null:
		player.remote_body.hold_action(&"buy")
	_hold_t += delta
	if _hold_t < 0.9:
		return
	_hold_t = 0.0
	# re-read the sequence now (another player may have moved it on): still the expected one, never a guess
	var expected: Array = QuestManager.sequence_inputs(task["qid"], task["sid"])
	var prog: Variant = QuestManager.progress(task["qid"], task["sid"])
	var idx: int = int(prog) if prog != null and not prog is Array else 0
	var value: String = str(_plan.get("value", ""))
	if idx != int(_plan.get("index", -1)) or not BotEECatalog.safe_input(expected, idx, value, false) or (BotEECatalog.commit_blocked(task["def"], idx, expected.size()) and not _commit_ok()):
		_replan = true
		return
	if BotEECatalog.commit_blocked(task["def"], idx, expected.size()) and not bool((task["said"] as Dictionary).get("commit_self", false)):
		(task["said"] as Dictionary)["commit_self"] = true
		_say("EE_COMMIT_SELF", true)   # T-086: the player didn't come: the bot makes the last input itself
	var inp: Dictionary = (task["def"] as Dictionary).get("input", {})
	var method: String = str(inp.get("method", "submit"))
	var res: String = ""
	if n.has_method(method):
		var arg: Variant = int(value) if str(inp.get("arg", "string")) == "int" else value
		res = str(n.call(method, arg))
	else:
		res = str(QuestManager.submit(StringName(str(inp.get("target", ""))), value).get("result", ""))
	task["inputs"] = int(task["inputs"]) + 1
	if hub != null:
		hub.inputs_by_bots += 1
	_replan = true
	if res == "done":
		_finish(true)
	elif res == "ok":
		_progress_line(n)
	else:
		_finish(false, "wrong")


func _do_shoot(n: Node3D, delta: float) -> void:
	if bool(_plan.get("need_upgraded", false)):
		_forced = {"upgraded": true}
	else:
		_forced = {"gun": true}
	var id: int = n.get_instance_id()
	var bad: Dictionary = task.get("vbad", {})   # U10 (T-163): per target, the vantages whose shots never connected
	var stk: String = "stall_%d" % id
	var wk: String = "walk_%d" % id
	if not _vantage.has(id):
		_vantage[id] = brain.vantage_for(n.global_position, bad.get(id, []))
		task[wk] = 0.0
		task[stk] = 0.0
		task["wbudget_%d" % id] = shoot_walk_budget(_flat(player.global_position, _vantage[id]) if _vantage[id] != Vector3.INF else 0.0, _cfg())
	var vp: Vector3 = _vantage[id]
	if vp == Vector3.INF:
		if not _try_door(n.global_position, true):
			_finish(false, "unreachable" if not bad.has(id) else "missed")
		return
	# U10 T-172: time spent on this target without a shot: another angle. T-181: the walk to the vantage has its own
	# budget (shoot_walk_budget: the Four Bells hang 60-100 m apart, surface to depths, and the 35 s stall clock ran
	# out on the walk itself: "no shot at Bell_coldstore_pipe" was a bot still on the stairs); the stall clock counts
	# only at the vantage, where the aim should fire within shoot_stall_s.
	var at_v: bool = player.global_position.distance_to(vp) <= 1.6
	# T-181: a clear shot from where the bot stands, close to the vantage or the target, is as good as the vantage
	# (the soaks' "never reached the spot ... (2 m left)": a vantage snapped on a boxcar's or a gatehouse's edge
	# that the bot could get within 2 m of, never 1.2 m, while its eye already had the bell in a clean line)
	var here: bool = false
	if not at_v and (player.global_position.distance_to(vp) <= float(_cfg().get("shoot_here_near_vantage_m", 6.0)) \
			or brain.aim.eye().distance_to(n.global_position) <= float(_cfg().get("shoot_here_m", 14.0))):
		var hk: String = "here_%d" % id
		if _now() - float(task.get(hk + "_t", -INF)) > 0.25:
			task[hk + "_t"] = _now()
			task[hk] = brain.shot_clear(brain.aim.eye(), n.global_position)
		here = bool(task.get(hk, false))
		at_v = here
	if not at_v:
		task[wk] = float(task.get(wk, 0.0)) + delta
	else:
		task[stk] = float(task.get(stk, 0.0)) + delta
	if float(task.get(stk, 0.0)) > float(_cfg().get("shoot_stall_s", 35.0)) or float(task.get(wk, 0.0)) > float(task.get("wbudget_%d" % id, 60.0)):
		var why: String = "no shot at %s from %s" % [n.name, str(vp.snapped(Vector3.ONE * 0.1))]
		if not at_v:
			why = "never reached the spot for %s at %s (%.0f m left)" % [n.name, str(vp.snapped(Vector3.ONE * 0.1)), player.global_position.distance_to(vp)]
		else:
			why += " (facing off %.0f deg, cd %.1f)" % [rad_to_deg(brain.facing().angle_to((n.global_position - brain.aim.eye()).normalized())), brain.aim.fire_cd]
		task[stk] = 0.0
		task[wk] = 0.0
		var lst0: Array = bad.get(id, [])
		lst0.append(vp)
		bad[id] = lst0
		task["vbad"] = bad
		_vantage.erase(id)
		_log(why + ": another angle")
		if lst0.size() >= int(_cfg().get("vantages_max", 3)) * 2:
			_finish(false, "missed")
		return
	if here or player.global_position.distance_to(vp) <= 1.6:
		brain.loco.stop()   # (at the vantage by the 1.6 m count: the old 0.8 m walk kept it stepping, never turning to fire)
	elif not _walk(vp, 0.8, delta):
		return
	if forced_slot() >= 0 and player.weapons.current_index != forced_slot():
		brain.aim.select(forced_slot())
		return
	_shoot_target = n
	_shoot_frame = Engine.get_physics_frames()
	# shots counted per target (a sequence's next bell starts at 0: the U08 count ran over all four bells) and per
	# vantage: shots_per_vantage without the target answering -> another angle (a bell inside the specimen tank
	# was in sight from a spot whose every round hit the tank's frame)
	var sk: String = "shots_%d" % id
	# T-181: the aim's tolerance from the target's size at this range (the bells' 1.1 m shot box; 1 deg at most was
	# a needle at 3 m under the bell, and the pitch spring never settled inside it)
	if brain.aim.shoot_at(n.global_position, aim_tol_deg(brain.aim.eye().distance_to(n.global_position), _cfg())):
		task[stk] = 0.0
		task[sk] = int(task.get(sk, 0)) + 1
		brain.aim.fire_cd = maxf(brain.aim.fire_cd, 0.6)
		_replan = true
		var per_v: int = int(_cfg().get("shots_per_vantage", 8))
		if int(task[sk]) % per_v == 0:
			var lst: Array = bad.get(id, [])
			lst.append(vp)
			bad[id] = lst
			task["vbad"] = bad
			_vantage.erase(id)
			_log("no hit on %s from %s: another angle" % [n.name, str(vp.snapped(Vector3.ONE * 0.1))])
		if int(task[sk]) >= per_v * int(_cfg().get("vantages_max", 3)):
			_finish(false, "missed")


## T-181: the facing tolerance (degrees) for a shot at a target `dist_m` away: the angle half a target_m-wide target
## covers, between 1 and aim_tol_max_deg.
static func aim_tol_deg(dist_m: float, c: Dictionary) -> float:
	var half: float = float(c.get("shoot_target_m", 0.8)) * 0.5
	return clampf(rad_to_deg(atan2(half, maxf(0.5, dist_m))), 1.0, float(c.get("aim_tol_max_deg", 4.0)))


## T-181: seconds a shoot_target bot may walk to a vantage `dist_m` away (flat) before it tries another angle:
## shoot_walk_s + shoot_walk_per_m a metre (ee.json).
static func shoot_walk_budget(dist_m: float, c: Dictionary) -> float:
	return float(c.get("shoot_walk_s", 30.0)) + float(c.get("shoot_walk_per_m", 0.6)) * maxf(0.0, dist_m)


## A fight can win the utility vote even while a hold is running. Both actions need
## the same movement limits until the station is done or the assignment is lost.
func defence_station() -> Node3D:
	if not active() or str(task.get("type", "")) != "hold_zone":
		return null
	var n: Variant = _plan.get("node")
	return n if is_instance_valid(n) and (n is DieselHoldout or n is UboatSail) else null


func running_defence() -> Node3D:
	var n: Node3D = defence_station()
	return n if n != null and n.call("is_holding") else null


func _do_hold(delta: float) -> void:
	var station: Node3D = running_defence()
	if station != null:
		brain.committed = true
		brain.actions.defend_hold(station, delta)
		return
	var nv: Variant = _plan.get("node")
	var n: Node3D = nv as Node3D if is_instance_valid(nv) else null   # T-153: the node can be freed under the plan (a picked-up key)
	var pos: Vector3 = _plan.get("pos", Vector3.INF)
	var r: float = float(_plan.get("radius", 2.0))
	if n != null and is_instance_valid(n):
		if bool(_plan.get("vantage", false)):
			var id: int = n.get_instance_id()
			if not _vantage.has(id):
				_vantage[id] = brain.vantage_for(n.global_position)
			pos = _vantage[id]
		elif n is Pylon:
			pos = brain.snap(n.global_position)
			r = (n as Pylon).radius * float(_plan.get("radius_mult", 0.45))
		else:
			pos = brain.snap(n.global_position)
	if pos == Vector3.INF:
		_finish(false, "unreachable")
		return
	if _plan.has("weapon"):
		_forced = {"weapon": _plan["weapon"]}
		var fs: int = forced_slot()
		if fs >= 0 and player.weapons.current_index != fs:
			brain.aim.select(fs)
	brain.committed = true
	if brain.perception.nearest_d < float(_cfg().get("hold_fight_m", 2.2)):
		brain.actions.run("fight", delta)   # something at arm's length: fight it properly (back off, knife), then back to the spot
		return
	if _flat(pos, player.global_position) > r or absf(pos.y - player.global_position.y) > 1.8:
		brain.loco.move_to(pos, 0.45, r * 0.6)
		brain.aim.update(delta, true)
		return
	brain.loco.stop()
	if not brain.aim.update(delta, true):
		brain.idle_look(delta)


## Covers the player: a step behind and to the side of them, shooting what comes.
func _escort(delta: float) -> void:
	var h: Player = brain.squad.human()
	if h == null or not is_instance_valid(h) or h.spectating:
		_idle(delta)
		return
	var hv: Vector3 = Vector3(h.velocity.x, 0.0, h.velocity.z)
	var back: Vector3 = -hv.normalized() if hv.length() > 0.6 else h.global_basis.z
	back.y = 0.0
	back = back.normalized() if back.length() > 0.01 else Vector3.BACK
	var side: Vector3 = Vector3(-back.z, 0.0, back.x) * (1.2 if brain.index % 2 == 0 else -1.2)
	var spot: Vector3 = brain.snap(h.global_position + back * 2.6 + side)
	if _flat(spot, player.global_position) > 1.2:
		brain.loco.move_to(spot, 0.7 if _flat(h.global_position, player.global_position) > 9.0 else 0.35, 1.0)
	else:
		brain.loco.stop()
	if not brain.armed():
		brain.aim.melee_unarmed()
		brain.idle_look(delta, h)
	elif not brain.aim.update(delta, true):
		brain.idle_look(delta, h)


func _walk(p: Vector3, tol: float, delta: float) -> bool:
	if _flat(p, player.global_position) <= tol and absf(p.y - player.global_position.y) < 1.8:
		brain.loco.stop()
		return true
	brain.loco.move_to(p, 0.75 if _flat(p, player.global_position) > 9.0 and brain.aim.target == null else 0.4, tol * 0.8)
	if not brain.aim.update(delta, true):
		brain.idle_look(delta)
	return false


# ---------------------------------------------------------------- doors in the way

func _try_door(goal: Vector3, deep: bool = false) -> bool:
	var mode: String = hub.mode() if hub != null else "ask"
	if not bool((_cfg().get("open_blocking_doors", {}) as Dictionary).get(mode, false)):
		return false
	var d: BuyDoor = _blocking_door(goal, deep)
	if d == null:
		return false
	_plan = {"do": "door", "node": d, "resume": _plan.duplicate()}
	return true


## Scrip to keep for the door an egg task is waiting on (0 when none, it is open, or the want is stale).
func door_reserve() -> int:
	if _door_want.is_empty() or _now() > float(_door_want.get("until", 0.0)):
		return 0
	var d: BuyDoor = _door_want.get("door") as BuyDoor if is_instance_valid(_door_want.get("door")) else null
	if d == null or d.is_open:
		_door_want = {}
		return 0
	return Economy.price_for(player.player_id, d.cost)


func _do_door(delta: float) -> void:
	var d: BuyDoor = _plan.get("node") as BuyDoor
	if d == null or d.is_open:
		_replan = true
		return
	if not brain.squad.can_claim(d, player.player_id):
		_failed_nodes[d.get_instance_id()] = _now() + 10.0   # a teammate is on it
		_replan = true
		return
	brain.squad.claim(d, player.player_id)
	if not bool((task["said"] as Dictionary).get("door:%d" % d.get_instance_id(), false)):
		(task["said"] as Dictionary)["door:%d" % d.get_instance_id()] = true
		brain.squad.ping(d.global_position + Vector3.UP * 1.6, "DOOR", brain)
	var r: String = _run_errand({"kind": "door", "node": d}, delta)
	if r != "running":
		brain.squad.release(d, player.player_id)
		if r == "failed" or not d.is_open:
			_failed_nodes[d.get_instance_id()] = _now() + 30.0
			_log("couldn't open %s" % BotBrain.door_label(d))
		else:
			_log("opened %s for %s" % [BotBrain.door_label(d), str((task["def"] as Dictionary).get("what", "the egg"))])
		brain.invalidate_stand_cache()
		_replan = true


## The closed door between the bot and `goal`: the first closed door the navmesh path to it crosses (the path
## ignoring doors; doors aren't baked into the navmesh), if this bot can open it (usable, affordable, not failed just
## now). null when the way is open or the door isn't ours to open.
func _blocking_door(goal: Vector3, deep: bool = false) -> BuyDoor:
	var best: BuyDoor = _door_on_way(goal, deep)
	if best != null and best.can_interact(player):
		_door_want = {"door": best, "until": _now() + 180.0}
	if best == null or not best.can_interact(player) or Economy.get_scrip(player.player_id) < best.cost:
		return null
	if float(_failed_nodes.get(best.get_instance_id(), -INF)) > _now():
		return null
	return best


## The first closed door (the nearest to this bot) the navmesh path to `goal` crosses, over every layer; null none.
func _door_on_way(goal: Vector3, deep: bool = false) -> BuyDoor:
	if brain.front != null and not brain.front.connected(goal):
		return null
	var nav: RID = player.get_world_3d().navigation_map
	var dest: Vector3 = Vector3.INF
	# (U10 T-172: down to the floor under a bell hung 6-10 m up: its door was never found and the Four Bells task
	# started and stopped "unreachable" 340 times)
	# (only for a shot target, `deep`: a walk goal keeps the tight rule, or a goal upstairs whose own floor didn't snap
	# took the floor under it and bought a door on the way there)
	for dy: float in ([0.0, -1.5, -3.0, -5.0, -7.0, -9.0, -11.0] if deep else [0.0, -1.5, -3.0]):
		var sn: Vector3 = brain.snap(goal + Vector3(0.0, dy, 0.0))
		var ok: bool = _flat(sn, goal) < 2.0 and absf(sn.y - goal.y) < 3.5
		if not ok and deep:
			ok = _flat(sn, goal) < 2.5 and absf(sn.y - goal.y) < 3.5 - dy
		if ok:
			dest = sn
			break
	if dest == Vector3.INF:
		return null
	# T-153: over every layer: a zone behind a closed door is not in the squad's mask, so a masked path never reaches it
	# and the door in the way was never found (Totenhafen gives every zone its own layer)
	var path: PackedVector3Array = BotProf.nav_path(nav, player.global_position, dest, true, 0x7FFFFFFF)
	if path.is_empty() or path[path.size() - 1].distance_to(dest) > 1.5:
		return null
	var best: BuyDoor = null
	var best_d: float = INF
	for d: BuyDoor in brain.loco_doors():
		if d == null or not is_instance_valid(d) or d.is_open or not ZombieDirector.door_crossed(d, path):
			continue
		var dd: float = _flat(d.global_position, player.global_position)
		if dd < best_d:
			best_d = dd
			best = d
	return best


# ---------------------------------------------------------------- snapshot helpers

func _first(spec: Variant, focus: Variant) -> Node:
	if not spec is Dictionary or (spec as Dictionary).is_empty() or hub == null:
		return null
	var ns: Array[Node] = hub.resolve(spec)
	if focus is Node and is_instance_valid(focus) and ns.has(focus):
		return focus
	var best: Node = null
	var bd: float = INF
	for n: Node in ns:
		var d: float = _flat((n as Node3D).global_position, player.global_position) if n is Node3D else 0.0
		if d < bd:
			bd = d
			best = n
	return best


## A target this bot may go for: shown, usable, found (find), not claimed by a teammate, not failed just now.
func _eligible(n: Node3D, t: Dictionary) -> bool:
	if not n.is_visible_in_tree():
		return false
	# T-587: on a joined map, nothing in a district behind a shut gate. A step that names its targets by their kind
	# (the Undertow's parts) found every such part of the front: a harbour bot tried the Ho 229's and the
	# Totenglocke's, failed each three times, and so struck them off for the rest of the match, also for when
	# the squad stood beside them later.
	if brain.front != null and not brain.front.connected(n.global_position):
		return false
	if n is Interactable and not (n as Interactable).can_interact(player):
		return false
	if float(_failed_nodes.get(n.get_instance_id(), -INF)) > _now():
		return false
	if str(t.get("find", "")) != "" and hub != null and not hub.found(n):
		return false
	var key: String = "ee:%d" % n.get_instance_id()
	return brain.squad.blackboard.can_claim(key, player.player_id, _now())


## A target this bot failed on a moment ago but may try again (at most 3 failures each).
func _retry_later(n: Node3D) -> bool:
	var id: int = n.get_instance_id()
	return float(_failed_nodes.get(id, -INF)) > _now() and int(_fail_count.get(id, 0)) < 3 and n.is_visible_in_tree() 		and (not (n is Interactable) or (n as Interactable).can_interact(player))


func _mark_failed(n: Node, seconds: float) -> void:
	var id: int = n.get_instance_id()
	_fail_count[id] = int(_fail_count.get(id, 0)) + 1
	_failed_nodes[id] = _now() + (seconds if int(_fail_count[id]) < 3 else 1.0e9)


func _claim(n: Node) -> bool:
	var key: String = "ee:%d" % n.get_instance_id()
	if _claim_key != key:
		_unclaim()
	if not brain.squad.blackboard.claim(key, player.player_id, "ee", _now(), _now() + 30.0, n):
		return false
	_claim_key = key
	return true


func _unclaim() -> void:
	if _claim_key != "":
		brain.squad.blackboard.release(_claim_key, player.player_id)
		_claim_key = ""


## A hold anchor's state: charging (hold it), start_ok (may be started now: idle, usable, affordable, the player
## within start_needs_player_m), idle (later), done.
func _anchor_state(a: Node3D, t: Dictionary, near_m: float) -> String:
	if a is Pylon:
		var py: Pylon = a as Pylon
		if py.state == Pylon.State.CHARGING:
			return "charging"
		if py.state == Pylon.State.ATTUNED:
			return "done"
		# U08 (T-131): the bot-mode agent is the player: it brings itself (a squad bot waits for the human)
		if py.can_interact(player) and Economy.get_scrip(player.player_id) >= int(Pylon.cfg().get("cost", 1500)):
			if near_m <= 0.0 or brain.is_player_bot or _human_near(a.global_position, near_m):
				return "start_ok"
			_start_blocked = true   # only the player's absence holds it back (BotEEHub.note_start_wait)
		return "idle"
	if a.has_method("is_holding") and bool(a.call("is_holding")):
		return "charging"
	if str(t.get("start", "")) == "interact" and a is Interactable and (a as Interactable).can_interact(player):
		if near_m <= 0.0 or brain.is_player_bot or _human_near(a.global_position, near_m):
			return "start_ok"
		_start_blocked = true
	return "idle"

var _start_blocked: bool = false


func _human_near(p: Vector3, r: float) -> bool:
	var h: Player = brain.squad.human()
	if h == null or not is_instance_valid(h) or h.spectating or h.downed:
		return false
	return _flat(h.global_position, p) <= r


func _has_upgraded() -> bool:
	for w: WeaponInstance in player.weapons.slots:
		if w.upgraded and w.weapon_class() != &"wonder":
			return true
	return false


func _current_crate() -> MysteryCrate:
	for s: Node in brain.get_tree().get_nodes_in_group(&"crate_spots"):
		var c: MysteryCrate = s as MysteryCrate
		if c != null and c.spot_index == CrateManager.location_index and (c.phase == MysteryCrate.Phase.CLOSED or _my_roll(c)):
			return c
	return null


## U10 (T-163): this bot's own roll is still going (cycling, offered): the plan stays on the crate, so the errand
## sees it through (the plan used to flip to "wait" the moment the lid opened, dropping the errand mid-roll, and the
## stale errand then reported the next attempt done without a pull: s7's pulls came at half the rate).
func _my_roll(c: MysteryCrate) -> bool:
	if int(c.get("_owner_player")) != player.player_id:
		return false
	if c.phase == MysteryCrate.Phase.CYCLING:
		return true
	# offered: only while our errand is still deciding (once it took or left the gun, the offer runs out on its own)
	return c.phase == MysteryCrate.Phase.OFFERED and not _errand.is_empty() and _errand.get("node") == c


# ---------------------------------------------------------------- the voice

## A line from this bot (VO_SCRIPT section 18), with a world ping at `at`. `force` skips the per-category gap.
func _say(category: String, force: bool, at: Vector3 = Vector3.INF, text: String = "") -> bool:
	var lc: Dictionary = _cfg().get("lines", {})
	var gap: float = float(lc.get("progress_gap_s", 15.0))
	if category == "EE_INTERRUPTED" or category == "EE_RESUME":
		gap = float(lc.get("interrupt_gap_s", 30.0))
	elif category.begins_with("EE_CANT") or category.begins_with("EE_REFUSE") or category == "EE_WAIT_PLAYER":
		gap = float(lc.get("cant_gap_s", 6.0))
	var now: float = _now()
	if not force and now - float(_line_t.get(category, -INF)) < gap:
		return false
	_line_t[category] = now
	var ok: bool = brain.squad.callout(brain, category, true, at, text)
	if not ok and category.begins_with("EE_ACK_"):
		ok = brain.squad.callout(brain, "EE_ACK", true, at, text)
	elif not ok and (category.begins_with("EE_CANT_") or category == "EE_PLAYER_ONLY"):
		ok = brain.squad.callout(brain, "EE_CANT", true, at, text)
	if not ok and at != Vector3.INF:
		brain.squad.ping(at, text if text != "" else category.replace("EE_", "").replace("_", " "), brain)
	return ok


func say_cant(code: String) -> void:
	_say(BotEECatalog.cant_category(code), true)


func _announce_start() -> void:
	var t: Dictionary = task["def"]
	var cat: String = "EE_PLAYER_ONLY" if str(task["type"]) == "escort" else "EE_ACK_" + str(task["type"]).to_upper()
	var at: Vector3 = Vector3.INF
	var label: String = str(t.get("ping", "EGG"))
	var w: Dictionary = snapshot(task["qid"], task["sid"], t, task.get("focus"), bool(task["ordered"]), str(task["type"]))
	var p: Dictionary = plan(str(task["type"]), t, w)
	var n: Node3D = (p.get("node") if is_instance_valid(p.get("node")) else null) as Node3D
	if n != null and is_instance_valid(n):
		at = n.global_position + Vector3.UP * 1.2
	elif p.has("pos"):
		at = (p["pos"] as Vector3) + Vector3.UP * 1.2
	_say(cat, true, at, label)


func _progress_line(n: Node3D) -> void:
	var t: Dictionary = task["def"]
	# T-086: a step whose data gives the one who did it a story line (on_item "vo_actor") speaks for itself
	for a: Variant in QuestManager.step_def(task["qid"], task["sid"]).get("on_item", []):
		if (a as Dictionary).has("vo_actor"):
			return
	_say("EE_PROGRESS", false, n.global_position + Vector3.UP * 1.0 if n != null and is_instance_valid(n) else Vector3.INF, str(t.get("ping", "")))


## T-086: may this bot make a commit-rule input now? The agent always; Full Partner after the hand-off wait.
func _commit_ok() -> bool:
	if not active():
		return false
	var waited: float = (_now() - float(task["handoff_t"])) if task.has("handoff_t") else -1.0
	return BotEECatalog.commit_open(str(task.get("source", "")), waited, brain != null and brain.is_player_bot, _cfg())


static func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()
