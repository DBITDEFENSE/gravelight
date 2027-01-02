class_name HitchWarm
extends RefCounted
## T-385 (UPDATE 28 item 1): the one-off hitches found by gravelight/tools_src/hitch_probe.gd, paid at map load (the
## map's first frame, behind the loading screen's cut, with RenderWarm) instead of in the middle of a fight.
## `on` is the switch for the before / after from one build (hitch_probe --ab=t385_off, or the environment variable
## CZ_T385_OFF=1).
##
## - The squad feed's player cards. The first feed line about a survivor (down, revived, a door they opened) composed
##   that survivor's small Player Card in the frame of the event: 15 to 24 ms each (PlayerCard.compose: the art
##   loaded and scaled, the glyphs copied), once per survivor per match. That was the "survivor getting back up"
##   hitch (the revive's line names the reviver), and the same one on a bot's first down and first door. Now every
##   survivor with a card has it composed at load.
## - The far country's long jobs. On a map the jet flies over, FlightView prepares the far country a few ms a frame
##   from 3 s after load, but two of its jobs are one call each: the ridge skirts (17 ms) and the clouds' noise images
##   (26 ms) were 17 and 29 ms frames ~5 s into Map 0. They are made here (FarCountry.prepare_long_jobs).

## - A squad bot's first shot's visuals. The software-rendered bench (tools/gpu_bench.sh --wsl) counted pipelines
##   compiled while drawing in the frames just after the first bot shot (3 at once, then 1 and 1): the remote body's
##   muzzle flash and the tracer are first drawn there. Both are drawn for RenderWarm's frames at load (the flash mesh
##   and both tracer looks, sub-pixel in front of the camera).

## - T-599: the mystery crate's guns. A roll floats about eighteen guns, each made and first drawn in the frame it
##   came up (12 to 19 frames over 16.7 ms in a run's first roll, the worst 182 to 289 ms). MysteryCrate.warm_map
##   makes and draws them here, with the crate's own effects (its own switch: MysteryCrate.warm_on).

static var on: bool = OS.get_environment("CZ_T385_OFF") == ""
## What the last map's warm-up did and cost (hitch_probe prints it): {"cards": n, "cards_ms": ms}.
static var last_stats: Dictionary = {}


## The map-load warm-up (RenderWarm._ready calls it, after the players and the squad are in).
static func run(map_root: Node, warm: Node = null) -> void:
	last_stats = {}
	if not on:
		return
	if warm is RenderWarm:
		last_stats["draws"] = warm_draws(warm as RenderWarm)
		last_stats["pool_draws"] = warm_pools(map_root, warm as RenderWarm)
		if map_root != null:
			if map_root.is_inside_tree():
				var spans := {}
				for node in map_root.get_tree().get_nodes_in_group(&"barricades"):
					if node is Barricade and map_root.is_ancestor_of(node):
						spans[node.plank_length()] = true
				var start := Time.get_ticks_usec()
				for length: float in spans:
					ReactiveFx.warm_planks(warm, length)
				last_stats["board_lengths"] = spans.size()
				last_stats["board_ms"] = snappedf((Time.get_ticks_usec() - start) / 1000.0, 0.1)
				# T-599: the crate's guns, which a roll showed for the first time in the middle of itself
				last_stats["crate_models"] = MysteryCrate.warm_map(map_root, warm as RenderWarm)
				last_stats["crate_ms"] = float(MysteryCrate.warm_stats.get("ms", 0.0))
			var sky := map_root.get_node_or_null(^"MapAmbience") as MapAmbience
			if sky != null:
				var begin := Time.get_ticks_usec()
				last_stats["aircraft"] = sky.warm_flights(warm as RenderWarm)
				last_stats["aircraft_ms"] = snappedf((Time.get_ticks_usec() - begin) / 1000.0, 0.1)
		if map_root != null and map_root.has_node("LaunchDesk"):
			var tune: Dictionary = GLData.load_json("res://data/gravelight/crossroads.json").render
			FirePatch.prepare(map_root, warm, int(tune.fire_pool))
			preload("res://gravelight/world/rocket/impact_ground.gd").warm(warm)
	var t0: int = Time.get_ticks_usec()
	var n: int = warm_cards()
	last_stats["cards"] = n
	last_stats["cards_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	# First use of a cast portrait loads the GLB, textures and the baked
	# geometry. Keep the compatibility renderer's smaller lazy working set.
	if map_root != null and GameState.map_id == &"map00_crossroads" and not GLSettings.is_compat():
		t0 = Time.get_ticks_usec()
		last_stats["cast_slices"] = Zombie.FITTED.warm_opening(ZombieDirector.opening_variants())
		last_stats["cast_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
	# T-638: the caps, helmets and lamps those kits wear. Each was built for the first body that wore it, 4 to 20 ms in
	# the middle of a round.
	if map_root != null and not GLSettings.is_compat():
		t0 = Time.get_ticks_usec()
		last_stats["gear"] = warm_gear(ZombieDirector.opening_variants())
		last_stats["gear_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)
		if warm != null:
			last_stats["comic"] = ComicPages.warm(map_root, warm)
	if (GLData.table("jet").get("maps", []) as Array).has(String(GameState.map_id)):
		t0 = Time.get_ticks_usec()
		FarCountry.prepare_long_jobs()
		last_stats["far_ms"] = snappedf((Time.get_ticks_usec() - t0) / 1000.0, 0.1)


## Composes the squad feed's small card of every survivor in the match that has one (CoopHud.has_card: the local
## player and the bots offline, the roster online). Returns how many were asked for (a cached card costs nothing).
static func warm_cards() -> int:
	var pids: Array = GameState.player_ids.duplicate()
	if Net.is_online():
		for k: Variant in Net.roster.keys():
			if not pids.has(int(k)):
				pids.append(int(k))
	var n: int = 0
	for pid: Variant in pids:
		if CoopHud.has_card(int(pid)):
			PlayerCard.for_pid(int(pid), PlayerCard.Size.SMALL, 0.0)
			n += 1
	return n



## The pieces of gear the kits in `variants` can roll, built once (ZombieBody keeps them). Returns how many.
static func warm_gear(variants: Dictionary) -> int:
	var rows: Dictionary = GLData.table("anim")["kits"]
	var done: Dictionary = {}
	for kit: String in variants:
		if not rows.has(kit) or float(variants[kit]) <= 0.0:
			continue
		var share: float = float((rows[kit] as Dictionary).get("female", 0.0))
		for list: String in ["gear", "gear_one_of"]:
			for piece: String in (rows[kit] as Dictionary).get(list, {}):
				for female: bool in [false, true]:
					if (female and share > 0.0) or (not female and share < 1.0):
						ZombieBody.zombie_gear_mesh(piece, female)
						done[[piece, female]] = true
	return done.size()


## A pool with zero visible instances no longer warms its draw pipeline by accident.
## Draw one temporary sub-pixel instance per layout during the normal map warm-up.
static func warm_pools(map_root: Node, warm: RenderWarm) -> int:
	var count: int = 0
	if Effects.gore != null and Effects.gore._mm != null:
		_warm_multimesh(warm, Effects.gore._mm)
		count += 1
	if map_root != null:
		var snow: SnowFootprints = map_root.get_node_or_null("SnowFootprints") as SnowFootprints
		if snow != null and snow._mm != null:
			_warm_multimesh(warm, snow._mm, snow._mat)
			count += 1
	if Effects.casings != null:
		var seen: Dictionary = {}
		for family: Dictionary in Effects.casings._fams:
			var kind: String = str(family["kind"])
			if seen.has(kind):
				continue
			seen[kind] = true
			_warm_multimesh(warm, family["mm"])
			count += 1
	return count


static func _warm_multimesh(warm: RenderWarm, source: MultiMesh, material: Material = null) -> void:
	var sample: MultiMesh = MultiMesh.new()
	sample.transform_format = MultiMesh.TRANSFORM_3D
	sample.use_custom_data = source.use_custom_data
	sample.mesh = source.mesh
	sample.instance_count = 1
	sample.set_instance_transform(0, Transform3D.IDENTITY)
	if sample.use_custom_data:
		sample.set_instance_custom_data(0, Color(-1000.0, 1, 0, 0))
	var view: MultiMeshInstance3D = MultiMeshInstance3D.new()
	view.multimesh = sample
	view.material_override = material
	view.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	view.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	view.scale = Vector3.ONE * RenderWarm.SCALE
	warm.add_child(view)


## The first bot shot's visuals, drawn with RenderWarm for its frames. Returns how many were added.
static func warm_draws(w: RenderWarm) -> int:
	var n: int = 0
	w.add_mesh(WeaponModels.muzzle_flash_mesh())   # the remote body's flash (its material is in the mesh)
	n += 1
	var fx: Node = Effects
	var tracers: Array = fx.get("_tracers")
	var mats: Dictionary = fx.get("_tracer_mats")
	if not tracers.is_empty() and (tracers[0] as Node).get_child_count() >= 2:
		var core: MeshInstance3D = (tracers[0] as Node).get_child(0) as MeshInstance3D
		var glow: MeshInstance3D = (tracers[0] as Node).get_child(1) as MeshInstance3D
		for look: StringName in mats.keys():
			var pair: Array = mats[look]
			w.add_mesh(core.mesh, pair[0])
			w.add_mesh(glow.mesh, pair[1])
			n += 2
	return n
