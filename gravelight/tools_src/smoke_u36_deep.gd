extends Node
## Stage the squad at each landing. Exercise the actual Use, purchases, carries and pathfinding.
const Bell := preload("res://gravelight/world/deep_bell.gd")
const Claim := preload("res://gravelight/world/bell_claim.gd")
const MAP := "res://gravelight/maps/map00_crossroads/map00.tscn"
const Facing := preload("res://gravelight/tools_src/interactable_facing.gd")
var fails := 0
var map: MapRoot
var deep: Node

func _ready() -> void:
	ProfileSave.path = "user://_qa_u36.json"
	ProfileSave.profile = ProfileSave.new_profile()
	run.call_deferred()

func check(ok: bool,desc: String) -> void:
	if not ok:
		fails += 1
	print("[deep] ",desc," ", "PASS" if ok else "FAIL")


## The normal Fernflug sweep reads saved scenes. The mine and its interaction
## volumes are built at runtime, so run its geometry checks here as well.
func check_facing() -> void:
	var geo := Facing.index_geometry(map)
	var count := 0
	var boards := 0
	for n: Node in map.find_children("*", "Node3D", true, false):
		if not n is Interactable:
			continue
		var chalk := n is WallBuy and n.get_parent().name == &"WallBuys"
		if not chalk and not deep.is_ancestor_of(n) and n.global_position.y > -8.0:
			continue
		if chalk:
			boards += 1
			var behind: Vector3 = n.global_basis.z
			var centre: Vector3 = n.global_position
			var space := map.get_world_3d().direct_space_state
			var back := space.intersect_ray(PhysicsRayQueryParameters3D.create(centre, centre + behind * 0.12, 1))
			var front := space.intersect_ray(PhysicsRayQueryParameters3D.create(centre, centre - behind * 1.16, 1))
			check(not back.is_empty() and front.is_empty(), "wall and approach " + str(n.name))
		var path := str(map.get_path_to(n))
		var rule := Facing.rule_for(n)
		rule.isize = n.interact_size
		rule.ioff = n.interact_offset
		var row := Facing.check_one(geo, {"name": str(n.name), "path": path, "xf": n.global_transform, "rule": rule})
		check(row.verdict == "OK", "facing %s (%s)" % [path, row.verdict])
		count += 1
	check(count >= 30, "includes generated landings, prompts and mine pickups")
	check(boards >= 7, "both smugglers' runs, the store, two drifts, the rail gallery and the control hut")

func check_drift(x: float, north: float, south: float, label: String) -> void:
	# Check both room mouths as well as the run itself. Ignore the low
	# duckboards. A centre-line path alone would miss a pinched seam.
	var space := map.get_world_3d().direct_space_state
	var probe := PhysicsShapeQueryParameters3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3.98,1.76,south-north+0.55)
	probe.shape = box
	probe.collision_mask = 1
	probe.transform = Transform3D(Basis(),Vector3(x,-8.98,(north+south)/2))
	check(space.intersect_shape(probe,1).is_empty(),label+" four metres clear, including both mouths")
	var nav := map.get_world_3d().navigation_map
	for side: float in [-1.95,1.95]:
		var a := Vector3(x+side,-10,north+1.1)
		var b := Vector3(x+side,-10,south-1.1)
		var path := NavigationServer3D.map_get_path(nav,a,b,true,1)
		var clear := path.size() >= 2 and path[0].distance_to(a)<0.02 and path[-1].distance_to(b)<0.02
		for pt: Vector3 in path:
			clear = clear and absf(pt.x-a.x)<0.02
		check(clear,"%s straight navigation at x=%.2f" % [label,a.x])

func run() -> void:
	Campaign.reset()
	GameState.bot_count = 1
	map = (load(MAP) as PackedScene).instantiate()
	get_tree().root.add_child(map)
	NavigationServer3D.map_force_update(map.get_world_3d().navigation_map)
	for i in 15:
		await get_tree().physics_frame
	GameState.god_mode = true
	RoundManager.stop()
	deep = map.get_node("TheDeep")
	if "--ritual-only" in OS.get_cmdline_user_args():
		for id in [&"GALLERIES", &"WORKINGS", &"BOTTOM"]:
			GameState.open_zone(id)
		await ritual()
		print("RESULT smoke_u36_deep ritual ", "PASS" if fails == 0 else "FAIL %s" % fails)
		get_tree().quit(0 if fails == 0 else 1)
		return
	check_facing()
	check_drift(18,-42,6,"Salt Drift")
	check_drift(10,22,38,"Well Drift")
	var piles := get_tree().get_nodes_in_group(&"dig_spots")
	check(piles.size() == 9, "nine dig spots")
	var pile: Node = piles[0]
	var before_dig: Vector3 = map.player.global_position
	map.player.global_position = pile.global_position
	check("Mole Rat Rum" in pile.get_prompt(map.player), "dig prompt names perk")
	PerkManager.grant(1, &"mole_rat_rum")
	check("supplies" in pile.get_prompt(map.player), "dig prompt explains reward")
	var old_cfg: Dictionary = pile.cfg
	pile.cfg = {"weights": {"grenade": 1.0}}
	map.player.weapons.grenades = map.player.weapons.grenade_max()
	pile.interact(map.player)
	check("200 Scrip" in deep.toast.text and "Empty" in pile.get_prompt(map.player), "full pouch pays coins and reports empty pile")
	var gun: WeaponInstance = map.player.weapons.current()
	gun.reserve -= 1
	check("refilled" in pile.give(map.player, "ammo") and gun.is_full(), "ammo result names weapon")
	var wallet := Economy.get_scrip(1)
	check("coins" in pile.give(map.player, "ammo") and Economy.get_scrip(1) > wallet,
		"full weapon pays a real coin reward instead of wasting the dig")
	map.player.weapons.grenades = 0
	check("frag" in pile.give(map.player, "grenade"), "grenade result")
	pile.cfg = old_cfg
	deep._on_round_started(3, false)
	check(pile.can_interact(map.player), "regrowth")
	map.player.global_position = before_dig
	Economy.grant_raw(1,18000)
	GameState.open_zone(&"KRYPTA")
	check(not deep.permitted("ossuary"),"the tunnel cannot authorize the new exit")
	deep.gate.open()
	check(deep.permitted("ossuary"),"gate open")
	var rid := map.get_world_3d().navigation_map
	var route := NavigationServer3D.map_get_path(rid,Vector3(10,-10,42),Vector3(26,-10,-46),true)
	check(route.size()>1 and route[-1].distance_to(Vector3(26,-10,-46))<1,"well to ossuary")
	map.player.weapons.grenades = 0
	for key in ["arch","winze"]:
		var wall: Node = deep.walls[key]
		map.player.global_position = wall.crate.global_position
		var before := Economy.get_scrip(1)
		wall.crate.interact(map.player)
		check(Economy.get_scrip(1)<before and wall.opened and deep.available(key),"charge "+key)
	check(map.player.weapons.grenades==0,"both seals without frags")
	for path in ["well","ossuary","arch"]:
		await ride(path+"_down")
		await ride("lift_down")
		await ride("winze_down")
		await ride("winze_up")
		await ride("lift_up")
		await ride(path+"_up")
	await ritual()
	# Losing the carry on down must leave a reachable body on a landing.
	var shaft: LadderClimb = deep.paths["well_down"]
	var p := map.player
	p.global_position = shaft.global_position
	p.velocity = Vector3.ZERO
	shaft.interact(p)
	var start := p.global_position
	for i in int(shaft.ride_seconds(start.y) * 0.7 * Engine.physics_ticks_per_second):
		await get_tree().physics_frame
	check(p.carry == shaft and p.global_position.y < start.y - 1.0, "in shaft")
	p.downed = true
	p.end_carry(shaft)
	for i in 3:
		await get_tree().physics_frame
	check(p.global_position.distance_to(shaft.to_pos) < 0.5 and not shaft.is_climbing(p), "downed player on nearest landing")
	print("RESULT smoke_u36_deep ", "PASS" if fails==0 else "FAIL %s" % fails)
	get_tree().quit(0 if fails==0 else 1)

func ride(key: String) -> void:
	var passage: LadderClimb = deep.paths[key]
	for p: Player in map.players.values():
		p.global_position = passage.global_position+Vector3.RIGHT*0.33*p.player_id
		p.velocity = Vector3.ZERO
	passage.interact(map.player)
	check(map.player.carry == passage,key+" entered")
	var shaft_id := key.get_slice("_", 0)
	var covered: bool = deep.gen.hatches.has(shaft_id)
	var seen_open := false
	for i in 540:
		await get_tree().physics_frame
		if covered and map.player.carry == passage and not deep.gen.hatches[shaft_id].visible and deep.riding_route == shaft_id:
			seen_open = true
		if i>12 and map.player.carry == null and map.players[2].carry == null:
			break
	if covered:
		check(seen_open, key+" open hatch without blackout")
		for i in 14:
			await get_tree().physics_frame
		check(deep.gen.hatches[shaft_id].visible, key+" cover restored")
	for p: Player in map.players.values():
		check(absf(p.global_position.y-passage.to_pos.y)<0.6,key+" player "+str(p.player_id))


func fight(station: Bell) -> void:
	var p := map.player
	var before := map.director.living_count()
	station.interact(p)
	if not is_instance_valid(station.encounter):
		print("[deep] failed guardian at ", p.global_position, " use ", station.can_interact(p), " distance ", station.global_position.distance_to(p.global_position), " zones ", GameState.open_zones)
		check(false, "spawned " + station.name)
		return
	var guard := station.encounter.actor
	var index := station.stage
	var cfg := Bell.Guardian.spec(index)
	check(Bell.Guardian.current() == index and guard.is_active() and guard.enemy_id == StringName(cfg.kind), "live " + str(cfg.name))
	check(map.director.living_count() == before + 1, "guardian counts exactly once")
	check(absf(guard.global_position.y - p.global_position.y) < 0.5 and guard.global_position.distance_to(p.global_position) > 2.0, "same floor and safe distance")
	check(not station.can_interact(p) and not deep.bells[2].can_interact(p), "cannot claim or toll during duel")
	station.interact(p)
	check(station.encounter.actor == guard and map.director.living_count() == before + 1, "no duplicate on simultaneous use")
	GLBus.enemy_killed_at.emit(guard.enemy_id, guard.global_position + Vector3.RIGHT, 0)
	check(not guard.visible and station.encounter.intro_left > 0.0,"sound precedes appearance")
	guard.take_damage(guard.hp * 0.2, &"torso", &"thompson", 1)
	check(guard.hp == guard.max_hp,"arrival protected")
	for i in ceili(float(Bell.Guardian.rules().bells[index].intro_s)*Engine.physics_ticks_per_second)+5:
		await get_tree().physics_frame
	check(guard.visible and station.encounter.combat != null, "live actor and encounter")
	guard.take_damage(guard.hp * 0.2, &"torso", &"thompson", 1)
	for i in 20:
		await get_tree().physics_frame
	check(not GameState.has_flag(Bell.Guardian.CLEARED[index]) and cfg.name in Bell.task(1), "no credit for another enemy")
	check(int(GameState.flags.get(Bell.Guardian.HEALTH, 100)) < 100, "health feedback on quest line")
	if index == 2:
		check(station.encounter.combat.weak_limb == &"torso" and cfg.combat.phases.size() == 3, "three stages and exposed Last Toll clapper")
		check(p.weapons.find_weapon_base(&"totenglocke") == null, "no reward until final guardian is defeated")
	guard.take_damage(guard.max_hp * 10, &"torso", &"thompson", 1)
	for i in 3:
		await get_tree().physics_frame
	check(GameState.has_flag(Bell.Guardian.CLEARED[index]) and Bell.Guardian.current() < 0, "cleared " + station.name)
	check(not guard.is_active(), "real kill removed guardian")


func ritual() -> void:
	var p := map.player
	var chapel: Bell = deep.bells[0]
	var siding: Bell = deep.bells[1]
	var altar: Bell = deep.bells[2]
	var pump: Interactable = deep.get_node("deep_light")
	check(not altar.can_interact(p) and not siding.can_interact(p), "no sequence skip")
	chapel.interact(p)
	check(not GameState.has_flag(&"deep_bell_chapel"), "no distant activation")
	for station: Interactable in [chapel,pump,siding]:
		p.global_position = station.global_position + station.global_basis.z * 1.15
		p.velocity = Vector3.ZERO
		for i in 12:
			await get_tree().physics_frame
		check(station.can_interact(p), "ready " + station.name)
		if station == chapel:
			chapel.interact(p)
			if is_instance_valid(chapel.encounter):
				chapel.encounter.actor.kill_silently()
				for i in 4:
					await get_tree().physics_frame
				check(chapel.can_interact(p) and not GameState.has_flag(Bell.CHAPEL), "silent removal does not count")
			chapel.interact(p)
			if is_instance_valid(chapel.encounter):
				var lost: Zombie = chapel.encounter.actor
				map.director.on_zombie_returned(lost)
				for i in 3:
					await get_tree().physics_frame
				check(chapel.can_interact(p) and not GameState.has_flag(Bell.CHAPEL), "lost guardian reopens toll without progress")
		if station is Bell:
			await fight(station)
		else:
			station.interact(p)
		check(not station.can_interact(p), "used " + station.name)
	GameState.set_flag(&"deep_light", false)
	var old_echoes := Bell.echoes()
	GLBus.enemy_killed_at.emit(&"walker", Vector3.ZERO, 1)
	check(Bell.echoes() == old_echoes, "surface kills excluded")
	GameState.set_flag(&"deep_cache")
	check(altar.can_interact(p), "cache bypass after power trip")
	GameState.set_flag(&"deep_cache", false)
	for i in range(old_echoes, Bell.GOAL):
		check(not altar.can_interact(p), "echo gate %d" % i)
		GLBus.enemy_killed_at.emit(&"walker", p.global_position, 1)
	check(altar.can_interact(p), "all echoes")
	p.global_position = altar.global_position + Vector3.BACK * 1.3
	p.velocity = Vector3.ZERO
	for i in 12:
		await get_tree().physics_frame
	check(altar.visible and deep.quest_hint.visible, "visible reward and objective")
	await fight(altar)
	check(GameState.has_flag(Bell.BOTTOM) and altar.can_interact(p) and Claim.owner() == 0, "final fight opens a separate claim")
	altar.interact(p)
	check(p.weapons.find_weapon_base(&"totenglocke") != null, "won Totenglocke")
	var other: Player = map.players[2]
	other.global_position = p.global_position + Vector3.RIGHT
	check(not altar.can_interact(other), "teammate bot cannot claim")
	other.is_bot = false
	altar.interact(other)
	check(not altar.can_interact(p) and Claim.owner() == p.player_id and other.weapons.find_weapon_base(&"totenglocke") == null, "second human cannot take reward")
	p.weapons.remove_current()
	check(altar.can_interact(p) and not altar.can_interact(other), "owner alone may reclaim")
	altar.interact(p)
	check(p.weapons.find_weapon_base(&"totenglocke") != null and Claim.owner() == p.player_id, "reclaim after loss")
	other.is_bot = true
