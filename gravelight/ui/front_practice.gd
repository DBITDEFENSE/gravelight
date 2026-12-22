extends Node
## Play.bat rehearsals inherit the real map. This child also runs on a pause
## menu restart. Normal One Front starts use MenuCharacter and never add it.
const Bell := preload("res://gravelight/world/deep_bell.gd")
const LESSONS := {
	"Bell boss gallery": [
		["I   The Cantor", "cantor", "Ring the Chapel bell. Leave the lane before its second pulse."],
		["II   The Rail Warden", "warden", "Ring the Sidings bell. Sidestep the charge and break the arm knot."],
		["III   The Last Toll", "toll", "Ring the Bottom bell. Find dry ground inside the moving wave."]
	],
	"Tank test": [
		["Tiger", "tiger", "Crossroads runway. Circle behind the tank to hit the rear plate."],
		["IS-2", "is2", "Kaltenbrunn runway. Clear the marked blast area before it fires."]
	],
	"Train & road test": [
		["Board the express", "express", "Climb to the platform and hold Use at a coach gate. The squad shares one fare."],
		["Drive to Kaltenbrunn", "drive", "Ride the motorcycle. Stop at the gates and hold Use to pay."]
	],
	"Air travel test": [
		["Squad bomber", "bomber", "Use the radio. One squadmate boards with you. Take a turret on the crossing."],
		["Ho 229 fighter", "fighter", "Fly the repaired wing to Kaltenbrunn with a bot on your wing."]
	],
}
const BELLS := ["cantor", "warden", "toll"]
const AIR := ["bomber", "fighter"]
const BELL_MAP := "res://gravelight/maps/practice_bell.tscn"
const FRONT_MAP := "res://gravelight/maps/practice_front.tscn"
static var choice := ""
var map: MapRoot
var p: Player
var cfg := GLData.load_json("res://data/gravelight/front_practice.json")


static func launch(tree: SceneTree, lesson: String) -> void:
	if Net.is_online():
		return
	choice = lesson
	Campaign.reset()
	GameState.bot_count = 1 if lesson in AIR or lesson == "express" else 0
	GameState.bot_ai_mode = "off"
	LazarusCinema.skip_next = true
	LoadingScreen.go(tree, BELL_MAP if lesson in BELLS else FRONT_MAP, "map00_crossroads",
		"Practice only. Restart to try again or leave through the pause menu.")


func _ready() -> void:
	map = get_parent() as MapRoot
	GLBus.match_started.connect(_start, CONNECT_ONE_SHOT)


func _start(_map_id: StringName) -> void:
	# The profile autoload has opened this match. Disable tracking before any
	# equipment, scripted door or fight event. Keep the user's real profile.
	ProfileSave.mark_practice()
	p = map.player
	map.get_node("Gameplay/InnOpening").cancel()
	# Wait for both the navigation server and the collision space to publish
	# the new map, especially the approach lanes for the heavy tank.
	for i in 4:
		await get_tree().physics_frame
	if not map.one_front:
		_bell(maxi(0, BELLS.find(choice)))
		return
	map.get_node("Gameplay/Door_Airfield").open()
	map.get_node("Kaltenbrunn/Gameplay/Door_RailYard").open()
	if choice in ["express", "drive"]:
		_surface()
	elif choice in AIR:
		_air()
	else:
		_armour("is2" if choice == "is2" else "tiger")


func _place(who: Player, at: Vector3) -> void:
	who.global_position = at
	who.velocity = Vector3.ZERO
	who.reset_physics_interpolation()


func _face(at: Vector3, pitch: float) -> void:
	p.look_at(Vector3(at.x, p.global_position.y, at.z))
	p.set_look_pitch(pitch)
	p.reset_physics_interpolation()


func _bell(index: int) -> void:
	for zone in [&"GALLERIES", &"WORKINGS", &"BOTTOM"]:
		GameState.open_zone(zone)
	for i in index:
		GameState.set_flag(Bell.Guardian.CLEARED[i])
	GameState.set_flag(&"deep_lit_once")
	if index == 2:
		GameState.set_flag(&"deep_cache")
	var altar: Bell = map.get_node("TheDeep").bells[index]
	var offset := (Vector3.BACK if index == 2 else altar.global_basis.z) * float(cfg.altar_approach_m[index])
	_place(p, altar.global_position + offset)
	_face(altar.global_position, float(cfg.altar_pitch))
	p.weapons.give_weapon(&"thompson_up")
	map.hud.show_banner("PRACTICE   /   Ring the bell when ready", float(cfg.banner_s))


func _armour(model: String) -> void:
	_place(p, ClimbLink._v3(cfg.tank_positions[model]))
	p.weapons.give_weapon(&"thompson_up")
	p.weapons.give_weapon(&"panzerschreck_up")
	var tank := map.get_node("FrontArmour") as Node3D
	if tank.start(model):
		_face(tank.global_position, 0.0)
	else:
		map.hud.show_banner("No clear tank lane. Restart to try again.", float(cfg.retry_s))


func _surface() -> void:
	map.front_arrival(0, false)
	var line = map.get_node("FrontExpress")
	var gate_costs: Array = map.links.road.costs
	Economy.grant_raw(p.player_id, int(gate_costs[0]) + int(gate_costs[1]) + 2 * int(line.link.cost))
	if choice == "express":
		# T-567: the lesson starts at the foot of the platform's stair, looking up it
		var stage: Dictionary = line.cfg.stages[0]
		_place(p, ClimbLink._v3(stage.seam[1]) + Vector3.UP * 0.05)
		_face(ClimbLink._v3(stage.flights[0].head), float(cfg.stair_pitch))
		map.hud.show_banner("PRACTICE   /   Hold Use at a coach gate", float(cfg.banner_s))
	else:
		var bike := map.get_node("Motorcycles/KradInnStation") as Motorcycle
		_place(p, bike.global_position + Vector3.LEFT * 1.3)
		_face(bike.global_position, float(cfg.bike_pitch))
		map.hud.show_banner("PRACTICE   /   Stop at each barrier and hold Use", float(cfg.banner_s))
	for ally: Player in map.players.values():
		if ally.is_bot:
			_place(ally, p.global_position + ClimbLink._v3(cfg.wingmate_offset))


func _air() -> void:
	for zone in [&"GROUNDS", &"SCHNEISE", &"FLUGFELD", &"HALLE_EINS", &"HALLE_ZWEI"]:
		GameState.open_zone(zone)
	var hub := JetHub.find(get_tree())
	var jet: Ho229Airframe = hub.front.jet
	for part in Ho229Airframe.PARTS:
		jet.install(part, true)
	var transport = map.get_node("FrontBomber")
	Economy.grant_raw(p.player_id, int(cfg.flight_fares) * int(transport.link.cost))
	if choice == "bomber":
		_place(p, transport.platforms[0])
		p.rotation.y = 0.0
		p.set_look_pitch(float(cfg.bomber_pitch))
		p.reset_physics_interpolation()
		map.hud.show_banner("PRACTICE   /   Use the radio to board", float(cfg.banner_s))
	else:
		_place(p, hub.front.exit_point(0))
		_face(jet.global_position, float(cfg.fighter_pitch))
		map.hud.show_banner("PRACTICE   /   Board the Ho 229 to lead your wing", float(cfg.banner_s))
	for ally: Player in map.players.values():
		if ally.is_bot:
			_place(ally, p.global_position + ClimbLink._v3(cfg.wingmate_offset))
