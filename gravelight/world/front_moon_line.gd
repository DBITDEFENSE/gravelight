extends Interactable
## T-585 (the owner: "add a route from the spur where the train activates its rocket boosters and blasts to the
## moon map, only after round 37"; since T-621 "Make the rocket train available at round 25"): the Moon line. Kaltenbrunn's spur runs on past its end, north of the east
## strip's apron and up a launch ramp. Until round 24 is over the gate is shut and the lever on the platform only
## says so. From round 25 the gate's beam is hoisted, both engines carry two boosters over the boiler, and the
## lever answers: with the Express idle at Kaltenbrunn every living player holds it, standing at it (the
## evacuation bomber's rule), and the train lights its boosters, runs up the ramp and flies at the Moon. The squad
## arrives on Mondlicht with everything it carried, one round on, as from a campaign exfil (Campaign.snapshot,
## Campaign.travel); the match on the joined map is over.
## This node is the lever. The host decides (the votes, the departure, the change of map); every machine plays the
## launch for itself from the one call that starts it. The rails, the numbers, the cameras and the words are
## data/gravelight/front_express.json "moon"; the shapes are front_moon_art.gd.
## T-589 (the owner: "make a cutscene with Higgsfield if needed"): the launch ends in white, and out of the white
## comes the flight: a film of the train above the cloud, crossing to the Moon and running in at the landing dome
## (assets/video/cutscenes/moon_flight.ogv, cut by tools/trailer/moon_flight.py; "flight" in the data), played by
## CinemaVideo on this node's own clock. The map changes when it ends, in black. A machine without the clip (a
## checkout without the large files, the browser build) goes straight from the white to the Moon, as before.
const Art := preload("res://gravelight/world/front_moon_art.gd")
const Stock := preload("res://gravelight/world/front_express_art.gd")
const Track := preload("res://gravelight/world/front_train_art.gd")
const Train := preload("res://gravelight/world/front_train.gd")
const COUNT_FLAG := &"moon_count"

## Tests and tools: the launch runs this many times faster (1: real time).
static var speed := 1.0

var service   # the Express (front_express.gd Service)
var map: MapRoot
var spec: Dictionary
## The way on from the end of the main line: the rails to the lip (its first `rail_m` metres), then the way the
## train flies. While it launches, the stock is posed on the main line up to its end and on this curve past it.
var flight: Curve3D
var rail_m := 0.0
## Metres along the main line: its end, and where the coaches' middle stands at Kaltenbrunn.
var end_m := 0.0
var stand_m := 0.0
var open := false
var votes := {}
var departing := false
## How far the train has run since the boosters lit (-1: it is not launching).
var run_m := -1.0
var _t := 0.0
var _tick := 0.0
var _shot := -1
var _payload: Dictionary = {}
var _cam: Camera3D
var _gate: Node3D
var _parts: Dictionary = {}
var _pods: Array[Node3D] = []
var _layer: CanvasLayer
var _white: ColorRect
var _title: Label
var _roar: AudioStreamPlayer
var _hidden: Dictionary = {}
var _marks: Array[Node3D] = []
var _was: Dictionary = {}
var _said: Dictionary = {}
var _clip := ""   # the flight's film, when this machine has it
var _film: CinemaVideo
var _skip: Label
var _held := 0.0


## The Moon line for the Express `service`, whose main line and buffer are laid: the lever, added under it.
static func raise(service: Node3D) -> Node3D:
	var line := new()
	line.name = "MoonLine"
	line.service = service
	line.map = service.map
	line.spec = service.cfg.moon
	var at: Dictionary = line.spec.lever
	line.position = ClimbLink._v3(at.at)
	line.rotation.y = deg_to_rad(float(at.yaw))
	line.interact_size = Vector3(1.4, 2.0, 1.4)
	line.interact_offset = Vector3(0, 1.0, 0)
	service.add_child(line)
	return line


## Is the line open in round `round_n`? Only once round `after` is over.
static func is_open(round_n: int, after: int) -> bool:
	return round_n > after


## The way on from `from` (the main line's last point): {flight, rail}: the curve (see `flight`) and how many
## metres of it are rails. `bake_m`: as Train.curve takes it (the Express's stock rides this curve too).
static func lay(from: Vector3, spec: Dictionary, bake_m := 0.35) -> Dictionary:
	var knots: Array = [[from.x, from.y, from.z]]
	knots.append_array(spec.track)
	var lip := ClimbLink._v3(knots[knots.size() - 1])
	knots.append_array(spec.sky)
	var curve := Train.curve(knots, bake_m)
	return {"flight": curve, "rail": curve.get_closest_offset(lip)}


## Metres the train has run `t` seconds after the lever: none until the boosters burn full (ignite_s), then
## accel_mps2 up to top_mps.
static func run_at(t: float, launch: Dictionary) -> float:
	var burn := t - float(launch.ignite_s)
	if burn <= 0.0:
		return 0.0
	var a := float(launch.accel_mps2)
	var full := float(launch.top_mps) / a
	if burn <= full:
		return 0.5 * a * burn * burn
	return 0.5 * a * full * full + float(launch.top_mps) * (burn - full)


## How hard the boosters burn `t` seconds after the lever (0..1): they light a second in and are full at ignite_s.
static func burn_at(t: float, launch: Dictionary) -> float:
	return clampf((t - 1.0) / maxf(0.1, float(launch.ignite_s) - 1.0), 0.0, 1.0)


## The shot that is on `t` seconds after the lever: its index in `shots` (the last one whose `t` has come).
static func shot_at(t: float, shots: Array) -> int:
	var on := 0
	for i in shots.size():
		if t >= float((shots[i] as Dictionary).t):
			on = i
	return on


## Is `path` a film this machine can play: an Ogg file of some size? (A checkout without the large files has a
## few lines of text under the clip's name; a build may leave the clip out.)
static func clip_ready(path: String) -> bool:
	if path == "" or not FileAccess.file_exists(path):
		return false
	var f := FileAccess.open(path, FileAccess.READ)
	return f != null and f.get_length() >= 4096 and f.get_buffer(4).get_string_from_ascii() == "OggS"


## The words under the flight's film `t` seconds into it: the key in `text` of the last title whose `t` has
## come ("" before the first).
static func flight_title(t: float, titles: Array) -> String:
	var key := ""
	for title: Dictionary in titles:
		if t >= float(title.t):
			key = str(title.title)
	return key


## What lies over the flight's film `t` seconds into it: [white, black], each 0..1. The film comes out of the
## launch's white over in_s and goes to black over its last out_s; the black then stays until the map changes.
static func flight_cover(t: float, flight: Dictionary) -> Array[float]:
	var into := clampf(t / maxf(0.01, float(flight.in_s)), 0.0, 1.0)
	var out := clampf((t - (float(flight.seconds) - float(flight.out_s))) / maxf(0.01, float(flight.out_s)), 0.0, 1.0)
	return [(1.0 - into) if out <= 0.0 else 0.0, out]


## A camera carried by the train: `ride` is [metres ahead of the car's middle, metres above its rails, metres to
## the right of its way], in the frame of `car` as it runs toward `ahead`.
static func ride_point(car: Transform3D, ahead: Vector3, ride: Array) -> Vector3:
	var fwd := car.basis.x.normalized() * (1.0 if car.basis.x.dot(ahead) >= 0.0 else -1.0)
	var up := car.basis.y.normalized()
	return car.origin + fwd * float(ride[0]) + up * float(ride[1]) + fwd.cross(up).normalized() * float(ride[2])


func _ready() -> void:
	super._ready()
	end_m = service.path.get_baked_length()
	stand_m = service.stop_u(1)
	var laid := lay(service.path.sample_baked(end_m), spec, service.path.bake_interval)
	flight = laid.flight
	rail_m = float(laid.rail)
	# the ramp: the viaduct's own deck on the rails (its bents are ours), drawn from further off
	var far := (service.cfg as Dictionary).duplicate()
	far["bridge_draw_m"] = float(spec.tower.draw_m)
	Stock.bridge(service, flight, far, 0.0, "MoonRamp", [[-INF, -INF, INF, INF]], Callable(), [], rail_m)
	_parts = Art.lever(self, spec.text)
	for engine: Node3D in [service.engine, service.tail]:
		var pods := Art.pods(engine, spec, float(service.cfg.bridge_draw_m))
		if engine == service.tail:
			pods.rotation.y = PI   # the engine at the back faces the other way: its boosters point up the line too
		Art.trail(pods, spec)
		_pods.append(pods)
	# the rails run on where the buffer stop stood: a gate takes its place, shut until the line opens
	var buffer := service.get_node_or_null("Buffer") as Node3D
	if buffer != null:
		buffer.visible = false
	var ground := func(p: Vector3) -> float: return LandscapeTerrain.ground_height(p.x, p.z)
	_gate = Art.gate(service, Track.pose(service.path, service.path.get_baked_length() - 0.2), spec, ground)
	Art.towers(service, flight, rail_m, spec, ground)
	open = is_open(RoundManager.current_round, int(spec.after_round))
	_show_open(false)
	GLBus.round_started.connect(_on_round)


func _on_round(round_number: int, _special: bool) -> void:
	if not open and is_open(round_number, int(spec.after_round)):
		open = true
		_show_open(true)


## The line as it stands shut or open: the gate's beam, the boosters on the engines, the lever's board, lamp and
## handle. `news`: it has just opened in front of the players (the beam is hoisted, the HUD and the conductor say so).
func _show_open(news: bool) -> void:
	var words: Dictionary = spec.text
	for pods: Node3D in _pods:
		pods.visible = open
	(_parts.state as Label3D).text = str(words.sign_open if open else words.sign_shut)
	(_parts.state as Label3D).modulate = SurfaceText.tone(Color("a8f5c0") if open else Color("ff9d8a"), SurfaceText.PAINT)
	(_parts.lamp as MeshInstance3D).material_override = Mats.get_mat("lamp_green" if open else "lamp_red_lit")
	(_parts.handle as Node3D).rotation.x = deg_to_rad(-30.0 if not open else 0.0)
	var lift := float(spec.gate.lift_m) if open else 0.0
	if news:
		create_tween().tween_property(_gate, "position:y", lift, float(spec.gate.lift_s)).set_trans(Tween.TRANS_SINE)
	else:
		_gate.position.y = lift
	_mark()
	if not open or not news:
		return
	AudioDirector.play_3d(str(spec.launch.whistle), global_position + Vector3.UP * 2.0)
	if map != null and map.hud != null:
		map.hud.show_banner(str(words.opened), 5.0)
	if service.conductor != null:
		service.conductor.speak(str(words.conductor_open))


## The open line's mark on the squad's maps: once, as soon as the match has its map state (a match begun past
## round 24 opens the line before it has one, so the lever's tick asks again).
func _mark() -> void:
	if not open or _said.has("marker"):
		return
	if Minimap.add_marker({"pos": global_position, "kind": "exfil", "label": str(spec.text.marker), "color": Color("c9b8ff"), "owner": 0, "target": "any"}) >= 0:
		_said["marker"] = true


## Every living human who is still playing: the ones who must hold the lever.
func needed() -> Array[int]:
	var ids: Array[int] = []
	for pid: int in GameState.human_ids():
		var member: Player = map.players.get(pid)
		if member != null and member.is_alive() and not member.spectating:
			ids.append(pid)
	return ids


## The Express stands idle at Kaltenbrunn: only then can it be sent up the ramp.
func train_ready() -> bool:
	return service.state == &"idle" and int(service.dock) == 1


func can_interact(p: Player) -> bool:
	return open and not departing and train_ready() and p != null and p.is_alive() and not p.is_bot and not p.spectating \
		and p.carry == null and GameState.phase == GameState.Phase.PLAYING


func get_prompt(p: Player) -> String:
	var words: Dictionary = spec.text
	if not open:
		return str(words.shut) % int(spec.after_round)
	if departing:
		return ""
	if not train_ready():
		return str(words.away)
	if not can_interact(p):
		return ""
	return str(words.ready) % [prompt_key(&"interact"), int(GameState.flags.get(COUNT_FLAG, 0)), needed().size()]


func hold_time(_p: Player) -> float:
	return float(spec.lever.hold_s)


func interact(p: Player) -> void:
	if not Net.is_authority() or not can_interact(p) or p.global_position.distance_to(global_position) > float(spec.lever.reach_m):
		return
	votes[p.player_id] = true
	_check()


## The host: whoever walked away or fell no longer counts; when everyone who must has voted, the train goes.
func _check() -> void:
	var party := needed()
	for pid: int in votes.keys():
		if not party.has(pid) or (map.players[pid] as Player).global_position.distance_to(global_position) > float(spec.lever.reach_m) + 1.0:
			votes.erase(pid)
	if int(GameState.flags.get(COUNT_FLAG, 0)) != votes.size():
		GameState.set_flag(COUNT_FLAG, votes.size())
	if votes.is_empty() or party.size() != votes.size() or departing or not train_ready() or GameState.phase != GameState.Phase.PLAYING:
		return
	var target := StringName(str(spec.target))
	if not Campaign.scene_exists(target) or not map.claim_departure(self):
		return
	var payload := Campaign.snapshot(map, target, "")
	var errors := Campaign.validate_payload(payload, GLData.table("weapons"))
	if not errors.is_empty():
		push_warning("[moon] payload: %s" % ", ".join(errors))
	RoundManager.stop()
	if map.director != null:
		map.director.kill_all(true)
	print("[moon] the Express leaves Kaltenbrunn for %s after round %d" % [target, RoundManager.current_round])
	Net.mirror(self, &"_blast", [payload])
	_blast(payload)


## Every machine: the match here is over and the launch plays. Nobody can be hurt or steer, the squad is aboard
## (their figures are put away), the HUD makes room, and the cameras take over until the map changes.
func _blast(payload: Dictionary) -> void:
	if departing:
		return
	if not Net.is_authority():
		map.claim_departure(self)
	departing = true
	_payload = payload
	_was = {"god": GameState.god_mode, "input": GameState.input_blocked}
	GameState.god_mode = true
	GameState.input_blocked = true
	Campaign.carry = payload
	var target := StringName(str(payload.get("to", spec.target)))
	ProfileSave.unlock_map(target)
	Campaign.preload_next(target)
	for bot: Node in get_tree().get_nodes_in_group(&"bots"):
		var brain := bot.get_node_or_null("Brain")
		if brain != null:
			brain.set_physics_process(false)
	for member: Variant in map.players.values():
		if member is Node3D and (member as Node3D).visible:
			(member as Node3D).visible = false
			_marks.append(member as Node3D)
	_hide_hud()
	for car: Node in [service.engine, service.tail, service.art.cars[0], service.art.cars[1], service.wagons[0][0], service.wagons[1][0]]:
		for part: Node in car.find_children("*", "GeometryInstance3D", true, false):
			(part as GeometryInstance3D).visibility_range_end = 0.0   # the train is watched from far off as it climbs
	# the boosters face the way the train leaves: the engine at the back carries its own the other way round
	var ahead := (flight.sample_baked(2.0) - flight.sample_baked(0.0)).normalized()
	for pods: Node3D in _pods:
		pods.visible = true
		pods.rotation.y = 0.0 if (pods.get_parent() as Node3D).global_transform.basis.x.dot(ahead) > 0.0 else PI
	var aim: Dictionary = spec.disc
	var far := flight.get_baked_length()
	var heading := (flight.sample_baked(far) - flight.sample_baked(far - 30.0)).normalized()
	Art.disc(map, flight.sample_baked(rail_m) + heading * float(aim.ahead_m), float(aim.radius_m), Color(str(aim.color)), flight.sample_baked(0.0))
	_cam = Camera3D.new()
	_cam.name = "MoonCamera"
	_cam.far = 6000.0
	map.add_child(_cam)
	_layer = CanvasLayer.new()
	_layer.layer = 90
	_layer.name = "MoonCard"
	add_child(_layer)
	_title = Label.new()
	_title.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_WIDE)
	_title.offset_top = -170.0
	_title.offset_bottom = -110.0
	_title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_title.add_theme_font_size_override("font_size", 34)
	_title.add_theme_color_override("font_color", Color(1.0, 0.95, 0.86))
	_title.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_title.add_theme_constant_override("shadow_offset_y", 2)
	_title.text = str(spec.text.aboard)
	_layer.add_child(_title)
	_white = ColorRect.new()
	_white.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_white.color = Color(1, 1, 1, 0)
	_white.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_layer.add_child(_white)
	var fl: Dictionary = spec.get("flight", {})
	_clip = str(fl.get("clip", ""))
	if OS.has_feature("web") or not clip_ready(_clip):
		_clip = ""
	_film = null
	_held = 0.0
	_skip = Label.new()
	_skip.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_skip.offset_left = -520.0
	_skip.offset_right = -44.0
	_skip.offset_top = -74.0
	_skip.offset_bottom = -40.0
	_skip.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_skip.add_theme_font_size_override("font_size", 20)
	_skip.add_theme_color_override("font_color", Color(1.0, 0.95, 0.86, 0.82))
	_skip.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	_skip.add_theme_constant_override("shadow_offset_y", 2)
	_skip.visible = false
	_layer.add_child(_skip)
	_t = 0.0
	run_m = 0.0
	_shot = -1
	_step(0.0)
	if service.conductor != null:
		service.conductor.speak(str(spec.text.conductor_go))


## T-588: the launch is a film, so it is played by the drawn frame: the train, the camera and the white move as
## smoothly as the screen shows (stepped once a tick, a 144 Hz screen held each step for two frames, then three).
func _process(dt: float) -> void:
	if departing:
		_step(dt * speed)


func _physics_process(dt: float) -> void:
	if departing:
		return
	_tick -= dt
	if _tick > 0.0:
		return
	_tick = 0.25
	if not open and is_open(RoundManager.current_round, int(spec.after_round)):   # (a machine that joined late)
		open = true
		_show_open(false)
	_mark()
	if not votes.is_empty() and Net.is_authority():
		_check()


## The launch `dt` seconds on: the boosters, the train on its path, the sounds, the camera, the white at the end.
func _step(dt: float) -> void:
	var launch: Dictionary = spec.launch
	_t += dt
	if _film != null:
		_fly(_t - float(launch.seconds), dt)
		return
	var burn := burn_at(_t, launch)
	run_m = run_at(_t, launch)
	service._update_cars()
	if not _said.has("whistle") and _t >= 0.2:
		_said["whistle"] = true
		AudioDirector.play_2d(str(launch.whistle), -4.0)
	if not _said.has("bang") and burn > 0.0:
		_said["bang"] = true
		AudioDirector.play_2d(str(launch.bang), 0.0)
		_roar = AudioDirector.make_loop_2d(str(launch.roar), self, -3.0)
		if _roar != null:
			_roar.play()
	var shots: Array = spec.shots
	var on := shot_at(_t, shots)
	var shot: Dictionary = shots[on]
	var until := float((shots[on + 1] as Dictionary).t) if on + 1 < shots.size() else float(launch.seconds)
	var k := clampf((_t - float(shot.t)) / maxf(0.01, until - float(shot.t)), 0.0, 1.0)
	var eye: Vector3
	var look: Vector3
	if shot.has("ride"):   # (T-589) a camera the train carries: beside its leading car, looking up the line
		var ahead := (rail_at(stand_m + run_m + 2.0) - rail_at(stand_m + run_m)).normalized()
		var lead := leading_car(ahead).global_transform
		var a: Array = shot.ride
		var b: Array = shot.get("ride_to", a)
		eye = ride_point(lead, ahead, [lerpf(float(a[0]), float(b[0]), k), lerpf(float(a[1]), float(b[1]), k), lerpf(float(a[2]), float(b[2]), k)])
		look = ride_point(lead, ahead, shot.ride_aim)
	else:
		var from := ClimbLink._v3(shot.at)
		eye = from.lerp(ClimbLink._v3(shot.to), k) if shot.has("to") else from
		look = ClimbLink._v3(shot.aim) if shot.has("aim") else spot(stand_m + run_m + float(shot.get("lead_m", 0.0))).origin
	var shake := float(launch.shake_m) * burn
	eye += Vector3(sin(_t * 47.0), sin(_t * 61.0 + 1.3), sin(_t * 53.0 + 2.1)) * shake
	_cam.global_position = eye
	_cam.look_at(look, Vector3.UP if absf((look - eye).normalized().y) < 0.98 else Vector3.RIGHT)
	_cam.fov = float(shot.fov)
	for pods: Node3D in _pods:
		Art.jets(pods, burn, spec, eye)
	if on != _shot:
		_shot = on
		_cam.make_current()
		_cam.reset_physics_interpolation()
		_title.text = str((spec.text as Dictionary).get(str(shot.get("title", "")), ""))
	_white.color.a = clampf((_t - (float(launch.seconds) - float(launch.white_s))) / maxf(0.01, float(launch.white_s)), 0.0, 1.0)
	if _t >= float(launch.seconds) and not _said.has("gone"):
		_said["gone"] = true
		if _clip != "":
			_begin_flight()
		else:
			_finish()


## Which of the two power cars runs first toward `ahead`.
func leading_car(ahead: Vector3) -> Node3D:
	var a := service.engine as Node3D
	var b := service.tail as Node3D
	return a if a.global_position.dot(ahead) >= b.global_position.dot(ahead) else b


## T-589: the launch has gone white; the flight's film takes the picture. The boosters' roar dies away under the
## film's own sound, and the train, out of sight, is left where it is.
func _begin_flight() -> void:
	var fl: Dictionary = spec.flight
	var from := float(spec.launch.seconds)
	# its span is left open: the film's last picture (black) stays under our own black until the map changes
	_film = CinemaVideo.make(self, [{"t0": from, "t1": from + float(fl.seconds) + 3600.0, "path": _clip, "offset": 0.0, "id": "moon_flight", "graded": true}], speed)
	if _roar != null and is_instance_valid(_roar):
		var fade := create_tween()
		fade.tween_property(_roar, "volume_db", -60.0, float(fl.roar_out_s) / maxf(0.01, speed))
		fade.tween_callback(_roar.stop)
	_title.text = ""
	_fly(_t - from, 0.0)


## The flight `t` seconds in (`dt` since the last look): the clip kept on our clock, its words, the white going
## and the black coming, the hold that skips it, and at its end the change of map.
func _fly(t: float, dt: float) -> void:
	var fl: Dictionary = spec.flight
	_film.at(float(spec.launch.seconds) + t)
	var cover := flight_cover(t, fl)
	_white.color = Color(0, 0, 0, cover[1]) if cover[1] > 0.0 else Color(1, 1, 1, cover[0])
	_title.text = str((spec.text as Dictionary).get(flight_title(t, fl.titles), ""))
	_title.modulate.a = 1.0 - cover[1]
	var over := t >= float(fl.seconds) or not _film.failed.is_empty()
	if can_skip() and not over and t >= float(fl.skip_after_s):
		_skip.visible = true
		_skip.text = str(spec.text.skip) % prompt_key(&"interact")
		_held = (_held + dt / maxf(0.01, speed)) if Input.is_action_pressed(&"interact") else 0.0   # real seconds held
		over = _held >= float(fl.skip_hold_s)
	if over and not _said.has("landed"):
		_said["landed"] = true
		_skip.visible = false
		_title.text = ""
		_white.color = Color(0, 0, 0, 1)
		_finish()


## Only someone playing alone may cut the flight short (a squad of people sees it through together).
func can_skip() -> bool:
	return Net.is_authority() and GameState.human_ids().size() <= 1


## The host: the squad's map changes (Campaign.travel takes every machine along).
func _finish() -> void:
	if not Net.is_authority():
		return
	Campaign.travel(_payload, get_tree())


## The HUD out of the picture, as a cutscene puts it (CinemaOverlay.hide_hud): every layer of the map but ours and
## the post effects, the marks in the world and the perk row. _restore_hud brings them back.
func _hide_hud() -> void:
	for c: Node in map.find_children("*", "CanvasLayer", true, false):
		if not (c is PostFx) and not _hidden.has(c) and not is_ancestor_of(c):
			_hidden[c] = (c as CanvasLayer).offset
			(c as CanvasLayer).offset = Vector2(0, -8000)
	for w: Node in get_tree().root.find_children("WorldMarks", "", true, false):
		if w is Node3D and (w as Node3D).visible:
			(w as Node3D).visible = false
			_marks.append(w as Node3D)
	var perks := PerkManager.get("_hud") as CanvasLayer
	if perks != null and not _hidden.has(perks):
		_hidden[perks] = perks.offset
		perks.offset = Vector2(0, -8000)


func _restore_hud() -> void:
	for c: Variant in _hidden.keys():
		if is_instance_valid(c):
			(c as CanvasLayer).offset = _hidden[c]
	_hidden.clear()
	for w: Node3D in _marks:
		if is_instance_valid(w):
			w.visible = true
	_marks.clear()


## What the launch took is given back when this node goes (the map changes, or the match was torn down): the perk
## row outlives a scene change, and a match that did not travel must not stay frozen.
func _exit_tree() -> void:
	if not departing:
		return
	if _roar != null and is_instance_valid(_roar):
		_roar.stop()
	_restore_hud()
	GameState.god_mode = bool(_was.get("god", false))
	GameState.input_blocked = bool(_was.get("input", false))



## A point of the launch's path, `at` metres from the main line's start: on the main line up to its end, on the
## way on past it.
func spot(at: float) -> Transform3D:
	if at <= end_m:
		return Track.pose(service.path, at)
	return Track.pose(flight, at - end_m)


## The rails' place `at` metres from the main line's start: on the main line up to its end, on the way on past it.
func rail_at(at: float) -> Vector3:
	if at <= end_m:
		return service.path.sample_baked(at)
	return flight.sample_baked(at - end_m)


## The Express's stock on the launch's path, its middle `run_m` metres past Kaltenbrunn's stand: every vehicle on
## its two bogies, as Service.stand_stock stands them on the ring.
func pose_stock() -> void:
	service.stand_stock(rail_at, stand_m + maxf(0.0, run_m), float(service.place(service.u_at)[2]))
