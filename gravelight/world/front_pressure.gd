extends RefCounted
## Host only. Count real walkers at each decision. A revived player, a drop
## or an arriving train changes the next spawn without a second round ledger.
const Regions := preload("res://gravelight/world/front_stream.gd")
const World := preload("res://gravelight/world/front_world.gd")
var cursor := 0
var anchor := Vector3.INF
var target := -1
var excess := [false,false,false]
var quiet := [0.0,0.0,0.0]
var timer := 0.0

static func quotas(weights: Array, seats: int, first: int) -> Array[int]:
	var total := 0
	var result: Array[int] = []
	var remainders: Array[int] = []
	for n: int in weights:
		total += n
	var rest := seats
	for n: int in weights:
		var taken := floori(float(seats*n)/maxi(1,total))
		result.append(taken)
		rest -= taken
		remainders.append(seats*n % maxi(1,total))
	if total == 0:
		return result
	for j in rest:
		var best := first % weights.size()
		for i in weights.size():
			var k := (first+i) % weights.size()
			if remainders[k] > remainders[best]:
				best = k
		result[best] += 1
		remainders[best] = -1
	return result

func choose(players: Array[Player], walkers: Array[Zombie], links: Dictionary, reserve: int) -> Array:
	# T-565: one tally per region the world has (three with the Inn and Kaltenbrunn, five with the harbour).
	var size := World.regions(links)
	var people := []
	var living := []
	var points := []
	for i in size:
		people.append(0)
		living.append(0)
		points.append([])
	while excess.size() < size:
		excess.append(false)
		quiet.append(0.0)
	var count := reserve
	for p: Player in players:
		if p.carry is JetFlight or p.carry is Parachute or GameState.front_passenger(p.player_id):
			continue
		var d := Regions.district(p.global_position,links)
		people[d] += 1
		points[d].append(p.global_position)
	for z: Zombie in walkers:
		if is_instance_valid(z) and z.is_active() and not z.is_queued_for_deletion():
			living[Regions.district(z.global_position,links)] += 1
			count += 1
	var need := quotas(people,count,cursor)
	var best := 0
	target = -1
	anchor = Vector3.INF
	for i in people.size():
		var k := (cursor+i) % people.size()
		var gap := need[k]-int(living[k])
		excess[k] = gap < 0
		if gap > best:
			best = gap
			target = k
	if target >= 0:
		anchor = points[target][cursor%points[target].size()]
	if reserve > 0:
		cursor += 1
	return people

func serves(at: Vector3, links: Dictionary) -> bool:
	return target < 0 or Regions.district(at,links) == target

func tick(dir: ZombieDirector, dt: float, pool: Array[Zombie], links: Dictionary) -> void:
	timer -= dt
	if timer > 0:
		return
	var cfg: Dictionary = links.horde
	timer = float(cfg.redistribute_s)
	var actors := dir._alive_players()
	var people := choose(actors,pool,links,0)
	for i in people.size():
		quiet[i] = quiet[i]+timer if excess[i] and target >= 0 else 0.0
	if target < 0:
		return
	var positions := _positions(actors)
	for z: Zombie in pool:
		if not is_instance_valid(z) or not z.is_active() or z.state != Zombie.State.CHASE or z.is_queued_for_deletion() or z.is_turned():
			continue
		var origin := Regions.district(z.global_position,links)
		if not excess[origin] or quiet[origin] < float(cfg.empty_s):
			continue
		if not ZombieDirector.far_from_all(z.global_position,positions,float(cfg.min_hidden_m)) or z._active_lure() != null:
			continue
		if dir._spawn_seen(z.global_position,actors):
			continue
		var spot := preload("res://gravelight/enemies/near_spawn.gd").find(dir, float(cfg.near_m), float(cfg.far_m),0.4,1.8,true,false,anchor)
		if spot.is_finite() and serves(spot,links) and not dir._spawn_seen(spot,actors):
			z.recover_at(spot)
		return

static func _positions(actors: Array[Player]) -> Array[Vector3]:
	var out: Array[Vector3] = []
	for p: Player in actors:
		out.append(p.global_position)
	return out
