extends Interactable
## Player choices and the independent round-eight event share the same damage
## and evacuation rules. Interceptable launches keep their dust sequence.
const Chart := preload("res://gravelight/world/rocket/strike_chart.gd")
const Cycle := preload("res://gravelight/world/rocket/impact_cycle.gd")
const Feedback := preload("res://gravelight/world/rocket/impact_feedback.gd")
const Plume := preload("res://gravelight/world/rocket/impact_plume.gd")
const Comfort := preload("res://gravelight/ui/combat_feedback.gd")
const Routes := preload("res://gravelight/world/rocket/strike_routes.gd")
const Damage := preload("res://gravelight/world/rocket/surface_damage.gd")
const Ruins := preload("res://gravelight/world/rocket/inn_ruins.gd")
const Bomber := preload("res://gravelight/world/airfield/evac_bomber.gd")
const SEAT := Vector3(116.62,0,27.04)
const ROUTE := ["Door_Front","Door_Gate","Door_Stable","Door_Yard","Door_Cellar","Door_OldCellar","Door_Airfield","Door_Hangar2"]
var map: MapRoot
var launch: RocketLaunch
var bomber: Bomber
var chart: Chart
var status: Label3D
var feed: SubViewport
var refresh := 0.0
var closeup := 0.0
var destroyed := false
var _live_collapse := false
var bunker_marker := -1
var marker := -1
var falling: Node3D
var remaining := -1.0
var landing := Vector3.ZERO
var who := 0
var destination_map := Chart.HOME
var scars: Array[Node3D] = []
var history := PackedVector3Array()
var cycle := Cycle.new()
const Stage := preload("res://gravelight/world/rocket/impact_stage.gd")
const Force := preload("res://gravelight/world/rocket/impact_force.gd")
var stages: Array[Stage] = []
var stage_index := 0
var _previous := Vector3.INF


func _ready() -> void:
	map = get_parent() as MapRoot
	launch = RocketLaunch.attach(map)
	bomber = map.get_node("EvacBomber")
	position = SEAT
	interact_size = Vector3(1.42,1.06,0.54)
	interact_offset = Vector3(0,1.13,0)
	super._ready()
	cycle.name = "Incoming"
	cycle.arrived.connect(_impact_at.bind(0, true))
	add_child(cycle)
	if DisplayServer.get_name() != "headless":
		for i in 2:
			var stage := Stage.new()
			add_child(stage)
			stages.append(stage)
	launch.lift_flash.connect(_flash)
	launch.strike_warning.connect(_scheduled)
	launch.directed_arrival.connect(_incoming)
	launch.directed_cancelled.connect(_cancelled)
	GLBus.flag_changed.connect(_flag)
	GLBus.zone_opened.connect(_zone_opened)
	if GameState.is_zone_open(&"STELLUNG"):
		_zone_opened(&"STELLUNG")
	if GameState.has_flag(Bomber.RUIN):
		_ruin.call_deferred()


func _flash() -> void:
	if not stages.is_empty():
		stages[stage_index].flash(0.34)


func _scheduled(target: Vector2) -> void:
	if not Net.is_authority() or bomber.departing or not target.is_finite():
		return
	var site := Cycle.surface(map,target)
	cycle.net_warning(site,Cycle.NOTICE)
	Net.mirror(cycle,&"net_warning",[site,Cycle.NOTICE])


func _zone_opened(id: StringName) -> void:
	if id == &"STELLUNG" and bunker_marker == -1:
		bunker_marker = Minimap.add_marker({"pos":SEAT,"kind":"note","label":"Launch Control","color":Color("ffcc75"),"owner":0,"target":"any"})


func build_greybox() -> void:
	var body := Props.group(self,"Visual",Vector3(0,0,-0.72))
	for x: float in [-0.66,0.66]:
		Props.obox(body,Vector3(x,1.93,0.9),Vector3(0.055,0.078,0.85),"iron")
	var light := OmniLight3D.new()
	light.position = Vector3(-0.51,1.82,-0.84)
	light.light_color = Color("ffce84")
	light.light_energy = 2.85
	light.omni_range = 4.2
	body.add_child(light)
	Props.obox(body,Vector3(0,1.84,0.48),Vector3(1.82,0.57,0.12),"machine_green")
	Props.obox(body,Vector3(0,1.84,0.41),Vector3(1.72,0.48,0.034),"char")
	status = Props.stencil(body,Vector3(0,1.84,0.37),0,"LAUNCH  CONTROL",34,Color("ffda8b"))
	for x: float in [-0.77,0.77]:
		Props.ball(body,Vector3(x,1.84,0.36),Vector3.ONE*0.07,"bulb_warm")
	Props.bake(body)


func net_local() -> bool:
	return true


func can_interact(p: Player) -> bool:
	if p==null or p.is_bot or not p.is_alive() or p.spectating or p.carry!=null:
		return false
	if GameState.phase!=GameState.Phase.PLAYING or not GameState.is_zone_open(&"STELLUNG"):
		return false
	if launch.phase!=RocketLaunch.Phase.READY or launch.armed or launch.due or bomber.departing:
		return false
	var at := p.global_position
	return at.distance_to(SEAT)<3.15 and at.x>115.1 and at.z>24.2 and at.z<27.8


func get_prompt(_p: Player) -> String:
	if launch.phase==RocketLaunch.Phase.GONE:
		return "Launch control   /   Awaiting next round"
	if launch.phase!=RocketLaunch.Phase.READY or launch.armed or launch.due:
		return "Launch control   /   In progress"
	return "Hold [%s]   Choose a location   /   Launch control" % prompt_key(&"interact")


func interact(p: Player) -> void:
	if p.is_local and chart==null and can_interact(p) and not GameState.input_blocked:
		chart = Chart.new()
		chart.console = self
		add_child(chart)


func submit(at: Vector2,level: StringName = Chart.HOME) -> void:
	if Net.is_client():
		if Net.session!=null:
			Net.session.request_call(self,&"net_by_select",[at,level])
	else:
		net_by_select(map.player.player_id,at,level)


func net_callable() -> Array:
	return ["net_by_select"]


func net_by_select(pid: int,at: Vector2,level: StringName = Chart.HOME) -> void:
	if not Net.is_authority() or not at.is_finite() or not can_interact(map.players.get(pid)):
		return
	if map.one_front:
		# T-568: one world. Every district and the ground between them is a live target, in world metres
		if not Chart.on_front(map, at) or not launch.direct(at,pid):
			return
		level = Chart.HOME
	else:
		if not Chart.MAPS.has(level) or (level!=Chart.HOME and not Campaign.active):
			return
		var data := MapData.for_map(level)
		if not Chart.on_chart(data, at) or not launch.direct(at,pid):
			return
	destination_map = level
	_mark(at,level)
	Net.mirror(self,&"_mark",[at,level])


func _mark(at: Vector2,level: StringName) -> void:
	_clear_marker()
	if level!=Chart.HOME:
		map.hud.show_banner("INCOMING   /   "+Campaign.display_name(level).to_upper(),4.0)
		return
	marker = Minimap.add_marker({"pos":Vector3(at.x,0,at.y),"kind":"danger","label":"Incoming","color":Color("ff8a62"),"owner":0,"target":"any"})
	var warning := "INN COLLAPSE   /   GET OUTSIDE" if not destroyed and Chart.INN.has_point(at) else "INCOMING   /   CHECK YOUR MAP"
	var where := Routes.place(map, Vector3(at.x,0,at.y))
	if where.id != map.map_id:   # T-568: a strike on another district of the joined map names it
		warning = "INCOMING   /   %s   /   CHECK YOUR MAP" % str(where.name).to_upper()
	map.hud.show_banner(warning,5.0)


func _clear_marker() -> void:
	if marker>=0 and MapState.current()!=null:
		MapState.current().remove_marker(marker)
	marker = -1


func _cancelled() -> void:
	_clear_marker()
	Net.mirror(self,&"_clear_marker")


func _incoming(at: Vector2,pid: int) -> void:
	who = pid
	if destination_map!=Chart.HOME:
		# No other map is loaded. Carry the exact position into that chapter.
		var key := "impact_"+String(destination_map)
		GameState.set_flag(StringName(key+"_x"),at.x)
		GameState.set_flag(StringName(key+"_z"),at.y)
		_report(destination_map)
		Net.mirror(self,&"_report",[destination_map])
		destination_map = Chart.HOME
		return
	var p := Cycle.surface(map, at)
	_descend(p)
	Net.mirror(self,&"_descend",[p])


func _report(level: StringName) -> void:
	AudioDirector.play_2d("blast_rumble_far",-3)
	map.hud.show_banner("IMPACT   /   "+Campaign.display_name(level).to_upper(),4.0)


func _descend(at: Vector3, duration := Cycle.DESCENT) -> void:
	_previous = Cycle.nose(at,duration)
	if remaining >= 0.0 and landing.is_equal_approx(at):
		remaining = duration
		return
	landing = at
	remaining = duration
	if DisplayServer.get_name()!="headless":
		falling = Cycle.incoming_visual(map, at, remaining)
		if map.player.global_position.distance_to(SEAT)<6.5:
			_monitor(at)
	AudioDirector.play_3d("war_plane_down",at,3)
	map.hud.show_banner("IMPACT   /   NOW",remaining)


## A short low-resolution camera insert lets the crew see the strike without
## taking control of the main camera or pausing other players in the match.
func _monitor(at: Vector3) -> void:
	var overlay := CanvasLayer.new()
	overlay.layer = 9
	add_child(overlay)
	var frame := PanelContainer.new()
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(frame)
	frame.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	var style := StyleBoxFlat.new()
	style.bg_color = Color("111d1b")
	style.border_color = Color("a28958")
	style.set_border_width_all(2)
	style.set_content_margin_all(6)
	frame.add_theme_stylebox_override("panel",style)
	var card := VBoxContainer.new()
	frame.add_child(card)
	var caption := Label.new()
	caption.text = "%s     /     LIVE" % str(Routes.place(map, at).name).to_upper()
	caption.modulate = Color("ffce84")
	card.add_child(caption)
	var screen := TextureRect.new()
	screen.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	screen.custom_minimum_size = Vector2(480,270)*clampf(get_viewport().get_visible_rect().size.x/1740,0.62,1.0)
	card.add_child(screen)
	frame.position = Vector2(get_viewport().get_visible_rect().size.x-screen.custom_minimum_size.x-46,92)
	feed = SubViewport.new()
	feed.size = Vector2i(480,270)
	feed.render_target_update_mode = SubViewport.UPDATE_ONCE
	feed.gui_disable_input = true
	overlay.add_child(feed)
	screen.texture = feed.get_texture()
	var cam := Camera3D.new()
	cam.fov = 61
	cam.cull_mask = 1
	feed.add_child(cam)
	var ruin := Chart.INN.has_point(Vector2(at.x,at.z))
	var focus := Vector3(12,6,8) if ruin else at+Vector3.UP*5
	cam.global_position = focus+Vector3(15,15,-23)
	cam.look_at(focus)
	cam.make_current()
	refresh = 0.0
	get_tree().create_timer(10.0).timeout.connect(overlay.queue_free)


func _process(delta: float) -> void:
	if is_instance_valid(feed):
		closeup = maxf(0.0, closeup-delta)
		refresh -= delta
		if refresh<=0:
			# Keep the short approach and first burst legible in the live inset.
			refresh = 1.0/45.0 if remaining > 0 or closeup > 0 else 1.0/15.0
			feed.render_target_update_mode = SubViewport.UPDATE_ONCE
	if remaining<0:
		return
	remaining = maxf(remaining-delta,0)
	if is_instance_valid(falling):
		falling.global_position = Cycle.approach(landing, remaining)
	var tip := Cycle.nose(landing,remaining)
	var hit := Cycle.sweep(map,_previous,tip,remaining <= 0.0) if Net.is_authority() else Vector3.INF
	_previous = tip
	if hit.is_finite() or remaining <= 0.0:
		if hit.is_finite():
			landing = hit
		remaining = -1.0
		if is_instance_valid(falling):
			falling.queue_free()
			falling = null
		if Net.is_authority() and GameState.phase==GameState.Phase.PLAYING and not bomber.departing:
			_impact()


func _impact() -> void:
	_impact_at(landing, who, false)


func _impact_at(at: Vector3, pid: int, automatic: bool) -> void:
	if not Net.is_authority() or bomber.departing or GameState.phase != GameState.Phase.PLAYING:
		return
	var inn := Chart.INN.has_point(Vector2(at.x, at.z))
	var collapse := inn and not destroyed
	var sequence := history.size()
	var burst_time := BotProf.t()
	_burst(at, inn, automatic, sequence, collapse)
	BotProf.add(&"strike.burst", burst_time)
	Net.mirror(self, &"_burst", [at, inn, automatic, sequence, collapse])
	if collapse:
		GameState.set_flag(Bomber.RUIN)
	var force_time := BotProf.t()
	Force.apply(map,at,pid,self,collapse)
	BotProf.add(&"strike.force", force_time)


func _burst(at: Vector3, inn: bool, automatic: bool, sequence: int, collapse: bool) -> void:
	if automatic:
		cycle.finish()
	else:
		_clear_marker()
		if is_instance_valid(feed):
			feed.render_target_update_mode = SubViewport.UPDATE_ONCE
			refresh = 0.0
			closeup = 0.65
		if is_instance_valid(falling):
			falling.queue_free()
			falling = null
		remaining = -1.0
	# Reliable world events can reach a joining client before its snapshot.
	# A gap belongs to that pending replay. Never append a suffix as a prefix.
	if not inn and sequence != history.size():
		return
	var feedback_time := BotProf.t()
	Feedback.hit(get_tree(),at)
	BotProf.add(&"strike.feedback", feedback_time)
	if DisplayServer.get_name()!="headless":
		var punch := Comfort.strength(GLSettings.values)
		var stage := stages[stage_index]
		stage_index = (stage_index+1)%stages.size()
		var stage_time := BotProf.t()
		stage.detonate(at,collapse)
		BotProf.add(&"strike.stage", stage_time)
		get_tree().create_timer(0.028).timeout.connect(_fireball.bind(at,punch))
	if inn:
		if not collapse:
			return
		_live_collapse = not destroyed
		var distance := map.player.global_position.distance_to(at)
		get_tree().create_timer(Feedback.delay(distance)+0.15).timeout.connect(_collapse_sound)
		if DisplayServer.get_name()!="headless":
			for i in 6:
				var p := Vector3(4+i%3*8,1.6,3+int(i/3.0)*10)
				get_tree().create_timer(0.045*(i+1)).timeout.connect(_collapse_at.bind(p))
		return
	_record_impact(at, true)


func _record_impact(at: Vector3, recent: bool, fresh := true) -> void:
	history.append(at)
	var geometry_time := BotProf.t()
	Damage.break_surface(map, at)
	var where := Routes.place(map, at)
	if where.root != map:
		# T-568: a mounted district's own loose things go with the blast. Its roofs stay whole: its shell hangs
		# under the mount as "Geometry", not as the "Navigation/Geometry" the roof cut reads, and a far district's
		# batches are streamed out for whoever stands at the desk, so a cut would not show the same to every crew.
		Damage.break_surface(where.root, at)
	var site := Routes.reveal(map, at)
	if fresh:
		map.hud.show_banner("SECRET PASSAGE OPEN   /   " + site if site != "" else "IMPACT   /   " + str(where.name).to_upper(), 3.0)
	BotProf.add(&"strike.geometry", geometry_time)
	if recent:
		var ground_time := BotProf.t()
		scars.append(build_scar(map, at, fresh))
		BotProf.add(&"strike.ground", ground_time)
		if scars.size() > 8:
			scars.pop_front().queue_free()


## On reconnect send positions once, outside the repeated world snapshots.
## Apply old geometry cuts in order without repeating the boom or awards.
func resync_impacts(peer: int) -> void:
	if not history.is_empty() or cycle.seconds > 0.0:
		Net._rpc_world.rpc_id(peer, String(map.get_path_to(self)), &"_restore_impacts",
			[history, cycle.point, cycle.seconds])
	# The desk can be active during the round warning. Restore both markers
	# independently, without starting a new launch or resetting its timer.
	if remaining > 0.0:
		Net._rpc_world.rpc_id(peer, String(map.get_path_to(self)), &"_restore_descent", [landing, remaining])
	elif launch.destination.is_finite():
		Net._rpc_world.rpc_id(peer, String(map.get_path_to(self)), &"_mark", [launch.destination, destination_map])
	# The quest snapshot carries counts. A returning player also needs the
	# physical note and its prompt gone, before or after the shelf moves.
	for id: String in ["NoteA", "NoteB", "NoteC"]:
		var note := map.get_node("Gameplay/" + id) as QuestNote
		if note._taken:
			Net._rpc_world.rpc_id(peer, String(map.get_path_to(note)), &"_net_taken", [])


func _restore_impacts(points: PackedVector3Array, pending: Vector3, seconds: float) -> void:
	for i in range(history.size(), points.size()):
		_record_impact(points[i], i >= points.size() - 8, false)
	if seconds > 0.0:
		cycle.net_warning(pending, seconds)


func _restore_descent(at: Vector3, seconds: float) -> void:
	_mark(Vector2(at.x, at.z), Chart.HOME)
	_descend(at, seconds)


static func restore_site(root: MapRoot) -> void:
	var key := "impact_"+String(root.map_id)
	if not GameState.flags.has(key+"_x") or not GameState.flags.has(key+"_z"):
		return
	var at := Vector3(float(GameState.flags[key+"_x"]),0,float(GameState.flags[key+"_z"]))
	var query := PhysicsRayQueryParameters3D.create(at+Vector3.UP*60,at-Vector3.UP*8,1)
	var hit := root.get_world_3d().direct_space_state.intersect_ray(query)
	if not hit.is_empty():
		at = hit.position
	Damage.break_surface(root,at)
	Routes.reveal(root, at)
	build_scar(root,at,false)
	Minimap.add_marker({"pos":at,"kind":"note","label":"Impact site","color":Color("ffad71"),"owner":0,"target":"any"})


static func build_scar(root: MapRoot, at: Vector3, fresh := true) -> Node3D:
	return preload("res://gravelight/world/rocket/impact_ground.gd").build(root, at, fresh)


func _fireball(at: Vector3,punch: float) -> void:
	Effects.explosion(at,24,"crossroads" if punch > 0.0 else "crossroads_quiet")


func _collapse_sound() -> void:
	AudioDirector.play_3d("a1_collapse",Vector3(12,4,8),6)


func _collapse_at(p: Vector3) -> void:
	# One flash and one audio mix for the whole hit. The building comes
	# apart in a short ripple of dust, sparks and masonry underneath it.
	Effects.explosion(p,14,"crossroads_rubble")
	BossFx.burst("smoke",p,get_tree(),4,6)


func _flag(flag: StringName,value: Variant) -> void:
	if flag==Bomber.RUIN and bool(value):
		_ruin()


static func _inside(p: Vector3) -> bool:
	return p.y>=-0.1 and p.y<15.0 and Rect2(-2.86,-4.2,29.72,20.95).has_point(Vector2(p.x,p.z))


func _silence(piece: Node3D) -> void:
	piece.hide()
	if piece is Interactable or piece is PerkSpot:
		# Group lookups feed both bot errands and co-op use validation.
		# Keep the node itself alive for mirrors already in flight.
		for group: StringName in [&"interactables", &"ammo_boxes", &"perk_machines", &"perk_spots",
				&"wall_buys", &"barricades", &"doors", &"lore_plaques", &"quest_radios"]:
			if piece.is_in_group(group):
				piece.remove_from_group(group)
		piece.process_mode = Node.PROCESS_MODE_DISABLED
	if piece is CollisionObject3D:
		piece.collision_layer = 0
		piece.collision_mask = 0
	if piece is ZombieSpawn:
		piece.enabled = false
	for n: CollisionObject3D in piece.find_children("*","CollisionObject3D",true,false):
		n.collision_layer = 0
		n.collision_mask = 0


## Window glows, frost and the hanging sign live outside the baked shell.
## Keep the stair annex and its solid roof, and rescue readable story pages.
func _clear_interior() -> void:
	var opening := map.get_node_or_null("Gameplay/InnOpening") as InnOpening
	if opening != null:
		opening.cancel()
	var room := map.get_node_or_null("Gameplay/InnSurvivors") as InnSurvivors
	if room != null:
		room.retire_room()
	# Glassware is a set of zero-origin batches. Retire the actual placement
	# slots, even if an earlier explosion already broke part of the shelf.
	for shelf: Node in map.get_node("Reactive").get_children():
		if shelf is ShatterSet:
			for i: int in shelf.items.size():
				if _inside(shelf.to_global(shelf.items[i][0])):
					shelf.retire_item(i)
			if shelf.broken_count() == shelf.items.size():
				shelf.hide()
	var papers := 0
	for child: Node in map.get_children():
		if (child is SpotLight3D or child is OmniLight3D) and _inside(child.global_position):
			if child.name in [&"OCStairLamp", &"CellarHallLamp"]:
				continue
			child.hide()
		elif child is ExtraPerson and _inside(child.spot()):
			child.relocate(Vector3(21.68, Ruins.FLOOR_Y, 5.45))
		elif child is StoryProp and _inside(child.global_position):
			child.global_position = Ruins.page_position(papers)
			child.rotation = Vector3(PI/2 if StoryProp.is_wall_style(child.style) else 0, PI + 0.22 * sin(papers * 4.0), 0)
			child.reset_physics_interpolation()
			papers += 1
	var land := map.get_node_or_null("Landscape")
	if land!=null:
		for piece in land.get_children():
			if piece.has_meta(&"eave") and _inside(piece.to_global(piece.get_meta(&"eave"))):
				piece.hide()
	for branch in ["MapAmbience","DustMotes","Landscape/Batches","Landscape/InnSign"]:
		var holder := map.get_node_or_null(branch)
		if holder==null:
			continue
		for part: GeometryInstance3D in holder.find_children("*","GeometryInstance3D",true,false):
			var at := part.global_transform*part.get_aabb().get_center()
			if _inside(at) and at.y>0.4:
				part.hide()
	for area in ["Gameplay","Reactive","Dressing"]:
		for hit: Area3D in map.get_node(area).find_children("*","Area3D",true,false):
			if _inside(hit.global_position) and (str(hit.name).begins_with("DecorHit") or area=="Reactive"):
				hit.collision_layer = 0
				hit.collision_mask = 0


## Keep the original spot indices, active reward and any ongoing transaction.
## Both crates face the open lane along the edge of the rubble.
func _salvage() -> void:
	# Reuse the same quest nodes, including any note already collected.
	# The map, the dial and co-op still refer to the original node paths.
	var radio := map.get_node("Gameplay/FieldRadio") as FieldRadio
	radio.global_position = Ruins.RADIO_SHELF
	radio.rotation.y = 0.0
	radio.reset_physics_interpolation()
	for id: String in ["NoteA", "NoteB"]:
		var note := map.get_node("Gameplay/" + id) as QuestNote
		note.global_position = Ruins.RADIO_SHELF + Vector3(-1.0 if id == "NoteA" else 1.0, 0.003, -0.07)
		note.reset_physics_interpolation()
	# A squad can leave a refill or parcel on a table or upstairs before
	# the impact. Keep its transaction, counts, timer and replicated path.
	var slot := 0
	for child: Node in map.get_children():
		if not (child is SquadCrate or child is SquadPouch or child is WeaponParcel):
			continue
		if (child is WeaponParcel and child.carried) or not _inside(child.global_position):
			continue
		var lift := 0.12 if child is WeaponParcel else 0.0
		child.global_position = Ruins.loot_position(slot) + Vector3.UP * lift
		child.reset_physics_interpolation()
		slot += 1
	for crate: MysteryCrate in get_tree().get_nodes_in_group(&"crate_spots"):
		if map.is_ancestor_of(crate) and _inside(crate.global_position):
			var upstairs := crate.global_position.y > 2.0
			crate.global_position = Ruins.CRATE_UP if upstairs else Ruins.CRATE_HEARTH
			crate.reset_physics_interpolation()
			crate.set_sky(-1.0)
	var ms := MapState.current()
	if ms == null:
		return
	ms.refresh_live_pois(["crate_spot"])
	for row: Dictionary in ms.data.pois.duplicate():
		if row.type != "crate_spot" and _inside(ms.poi_world_pos(row)):
			ms.retire_poi(str(row.id))
	Minimap.add_marker({"pos":Vector3(12,0,8),"kind":"note","label":"Inn ruins","color":Color("ffad71"),"owner":0,"target":"any"})


## Keep the whole subtree, including child models, prompts and lights.
func _salvaged(piece: Node) -> bool:
	var n := piece
	while n != null and n != map:
		if n is FieldRadio or n is QuestNote or n is MysteryCrate or n is LadderClimb or n is RocketLaunch or n.name == &"CellarTrapdoor":
			return true
		n = n.get_parent()
	return false


func _ruin() -> void:
	if destroyed:
		return
	destroyed = true
	_clear_interior()
	# A joining client may have missed all open-door mirrors. The persistent
	# flag restores the cleared path without broadcasting a second purchase.
	for id: String in ROUTE:
		var door := map.get_node_or_null("Gameplay/" + id) as BuyDoor
		if door == null:
			continue
		if not door.is_open:
			if Net.is_authority():
				door.open()
			else:
				door._net_open()
		if _inside(door.global_position):
			_silence(door)
	# Retire the door locally without activating the lost upstairs spawn zone.
	var old_stairs := map.get_node("Gameplay/Door_Upstairs") as BuyDoor
	old_stairs.is_open = true
	_silence(old_stairs)
	for piece: Node3D in get_tree().get_nodes_in_group(&"inn_shell"):
		if map.is_ancestor_of(piece):
			_silence(piece)
	# Hide individual placements in mixed library batches, keeping the cellar and yard.
	(map.get_node("LibraryProps") as PropScatter).retire_where(_inside)
	for area: String in ["Gameplay","Reactive","Dressing","Lights"]:
		var holder := map.get_node_or_null(area)
		if holder==null:
			continue
		for piece: Node in holder.find_children("*","Node3D",true,false):
			if not (piece is Interactable or piece is ZombieSpawn or piece is GeometryInstance3D or piece is Light3D or piece is PerkSpot):
				continue
			var p: Vector3 = piece.global_position
			if _inside(p) and (p!=Vector3.ZERO or piece is Interactable) and not piece is BuyDoor and not _salvaged(piece):
				_silence(piece)
	for sp: ZombieSpawn in get_tree().get_nodes_in_group(&"zombie_spawns"):
		var w := sp.window()
		if w!=null and _inside(w.global_position):
			sp.enabled = false
	# Replace either state of the old cellar graph. Future breach swaps must
	# never bring back the upstairs polygons. The field region stays attached.
	var shut := map.get_node("Navigation") as NavigationRegion3D
	var open := map.get_node("NavigationBreachOpen") as NavigationRegion3D
	var mesh := shut.get_meta("ruins_mesh") as NavigationMesh
	shut.navigation_mesh = mesh
	open.navigation_mesh = mesh
	var flak := map.get_node_or_null("FlakLine") as FlakLine
	if flak!=null:
		flak.cut_navmesh()
	Ruins.build(map, _live_collapse)
	_live_collapse = false
	_salvage()
	for p: Player in map.players.values():
		if (is_instance_valid(p.interact_target) and not p.interact_target.is_in_group(&"interactables")) or \
				(is_instance_valid(p._hold_node) and not p._hold_node.is_in_group(&"interactables")):
			p.interact_target = null
			p.prompt_text = ""
			p.interact_progress = 0.0
			p._hold_t = 0.0
			p._set_hold_node(null)
		if _inside(p.global_position) and (p.is_local or p.is_bot) and p.carry==null:
			p.global_position = Vector3(12.0+p.player_id*0.81,0.2,7.83)
			p.velocity = Vector3.ZERO
			p.reset_physics_interpolation()
	if Net.is_authority():
		map.director.add_temp_spawns(&"inn_ruins",[Vector3(5,0,2),Vector3(21,0,13)],&"TAPROOM")
	bomber.unlock()
	map.hud.show_banner("INN DESTROYED   /   BOARD AT HANGAR 02",7.0)
