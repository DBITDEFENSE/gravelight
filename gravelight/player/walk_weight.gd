class_name WalkWeight
extends RefCounted
## T-647: the weight in the player's walk, for the human at this machine (bots and the squad keep their speeds). The
## movement code still decides what is wanted; this says how a body with boots on gets there: a sprint is run up to and
## run out, a turn at a sprint is a curve, steps back and to the side are shorter than steps ahead, a climb costs a
## little and snow gives under the sole. Every number is movement.json "weight"; an empty table is the old walk.

var _sprint_s: float = -1.0     # seconds into the run-up (-1 = not sprinting)
var _stop_s: float = 0.0        # the stop under way: its length, fixed when the stick was let go (0 = none)
var acc: Vector3 = Vector3.ZERO # the walk's acceleration this tick (m/s2, world), for the head
var surface: String = ""        # what the last footstep landed on
var _head: Vector3 = Vector3.ZERO


static func cfg(mv: Dictionary) -> Dictionary:
	var c: Dictionary = mv.get("weight", {})
	return c if bool(c.get("enabled", false)) else {}


## The share of the full speed a step in this direction makes: 1 ahead, `side` across, `back` backwards.
static func way_mult(input: Vector2, c: Dictionary) -> float:
	var n: float = input.length()
	if n < 0.1:   # literal-ok: the stick's dead share
		return 1.0
	var ahead: float = -input.y / n
	var side: float = float(c.get("side", 1.0))
	return lerpf(side, 1.0, ahead) if ahead >= 0.0 else lerpf(side, float(c.get("back", 1.0)), -ahead)


## Up a slope a little slower (per unit of its sine along the way), down it a little quicker.
static func hill_mult(floor_n: Vector3, wish: Vector3, c: Dictionary) -> float:
	if wish.length_squared() < 0.01 or floor_n.y < 0.2:   # literal-ok: the stick's dead share, and a wall is no floor
		return 1.0
	var climb: float = -floor_n.dot(wish.normalized())
	return 1.0 - climb * (float(c.get("uphill", 0.0)) if climb > 0.0 else float(c.get("downhill", 0.0)))


## The sprint's run-up at `s` seconds: from the walk's share of the sprint to all of it.
static func run_up(s: float, walk: float, sprint: float, c: Dictionary) -> float:
	var full: float = float(c.get("run_up_s", 0.0))
	return 1.0 if full <= 0.0 or sprint <= walk else lerpf(walk / sprint, 1.0, clampf(s / full, 0.0, 1.0))


func speed_mult(p: Player, input: Vector2, wish: Vector3, on_floor: bool, walk: float, sprint: float, delta: float, c: Dictionary) -> float:
	var k: float = 1.0
	if p.sprinting:
		if _sprint_s < 0.0:   # from the speed it already has (out of a slide, off a dash)
			_sprint_s = float(c.get("run_up_s", 0.0)) * clampf(inverse_lerp(walk, maxf(walk + 0.01, sprint), p.horizontal_speed()), 0.0, 1.0)   # literal-ok: no division by zero
		if on_floor:
			_sprint_s += delta
		k *= run_up(_sprint_s, walk, sprint, c)
	else:
		_sprint_s = -1.0
		k *= way_mult(input, c)
	if on_floor:
		k *= hill_mult(p.get_floor_normal(), wish, c)
	return k


func _grip(c: Dictionary) -> float:
	return float((c.get("grip", {}) as Dictionary).get(surface, 1.0))


## Seconds to the full speed: longer while a sprint is being turned, and on a floor that gives.
func speed_up_s(base: float, sprinting: bool, c: Dictionary) -> float:
	_stop_s = 0.0
	return (float(c.get("carve_s", base)) if sprinting else base) * _grip(c)


## Seconds the stop takes, fixed at the moment the stick is let go: a runner needs a step more than a walker.
func stop_s(base: float, speed: float, walk: float, sprint: float, c: Dictionary) -> float:
	if _stop_s <= 0.0:
		_stop_s = base * lerpf(1.0, float(c.get("run_out", 1.0)), clampf(inverse_lerp(walk, maxf(walk + 0.01, sprint), speed), 0.0, 1.0)) * _grip(c)   # literal-ok: no division by zero
	return _stop_s


## The head stays behind when the body sets off and goes on when it stops: metres, in the body's frame. Position only,
## so the aim never moves.
func head_lag(body: Basis, delta: float, ease_k: float, c: Dictionary) -> Vector3:
	var most: float = float(c.get("head_max_m", 0.0))
	var to: Vector3 = (-acc * body).limit_length(float(c.get("head_full_mps2", 40.0))) * (most / maxf(0.1, float(c.get("head_full_mps2", 40.0))))   # literal-ok: no division by zero
	to.y = -to.length() * float(c.get("head_dip", 0.0))
	_head = _head.lerp(to, ease_k)
	return _head


func reset() -> void:
	_sprint_s = -1.0
	_stop_s = 0.0
	acc = Vector3.ZERO
	_head = Vector3.ZERO
