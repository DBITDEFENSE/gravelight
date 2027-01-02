class_name BotBrain
extends Node
## An AI teammate's brain (T-031; rebuilt for Update 03, T-055), a child of a bot Player (`is_bot`) or a companion
## (Jakub, U02 section 6). The orchestrator of perception -> utility -> aim -> locomotion:
##   BotPerception  senses (a sight cone with budgeted rays, hearing, the squad blackboard; no wallhacks), threat
##   BotUtility     every think (~5 Hz, staggered across bots) each action in data/gravelight/ai/actions.json
##                  scores 0..1 from its considerations (the context below) through response curves, x the
##                  personality (personality_<char>.json) x the squad role + an active order's boost; the best
##                  runs, with hysteresis for the running one (+ a commit bonus while it is mid-task)
##   BotActions     the executors: what to do this frame for the chosen action (Fight, Train, Hold, Retreat,
##                  Reload, Revive, Cover, Repair, Buy, Crate, Power-up, Follow, Regroup, Escort, Trap, Chatter,
##                  the planner's Objective, an Order); task actions run through BotTasks
##   BotAim         target choice, a human-like aim (reaction, convergence with overshoot, shrinking tracking
##                  error), fire discipline, reloads, weapon choice (the pistol-trap fix), the knife, grenades,
##                  the Totenglocke
##   BotEconomy     its own Scrip by priority, a reserve kept; never easter-egg objects, traps or the power switch
##                  unless ordered or the human already did that step
##   loco           the locomotion layer (BotLocomotion, U03 section 3; the BotMoveAdapter as the "v1" fallback)
## The squad blackboard (BotSquad.blackboard) holds what they share: known zombies (4 s memory), claims (revives,
## covers, windows), the training route, danger zones, power-ups, pings, roles.
## Kept from before: the local-AI planner (its directive is the Objective action's errand, a high-weight action),
## the U02 section 5 bonus perk and its lines, the RemoteBody poses, nameplates, barks, the command wheel
## (orders are high-weight actions for 60 s or until done; BotMetrics.command_issued / command_done).
## No cheats: no free pistol refills, no hidden health buff, no perception through walls. The spawn kit (Thompson,
## Ironhide, Second Wind) and the bonus perk are its visible advantages.

## Brain options (BotSquad.add_brain merges overrides before setup). perks: drinks perks (kit, bonus, shopping);
## bonus_perk; shopping: buys guns / doors / the Crucible / the crate; kit: the spawn kit; accuracy_mult: scales
## the aim error (~1.4 = "70% of a player"); personality: a personality_<id>.json profile ("" = its character);
## escort_pid: the player it escorts (Jakub: the one who freed him); armed: carries a gun (Jakub unarmed: the coal
## shovel); ammo_payer_pid / ammo_price_mult: who pays its ammo boxes and at what share (Jakub: the party at 0.5);
## revive_priority: 0 human, 1 bot, 2 companion (lower is revived first); counts_as_bot: it is in the squad's
## bot list for leading.
var options: Dictionary = {"perks": true, "bonus_perk": true, "shopping": true, "kit": true, "accuracy_mult": 1.0,
	"personality": "", "escort_pid": 0, "armed": true, "ammo_payer_pid": 0, "ammo_price_mult": 1.0, "revive_priority": 1}

var player: Player
var squad: BotSquad
var index: int = 0
var skill: Dictionary = {}
var personality: Dictionary = {}
var think_hz: float = 5.0
var perception: BotPerception
var aim: BotAim
## The locomotion layer: BotLocomotion (U03 section 3, bots.json "locomotion": "v2"), or the BotMoveAdapter over
## the T-031 movement ("v1", the soak's --loco=v1 A/B runs). The same API either way.
var loco
var actions: BotActions
var tasks: BotTasks
var economy: BotEconomy

## The running action (an actions.json id) and the last think's scores (the debug overlay).
var action: String = "idle"
var scores: Dictionary = {}
var top3: Array = []
var role: String = ""
## The errand a task action runs ({} none).
var task: Dictionary = {}
## Set by executors while mid-task this frame (a revive hold, a buy hold): the commit bonus at the next think.
var committed: bool = false
var revive_pid: int = 0
var cover_pid: int = 0

var kills: int = 0
var revives: int = 0
var doors_bought_total: int = 0
var doors_bought_round: int = 0
var upgrades: int = 0
var objectives_done: int = 0
var planner: BotPlanner = null
## Its easter-egg work (Update 04 section 5, T-067; BotEE, given by the squad's BotEEHub): the utility action ee_task.
var ee: BotEE = null
## U10 (T-163): Fernflug's set-pieces (the storm, a breach's pull, the meteors, the wing walk, the vent lever).
var setpieces: BotSetPieces = null
## Its map-mark order (Update 04 section 3, T-069; BotMarkTask, given by the squad's BotMarkOrders): the utility
## action mark_order.
var mark: BotMarkTask = null
var bonus_perk: StringName = &""
var bonus_said: bool = false
## Player bot mode (T-071, PlayerBot): this brain plays the local human's own survivor (BotSquad.player_bot, not
## in squad.brains), and its trainer (BotTrainer) runs the lead_train action.
var is_player_bot: bool = false
const Crossroads := preload("res://gravelight/bots/bot_crossroads.gd")
var crossroads: Crossroads
const Front := preload("res://gravelight/bots/front_bot.gd")
var front: Front
var trainer: BotTrainer = null
## T-071 pass 3: the player bot's crawler break (AgentCrawler; null for the bots).
var crawler: AgentCrawler = null
## The legacy squad order (BotConfig.COMMANDS) this bot follows; `order_id()` is the full one.
var command: StringName = &"follow"

## Profiling (the 0.5 ms per bot budget): microseconds spent in this brain, physics frames counted.
var us_total: float = 0.0
var us_think: float = 0.0
var frames: int = 0
var thinks: int = 0

var shots: int:
	get:
		return aim.shots if aim != null else 0
var target: Zombie:
	get:
		return aim.target if aim != null else null
var teleports: int:
	get:
		return int(loco.get("teleports")) if loco != null and loco.get("teleports") != null else 0
var choke_reports: int:
	get:
		return int(loco.get("choke_reports")) if loco != null and loco.get("choke_reports") != null else 0

var _cfg: Dictionary = {}
var _acfg: Dictionary = {}
var _curves: Dictionary = {}
var _pcfg: Dictionary = {}
var _rng: RandomNumberGenerator = RandomNumberGenerator.new()
var _think_t: float = 0.0
## T-237: the squad's think count when this brain's last tick ended (think_slot), and what it found in or out of
## reach lately (_reachable: a half-metre cell -> [squad time, reachable]).
var _seen_seq: int = 0
var _reach_cache: Dictionary = {}
var _reach_stamp: int = -1
var _reach_from: Vector3 = Vector3.INF   # where the bot stood when the answers were taken
## T-237: a think waits at most this long for its turn (the squad thinks one brain per tick).
const THINK_WAIT_MAX_S: float = 0.1
## T-237: how long a reachability answer is kept (doors opening clear it at once: BotSquad._on_door_opened).
const REACH_TTL_S: float = 4.0
var _nav_ready: bool = false
var _was_down: bool = false
var _was_out: bool = false
var _was_committed: bool = false
var _sticky: bool = false
var _action_t: float = 0.0
var _stand_cache: Dictionary = {}
var _doors: Array[BuyDoor] = []
var _traps: Array[Node] = []
var _levers: Array[Node] = []
var _bonus_due_t: float = INF
var _sprint_t: float = 0.0
var _chatter_next: float = 0.0
var _ctx: Dictionary = {}
# orders
var _order_id: StringName = &""
var _order_t: float = -INF
var _order_node: Node = null
var _order_at: Vector3 = Vector3.INF
var _order_reported: bool = true
var _order_done: bool = false
## T-127: the last tonic errand's answer from the machine (&"" none yet): JakubCompanion reads and clears it.
var tonic_result: StringName = &""
# hold / power-ups / traps / planner
var _hold: Dictionary = {}
var _hold_key: String = ""
var _hold_t: float = -10.0
var _powerup_key: Variant = null
var _powerup_v: float = 0.0
var _trap_c: Dictionary = {}
var _planner_c: Dictionary = {}
var _revive_path_m: float = INF
var _revive_path_t: float = -10.0
var _human_used_traps: Dictionary = {}
var _task_block_t: float = -1.0
var _swarm_block_until: float = -1.0
## The last few thinks in short (soak diagnostics: BotSquad's down log prints them when this bot goes down).
var recent: PackedStringArray = PackedStringArray()
## T-382: where to stand to use a shop, on the shop's own floor (shop_stand: node id -> [squad time, spot]); the shops
## it gave up on for a while (node id -> [until, why]) and the last of them in words (its plan line: the debug label,
## the status line).
var _shop_stand_cache: Dictionary = {}
var _shop_skip: Dictionary = {}
var last_give_up: String = ""
var _give_up_until: float = -1.0


func setup(bot_player: Player, bot_squad: BotSquad, i: int) -> void:
	player = bot_player
	squad = bot_squad
	index = i
	_cfg = BotConfig.cfg()
	_acfg = BotAIData.table("actions")
	_curves = BotAIData.table("curves")
	_pcfg = GLData.table("player")
	var skill_name_: String = str(options.get("skill", ""))   # T-071: the player bot aims with its own preset
	skill = BotConfig.skill(_cfg, skill_name_ if skill_name_ != "" else GameState.bot_skill)
	var pid_name: String = str(options.get("personality", ""))
	personality = BotAIData.personality(pid_name if pid_name != "" else String(player.character_id))
	think_hz = float(_acfg.get("think_hz", 5.0)) * float(skill.get("think_hz_mult", 1.0))
	_rng.randomize()
	_think_t = 0.2 / maxf(1.0, float(squad.brains.size() + 1)) * float(i) + 0.05   # stagger the squad's thinking
	player.bot_damage_mult = 1.0   # no hidden health buff (Update 03 section 7)
	perception = BotPerception.new()
	perception.setup(player, squad)
	if BotLocomotion.enabled(_cfg):
		loco = BotLocomotion.new()
	else:
		loco = BotMoveAdapter.new()
		loco.index = i
	loco.setup(player, squad)
	if is_instance_valid(squad.map) and squad.map.one_front:
		front = Front.new(self)
	aim = BotAim.new()
	aim.setup(self)
	actions = BotActions.new()
	actions.setup(self)
	tasks = BotTasks.new()
	tasks.setup(self)
	economy = BotEconomy.new()
	economy.setup(self)
	setpieces = BotSetPieces.new()
	setpieces.setup(self)
	command = squad.command
	GLBus.explosion.connect(_on_explosion)
	GLBus.player_damaged.connect(_on_player_damaged)
	GLBus.trap_activated.connect(_on_trap_activated)
	PerkManager.overclock_triggered.connect(func(pid: int, _spent: float) -> void:
		if pid == player.player_id:
			bonus_event("overclock"))
	GLBus.scrip_changed.connect(func(pid: int, _total: int, delta: int) -> void:   # T-141: Ledger Lager, the first sum it earns
		if pid == player.player_id and delta > 0 and not Economy.moving:
			bonus_event("earn"))


func skill_name() -> String:
	return GameState.bot_skill


func _ready() -> void:
	for n: Node in get_tree().get_nodes_in_group(&"doors"):
		if n is BuyDoor:
			_doors.append(n as BuyDoor)
	for t: Node in get_tree().get_nodes_in_group(&"traps"):
		if t.has_method("danger_contains"):
			_traps.append(t)
	var root: Node = get_tree().current_scene if get_tree().current_scene != null else get_tree().root
	for lv: Node in root.find_children("*", "TrapLever", true, false):
		_levers.append(lv)


func loco_doors() -> Array[BuyDoor]:
	return _doors


# ================================================================== orders (the command wheel)

## A squad order (BotSquad.set_command): any id from bots.json commands.orders. `node` = what the human pointed
## at for "open_door" / "fetch_part" (a door, a buildable part, the power switch).
func on_order(order_id: StringName, at: Vector3 = Vector3.INF, node: Node = null) -> void:
	_order_id = order_id
	_order_t = squad.time()
	_order_node = node
	_order_at = at
	_order_reported = false
	_order_done = false
	if order_id == &"buy_tonic" and is_instance_valid(node):
		# A companion can cache "no stand" during the first navigation update
		# after a door opens. Recheck the ordered machine on the current floor.
		_shop_stand_cache.erase(node.get_instance_id())
		_reach_cache.clear()
	if BotConfig.COMMANDS.has(order_id):
		command = order_id
	_think_t = 0.0
	if order_id == &"free":
		_order_done = true   # T-417: "Spread out" is a stance (BotSquad.close_follow), not an errand
		_report_order()
	if not task.is_empty():
		drop_task()
	BotMetrics.command_issued(player.player_id, order_id)
	if order_id == &"save_scrip" or ((order_id == &"open_door" or order_id == &"fetch_part") and node == null):
		_report_order()


## Kept for callers of the T-031 API: a built-in order.
func on_command(cmd: StringName) -> void:
	on_order(cmd)


## The order in force ("" after it ran out or was done): orders last actions.json orders.<id>.duration_s.
func order_id() -> StringName:
	if _order_id == &"" or _order_done:
		return &""
	var o: Dictionary = (_acfg.get("orders", {}) as Dictionary).get(String(_order_id), {})
	if BotUtility.order_strength(squad.time() - _order_t, float(o.get("duration_s", 60.0))) <= 0.0:
		return &""
	return _order_id


func order_node() -> Node:
	return _order_node if _order_node != null and is_instance_valid(_order_node) else null


func _report_order() -> void:
	if not _order_reported:
		_order_reported = true
		BotMetrics.command_done(player.player_id, _order_id)


## Ammo fraction (magazine + reserve) of the gun in `slot`; 1.0 when there is no such gun.
func _slot_ammo(slot: int) -> float:
	return resupply_ammo_of(player.weapons.slots, slot, 1.0)


## Which actions answer an order (the response time ends when one of them runs).
static func order_response(order_id: StringName) -> PackedStringArray:
	match order_id:
		&"hold":
			return ["hold", "fight", "repair"]
		&"follow":
			return ["follow", "regroup", "front_regroup", "fight", "train"]
		&"train":
			return ["train", "follow"]
		&"repair":
			return ["repair"]
		&"revive":
			return ["revive", "cover"]
		&"buy_perks":
			return ["buy"]
		&"open_door", &"fetch_part", &"buy_tonic":
			return ["order"]
	return []


# ================================================================== the bonus perk (U02 section 5)

func bonus_event(kind: String) -> void:
	if bonus_said or bonus_perk == &"" or player.downed:
		return
	var bcfg: Dictionary = _cfg.get("bonus_perk", {})
	if kind != "fallback" and BotConfig.bonus_trigger(bcfg, bonus_perk) != kind:
		return
	if not GLVO.PERK_TOKENS.has(bonus_perk):
		bonus_said = true
		return
	bonus_said = squad.callout(self, "BONUS_" + str(GLVO.PERK_TOKENS[bonus_perk]), true)


func _on_explosion(pos: Vector3, radius: float) -> void:
	if player != null and player.is_inside_tree() and pos.distance_to(player.global_position) < radius + 3.0:
		bonus_event("explosion")


func _on_player_damaged(pid: int, amount: float) -> void:
	if pid == player.player_id and amount > 0.0 and player.hp < player.max_hp * 0.6:
		bonus_event("hurt")


func _on_trap_activated(trap_id: StringName, by_player: int) -> void:
	if GameState.human_ids().has(by_player):
		_human_used_traps[trap_id] = true


## A new round: claims, door counts and the bonus-perk fallback. (No free pistol refill: Update 03 section 7.)
func on_round_started() -> void:
	doors_bought_round = 0
	economy.crate_pulls_this_round = 0
	economy.bank_visits_round = 0
	economy.invalidate()
	aim.on_round_started()
	_hold = {}
	_hold_key = ""
	if RoundManager.current_round >= int((_cfg.get("bonus_perk", {}) as Dictionary).get("fallback_round", 4)) and not bonus_said:
		_bonus_due_t = squad.time() + 6.0


# ================================================================== per frame

func _physics_process(delta: float) -> void:
	if player == null or not player.is_inside_tree() or GameState.phase != GameState.Phase.PLAYING:
		return
	if player.carry is LadderClimb and player.has_meta(&"deep"):
		_pose(delta)
		_local_view(delta)
		return
	if not _nav_ready:
		_nav_ready = NavigationServer3D.map_get_iteration_id(player.get_world_3d().navigation_map) > 0
		if not _nav_ready:
			return
	var t0: int = Time.get_ticks_usec()
	_was_committed = committed or _was_committed
	committed = false
	aim.tick_timers(delta)
	if player.spectating:
		_set_action("out")
		_was_out = true
		aim.cancel_reload()
		squad.blackboard.release_all(player.player_id)
		_pose(delta)
		_local_view(delta)
		_account(t0)
		return
	if player.downed:
		_was_down = true
		_think_t -= delta
		if _think_t <= 0.0:
			_think_t = 1.0 / maxf(1.0, think_hz)
			perception.sense(squad.time())
			aim.think(squad.time())
		_set_action("downed")
		_tick_downed(delta)
		_pose(delta)
		_local_view(delta)
		_account(t0)
		return
	if _was_down or _was_out:
		# up again (revived, or respawned after a bleed-out): the kit's perks again, its guns after a respawn
		if bool(options.get("kit", true)) and bool((_cfg.get("spawn_kit", {}) as Dictionary).get("restore_after_down", true)):
			squad.apply_kit(player, _was_out)
		_was_down = false
		_was_out = false
		action = "idle"
	player._update_health(delta)
	if front != null and ee != null and ee.active() and not ee.task.get("ordered",false) and not front.local_quest(ee.task.qid):
		ee.cancel("district change")
	if player.carry != null and (player.carry.is_in_group(&"front_bomber") or player.carry is JetFlight or (front != null and player.carry is Parachute)):
		_pose(delta)
		_local_view(delta)
		_account(t0)
		return
	if player.carry != null and player.carry.is_in_group(&"front_train"):
		_ride_train(delta)
		_pose(delta)
		_local_view(delta)
		_account(t0)
		return
	if player.has_meta(&"front_board"):
		var train := (player.get_meta(&"front_board") if is_instance_valid(player.get_meta(&"front_board")) else null) as Node
		if is_instance_valid(train) and train.state == &"boarding" and player.carry == null:
			loco.move_to(train.platforms[train.dock], 0.95, 1.2)
			loco.tick(delta)
			_pose(delta)
			_local_view(delta)
			_account(t0)
			return
		player.remove_meta(&"front_board")
	_think_t -= delta
	if _think_t <= 0.0 and think_slot():
		_think_t = 1.0 / maxf(1.0, think_hz)
		var tt: int = Time.get_ticks_usec()
		_think()
		us_think += float(Time.get_ticks_usec() - tt)
		thinks += 1
		squad.think_seq += 1
	loco.clear_look()   # a look lasts one frame: the aim layer (or the executor) asks again every frame
	var pt: int = BotProf.t()
	if aim.break_free():
		loco.stop()   # U10 (T-163): held by a boss's grab: knife it free (the action waits)
	elif action == "front_regroup":
		front.run(delta)
		if player.carry != null:
			return
	elif action == "crossroads":
		crossroads.run(delta)
		if player.carry != null:
			return
	elif player.has_meta(&"deep") and player.get_meta(&"deep").bot_step(player,loco):
		if player.carry != null:
			return
	else:
		actions.run(action, delta)
	if BotProf.on:
		BotProf.add(StringName("act." + action), pt)
	pt = BotProf.t()
	loco.tick(delta)
	BotProf.add(&"loco", pt)
	_sprint_t = _sprint_t + delta if player.sprinting else 0.0
	if _sprint_t > 1.0:
		bonus_event("sprint")
	pt = BotProf.t()
	_pose(delta)
	_local_view(delta)
	BotProf.add(&"pose", pt)
	_account(t0)


## T-237: may this brain think on this tick? One brain of the squad thinks per physics tick: a think is the
## brain's one heavy step (senses with their rays, the shared blackboard, the errand list with its path queries,
## every action scored), and two or three landing on one tick was a frame-time spike (the stagger set at setup is
## lost whenever an errand ends or an order comes: those think at once). A brain whose turn it is not waits a tick,
## THINK_WAIT_MAX_S at most. True when no other brain has thought since this one's last tick ended.
func think_slot() -> bool:
	return squad.think_seq == _seen_seq or _think_t < -THINK_WAIT_MAX_S or not BotProf.opt


## T-237: forgets what was in or out of reach (a door opened, the bot was moved).
func forget_reach() -> void:
	_reach_cache.clear()
	# T-251: and where to stand to use things, and the way to the power. A door just opened: the agent bought the last
	# door on the way to Map 0's lever (three doors down since UPDATE 19), still held "no stand point at the lever"
	# (4 s) and "no way to the power" (3 s) from its walk up to the door, found nothing to do and ran back to the
	# taproom with the lever 8 m in front of it (ai_soak botmode: power_round 0 in three of four runs)
	_stand_cache.clear()
	_shop_stand_cache.clear()
	if economy != null:
		economy.forget_power_plan()


## T-071: the player bot's body is the local Player: its camera and viewmodel follow what the brain did this frame.
func _local_view(delta: float) -> void:
	if player.is_local and player.bot_driven:
		player.bot_view_tick(delta, aim.reloading, float(aim.get("_reload_t")), aim.ads_visual())


func _account(t0: int) -> void:
	_seen_seq = squad.think_seq   # T-237 (think_slot): whoever thinks after this is ahead of this brain's next tick
	us_total += float(Time.get_ticks_usec() - t0)
	frames += 1


## Average milliseconds per physics frame this brain has cost (perception, utility, aim, locomotion).
func ms_per_frame() -> float:
	return us_total / 1000.0 / float(maxi(1, frames))


func _set_action(id: String) -> void:
	if action == id:
		return
	if actions != null and action != "out" and action != "downed":
		actions.exit(action)
	action = id
	_action_t = squad.time()


# ================================================================== think (~5 Hz)

## The car supplies translation. Keep the real aim, reload, line of sight
## and turn-rate limits while defending the passengers.
func _ride_train(delta: float) -> void:
	loco.stop()
	loco.clear_look()
	loco._sprint_out = 0.0
	_think_t -= delta
	if _think_t <= 0.0:
		_think_t = 1.0 / maxf(1.0, think_hz)
		perception.sense(squad.time())
		aim.focus_target = null
		var near := INF
		for row: Dictionary in player.carry.raid.slots:
			var z := row.actor as Zombie
			if not BotPerception.targetable(z):
				continue
			var priority := player.global_position.distance_to(z.global_position)
			if not player.carry.raid.rules.is_empty():
				var car: Node3D = player.carry.art.cars[row.car]
				if car.to_local(player.global_position).z * row.side < 0:
					priority += float(player.carry.raid.rules.side_penalty_m)
			if priority < near:
				aim.focus_target = z
				near = priority
		aim._pick_target(squad.time())
		aim._weapon_logic()
		aim.focus_target = null
	aim.update(delta, true)
	loco._face(delta, Vector3.ZERO, false)


func _think() -> void:
	var now: float = squad.time()
	if crawler != null:
		crawler.think(now)
	var pt: int = BotProf.t()
	perception.sense(now)
	BotProf.add(&"think.sense", pt)
	pt = BotProf.t()
	squad.update_shared(now)
	BotProf.add(&"think.shared", pt)
	pt = BotProf.t()
	aim.force_slot = forced_slot()
	if action != "cover":
		aim.cover_point = Vector3.INF
	aim.think(now)
	BotProf.add(&"think.aim", pt)
	_read_claims(now)
	pt = BotProf.t()
	if ee != null:
		ee.tick_think(now)
	BotProf.add(&"think.ee", pt)
	pt = BotProf.t()
	if mark != null:
		mark.tick_think(now)
	BotProf.add(&"think.mark", pt)
	pt = BotProf.t()
	if setpieces != null:
		setpieces.think(now)
	BotProf.add(&"think.setpieces", pt)
	if player.remote_body != null:
		var cw: WeaponInstance = aim.cur()
		var shown: StringName = cw.id if cw != null else &""
		if shown == &"" and player.is_companion:
			shown = player.weapons.melee_id   # Jakub with no gun carries his coal shovel
		player.remote_body.set_weapon(shown)
	if not bonus_said and now >= _bonus_due_t:
		_bonus_due_t = now + 4.0
		bonus_event("fallback")
	pt = BotProf.t()
	_ctx = context(now)
	BotProf.add(&"think.context", pt)
	pt = BotProf.t()
	var mods: Dictionary = {"personality": personality.get("actions", {}), "role": (_acfg.get("roles", {}) as Dictionary).get(role, {})}
	var oid: StringName = order_id()
	if oid != &"":
		mods.merge(BotUtility.order_mods(_acfg, String(oid), 1.0), true)
	scores = BotUtility.score_all(_acfg, _ctx, _curves, mods)
	var commit: float = float(_acfg.get("commit_bonus", 0.3)) if _was_committed else 0.0
	if _sticky:
		commit += 1.0
	_was_committed = false
	if is_player_bot and perception.nearest_d < 2.5 and not actions.reviving():
		commit = 0.0   # T-071: nothing holds the agent to an errand with a zombie in reach (it fights first)
		_sticky = false
	var pick: Array = BotUtility.choose(scores, action, float(_acfg.get("hysteresis", 0.1)), commit, float(skill.get("decision_noise", 0.0)), _rng)
	var best: String = str(pick[0]) if str(pick[0]) != "" else "idle"
	if _sticky and best != action and not (["revive", "retreat", "cover"].has(best) and float(scores.get(best, 0.0)) > 0.8):
		best = action   # a gun in the Crucible, a paid crate, a held objective: only an emergency pulls it away
	if is_player_bot and trainer != null and best != "revive" and (trainer.owns_round() or trainer.escaping()) 			and not (ee != null and ee.holding_now() and not trainer.escaping()):
		best = "lead_train"   # T-071 pass 2: from its own_from_round the agent's trainer owns the round
	var my_cr: Crucible = crucible_holding_mine()
	if my_cr != null and not (["revive", "retreat"].has(best) and float(scores.get(best, 0.0)) > 0.8) \
			and (my_cr.phase == Crucible.Phase.OFFERED or perception.nearest_d >= 2.5):
		# T-124: our gun is in the Crucible: whatever pulled us off the errand (a zombie in reach, the train, an
		# order, a down), go back for it before the offer runs out. Fighting at arm's length only while it forges.
		best = "buy"
		if action == "buy" and not task.is_empty() and str(task.get("kind", "")) != "crucible":
			drop_task()
	if str(task.get("kind", "")) == BotFlak.KIND and player.carry != null:
		drop_task()   # T-394: one of the airship's stations took this bot on its way to an emplacement: the errand (and its claim) goes
	if my_cr == null and not _sticky and best != "revive" and best != "retreat" and BotFlak.urgent(self):
		# T-394: the airship is in the sky and an emplacement is for sale that this bot can pay: that errand goes before
		# everything but a revive and its own survival (BotFlak.urgent leaves it be under pressure)
		best = "buy"
		if action == "buy" and not task.is_empty() and str(task.get("kind", "")) != BotFlak.KIND:
			drop_task()
	if setpieces != null and setpieces.wants_control() and best != "revive" 			and (setpieces.urgent() or not (["retreat", "cover"].has(best) and float(scores.get(best, 0.0)) > 0.8)):
		best = "setpiece"   # U10 (T-163): a rail in a breach's pull, shelter from the meteors, the wing walk, the vent
	if front != null and not _sticky and my_cr == null and front.choose(best, now):
		best = "front_regroup"
	elif player.has_meta(&"deep") and not player.is_companion and (front == null or front.on_inn_side()):
		if crossroads == null:
			crossroads = Crossroads.new(self, player.get_meta(&"deep"))
		if not _sticky and my_cr == null:
			if is_player_bot and crossroads.needs_bell_ammo(best):
				best = "powerup"
			elif crossroads.choose(best, now):
				best = "crossroads"
			elif perception.bell_near != null and aim.target == perception.bell_near and best in ["idle", "follow", "train", "lead_train", "hold", "chatter", "objective"]:
				# Stay for the duel even when F6 normally owns a surface training loop.
				best = "fight"
	top3 = BotUtility.top(scores, 3)
	BotProf.add(&"think.score", pt)
	if best != action and (now - _action_t >= float(_acfg.get("min_action_s", 0.4)) or action == "idle" or best == "retreat" or best == "revive" or best == "setpiece"):
		_set_action(best)
		actions.enter(best)
	if not _order_reported and order_response(_order_id).has(action):
		_report_order()
	var cw2: WeaponInstance = aim.cur()
	recent.append("%s %s %d/%d hp%.0f n%.1f k%d s%d v%.1f st%.1f%s%s" % [action, str(cw2.id) if cw2 != null else "-", cw2.mag if cw2 != null else 0,
		cw2.reserve if cw2 != null else 0, player.hp, minf(perception.nearest_d, 99.0), perception.n5, aim.shots, player.horizontal_speed(),
		float(player.get("_stamina")), " R" if aim.reloading else "", " S" if player.sprinting else ""])
	if trainer != null and action == "lead_train":
		recent[recent.size() - 1] += " T:%s f%d h%.1f a%.1f" % [trainer.phase_name(), trainer.followers, minf(trainer.head_d, 99.0), minf(trainer.ahead_d, 99.0)]
	if recent.size() > 12:
		recent.remove_at(0)


## The normalised considerations (actions.json _inputs).
func context(now: float) -> Dictionary:
	var c: Dictionary = {}
	var per: BotPerception = perception
	var w: WeaponInstance = aim.cur()
	c["hp"] = clampf(player.hp / maxf(1.0, player.max_hp), 0.0, 1.0)
	c["mag"] = float(w.mag) / float(maxi(1, w.mag_size())) if w != null else 0.0
	c["mag_reserve"] = 1.0 if w != null and w.reserve > 0 and w.mag < w.mag_size() else 0.0
	var best_ammo: float = 0.0
	var any_ammo: bool = false
	var armed_: bool = armed()
	for sw: WeaponInstance in player.weapons.slots:
		if sw.mag > 0 or sw.reserve > 0:
			any_ammo = true
		if sw.weapon_class() != &"pistol":
			best_ammo = maxf(best_ammo, float(sw.mag + sw.reserve) / float(maxi(1, sw.mag_size() + sw.reserve_max())))
	c["ammo"] = best_ammo
	c["any_ammo"] = 1.0 if any_ammo else 0.0
	c["armed"] = 1.0 if armed_ else 0.0
	c["reloading"] = 1.0 if aim.reloading else 0.0
	c["pressure"] = per.pressure
	# U10 T-172: the buy action's own pressure: an egg bot's shopping break buys with a few zombies about, as a person
	# does (very_calm wanted pressure under 0.2, which Totenhafen's steady spawns never gave: 20,000 Scrip unspent)
	c["buy_pressure"] = per.pressure * (float((BotEECatalog.cfg().get("shop_break", {}) as Dictionary).get("pressure_mult", 0.3)) if ee != null and ee.shopping() else 1.0)
	c["near"] = clampf(per.nearest_d / 20.0, 0.0, 1.0)
	c["n5"] = clampf(float(per.n5) / 6.0, 0.0, 1.0)
	c["n10"] = clampf(float(per.n10) / 12.0, 0.0, 1.0)
	c["known"] = clampf(float(per.known.size()) / 12.0, 0.0, 1.0)
	c["sprinter_close"] = 1.0 if per.sprinter_close else 0.0
	c["has_target"] = 1.0 if aim.target != null and (armed_ or per.nearest_d < 3.0) else 0.0
	# revives
	var rc: Dictionary = BotAIData.combat("revive")
	c["revive_mine"] = 0.0
	c["revive_bleed"] = 1.0
	c["revive_blocked"] = 0.0
	c["revive_path"] = 0.0
	c["reviving"] = 1.0 if actions.reviving() else 0.0
	c["revive_speed"] = clampf(2.0 / maxf(0.5, revive_seconds()), 0.0, 1.0)
	var rt: Player = squad.player_by_id(revive_pid) if revive_pid != 0 else null
	if rt != null and Net.session != null and Net.session.coop.is_downed(revive_pid):
		c["revive_mine"] = 1.0
		var left: float = Net.session.coop.bleed_left(revive_pid)
		var full: float = rt.bleedout_seconds if rt.bleedout_seconds > 0.0 else float(_pcfg.get("bleedout_seconds", 45.0))
		c["revive_bleed"] = clampf(left / maxf(1.0, full), 0.0, 1.0)
		var swarmed: bool = per.count_near(rt.global_position, float(rc.get("blocked_crowd_m", 3.0))) >= int(rc.get("blocked_crowd", 2))
		var blocked: bool = (per.sprinter_near(rt.global_position, float(rc.get("blocked_sprinter_m", 6.0))) and left >= float(rc.get("blocked_bleed_s", 10.0))) 			or (swarmed and left >= float(rc.get("blocked_crowd_bleed_s", 20.0)))
		# T-058: zombies on the reviver itself: deal with them first (fight, back off), unless time is short
		if not actions.reviving() and per.count_near(player.global_position, float(rc.get("self_swarm_m", 2.2))) >= int(rc.get("self_swarm_n", 2)) 				and left >= float(rc.get("self_swarm_bleed_s", 14.0)):
			_swarm_block_until = now + float(rc.get("self_swarm_latch_s", 1.2))
		if not actions.reviving() and now < _swarm_block_until and left >= float(rc.get("self_swarm_bleed_s", 14.0)):
			blocked = true   # latched: a revive / cover flip every think used to restart the hold each time
		if left < float(rc.get("last_chance_s", 8.0)):
			blocked = false
		c["revive_blocked"] = 1.0 if blocked else 0.0
		if now - _revive_path_t > 1.0:
			_revive_path_t = now
			_revive_path_m = loco.path_length_to(rt.global_position)
		c["revive_path"] = clampf(_revive_path_m / 30.0, 0.0, 1.0) if _revive_path_m != INF else 1.0
		if blocked and cover_pid == 0:
			cover_pid = revive_pid
	_rush_held_mate()   # T-421 (UPDATE 36 §8): a squadmate in a grip or a snatch: rush them, shoot what holds them
	c["cover_need"] = 1.0 if cover_pid != 0 else 0.0
	# the squad
	var leader: Player = squad.leader_for(self)
	c["is_leader"] = 1.0 if leader == player or leader == null else 0.0
	c["leader_far"] = 0.0 if leader == player or leader == null else clampf(_flat(leader.global_position, player.global_position) / 20.0, 0.0, 1.0)
	var mate: Player = squad.nearest_standing(player, player.global_position)
	c["squad_far"] = clampf(_flat(mate.global_position, player.global_position) / 20.0, 0.0, 1.0) if mate != null else 0.0
	if roaming():
		c["squad_far"] = 0.0
		c["leader_far"] = 0.0
	elif loose():
		# T-417: in loose company the squad is meant to be apart: regroup only when far beyond the leash
		var lc: Dictionary = loose_cfg()
		var from_m: float = float(lc.get("regroup_from_m", 12.0))
		c["squad_far"] = clampf((_flat(mate.global_position, player.global_position) - from_m) / 20.0, 0.0, 1.0) if mate != null else 0.0
		c["leader_far"] = clampf((_flat(leader.global_position, player.global_position) - float(lc.get("leash_m", 15.0))) / 20.0, 0.0, 1.0) if leader != null and leader != player else 0.0
	c["break"] = 1.0 if in_break() else 0.0
	c["stand_fast"] = 1.0 if stand_fast() else 0.0
	c["round"] = clampf(float(RoundManager.current_round) / 30.0, 0.0, 1.0)
	c["loop"] = 1.0 if loco.train_ok() and armed_ else 0.0
	c["hold_spot"] = 0.0 if hold_spot().is_empty() else 1.0
	# tasks
	var calm: bool = per.pressure < 0.6
	var b: Dictionary = economy.best(now) if calm and now >= _task_block_t else {}
	c["repair_task"] = float((b.get("repair", {}) as Dictionary).get("value", 0.0))
	c["buy_task"] = float((b.get("buy", {}) as Dictionary).get("value", 0.0))
	c["crate_task"] = float((b.get("crate", {}) as Dictionary).get("value", 0.0))
	var rb: Dictionary = economy.best(now) if per.pressure < 0.85 and now >= _task_block_t else {}
	c["resupply_task"] = float((rb.get("resupply", {}) as Dictionary).get("value", 0.0))
	# the ammo of the gun this errand refills (the "ammo" input is the best long gun: an empty taught Thompson
	# next to a full second rifle read as plenty of ammo and the refill never won)
	c["resupply_ammo"] = _slot_ammo(int((rb.get("resupply", {}) as Dictionary).get("slot", -1)))
	c["powerup_task"] = _powerup_value(now)
	c["trap_task"] = _trap_value()
	c["chatter_ok"] = 1.0 if now >= _chatter_next else 0.0
	c["objective"] = 1.0 if _planner_ready() else 0.0
	c["order"] = 1.0 if not _order_task().is_empty() else 0.0
	c["ee_task"] = ee.value() if ee != null else 0.0
	c["mark_order"] = mark.value() if mark != null else 0.0
	c["trainer"] = trainer.value() if trainer != null else 0.0
	var esc: Player = escort_target()
	c["escort"] = 1.0 if esc != null else 0.0
	c["escort_far"] = clampf(_flat(esc.global_position, player.global_position) / 15.0, 0.0, 1.0) if esc != null else 0.0
	# T-245: a companion's calm mid-round tonic (BotEconomy.companion_tonic_now) isn't pulled back either
	var tonic_errand: bool = player.is_companion and (str(task.get("kind", "")) == "perk" or str((b.get("buy", {}) as Dictionary).get("kind", "")) == "perk")
	if esc != null and (in_break() or tonic_errand) and per.pressure < 0.3:
		# T-177: in a calm break the escort's pull doesn't grow with distance: a companion's shopping errand isn't pulled
		# back at 6 m, and the bench / bank (worth less than a tonic) can win over standing beside the player at all
		# (escort x1.5 + hysteresis beat them forever); with nothing to buy, escort still wins and it walks back
		c["escort_far"] = 0.0
	if not task.is_empty():
		# the errand under way keeps its value (the economy no longer lists what it already paid for)
		var key: String = str({"buy": "buy_task", "repair": "repair_task", "crate": "crate_task", "trap": "trap_task", "resupply": "resupply_task",
			"objective": "objective", "order": "order"}.get(str(task.get("action", "")), ""))
		if key != "":
			c[key] = maxf(float(c.get(key, 0.0)), float(task.get("value", 0.7)) if key.ends_with("_task") else 1.0)
	_sticky = not task.is_empty() and (crucible_sticky() or str(task.get("kind", "")) == "hold" or bool(task.get("paid", false)) or str(task.get("kind", "")) == "shoot_moving"
		or (str(task.get("kind", "")) == "perk" and _order_id == &"buy_tonic"))   # T-127: Jakub sent for a tonic: escorting doesn't pull him back
	return c


## T-421 (UPDATE 36 §8): a squadmate held by an ambusher (or carried off by the snatching Nachtmahr) within 30 m
## becomes the one this bot covers (the cover action runs to them and fights beside them), and the holder its focus.
func _rush_held_mate() -> void:
	if cover_pid != 0:
		return
	var best: Player = null
	var best_d: float = 30.0
	for n: Node in player.get_tree().get_nodes_in_group(&"players"):
		var o: Player = n as Player
		if o == null or o == player or o.downed or o.spectating:
			continue
		var held: bool = o.ambush_held or (o.carry != null and is_instance_valid(o.carry) and o.carry.is_in_group(&"snatchers"))
		if not held:
			continue
		var d: float = o.global_position.distance_to(player.global_position)
		if d < best_d:
			best_d = d
			best = o
	if best == null:
		return
	cover_pid = best.player_id
	for z: Variant in perception.known:
		if z is Zombie and is_instance_valid(z) and (z as Zombie).grab_holding() == best:
			aim.focus_target = z as Zombie
			break


## Revive / cover claims from the blackboard (BotSquad.update_shared hands them out).
func _read_claims(now: float) -> void:
	var bb: BotBlackboard = squad.blackboard
	var rv: Array[String] = bb.held_by(player.player_id, "revive:")
	revive_pid = int(rv[0].get_slice(":", 1)) if not rv.is_empty() else 0
	var cv: Array[String] = bb.held_by(player.player_id, "cover:")
	cover_pid = int(cv[0].get_slice(":", 1)) if not cv.is_empty() else 0
	if cover_pid != 0 and (Net.session == null or not Net.session.coop.is_downed(cover_pid)):
		bb.release("cover:%d" % cover_pid, player.player_id)
		cover_pid = 0
	role = str(bb.roles.get(player.player_id, ""))
	if revive_pid == 0:
		_revive_path_t = -10.0


# ================================================================== helpers the layers share

func facing() -> Vector3:
	var y: float = player.rotation.y
	var p: float = player.head.rotation.x
	return Vector3(-sin(y) * cos(p), sin(p), -cos(y) * cos(p))


func armed() -> bool:
	if not bool(options.get("armed", true)):
		return false
	for w: WeaponInstance in player.weapons.slots:
		if w.mag > 0 or w.reserve > 0 or w.mag_size() > 0:
			return true
	return false


func in_break() -> bool:
	if crawler != null and crawler.holding():
		return true   # T-071 pass 3: the round's last zombie crawling behind: errands as in a break
	if is_player_bot and trainer != null and trainer.errand_window():
		return true   # U10 (T-163): the last ones left to the squad's hunt: the agent's errand as in a break
	return RoundManager.state != RoundManager.State.ROUND or (RoundManager.to_spawn <= 0 and perception.known.is_empty() and squad.director() != null and squad.director().active_zombies().is_empty())


## T-058: a special round (the Bellringers come out of portals, not windows, at 5.4 m/s with a lunge): no window
## holds, no training, no running off alone; the squad stands together and shoots (combat.json / ai_counters
## hold_ground).
func stand_fast() -> bool:
	if setpieces != null and setpieces.stand_fast():
		return true   # U10 (T-163, Q-19): the Kranich's hull, every round (setpieces.json stand_fast)
	return RoundManager.is_special_round and RoundManager.state == RoundManager.State.ROUND


## The nearest zombie is one nobody outruns or backs away from (ai_counters hold_ground).
func nearest_holds_ground() -> bool:
	var z: Zombie = perception.nearest
	return z != null and is_instance_valid(z) and bool(BotAIData.counter(z.enemy_id).get("hold_ground", false))


func escort_target() -> Player:
	var pid: int = int(options.get("escort_pid", 0))
	if pid <= 0:
		return null
	var p: Player = squad.player_by_id(pid)
	return p if p != null and is_instance_valid(p) and not p.spectating else null


func revive_seconds() -> float:
	return CoopState.revive_seconds(float(_pcfg["revive_seconds"]), float(PerkManager.stat(player.player_id, "revive_speed_mult", 1.0)))


func personality_combat(key: String, fallback: Variant) -> Variant:
	return (personality.get("combat", {}) as Dictionary).get(key, fallback)


func personality_economy(key: String, fallback: Variant) -> Variant:
	return (personality.get("economy", {}) as Dictionary).get(key, fallback)


## Easter-egg shootables (bells, the drummer) react to this bot's shot only when its egg task aims at exactly that
## one this frame (T-067: the never-sequence-break rule; BotEE.shot_allowed).
func may_touch_quest(shootable: Node = null) -> bool:
	return ee != null and ee.shot_allowed(shootable)


## On an objective of its own (the planner, not "follow"): it fights where it stands instead of following.
func roaming() -> bool:
	if mark != null and mark.roaming():
		return true   # on a map-mark order (T-069)
	if ee != null and ee.value() > 0.0 and str(ee.task.get("type", "")) != "escort":
		return true   # on an egg task of its own (T-067)
	if ee != null and ee.shopping():
		return true   # U10 T-172: an egg bot's shopping break (the pull back to the leader won every think: nothing was bought)
	return planner != null and not planner.directive.is_empty() and str(planner.directive.get("kind", "")) != "follow"


# ================================================================== loose company (T-417)

## T-417 (the owner: "dont have the bots stick on the player so much unless they ask for it"): with the human leading
## and no "Follow me" / "Train with me" in force (BotSquad.close_follow), a bot keeps loose company instead of a
## formation slot: it takes a post of its own a few metres from the human (bots.json "loose": post_min_m..post_max_m,
## preferring the human's room, spread_m from the other bots' posts) and stays there, watching and fighting, until the
## human is beyond leash_m, on another floor, or the post is in danger; every drift_s it may move on to a fresh spot.
func loose() -> bool:
	# Groom Lake's storm uses the tight formation. A loose post bypasses
	# BotLocomotion.follow and its spacing multiplier until the storm clears.
	if setpieces != null and setpieces.storm:
		return false
	if is_player_bot or squad.close_follow or not bool(loose_cfg().get("enabled", true)):
		return false
	var h: Player = squad.human()
	if h == null or not is_instance_valid(h) or squad.bot_led() or squad.leader_for(self) != h:
		return false
	var oid: StringName = order_id()
	return oid != &"follow" and oid != &"train"


func loose_cfg() -> Dictionary:
	return _cfg.get("loose", {})


var _post: Vector3 = Vector3.INF
var _post_t: float = -INF
var _post_try_t: float = -INF


func clear_post() -> void:
	_post = Vector3.INF
	_post_try_t = -INF


func post() -> Vector3:
	return _post


## This bot's post near `leader` (re-picked when needed, at most twice a second); INF when none could be found.
func loose_post(leader: Player) -> Vector3:
	var lc: Dictionary = loose_cfg()
	var now: float = squad.time()
	var lp: Vector3 = leader.global_position
	var fresh: bool = false
	var need: bool = _post == Vector3.INF or _flat(_post, lp) > float(lc.get("leash_m", 15.0)) \
		or absf(_post.y - lp.y) > float(lc.get("floor_dy_m", 2.2)) or in_danger(_post)
	if not need and now - _post_t > float(lc.get("drift_s", 45.0)) and in_break():
		need = true   # between waves it wanders on to another spot nearby, as a person on watch does
		fresh = true
	if need and now - _post_try_t >= 0.5:
		_post_try_t = now
		var p: Vector3 = pick_post(leader, lc, fresh)
		if p != Vector3.INF:
			_post = p
			_post_t = now
		elif fresh:
			_post_t = now
	return _post


## The best post round `leader`: its own spot when that is already a fair one (unless `fresh`), else a spot in its
## sector (loose.sector_deg by bot index, round the leader's facing) at post_min_m..post_max_m. Off the navmesh, on
## another floor, in danger, crowding a teammate or not walkable from here: rejected. Same room as the leader first.
func pick_post(leader: Player, lc: Dictionary, fresh: bool = false) -> Vector3:
	var me: Vector3 = player.global_position
	var lp: Vector3 = leader.global_position
	var rmin: float = float(lc.get("post_min_m", 5.0))
	var rmax: float = float(lc.get("post_max_m", 11.0))
	var spread: float = float(lc.get("spread_m", 4.0))
	var dy: float = float(lc.get("same_floor_dy_m", 1.6))
	var tree: SceneTree = get_tree() if is_inside_tree() else null
	var lzone: StringName = ZoneVolume.zone_at(tree, lp) if tree != null else &""
	var cands: Array[Vector3] = []
	if not fresh and _flat(me, lp) <= rmax and _flat(me, lp) >= rmin * 0.6 and absf(me.y - lp.y) < dy:
		cands.append(me)
	var fwd: Vector3 = -leader.global_basis.z
	fwd.y = 0.0
	var base: float = atan2(fwd.x, fwd.z) if fwd.length() > 0.01 else 0.0
	var sectors: Array = lc.get("sector_deg", [125, -125, 165, -70, 70])
	var sec: float = deg_to_rad(float(sectors[index % sectors.size()]))
	for i: int in int(lc.get("tries", 6)):
		var a: float = base + sec + _rng.randf_range(-0.7, 0.7)
		var r: float = _rng.randf_range(rmin, rmax)
		cands.append(lp + Vector3(sin(a), 0.0, cos(a)) * r)
	var ranked: Array = []
	for c: Vector3 in cands:
		var s: Vector3 = c if c == me else snap(c)
		if c != me and (s.distance_to(c) > 1.5 or not s.is_finite()):
			continue   # a wall, outside the map
		if absf(s.y - lp.y) > dy:
			continue
		var d: float = _flat(s, lp)
		if d < rmin * 0.6 or d > rmax * 1.25 or in_danger(s):
			continue
		var crowd: bool = false
		for b: BotBrain in squad.brains:
			if b != self and b.post() != Vector3.INF and _flat(b.post(), s) < spread:
				crowd = true
		for p: Player in squad.standing():
			if p != player and _flat(p.global_position, s) < spread * 0.6:
				crowd = true
		if crowd:
			continue
		var score: float = -_flat(s, me) * 0.15
		if lzone != &"" and tree != null and ZoneVolume.zone_at(tree, s) == lzone:
			score += 2.0   # the human's room
		if c == me:
			score += 1.5   # no need to walk anywhere
		ranked.append([score, s])
	ranked.sort_custom(func(x: Array, y: Array) -> bool: return float(x[0]) > float(y[0]))
	for rk: Array in ranked:
		var sp: Vector3 = rk[1]
		if sp == me or walkable_from(me, sp, float(lc.get("detour", 2.5))):
			return sp
	return Vector3.INF


func leader_moving(leader: Player) -> bool:
	if leader == null or leader == player or leader.downed:
		return false
	var v: Vector3 = squad.leader_vel if leader == squad.human() else Vector3(leader.velocity.x, 0.0, leader.velocity.z)
	return v.length() > float((_cfg.get("follow", {}) as Dictionary).get("moving_speed_mps", 1.6))


## A live trap or a blackboard danger zone covers `p`.
func in_danger(p: Vector3) -> bool:
	for t: Node in _traps:
		if is_instance_valid(t) and bool(t.call("danger_contains", p)):
			return true
	return squad.blackboard.danger_at(p, squad.time()) >= 1.0


## Looks around while nothing needs aiming: at the nearest known zombie, where a teammate is shooting, along the
## leader's facing.
func idle_look(_delta: float, leader: Player = null) -> void:
	var per: BotPerception = perception
	if per.nearest != null and per.nearest_d < 16.0:
		loco.look_at_dir(per.pos_of(per.nearest) + Vector3.UP * 1.2 - aim.eye())
	elif per.attention != Vector3.INF and squad.time() < per.attention_until:
		loco.look_at_dir(per.attention - aim.eye())
	elif leader != null and is_instance_valid(leader):
		loco.look_at_dir(-leader.global_basis.z)
	else:
		loco.clear_look()


func say_chatter() -> void:
	var cc: Dictionary = BotAIData.combat("chatter")
	_chatter_next = squad.time() + float(cc.get("cooldown_s", 40.0))
	if randf() < float(cc.get("chance", 0.5)):
		squad.callout(self, "CHATTER")


# ================================================================== tasks

## Starts the errand for a task action (Buy, Repair, Crate, Trap, Order, Objective), with its claim.
func start_task(kind: String) -> void:
	task = {}
	var now: float = squad.time()
	var c: Dictionary = {}
	var my_cr: Crucible = crucible_holding_mine() if kind == "buy" else null
	match kind:
		"buy", "repair", "crate", "resupply":
			c = (economy.best(now).get(kind, {}) as Dictionary)
		"trap":
			c = _trap_c
		"order":
			c = _order_task()
		"objective":
			c = _planner_c
	if my_cr != null:
		# T-124: the errand back to our own gun (already paid and fed)
		c = {"node": my_cr, "kind": "crucible", "slot": -1, "value": 1.0, "cost": 0, "fed": true,
			"label": "take the gun back from the Crucible"}
	if c.is_empty() or not is_instance_valid(c.get("node")):
		_task_unavailable(kind)
		return
	var node: Node = c["node"]
	var pid: int = player.player_id
	if c.has("key"):
		if not squad.blackboard.claim(str(c["key"]), pid, str(c.get("kind", "")), now, now + 30.0):
			_task_unavailable(kind)
			return
	elif ["gun", "ammo", "perk", "door", "crucible", "ammo_box", "crate", "trap", "power", "bench", "bank", BotFlak.KIND].has(str(c.get("kind", ""))):
		if not squad.can_claim(node, pid):
			_task_unavailable(kind)
			return
		squad.claim(node, pid)
	task = c.duplicate()
	task["hold"] = 0.0
	task["state"] = "running"
	task["action"] = kind
	var timeout: float = float((_cfg.get("shopping", {}) as Dictionary).get("errand_timeout_s", 20.0))
	if kind == "objective":
		timeout = float((_cfg.get("local_ai", {}) as Dictionary).get("errand_timeout_s", 60.0)) + float(c.get("extra_s", 0.0))
	elif kind == "order":
		timeout += float(c.get("extra_s", 0.0))   # T-127: a tonic errand may cross the map
	if node is Crucible:
		timeout += (node as Crucible).forge_seconds + (node as Crucible).offer_seconds
	if node is Node3D and kind != "objective":
		# U10 (T-163): the walk counts too (a flat 20 s never covered the agent's 83 m to Kaltenbrunn's Lab door: it
		# set out, timed out on the stairs and set out again, round after round, with 12,000 Scrip in hand)
		var far: float = _flat((node as Node3D).global_position, player.global_position)
		timeout += maxf(0.0, far - 20.0) / float((_cfg.get("shopping", {}) as Dictionary).get("errand_walk_mps", 3.5))
	task["until"] = now + timeout


## A task action won the think but its errand can't start (taken, gone): the shopping inputs go quiet for a
## moment so the next think picks something it can do.
func _task_unavailable(kind: String) -> void:
	if kind == "buy" or kind == "repair" or kind == "crate" or kind == "resupply":
		_task_block_t = squad.time() + 1.5
		economy.invalidate()
	elif kind == "objective":
		_planner_c = {}
	_think_t = minf(_think_t, 0.05)


## The task ended: claims go, the planner and the order hear of it, the next think comes now.
func finish_task(ok: bool) -> void:
	var t: Dictionary = task
	drop_task()
	if not ok and t.has("why") and ["buy", "resupply", "crate"].has(str(t.get("action", ""))) and is_instance_valid(t.get("node")) and not (t.get("node") is BuyDoor) \
			and str(t.get("kind", "")) != "power":
		# T-382: it could not get to the shop on its floor (no way there, stuck, stood off it): leave it a while and say
		# why, instead of setting out for it again at the next think (the bot under the tonic machine). T-391: only for
		# what the errand lists really skip (BotEconomy._shop_spot, AgentPlan.errand_for). The power switch is skipped by
		# none (BotEconomy.power_plan asks the way to it again every 3 s and buys the door on it), so it gets no
		# "gave up ... 60 s" line: that line was untrue. An errand that only ran out of time has no `why` (BotTasks.run).
		give_up_shop(t.get("node") as Node, str(t.get("label", "?")), str(t["why"]))
	economy.invalidate()
	_think_t = 0.0
	match str(t.get("action", "")):
		"objective":
			var id: String = str(t.get("id", ""))
			if ok and id != "":
				objectives_done += 1
			if planner != null and id != "":
				planner.on_errand_finished(id, ok)
			_planner_c = {}
		"order":
			_order_done = true


func drop_task() -> void:
	if task.is_empty():
		return
	var node: Variant = task.get("node")
	if task.has("key"):
		squad.blackboard.release(str(task["key"]), player.player_id)
	elif node != null and is_instance_valid(node):
		squad.release(node as Node, player.player_id)
	task = {}


## T-124: a Crucible forging or offering the gun this bot fed it (null none): the bot must come back for it.
func crucible_holding_mine() -> Crucible:
	for cn: Node in get_tree().get_nodes_in_group(&"crucible"):
		var cr: Crucible = cn as Crucible
		if cr != null and cr._fed_by == player.player_id and cr.is_powered() \
				and (cr.phase == Crucible.Phase.FORGING or cr.phase == Crucible.Phase.OFFERED):
			return cr
	return null


func crucible_sticky() -> bool:
	return not task.is_empty() and str(task.get("kind", "")) == "crucible" and bool(task.get("fed", false))


## The order's own errand: the door / power switch / buildable part the human pointed at ({} none).
func _order_task() -> Dictionary:
	var oid: StringName = order_id()
	var n: Node = order_node()
	if n == null or (oid != &"open_door" and oid != &"fetch_part" and oid != &"buy_tonic"):
		return {}
	if oid == &"buy_tonic":
		# T-127: Jakub sent for a tonic: the machine he was pointed at, paid from options.perk_payer_pid at the till
		var pm: PerkMachine = n as PerkMachine
		if pm == null or PerkManager.can_buy(player.player_id, pm.perk_id) != &"ok":
			_order_done = true
			return {}
		return {"node": pm, "kind": "perk", "extra_s": 25.0, "label": "drink a %s (sent for it)" % PerkManager.display_name(pm.perk_id)}
	if n is BuyDoor:
		if (n as BuyDoor).is_open:
			_order_done = true
			return {}
		if Economy.get_scrip(player.player_id) < (n as BuyDoor).cost or squad.ordered_door_taken(n, player.player_id):
			return {}
		return {"node": n, "kind": "door", "label": "open the %s (ordered)" % door_label(n as BuyDoor)}
	if n is PowerSwitch:
		if GameState.power_on or not (n as PowerSwitch).can_interact(player):
			_order_done = true
			return {}
		return {"node": n, "kind": "power", "label": "throw the power switch (ordered)"}
	if n is Interactable:
		if not (n as Interactable).can_interact(player):
			_order_done = true
			return {}
		if squad.ordered_door_taken(n, player.player_id):
			return {}
		return {"node": n, "kind": "fetch", "label": "fetch the part (ordered)"}
	return {}


## The planner's directive as an errand ({} when it has none or it can't be started).
func _planner_ready() -> bool:
	if planner == null:
		return false
	var dv: Dictionary = planner.directive
	if dv.is_empty() or str(dv.get("kind", "")) == "follow":
		_planner_c = {}
		return false
	if not task.is_empty() and str(task.get("id", "")) == str(dv.get("id", "")):
		return true
	if not _planner_c.is_empty() and str(_planner_c.get("id", "")) == str(dv.get("id", "")):
		return true
	var node: Variant = dv.get("node")
	if node == null or not is_instance_valid(node):
		planner.on_errand_finished(str(dv.get("id", "")), false)
		return false
	_planner_c = dv.duplicate()
	return true


## Power-ups by etiquette (combat.json powerups): Resupply / Fortify when it's safe; the rest only with the human
## near it too (or no human); never one the human is walking toward.
func _powerup_value(now: float) -> float:
	var pc: Dictionary = BotAIData.combat("powerups")
	var bb: BotBlackboard = squad.blackboard
	bb.prune_powerups(now)
	_powerup_key = null
	_powerup_v = 0.0
	var h: Player = squad.human()
	# (the player-bot agent is the human itself: no etiquette toward its own heading, T-078)
	var human_in: bool = h != null and is_instance_valid(h) and h != player and not h.spectating and not h.downed
	for k: Variant in bb.powerups.keys():
		var e: Dictionary = bb.powerups[k]
		var p: Vector3 = e["pos"]
		var id: String = str(e["id"])
		var always: bool = (pc.get("always_take", []) as Array).has(id)
		if human_in:
			var hv: Vector3 = Vector3(h.velocity.x, 0.0, h.velocity.z)
			var to: Vector3 = Vector3(p.x - h.global_position.x, 0.0, p.z - h.global_position.z)
			if hv.length() > 1.0 and to.length() < float(pc.get("toward_m", 16.0)) and hv.angle_to(to) < deg_to_rad(float(pc.get("toward_cone_deg", 30.0))):
				continue   # the human is going for it
			if not always and to.length() > float(pc.get("shared_m", 9.0)):
				continue
		var d: float = _flat(p, player.global_position)
		if d > float(pc.get("max_path_m", 22.0)) or absf(p.y - player.global_position.y) > 2.5:
			continue
		var v: float = (0.85 if always else 0.6) * (1.0 - d / 40.0)
		if v > _powerup_v and reachable(p):
			_powerup_v = v
			_powerup_key = k
	return _powerup_v


func powerup_pos() -> Vector3:
	if _powerup_key == null or not squad.blackboard.powerups.has(_powerup_key):
		return Vector3.INF
	return (squad.blackboard.powerups[_powerup_key] as Dictionary)["pos"]


func powerup_done() -> void:
	if _powerup_key != null:
		squad.blackboard.powerups.erase(_powerup_key)
	_powerup_key = null


## A trap lever it may pull (never unless ordered, the planner, or the human used that trap) with a crowd at it.
func _trap_value() -> float:
	_trap_c = {}
	if _levers.is_empty():
		return 0.0
	for lv: Node in _levers:
		var lever: Interactable = (lv if is_instance_valid(lv) else null) as Interactable
		if lever == null or not is_instance_valid(lever) or not lever.can_interact(player):
			continue
		var trap: Node = lever.call("trap") if lever.has_method("trap") else null
		var tid: StringName = StringName(str(trap.get("trap_id"))) if trap != null and trap.get("trap_id") != null else &""
		var ordered: bool = order_node() == lever
		if not BotEconomy.may_touch("trap", ordered, planner != null, _human_used_traps.has(tid), squad.bots_alone()):
			continue
		var at: Vector3 = (trap as Node3D).global_position if trap is Node3D else lever.global_position
		if perception.count_near(at, 6.0) < 5 and not ordered:
			continue
		if _flat(lever.global_position, player.global_position) > 15.0 or Economy.get_scrip(player.player_id) < int(lever.call("cost") if lever.has_method("cost") else 1000):
			continue
		_trap_c = {"node": lever, "kind": "trap", "label": "pull the trap lever"}
		return 0.8
	return 0.0


## The spot it holds: the Hold order's ring, or (early rounds, mid-round) a window pair it claims on the
## blackboard: {pos, facing} or {}.
func hold_spot() -> Dictionary:
	if order_id() == &"hold" and squad.hold_point != Vector3.INF:
		return {"pos": squad.hold_spot(self), "facing": Vector3.ZERO}
	var hc: Dictionary = BotAIData.combat("hold")
	if RoundManager.current_round > int(hc.get("until_round", 7)) or in_break() or roaming() or stand_fast():
		release_hold_claim()
		return {}
	var now: float = squad.time()
	if now - _hold_t < 2.0 and (not _hold.is_empty() or _hold_key == "none"):
		return _hold
	_hold_t = now
	var leader: Player = squad.leader_for(self)
	var anc: Vector3 = leader.global_position if leader != null else player.global_position
	if squad.home != null and squad.bot_led():
		anc = squad.home.center()   # T-058: a self-led squad holds the windows round its home loop
	var bb: BotBlackboard = squad.blackboard
	var best: Barricade = null
	var best_s: float = -INF
	for n: Node in get_tree().get_nodes_in_group(&"barricades"):
		var b: Barricade = n as Barricade
		if b == null or _flat(b.global_position, anc) > float(hc.get("max_from_leader_m", 12.0)) or absf(b.global_position.y - anc.y) > 2.0:
			continue
		var key: String = "hold:%d" % b.get_instance_id()
		if not bb.can_claim(key, player.player_id, now) and key != _hold_key:
			continue
		var s: float = -_flat(b.global_position, player.global_position) * 0.2 - _flat(b.global_position, anc) * 0.3
		s += 4.0 * float(perception.count_near(b.global_position, 8.0))
		if bb.holders(key, now).size() == 1 and not bb.holds(key, player.player_id, now):
			s += 3.0   # make it a pair
		if key == _hold_key:
			s += 2.0
		if s > best_s:
			best_s = s
			best = b
	if best == null:
		release_hold_claim()
		_hold_key = "none"
		_hold = {}
		return {}
	var key2: String = "hold:%d" % best.get_instance_id()
	if key2 != _hold_key:
		release_hold_claim()
		bb.claim(key2, player.player_id, "hold", now, now + 20.0, best, int(hc.get("pair_size", 2)))
		_hold_key = key2
	else:
		bb.claim(key2, player.player_id, "hold", now, now + 20.0, best, int(hc.get("pair_size", 2)))
	var front: Vector3 = _front_of(best)
	var out_dir: Vector3 = front - best.global_position
	out_dir.y = 0.0
	out_dir = out_dir.normalized() if out_dir.length() > 0.01 else Vector3.FORWARD
	var slot: int = bb.holders(key2, now).find(player.player_id)
	var side: Vector3 = Vector3(-out_dir.z, 0.0, out_dir.x) * float(hc.get("stand_spread_m", 1.4)) * (0.5 if slot <= 0 else -0.5)
	var p: Vector3 = Vector3.INF
	# never on the human's training line: further back into the room, or wider, else no hold here
	var sb: float = float(hc.get("stand_back_m", 2.2))
	for back: float in [sb, sb + 1.2, sb - 1.0, sb - 1.8]:   # T-058: back from the sill, so what climbs in is shot before it reaches us
		for wide: float in [1.0, 2.2, -1.0]:
			var c: Vector3 = snap(front + out_dir * back + side * wide)
			# bot AI pass 2026-11: on the window's own floor (a taproom window's spot snapped into the cellar under it:
			# two bots paced the bar for it in round 1), with nothing between it and the window's room side, and a way there
			if absf(c.y - snap(front).y) > 1.0 or BotLocomotion.walled(player, front, c) or not _reachable(c):
				continue
			if not squad.on_human_line(c) and squad.choke_at(c).is_empty():
				p = c
				break
		if p != Vector3.INF:
			break
	if p == Vector3.INF:
		release_hold_claim()
		_hold_key = "none"
		_hold = {}
		return {}
	_hold = {"pos": p, "facing": -out_dir, "window": best}
	return _hold


func release_hold_claim() -> void:
	if _hold_key != "" and _hold_key != "none":
		squad.blackboard.release(_hold_key, player.player_id)
	_hold_key = ""
	_hold = {}


# ================================================================== downed / pose

## Last stand: lies where it fell and keeps the pistol working on what comes close and is in sight.
func _tick_downed(delta: float) -> void:
	player.velocity.x = 0.0
	player.velocity.z = 0.0
	player.velocity.y = -0.5 if player.is_on_floor() else player.velocity.y - 14.0 * delta
	player.move_and_slide()
	player._set_crouch_shape(true)
	player._eye = move_toward(player._eye, float((_pcfg.get("downed", {}) as Dictionary).get("eye_height", 0.45)), delta * 2.0)
	player.head.position.y = player._eye
	if actions.reviving():
		actions.stop_revive()
	if not task.is_empty():
		drop_task()
	squad.blackboard.release_all(player.player_id)
	if aim.target != null and perception.nearest_d < 14.0:
		var dir: Vector3 = (aim.aim_point(aim.target) - aim.eye()).normalized()
		_turn_body(dir, delta, 0.6)
		aim.update(delta, true)
	var w: WeaponInstance = aim.cur()
	if w != null and w.mag == 0 and w.reserve > 0 and not aim.reloading:
		aim.start_reload()


## Turns the body toward `dir` at the skill's rate (only while downed; standing, the locomotion layer turns it).
func _turn_body(dir: Vector3, delta: float, mult: float) -> void:
	var step: float = float(skill.get("turn_rate", 6.0)) * mult * delta
	var want_yaw: float = atan2(-dir.x, -dir.z)
	var want_pitch: float = asin(clampf(dir.y, -1.0, 1.0))
	player.rotation.y = wrapf(player.rotation.y + clampf(wrapf(want_yaw - player.rotation.y, -PI, PI), -step, step), -PI, PI)
	player.head.rotation.x = clampf(player.head.rotation.x + clampf(want_pitch - player.head.rotation.x, -step, step), deg_to_rad(-80.0), deg_to_rad(80.0))


## The body: the third-person pose follows the state flags (the locomotion layer sets the rotation).
func _pose(delta: float) -> void:
	var flags: int = 0
	if player.spectating:
		flags |= NetMatch.PF_SPECTATE
	elif player.downed:
		flags |= NetMatch.PF_DOWNED
	if player.sprinting:
		flags |= NetMatch.PF_SPRINT
	if player.crouching:
		flags |= NetMatch.PF_CROUCH
	if player.prone or player.diving:
		flags |= NetMatch.PF_CROUCH | NetMatch.PF_SPRINT   # T-351: a bot's dive and its belly landing (NetMatch.flags_lying)
	if player.is_on_floor():
		flags |= NetMatch.PF_FLOOR
	if aim.reloading:
		flags |= NetMatch.PF_RELOAD
	elif aim.ads_visual():
		flags |= NetMatch.PF_ADS
	player.net_flags = flags
	if player.remote_body != null:
		player.remote_body.calm = (action == "follow" or action == "idle" or action == "chatter") and aim.target == null and perception.nearest_d > 9.0 and player.horizontal_speed() < 0.3
		player.remote_body.update_pose_lod(delta, player.horizontal_speed(), player.head.rotation.x, flags)   # T-237: by what the camera sees


# ================================================================== the T-031 / planner API (kept)

## Every errand the shopping rules allow, scored on the old scale for the planner: [{node, kind, score, label}].
func errand_candidates(anchor: Vector3, range_mult: float) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for c: Dictionary in economy.candidates(anchor, range_mult):
		var o: Dictionary = c.duplicate()
		o["score"] = float(c.get("value", 0.0)) * 80.0
		out.append(o)
	return out


## A powered, idle Crucible within `range_m` of `anchor` that this bot may claim and reach, or null.
func crucible_for_me(range_m: float, anchor: Vector3) -> Crucible:
	for cn: Node in get_tree().get_nodes_in_group(&"crucible"):
		var cr: Crucible = cn as Crucible
		if cr == null or not cr.is_powered() or cr.phase != Crucible.Phase.IDLE or _flat(cr.global_position, anchor) > range_m:
			continue
		if QuestManager.interact_ready(&"crucible_shard") or QuestManager.interact_ready(&"crucible_heartstorm"):
			continue   # U10 (T-163): a forging gun hides the Requiem's shard slot / Heartstorm start (the agent's "couldn't use")
		if not squad.can_claim(cr, player.player_id) or shop_skipped(cr) or shop_stand(cr) == Vector3.INF:
			continue   # (T-382: a spot on the Crucible's own floor, not just its front snapped to the navmesh)
		return cr
	return null


## The slot a new gun may replace: the lowest-tier non-upgraded gun, or -1 when every slot holds an upgraded gun.
func _slot_to_give_up() -> int:
	var eco: Dictionary = BotAIData.table("economy")
	var worst: int = -1
	var worst_t: float = INF
	for i: int in player.weapons.slots.size():
		var w: WeaponInstance = player.weapons.slots[i]
		if w.upgraded:
			continue
		var t: float = BotEconomy.tier_of(String(w.base_id()), false, eco)
		if t < worst_t:
			worst_t = t
			worst = i
	return worst


## The slot holding a gun the Crucible can upgrade: a wall gun before the start pistol, the one in hand first.
func _upgradeable_slot() -> int:
	return BotBrain.best_to_teach(player.weapons.slots, player.weapons.current_index, BotAIData.table("economy"))


## Pure (T-121): the slot the Crucible should teach next: its best gun by economy tier (a taught gun counts its
## teachings, so a Thompson taught once is fed again before a fresh MP40), pistols last, the gun in hand on a tie.
## -1 when nothing carried can learn more.
## U10 (T-163): a gun before a wonder: while no regular gun in the slots is taught yet, a wonder (the Totenglocke)
## waits (-20): its toll never rings a quest bell, so a squad that taught only wonders could never light the
## Requiem's Chapel bell (s4 needs a Crucible gun).
static func best_to_teach(slots: Array, current: int, eco: Dictionary) -> int:
	var best: int = -1
	var best_s: float = -INF
	var gun_taught: bool = false
	for w0: Variant in slots:
		if (w0 as WeaponInstance).upgraded and (w0 as WeaponInstance).weapon_class() != &"wonder":
			gun_taught = true
	for i: int in slots.size():
		var w: WeaponInstance = slots[i]
		if Crucible.action_for(w) != &"upgrade":
			continue
		var s: float = BotEconomy.tier_of(String(w.base_id()), w.upgraded, eco, w.tier) - (10.0 if w.weapon_class() == &"pistol" else 0.0) 			+ (0.01 if i == current else 0.0) - (20.0 if w.weapon_class() == &"wonder" and not gun_taught else 0.0)
		if s > best_s:
			best_s = s
			best = i
	return best


## A crate gun worth taking: a free slot, a wonder weapon, or a higher tier than the worst held non-upgraded gun.
func wants_crate_weapon(wid: StringName) -> bool:
	if not (GLData.table("weapons")["weapons"] as Dictionary).has(String(wid)):
		return false   # a tactical: leave it
	if player.weapons.slots.size() < player.weapons.max_slots():
		return true
	var eco: Dictionary = BotAIData.table("economy")
	var give: int = _slot_to_give_up()
	if give < 0:
		return false
	return BotEconomy.tier_of(String(wid), false, eco) > BotEconomy.tier_of(String(player.weapons.slots[give].base_id()), false, eco) + 0.3


## The slot the current errand needs in hand: its `weapon`, any upgraded gun for `need_upgraded`; -1.
func forced_slot() -> int:
	if ee != null and action == "ee_task":
		var es: int = ee.forced_slot()
		if es >= 0:
			return es
	var src: Dictionary = task if not task.is_empty() and task.has("id") else {}
	if src.is_empty():
		return -1
	var want: String = str(src.get("weapon", ""))
	var need_up: bool = bool(src.get("need_upgraded", false))
	if want == "" and not need_up:
		return -1
	for i: int in player.weapons.slots.size():
		var w: WeaponInstance = player.weapons.slots[i]
		if want != "" and String(w.base_id()) == want:
			return i
		if need_up and w.upgraded:
			return i
	return -1


static func weapon_name(wid: StringName) -> String:
	var row: Dictionary = (GLData.table("weapons")["weapons"] as Dictionary).get(String(wid), {})
	return str(row.get("name", wid))


## A door's name for people: its id without the "door_" prefix ("the stable door").
static func door_label(d: BuyDoor) -> String:
	return "%s door" % String(d.door_id).trim_prefix("door_").replace("_", " ")


## Where to stand to open a door: 1.1 m out from its plane on our side.
static func _door_side(door: BuyDoor, me: Vector3) -> Vector3:
	var side: Vector3 = door.global_basis.z
	side.y = 0.0
	if side.dot(me - door.global_position) < 0.0:
		side = -side
	return door.global_position + side.normalized() * 1.1


## Where to stand to use something: 1 m out from its use box on the side the box sticks out.
static func _front_of(node: Interactable) -> Vector3:
	var off: Vector3 = node.global_basis * node.interact_offset
	off.y = 0.0
	if off.length() < 0.05:
		return node.global_position
	var p: Vector3 = node.global_position + off + off.normalized() * 1.0
	p.y = node.global_position.y
	return p


## Each mine floor is a separate walking island. The squad has to board a
## shaft before asking for a walking path to a shop on another level.
func same_walk_level(pos: Vector3) -> bool:
	return not player.has_meta(&"deep") or Crossroads.floor_id(pos.y) == Crossroads.floor_id(player.global_position.y)


## T-237: the answer is kept per half-metre cell for REACH_TTL_S. Whether a spot can be reached changes when a
## door opens or a zone unlocks (the answers are dropped then: the stamp below, and BotSquad._on_door_opened) or
## the bot ends up on another island of the navmesh, not from one think to the next; the errand list asked for every machine, wall gun, door and window in range
## again each second (a path query each, 2 to 9 ms a list on Map 0).
func _reachable(p: Vector3) -> bool:
	if not same_walk_level(p):
		return false
	if not BotProf.opt:
		return _reachable_now(p)
	# the world as the answers knew it: the open zones' layers and how many doors stand open (a door opened by a
	# script, a zone unlocked by a quest: neither sends door_opened)
	var stamp: int = squad.nav_mask()
	for d: BuyDoor in _doors:
		if is_instance_valid(d) and d.is_open:
			stamp += 1 << 40
	# the bot was moved (a ladder, the zip line, a revive or respawn teleport): answers from the old spot are another
	# island's. A walk covers 8 m in about the cache's own lifetime, so this costs a walking bot nothing.
	var here: Vector3 = player.global_position
	if stamp != _reach_stamp or not _reach_from.is_finite() or here.distance_to(_reach_from) > 8.0:
		_reach_stamp = stamp
		_reach_from = here
		_reach_cache.clear()
	var key: Vector3i = Vector3i(roundi(p.x * 2.0), roundi(p.y * 2.0), roundi(p.z * 2.0))
	var now: float = squad.time()
	var hit: Variant = _reach_cache.get(key)
	if hit != null and absf(now - float((hit as Array)[0])) < REACH_TTL_S:
		return bool((hit as Array)[1])
	var ok: bool = _reachable_now(p)
	if _reach_cache.size() > 256:
		_reach_cache.clear()
	_reach_cache[key] = [now, ok]
	return ok


## T-251 (found by smoke_bots; there since the cellar hatch's climb link of T-229): the closed bought door `pos` waits
## behind: the nearest shut BuyDoor that opens its zone; null when the zone is open, `pos` is in no zone, or no door
## opens it (the start room, open ground). Map 0's navmesh reaches the Old Cellar through the bolted hatch's link
## without crossing a bought door, so a path check alone called the Old Cellar's ammo box (and, now that the tonic
## machines are dealt all over the map, a machine down there) reachable while Door_OldCellar was shut: a dry bot
## standing in the taproom over that box, 3 m away on the flat and a floor below, chose it and stood there.
func shut_door_of(pos: Vector3) -> BuyDoor:
	var zone: StringName = ZoneVolume.zone_at(get_tree(), pos + Vector3.UP * 0.3)
	if zone == &"" or GameState.is_zone_open(zone):
		return null
	if ZoneVolume.zone_at(get_tree(), player.global_position + Vector3.UP * 0.3) == zone:
		return null   # (it stands in that zone itself: a test or a script put it there)
	var best: BuyDoor = null
	var best_d: float = INF
	for d: BuyDoor in _doors:
		if not is_instance_valid(d) or not (d.opens_zone == zone or d.also_opens.has(String(zone))):
			continue
		if d.is_open:
			return null
		var dd: float = _flat(d.global_position, player.global_position)
		if dd < best_d:
			best_d = dd
			best = d
	return best


func _reachable_now(p: Vector3) -> bool:
	var dest: Vector3 = snap(p)
	if dest.distance_to(p) > 2.0:
		return false
	if shut_door_of(dest) != null:
		return false   # T-251: in a zone whose bought door is still shut, whatever the navmesh says (see shut_door_of)
	var path: PackedVector3Array = open_path(player.global_position, dest)
	return not path.is_empty() and path[path.size() - 1].distance_to(dest) < 1.5


## T-153: where to stand to buy `door` when its front (`front`) is not reachable on the open zones' navmesh: on
## Totenhafen the top of the signal tower's ramp, outside door_signal, is the tower zone's own navmesh, so with the
## tower shut no path reached the door and a bot circled under it. Walks the all-layer path back from the front and
## returns the last point the open zones reach (within 7 m of the door); `front` itself when it is reachable or no
## such point exists. Cached per door for a few seconds.
func door_approach(door: BuyDoor, front: Vector3) -> Vector3:
	var sf: Vector3 = snap(front)
	if door_stand_ok(door, sf):
		return front
	var key: int = door.get_instance_id() + 7
	var c: Variant = _stand_cache.get(key)
	if c is Array and squad.time() - float((c as Array)[0]) < 4.0:
		return (c as Array)[1]
	var out: Vector3 = front
	var path: PackedVector3Array = BotProf.nav_path(player.get_world_3d().navigation_map, player.global_position, sf, true, 0x7FFFFFFF)
	var i: int = path.size() - 1
	while i > 0:
		var a: Vector3 = path[i]
		var b: Vector3 = path[i - 1]
		var steps: int = maxi(1, int(a.distance_to(b) / 0.75))
		var found: bool = false
		for k: int in range(0, steps + 1):
			var p: Vector3 = a.lerp(b, float(k) / float(steps))
			if p.distance_to(door.global_position) > 7.0:
				break
			if door_stand_ok(door, p):
				out = p
				found = true
				break
		if found or a.distance_to(door.global_position) > 7.0:
			break
		i -= 1
	_stand_cache[key] = [squad.time(), out]
	return out


## T-286: whether `p` is a spot to buy `door` from. As _reachable, except that the door's own zone does not count
## against a spot on this bot's side of the door: a zone's box can reach out past its door (Totenhafen's G_SIGNAL box
## takes in the top of the signal tower's ramp, outside door_signal, from x 29), and T-251's shut-zone rule
## (shut_door_of) then called every spot within 7 m of the door unreachable, so door_approach fell back to the
## unreachable front, the walk failed ("couldn't open signal door") and the bots never reached the rotor machine
## (s2_cipher). A spot on the room's side of the door still counts as behind it (T-251's case: the Old Cellar
## reached through the hatch's link).
func door_stand_ok(door: BuyDoor, p: Vector3) -> bool:
	if door == null or not is_instance_valid(door):
		return _reachable(p)
	var dest: Vector3 = snap(p)
	if dest.distance_to(p) > 2.0:
		return false
	var zone: StringName = ZoneVolume.zone_at(get_tree(), dest + Vector3.UP * 0.3)
	var own: bool = zone != &"" and (door.opens_zone == zone or door.also_opens.has(String(zone)))
	if not own or GameState.is_zone_open(zone) or shut_door_of(dest) == null:
		return _reachable(p)
	# the room's side of the door, when the zone's box tells the two sides apart (on Totenhafen both sides of
	# door_signal are in G_SIGNAL's box: there the path check alone decides, as before T-251)
	var n: Vector3 = door.global_basis.z
	n.y = 0.0
	n = n.normalized()
	var o: Vector3 = door.global_position + Vector3.UP * 0.3
	var in_pos: bool = ZoneVolume.zone_at(get_tree(), o + n * 1.1) == zone
	var in_neg: bool = ZoneVolume.zone_at(get_tree(), o - n * 1.1) == zone
	if in_pos != in_neg and (n.dot(dest - door.global_position) > 0.0) == in_pos:
		return false   # the room's side of the door: behind it
	# the open zones' navmesh, never through a shut door (open_path)
	var path: PackedVector3Array = open_path(player.global_position, dest)
	return not path.is_empty() and path[path.size() - 1].distance_to(dest) < 1.5


## T-153: a stand point found below the object (the dy fallbacks) must not be on the storey underneath it: a floor
## slab between them (Totenhafen's signal tower stands over the north catwalk) means the object can't be used from
## there, so the closed door to its own floor is what is in the way.
func _same_storey(s: Vector3, base: Vector3) -> bool:
	if base.y - s.y < 1.0:
		return true
	return los_point(Vector3(s.x, base.y + 0.3, s.z), s + Vector3.UP * 0.5)


func reachable(p: Vector3) -> bool:
	return _reachable(p)


# ---------------------------------------------------------------- tactical spots (bot AI pass 2026-11)

## Navmesh path checks walkable_from may still make this physics frame (TAC_PATHS a frame per bot: a retreat
## scores a dozen spots, and only the ones a ray can't vouch for cost a path).
const TAC_PATHS: int = 3
var _tac_frame: int = -1
var _tac_left: int = 0
var tac_rejects: int = 0   # spots refused (the soak's report)


## Pure: a path is a fair way to a spot `flat_m` away: it gets there (within 0.8 m, on its storey) and is no longer
## than detour x the straight line + slack_m. The way round a wall to a spot 5 m off is 30 m: that is not "5 m away".
static func path_fair(path: PackedVector3Array, dest: Vector3, flat_m: float, detour: float = 1.8, slack_m: float = 2.0) -> bool:
	if not BotLocomotion.path_reaches(path, dest, 0.8, 1.5):
		return false
	var l: float = 0.0
	for i: int in range(1, path.size()):
		l += path[i].distance_to(path[i - 1])
	return l <= flat_m * detour + slack_m


## Can a body at `from` (a navmesh spot or where a player stands) step to the navmesh spot `p` more or less
## directly? Yes when nothing a body can't pass stands between them (BotLocomotion.blocked_between: a wall, a fence,
## a shut door, the map's edge, a sill) on one storey; otherwise only when the navmesh path there is a fair one
## (path_fair) and crosses no shut door. Retreat, back-off, cover, hold and reload spots are tested with this:
## `snap()` alone hands back the nearest navmesh point, which for a spot aimed at a wall is the yard on its far
## side: the bot then stood facing the wall with no way (ai_soak bots3: four downs of one bot like that) or leaned
## on the fence nearest to it.
func walkable_from(from: Vector3, p: Vector3, detour: float = 1.8) -> bool:
	if not p.is_finite() or not from.is_finite():
		return false
	if absf(p.y - from.y) <= 1.0 and not BotLocomotion.blocked_between(player, from, p):
		return true
	var f: int = Engine.get_physics_frames()
	if f != _tac_frame:
		_tac_frame = f
		_tac_left = TAC_PATHS
	if _tac_left <= 0:
		tac_rejects += 1
		return false   # out of path checks this frame: not vouched for, so not taken
	_tac_left -= 1
	var ok: bool = path_fair(open_path(snap(from), p), p, _flat(from, p), detour)
	if not ok:
		tac_rejects += 1
	return ok


## `want` snapped onto the navmesh as a spot to step to from where the bot stands: INF when the snap moved it more
## than max_snap_m, it is on another storey, or it isn't walkable_from here.
func step_spot(want: Vector3, max_snap_m: float = 1.5, max_dy: float = 1.2) -> Vector3:
	var p: Vector3 = snap(want)
	if p.distance_to(want) > max_snap_m or absf(p.y - player.global_position.y) > max_dy:
		return Vector3.INF
	return p if walkable_from(player.global_position, p) else Vector3.INF


func flat_distance(p: Vector3) -> float:
	return _flat(p, player.global_position)


func los_point(from: Vector3, to: Vector3) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, BotPerception.MASK_LOS, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## T-638: the answer for a point is kept while the navmesh stays the same. One question costs 0.12 ms on a big map, and
## a bot asks the same 54 around a thing it can't reach every few seconds (stand_point: an 8 to 10 ms tick).
static var _snap_memo: Dictionary = {}
static var _snap_map: int = 0   # the navigation map and its iteration the answers are from
static var _snap_it: int = 0
const SNAP_MEMO: int = 4096

func snap(p: Vector3) -> Vector3:
	var nav_map := player.get_world_3d().navigation_map
	var it: int = NavigationServer3D.map_get_iteration_id(nav_map)
	if it == 0:
		return p
	if it != _snap_it or nav_map.get_id() != _snap_map or _snap_memo.size() >= SNAP_MEMO:
		_snap_map = nav_map.get_id()
		_snap_it = it
		_snap_memo.clear()
	var known: Variant = _snap_memo.get(p)
	if known != null:
		return known
	var pt: int = BotProf.t()
	var q: Vector3 = NavigationServer3D.map_get_closest_point(nav_map,p)
	BotProf.add(&"nav.snap", pt)
	_snap_memo[p] = q
	return q


func _snap(p: Vector3) -> Vector3:
	return snap(p)


## A nav path that doesn't cross a closed BuyDoor (doors aren't baked into the navmesh).
func open_path(from: Vector3, dest: Vector3) -> PackedVector3Array:
	var path: PackedVector3Array = BotProf.nav_path(player.get_world_3d().navigation_map, from, dest, true, squad.nav_mask())
	for d: BuyDoor in _doors:
		if is_instance_valid(d) and not d.is_open and ZombieDirector.door_crossed(d, path):
			return PackedVector3Array()
	return BotLocomotion.cut_at_edge(player, path)   # bot AI pass 2026-11: not through the map's edge into a spawn pocket


## Where to stand to use `node`: its use box's front, its own spot, or a ring around it, on the navmesh and
## reachable; Vector3.INF when there is none. Cached for a few seconds.
func stand_point(node: Node3D) -> Vector3:
	stand_ready(node, 1 << 60)
	return (_stand_cache[node.get_instance_id()] as Array)[1]


const STAND_DY: Array[float] = [0.0, -1.5, -3.0]
var _stand_work: Dictionary = {}   # node id -> [candidates, the next try, when it was begun]

## T-638: stand_point's search in parts: true when the answer is in the cache (stand_point then costs nothing), false
## when `budget_us` ran out first (ask again next tick). A thing out of reach takes all 54 tries: 8 to 16 ms at once.
func stand_ready(node: Node3D, budget_us: int) -> bool:
	var key: int = node.get_instance_id()
	var c: Variant = _stand_cache.get(key)
	if c is Array and squad.time() - float((c as Array)[0]) < 4.0:
		return true
	var t0: int = Time.get_ticks_usec()
	var base: Vector3 = node.global_position
	var w: Array = _stand_work.get(key, [])
	if w.is_empty() or absf(squad.time() - float(w[2])) > 1.0:
		w = [_stand_cands(node), 0, squad.time()]
		_stand_work[key] = w
	var cands: Array[Vector3] = w[0]
	var out: Vector3 = Vector3.INF
	while out == Vector3.INF and int(w[1]) < cands.size() * STAND_DY.size():
		if Time.get_ticks_usec() - t0 >= budget_us:
			return false
		var i: int = w[1]
		w[1] = i + 1
		var s: Vector3 = snap(cands[i / STAND_DY.size()] + Vector3(0.0, STAND_DY[i % STAND_DY.size()], 0.0))
		if _flat(s, base) < 1.8 and base.y - s.y < 3.2 and s.y - base.y < 1.2 and _same_storey(s, base) and _reachable(s):
			out = s
	_stand_work.erase(key)
	_stand_cache[key] = [squad.time(), out]
	return true


func _stand_cands(node: Node3D) -> Array[Vector3]:
	var base: Vector3 = node.global_position
	var cands: Array[Vector3] = []
	if node is Interactable:
		cands.append(_front_of(node as Interactable))
	cands.append(base)
	for r: float in [0.9, 1.5]:
		for k: int in 8:
			var a: float = float(k) / 8.0 * TAU
			cands.append(base + Vector3(cos(a) * r, 0.0, sin(a) * r))
	return cands


## Forget the cached stand points (a door just opened: what was out of reach may not be now).
func invalidate_stand_cache() -> void:
	_stand_cache.clear()
	_shop_stand_cache.clear()


# ---------------------------------------------------------------- T-382: shops on their own floor

## economy.json shop_reach (the arrival rule's numbers).
static func shop_reach_cfg() -> Dictionary:
	return BotAIData.table("economy").get("shop_reach", {}) as Dictionary


## Where a shop is used: the centre of its use box (the box a human's interact ray hits), else its origin.
static func use_point(node: Node3D) -> Vector3:
	if node is Interactable:
		return node.global_transform * (node as Interactable).interact_offset
	return node.global_position


## T-382 (pure): a body whose feet are at `feet_y` can use a thing whose use box centres at `use_y`: the box is
## on the body's own floor, between lo and hi metres above its feet (a machine on the floor above or below is not).
static func use_dy_ok(use_y: float, feet_y: float, lo: float, hi: float) -> bool:
	var dy: float = use_y - feet_y
	return dy >= lo and dy <= hi


## T-382: can this bot use `node` from `feet` (its use box within reach of where it stands)?
func use_height_ok(node: Node3D, feet: Vector3) -> bool:
	var c: Dictionary = shop_reach_cfg()
	return use_dy_ok(use_point(node).y, feet.y, float(c.get("use_dy_min", -0.6)), float(c.get("use_dy_max", 2.6)))


## T-382: where to stand to use a shop (a tonic machine, a wall-buy, an ammo box, the Crucible, the Armorer's Bench,
## the crate, the bank counter, a workbench): stand_point's candidates (the use box's front first, then rings round
## the thing), each snapped onto the navmesh from the use box's height down, kept only on the shop's own floor
## (use_dy_ok: its use box within reach of the feet), within stand_max_flat_m of the use box on the flat, in sight
## of it (a ring spot behind the wall a wall-buy hangs on is another room) and reachable on the open navmesh.
## Vector3.INF when there is no such spot. Before, a tonic machine's front was snapped to the nearest navmesh, which
## for a machine over a stairwell or the cellar's ceiling was the floor below: the bot walked there and stood under
## it. Cached for a few seconds, like stand_point.
func shop_stand(node: Node3D) -> Vector3:
	if not same_walk_level(node.global_position):
		return Vector3.INF
	var key: int = node.get_instance_id()
	var cached: Variant = _shop_stand_cache.get(key)
	if cached is Array and squad.time() - float((cached as Array)[0]) < 4.0:
		return (cached as Array)[1]
	var c: Dictionary = shop_reach_cfg()
	var lo: float = float(c.get("use_dy_min", -0.6))
	var hi: float = float(c.get("use_dy_max", 2.6))
	var max_flat: float = float(c.get("stand_max_flat_m", 2.0))
	var up: Vector3 = use_point(node)
	var base: Vector3 = node.global_position
	var cands: Array[Vector3] = []
	if node is Interactable:
		cands.append(_front_of(node as Interactable))
	cands.append(Vector3(up.x, base.y, up.z))
	for r: Variant in c.get("ring_m", [0.9, 1.5]):
		for k: int in 8:
			var a: float = float(k) / 8.0 * TAU
			cands.append(Vector3(up.x + cos(a) * float(r), base.y, up.z + sin(a) * float(r)))
	var drops: Array = c.get("snap_drops_m", [0.3, 1.0, 1.7])
	var tries: int = int(c.get("reach_tries", 3))   # path queries at most (T-237's budget: a shop out of reach costs this many, not one per candidate)
	var out: Vector3 = Vector3.INF
	for i: int in cands.size():
		if tries <= 0:
			break
		var cand: Vector3 = cands[i]
		for dy: Variant in drops:
			var q: Vector3 = Vector3(cand.x, up.y - float(dy), cand.z)
			var s: Vector3 = snap(q)
			if _flat(s, up) > max_flat or not use_dy_ok(up.y, s.y, lo, hi):
				continue
			if i > 0 and not _sees_use_point(s, up, node):
				continue
			tries -= 1
			if _reachable(s):
				out = s
			break   # (one spot per candidate goes to the path check)
		if out != Vector3.INF:
			break
	_shop_stand_cache[key] = [squad.time(), out]
	return out


## T-382: a ray from chest height over `s` reaches the use point `up` of the shop `node` (sight_hit_ok says what
## may stop it).
func _sees_use_point(s: Vector3, up: Vector3, node: Node3D = null) -> bool:
	var from: Vector3 = s + Vector3.UP * float(shop_reach_cfg().get("sight_height_m", 1.3))
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, up, 1, [player.get_rid()])
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(q)
	return sight_hit_ok(hit, up, node, float(shop_reach_cfg().get("sight_slack_m", 0.25)))


## T-391 (pure): the sight ray to a shop's use point `up` counts as arriving when nothing stopped it, when what
## stopped it is the shop's own body (`node` or a body under it: a tonic machine's cabinet), or when it stopped
## within `slack` of the use point (a board or a trim the map built there). Before, any hit within 0.6 m counted: a
## wall-buy's use point is 0.12 m off a 0.3 m wall, so the wall's far face is 0.42 m from it and a ring spot behind
## that wall was "in sight" (five wall-buys on Map 0). `slack` must stay under the thinnest wall a shop hangs on.
static func sight_hit_ok(hit: Dictionary, up: Vector3, node: Node, slack: float) -> bool:
	if hit.is_empty():
		return true
	var col: Node = hit.get("collider") as Node
	if node != null and col != null and (col == node or node.is_ancestor_of(col)):
		return true
	return (hit["position"] as Vector3).distance_to(up) <= slack


## T-382: this bot gave up on `node` a moment ago (it could not reach it on its floor): leave it for a while.
func shop_skipped(node: Node) -> bool:
	if node == null or _shop_skip.is_empty():
		return false
	var e: Variant = _shop_skip.get(node.get_instance_id())
	if e == null:
		return false
	if squad.time() >= float((e as Array)[0]):
		_shop_skip.erase(node.get_instance_id())
		return false
	return true


## T-382: give `node` up for shop_reach.give_up_s, and say why (the plan line).
func give_up_shop(node: Node, label: String, why: String) -> void:
	if node == null or not is_instance_valid(node):
		return
	var s: float = float(shop_reach_cfg().get("give_up_s", 60.0))
	_shop_skip[node.get_instance_id()] = [squad.time() + s, why]
	last_give_up = "gave up: %s (%s), %d s" % [label, why, int(s)]
	_give_up_until = squad.time() + s
	if economy != null:
		economy.invalidate()


## T-382: the plan line's note while a give-up runs ("" none): what it gave up on and why.
func give_up_note() -> String:
	return last_give_up if last_give_up != "" and squad != null and squad.time() < _give_up_until else ""


## A reachable navmesh spot that sees `target` (a bell overhead), nearest rings first; INF when none within 12 m.
func vantage_for(target_p: Vector3, avoid: Array = []) -> Vector3:
	var eye_h: float = float(BotAIData.combat("perception").get("eye_height", 1.55))
	for r: float in [2.5, 4.5, 7.0, 10.0, 12.0]:
		for k: int in 12:
			var a: float = float(k) / 12.0 * TAU
			for dy: float in [-1.5, -4.0, -7.0, -11.0]:
				var want: Vector3 = target_p + Vector3(cos(a) * r, dy, sin(a) * r)
				var s: Vector3 = snap(want)
				if s.distance_to(want) > 1.6 or s.y > target_p.y:
					continue
				var near_bad: bool = false
				for av: Variant in avoid:
					if (av as Vector3).distance_to(s) < 2.0:
						near_bad = true   # U10 (T-163): a spot whose shots never reached it (another angle)
				if near_bad:
					continue
				if not shot_clear(s + Vector3.UP * eye_h, target_p):
					continue
				if _reachable(s):
					return s
	return Vector3.INF


## U10 (T-163): would a bullet from `from` reach `to`? The guns' own blockers (WeaponHolder.MASK_SHOT less the
## zombie hitboxes: world, doors and the decor layer), not the sight mask: the Four Bells' specimen-tank bell sits
## between copper pipes on the decor layer, in sight from spots whose every round hit the pipes.
func shot_clear(from: Vector3, to: Vector3) -> bool:
	var q: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to, 1 | (1 << 8) | DecorHit.LAYER, [player.get_rid()])
	return player.get_world_3d().direct_space_state.intersect_ray(q).is_empty()


## One line for the squad report / the debug overlay.
func status_line() -> String:
	var w: WeaponInstance = aim.cur() if aim != null else null
	var tops: PackedStringArray = []
	for t: Variant in top3:
		tops.append("%s %.2f" % [str((t as Array)[0]), float((t as Array)[1])])
	return "%s [%s] %s | %s | gun %s %d/%d | hp %.0f threat %.2f known %d near %.1f%s" % [Net.display_name(player.player_id), role if role != "" else "-", action,
		", ".join(tops), str(w.id) if w != null else "-", w.mag if w != null else 0, w.reserve if w != null else 0, player.hp,
		perception.pressure if perception != null else 0.0, perception.known.size() if perception != null else 0, minf(perception.nearest_d, 99.0) if perception != null else 99.0,
		(" | " + give_up_note()) if give_up_note() != "" else ""] + _powerup_note()


## T-382 (soak diagnostics): the power-up it is after, while that is its action: what, where, how far, and whether the
## pickup still stands (the soak's round-8 stall: three bots in "powerup" for 40 minutes).
func _powerup_note() -> String:
	if action != "powerup" or _powerup_key == null or not squad.blackboard.powerups.has(_powerup_key):
		return ""
	var e: Dictionary = squad.blackboard.powerups[_powerup_key]
	var n: Variant = e.get("node")
	var p: Vector3 = e["pos"]
	return " | pu %s at %s (%.1f m, dy %.1f) node %s, %d on the board" % [str(e["id"]), str(p.snapped(Vector3(0.1, 0.1, 0.1))), _flat(p, player.global_position),
		p.y - player.global_position.y, "null" if n == null else ("live" if is_instance_valid(n) else "freed"), squad.blackboard.powerups.size()]


func _flat(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x - b.x, a.z - b.z).length()


## The ammo fraction the resupply action weighs (QA Q-05, UPDATE 07): the slot its candidate refills (mag + reserve
## over their maxima), else `fallback` (the brain's "ammo": the fullest long gun). With only the fullest gun, a bot
## carrying a full crate gun never refilled its dry Crucible-taught one.
static func resupply_ammo_of(slots: Array, slot: int, fallback: float) -> float:
	if slot < 0 or slot >= slots.size():
		return fallback
	var w: WeaponInstance = slots[slot] as WeaponInstance
	if w == null:
		return fallback
	return float(w.mag + w.reserve) / float(maxi(1, w.mag_size() + w.reserve_max()))
