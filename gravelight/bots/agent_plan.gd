class_name AgentPlan
extends RefCounted
## The player bot's game plan (T-071 pass 2): the order a skilled solo player spends in on a map, from
## data/gravelight/ai/player_bot.json "plans" (one list per map key, e.g. "map00"). Each step is one of
##   {"door": "<BuyDoor.door_id>"}            bought (open)
##   {"power": true}                           the map's power on
##   {"perk": "<perk id>"}                     drunk (lost on a down: it becomes the current step again)
##   {"gun": "<weapon id>", "or_tier": 3.6}    held (or any gun of that economy.json tier or better)
##   {"crucible": "<weapon id>"}               held upgraded (Crucible); "*" any gun
##   {"crucible": "*", "tier": 2}              held taught twice (3: three times; T-121)
## A step may carry "from_round" (not before that round). The current step is the first one not done; the
## agent's economy (BotEconomy.candidates) then keeps only what that step needs, plus what keeps it alive
## anyway (ammo, an ammo box, the boards, the power switch). With every step done (or no plan for
## the map) the ordinary economy runs. "train_at" lists the map's loops the trainer prefers, best first
## (BotTrainer: plan_bonus on the loop score). The pure parts are unit-tested (test_player_bot.gd).
## The easter egg (T-086): a separate "egg" block per map ({quest, after: [steps that must be done first],
## from_round, max_pressure, quiet_m, value, every_s}). It never sits in the spend order: whenever its moment is
## there (egg_ready) and the agent is quiet (egg_value > 0: a break, the crawler break, or nothing near in the
## first rounds), tick_egg gives the agent the next open step through the squad's BotEEHub (the same planners
## and executors the squad bots use; the agent is the player, so it may make the commit), and the brain's
## ee_task action carries it out between the fights. Progress is kept by the QuestManager, so a task paused for
## a round resumes in the next quiet moment.

## The last unfiltered candidates' labels (the soak's --trace).
static var last_raw: PackedStringArray = PackedStringArray()

const ALWAYS: PackedStringArray = ["repair", "ammo", "ammo_box", "power"]


static func plan_for(map_key: String) -> Dictionary:
	var plans: Dictionary = (BotAIData.table("player_bot").get("plans", {}) as Dictionary)
	return plans.get(map_key, {}) as Dictionary


## T-587: does `node` stand in the district the agent stands in? Always true on a separate map. A plan is carried
## out where it was written for: the door on the way to another district's tonic would be the district's own gate
## and the freight road behind it.
static func _in_district(brain: BotBrain, node: Node3D) -> bool:
	if brain.squad == null or brain.squad.map == null:
		return true
	var id: String = String(brain.squad.map.map_id)
	return TrainingRoute.key_at(id, node.global_position) == TrainingRoute.key_at(id, brain.player.global_position)


## T-587: the map key this brain's plan is read by. On a joined map that is the district the agent stands in
## (Kaltenbrunn's plan in Kaltenbrunn, Totenhafen's at the harbour): the Inn's plan there asked for the Inn's wall
## guns, doors and tonics from behind two shut gates, and the agent bought nothing all match.
static func key_for(brain: BotBrain) -> String:
	return TrainingRoute.key_at(String(brain.squad.map.map_id), brain.player.global_position)


## Pure: is `step` done in state `st` {doors: {id: true}, power: bool, perks: [ids], guns: [{id, upgraded, tier}],
## round: int}?
static func step_done(step: Dictionary, st: Dictionary) -> bool:
	if step.has("door"):
		return (st.get("doors", {}) as Dictionary).has(str(step["door"]))
	if step.has("power"):
		return bool(st.get("power", false))
	if step.has("perk"):
		# (U10 T-172: or one it can never buy now: the solo Second Wind's machine retired after its uses, or the
		# perk cap is full; the plan sat on that step for five rounds with 36,000 Scrip and an MP40)
		return (st.get("perks", []) as Array).has(str(step["perk"])) or (st.get("perks_never", []) as Array).has(str(step["perk"]))
	if step.has("gun"):
		for g: Variant in st.get("guns", []):
			var gd: Dictionary = g as Dictionary
			if str(gd.get("id", "")) == str(step["gun"]) or float(gd.get("tier", 0.0)) >= float(step.get("or_tier", INF)):
				return true
		return false
	if step.has("crucible"):
		for g2: Variant in st.get("guns", []):
			var gd2: Dictionary = g2 as Dictionary
			if bool(gd2.get("upgraded", false)) and (str(gd2.get("id", "")) == str(step["crucible"]) or str(step["crucible"]) == "*") 					and int(gd2.get("ctier", 1)) >= int(step.get("tier", 1)):
				return true   # T-121: {"crucible": "*", "tier": 2} = a gun taught twice
		return false
	return true   # an unknown step never blocks the plan


## Pure: the first step not done (and due by its from_round), or {} when the plan is through.
static func current(steps: Array, st: Dictionary) -> Dictionary:
	for s: Variant in steps:
		var step: Dictionary = s as Dictionary
		if int(step.get("from_round", 0)) > int(st.get("round", 0)):
			return {}   # not yet: hold the Scrip (nothing later jumps the queue)
		if not step_done(step, st):
			return step
	return {}


## Pure: may the economy's candidate {kind, id} go ahead while `step` is the current one?
static func allows(step: Dictionary, kind: String, id: String) -> bool:
	if ALWAYS.has(kind):
		return true
	if step.is_empty():
		return true
	match kind:
		"door":
			return str(step.get("door", "")) == id
		"perk":
			return str(step.get("perk", "")) == id
		"gun":
			return str(step.get("gun", "")) == id
		"crucible":
			return step.has("crucible")
	return false


# ---------------------------------------------------------------- the easter egg (T-086)

static var _egg_next_t: Dictionary = {}   # pid -> squad time of the next egg try


## The map's "egg" block ({} none).
static func egg_block(map_key: String) -> Dictionary:
	return plan_for(map_key).get("egg", {}) as Dictionary


## Pure: is the egg block's moment here? `st` is the plan state plus "eggs": {quest id: complete}.
static func egg_ready(egg: Dictionary, st: Dictionary) -> bool:
	if egg.is_empty() or str(egg.get("quest", "")) == "":
		return false
	if bool((st.get("eggs", {}) as Dictionary).get(str(egg["quest"]), false)):
		return false
	if int(egg.get("from_round", 0)) > int(st.get("round", 0)):
		return false
	for s: Variant in egg.get("after", []):
		if not step_done(s as Dictionary, st):
			return false
	return true


## Pure: may the egg take the agent into a round? Before the block's `crawler_after` steps are done (Ironhide on
## Map 0) egg work is for the round breaks only: no crawler breaks for it, nothing mid-round (the soak: at 100 HP
## a walk upstairs for a note, or the leg-shooting standoff that makes a crawler, killed it at round 3).
static func egg_full(egg: Dictionary, st: Dictionary) -> bool:
	if not egg_ready(egg, st):
		return false
	for s: Variant in egg.get("crawler_after", []):
		if not step_done(s as Dictionary, st):
			return false
	return true


## May the agent's egg task run right now? (BotEE.value asks: 0 otherwise, so the brain does something else.)
static func egg_may_work_now(brain: BotBrain) -> bool:
	if brain == null or brain.squad == null or brain.squad.map == null:
		return true
	var egg: Dictionary = egg_block(key_for(brain))
	if egg.is_empty() or egg_full(egg, state_with_eggs(brain)):
		return true
	return RoundManager.state != RoundManager.State.ROUND or brain.in_break()


## U10 (T-163): an errand worth the errand window (BotTrainer.errand_window): the plan's current step affordable
## (the power: not on yet), or an open egg step for the agent.
static func errand_pending(brain: BotBrain) -> bool:
	if brain == null or brain.squad == null or brain.squad.map == null:
		return false
	var step: Dictionary = current_for(brain)
	if not step.is_empty():
		if step.has("power"):
			if not GameState.power_on:
				return true
		else:
			var keep: int = int((BotAIData.table("economy").get("reserve", {}) as Dictionary).get("min_scrip", 300))
			var pr: int = price_of(step, brain)
			if pr >= 0 and Economy.get_scrip(brain.player.player_id) >= pr + keep:
				return true
	return egg_pending(brain)


## U10 (T-163) pure: does the plan's purchase come before the egg in this break? A perk, gun or door step the agent
## can pay for (price + the reserve) while the brain has a buy to make (its buy score over buy_first_score): the
## 10-15 s breaks went to egg work (ee_task 0.85 beat buy 0.78) and the U10 god-mode soak's agent held 21,000 Scrip
## at round 12 without Ironhide (its plan's step since round 8). Never mid-round (the trainer owns the round).
static func buy_first_rule(step: Dictionary, price: int, scrip: int, keep: int, buy_score: float, in_round: bool, min_score: float = 0.3) -> bool:
	if in_round or step.is_empty() or price < 0:
		return false
	if not (step.has("perk") or step.has("gun") or step.has("door")):
		return false
	return scrip >= price + keep and buy_score > min_score


static func buy_first(brain: BotBrain) -> bool:
	if brain == null or not brain.is_player_bot or brain.squad == null or brain.squad.map == null:
		return false
	var step: Dictionary = current_for(brain)
	if step.is_empty():
		return false
	var keep: int = int((BotAIData.table("economy").get("reserve", {}) as Dictionary).get("min_scrip", 300))
	return buy_first_rule(step, price_of(step, brain), Economy.get_scrip(brain.player.player_id), keep,
		float(brain.scores.get("buy", 0.0)), RoundManager.state == RoundManager.State.ROUND and not brain.in_break())


## Pure: the value of starting egg work now (0 = not now): in a quiet moment (a break, the crawler break) or
## with nothing within quiet_m, and the threat pressure under max_pressure.
static func egg_value(egg: Dictionary, quiet: bool, pressure: float, nearest_d: float) -> float:
	if not quiet and nearest_d < float(egg.get("quiet_m", 14.0)):
		return 0.0
	if pressure > float(egg.get("max_pressure", 0.3)):
		return 0.0
	return float(egg.get("value", 0.85))


## The plan state with the loaded quests' completion.
static func state_with_eggs(brain: BotBrain) -> Dictionary:
	var st: Dictionary = state_of(brain)
	var eggs: Dictionary = {}
	for qid: StringName in QuestManager.quest_ids():
		eggs[String(qid)] = QuestManager.is_complete(qid)
	st["eggs"] = eggs
	return st


## Is there egg work to do (the block's moment is here and the hub has an open step for the agent)? The crawler
## break holds the round open for it (AgentCrawler.errands_pending).
static func egg_pending(brain: BotBrain) -> bool:
	if brain.ee == null or brain.squad == null or brain.squad.ee == null or brain.squad.map == null:
		return false
	var egg: Dictionary = egg_block(key_for(brain))
	if not egg_full(egg, state_with_eggs(brain)):
		return false
	return brain.ee.active() or not brain.squad.ee.pick_for(brain, {}, true).is_empty()


## Every every_s: gives the agent the next open egg step when its moment is there (PlayerBot calls this).
static func tick_egg(brain: BotBrain) -> void:
	if brain == null or brain.ee == null or brain.squad == null or brain.squad.ee == null or brain.squad.map == null:
		return
	if brain.ee.active() or brain.player.downed or brain.player.spectating:
		return
	var pid: int = brain.player.player_id
	var now: float = brain.squad.time()
	var egg: Dictionary = egg_block(key_for(brain))
	var every: float = float(egg.get("every_s", 2.0))
	var nxt: float = float(_egg_next_t.get(pid, -INF))
	if now < nxt and nxt - now <= every * 2.0:
		return   # (a static clock: a new match's squad time starts over, so a stale far-off value never blocks it)
	_egg_next_t[pid] = now + every
	var st: Dictionary = state_with_eggs(brain)
	if not egg_ready(egg, st):
		return
	var quiet: bool = brain.in_break()
	if egg_value(egg, quiet, brain.perception.pressure, brain.perception.nearest_d) <= 0.0:
		return
	if buy_first(brain):
		return   # U10 (T-163): the plan's purchase takes this break
	if not quiet and brain.trainer != null and brain.trainer.owns_round():
		return   # the trainer owns this round: egg work in the break (or the crawler break)
	if not egg_full(egg, st) and RoundManager.state == RoundManager.State.ROUND and not quiet:
		return   # before Ironhide: the round breaks only (and the errand window, U10)
	if OS.has_environment("EGG_DEBUG"):
		print("[egg debug] t=%.0f r%d trying a pick (quiet %s, pressure %.2f)" % [now, RoundManager.current_round, str(quiet), brain.perception.pressure])
	var pick: Dictionary = brain.squad.ee.pick_for(brain, {}, true)
	if pick.is_empty():
		if OS.has_environment("EGG_DEBUG"):
			var why: PackedStringArray = []
			for qid: StringName in QuestManager.quest_ids():
				for step: Variant in QuestManager.steps_of(qid):
					var sid: StringName = StringName(str((step as Dictionary)["id"]))
					if QuestManager.is_active(qid, sid):
						var r: Dictionary = brain.squad.ee.try_brain(brain, qid, sid, BotEECatalog.task_def(step as Dictionary), true, null)
						why.append("%s: %s %s" % [sid, str(r.get("code", "")), str(r.get("reason", ""))])
			print("[egg debug] t=%.0f r%d no pick: %s | quiet %s state %s" % [now, RoundManager.current_round, ", ".join(why), str(quiet), str(RoundManager.state)])
		return
	brain.squad.ee.start_on(brain, pick["qid"], pick["sid"], pick["t"], true, "agent", null, str(pick["as"]))


## The agent's state for the pure rules.
static func state_of(brain: BotBrain) -> Dictionary:
	var doors: Dictionary = {}
	for n: Node in brain.get_tree().get_nodes_in_group(&"doors"):
		if n is BuyDoor and (n as BuyDoor).is_open:
			doors[String((n as BuyDoor).door_id)] = true
	var perks: Array = []
	for p: Variant in PerkManager.owned(brain.player.player_id):
		perks.append(str(p))
	var never: Array = []
	var here: Dictionary = {}   # T-587: the tonics sold in the agent's own district
	var key: String = key_for(brain) if brain.squad != null and brain.squad.map != null else ""
	for pm: Node in brain.get_tree().get_nodes_in_group(&"perk_machines"):
		var pid2: StringName = StringName(str(pm.get("perk_id")))
		if PerkManager.can_buy(brain.player.player_id, pid2) in [&"gone", &"cap"]:
			never.append(String(pid2))
		if pm is Node3D and key != "" and _in_district(brain, pm as Node3D):
			here[String(pid2)] = true
	if key != "" and not TrainingRoute.joined_places(String(brain.squad.map.map_id)).is_empty():
		# T-587: on a joined map a plan's tonic that no machine of this district sells is not waited for (it stands
		# in another district, behind the gates): the step is passed over, as one whose machine has retired is
		for st: Variant in plan_for(key).get("steps", []):
			var want: String = str((st as Dictionary).get("perk", ""))
			if want != "" and not here.has(want) and not never.has(want):
				never.append(want)
	var guns: Array = []
	var eco: Dictionary = BotAIData.table("economy")
	for w: WeaponInstance in brain.player.weapons.slots:
		guns.append({"id": String(w.base_id()), "upgraded": w.upgraded, "tier": BotEconomy.tier_of(String(w.base_id()), w.upgraded, eco, w.tier),
			"ctier": w.tier if w.upgraded else 0})
	return {"doors": doors, "power": GameState.power_on, "perks": perks, "perks_never": never, "guns": guns, "round": RoundManager.current_round}


## The current step for this brain's map ({} = none / the plan is through).
static func current_for(brain: BotBrain) -> Dictionary:
	if brain.squad == null or brain.squad.map == null:
		return {}
	var plan: Dictionary = plan_for(key_for(brain))
	var steps: Array = plan.get("steps", [])
	var rj: BotRocketJump = (brain.loco as BotLocomotion).rocket if brain.loco is BotLocomotion else null
	if steps.is_empty() and rj == null:
		return {}
	var st: Dictionary = state_of(brain)
	var cur: Dictionary = current(steps, st)
	if rj != null:
		# T-406: stuck often enough this match without Rocket Man: its rocket jump goes ahead of the plan's step
		# (BotRocketJump.plan_step: when the spend order allows it; the reason rides on the errand's label)
		var first: Dictionary = rj.plan_step(brain, cur, steps, st)
		if not first.is_empty():
			return first
	return cur


## Pure (pass 3): the steps that may go ahead of the current one while it can't be done: of the next `n` undone
## steps after it (each due by its from_round): while the current step is unaffordable (its price over
## `spendable`), those cheaper than it; while it is affordable but has to wait (a perk in the cellar mid-round, a
## door the agent can't reach from here), any of them. `prices`: step index -> Scrip (a step with no known price
## never skips). A "firm" current step is never jumped. The current step stays first in line.
static func later_steps(steps: Array, st: Dictionary, n: int, prices: Dictionary, spendable: int = 0) -> Array:
	var out: Array = []
	var cur_i: int = -1
	var seen: int = 0
	for i: int in steps.size():
		var step: Dictionary = steps[i] as Dictionary
		if int(step.get("from_round", 0)) > int(st.get("round", 0)):
			break
		if step_done(step, st):
			continue
		if cur_i < 0:
			cur_i = i
			if bool(step.get("firm", false)):
				return out
			continue
		if seen >= n:
			break
		seen += 1
		if prices.has(i) and prices.has(cur_i) and (int(prices[i]) < int(prices[cur_i]) or int(prices[cur_i]) <= spendable):
			out.append(step)
	return out


## The price of a step on this map (-1: unknown / not on the map). Power: 0.
static func price_of(step: Dictionary, brain: BotBrain) -> int:
	if step.has("power"):
		return 0
	if step.has("perk"):
		return PerkManager.price(StringName(str(step["perk"]))) if not PerkManager.perk_data(StringName(str(step["perk"]))).is_empty() else -1
	if step.has("crucible"):
		var t: int = int(step.get("tier", 1))
		return Crucible.price_for(&"upgrade", GLData.table("economy"), t - 1)   # tier 1: 5000, II: 7500, III: 10000
	if step.has("door"):
		for n: Node in brain.get_tree().get_nodes_in_group(&"doors"):
			if n is BuyDoor and String((n as BuyDoor).door_id) == str(step["door"]):
				return (n as BuyDoor).cost
		return -1
	if step.has("gun") and brain.squad != null:
		for wb: WallBuy in brain.squad.wall_buys():
			if is_instance_valid(wb) and String(wb.weapon_id) == str(step["gun"]):
				return wb.price()
	return -1


## BotEconomy.candidates' last word for the player bot: only what the plan's current step needs (and ALWAYS).
## Pass 3: when the current step can't be done now (not affordable, or its errand waits for a break), the next
## few cheaper steps (plans.skip_ahead) may go ahead of it, so the agent never stands in a break holding Scrip it
## can't spend (the pass-2 traces: 1,500-3,000 Scrip in hand while the yard door it needed was filtered out behind
## a Second Wind rebuy in the cellar).
static func filter(cands: Array[Dictionary], brain: BotBrain) -> Array[Dictionary]:
	# U10 (T-163): a free wonder from a bench (the Totenglocke, the Undertow) is never held back by the plan
	var wonders: Array[Dictionary] = []
	var rest: Array[Dictionary] = []
	for cd: Dictionary in cands:
		if bool(cd.get("wonder", false)) or str(cd.get("kind", "")) == BotFlak.KIND:   # T-394: nor a flak emplacement (BotFlak's own rule says when)
			wonders.append(cd)
		else:
			rest.append(cd)
	var out: Array[Dictionary] = _filter(rest, brain)
	out.append_array(wonders)
	return out


static func _filter(cands: Array[Dictionary], brain: BotBrain) -> Array[Dictionary]:
	var step: Dictionary = current_for(brain)
	last_raw = PackedStringArray(cands.map(func(x: Dictionary) -> String: return str(x.get("label", ""))))
	if step.is_empty():
		return cands
	var out: Array[Dictionary] = _matching(cands, step)
	if _has_buy(out):
		return out
	# the ordinary rules didn't offer the step (a door's per-round limit, a gun its tier table skips, range): the
	# plan's own errand, when the Scrip is there
	var quiet: bool = brain.in_break() or brain.perception.nearest_d >= 14.0
	if quiet:   # (its own errands wait for the break, or for a quiet moment: no walking off through a round)
		var own: Dictionary = errand_for(step, brain)
		if not own.is_empty():
			out.append(own)
			return out
	# pass 3: the current step can't be done now: a cheaper later step may
	var steps: Array = plan_for(key_for(brain)).get("steps", [])
	var n: int = int(plan_for(key_for(brain)).get("skip_ahead",
			(BotAIData.table("player_bot").get("plans", {}) as Dictionary).get("skip_ahead", 0)))
	if n <= 0:
		return out
	var prices: Dictionary = {}
	for i: int in steps.size():
		var pr: int = price_of(steps[i] as Dictionary, brain)
		if pr >= 0:
			prices[i] = pr
	var keep: int = int((BotAIData.table("economy").get("reserve", {}) as Dictionary).get("min_scrip", 300))
	for later: Variant in later_steps(steps, state_of(brain), n, prices, Economy.get_scrip(brain.player.player_id) - keep):
		var ls: Dictionary = later as Dictionary
		var more: Array[Dictionary] = _matching(cands, ls)
		if _has_buy(more):
			for m: Dictionary in more:
				if not ALWAYS.has(str(m.get("kind", ""))):
					out.append(m)
			return out
		if quiet:
			var own2: Dictionary = errand_for(ls, brain)
			if not own2.is_empty():
				out.append(own2)
				return out
	return out


static func _matching(cands: Array[Dictionary], step: Dictionary) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for cnd: Dictionary in cands:
		var node: Variant = cnd.get("node")
		var id: String = ""
		if node is BuyDoor:
			id = String((node as BuyDoor).door_id)
		elif node is PerkMachine:
			id = String((node as PerkMachine).perk_id)
		elif node is WallBuy:
			id = String((node as WallBuy).weapon_id)
		if allows(step, str(cnd.get("kind", "")), id):
			out.append(cnd)
	return out


static func _has_buy(cands: Array[Dictionary]) -> bool:
	for c: Dictionary in cands:
		if not ALWAYS.has(str(c.get("kind", ""))):
			return true
	return false


## The economy candidate for a door / perk / gun step, or {} (not affordable, not reachable, not on the map).
static func errand_for(step: Dictionary, brain: BotBrain) -> Dictionary:
	var pid: int = brain.player.player_id
	var scrip: int = Economy.get_scrip(pid)
	var keep: int = int((BotAIData.table("economy").get("reserve", {}) as Dictionary).get("min_scrip", 300))
	var me: Vector3 = brain.player.global_position
	var tree: SceneTree = brain.get_tree()
	if step.has("door"):
		for n: Node in tree.get_nodes_in_group(&"doors"):
			var d: BuyDoor = n as BuyDoor
			if d == null or d.is_open or String(d.door_id) != str(step["door"]) or not d.can_interact(brain.player):
				continue
			if scrip < d.cost + keep or not brain.squad.can_claim(d, pid) or not brain.reachable(BotBrain._door_side(d, me)):
				continue
			return {"node": d, "kind": "door", "value": 0.9, "cost": d.cost, "label": "open the %s (%d Scrip) (the plan)" % [BotBrain.door_label(d), d.cost]}
	elif step.has("perk"):
		for n2: Node in tree.get_nodes_in_group(&"perk_machines"):
			var pm: PerkMachine = n2 as PerkMachine
			if pm == null or String(pm.perk_id) != str(step["perk"]) or not pm.can_interact(brain.player) or not pm.is_powered():
				continue
			if not _in_district(brain, pm):
				continue   # T-587: the same tonic in another district of a joined map is not this plan's
			if brain.shop_skipped(pm):
				continue   # T-391: given up a moment ago (BotBrain.give_up_shop): the plan leaves it too, as the economy's list does
			var price: int = PerkManager.price(pm.perk_id)
			# T-391: the shop rule (T-382) here too: a spot on the machine's own floor, passed on as the errand's stand.
			# Before, the plan offered it by its front alone, with no stand: a machine the economy's list had just dropped
			# came straight back from here, and the agent set out and failed twice a second.
			var pstand: Vector3 = brain.shop_stand(pm)
			if pstand == Vector3.INF:
				# T-251: this match's deal stood the machine behind a door the plan has not opened (Map 0's tonics are
				# dealt onto perk spots all over the map): the step's errand is the closed door on the way to it
				var gate: BuyDoor = brain.economy.door_toward(BotBrain._front_of(pm)) if brain.economy != null else null
				if gate != null and gate.can_interact(brain.player) and scrip >= gate.cost + keep and brain.squad.can_claim(gate, pid):
					return {"node": gate, "kind": "door", "value": 0.9, "cost": gate.cost,
						"label": "open the %s (%d Scrip) (the way to %s)" % [BotBrain.door_label(gate), gate.cost, PerkManager.display_name(pm.perk_id)]}
				continue
			if scrip < price + keep or not brain.squad.can_claim(pm, pid):
				continue
			return {"node": pm, "kind": "perk", "value": 0.9, "cost": price, "stand": pstand,
				"label": "drink %s (%d Scrip) (%s)" % [PerkManager.display_name(pm.perk_id), price, str(step.get("why", "the plan"))]}   # (T-406: a step's own reason)
	elif step.has("gun"):
		for wb: WallBuy in brain.squad.wall_buys():
			if not is_instance_valid(wb) or String(wb.weapon_id) != str(step["gun"]) or not wb.is_visible_in_tree():
				continue
			if not _in_district(brain, wb):
				continue   # T-587: a chalk outline of the same gun in another district is a walk across the front
			if scrip < wb.price() + keep or not brain.squad.can_claim(wb, pid) or brain.shop_skipped(wb):
				continue
			var wstand: Vector3 = brain.shop_stand(wb)   # T-391: on its own floor, in sight of its board (see the perk above)
			if wstand == Vector3.INF:
				continue
			return {"node": wb, "kind": "gun", "value": 0.9, "cost": wb.price(), "stand": wstand,
				"label": "buy the %s wall gun (%d Scrip) (the plan)" % [BotBrain.weapon_name(wb.weapon_id), wb.price()]}
	return {}


## The trainer's bonus for a loop: plan_bonus for the plan's first open choice, less for the later ones.
## U10 (T-163) pure: the plan's loop order now. `train_at_after` rows ({"step": egg step id, "order": [...]}) take
## over once their step is done (`done`: step id -> true): Kaltenbrunn's egg moves underground from the Core Vault on
## (the Chapel, the Lab, the Core), and the agent kept training on the Headframe 90 m above it, the squad strung out
## between the floors.
static func train_order(plan: Dictionary, done: Dictionary) -> Array:
	var order: Array = plan.get("train_at", [])
	for row: Variant in (plan.get("egg", {}) as Dictionary).get("train_at_after", []):
		if bool(done.get(str((row as Dictionary).get("step", "")), false)):
			order = (row as Dictionary).get("order", order)
	return order


static func _done_steps_of(plan: Dictionary) -> Dictionary:
	var out: Dictionary = {}
	var q: StringName = StringName(str((plan.get("egg", {}) as Dictionary).get("quest", "")))
	if q == &"" or not QuestManager.quest_ids().has(q):
		return out
	for st: Variant in QuestManager.steps_of(q):
		var sid: StringName = StringName(str((st as Dictionary)["id"]))
		if QuestManager.is_step_done(q, sid):
			out[String(sid)] = true
	return out


static func loop_bonus(map_key: String, route_id: String, bonus: float) -> float:
	var order: Array = train_order(plan_for(map_key), _done_steps_of(plan_for(map_key)))
	var i: int = order.find(route_id)
	return 0.0 if i < 0 else bonus / float(i + 1)
