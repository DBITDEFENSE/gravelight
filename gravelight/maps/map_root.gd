class_name MapRoot
extends Node3D
## Generic map controller. Spawns the player at a PlayerSpawn marker, adds the HUD, zombie director,
## pause and game-over screens, and starts the round loop. Each map scene's root uses this script.
##
## Co-op (M7): one Player per roster slot at PlayerSpawn1..4 (the local one has the camera and HUD, the others
## are puppets with a RevivePoint), plus the NetMatch session. The host waits for every client to finish
## loading before the first round; a client never runs the round loop, it mirrors the host.
##
## AI teammates (T-031): a solo match with GameState.bot_count > 0 spawns bot Players (is_bot, each a free
## survivor), an offline NetMatch as the local co-op session (last stand, revives, bleed-out, spectate) and a
## BotSquad that drives them. Round scaling counts a bot as bots.json scaling.bot_player_weight of a player.

@export var one_front := false
@export var valley_start := false
## T-565: the district a joined match starts in (world_links.json districts id; "" = the Inn, or the valley when
## valley_start is set, as the two older start scenes say it).
@export var front_start: String = ""
var links: Dictionary = {}
var valley: Node3D
## T-565: every mounted district by its id (the valley too), and the row of the one this match started in ({} = the Inn).
var districts: Dictionary = {}
var start_row: Dictionary = {}
## T-565: zone layer bits that have no climb partner (the harbour's zones in the joined map).
var nav_plain_bits: Array = []
const FrontWorld := preload("res://gravelight/world/front_world.gd")
@export var map_id: StringName = &"map00_crossroads"
@export var display_name: String = "Crossroads Inn"
@export var start_zone: StringName = &"TAPROOM"
@export var intro_text: String = ""
@export var quest_files: PackedStringArray = []
@export var power_on_at_start: bool = false
## Per-zone navigation (Map 1): zone -> nav layer bit; bits always walkable; zone adjacency for spawning.
@export var nav_zone_bits: Dictionary = {}
@export var nav_always_bits: Array = []
@export var zone_adjacency: Dictionary = {}
@export var auto_rounds: bool = true
## The play space's footprint on the ground (x, z; T-084, Map 0's edge wall): drops from a kill beyond it (a
## zombie shot in its spawn pocket through the invisible edge) are pulled inside it. Zero size = no edge.
@export var drop_bounds: Rect2 = Rect2()
## T-276: more play space outside drop_bounds (Map 0's rocket site east of the edge): a drop inside one of these
## rects (grown by the margin) stays where it fell.
@export var drop_extra: Array[Rect2] = []

## T-265: scripts nothing names but the code that loads them by path the first time play needs one: the dog tags
## a kill drops, the local player's status overlay. A script's first load compiles it on the main thread (14 ms
## for the dog tags, in the frame of the kill that first dropped them); the map's load takes them instead.
const LATE_SCRIPTS: PackedStringArray = ["res://gravelight/world/scrip_tag.gd", "res://gravelight/ui/status_fx.gd"]

## T-422: the FPS bench's "before" (hitch_probe --ab=no_deep): Map 0 is built without UPDATE 36's Deep. Never set in play.
static var skip_deep: bool = false
var player: Player
var players: Dictionary = {}     # pid -> Player (solo: {1: player})
var hud: Hud
var director: ZombieDirector
var pause_menu: PauseMenu
var session: NetMatch = null
var squad: BotSquad = null
var _online: bool = false
var departure: Node


## `p` pulled inside drop_bounds by `margin` (unchanged when the map has no bounds or `p` is already inside).
func clamp_inside(p: Vector3, margin: float = 1.5) -> Vector3:
	if drop_bounds.size.x <= 0.0 or drop_bounds.size.y <= 0.0:
		return p
	var q: Vector3 = p
	q.x = clampf(q.x, drop_bounds.position.x + margin, drop_bounds.end.x - margin)
	q.z = clampf(q.z, drop_bounds.position.y + margin, drop_bounds.end.y - margin)
	for r: Rect2 in drop_extra:   # T-276: the nearest of the play space's rects
		var e: Vector3 = p
		e.x = clampf(e.x, r.position.x + margin, r.end.x - margin)
		e.z = clampf(e.z, r.position.y + margin, r.end.y - margin)
		if e.distance_squared_to(p) < q.distance_squared_to(p):
			q = e
	return q


## Crews open the receiving gate on a completed trip, even if nobody
## previously visited that district. Empty recalls and aborts never do.
func front_arrival(side: int, by_air: bool) -> void:
	if not one_front or not Net.is_authority():
		return
	if by_air:
		var gate := get_node("Gameplay/Door_Airfield" if side == 0 else "Kaltenbrunn/Gameplay/Door_RailYard") as BuyDoor
		if not gate.boss_locked:
			gate.open()
	if side == 0 and not GameState.is_zone_open(&"GROUNDS"):
		var inn := get_node("Gameplay/Door_Front") as BuyDoor
		if not inn.boss_locked:
			inn.open()


func joined_chart(source: MapData) -> MapData:
	if not one_front:
		return source
	return preload("res://gravelight/world/front_chart.gd").compose(source,links)

## T-558: the district a joined match's records belong to, decided once at load. A valley start counts for Kaltenbrunn
## only once this player has unlocked it. Before that it counts as the Inn, as every joined match did before T-558:
## round 10 still opens Kaltenbrunn, and round 30 cannot open Totenhafen while Kaltenbrunn is locked. (Host a Game,
## the lobby lists, Play.bat and the One Front buttons can start the valley with Kaltenbrunn locked.)
static func joined_start_of(inn_id: StringName, world: Dictionary, from_valley: bool) -> StringName:
	var valley_id := StringName(str(world.get("valley_map", "map01_kaltenbrunn")))
	return valley_id if from_valley and ProfileSave.is_map_unlocked(valley_id) else inn_id


## T-565: the same rule for any district of the list: a start there counts for that place only once this player has
## unlocked it, else for the Inn. ("" and "inn" are the Inn.)
static func joined_start_at(inn_id: StringName, world: Dictionary, district: String) -> StringName:
	var row := FrontWorld.by_id(world, district)
	if row.is_empty() or int(row.region) == 0:
		return inn_id
	var place := StringName(str(row.place))
	return place if ProfileSave.is_map_unlocked(place) else inn_id


## T-565: the id of the district this joined match starts in ("inn" when it is the Inn).
func start_district() -> String:
	if front_start != "":
		return front_start
	return "valley" if valley_start else "inn"


## T-580: the scenes a map mounts while it is built (a joined map's districts, world_links.json). MapRoot._enter_tree
## loads them where it needs them, which stood for more than a second each; the loading card asks for them on a
## thread first, so they are in the cache by then. `ps` is the map's own scene, read without making it.
static func mounted_scenes(ps: PackedScene) -> PackedStringArray:
	var out: PackedStringArray = []
	if ps == null:
		return out
	var state: SceneState = ps.get_state()
	var joined: bool = false
	for i: int in state.get_node_property_count(0):
		if state.get_node_property_name(0, i) == &"one_front":
			joined = bool(state.get_node_property_value(0, i))
	if not joined:
		return out
	var world: Dictionary = GLData.load_json("res://data/gravelight/world_links.json")
	var paths: Array = [world.get("valley_scene", "")]
	for row: Dictionary in FrontWorld.rows(world):
		paths.append(row.get("scene", ""))
	for path: Variant in paths:
		if str(path) != "" and not out.has(str(path)) and ResourceLoader.exists(str(path)):
			out.append(str(path))
	return out


func _reset_world() -> void:
	GameState.reset_match(map_id, display_name, start_zone)
	if one_front:
		GameState.world_links = links
		# T-558: the district this joined match started in: its best round, challenges and unlocks count there
		GameState.joined_start = joined_start_at(map_id, links, start_district())
		GameState.open_zones[&"A_MINEHEAD"] = true
		GameState.open_zones[&"EAST_STRIP"] = true
		for row: Dictionary in FrontWorld.rows(links):   # T-565: every district's own start zone is open, as the Minehead is
			if str(row.get("start_zone", "")) != "":
				GameState.open_zones[StringName(str(row.start_zone))] = true

func _enter_tree() -> void:
	# UPDATE 28 (T-384): the match state is this map's before any of its nodes' _ready reads it. A map's children are
	# ready before its root, so the reset in _ready came after every lever, tonic machine, door, jukebox and the Kranich's
	# cabin had read the map before's GameState.power_on: a map loaded after one with the power on showed its tonic
	# panels lit, its powered doors green, its lever's EIN lamp and the Kranich's cabin lamps burning. (_ready resets
	# again, so what runs after the children is unchanged.)
	ClimbLink.walk_extra = 0   # T-565: only a joined map with the harbour mounted widens the bots' walk mask
	# T-580: LoadPump.tick() between the steps of the build lets the loading card above this map draw a frame. Every
	# node that enters the tree is a tick by itself, so these mostly mark the steps that only compute.
	if one_front:
		links = GLData.load_json("res://data/gravelight/world_links.json")
	_reset_world()
	if one_front:
		valley = preload("res://gravelight/world/front_valley.gd").mount(self, links)
		LoadPump.tick(&"valley")
		districts["valley"] = valley
		valley.set_meta(FrontWorld.META, "valley")   # (T-565: what a crate or a district's own script asks: which place am I in)
		preload("res://gravelight/world/front_road.gd").build(self, links.road, valley)
		preload("res://gravelight/world/front_strip.gd").build(self, links)
		LoadPump.tick(&"road and strip")
		# T-565: every further district of the list mounts through its own adapter, then its road is built
		for row: Dictionary in FrontWorld.rows(links):
			if str(row.get("adapter", "")) == "":
				continue
			var mounted: Node3D = (load(str(row.adapter)) as GDScript).call(&"mount", self, links, row)
			if mounted == null:
				continue
			districts[str(row.id)] = mounted
			LoadPump.tick(&"district")
			var road: Dictionary = links.get(str(row.get("road", "")), {})
			if road.has("detail"):
				preload("res://gravelight/world/front_coast_road.gd").build(self, road, mounted)
		start_row = FrontWorld.by_id(links, start_district())
		if int(start_row.get("region", 0)) == 0:
			start_row = {}
	LookGrade.attach_scene(self)   # UPDATE 12 (T-208): the grade's `lights` block before any lamp script caches its energy


# The previous loading scene (including its fade) is gone at this point.
# Cover direct starts too. Deferred environment, light and shadow setup runs under
# black, along with RenderWarm's tiny meshes. Removing this map removes its cover.
# T-580: a map built under the loading card (LoadPump) has the card above this cover. The frames the card draws for
# itself in the middle of the build are not this map's own and are not counted; when the map has drawn its own, the
# card goes first (a short fade to this black), then the cover fades as before.
func _cover_arrival() -> void:
	var layer := CanvasLayer.new()
	layer.name = "ArrivalFade"
	layer.layer = 110
	layer.process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(layer)
	var cover := ColorRect.new()
	cover.color = Color.BLACK
	cover.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(cover)
	cover.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for frame: int in RenderWarm.FRAMES + 1:
		await RenderingServer.frame_post_draw
		while LoadPump.drawing():
			await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
	while not is_instance_valid(player) or not is_instance_valid(player.camera) \
			or get_viewport().get_camera_3d() == null or get_world_3d().environment == null:
		await RenderingServer.frame_post_draw
		if not is_inside_tree():
			return
	var card: LoadingScreen = LoadPump.card as LoadingScreen if is_instance_valid(LoadPump.card) else null
	if card != null:
		await card.lift()
		if not is_inside_tree():
			return
	var tween := layer.create_tween().set_ignore_time_scale(true)
	tween.tween_property(cover, "modulate:a", 0.0, 0.35).set_trans(Tween.TRANS_SINE)
	tween.tween_callback(layer.queue_free)


func _ready() -> void:
	if DisplayServer.get_name() != "headless":
		_cover_arrival()
	GLSettings.activate()
	Game.set_mode(Game.Mode.GRAVELIGHT)
	LookMaterials.apply_library(self)   # UPDATE 19 (T-252): the baked library materials brought up to materials.json
	LookGrade.attach(self)   # UPDATE 12 (T-207): the map's colour grade, data/look/<map_id>.json, on its Environment
	LoadPump.tick(&"look")
	get_tree().paused = false
	_online = Net.is_online() and Net.in_match
	_reset_world()   # (again: T-384 does it in _enter_tree for the children)
	GameState.apply_act_physics(RoundManager.act_block_of(map_id))   # Map 4 Act IV: gravity scale, slides, vacuum (T-112)
	GameState.bot_ids = []
	var bake_only: Array[Node] = get_tree().get_nodes_in_group(&"bake_only")
	for n: Node in bake_only:
		if n is CollisionObject3D:
			(n as CollisionObject3D).collision_layer = 0   # T-125: navmesh-bake footprints (empty crate spots) never block
	NavIslands.strip(self, bake_only)   # T-587: and no navmesh patch is left inside a tall one (Totenhafen's cutter)
	# T-188: the NavBlock round a perk machine / the Crucible / the bench / a crate spot / the bank counter only shapes the
	# baked navmesh (after the loaders below have built the branch and the rooms)
	(func() -> void: ArtCollider.free_blocks_under(get_tree(), self)).call_deferred()
	if _online:
		GameState.player_ids = Net.player_ids()
		GameState.bot_ids = Net.bot_pids()   # online bots (T-138): simulated on the host, puppets on the clients
		var chars: Dictionary = {}
		for opid: int in GameState.player_ids:
			chars[opid] = Net.character_of(opid)
		GameState.characters = chars
	else:
		GameState.player_ids = [1]
		_assign_bots()
		Campaign.on_roster(self)   # arriving by exfil: the same survivors keep their ids (T-033)
	director = ZombieDirector.new()
	director.name = "ZombieDirector"
	director.puppet_mode = _online and Net.is_client()
	director.add_to_group(&"director")
	add_child(director)
	if not nav_zone_bits.is_empty():
		director.configure_navigation(nav_zone_bits, nav_always_bits, zone_adjacency, nav_plain_bits)
	ClimbLink.spawn_all(self, map_id, {} if one_front else nav_zone_bits)   # authored climb volumes from the map's json (MZ, T-041)
	LadderClimb.spawn_all(self, map_id)   # the ladders players climb (T-229), and the zip lines
	ZipLine.spawn_all(self, map_id)
	Horse.spawn_all(self, map_id)   # T-240: the rideable horse (the map json's "horses" rows)
	Motorcycle.spawn_all(self, map_id)   # T-410: the rideable motorcycle (the map json's "motorcycles" rows)
	LoadPump.tick(&"director and climbs")
	if map_id == &"map00_crossroads":
		var hangars := preload("res://gravelight/world/airfield/hangar_refit.gd").new()
		hangars.name = "HangarRefit"
		add_child(hangars)
		ControlTower.build(self)   # T-613
		preload("res://gravelight/world/ride_routes.gd").dress_roads(self)
		preload("res://gravelight/world/c47/impact_detail.gd").break_field_tree(self)
		TownGround.clear(self)   # T-606: the old south edge comes away before its fence is dressed
		preload("res://gravelight/world/fence_detail.gd").dress(self)
		preload("res://gravelight/world/crossroads_markers.gd").install(self)
		var boot_tracks := get_node_or_null("SnowFootprints") as SnowFootprints
		if boot_tracks != null:
			boot_tracks.crash_scar = true
	WallBuy.spawn_all(self, map_id)   # T-412: chalks the map json lists that the saved scene lacks (the Bowie on Map 0)
	Muster.begin_match(_online)   # each human's sidearm and Field Habits for this match (T-079), before they spawn
	_spawn_players()
	LoadPump.tick(&"players")
	if map_id == &"map00_crossroads" and has_node("Gameplay/Door_Krypta") and not skip_deep:
		var deep := preload("res://gravelight/world/inn_deep.gd").new()
		deep.name = "TheDeep"
		add_child(deep)
		HollowTheater.attach(self)   # T-639: the theatre under the town, off the Tally Room and the galleries
	if map_id == &"map00_crossroads" and has_node("Ladders/ChoirFoot"):
		var loft := preload("res://gravelight/world/choir_loft.gd").new()
		loft.name = "ChoirLoft"
		add_child(loft)
	if one_front:
		preload("res://gravelight/world/front_train.gd").build(self, links.train)
		preload("res://gravelight/world/front_express.gd").build(self)
		preload("res://gravelight/world/station_square.gd").build(self)
		preload("res://gravelight/world/front_bomber.gd").build(self, links)
		for key: String in districts:   # (T-565: a further district's own ride, named by its row)
			var ride := str(FrontWorld.by_id(links, key).get("ride", ""))
			if ride != "":
				(load(ride) as GDScript).call(&"build", self, districts[key])
		preload("res://gravelight/world/front_stream.gd").attach(self, links)
		LoadPump.tick(&"rides")
	if one_front:
		StartYards.build(self)   # T-614: the bigger start areas of Kaltenbrunn and Totenhafen (before the walk mesh is cut)
	var silos: SiloField = null
	if map_id == &"map00_crossroads":
		silos = SiloField.build(self)   # T-615: the battery behind the launch clearing (before the walk mesh is cut)
		InnTown.build(self)   # T-603: the great barn, the bank's hall, the stores, the town hall, Bruno (before the walk mesh is cut)
	if map_id == &"map04d_mondlicht":
		MoonRebuild.build(self)   # T-617: the Moon's sky, ground, base and what stands on the plain
	BankBranch.ground(self)   # T-627: the banks' footprints (before the walk mesh is cut)
	if has_node("TheDeep") or one_front or has_node("InnTown") or map_id == &"map01_kaltenbrunn":
		MoonGate.attach(self)   # T-622: under One Front (the Moon's own end: MoonRebuild)
		preload("res://gravelight/world/underground_access.gd").build(self)
	preload("res://gravelight/world/transit_site.gd").finish(self)
	MapState.attach(self, map_id)   # what the minimap / pause map know this match (Update 04, T-065)
	hud = Hud.new()
	add_child(hud)
	hud.setup(player)
	LoadPump.tick(&"hud")
	if one_front:
		preload("res://gravelight/ui/front_travel.gd").install(self)
	pause_menu = PauseMenu.new()
	add_child(pause_menu)
	pause_menu.quit_requested.connect(_to_menu)
	pause_menu.restart_requested.connect(_restart)
	Economy.reset(GameState.player_ids)
	Muster.apply_match_start(players, not Campaign.arriving(map_id))   # Pay Packet Scrip, Field Dressing (T-079)
	GLBus.player_downed.connect(_on_player_downed)
	PerkManager.reset_match()
	Campaign.on_players_spawned(self)   # arriving by exfil: everyone's weapons, Scrip and perks come back (T-033)
	LoadPump.tick(&"match state")
	if _online:
		_apply_coop_egg_slots()
		session = NetMatch.new()
		session.name = "NetMatch"
		add_child(session)
		session.setup(self)
		Net.session = session
		var coop_hud: CanvasLayer = (load("res://gravelight/ui/coop_hud.gd") as GDScript).new() as CanvasLayer
		add_child(coop_hud)
		if Net.is_host() and not GameState.bot_ids.is_empty():
			ensure_online_squad()
	elif not GameState.bot_ids.is_empty():
		_start_bot_session()
	else:
		add_child((load("res://gravelight/ui/coop_hud.gd") as GDScript).new() as CanvasLayer)   # T-304: plain solo has the Scoreboard too (one row)
	SquadSocial.attach(self)   # UPDATE 22 (T-304): gestures, chalk marks, quick chat, the feed, the wheels, the match-start lineup
	var perma: PermaPerks = PermaPerks.attach(self)   # T-635: each player picks two perks before round 1 (begun below)
	JakubCompanion.attach(self)   # the prisoner companion (U02 section 6.2): his cage on Map 0, or he travels with you
	PlayerBot.attach(self)   # player bot mode (T-071): off until F6 / the pause menu / `botmode on` / --botmode
	for late: String in LATE_SCRIPTS:
		load(late)
	GLBus.match_started.emit(map_id)
	LoadPump.tick(&"session")
	BankBranch.perk_spot(self)   # T-586: the bank's own perk spot, before the deal (Ledger Lager is pinned to it)
	if has_node("HollowTheater"):
		(get_node("HollowTheater") as HollowTheater).stock_tonics()
	PerkLayout.attach(self)   # T-251: the tonic machines dealt onto the map's perk spots from the match seed (every peer the same)
	Campaign.restore_flags(self)   # UPDATE 07 (T-114): the acts' carried flags (london_seen, bomb_*, ...)
	BankBranch.attach(self)   # T-136: the savings bank's interest on every map, a branch on Map 0 and Kaltenbrunn
	LoadPump.tick(&"perks and bank")
	WeaponLocker.attach(self)   # T-263: the arms locker (data/gravelight/weapon_locker.json "lockers"); a new match empties it
	Soundtrack.attach(self)   # T-631: the floor radios and the hidden records (data/gravelight/soundtrack.json; every peer, the host picks the songs)
	MapCompanion.attach(self)   # T-135: one more companion per map (after the flags: Jette follows you between acts)
	ReliefSquad.attach(self)   # T-142: relief squads from the map edge (host / offline; clients get puppets)
	ExtraPeople.attach(self)   # T-143: the extra people (miners, a medic, a switchboard operator, a deserter, a widow, a courier)
	LoadPump.tick(&"people")
	Totenhafen.attach(self)   # T-153: Totenhafen's UPDATE 10 systems (tide v2, ballast v2, the drowned, the searchlight, Letzte Fahrt)
	FirstHints.attach(self)   # T-162: first-time hints (once per profile) and the citations' watcher
	EggModeTag.attach(self)   # T-181: the Easter Egg Mode practice tag (EggMode)
	TuningPanel.attach(self)   # T-357: the live tuning panel (F1, gated by GLFeel.panel_allowed) and its TUNING tag
	BoundsGuard.attach(self)   # T-185: anyone far outside the playable space is brought back down
	HorseRound.attach(self)   # T-240: the undead horses' rounds (the map json's "round_bosses" rows)
	KolossRound.attach(self)   # T-409: DER KOLOSS every few rounds (bosses/koloss.json schedule.maps; after the horses: their rounds are taken)
	TotenvogelEncounter.attach(self)   # T-369: the airship boss (bosses/totenvogel.json "map")
	BossParade.attach(self)   # T-601: a boss every round from the sixth on (bosses/parade.json; after every other boss event)
	FlakLine.attach(self)   # T-394: the flak emplacements to buy (flak_line.json "emplacements"; every peer, the host sells)
	LoadPump.tick(&"bosses and flak")
	JetpackZombies.attach(self)   # T-295: the Duesenlaeufer (enemies.json "duesenlaeufer": tagged Gangers in rocket packs; every peer, the host decides)
	if map_id == &"map00_crossroads":
		preload("res://gravelight/world/motorcycle/krad_garage.gd").attach(self)
	if one_front:
		preload("res://gravelight/world/front_armour.gd").attach(self)
		preload("res://gravelight/world/front_war.gd").attach(self)
	elif map_id == &"map00_crossroads":
		var convoy := preload("res://gravelight/world/is2_pass.gd").new()
		convoy.name = "IS2Pass"
		add_child(convoy)
	if one_front:
		ShermanEvent.attach_districts(self)   # T-565: a further district's own raid (the harbour's round 30)
	ShermanEvent.attach(self)   # T-249: the Sherman, rounds 25..35 (the map json's "sherman_event" block; every peer, the host decides)
	LazarusCinema.attach(self)   # T-194: the LAZARUS cutscenes at a match start (every peer; the host decides)
	MatchMoments.attach(self)   # T-402: the match's best moments, this player's own stills (every peer; nothing on the wire)
	LoadPump.tick(&"events")
	for q: String in quest_files:
		QuestManager.load_quest(q)
	if has_node("HollowTheater"):
		QuestManager.load_quest(HollowTheater.QUEST_FILE)   # T-641
	Campaign.restore_quests(self)   # UPDATE 07 (T-114): the egg's progress from the act before
	_init_crate()
	LoadPump.tick(&"quests")
	_spawn_intel.call_deferred()
	ComicPages.attach(self)   # T-582: the pages of this map's loading comic turn up as the rounds go by
	if Campaign.active and not one_front:
		ExfilPoint.spawn(self)   # the campaign's exfil beacon, from this map's json "exfil" block (T-033)
	var extraction := preload("res://gravelight/world/extraction/extraction.gd").new()
	extraction.name = "Extraction"
	add_child(extraction)
	if map_id==&"map00_crossroads" and has_node("Gameplay/RocketLaunch"):
		preload("res://gravelight/world/field_case.gd").populate(self)
		var evacuation := preload("res://gravelight/world/airfield/evac_bomber.gd").new()
		evacuation.name = "EvacBomber"
		add_child(evacuation)
		var desk := preload("res://gravelight/world/rocket/launch_desk.gd").new()
		desk.name = "LaunchDesk"
		add_child(desk)
		if silos != null:
			Barrage.attach(self, silos)   # T-615: round 35
	elif Campaign.active and map_id in [&"map01_kaltenbrunn",&"map02_totenhafen"]:
		preload("res://gravelight/world/rocket/launch_desk.gd").restore_site.call_deferred(self)
	if power_on_at_start:
		GameState.power_on = true
		GLBus.power_activated.emit.call_deferred()
	AudioDirector.start_ambient()
	ZoneAmbience.attach(self)   # T-145: per-zone beds + one-shots when data/gravelight/ambience/<map>.json exists
	_attach_map_ambience()   # UPDATE 10 (contract C1): the living world from data/gravelight/<map>_ambience.json
	LoadPump.tick(&"ambience")
	DayCycle.attach(self)   # T-259: one day every 24 rounds (data/gravelight/day_cycle.json); presentation only
	if one_front:
		preload("res://gravelight/world/front_air.gd").attach(DayCycle.of(self), districts)   # T-566: each district's own air
	Weather.attach(self)   # T-600: snow, wind, fog and storms that change with the rounds (data/gravelight/weather.json); presentation only
	JetHub.attach(self)
	if one_front:
		preload("res://gravelight/world/jet/front_wing.gd").attach(self)   # T-295: the Ho 229's flights (data/gravelight/jet.json "maps")
	FlightView.attach(self)   # T-334: the map drawn for the air while a flight camera looks (data/gravelight/flight_view.json)
	CrucibleRoom.attach(self)   # T-175: the Crucible's room (props, lights, hum, forge fx) from data/gravelight/crucible_rooms.json
	LoadPump.tick(&"air and crucible")
	(func() -> void: LampGlow.attach(self)).call_deferred()   # lamp glass dims with its light (T-057)
	print("[ShadowProxies] %s: %s" % [map_id, str(ShadowProxies.build_all(self))])   # the batches' shadows drawn from a few merged depth meshes (T-070; T-266: every batch container)
	LoadPump.tick(&"shadow proxies")
	LampAudit.attach(self)   # T-616: no lamp shines through the ground, and the strongest cast a shadow
	ShadowBudget.attach(self)   # T-258: only the lamps nearest the camera draw shadows, within the Shadows setting's budget
	var view_tier := str(GLSettings.gfx("gfx_view"))
	var view_factor := DetailRange.factor(view_tier)
	print("[DetailRange] %s: %d cut-offs x%.2f (gfx_view %s)" % [map_id, DetailRange.apply(self, view_factor), view_factor, view_tier])
	LoadPump.tick(&"detail range")
	(func() -> void:
		print("[PropShadows] %s: %s" % [map_id, str(PropShadows.build(self))])   # T-266: one shadow draw per static prop mesh (deferred: after the loaders' props)
		LoadPump.tick(&"prop shadows")
		var ow: OcclusionWalls = OcclusionWalls.attach(self)   # T-266: on Low / Medium rooms behind walls are not drawn
		print("[OcclusionWalls] %s: wanted %s, %s" % [map_id, str(ow.want), str(ow.stats)])).call_deferred()
	(func() -> void: print("[LightRange] %s: %d lamps fade with distance (gfx_view %s)" % [map_id,
		LightRange.apply(self, LightRange.map_end(self,view_tier)), view_tier])).call_deferred()
	if GLSettings.is_compat():   # T-139: the browser / Compatibility profile (no SDFGI / SSIL / SSR / volumetrics, capped shadows)
		print("[WebProfile] %s: %s" % [map_id, str(WebProfile.apply(self))])
		(func() -> void: WebProfile.apply(self)).call_deferred()   # again for what spawns deferred (intel, lamp glow)
	(func() -> void: RenderWarm.run(self)).call_deferred()   # first-use shader stalls paid at load (T-070)
	LoadPump.tick(&"deferred set")
	WorldMemory.restore(self)   # T-622: back in a world the squad left: its doors, zones, power, ruins
	LoadPump.tick(&"memory")
	if auto_rounds and not has_node("PracticeSetup"):
		perma.begin(Campaign.arriving(map_id))
	if _online and Net.is_client():
		session.report_loaded()
		hud.show_banner("Rejoining the match..." if Net.rejoining else "Waiting for the host...", 2.0)
	elif _online and Net.is_host() and GameState.player_ids.size() > 1:
		hud.show_banner("Waiting for everyone to arrive...", 2.0)   # NetMatch calls start_rounds()
	else:
		start_rounds()
		if _online:
			session.begun = true


## The first round's intro timer starts (host / solo).
func start_rounds() -> void:
	RoundManager.start_game(scaled_player_count())
	var lz: Dictionary = LazarusCinema.context(self)   # (read before the arrival is consumed)
	Campaign.on_rounds_started(self)   # arriving by exfil: the round count continues after an arrival grace (T-033)
	if not auto_rounds:
		RoundManager.stop()
	LazarusCinema.on_rounds_started(self, lz)   # T-194: FOURTH DAY / GRAVELIGHT ONE / STAUB; the intro waits for them
	if one_front:
		Campaign.active = false   # T-622: the joined map is no act of the campaign, whichever way one comes to it
	if intro_text != "":
		hud.show_banner(intro_text, 3.5)


## Client: the host says everyone is in.
func on_net_begin() -> void:
	if intro_text != "":
		hud.show_banner(intro_text, 3.5)


## Players the round scaling sees: humans count 1 each, bots a fraction (BotConfig.scaled_player_count).
func scaled_player_count() -> int:
	var bots: int = GameState.bot_ids.size()
	return BotConfig.scaled_player_count(GameState.player_ids.size() - bots, bots, BotConfig.cfg(), int(GLData.table("net").get("max_players", 4)))


## Solo: the bots the menu asked for take the survivors the human didn't pick (ids 2..).
func _assign_bots() -> void:
	var n: int = BotConfig.clamp_bots(BotConfig.cfg(), GameState.bot_count)
	if n <= 0:
		GameState.characters = {}
		return
	GameState.characters = {1: GameState.character_id}
	for ch: StringName in BotConfig.assign_characters([GameState.character_id], n):
		var pid: int = GameState.player_ids.size() + 1
		GameState.player_ids.append(pid)
		GameState.bot_ids.append(pid)
		GameState.characters[pid] = ch


## Solo with bots: the offline session that owns the co-op life-cycle, the co-op HUD, and the squad's brains.
func _start_bot_session() -> void:
	session = NetMatch.new()
	session.name = "NetMatch"
	add_child(session)
	session.setup(self)
	Net.session = session
	session.begun = true
	var coop_hud: CanvasLayer = (load("res://gravelight/ui/coop_hud.gd") as GDScript).new() as CanvasLayer
	add_child(coop_hud)
	squad = BotSquad.new()
	squad.name = "BotSquad"
	add_child(squad)
	squad.setup(self)


## Online host (T-138): the squad that drives the host's bots (the lobby's fill_bots slots, and a dropped client's
## body while it is away). Created on first need; the session already exists.
func ensure_online_squad() -> BotSquad:
	if squad == null:
		squad = BotSquad.new()
		squad.name = "BotSquad"
		add_child(squad)
		squad.setup(self)
	return squad


## A companion joins a solo match that has no bots (U02 section 6.2): the offline session (his downs, revives and
## bleed-out; the human keeps the solo rules) and an empty BotSquad for his brain. No co-op HUD. Returns the squad.
func ensure_companion_session() -> BotSquad:
	if _online:
		return ensure_online_squad() if Net.is_host() else null   # T-138: companions run on the host online
	if session == null:
		session = NetMatch.new()
		session.name = "NetMatch"
		add_child(session)
		session.setup(self)
		Net.session = session
		session.begun = true
	if squad == null:
		squad = BotSquad.new()
		squad.name = "BotSquad"
		add_child(squad)
		squad.setup(self)
	if get_tree().get_first_node_in_group(&"coop_hud") == null:   # T-183: a companion gets a row on the squad panel in solo too
		add_child((load("res://gravelight/ui/coop_hud.gd") as GDScript).new() as CanvasLayer)
	return squad


func _spawn_players() -> void:
	var local_pid: int = Net.local_player_id() if _online else 1
	for pid: int in GameState.player_ids:
		var p: Player = Player.new()
		p.player_id = pid
		p.is_local = pid == local_pid
		p.is_bot = GameState.is_bot(pid) and not (_online and Net.is_client())   # a client sees the host's bots as puppets
		p.name = "Player%d" % pid
		add_child(p)
		p.global_transform = spawn_transform(pid)
		players[pid] = p
		if p.is_local:
			player = p
		if _online or p.is_bot or not GameState.bot_ids.is_empty():
			var rp: RevivePoint = RevivePoint.new()

			rp.name = "Revive"
			rp.owner_player = p
			p.add_child(rp)
	if player == null:   # can't happen, but never leave the map without a camera
		player = players[GameState.player_ids[0]]


## Spawn marker for a player id: PlayerSpawn<pid> when the map has one, else the first marker.
func spawn_transform(pid: int) -> Transform3D:
	var gate: Variant = MoonGate.arrival(self, pid)   # T-622: the squad comes in by the Moon Gate
	if gate != null:
		return gate as Transform3D
	if one_front and not valley_start and not start_row.is_empty():   # T-565: a start in a district of the list (the harbour)
		var places: Array = start_row.spawns
		var at: Array = places[clampi(GameState.player_ids.find(pid), 0, places.size() - 1)]
		var home: Node3D = districts.get(str(start_row.id))
		return home.global_transform * Transform3D(Basis(Vector3.UP, deg_to_rad(float(start_row.get("spawn_yaw", 0.0)))), Vector3(at[0], at[1], at[2]))
	if one_front and valley_start:
		var starts: Array = links.valley_spawns
		var s: Array = starts[(pid - 1) % starts.size()]
		return valley.global_transform * Transform3D(Basis.IDENTITY, Vector3(s[0],s[1],s[2]))
	var spawns: Array[Node] = get_tree().get_nodes_in_group(&"player_spawns")
	if spawns.is_empty():
		var n: Node3D = get_node_or_null("PlayerSpawn1") as Node3D
		return n.global_transform if n != null else Transform3D.IDENTITY
	var want: String = "PlayerSpawn%d" % pid
	for s: Node in spawns:
		if s.name == want:
			return (s as Node3D).global_transform
	return (spawns[(pid - 1) % spawns.size()] as Node3D).global_transform


## Co-op: each player's own profile decides their Map 1 egg reward (the roster carries it), D-069: one more perk to
## pick before round 1 (T-635; it was a slot over the cap while there was one).
func _apply_coop_egg_slots() -> void:
	if not Net.is_host() or (not one_front and map_id != &"map01_kaltenbrunn"):
		return
	for pid: int in GameState.player_ids:
		if bool((Net.roster.get(pid, {}) as Dictionary).get("egg_slot", false)):
			PerkManager.add_bonus_slot(pid)


## The story-prop / intel key of a map that keeps it in its json ("map_key", Map 4's acts: "4a".."4d"); "?" when none.
static func json_map_key(id: StringName) -> String:
	var path: String = "res://data/gravelight/%s.json" % String(id).get_slice("_", 0)
	if not FileAccess.file_exists(path):
		return "?"
	return str(GLData.load_json(path).get("map_key", "?"))


## 3-5 Intel Archive pickups per match at random reachable spots inside the map's zones (not already found).
## Intel is personal: in co-op every peer places and finds its own (IntelPickup.net_local).
## Rows marked "placement": "fixed" (LORE.md section 13.1) are hand-placed StoryProps instead, always present.
func _spawn_intel() -> void:
	if map_id == &"test_range" or map_id == &"test_gym":
		return
	var map_key: String = "0" if map_id == &"map00_crossroads" else ("1" if map_id == &"map01_kaltenbrunn" else ("2" if map_id == &"map02_totenhafen" else json_map_key(map_id)))
	StoryProp.spawn_all(self, map_key)
	var pool: Array = []
	for row: Dictionary in GLData.load_json("res://data/gravelight/intel.json").get("intel", []):
		var m: String = str(row.get("map", ""))
		var id: String = str(row["id"])
		if str(row.get("placement", "")) in ["fixed", "companion", "quest"]:   # companion: filed by Jakub (his letter); quest: filed by a quest step (T-156) or an egg (T-153); never spawned
			continue
		if (m == map_key or m == "all") and not ProfileSave.has_intel(id):
			if id == "INT_GEN_02" and ProfileSave.dossier_level(&"peg") < 5:
				continue
			pool.append(row)
	pool.shuffle()
	# Switching scenes can detach this map during any navigation wait.
	# Never query a released world or request another frame after detachment.
	for frame: int in 2:
		if not is_inside_tree():
			return
		await get_tree().physics_frame
	if not is_inside_tree():
		return
	var rid: RID = get_world_3d().navigation_map
	# T-255 (the owner's screenshot of Map 0's taproom: a violet light on the floor in the north-west corner): the
	# navigation map takes its regions a few frames after the map enters the tree, and until it has them
	# map_get_random_point answers (0, 0, 0) (and map_get_closest_point too, whatever the iteration id says). Two
	# physics frames were not enough, so every pickup of the match went to the map's origin, which on Map 0 is inside
	# the taproom's corner walls: their glints shone out of the wall and nobody could see the pickups. Wait until the
	# map answers with a real point, and never take the origin.
	var waited: int = 0
	while waited < 600 and NavigationServer3D.map_get_random_point(rid, 0x7FFFFFFF, true) == Vector3.ZERO:
		await get_tree().physics_frame
		if not is_inside_tree():
			return
		waited += 1
	if not is_inside_tree() or player == null or waited >= 600:
		return
	var count: int = mini(pool.size(), randi_range(3, 5))
	var placed: int = 0
	var tries: int = 0
	while placed < count and tries < 200:
		tries += 1
		var p: Vector3 = NavigationServer3D.map_get_random_point(rid, 0x7FFFFFFF, true)
		if p == Vector3.ZERO or NavigationServer3D.map_get_closest_point(rid, p).distance_squared_to(p) > 0.04:
			continue
		if ZoneVolume.zone_at(get_tree(), p) == &"" or p.distance_to(player.global_position) < 6.0:
			continue
		var row: Dictionary = pool[placed]
		var n: IntelPickup = IntelPickup.new()
		n.intel_id = StringName(str(row["id"]))
		n.title = str(row.get("title", "Intel"))
		n.kind = str(row.get("type", "DOC"))
		n.name = "Intel_%s" % str(row["id"])
		add_child(n)
		# (the navmesh floats a cell above the floor it was baked from: lay the pickup on the floor under the point)
		var hit: Dictionary = get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP * 0.2, p + Vector3.DOWN * 1.0, 1))
		n.global_position = hit["position"] if not hit.is_empty() else p
		placed += 1


func _init_crate() -> void:
	var spots: Array = get_tree().get_nodes_in_group(&"crate_spots")
	if spots.is_empty():
		return
	spots.sort_custom(func(a: Node, b: Node) -> bool: return int(a.get("spot_index")) < int(b.get("spot_index")))
	if not (_online and Net.is_client()):
		CrateManager.choose_start(spots)   # a client gets the spot from the host's state
	for s: Node in spots:
		s.call("refresh")


func _exit_tree() -> void:
	if one_front:
		ClimbLink.walk_extra = 0
	if one_front and is_same(GameState.world_links,links):
		GameState.world_links = {}
	RoundManager.stop()
	AudioDirector.stop_all_music()
	if GLBus.player_downed.is_connected(_on_player_downed):
		GLBus.player_downed.disconnect(_on_player_downed)
	if session != null:
		session.shutdown()


func _player_spawn() -> Node3D:
	var spawns: Array[Node] = get_tree().get_nodes_in_group(&"player_spawns")
	if spawns.is_empty():
		return get_node_or_null("PlayerSpawn1") as Node3D
	return spawns[0] as Node3D


func _on_player_downed(pid: int) -> void:
	if not Net.is_authority():
		return   # a client hears this relayed from the host, which already decided
	if JakubCompanion.is_companion_pid(pid) or MapCompanion.is_companion_pid(pid):
		if session != null:
			session.coop_downed(pid)   # a companion's own bleed-out clock, in solo too (he is no player)
		return
	# Solo Second Wind: self-revive and keep the other perks.
	if GameState.is_solo() and PerkManager.try_self_revive(pid):
		player.begin_self_revive(float(GLData.table("player").get("self_revive_seconds", 3.5)))
		return
	if not GameState.is_solo() and session != null:
		session.coop_downed(pid)   # co-op: perks lost, bleed-out clock, game over when nobody is standing
		return
	PerkManager.on_player_downed(pid)
	for n: Node in get_tree().get_nodes_in_group(&"players"):
		if (n as Player).is_alive() and not (n as Player).is_companion:
			return   # (a companion standing never keeps a solo match going)
	_game_over()


## One departure can win, even if two ballots complete in one physics tick.
func claim_departure(provider: Node) -> bool:
	if departure != null or GameState.phase != GameState.Phase.PLAYING:
		return false
	departure = provider
	return true


func _game_over() -> void:
	if departure != null and not GameState.stats.get("evacuated", false):
		return
	if GameState.phase == GameState.Phase.GAME_OVER:
		return
	var st: Dictionary = GameState.stats.duplicate()
	st[&"players"] = GameState.player_stats.duplicate(true)   # T-144: the ledger's per-player rows
	st["squad_orders"] = ProfileSave.squad_state()   # UPDATE 22 (T-300): the final Squad Order totals, for every peer to credit
	if session != null and Net.is_host():
		Net._rpc_game_over.rpc(st, GameState.elapsed_seconds())
	show_game_over(st, GameState.elapsed_seconds())


## Ends the match on this peer (the host's call, or the host's word on a client).
func show_game_over(stats: Dictionary, elapsed: float) -> void:
	if GameState.phase == GameState.Phase.GAME_OVER:
		return
	GameState.phase = GameState.Phase.GAME_OVER
	ProfileSave.squad_apply(stats.get("squad_orders", {}))   # a client takes the host's final totals before the match is committed
	RoundManager.stop()
	AudioDirector.stop_all_music()
	if bool(stats.get("evacuated",false)):
		if is_instance_valid(departure) and departure.has_method("release_controls"):
			departure.call("release_controls")
	else:
		AudioDirector.play_stinger("game_over", 0.0)
	GLBus.game_over.emit(stats)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var go: AfterAction = AfterAction.new()   # UPDATE 22 (T-305): the squad report replaces the game-over summary
	add_child(go)
	go.show_stats(stats, display_name, elapsed)
	go.restart_requested.connect(_restart)
	go.menu_requested.connect(_to_menu)
	go.leave_requested.connect(_leave_after_vote)   # T-303
	if _online and Net.is_host():
		Net.play_again_open()   # UPDATE 22 (T-303): the squad votes Play again / Back to lobby / Leave


func _restart() -> void:
	get_tree().paused = false
	if _online:
		if Net.is_host():
			Net.start_match(Net.map_scene)   # everyone again, same map
		return
	get_tree().reload_current_scene()


func _to_menu() -> void:
	get_tree().paused = false
	GameState.phase = GameState.Phase.MENU
	if _online:
		if Net.is_host():
			Net.return_to_lobby()   # everyone back to the lobby
			return
		Net.leave("")
	get_tree().change_scene_to_file("res://gravelight/ui/main_menu.tscn")


## T-303: this player voted Leave at the end of an online match: Lobbies leaves (after the ballot went out), then the
## main menu.
func _leave_after_vote() -> void:
	get_tree().create_timer(0.45, true, false, true).timeout.connect(func() -> void:
		if not is_inside_tree():
			return
		get_tree().paused = false
		GameState.phase = GameState.Phase.MENU
		if Net.is_online():
			Lobbies.leave()
		get_tree().change_scene_to_file("res://gravelight/ui/main_menu.tscn"))


## UPDATE 10 contract C1: every map may have a living-world file next to Map 0's (`<prefix>_ambience.json`, where the
## prefix is the map id up to its first underscore: map01, map02, map04a...). Map 0's scene already carries its own
## MapAmbience node from gen_map00 (config_path map00_ambience.json), so this only adds one when the scene has none and
## the file exists. Presentation only: MapAmbience never touches gameplay.
func _attach_map_ambience() -> void:
	if get_node_or_null(^"MapAmbience") != null:
		return
	var prefix: String = str(map_id).get_slice("_", 0)
	var path: String = "res://data/gravelight/%s_ambience.json" % prefix
	if not ResourceLoader.exists(path) and not FileAccess.file_exists(path):
		return
	var amb: MapAmbience = MapAmbience.new()
	amb.name = "MapAmbience"
	amb.config_path = path
	add_child(amb)

