extends Node
## --fixed-fps 60 --resolution 1280x720 for --shots or --film.
## Use --survey before construction to inspect the original plots.
var map: MapRoot
var eye: Camera3D
var failures := 0
var args := OS.get_cmdline_user_args()
const VIEWS := {
	"depot": [Vector3(29,2.05,51.5),Vector3(23,3.32,61),Vector3(22.9,2.4,52.4)],
	"platform": [Vector3(28.3,1.86,56.0),Vector3(26.4,2.10,62.4),Vector3(23.9,1.73,56.25)],
	"shaft": [Vector3(41,1.75,44.6),Vector3(45,1.46,50),Vector3(47.5,1.65,45.7)],
	"well": [Vector3(7,1.6,37),Vector3(10,1.6,42),Vector3(12.5,1.9,37.7)],
	"minehead": [Vector3(216.1,1.9,157.24),Vector3(215,2.32,150.9),Vector3(211.84,2.01,156.3)],
	"cellar": [Vector3(6.61,1.24,6.18),Vector3(6.6,0,5.6),Vector3.ZERO],
	"crypt": [Vector3(25,-1.51,-46.4),Vector3(27.35,-1.75,-46.8),Vector3.ZERO],
	"forecourt": [Vector3(24,16,54), Vector3(24,0,55), Vector3.ZERO],
	"valley": [Vector3(217,13,154), Vector3(217,0,153), Vector3.ZERO],
	"stairs": [Vector3(182.2,1.7,191.4), Vector3(180,2.45,196), Vector3.ZERO],
	"lift": [Vector3(212,1.7,191.5), Vector3(215,2.45,196), Vector3.ZERO],
	"launch": [Vector3(92,1.7,40.4), Vector3(96,1.38,46), Vector3.ZERO],
	"strip": [Vector3(-68,1.7,40.4), Vector3(-65,1.38,46), Vector3.ZERO],
	"gallery": [Vector3(40.35,-8.34,49.82),Vector3(45,-8,50),Vector3.ZERO],
	"galleryeast": [Vector3(49.35,-8.34,50.3),Vector3(45,-8,50),Vector3.ZERO],
	"stripbelow": [Vector3(-65.31,-8.34,49.85),Vector3(-65,-8,46),Vector3.ZERO],
	"wellbelow": [Vector3(10.21,-8.39,38.55),Vector3(10,-8,42),Vector3.ZERO],
}

func _ready() -> void:
	ProfileSave.path = "user://_qa_station_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_station_settings.cfg"
	Campaign.reset()
	GameState.bot_count = 0
	run.call_deferred()

func check(ok: bool, detail: String) -> void:
	print("[depot] ", "PASS " if ok else "FAIL ", detail)
	failures += int(not ok)

func run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	for i in 84:
		await get_tree().physics_frame
	map.get_node("Gameplay/InnOpening").cancel()
	(map.get_node("Gameplay/Door_Front") as BuyDoor).open()
	for i in 12:
		await get_tree().physics_frame
	if "--survey" in args:
		survey()
	else:
		audit()
	if "--shots" in args or "--film" in args:
		await shoot()
	print("[depot] RESULT ", "PASS" if failures==0 else "FAIL")
	get_tree().quit(0 if failures==0 else 1)

func survey() -> void:
	for anchor in [Vector3(26,0,62.6), Vector3(217,0,150.8)]:
		print("[survey] ",anchor, " grid X -11..9, Z -10..1 in site coordinates")
		for j in range(-10,2):
			var row := ""
			for x in range(-11,10):
				var at: Vector3 = anchor + Vector3(x,0,j)*(1 if anchor.x < 100 else -1)
				var hit := map.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*4.9,at+Vector3.DOWN*0.45, 1|32|256|1024))
				var code := "?" if hit.is_empty() else ("." if hit.position.y < 0.05 else ("#" if hit.position.y > 0.7 else "~"))
				row += code
			print("[survey] %3d " % j,row)

func audit() -> void:
	check(map.has_node("Gameplay/CellarTrapdoor/Leaf/Boards_iron"),"hardware attached to live cellar hatch")
	var cfg := GLData.load_json("res://data/gravelight/station_square.json")
	var line = map.get_node("FrontExpress")
	var display = map.get_node("Stations")
	for mark in MapState.current().markers():
		if str(mark.get("label","")).contains("Scrip per squad"):
			check(not WorldMarks.label_text(mark,10.0).contains("\n"),"single-line world bearing")
	var chart := MapState.current().data
	var overlay = chart.get_meta("front_chart")
	check(overlay.station_rects.size()==2,"both depots on joined map")
	check(overlay.shaft_tops.size()>=4,"public underground entries printed")
	check(chart.floor_texture(1)!=null,"composed surface chart")
	for i in 2:
		var terminal: Node3D = line.terminals[i]
		var at: Vector3 = line.platforms[i]
		# T-567: the fare is paid at the coach gates on the raised platform, which stands over the station's plot
		var anchor := terminal.global_position
		var stage: Node3D = line.stages[i]
		var spec: Dictionary = line.cfg.stages[i]
		var plot := Rect2(cfg.sites[i].bounds[0],cfg.sites[i].bounds[1],cfg.sites[i].bounds[2],cfg.sites[i].bounds[3])
		var local := (anchor-ClimbLink._v3(cfg.sites[i].center)).rotated(Vector3.UP,-deg_to_rad(cfg.sites[i].yaw))
		check(plot.has_point(Vector2(local.x,local.z)) and absf(anchor.y-at.y)<0.01,"fare and station aligned")
		var leaves: Array = stage.get_meta("gates")
		var open := 0
		for leaf: Node3D in leaves:
			open += int(leaf.position.distance_to(leaf.get_meta("shut"))>0.3)
		check(leaves.size()==2 and open==(2 if i==line.dock else 0),"coach gates stand open only where the train is (%d of %d at dock %d)" % [open,leaves.size(),i])
		var foot := ClimbLink._v3(spec.flights[0].foot)+stage.position
		var climb := NavigationServer3D.map_get_path(map.get_world_3d().navigation_map,foot+Vector3(0,0.3,0),at,true,1<<(int(spec.layer)-1))
		var steepest := 0.0
		for k in climb.size()-1:
			steepest = maxf(steepest,absf(climb[k+1].y-climb[k].y)/maxf(0.05,Vector2(climb[k+1].x-climb[k].x,climb[k+1].z-climb[k].z).length()))
		check(not climb.is_empty() and climb[-1].distance_to(at)<0.3 and steepest<1.0,"walkable stair from %s to the platform (%d points, steepest %.2f)" % [foot,climb.size(),steepest])
		var faces: Array = stage.get_meta("boards")
		check(faces.size()==2 and (faces[0] as Label3D).text==line.board_text(i),"platform notice reads " + line.board_text(i))
		check(chart.zone_label_at(at)==cfg.sites[i].name, "label over " + str(at) + " = " + chart.zone_label_at(at))
		check(display.boards[i].text==("BOARD NOW" if i==0 else "CALL FREE"),"departure board " + str(i))
		# A downward ray can still hit the lever through an overlapping cart.
		# Check the low half of the approach separately, including the arrival pad.
		var space := map.get_world_3d().direct_space_state
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(at+Vector3.UP*0.95,at-Vector3.UP,1))
		check(not hit.is_empty() and absf(hit.position.y-at.y)<0.21, "level boarding pad")
		for h in [0.7,1.46]:
			var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP*h,anchor+Vector3.UP*h,1)
			var contact := space.intersect_ray(ray)
			check(contact.is_empty() or contact.position.distance_to(anchor+Vector3.UP*h)<0.51,"clear approach at %s m" % h)
		line._exits.clear()
		line.dock = i
		for id in 4:
			var exit: Vector3 = line._exit_spot(map.player)
			var ok := absf(exit.y-at.y)<0.25
			for previous: Vector3 in line._exits.values():
				ok = ok and exit.distance_to(previous)>0.9
			check(ok,"distinct squad exit at " + str(exit))
			line._exits[id+1] = exit
		line._exits.clear()
	line.dock = 0
	var deep := map.get_node("TheDeep")
	for route: String in ["airfield","grounds","rocket","well","arch","ossuary","dynamo","lift","winze"]:
		var return_path := "UndergroundAccess/Return_" + route
		check(deep.has_node(return_path), "signed landing " + route)
		if route in ["airfield","grounds","rocket"]:
			var head := deep.get_node("UndergroundAccess/Head_"+route) as Node3D
			var down := deep.get_node(route+"_down") as Node3D
			check(head.global_position.distance_to(down.global_position)<0.3,"frame surrounds live "+route+" cover")
			var p := head.global_position
			var opening := PhysicsRayQueryParameters3D.create(p+Vector3(0,1.5,-1.6),p+Vector3.UP*0.4,1)
			check(map.get_world_3d().direct_space_state.intersect_ray(opening).is_empty(),"clear hatch " +route)
	# Check the readable face, not just the existence of a sign.
	var approaches := {"grounds":[Vector3.LEFT,Vector3.RIGHT], "airfield":[Vector3.BACK],
			"rocket":[Vector3.BACK], "well":[Vector3.FORWARD]}
	for exit_name: String in approaches:
		var landing := deep.get_node("UndergroundAccess/Return_" + exit_name)
		for direction: Vector3 in approaches[exit_name]:
			var faces_aisle := false
			for sign: Label3D in landing.find_children("*","Label3D",true,false):
				if sign.text.begins_with("UP  /") and sign.global_basis.z.dot(direction) > 0.98:
					faces_aisle = true
			check(faces_aisle, "%s return readable from %s" % [exit_name, direction])
	for door in ["Door_Stairs","Door_Lift"]:
		check(map.valley.has_node("UndergroundAccess/"+door),"Chapel " + door)
	var blockers := get_tree().get_nodes_in_group(&"transit_footprints")
	check(blockers.size() >= 12,"solid furnishings and supports")
	var nav := map.get_world_3d().navigation_map
	for node: CollisionShape3D in blockers:
		var base := node.global_position - Vector3.UP*(node.shape as BoxShape3D).size.y*0.5
		var closest := NavigationServer3D.map_get_closest_point(nav,base)
		# T-567: under a stair or a deck the nearest walk mesh can be the floor above, which is not the ground's
		check(Vector2(base.x-closest.x,base.z-closest.z).length()>=0.42 or (node.has_meta("stage") and closest.y>base.y+0.6),"nav clears %s by %.2f m" % [base,closest.distance_to(base)])
	for to: Vector3 in [Vector3(26,0,61),Vector3(15,0,60),Vector3(29,0,60.5),Vector3(45,0,48.35),Vector3(10,0,40.3),Vector3(35,0,58)]:
		var path := NavigationServer3D.map_get_path(nav,Vector3(23,0,51.4),to,true,map.director.nav_mask)
		check(not path.is_empty() and path[-1].distance_to(to)<1.1, "open plaza route to " + str(to))

func shoot() -> void:
	MapState.current().clear_markers()
	for layer: CanvasLayer in get_tree().root.find_children("*","CanvasLayer",true,false):
		layer.hide()
		layer.offset = Vector2(9000,0)
	for canvas in get_tree().root.find_children("*","Control",true,false):
		if not canvas.get_parent() is SubViewport:
			canvas.hide()
	eye = Camera3D.new()
	eye.fov = 58
	eye.cull_mask &= ~WeaponHolder.VM_LAYER
	map.add_child(eye)
	eye.make_current()
	for key: String in VIEWS:
		var view: Array = VIEWS[key]
		var below := key in ["gallery","wellbelow","galleryeast","stripbelow"]
		if "--below" in args and not below:
			continue
		if below:
			# TwinGalleries streams against the survivor's depth, not a debug camera.
			GameState.open_zone(&"GALLERIES")
			map.player.global_position = (view[0] as Vector3) - Vector3.UP*1.56
			map.player.velocity = Vector3.ZERO
			map.player.reset_physics_interpolation()
		var film: bool = "--film" in args and view[2] != Vector3.ZERO
		if not film and "--shots" not in args:
			continue
		var dir := "res://.smoke_logs/film/" + key
		DirAccess.make_dir_recursive_absolute(dir)
		eye.global_position = view[0]
		eye.look_at(view[1])
		for i in 40:
			await get_tree().process_frame
		if below:
			check(map.get_node("TheDeep/TwinGalleries").visible, "gallery streamed around the survivor")
		if "--shots" in args:
			var dest := "before" if "--survey" in args else "after"
			await RenderingServer.frame_post_draw
			var jpg := get_viewport().get_texture().get_image()
			check(jpg.save_jpg("res://.smoke_logs/"+dest+"-"+key+".jpg",0.95)==OK,key+" capture")
		if not film:
			continue
		var frame := 0
		for i in 240:
			await get_tree().process_frame
			eye.global_position = (view[0] as Vector3).lerp(view[2],float(i)/239)
			eye.look_at(view[1])
			if i==floori(frame*2.5):
				await RenderingServer.frame_post_draw
				var pic := get_viewport().get_texture().get_image()
				if pic.save_jpg(dir.path_join("%04d.jpg"%frame),0.96) != OK:
					check(false,key+" encode")
					return
				frame += 1
		check(frame==96,key+" film")
