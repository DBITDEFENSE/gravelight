extends Interactable
## T-584 (the owner: "add a conductor npc that tells jokes"): the Express's conductor. He rides in the second
## coach, calls the next stop as the train pulls out and tells a joke or two on the way to the riders (the words
## are subtitles: he has no voice file). Hold Use on him for another one. He is there to be looked at and
## listened to: no collider, nothing the dead or the squad's bots act on. Every machine works his lines out for
## itself from what it already shares (the match seed and how far round the ring the train is), so a squad hears
## the same joke on the same leg. The words and the numbers are data/gravelight/front_conductor.json.
const DATA := "res://data/gravelight/front_conductor.json"
const SPEAKER := &"CND"

var train   # the Express's service (front_express.gd Service)
var cfg: Dictionary
var body: CinemaPerson
var order: PackedInt32Array = []
## What he has said on the leg under way: "stop" (the call), and each joke's place on the leg.
var told := {}
var asked := 0
var _riding := false
var _seen := 0.0
var _quiet := 0.0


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
	body = CinemaPerson.new()
	body.name = "Body"
	add_child(body)
	body.setup_look("conductor", cfg.look, str(cfg.pose))
	if body.person == null:   # (no body could be built: he is still heard)
		body.queue_free()
		body = null
	else:
		body.reset_motion()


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


func _joke(index: int) -> String:
	return str(cfg.jokes[index]) if index >= 0 else ""


func _rider(p: Player) -> bool:
	return is_instance_valid(p) and train != null and p.player_id in train.riders


func speak(text: String) -> void:
	if text == "":
		return
	var seconds := say_s(text, cfg)
	_quiet = seconds + float(cfg.gap_s)
	GLBus.vo_line_started.emit(&"CND_EXPRESS", SPEAKER, text, seconds)


func _process(dt: float) -> void:
	_quiet = maxf(0.0, _quiet - dt)
	if train == null or train.state != &"ride":
		_riding = false
		return
	if not _riding or train.elapsed < _seen:
		told.clear()
	_riding = true
	_seen = train.elapsed
	if _quiet > 0.0 or train.map == null or not _rider(train.map.player):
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
