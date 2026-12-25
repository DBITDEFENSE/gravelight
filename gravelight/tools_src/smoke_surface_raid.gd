extends "res://gravelight/tools_src/smoke_far_battles.gd"
## -- medium raid [--normal] for a real bot squad. Use --fixed-fps 60 headless.
var service: Train
var peak := 0
var samples: Array[float] = []
var prev_us := 0
var snap := false
var frames := {}
var riders_peak := 0
var before_round := 0
var moved := false

func _ready() -> void:
	super._ready()
	GameState.bot_ai_mode = "off"
	GameState.bot_count = 0 if "--watch" in args else 3

func _ride(train: Train, legs: int, destination: int) -> void:
	if legs > 1 and "--rope-only" in args:
		return
	GameState.god_mode = false
	RoundManager.current_round = 4 if "--normal" in args else 15
	service = train
	before_round = RoundManager.remaining()
	riders_peak = 0
	for i in (map.squad.brains.size() if map.squad != null else 0):
		var bot: Player = map.squad.brains[i].player
		bot.global_position = train.platforms[0] + Vector3((i - 1) * 1.05,.08,.58)
		bot.velocity = Vector3.ZERO
	peak = 0
	samples.clear()
	snap = false
	await super._ride(train,legs,destination)
	var party := train.raid
	Input.action_release("move_forward")
	if riders_peak != GameState.bot_count + 1 or RoundManager.remaining() != before_round:
		print("[raid] FAIL party or round count ",riders_peak," / ",RoundManager.remaining()," vs ",before_round)
		failed = true
	if legs == 3 and "--normal" in args and not moved:
		print("[raid] FAIL did not cross gangway")
		failed = true
	if "--watch" in args:
		var expected := ["cling","climb","roof","drop","window","door","aisle"]
		if legs == 1:
			expected.append_array(["from_tower","from_roof","from_cliff"])
		for phase in expected:
			if not party.phases.has(phase):
				print("[raid] FAIL missing ",phase)
				failed = true
	print("[raid] ",train.name," reached=",party.boarded," phases=",party.phases," budget=",party.budget," peak=",peak)
	var repelled: bool = "--normal" in args and party.phases.has("leap") and party.budget.remaining < party.rules.point_cap
	if (party.boarded == 0 and not repelled) or party.departures != legs or party.budget.damage < 0 or party.budget.remaining < 0 or not party.slots.is_empty():
		failed = true
	for p: Player in map.players.values():
		if not p.is_alive() or p.downed:
			failed = true
	if not samples.is_empty():
		samples.sort()
		print("[raid] peak samples=%d median=%.2f p95=%.2f" % [samples.size(),samples[samples.size()/2],samples[int(samples.size()*.95)]])
	service = null

func _process(_delta: float) -> void:
	var now := Time.get_ticks_usec()
	if is_instance_valid(service) and service.state == &"ride":
		riders_peak = maxi(riders_peak,service.aboard())
		if "--normal" in args and service.name == &"FrontExpress" and service.dock == 0 and not moved:
			var seat := service.riders.find(map.player.player_id)
			var id := service.car_of(seat)
			var car: Node3D = service.art.cars[id]
			var target: Node3D = service.art.cars[1-id]
			var dir := target.global_position - map.player.global_position
			map.player.rotation.y = atan2(-dir.x,-dir.z)
			Input.action_press("move_forward")
			if service._walking.get(map.player.player_id,{}).get("car",id) != id:
				moved = true
				Input.action_release("move_forward")
		var n := service.raid.slots.size()
		if n > peak:
			samples.clear()
			peak = n
		if n == peak and n > 0:
			samples.append((now-prev_us)*.001)
		if "film" in args and DisplayServer.get_name() != "headless":
			_record()
		if not snap and DisplayServer.get_name() != "headless" and args.size() > 1:
			for row: Dictionary in service.raid.slots:
				if row.phase == "cling" and row.age > 0.25:
					snap = true
					var name_ := str(service.name)
					var p := map.player
					var v: Vector3 = row.actor.global_position - p.global_position
					p.rotation.y = atan2(-v.x,-v.z)
					p.set_look_pitch(-.18)
					await RenderingServer.frame_post_draw
					get_viewport().get_texture().get_image().save_png("res://.smoke_logs/u48/%s-%s.png"%[args[1],name_])
					break
	prev_us = now

## Capture only the occupied part of each ride in the film run. The live
## Medium benchmark runs without these readbacks.
func _record() -> void:
	var camera := get_viewport().get_camera_3d()
	var key := str(service.name) + str(service.dock)
	var index := int(frames.get(key,0))
	if index >= 90 or camera == null:
		return
	var target: Zombie
	for row: Dictionary in service.raid.slots:
		if row.phase in ["leap","cling","door","window","roof","aisle"] and row.actor.is_active():
			target = row.actor
			break
	if target == null and index == 0:
		return
	if target != null:
		var v := target.global_position + Vector3.UP * 1.3 - camera.global_position
		if v.length() > .3:
			map.player.rotation.y = atan2(-v.x,-v.z)
			map.player.set_look_pitch(asin(v.normalized().y))
	frames[key] = index+1
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_jpg("res://.smoke_logs/u48/reel/%s-%03d.jpg"%[key,index],.93)
