class_name Campaign
extends RefCounted
## The campaign chain (DECISIONS T-033): Map 0 -> Map 1 -> Map 2, joined by exfil beacons. Static state that
## survives a scene change, and the pure rules around it (unit-tested in tests/unit/test_campaign.gd).
##
##   active   a campaign run is in progress: MapRoot spawns the map's ExfilPoint (data: <map>.json "exfil")
##   carry    the payload for the map being loaded: every player's character, weapons (ammo, upgraded state),
##            Scrip, perks, grenades/tactical, plus the round, the special/boss schedule and the match stats.
##            The host builds it at departure (snapshot) and every peer gets a copy (Net.travel); MapRoot
##            consumes it on arrival (on_roster / on_players_spawned / on_rounds_started).
##
## Single-map play (the menu's map buttons, the lobby's map list) never sets `active`, so it has no beacon
## and plays exactly as before.

const PATH_DATA: String = "res://data/gravelight/"

static var active: bool = false
static var carry: Dictionary = {}
## Tests / tools: cutscene timers run this many times faster (1 = real time).
static var cutscene_speed: float = 1.0
static var _arrival: Dictionary = {}


## True while a campaign arrival restores this player's carried kit on the current map (BotSquad then skips
## the spawn kit and the bonus-perk draw for them: they keep what they carried).
## The companion's payload on the map being arrived at ({} when none): JakubCompanion reads it in MapRoot._ready.
static func arrival_companion() -> Dictionary:
	return _arrival.get("companion", {}) if not _arrival.is_empty() else {}


static func carried_player(pid: int) -> bool:
	var players: Dictionary = _arrival.get("players", {})
	return players.has(pid) or players.has(str(pid))


static func cfg() -> Dictionary:
	return GLData.table("campaign")


static func reset() -> void:
	active = false
	carry = {}
	_arrival = {}
	_pending_start = {}


## Starts a campaign run from the first map of the chain (the menu's "Campaign" button).
static func begin() -> void:
	reset()
	active = true


## UPDATE 07 (docs/MAP4_FERNFLUG.md §2, §14): starts a campaign run on `map_id` at match round `round_n` with an
## arrival kit, for the launcher's "Map 4 — full run / skip to Act n" buttons and the console's `act <n>`. The
## map is loaded by the caller (change_scene_to_file(scene_for(map_id))); MapRoot's arrival hooks then apply the
## kit to every player (on_players_spawned) and resume the round count (on_rounds_started), exactly as a carried
## arrival would, so the beacon, the act-relative rounds and the HUD behave as in a real run.
## kit: {"weapons": [[id, tier], ...], "perks": [ids], "scrip": int, "grenades": int} ({} = nothing: the map's
## usual start kit and the launcher's Scrip).
static func begin_at(map_id: StringName, round_n: int, kit: Dictionary = {}) -> void:
	reset()
	active = true
	_pending_start = {"map": String(map_id), "round": maxi(1, round_n), "kit": kit.duplicate(true)}


static var _pending_start: Dictionary = {}


## The arrival kit campaign.json names for a map ("arrival_kits"), {} when none.
static func arrival_kit(map_id: StringName) -> Dictionary:
	return ((cfg().get("arrival_kits", {}) as Dictionary).get(String(map_id), {}) as Dictionary).duplicate(true)


## A kit's weapons as a to_net inventory (full magazines from the weapon tables; tiers kept), for apply_carry.
static func kit_to_net(kit: Dictionary, weapons: Dictionary) -> Dictionary:
	var s: Array = []
	var base: Dictionary = weapons.get("weapons", {})
	var up: Dictionary = weapons.get("upgraded", {})
	for w: Variant in kit.get("weapons", []):
		var id: String = str((w as Array)[0]) if w is Array else str(w)
		var tier: int = int((w as Array)[1]) if w is Array and (w as Array).size() > 1 else 1
		var row: Dictionary = up.get(id, base.get(id, {}))
		if row.is_empty():
			continue
		s.append([id, int(row.get("mag", 0)), int(row.get("reserve", 0)), "", false, 0, maxi(1, tier), "", ""])
	return {"s": s, "c": 0, "m": "trench_knife", "g": int(kit.get("grenades", 2)), "t": "", "tc": 0}


static func pending_start_for(map_id: StringName) -> Dictionary:
	return _pending_start if str(_pending_start.get("map", "")) == String(map_id) else {}


static func chain() -> Array:
	return cfg().get("chain", [])


static func first_map() -> StringName:
	var c: Array = chain()
	return StringName(str(c[0])) if not c.is_empty() else &"map00_crossroads"


## The scene a map id loads (campaign.json "scenes", else the folder convention). "" when unknown.
static func scene_for(map_id: StringName) -> String:
	var scenes: Dictionary = cfg().get("scenes", {})
	if scenes.has(String(map_id)):
		return str(scenes[String(map_id)])
	var short: String = String(map_id).get_slice("_", 0)
	return "res://gravelight/maps/%s/%s.tscn" % [map_id, short]


static func display_name(map_id: StringName) -> String:
	return str((cfg().get("display_names", {}) as Dictionary).get(String(map_id), String(map_id)))


## True when the map a run would travel to exists in this build (the third map may still be in the works).
static func scene_exists(map_id: StringName) -> bool:
	var path: String = scene_for(map_id)
	return path != "" and (ResourceLoader.exists(path) or MapPacks.knows(map_id))   # T-139: the web build's maps live in packs


## A map's "exfil" block (data/gravelight/<map00>.json), {} when the map has none.
static func exfil_cfg(map_id: StringName) -> Dictionary:
	var short: String = String(map_id).get_slice("_", 0)
	var d: Dictionary = GLData.load_json(PATH_DATA + short + ".json")
	return d.get("exfil", {})


## Problems with an exfil block (empty = valid). Pure, so the data can be checked in a test.
static func validate_exfil(e: Dictionary) -> PackedStringArray:
	var errors: PackedStringArray = []
	if int(e.get("round", 0)) < 1:
		errors.append("round must be 1+")
	if str(e.get("target", "")) == "":
		errors.append("target map id missing")
	var pos: Variant = e.get("position")
	if not (pos is Array) or (pos as Array).size() != 3:
		errors.append("position must be [x, y, z]")
	if float(e.get("window_seconds", 0.0)) <= 0.0:
		errors.append("window_seconds must be > 0")
	if int(e.get("retry_rounds", 0)) < 1:
		errors.append("retry_rounds must be 1+")
	if str(e.get("cutscene", "")) == "":
		errors.append("cutscene id missing")
	return errors


static func exfil_position(e: Dictionary) -> Vector3:
	var p: Array = e.get("position", [0.0, 0.0, 0.0])
	return Vector3(float(p[0]), float(p[1]), float(p[2])) if p.size() >= 3 else Vector3.ZERO


## The round the beacon lights on attempt `attempt` (0 = the first): round, then every retry_rounds after a
## missed window, so nobody is soft-locked by one bad round.
static func exfil_round(e: Dictionary, attempt: int) -> int:
	return int(e.get("round", 10)) + maxi(0, attempt) * int(e.get("retry_rounds", 3))


## UPDATE 07: on an act map an exfil block may give `act_round` (act-relative, like everything else in the act),
## which wins over the nominal `round` once RoundManager knows the act's start; the retries stay as they are.
static func exfil_round_on(e: Dictionary, attempt: int, act_start: int, has_act: bool) -> int:
	if has_act and e.has("act_round"):
		return act_start + int(e["act_round"]) - 1 + maxi(0, attempt) * int(e.get("retry_rounds", 3))
	return exfil_round(e, attempt)


## The match round an act map's first act round falls on: 1 plus the lengths of the acts before it in the chain
## (Act I 1, Act II 15, Act III 21, Act IV 30); 1 for a map that is not in the chain or has no act.
static func act_first_round(map_id: StringName) -> int:
	var own: Dictionary = RoundManager.act_block_of(map_id)
	if own.has("start_round"):
		return int(own["start_round"])   # an act that names its first match round (Act IV: 30, whatever is built before it)
	var start: int = 1
	for m: Variant in chain():
		if StringName(str(m)) == map_id:
			return start
		var a: Dictionary = RoundManager.act_block_of(StringName(str(m)))
		if not a.is_empty():
			start += int(a.get("length_rounds", 0))
	return 1


## The round the next map starts on: the round the squad left on, plus one.
static func arrival_round(left_on: int) -> int:
	return maxi(1, left_on) + 1


## A carried schedule entry (next special / boss round) that already passed is pushed past the arrival round
## with the same gap it would have had, so Bellringers and the Foreman keep their rhythm across maps.
static func carried_schedule(next_round: int, arrival: int, gap_min: int, gap_max: int, rng: RandomNumberGenerator) -> int:
	return RoundManager.carried_schedule(next_round, arrival, gap_min, gap_max, rng)


# ---------------------------------------------------------------- serialization

## One player's kit: character, both weapons with ammo (an upgraded weapon keeps its upgraded id), the melee,
## grenades, the tactical (Siren Gramophone), Scrip, perks and bonus perk slots.
static func serialize_player(p: Player) -> Dictionary:
	var pid: int = p.player_id
	var inv: Dictionary = p.weapons.to_net() if p.weapons != null else {}
	if p.weapons != null and p.weapons.in_last_stand():
		inv = stash_to_net(p.weapons)   # a downed player leaves with the kit they put away, not the crawl pistol
	var perks: Array = []
	for perk: Variant in PerkManager.owned(pid):
		perks.append(String(perk))
	return {
		"pid": pid,
		"character": String(GameState.character_of(pid)),
		"bot": p.is_bot,
		"inv": inv,
		"scrip": Economy.get_scrip(pid) + BankAccount.bot_balance(pid),   # (T-177: a bot's savings travel in its pocket)
		"perks": perks,
		"bonus_slots": int(PerkManager._bonus_slots.get(pid, 0)),
		"bonus_perk": String(PerkManager.bonus_perk(pid)),
		"perk_tiers": PerkManager.tiers(pid),   # T-075: upgrades travel with their tonics
		"perk_sealed": PerkManager.sealed(pid),   # T-121: and a tonic bottle's seal with them
	}


## The loadout a last-stand player stashed (WeaponHolder.enter_last_stand), in to_net() shape.
static func stash_to_net(w: WeaponHolder) -> Dictionary:
	var stash: Dictionary = w._last_stand_stash
	var s: Array = []
	for sw: Variant in stash.get("slots", []):
		s.append(WeaponHolder.net_entry(sw as WeaponInstance))   # with the tier and the M1911 attachments
	return {"s": s, "c": int(stash.get("current", 0)), "m": String(w.melee_id), "g": w.grenades, "t": String(w.tactical_id), "tc": w.tactical_count}


## The whole payload (host / solo): every player, the round, the schedules, the stats, the roster.
static func snapshot(map: MapRoot, target: StringName, cutscene_id: String) -> Dictionary:
	var players: Dictionary = {}
	for pid: Variant in map.players.keys():
		players[int(pid)] = serialize_player(map.players[pid] as Player)
	var chars: Dictionary = {}
	for pid2: Variant in GameState.characters.keys():
		chars[int(pid2)] = String(GameState.characters[pid2])
	return {
		"from": String(map.map_id),
		"to": String(target),
		"cutscene": cutscene_id,
		"round": RoundManager.current_round,
		"next_special": RoundManager.next_special,
		"next_boss": RoundManager.next_boss,
		"players": players,
		"stats": GameState.stats.duplicate(),
		"elapsed": GameState.elapsed_seconds(),
		"bot_ids": GameState.bot_ids.duplicate(),
		"bot_count": GameState.bot_count,
		"bot_skill": GameState.bot_skill,
		"character_id": String(GameState.character_id),
		"characters": chars,
		"god_mode": GameState.god_mode,
		"companion": JakubCompanion.snapshot_of(map),   # Jakub (U02 section 6.2): {} unless he is with the squad
		"quests": QuestManager.carry_snapshot(target),   # UPDATE 07 (T-114): Map 4's egg spans the acts
		"flags": carried_flags(GameState.flags, cfg().get("carry_flags", [])),
		"worlds": WorldMemory.pack(map),   # T-622: what the squad can come back to, as it was
		"locker": WeaponLocker.carry_snapshot(),   # T-263: what each player locked away comes along to the next map's locker
	}


## UPDATE 07 (T-114): the world flags that follow the squad to the next act: exact names and "prefix*" patterns
## from campaign.json "carry_flags" (london_seen, bomb_*, peg_*...). Pure for the tests.
static func carried_flags(flags: Dictionary, spec: Array) -> Dictionary:
	var out: Dictionary = {}
	for f: Variant in flags.keys():
		var name: String = String(f)
		for pat: Variant in spec:
			var ps: String = str(pat)
			if (ps.ends_with("*") and name.begins_with(ps.trim_suffix("*"))) or ps == name:
				out[name] = flags[f]
				break
	return out


## The payload of an arrival on `map_id`: the carry before on_players_spawned consumed it, the consumed copy
## (`_arrival`, cleared by on_rounds_started) after. {} when the match is not an arrival on this map.
static func arrival_payload(map_id: StringName) -> Dictionary:
	if arriving(map_id):
		return carry
	if active and str(_arrival.get("to", "")) == String(map_id):
		return _arrival
	return {}


## MapRoot, after match_started reset the flags: the carried flags are back before the act's systems read them.
static func restore_flags(map: MapRoot) -> void:
	WorldMemory.restore_early(map)   # T-622: this world's own, when the squad has been here before
	var src: Dictionary = arrival_payload(map.map_id)
	for f: Variant in (src.get("flags", {}) as Dictionary).keys():
		GameState.flags[StringName(str(f))] = (src["flags"] as Dictionary)[f]


## MapRoot, after the map's quests loaded: the egg's progress from the act before.
static func restore_quests(map: MapRoot) -> void:
	var src: Dictionary = arrival_payload(map.map_id)
	if src.is_empty():
		return
	WorldMemory.restore_quests(map)
	QuestManager.apply_carry(src.get("quests", {}))


## Every weapon id in the payload exists in the weapons tables (a stale save could not), the round is sane.
static func validate_payload(d: Dictionary, weapons: Dictionary) -> PackedStringArray:
	var errors: PackedStringArray = []
	if int(d.get("round", 0)) < 1:
		errors.append("round must be 1+")
	if str(d.get("to", "")) == "":
		errors.append("target missing")
	var base: Dictionary = weapons.get("weapons", {})
	var up: Dictionary = weapons.get("upgraded", {})
	for pid: Variant in (d.get("players", {}) as Dictionary).keys():
		var p: Dictionary = (d["players"] as Dictionary)[pid]
		for e: Variant in (p.get("inv", {}) as Dictionary).get("s", []):
			var wid: String = str((e as Array)[0])
			if not base.has(wid) and not up.has(wid):
				errors.append("player %s carries unknown weapon %s" % [str(pid), wid])
	return errors


## Is this weapon entry (to_net shape) an upgraded (Crucible) weapon?
static func entry_is_upgraded(entry: Array, weapons: Dictionary) -> bool:
	return (weapons.get("upgraded", {}) as Dictionary).has(str(entry[0]))


# ---------------------------------------------------------------- travel (host / solo)

## Sets the static state and loads the target. Online: the host sends everyone (Net.travel).
static func travel(payload: Dictionary, tree: SceneTree) -> void:
	var target: StringName = StringName(str(payload.get("to", "")))
	var scene: String = str(payload.get("scene", ""))   # T-622: One Front has several scenes under one map id
	if scene == "":
		scene = scene_for(target)
	carry = payload
	prepare_state(payload)
	if payload.has("seed"):
		QuestManager.pending_seed = int(payload["seed"])   # (a world one comes back to was dealt from this)
	if Net.is_host():
		Net.travel(scene, payload)
		return
	tree.paused = false
	# T-144: the next map's art, a tip, a lore line (U10 §3, T-157: the transition's own line when it has one, e.g. the
	# Kranich's crash II -> III and the rocket III -> IV); it awaits MapPacks.ensure (T-139)
	LoadingScreen.go(tree, scene, String(target), LoadingScreen.transition_line(str(payload.get("from", "")), String(target), str(payload.get("by", ""))))


## UPDATE 10 §3 (T-156 + T-157, polish item 6): the transitions as events. While the exfil cutscene plays (the
## boarding, the crash, the rocket) the next act's packs are fetched (MapPacks.ensure: the web build), then the scene
## goes to T-158's LoadingScreen.preload_scene (one threaded request, `LoadingScreen.preloaded`), which the
## LoadingScreen that Campaign.travel opens reuses instead of asking again. The call is idempotent: asking twice is
## fine, nothing loads twice. `preloading` = the scene path being prepared. Returns false only when the target has no
## scene.
static var preloading: String = ""


static func preload_next(target: StringName, scene_path: String = "") -> bool:
	var scene: String = scene_path if scene_path != "" else scene_for(target)
	if scene == "":
		return false
	if preloading == scene:
		return true
	preloading = scene
	_preload_async(scene)
	return true


static func _preload_async(scene: String) -> void:
	var ok: bool = await MapPacks.ensure(scene)
	if not ok or not ResourceLoader.exists(scene):
		preloading = ""
		return
	var ok2: bool = LoadingScreen.preload_scene(scene)
	print("[campaign] preloading %s behind the cutscene (%s)" % [scene, "ok" if ok2 else "refused"])


## Before the new map's MapRoot runs: the squad composition it will rebuild (bots, skill, survivors).
static func prepare_state(payload: Dictionary) -> void:
	active = true
	GameState.bot_count = int(payload.get("bot_count", GameState.bot_count))
	GameState.bot_skill = str(payload.get("bot_skill", GameState.bot_skill))
	GameState.character_id = StringName(str(payload.get("character_id", GameState.character_id)))


# ---------------------------------------------------------------- arrival (MapRoot hooks)

## Is the carried payload for this map?
static func arriving(map_id: StringName) -> bool:
	return active and not carry.is_empty() and str(carry.get("to", "")) == String(map_id)


## MapRoot, offline, after _assign_bots(): the same survivors keep the same player ids.
static func on_roster(map: MapRoot) -> void:
	if not arriving(map.map_id) or Net.is_online():
		return
	var chars: Dictionary = carry.get("characters", {})
	if chars.is_empty():
		return
	for pid: Variant in chars.keys():
		if GameState.characters.has(int(pid)) or int(pid) == 1:
			GameState.characters[int(pid)] = StringName(str(chars[pid]))


## MapRoot, after the players, Economy and PerkManager are set up: everyone's kit comes back.
## Every peer restores the player it owns (its local human; the authority also its bots); a teammate's puppet
## gets its inventory from its owner over the usual inventory stream. Scrip and perks are the authority's.
static func on_players_spawned(map: MapRoot) -> void:
	if not arriving(map.map_id):
		_apply_pending_kit(map)
		return
	_arrival = carry.duplicate(true)
	carry = {}
	GameState.input_blocked = false   # the departure froze everyone for the cutscene
	GameState.god_mode = bool(_arrival.get("god_mode", false))
	var players: Dictionary = _arrival.get("players", {})
	for pid: Variant in map.players.keys():
		var p: Player = map.players[pid] as Player
		var d: Dictionary = players.get(int(pid), players.get(str(pid), {}))
		if d.is_empty():
			continue
		if p.is_local or (p.is_bot and Net.is_authority()):
			restore_loadout(p, d.get("inv", {}))
		if Net.is_authority():
			restore_account(int(pid), d)
	if Net.is_authority():
		var stats: Dictionary = _arrival.get("stats", {})
		for k: Variant in stats.keys():
			if k != &"round" and k != "round":
				GameState.stats[StringName(str(k))] = stats[k]
		GameState.credit_elapsed(float(_arrival.get("elapsed", 0.0)))
	ProfileSave.unlock_map(map.map_id)
	print("[campaign] arrived at %s from %s: round %d next, %d players restored" % [map.map_id, str(_arrival.get("from", "?")),
		arrival_round(int(_arrival.get("round", 0))), players.size()])


static func restore_loadout(p: Player, inv: Dictionary) -> void:
	if p.weapons == null or inv.is_empty():
		return
	p.weapons.apply_carry(inv)
	if p.remote_body != null:
		var w: WeaponInstance = p.weapons.current()
		p.remote_body.set_weapon(w.id if w != null else &"")


static func restore_account(pid: int, d: Dictionary) -> void:
	var scrip: int = int(d.get("scrip", Economy.get_scrip(pid)))
	Economy._scrip[pid] = scrip
	GLBus.scrip_changed.emit(pid, scrip, 0)
	var perks: Array = []
	for perk: Variant in d.get("perks", []):
		if not PerkManager.perk_data(StringName(str(perk))).is_empty():
			perks.append(StringName(str(perk)))
	var bonus: int = int(d.get("bonus_slots", 0))
	if bonus > 0:
		PerkManager._bonus_slots[pid] = maxi(bonus, int(PerkManager._bonus_slots.get(pid, 0)))
	PerkManager._owned[pid] = perks
	# a bot's bonus perk is its trait for the whole campaign: it carries over and is never drawn again (T-050)
	var bonus_perk: StringName = StringName(str(d.get("bonus_perk", "")))
	if bonus_perk != &"" and perks.has(bonus_perk):
		PerkManager._bonus_perk[pid] = bonus_perk
	var tiers: Dictionary = {}
	var carried: Dictionary = d.get("perk_tiers", {})
	for pk: Variant in carried.keys():
		if perks.has(StringName(str(pk))) and int(carried[pk]) > 1:
			tiers[str(pk)] = clampi(int(carried[pk]), 2, PerkManager.max_tier())
	PerkManager._tiers[pid] = tiers
	var seals: Dictionary = {}
	for sk: Variant in d.get("perk_sealed", []):
		if perks.has(StringName(str(sk))):
			seals[str(sk)] = true
	PerkManager._sealed[pid] = seals
	GLBus.perks_changed.emit(pid)



## MapRoot.start_rounds (host / solo), after RoundManager.start_game: the round count continues. The first
## round on the new map (round N+1) waits arrival_grace_seconds instead of the usual intro.
static func on_rounds_started(map: MapRoot) -> void:
	if _arrival.is_empty() or str(_arrival.get("to", "")) != String(map.map_id):
		_resume_pending_start(map)
		return
	var left_on: int = int(_arrival.get("round", 0))
	RoundManager.resume_at(left_on, int(_arrival.get("next_special", 0)), int(_arrival.get("next_boss", 0)),
		float(cfg().get("arrival_grace_seconds", 14.0)))
	if map.hud != null:
		map.hud.show_banner(str(cfg().get("arrival_banner", "%s\nRound %d")) % [map.display_name.to_upper(), arrival_round(left_on)], 4.0)
	WorldMemory.after_rounds()
	_arrival = {}


# ---------------------------------------------------------------- begin_at (UPDATE 07)

## A begin_at start on this map: everyone gets the kit (weapons, perks, Scrip) the way a carried arrival would.
static func _apply_pending_kit(map: MapRoot) -> void:
	var ps: Dictionary = pending_start_for(map.map_id)
	if ps.is_empty():
		return
	var kit: Dictionary = ps.get("kit", {})
	if kit.is_empty():
		return
	var inv: Dictionary = kit_to_net(kit, GLData.table("weapons"))
	for pid: Variant in map.players.keys():
		var p: Player = map.players[pid] as Player
		if p == null:
			continue
		if not (inv.get("s", []) as Array).is_empty() and (p.is_local or (p.is_bot and Net.is_authority())):
			restore_loadout(p, inv)
		if Net.is_authority():
			var perks: Array = []
			for perk: Variant in kit.get("perks", []):
				perks.append(String(perk))
			restore_account(int(pid), {"scrip": int(kit.get("scrip", Economy.get_scrip(int(pid)))), "perks": perks, "bonus_slots": 0, "bonus_perk": "", "perk_tiers": {}})
	print("[campaign] begin_at kit applied on %s: %d weapons, %d perks, %d Scrip" % [map.map_id, (inv.get("s", []) as Array).size(), (kit.get("perks", []) as Array).size(), int(kit.get("scrip", 0))])


## A begin_at start past round 1: the round count resumes there (act_start = that round), with the arrival grace.
static func _resume_pending_start(map: MapRoot) -> void:
	var ps: Dictionary = pending_start_for(map.map_id)
	if ps.is_empty():
		return
	var r: int = int(ps.get("round", 1))
	_pending_start = {}
	if r <= 1:
		return
	RoundManager.resume_at(r - 1, 0, 0, float(cfg().get("arrival_grace_seconds", 14.0)))
	if RoundManager.has_act():
		RoundManager.act_start = act_first_round(map.map_id)   # a mid-act start keeps the act's own numbering
	if map.hud != null:
		map.hud.show_banner(str(cfg().get("arrival_banner", "%s\nRound %d")) % [map.display_name.to_upper(), r], 4.0)
	print("[campaign] begin_at %s at round %d (act start %d)" % [map.map_id, r, RoundManager.act_start])
