extends Node3D
## All entrances lead into the same match. No scene changes or edits to the Inn bake.
const Generator = preload("res://gravelight/tools_src/gen_map00_deep.gd")
const Passage = preload("res://gravelight/world/deep_passage.gd")
const Device = preload("res://gravelight/world/deep_device.gd")
# Upper and lower landings, Scrip, target, seconds on the line.
const Shafts := preload("res://gravelight/world/deep_shafts.gd")
const Hatches := preload("res://gravelight/world/gallery_hatches.gd")
const Line := preload("res://gravelight/world/crossroads_line.gd")
const ROUTES := {
	"well": [Vector3(10,0,40.35),Vector3(Shafts.WELL.x,-10,Shafts.WELL.z),1000,"the rope well",6.5],
	"ossuary": [Vector3(28,-3.2,-46.8),Vector3(Shafts.OSSUARY.x,-10,Shafts.OSSUARY.z),1000,"the ossuary",4.0],
	"arch": [Vector3(1.1,-3.2,10),Vector3(Shafts.ARCH.x,-10,Shafts.ARCH.z),0,"the west arch",3.4],
	"lift": [Vector3(0,-10,20),Vector3(0,-19,20),1250,"the lift cage",5.5],
	"winze": [Vector3(26,-19,10),Vector3(26,-27,10),0,"the last shaft",4.0]
}
var map: MapRoot
var gen := Generator.new()
var line: Line
var gallery: Hatches
var _routes := {}
var _surface_routes: Array[String] = []
var _water: ShaderMaterial
var _wake := Vector4(0,0,2,0)
var paths := {}
var climbs := {}
var followers := {}
var follow_range: float
var beds: Array
var pulse := 0.0
var ambience := 0.0
var bed := 0
var local_lamp: OmniLight3D
var riding_route := ""
var below := false
const Bell := preload("res://gravelight/world/deep_bell.gd")
var bells: Array[Node3D] = []
var last_task := ""
var last_head := "THE DROWNED BELL"
var quest_hint: Label
var gate: BuyDoor
const Wall := preload("res://gravelight/world/blast_wall.gd")
const Dig := preload("res://gravelight/world/dig_spot.gd")
var walls := {}
var taught := false
var toast: Label
var veil: ColorRect
var hide_toast: Tween
var remote_last := {}
## Bots sent to a wall's charge crate (pid -> wall), and the last blast that shook the lamps.
var errands := {}
var shock_at := Vector3.ZERO
var shock_until := 0.0
## T-418 Mole Rat Rum: the dig spots' table (map00.json "dig") and the local player's Burrow (tier IV).
var dig: Dictionary = {}
var ground: Dictionary = {}
var burrow_ready := 0.0
var was_sliding := false
## T-419: the Fear Director (ambushes, power trips, cave-ins) and the power trip's wave (lamp -> the time it dies).
const Fear := preload("res://gravelight/enemies/fear_director.gd")
const SnatchDir := preload("res://gravelight/enemies/snatch_director.gd")
const Body := preload("res://gravelight/world/deep_body.gd")
var fear: Node
var snatch: Node = null
var body: Node = null
var was_lit := false
var dying := {}
## T-639: the theatre that opens off the Tally Room and the galleries (null: this match has none).
var theater: HollowTheater = null

func _ready() -> void:
	map = get_parent() as MapRoot
	gate = map.get_node("Gameplay/Door_Krypta") as BuyDoor
	var rail := Line.config()
	gen.rail = rail.enabled
	gen.mouths = HollowTheater.mouths()
	gen.generate(self, ROUTES)
	_water = gen.groups[Vector3(10,-10,18)].get_node("Brine").material_override
	Generator.Detail.crypt(self)
	var layer := CanvasLayer.new()
	layer.layer = 7
	add_child(layer)
	veil = ColorRect.new()
	veil.mouse_filter = Control.MOUSE_FILTER_IGNORE
	veil.color = Color(0.3,0.2,0.14,0)
	layer.add_child(veil)
	veil.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	toast = Label.new()
	toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	toast.add_theme_font_size_override("font_size",23)
	toast.add_theme_constant_override("outline_size",6)
	toast.add_theme_color_override("font_outline_color",Color.BLACK)
	layer.add_child(toast)
	toast.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	toast.position.y = 188
	var map_cfg: Dictionary = GLData.load_json("res://data/gravelight/map00.json")
	for spec: Dictionary in map_cfg.blast_walls:
		var wall := Wall.new()
		wall.setup(self,spec)
		walls[spec.id] = wall
	ground = map_cfg.get("deep_ground",{})
	dig = map_cfg.get("dig",{})
	for i: int in (dig.get("spots",[]) as Array).size():
		var at: Array = dig.spots[i]
		var spot := Dig.new()
		spot.name = "Dig_%d" % i
		spot.index = i
		spot.cfg = dig
		spot.position = Vector3(at[0],at[1],at[2])
		add_child(spot)
	chapel_spot()
	GLBus.round_started.connect(_on_round_started)
	follow_range = float(GLData.load_json("res://data/gravelight/ai/player_bot.json").deep_board_m)
	beds = GLData.load_json("res://data/gravelight/map00_ambience.json").deep.beds
	for k: String in ROUTES:
		build_route(k,ROUTES[k])
	if rail.enabled:
		line = Line.new()
		line.name = "TwinGalleries"
		add_child(line)
		line.build(self)
		gallery = Hatches.new()
		gallery.install(self, rail)
		preload("res://gravelight/world/gallery_signs.gd").build(line)
	var ammo := AmmoBox.new()
	ammo.name = "TallyAmmo"
	ammo.box_name = "Tally Room"
	ammo.position = Vector3(1.8,-10,21.2)
	add_child(ammo)
	device("deep_light","Restore mine power",Vector3(2,-19,6.6))
	device("deep_record","Read the surveyor's last page",Vector3(28.75,-27,10.0))
	for i in Bell.PLACES.size():
		var bell := Bell.new()
		bell.name = "Bell_%d" % i
		bell.stage = i
		bell.position = Bell.PLACES[i][0]
		bell.rotation_degrees.y = Bell.PLACES[i][2]
		bell.visible = false
		add_child(bell)
		bells.append(bell)
	quest_hint = Label.new()
	quest_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	quest_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	quest_hint.add_theme_font_override("font", MenuKit.font("mono_bold"))
	quest_hint.add_theme_font_size_override("font_size", 21)
	var strip := StyleBoxFlat.new()
	strip.bg_color = Color(0.045,0.033,0.025,0.68)
	strip.set_content_margin_all(9.0)
	strip.border_width_bottom = 2
	strip.border_color = Color("a88b54")
	quest_hint.add_theme_stylebox_override("normal", strip)
	quest_hint.add_theme_color_override("font_color", Color("ffdf9b"))
	quest_hint.add_theme_constant_override("outline_size", 6)
	quest_hint.visible = false
	layer.add_child(quest_hint)
	quest_hint.set_anchors_and_offsets_preset(Control.PRESET_CENTER_TOP)
	quest_hint.grow_horizontal = Control.GROW_DIRECTION_BOTH
	quest_hint.position.y = 123
	# Mount the switch and its sign on the north wall (z = 6.24).
	Props.obox(self,Vector3(2,-17.7,6.48),Vector3(0.81,1.12,0.52),"iron")
	var breaker := preload("res://gravelight/world/pump_breaker.gd").new()
	breaker.name = "PumpBreaker"
	breaker.position = Vector3(2,-17.7,6.48)
	add_child(breaker)

	# A survey stake carries the last entry clear of the uneven rock face.
	Props.obox(self,Vector3(29.23,-26.1,10.0),Vector3(0.12,1.8,0.13),"beam")
	Props.obox(self,Vector3(29.14,-25.55,10.0),Vector3(0.11,0.48,1.03),"planks")
	var record := inscription("19 XII   We stopped the pump.\nI still heard it breathing.\nI cut a root. It bled salt.",Vector3(29.077,-25.55,10.0))
	record.rotation.y = -PI/2
	record.pixel_size = 0.00195
	Props.obox(self,Vector3(16.23,-16.32,6.28),Vector3(2.44,0.23,0.12),"beam")
	inscription("Lower survey  ↓   Break the east seal.",Vector3(16.23,-16.32,6.348)).pixel_size = 0.00345
	Props.obox(self,Vector3(10,0.78,40.899),Vector3(1.05,0.31,0.087),"beam")
	Props.stencil(self,Vector3(10,0.78,40.85),0,"WELL   /   I",29,Color("f6d099"))
	Props.obox(self,Vector3(29.39,-2.44,-46.8),Vector3(0.092,0.21,1.41),"beam")
	Props.stencil(self,Vector3(29.33,-2.44,-46.8),90,"OSSUARY   /   I",29,Color("ffcf83"))
	small_moments()
	wayfinding()
	preload("res://gravelight/world/deep_solids.gd").collect(self, self, true, true)
	local_lamp = OmniLight3D.new()
	local_lamp.light_color = Color("9db4c4")
	local_lamp.omni_range = 7.2
	local_lamp.omni_attenuation = 0.78
	# The old light sat inside the compressed weapon rig, blowing out both
	# hands. Let the room lights fall on the gun and use a soft sky bounce.
	local_lamp.light_cull_mask = 0xFFFFF & ~WeaponHolder.VM_LAYER
	local_lamp.light_energy = 1.48
	local_lamp.light_specular = 0.14
	local_lamp.visible = false
	add_child(local_lamp)
	map.player.set_meta(&"deep",self)
	for p: Player in map.players.values():
		p.set_meta(&"deep",self)
	add_to_group(&"inn_deep")
	fear = Fear.new()
	fear.setup(self)
	snatch = SnatchDir.new()   # T-420: the Nachtmahr's on-foot form, on the surface
	add_child(snatch)
	snatch.setup(map)
	body = Body.new()   # T-421: your own body in the Deep (breath, heart, hands, the score's depth, the squad's calls)
	add_child(body)
	body.setup(self)

## T-418: the Smugglers' Chapel's perk spot, flush on its solid east wall beside the altar (perk_layout.json "fixed"
## pins Mole Rat Rum here). Built before the map deals its machines (MapRoot adds the Deep before PerkLayout.attach).
func chapel_spot() -> PerkSpot:
	var spot := PerkSpot.new()
	spot.name = "PerkSpot_Chapel"
	spot.spot_id = &"chapel"
	spot.zone_id = &"GALLERIES"
	spot.flush = 1
	spot.position = Vector3(21.16,-10,8.1)
	spot.rotation_degrees.y = 90
	add_child(spot)
	return spot

## The host fills the dug piles in again every `regrow_rounds` rounds.
func _on_round_started(round_number: int, _special: bool) -> void:
	var every := int(dig.get("regrow_rounds",3))
	if not Net.is_authority() or every <= 0 or round_number % every != 0:
		return
	for i: int in (dig.get("spots",[]) as Array).size():
		if GameState.has_flag(StringName("deep_dug_%d" % i)):
			GameState.set_flag(StringName("deep_dug_%d" % i),false)

## T-418 Mole Rat Rum IV (Burrow): in the Deep a slide that starts goes under the dirt floor and comes up `burrow_m`
## on (shorter if a wall is in the way; none under 1.5 m), once per `burrow_cooldown_s`. The local player only: its
## movement is its own peer's. Returns whether it went under.
func burrow(p: Player) -> bool:
	var now := Time.get_ticks_msec()*0.001
	if now < burrow_ready or p.global_position.y > -6 or not bool(PerkManager.stat(p.player_id,"burrow",false)):
		return false
	var dir: Vector3 = p._slide_dir if p._slide_dir.length() > 0.1 else -p.global_basis.z
	dir.y = 0
	dir = dir.normalized()
	var reach := float(PerkManager.stat(p.player_id,"burrow_m",4.0))
	var space := get_world_3d().direct_space_state
	var from := p.global_position + Vector3.UP*0.9
	var q := PhysicsRayQueryParameters3D.create(from,from+dir*(reach+0.6),1)
	q.exclude = [p.get_rid()]
	var hit := space.intersect_ray(q)
	var go := reach if hit.is_empty() else from.distance_to(hit.position)-0.6
	if go < 1.5:
		return false
	var to := p.global_position + dir*go
	var down := PhysicsRayQueryParameters3D.create(to+Vector3.UP*1.2,to+Vector3.DOWN*1.6,1)
	down.exclude = [p.get_rid()]
	var ground := space.intersect_ray(down)
	if ground.is_empty():
		return false
	AudioDirector.play_3d("emerge_dig_earth",p.global_position,0)
	AudioDirector.play_3d("emerge_burst_earth",to,0)
	dust_screen()
	p.global_position = Vector3(to.x,(ground.position as Vector3).y+0.02,to.z)
	p.reset_physics_interpolation()
	burrow_ready = now + float(PerkManager.stat(p.player_id,"burrow_cooldown_s",20.0))
	return true

## T-421 (UPDATE 36 §8, small moments): a dead smuggler's letter on the Tally Room's desk, a child's drawing by the
## chapel altar (StoryProps: intel.json rows, placement fixed, read and filed like the inn's), and the names
## scratched low in the Crawl's wall, where someone lying in it would have scratched them.
const STORY := [
	{"id": "INT_M0_DEEP_LETTER", "style": "letter", "at": Vector3(0.25,-8.97,15.15), "yaw": 180.0},
	{"id": "INT_M0_DEEP_DRAWING", "style": "drawing", "at": Vector3(21.74,-8.7,12.4), "yaw": 90.0},
]
const CRAWL_NAMES := "PAWEŁ  II\nANDRIJ  II\nJEAN-LUC  II\nSTEFAN  II\nMIKOŁAJ  II\nBOHDAN  I\n\nwe called and called"

func small_moments() -> void:
	for e: Dictionary in STORY:
		var sp := StoryProp.new()
		sp.intel_id = StringName(e.id)
		sp.style = str(e.style)
		sp.name = "Story_" + str(e.id)
		sp.position = e.at
		sp.rotation.y = deg_to_rad(float(e.yaw))
		sp.add_to_group(&"story_props")
		add_child(sp)
	var names := Interactable.add_label(self, CRAWL_NAMES, Vector3(5.74,-9.42,8.3), 15, Color(0.82,0.78,0.7,0.85), SurfaceText.CHALK)
	names.name = "CrawlNames"
	names.rotation.y = -PI/2

## Signs are attached to the bay that owns the lintel so they never
## hang in empty space when the local player changes levels.
func wayfinding() -> void:
	for row: Array in [
		[Vector3(10,-10,18), 0, "ROOT HALL"],
		[Vector3(10,-10,18), 90, "LIFT  /  TALLY"],
		[Vector3(10,-10,18), 180, "WELL  /  EXIT"],
		[Vector3(10,-10,10), -90, "I   CHAPEL"],
		[Vector3(18,-10,10), 0, "OSSUARY  /  EXIT"],
		[Vector3(18,-10,10), 180, "CACHE"],
		[Vector3(2,-10,18), -90, "CISTERN"],
		[Vector3(2,-10,18), 90, "THE HOLLOW THEATER"],
		[Vector3(2,-19,18), 0, "PUMP HALL"],
		[Vector3(2,-19,18), -90, "II   SIDINGS"],
		[Vector3(2,-19,10), -90, "SURVEY  /  WINZE"],
		[Vector3(18,-19,18), 0, "SURVEY"],
		[Vector3(18,-19,10), -90, "III   LAST SHAFT"],
		[Vector3(18,-19,10), 90, "PUMP HALL"],
	]:
		if row[2] == "THE HOLLOW THEATER" and gen.mouths.is_empty():
			continue
		var anchor := Node3D.new()
		gen.groups[row[0]].add_child(anchor)
		anchor.rotation_degrees.y = row[1]
		var paint := Generator.Workshop.TEAL if row[0].y < -14 else Generator.Workshop.OXIDE
		Generator.Workshop.plate(anchor, Vector3(0,2.64,-3.42), 180, row[2], paint)
		for x: float in [-0.83,0.83]:
			Props.obox(anchor, Vector3(x,2.876,-3.451), Vector3(0.066,0.39,0.078), "iron")
			Props.cyl(anchor, Vector3(x,2.896,-3.399), 0.02,0.04,"brass",Vector3(90,0,0))
		Props.bake(anchor)


func inscription(words: String, at: Vector3) -> Label3D:
	var l := Interactable.add_label(self,words,at,35)
	l.rotation.y = 0
	l.double_sided = true
	return l

func device(id: String, title: String, pos: Vector3) -> Node3D:
	var use := Device.new()
	use.deep = self
	use.key = id
	use.title = title
	use.name = id
	use.position = pos
	add_child(use)
	return use

func permitted(k: String) -> bool:
	if k == "ossuary":
		return gate != null and not gate.blocks()
	if ROUTES.has(k):
		return true
	return gallery != null and gallery.doors.has(k) and gallery.permitted(k)

func lock_prompt(k: String) -> String:
	return "Open the church crypt gate first" if k == "ossuary" else gallery.locked_text(k)

func surface_routes() -> Array[String]:
	return _surface_routes

func available(k: String) -> bool:
	return permitted(k) and GameState.has_flag(StringName("deep_"+k))

func build_route(k: String, row: Array) -> void:
	var hi: Vector3 = row[0]
	var lo: Vector3 = row[1]
	_routes[k] = row
	if hi.y > -6:
		_surface_routes.append(k)
	var link := NavigationLink3D.new()
	# Link the approach in front of the frame. A route into the middle of
	# the old lift crosses a corner post, and large bodies clip the rungs.
	var tuning: Dictionary = GLData.load_json("res://data/gravelight/crossroads.json").rail
	var pad := float(tuning.lift_standoff_m if k == "lift" else tuning.climb_standoff_m)
	link.start_position = lo + Vector3.FORWARD*pad
	link.end_position = hi if hi.y > -6 else hi + Vector3.FORWARD*pad
	link.bidirectional = true
	link.enabled = false
	link.navigation_layers = ClimbLink.climb_bit(1)
	link.set_meta(ClimbLink.META,true)
	# The floor supporting people beside the hatch remains solid. Use the
	# player's actual shaft line in both directions so pursuers mount the
	# rungs or drop through the opening instead of walking at a lower floor.
	var shaft := Vector2(lo.x,lo.z)
	link.set_meta(ClimbLink.LINE, shaft)
	link.set_meta(ClimbLink.DROP, true)
	add_child(link)
	climbs[k] = link
	var ladder := Node3D.new()
	ladder.name = "Shaft_" + k
	ladder.position = lo
	add_child(ladder)
	var height := hi.y-lo.y
	if hi.y > -6:
		var rim := Vector3(lo.x,hi.y,lo.z)
		var lid_y := 1.0 if k=="well" else 0.0
		gen.hatches[k] = gen.hatch(self,rim+Vector3.UP*lid_y)
		if k != "well":
			for side: float in [-1.0,1.0]:
				Props.obox(ladder,Vector3(0,height,side*0.835),Vector3(1.72,0.06,0.09),"brass")
				Props.obox(ladder,Vector3(side*0.835,height,0),Vector3(0.09,0.06,1.58),"iron")
	var top := height + (1.0 if k == "well" else 0.0)
	for x in [-0.36,0.36]:
		Props.pipe(ladder,Vector3(x,0,0.47),Vector3(x,top,0.47),0.038,"beam")
	for i in int(top/0.3):
		Props.obox(ladder,Vector3(0,0.15+i*0.30,0.47),Vector3(0.87,0.07,0.08),"planks")
	# Timber cribbing between chambers keeps the player inside the shaft
	# even when looking sideways into the gap between floor meshes.
	var start := Generator.HEIGHT + 0.17
	var end := height-0.22 if hi.y < -6 else height-0.01
	var span := end - start
	for side: float in [-1.0, 1.0]:
		Props.obox(ladder,Vector3(side*0.87,start+span/2,0),Vector3(0.14,span,1.86),"rock_dark")
		Props.obox(ladder,Vector3(0,start+span/2,side*0.842),Vector3(1.6,span,0.12),"cellar_stone" if k in ["well","ossuary"] else "fl_planks")
		for j in floori(span):
			Props.obox(ladder,Vector3(side*0.76,start+j+0.45,0),Vector3(0.09,0.15,1.6),"iron")
		Props.pipe(ladder,Vector3(side*0.64,0.12,0.64),Vector3(side*0.64,height,0.64),0.032,"rope")
		for j in int(span/0.6):
			var y := start+0.32+j*0.6
			Props.obox(ladder,Vector3(side*0.36,y,0.63),Vector3(0.084,0.08,0.34),"iron")
			Props.cyl(ladder,Vector3(side*0.36,y,0.425),0.024,0.038,"brass",Vector3(90,0,0))
	for j in ceili(span/1.65):
		var y := start+0.34+j*1.65
		if y > end-0.25:
			break
		Props.obox(ladder,Vector3(-0.57,y,0.73),Vector3(0.2,0.36,0.11),"iron")
		Props.obox(ladder,Vector3(-0.57,y,0.66),Vector3(0.103,0.25,0.042),"bulb_warm")
		for dy: float in [-0.078,0.0,0.078]:
			Props.obox(ladder,Vector3(-0.57,y+dy,0.63),Vector3(0.14,0.012,0.018),"iron")
		Props.obox(ladder,Vector3(0.56,y,0.754),Vector3(0.21,0.133,0.066),"yellow_paint")
	# Iron bands give a visible cadence to the descent.
	for j in floori(span/1.4):
		Props.obox(ladder,Vector3(0,start+j*1.4+0.5,0.783),Vector3(1.58,0.1,0.055),"iron")
	# Extend the rungs to the upper landing at the two open hatches.
	if hi.y < -6:
		for side: float in [-1.0, 1.0]:
			Props.pipe(ladder,Vector3(side*0.36,height,0.47),Vector3(side*0.36,height+0.86,0.47),0.038,"iron")
	if k=="lift":
		for x in [-0.82,0.82]:
			for z in [-0.83,0.83]:
				Props.pipe(ladder,Vector3(x,0,z),Vector3(x,height+2.7,z),0.066)
		for y in [0.0,height]:
			for side: float in [-1,1]:
				Props.obox(ladder,Vector3(side*0.82,y+2.54,0),Vector3(0.13,0.13,1.83),"iron")
			Props.cyl(ladder,Vector3(-0.86,y+1.2,-0.4),0.31,0.43,"iron",Vector3(0,0,90))
	preload("res://gravelight/world/deep_solids.gd").collect(ladder, ladder, true)
	Props.bake(ladder)
	for down: bool in [true,false]:
		var passage := Passage.new()
		passage.route = k
		passage.price = row[2]
		passage.target = row[3]
		passage.deep = self
		passage.climb_s = row[4]
		passage.down = down
		passage.line = shaft
		passage.face_deg = 180
		if down and k == "winze":
			passage.exit_face = 0.0   # face the bell, away from the last ladder
		passage.position = hi if down else lo
		if not ROUTES.has(k):
			if down:
				passage.hatch_top = true
				passage.position = Vector3(lo.x, hi.y, lo.z)
			else:
				passage.exit_face = 0.0  # step off toward the landing
		passage.to_pos = lo if down else hi
		passage.name = k + ("_down" if down else "_up")
		paths[passage.name] = passage
		add_child(passage)

func trip(passage: LadderClimb,p: Player) -> void:
	var y := passage.to_pos.y
	if y < -6:
		GameState.open_zone(Generator.zone(y))
	if not p.is_bot:
		for bot: Player in map.players.values():
			if bot.is_bot and not bot.downed and not bot.is_companion and absf(bot.global_position.y-p.global_position.y)<3.5:
				followers[bot.player_id] = passage

func bot_step(p: Player,loco: BotLocomotion) -> bool:
	if errands.has(p.player_id):
		var wall: Node3D = errands[p.player_id]
		if wall.opened or p.downed or wall.crate == null:
			errands.erase(p.player_id)
			return false
		if p.global_position.distance_to(wall.crate.global_position) < 2.2:
			loco.stop()
			wall.buy(p)
			errands.erase(p.player_id)
			wall.asked = wall.opened   # could not pay: a later wait asks again
		else:
			loco.move_to(wall.crate.global_position,0.93,1.2)
		return true
	if not followers.has(p.player_id):
		return false
	var dest: LadderClimb = followers[p.player_id]
	if not dest._open() or p.downed:
		followers.erase(p.player_id)
		return false
	if p.global_position.distance_to(dest.global_position)<follow_range:
		if dest.can_interact(p):
			dest.interact(p)
			followers.erase(p.player_id)
		loco.stop()
	else:
		loco.move_to(dest.global_position,0.93,0.55)
	return true

func _process(delta: float) -> void:
	pulse -= delta
	var at := map.player.global_position
	if wet(at) and map.player.horizontal_speed() > 1 and _wake.z >= .46:
		var offset := at - Generator.Water.CENTRE
		_wake = Vector4(offset.x,offset.z,0,1)
	if _wake.z < 1.7:
		_wake.z += delta
		_water.set_shader_parameter("wake",_wake)
	if map.player.sliding and not was_sliding and at.y < -6:
		burrow(map.player)
	was_sliding = map.player.sliding
	var current := str(map.player.carry.route) if map.player.carry is Passage else ""
	if current != riding_route:
		riding_route = current
		pulse = 0.0
		for key: String in gen.hatches:
			gen.hatches[key].visible = key != current
	if gallery != null and (not current.is_empty() or gallery.dust.visible):
		gallery.mask_crossing(current, map.player.camera.global_position.y, gen.hatches)
	if local_lamp.visible:
		local_lamp.position = map.player.camera.global_position + Vector3.UP*0.51
	if pulse > 0:
		return
	pulse = 0.15
	for wall: Node in walls.values():
		wall.update(map.player,pulse)
	if gallery != null:
		gallery.sync_panel()
	for k: String in climbs:
		var link: NavigationLink3D = climbs[k]
		if link.enabled != available(k):
			link.enabled = available(k)
	var lit := GameState.has_flag(&"deep_light")
	if was_lit and not lit:
		trip_wave(at)
	was_lit = lit
	# Keep gates and squad links live above ground, but only cull and light
	# the mine while below, or once on the frame that hides the last cells.
	var riding := map.player.carry is Passage
	var entering := at.y < -5.2 or riding
	if not entering and not below:
		return
	below = entering
	var pid := map.player.player_id
	var inside := theater != null and theater.holds(at)   # (the theatre keeps its own light, and its own story on the line)
	var task := ""
	if below:
		task = theater.task() if inside else Bell.task(pid)
	var head := "THE WINTER KING" if inside else "THE DROWNED BELL"
	if task != last_task or head != last_head:
		if task.is_empty() and below and head == last_head and not inside:
			say("The Drowned Bell  /  Totenglocke claimed")
		last_task = task
		last_head = head
		quest_hint.text = head + "    /    " + task
		quest_hint.size = quest_hint.get_minimum_size()
		quest_hint.position.x = roundf((get_viewport().get_visible_rect().size.x - quest_hint.size.x) * 0.5)
	quest_hint.visible = below and not task.is_empty() and map.player.carry == null and not map.player.downed and not GameState.input_blocked
	for bell: Node3D in bells:
		bell.visible = below and absf(bell.position.y - at.y) < 5.0
		if bell.visible:
			bell.refresh(pid)
	var now := Time.get_ticks_msec()*0.001
	local_lamp.visible = below and not inside
	local_lamp.position = map.player.camera.global_position + Vector3.UP*0.51
	for centre: Vector3 in gen.groups:
		var cell: Node3D = gen.groups[centre]
		# Long drifts have an uninterrupted sight line. Keep the active floor
		# closed at its far end and reveal both landings during a ride.
		var in_range := below and absf(centre.y-at.y)<5 and (not inside or theater.sees_out(at))
		if riding:
			var ends: Array = _routes[map.player.carry.route]
			in_range = centre.y == ends[0].y or centre.y == ends[1].y
		if cell.visible != in_range:
			cell.visible = in_range
	var shaking := now < shock_until
	var steady := Generator.Atmosphere.comfort()
	var off_e := float(GLData.table("fear").lights.get("off_energy", 0.42))
	for lamp in gen.lamps:
		if lamp.is_visible_in_tree():
			lamp.light_energy = 4.35 if lit or now < float(dying.get(lamp,0.0)) else maxf(off_e, 1.68)
			if shaking and lamp.global_position.distance_to(shock_at) < 16:
				lamp.light_energy *= randf_range(0.15,1.1)
			elif lit and lamp.global_position.distance_squared_to(at) < 144.0:
				lamp.light_energy *= Generator.Atmosphere.wobble(now, lamp.global_position, steady)
	gen.air.refresh(at, lit, steady)
	if gallery != null:
		line.refresh_air(at,now,lit,steady)
	if at.y < -6:
		if wet(at) and map.player.horizontal_speed() > 1 and not map.player.has_meta(&"deep_splash"):
			AudioDirector.play_3d("water_splash",at)
			map.player.set_meta(&"deep_splash",true)
			if Net.is_authority():
				for z: Zombie in map.director.active_zombies():
					if z.global_position.distance_to(at)<11:
						z.target = map.player
		elif not wet(at) and map.player.has_meta(&"deep_splash"):
			map.player.remove_meta(&"deep_splash")
		ambience -= pulse
		if ambience<=0:
			if gallery != null and line.sound_at(at,bed):
				ambience = float(line.cfg.audio.interval_s)
			else:
				AudioDirector.play_3d(beds[bed%beds.size()],at+Vector3(2.4,1,-2),-6)
				ambience = 4.2
			bed += 1

## The ground under a player's feet (map00.json "deep_ground"): wading the cistern slows you; Mole Rat Rum quickens a
## crouch or a crawl below the Undercroft's floor (its crawl_speed_mult; nearly nothing on the surface, on purpose).
func speed_mult(p: Player) -> float:
	var m := 1.0
	var at := p.global_position
	if wet(at):
		m *= float(ground.get("wade_mult",1.0))
	if (p.prone or p.crouching) and at.y < float(ground.get("crawl_below_y",-2.0)):
		m *= float(PerkManager.stat(p.player_id,"crawl_speed_mult",1.0))
	return m

static func wet(pos: Vector3) -> bool:
	return Generator.Water.wet(pos)

## Extend only this match's map. Keep all legacy POI and connector indices intact.
func floor_plan(base: MapData) -> MapData:
	var md := MapData.from_dict(base.to_dict())
	md.floors[0].y_min = -6.5
	for row: Array in [["Galleries",-10,-14,-6.5],["Workings",-19,-23,-14],["Bottom",-27,-32,-23]]:
		var idx := md.floors.size()
		md.floors.append({"index":idx,"id":row[0],"name":"−%d  %s" % [idx-base.floors.size()+2,row[0]],"rects":[],
			"y_min":row[2],"y_max":row[3],"base_y":row[1],"cut":row[1]+2,"image":""})
		var img := Image.create(md.image_size.x,md.image_size.y,false,Image.FORMAT_RGBA8)
		img.fill(Color("211f1b"))
		for centre: Vector3 in gen.bays:
			if centre.y != row[1]:
				continue
			var width := gen.bay_width(centre)
			var poly := PackedVector2Array()
			var centre2 := Vector2(centre.x, centre.z)
			var half := Vector2(width, 4.0)
			for corner: Vector2 in [Vector2(-1,-1), Vector2(1,-1), Vector2(1,1), Vector2(-1,1)]:
				poly.append(centre2 + half * corner)
			# Merge neighbouring sections of a drift into one label.
			var title: String = gen.bays[centre]
			var id := title.to_snake_case().to_upper()
			var existing := md.zones.find_custom(func(z: Dictionary) -> bool: return z.id == id)
			if existing < 0:
				var parts: Array[PackedVector2Array] = [poly]
				md.zones.append({"id": id, "name": title, "polys": parts, "y_min": centre.y - 0.5, "y_max": centre.y + Generator.HEIGHT})
			else:
				md.zones[existing].polys.append(poly)
			var px := Vector2i(md.world_to_pixel(centre))
			for dir in [Vector3.RIGHT,Vector3.BACK]:
				if gen.bays.has(centre+dir*8):
					var end := Vector2i(md.world_to_pixel(centre+dir*8))
					img.fill_rect(Rect2i(px-Vector2i(5,5),end-px+Vector2i(10,10)),Color("ac966e"))
			var room := Vector2i(maxi(4,roundi((width-0.65)*md.px_per_m)),12)
			img.fill_rect(Rect2i(px-room,room*2),Color("c9b590"))
			if title == "Brine Cistern":
				var half_pan := Vector2i((Generator.Water.HALF*md.px_per_m).round())
				img.fill_rect(Rect2i(Vector2i(md.world_to_pixel(Generator.Water.CENTRE))-half_pan,half_pan*2),Color("688b92"))
			if title in ["Well Drift","Salt Drift"]:
				img.fill_rect(Rect2i(px-Vector2i(1,12),Vector2i(2,24)),Color("ac966e"))
		md._textures[idx] = ImageTexture.create_from_image(img)
	for k: String in _routes:
		var a: Vector3 = _routes[k][1]
		var b: Vector3 = _routes[k][0]
		md.connectors.append({"kind":"lift" if k=="lift" else "ladder","a":a,"b":b,"floor_a":md.floor_at(a),"floor_b":md.floor_at(b)})
	# This machine is spawned after the bake. Include its live node path so
	# MapState can refresh the marker when the match deals its machines.
	var spot := get_node_or_null("PerkSpot_Chapel") as PerkSpot
	if spot != null:
		var tonic: Dictionary = GLData.table("perks")["perks"]["mole_rat_rum"]
		var path := "Gameplay/Perk_mole_rat_rum"
		md.pois.append({"id":"perk:"+path,"type":"perk","node_path":path,"key":path,
			"pos":spot.global_position,"floor":md.floor_at(spot.global_position),
			"label":tonic["name"],"price":tonic["cost"],"data":{"perk_id":"mole_rat_rum"}})
	if gallery != null:
		line.paint(md)
	if theater != null:
		theater.chart(md)
	return md

func say(words: String) -> void:
	toast.text = words
	toast.modulate.a = 1
	toast.size = toast.get_minimum_size()
	toast.position.x = (get_viewport().get_visible_rect().size.x-toast.size.x)/2
	if hide_toast!=null:
		hide_toast.kill()
	hide_toast = create_tween()
	hide_toast.tween_interval(2.35)
	hide_toast.tween_property(toast,"modulate:a",0.0,0.6)

## T-419: the power trips. The lamps die one after another from the far end toward you (fear.json lights.step_s).
## T-422: only the ones you can see (within lights.wave_m), the first lights.lead_s after the trip's sound; the rest
## go at once, out of sight.
func trip_wave(at: Vector3) -> void:
	var L: Dictionary = GLData.table("fear").lights
	var reach := float(L.get("wave_m", 1000.0))
	var order: Array = gen.lamps.filter(func(l: OmniLight3D) -> bool: return l.global_position.distance_to(at) < reach)
	order.sort_custom(func(a: OmniLight3D, b: OmniLight3D) -> bool:
		return a.global_position.distance_squared_to(at) > b.global_position.distance_squared_to(at))
	var step := float(L.step_s)
	var lead := float(L.get("lead_s", 0.0))
	var now := Time.get_ticks_msec()*0.001
	dying.clear()
	for i: int in order.size():
		dying[order[i]] = now + lead + step*i
	shock(at,lead + step*order.size())

## A blast or a cave-in: the lamps near it gutter for `seconds`.
func shock(at: Vector3, seconds: float) -> void:
	shock_at = at
	shock_until = Time.get_ticks_msec()*0.001 + seconds

func dust_screen() -> void:
	veil.color.a = 0.44
	create_tween().tween_property(veil,"color:a",0.0,1.4)

func blast(pid: int,pos: Vector3,kind: String,damage: float,radius: float) -> void:
	if Net.is_client():
		if Net.session!=null:
			Net.session.request_call(self,&"net_by_deep_blast",[pos,kind])
		return
	for wall: Node3D in walls.values():
		var contact: Vector3 = wall.nearest_point(pos)
		var dist := pos.distance_to(contact)
		if not wall.opened and dist < minf(radius,4.8):
			var q := PhysicsRayQueryParameters3D.create(pos,contact.lerp(wall.global_position,0.02),1)
			var result := get_world_3d().direct_space_state.intersect_ray(q)
			if result.is_empty() or result.collider==wall.body:
				wall.hit(kind,damage*lerpf(1.0,0.3,maxf(0.0,dist-0.55)/radius),pid)

func net_callable() -> Array:
	return ["net_by_deep_blast"]

func net_by_deep_blast(pid: int,pos: Vector3,kind: String) -> void:
	var p: Player = map.players.get(pid)
	if not Net.is_authority() or p==null or not pos.is_finite() or p.global_position.distance_to(pos)>24 or kind=="charge":
		return
	var now := Time.get_ticks_msec()
	if now-int(remote_last.get(pid,-1000))<180:
		return
	remote_last[pid] = now
	var f: Dictionary = GLData.table("weapons").lethal.frag
	var cfg: Dictionary = GLData.table("weapons").weapons.get(kind,{})
	var proj: Dictionary = cfg.get("projectile",{})
	var mult := PerkManager.explosive_mults(pid)
	blast(pid,pos,kind,float(proj.get("splash",f.damage))*mult.x,float(proj.get("radius",f.radius))*mult.y)
