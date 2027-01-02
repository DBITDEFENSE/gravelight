class_name Cutthroat
extends RefCounted
## T-412 (the owner, 2026-12-10: "add a new Melee type perk that makes melees more effective and have more effects as
## tiers go up"): Cutthroat Kirsch, the knife tonic (perks.json `cutthroat_kirsch`). Its effects are ordinary perk
## effect keys (PerkManager.stat merges the tiers), read here by the knife code (WeaponHolder._tick_melee /
## _melee_strike, BotAim.melee, Zombie.shove, Takedowns via takedown_time_mult):
##   melee_damage_mult      x the knife's damage (every melee weapon)
##   melee_swing_mult       x the swing's length AND its strike moment (the swing keeps its shape, only faster)
##   lunge_range_mult       x the lunge's acquire range (after Heavy's cap)
##   lunge_distance_mult    x the lunge's travel (after Heavy's cap)
##   knife_kill_heal        II: health back on a knife kill
##   knife_kill_boost_mult / knife_kill_boost_s   II: a short run of speed after a knife kill
##   bleed_frac / bleed_s   II: a knife hit that does not kill bleeds the zombie bleed_frac of its full health a
##                          second for bleed_s (x the weapon row's bleed_mult; never a boss)
##   melee_extra_targets    III: the swing's cleave, one more zombie in its arc
##   shove_knockdown        III: the shove / kick puts an ordinary risen on the floor (Zombie.shove)
##   takedown_time_mult     IV: takedowns are quicker (takedowns.json perk_hooks; PerkManager.stat reads it there)
##   execute_frac           IV: a knife hit on a zombie at or under this share of its health kills it (never a boss)
##   terror_radius_m / terror_stagger   IV: a knife kill staggers the dead within the radius (never a boss)
## Online: the swing runs on the swinger's machine (its own perks); a hit on a puppet forwards itself to the host
## (Zombie._puppet_damage), the bleed's ticks too (kind &"bleed": no Scrip per tick, no flinch, no wound), the stagger
## through Zombie.force_stagger's own forward; the shove's knockdown is decided by the host's copy of the shover.

const PERK: StringName = &"cutthroat_kirsch"
## The damage kind of a bleed's ticks (Zombie.take_damage treats it like fire: no Scrip, no flinch, no new wound).
const BLEED_KIND: StringName = &"bleed"
## Seconds between a bleed's ticks.
const BLEED_TICK_S: float = 0.5

## The bleeds running on this machine: {"id": zombie instance id, "by": pid, "w": weapon id, "dps", "left", "tick"}.
static var _bleeds: Array = []
## Events (tests, the dev overlay).
static var stats: Dictionary = {"heals": 0, "boosts": 0, "bleeds": 0, "bleed_ticks": 0, "executes": 0, "terror": 0}


static func fx(pid: int, key: String, default: Variant) -> Variant:
	if pid <= 0:
		return default
	return PerkManager.stat(pid, key, default)


static func damage_mult(pid: int) -> float:
	return maxf(0.0, float(fx(pid, "melee_damage_mult", 1.0)))


static func swing_mult(pid: int) -> float:
	return clampf(float(fx(pid, "melee_swing_mult", 1.0)), 0.3, 2.0)


static func lunge_range_mult(pid: int) -> float:
	return clampf(float(fx(pid, "lunge_range_mult", 1.0)), 0.5, 2.0)


static func lunge_distance_mult(pid: int) -> float:
	return clampf(float(fx(pid, "lunge_distance_mult", 1.0)), 0.5, 2.0)


static func extra_targets(pid: int) -> int:
	return maxi(0, int(fx(pid, "melee_extra_targets", 0)))


static func execute_frac(pid: int) -> float:
	return clampf(float(fx(pid, "execute_frac", 0.0)), 0.0, 0.9)


static func shove_knockdown(pid: int) -> bool:
	return bool(fx(pid, "shove_knockdown", false))


## Is `weapon_id` a melee weapon (weapons.json `melee`)?
static func is_melee(weapon_id: StringName) -> bool:
	return (GLData.table("weapons")["melee"] as Dictionary).has(String(weapon_id))


## Pure: does an execute threshold `frac` finish a body at `hp` of `max_hp`?
static func executes(hp: float, max_hp: float, frac: float, boss: bool) -> bool:
	return frac > 0.0 and not boss and max_hp > 0.0 and hp > 0.0 and hp <= max_hp * frac


## One knife hit's damage on `z` by `pid`: the base x the perk's multiplier; Last Rites' execute makes it enough.
static func strike_damage(pid: int, base: float, z: Zombie) -> float:
	var d: float = base * damage_mult(pid)
	if z != null and is_instance_valid(z) and executes(z.hp, z.max_hp, execute_frac(pid), CloseQuarters.is_boss(z)):
		d = maxf(d, z.hp + 1.0)
		stats["executes"] = int(stats["executes"]) + 1
		PerkManager.note_proc(pid, PERK, &"execute")
	return d


## After a knife hit by `p` on `z` landed (killed: it was the killing blow).
static func on_hit(p: Player, z: Zombie, killed: bool, weapon_id: StringName) -> void:
	if p == null or not is_instance_valid(p) or not PerkManager.has_perk(p.player_id, PERK):
		return
	var pid: int = p.player_id
	if killed:
		var heal: float = float(fx(pid, "knife_kill_heal", 0.0))
		if heal > 0.0 and not p.downed and p.hp > 0.0:
			p.hp = minf(p.max_hp, p.hp + heal)
			stats["heals"] = int(stats["heals"]) + 1
		var bm: float = float(fx(pid, "knife_kill_boost_mult", 1.0))
		var bs: float = float(fx(pid, "knife_kill_boost_s", 0.0))
		if bm > 1.0 and bs > 0.0:
			PerkManager._boost(pid, bm, bs)
			stats["boosts"] = int(stats["boosts"]) + 1
		if z != null and is_instance_valid(z):
			terror(pid, z.global_position, z)
		PerkManager.note_proc(pid, PERK, &"knife_kill")
	elif z != null and is_instance_valid(z) and z.is_active() and not CloseQuarters.is_boss(z):
		var frac: float = float(fx(pid, "bleed_frac", 0.0))
		var secs: float = float(fx(pid, "bleed_s", 0.0))
		if frac > 0.0 and secs > 0.0:
			var md: Dictionary = (GLData.table("weapons")["melee"] as Dictionary).get(String(weapon_id), {})
			bleed(z, pid, weapon_id, z.max_hp * frac * float(md.get("bleed_mult", 1.0)), secs)


## Last Rites: the dead within terror_radius_m of a gory knife kill at `at` reel (force_stagger; never a boss).
## Returns how many were staggered. `among`: the bodies to look at (tests; else the director's active ones).
static func terror(pid: int, at: Vector3, except: Node = null, among: Array = []) -> int:
	var r: float = float(fx(pid, "terror_radius_m", 0.0))
	if r <= 0.0 or not bool(fx(pid, "terror_stagger", false)):
		return 0
	var zs: Array = among
	if zs.is_empty():
		var tree: SceneTree = Engine.get_main_loop() as SceneTree
		var dir: ZombieDirector = tree.get_first_node_in_group(&"director") as ZombieDirector if tree != null else null
		if dir == null:
			return 0
		zs = dir.active_zombies()
	var n: int = 0
	for zv: Variant in zs:
		var z: Zombie = (zv if is_instance_valid(zv) else null) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active() or z == except or CloseQuarters.is_boss(z) or z.global_position.distance_to(at) > r:
			continue
		z.force_stagger()
		n += 1
	if n > 0:
		stats["terror"] = int(stats["terror"]) + n
		PerkManager.note_proc(pid, PERK, &"terror")
	return n


## Bloodletting: `z` bleeds `dps` a second for `seconds` (a new cut on a bleeding body restarts it, the stronger kept).
static func bleed(z: Zombie, pid: int, weapon_id: StringName, dps: float, seconds: float) -> void:
	if z == null or dps <= 0.0 or seconds <= 0.0:
		return
	var id: int = z.get_instance_id()
	for b: Dictionary in _bleeds:
		if int(b["id"]) == id:
			b["dps"] = maxf(float(b["dps"]), dps)
			b["left"] = maxf(float(b["left"]), seconds)
			b["by"] = pid
			return
	_bleeds.append({"id": id, "by": pid, "w": weapon_id, "dps": dps, "left": seconds, "tick": BLEED_TICK_S})
	stats["bleeds"] = int(stats["bleeds"]) + 1


static func bleeding(z: Zombie) -> bool:
	if z == null:
		return false
	var id: int = z.get_instance_id()
	for b: Dictionary in _bleeds:
		if int(b["id"]) == id:
			return true
	return false


## PerkManager._process: the bleeds' ticks (every BLEED_TICK_S, frame-rate independent).
static func tick(delta: float) -> void:
	if _bleeds.is_empty():
		return
	var i: int = 0
	while i < _bleeds.size():
		var b: Dictionary = _bleeds[i]
		var z: Zombie = instance_from_id(int(b["id"])) as Zombie
		if z == null or not is_instance_valid(z) or not z.is_active() or z.state == Zombie.State.DEAD:
			_bleeds.remove_at(i)
			continue
		b["tick"] = float(b["tick"]) - delta
		while float(b["tick"]) <= 0.0 and float(b["left"]) > 0.0 and z.is_active():
			var step: float = minf(BLEED_TICK_S, float(b["left"]))
			b["tick"] = float(b["tick"]) + BLEED_TICK_S
			b["left"] = float(b["left"]) - step
			stats["bleed_ticks"] = int(stats["bleed_ticks"]) + 1
			z.take_damage(float(b["dps"]) * step, &"torso", StringName(str(b["w"])), int(b["by"]), BLEED_KIND)
			if GoreFx.enabled() and Effects.impact_fx != null and z.is_active():
				Effects.impact_fx.blood_drops(z.global_position + Vector3.UP * 1.0, Vector3.DOWN, 3)
		if float(b["left"]) <= 0.0 or not z.is_active():
			_bleeds.remove_at(i)
			continue
		i += 1


## A new match: nothing bleeds.
static func reset() -> void:
	_bleeds.clear()
	for k: String in stats.keys():
		stats[k] = 0
