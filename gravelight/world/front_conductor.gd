extends Interactable
## T-584 (the owner: "add a conductor npc that tells jokes"): the Express's conductor. He rides in the second
## coach, calls the next stop as the train pulls out, tells a joke or two on the way to the riders and calls the
## stop as it draws in. Hold Use on him for another one. He is there to be looked at and listened to: no
## collider, nothing the dead or the squad's bots act on. Every machine works his lines out for itself from what
## it already shares (the match seed and how far round the ring the train is), so a squad hears the same joke on
## the same leg. The words and the numbers are data/gravelight/front_conductor.json.
## T-586 (the owner: "add some voice quotes as well to him and the train station guy. And make the train station
## guy look better too"): he is one of the cast's modelled people (look.person; look_plain is the dressed body he
## had, kept for a machine without the cast), with a ticket satchel on its strap, a whistle on its chain and a hand
## lamp that lights him; his head follows whoever comes up to him; and he has a voice: a line of his that
## data/gravelight/vo/lines.json holds for CND with the same words (every joke, every call) is spoken from where
## he stands, his mouth moving. One with no take is a subtitle, as before.
const DATA := "res://data/gravelight/front_conductor.json"
const SPEAKER := &"CND"

var train   # the Express's service (front_express.gd Service)
var cfg: Dictionary
var body: CinemaPerson
var lamp: Node3D
var order: PackedInt32Array = []
## What he has said on the leg under way: "stop" (the call), and each joke's place on the leg.
var told := {}
var asked := 0
var voiced := 0            # lines spoken with a take (tools and tests)
var _riding := false
var _mine := false         # this machine's player rode the leg under way
var _due := ""             # the call for the stop the train has drawn in at, held while he is still talking
var _seen := 0.0
var _quiet := 0.0
var _takes := {}           # the words of a line -> its id in lines.json


static func board(service: Node, coach: Node3D) -> Node3D:
	var c := new()
	c.name = "Conductor"
	c.train = service
	c.cfg = GLData.load_json(DATA)
	c.position = ClimbLink._v3(c.cfg.at)
	c.rotation.y = deg_to_rad(float(c.cfg.yaw))
	c.interact_size = ClimbLink._v3(c.cfg.interact_size)
	c.interact_offset = Vector3(0, c.interact_size.y * 0.5, 0)
	coach.add_child(c)
	return c


func _ready() -> void:
	super._ready()
	order = shuffled((cfg.jokes as Array).size(), Net.match_seed)
	_takes = takes()
	body = _person(cfg.look)
	if body == null and cfg.has("look_plain"):
		body = _person(cfg.look_plain)
	if body == null:   # (no body could be built: he is still heard)
		return
	body.person.face.speakers = PackedStringArray([String(SPEAKER)])   # his mouth moves on his own lines
	var hands: Dictionary = cfg.get("hands", {})
	if hands.has("l"):
		body.hand_l = ClimbLink._v3(hands.l)
	if hands.has("r"):
		body.hand_r = ClimbLink._v3(hands.r)
	body.reset_motion()
	if bool(cfg.get("life", false)):
		body.enable_life()   # T-246: his head follows you
	if cfg.has("lamp") and hands.has("r"):
		lamp = hand_lamp(cfg.lamp)
		add_child(lamp)
		_place_lamp()


## His body in a look (a CinemaPerson look), or null when that look cannot be built here.
func _person(look: Dictionary) -> CinemaPerson:
	var b := CinemaPerson.new()
	b.name = "Body"
	add_child(b)
	b.setup_look("conductor", look, str(cfg.pose))
	if b.person == null:
		remove_child(b)
		b.free()
		return null
	return b


## T-586: his hand lamp (front_conductor.json lamp): an iron frame round four warm panes, and the light it throws
## on him and the bench. Its origin is the bail he holds it by.
static func hand_lamp(spec: Dictionary) -> Node3D:
	var root := Node3D.new()
	root.name = "HandLamp"
	var w := float(spec.get("w", 0.085))
	var h := float(spec.get("h", 0.13))
	var tint := ClimbLink._v3(spec.get("color", [1.0, 0.72, 0.38]))
	var warm := Color(tint.x, tint.y, tint.z)
	var iron := CinemaSet.flat(Color(0.05, 0.05, 0.055), 0.6)
	var glow := StandardMaterial3D.new()
	glow.albedo_color = warm
	glow.emission_enabled = true
	glow.emission = warm
	glow.emission_energy_multiplier = float(spec.get("glow", 2.2))
	var parts: Array = [
		[Vector3(0, -h * 0.5, 0), Vector3(w * 0.86, h * 0.8, w * 0.86), glow],
		[Vector3(0, -h * 0.94, 0), Vector3(w * 1.12, h * 0.12, w * 1.12), iron],
		[Vector3(0, -h * 0.06, 0), Vector3(w * 1.12, h * 0.12, w * 1.12), iron],
		[Vector3(0, 0.014, 0), Vector3(w * 0.5, 0.034, 0.012), iron]]
	for sx: float in [-1.0, 1.0]:
		for sz: float in [-1.0, 1.0]:
			parts.append([Vector3(sx * w * 0.47, -h * 0.5, sz * w * 0.47), Vector3(0.008, h * 0.82, 0.008), iron])
	for part: Array in parts:
		var mi := MeshInstance3D.new()
		var bm := BoxMesh.new()
		bm.size = part[1]
		mi.mesh = bm
		mi.position = part[0]
		mi.material_override = part[2]
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(mi)
	var light := OmniLight3D.new()
	light.name = "Glow"
	light.light_color = warm
	light.light_energy = float(spec.get("energy", 0.9))
	light.omni_range = float(spec.get("range_m", 3.2))
	light.omni_attenuation = 1.4
	light.position = Vector3(0, -h * 0.5, 0)
	root.add_child(light)
	return root


## The lamp hangs from his right hand, plumb (not turned with the wrist).
func _place_lamp() -> void:
	if lamp == null or body == null:
		return
	lamp.position = to_local(body.hand_point(true)) + Vector3.DOWN * float(cfg.lamp.get("drop_m", 0.07))


## The order the jokes come in: every one once before any comes round again, the same wherever `seed_no` is.
static func shuffled(count: int, seed_no: int) -> PackedInt32Array:
	var out := PackedInt32Array(range(count))
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(seed_no)
	for i in range(count - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var keep := out[i]
		out[i] = out[j]
		out[j] = keep
	return out


## How long a line stays up.
static func say_s(text: String, rules: Dictionary) -> float:
	return maxf(float(rules.min_say_s), float(text.length()) * float(rules.say_s_per_char))


## Which joke goes in place `slot` of a leg that begins `u` metres round the ring (`leg_m`: a length no leg is
## shorter than, so two legs never share a number).
static func joke_at(turns: PackedInt32Array, u: float, slot: int, leg_m: float) -> int:
	if turns.is_empty():
		return -1
	return turns[posmod(floori(u / leg_m) + slot * 5, turns.size())]


## T-586: the takes he has: the words of every CND line in lines.json (its tags dropped) -> the line's id.
static func takes() -> Dictionary:
	var out := {}
	for id: String in GLVO.lines:
		var rec: Dictionary = GLVO.lines[id]
		if str(rec.get("speaker", "")) == String(SPEAKER):
			out[GLVO.strip_tags(str(rec.get("text", "")))] = id
	return out


## T-586: his call as the train draws in at `stop` ("": the data has none for it).
func arrival(stop: int) -> String:
	var calls: Array = cfg.get("arrivals", [])
	return str(calls[stop]) if stop >= 0 and stop < calls.size() else ""


func _joke(index: int) -> String:
	return str(cfg.jokes[index]) if index >= 0 else ""


func _rider(p: Player) -> bool:
	return is_instance_valid(p) and train != null and p.player_id in train.riders


func speak(text: String) -> void:
	if text == "":
		return
	var seconds := say_s(text, cfg)
	_quiet = seconds + float(cfg.gap_s)
	var line := str(_takes.get(text, ""))
	var path: String = GLVO.audio_path(StringName(line)) if line != "" else ""
	if path == "":
		GLBus.vo_line_started.emit(&"CND_EXPRESS", SPEAKER, text, seconds)
		return
	GLVO.when_ready(path, _voice.bind(line, text, seconds, path))   # T-265: when its file is in memory


## T-586: a line with a take. Heard from where he stands; a player too far off to hear him there (the Moon line's
## calls go to the whole map) hears it quietly from nowhere, like a station's loudspeaker. The subtitle stays up
## for as long as the take runs.
func _voice(line: String, text: String, seconds: float, path: String) -> void:
	var stream: AudioStream = GLVO.load_stream(path)
	if stream != null and is_inside_tree():
		seconds = maxf(seconds, stream.get_length())
		_quiet = maxf(_quiet, seconds + float(cfg.gap_s))
		var v: Dictionary = cfg.get("voice", {})
		var ear: Player = train.map.player if train != null and train.map != null else null
		var bus: StringName = GLVO.bus_for_line(StringName(line))   # T-205
		if is_instance_valid(ear) and ear.global_position.distance_to(global_position) > float(v.get("near_m", 22.0)):
			var far := AudioStreamPlayer.new()
			far.bus = bus
			far.stream = stream
			far.volume_db = float(v.get("far_db", -9.0))
			add_child(far)
			far.play()
			far.finished.connect(far.queue_free)
		else:
			var near := AudioStreamPlayer3D.new()
			near.bus = bus
			near.stream = stream
			near.unit_size = float(v.get("unit_size", 5.0))
			near.max_distance = float(v.get("max_m", 30.0))
			add_child(near)
			near.position = Vector3(0, 1.6, 0)
			near.play()
			near.finished.connect(near.queue_free)
		voiced += 1
	GLBus.vo_line_started.emit(StringName(line), SPEAKER, text, seconds)


func _process(dt: float) -> void:
	_quiet = maxf(0.0, _quiet - dt)
	_place_lamp()
	if train == null:
		return
	if _due != "" and _quiet <= 0.0:
		if train.state == &"dwell":
			speak(_due)
		_due = ""
	if train.state != &"ride":
		if _riding and _mine and train.state == &"dwell":   # T-586: drawn in, this machine's player aboard
			_due = arrival(int(train.dock))
		_riding = false
		return
	if not _riding or train.elapsed < _seen:
		told.clear()
	_riding = true
	_seen = train.elapsed
	_mine = train.map != null and _rider(train.map.player)
	if _quiet > 0.0 or not _mine:
		return
	var t: float = train.elapsed
	if not told.has("stop"):
		if t >= float(cfg.call_at_s):
			told["stop"] = true
			speak(str(cfg.next_stop).format({"stop": str(train.cfg.names[train.goal])}))
		return
	if train.seconds() - t < float(cfg.quiet_before_stop_s):
		return
	for slot in int(cfg.jokes_per_leg):
		if told.has(slot) or t < float(cfg.first_joke_s) + slot * float(cfg.joke_every_s):
			continue
		told[slot] = true
		speak(_joke(joke_at(order, float(train.u_at), slot, float(cfg.leg_m))))
		return


## A rider at a stop is holding Use to get off: the conductor leaves that hold alone.
func _busy(p: Player) -> bool:
	return train != null and train.state == &"dwell" and _rider(p)


func get_prompt(p: Player) -> String:
	if _busy(p):
		return ""
	return str(cfg.prompt) % Interactable.prompt_key(&"interact")


func can_interact(p: Player) -> bool:
	return _quiet <= 0.0 and not _busy(p)


func hold_time(_p: Player) -> float:
	return float(cfg.hold_s)


func net_local() -> bool:
	return true


## Asked for one: they come from the far end of his list, so a joke asked for is not the one he was about to tell.
func interact(_p: Player) -> void:
	if order.is_empty():
		return
	asked += 1
	speak(_joke(order[posmod(order.size() - asked, order.size())]))
