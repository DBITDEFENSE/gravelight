class_name ZombieGait
extends RefCounted
## T-647: the weight in a zombie's walk. The path and the crowd avoidance still say where it wants to go; this turns
## that wish into a body that has to get moving, leans into a turn, brakes for a sharp one and lurches from foot to
## foot. Rules only (static, no nodes): Zombie._nav_move keeps the state. Every number is enemies.json "walk_physics",
## a table over the commanded speed, so bosses, dogs and crawlers fall in between the five tiers by themselves.
##
## The feet stay planted without any new clips: the legs' clock already follows the distance covered, and a stance
## foot moves back exactly as fast as the root, so a body that surges and sags simply slows and quickens its stride.

const KEYS: Array = ["accel", "turn_dps", "surge", "surge_peak", "limp", "bank_deg", "pitch_deg", "weave_deg"]
const _SAMPLES: int = 24


static func cfg() -> Dictionary:
	return GLData.table("enemies").get("walk_physics", {})


static func enabled() -> bool:
	return bool(cfg().get("enabled", false))


## The table's row at `speed` (m/s), blended between its neighbours. A new dictionary: fetch it when the speed
## changes, not every tick.
static func row(speed: float, c: Dictionary) -> Dictionary:
	var rows: Array = c.get("by_speed", [])
	var out: Dictionary = {}
	if rows.is_empty():
		return out
	var a: Dictionary = rows[0]
	var b: Dictionary = rows[0]
	for r: Dictionary in rows:
		b = r
		if float(r["mps"]) >= speed:
			break
		a = r
	var span: float = float(b["mps"]) - float(a["mps"])
	var k: float = clampf((speed - float(a["mps"])) / span, 0.0, 1.0) if span > 0.0001 else 0.0
	for key: String in KEYS:
		out[key] = lerpf(float(a.get(key, 0.0)), float(b.get(key, 0.0)), k)
	return out


## How much of its speed a body facing `facing` dares to use toward `want` (flat unit vectors): all of it nearly
## straight ahead, `turn_floor` of it when the way is behind: it turns first, then goes.
static func dare(facing: Vector2, want: Vector2, c: Dictionary) -> float:
	var full: float = cos(deg_to_rad(float(c.get("full_speed_deg", 35.0))))
	var slow: float = cos(deg_to_rad(float(c.get("slowest_deg", 130.0))))
	return lerpf(float(c.get("turn_floor", 0.25)), 1.0, smoothstep(slow, full, facing.dot(want)))


## The flat velocity after `delta`: toward `want` by at most the row's acceleration (braking a little harder).
static func steer(now: Vector2, want: Vector2, accel: float, delta: float, c: Dictionary) -> Vector2:
	var a: float = accel
	if want.length_squared() < now.length_squared():
		a *= float(c.get("brake_mult", 1.6))
	return now.move_toward(want, a * delta)


## One tick of turning toward `yaw`: eased into the heading, never faster than `turn_dps`.
static func turn(now: float, yaw: float, turn_dps: float, delta: float, c: Dictionary) -> float:
	var most: float = deg_to_rad(turn_dps) * delta
	var step: float = wrapf(yaw - now, -PI, PI) * minf(1.0, float(c.get("turn_gain", 9.0)) * delta)
	return now + clampf(step, -most, most)


## Speed factor at `phase` (0..1, one cycle: the left foot lands at 0, the right at 0.5). `surge` twice a cycle (each
## step's fall onto the front foot), `limp` once (the good leg carries further than the dragged one).
static func surge_at(phase: float, surge: float, peak: float, limp: float) -> float:
	return 1.0 + surge * cos(2.0 * TAU * (phase - peak)) + limp * cos(TAU * (phase - peak))


## What surge_at has to be multiplied by so that the body still covers the ground at its tier's speed: the phase
## advances with the distance, so the mean speed is the harmonic mean over the cycle.
static func surge_norm(surge: float, limp: float) -> float:
	var t: float = 0.0
	for i: int in _SAMPLES:
		t += 1.0 / maxf(0.05, surge_at(float(i) / _SAMPLES, surge, 0.0, limp))
	return t / _SAMPLES


## The hill: slower up a slope, a touch quicker down it. `floor_n` is the floor's normal, `dir` the flat heading.
static func hill(floor_n: Vector3, dir: Vector2, c: Dictionary) -> float:
	if floor_n.y > 0.999 or floor_n.y < 0.2:
		return 1.0
	var climb: float = -(floor_n.x * dir.x + floor_n.z * dir.y)   # the sine of the climb along the heading
	return 1.0 - climb * float(c.get("uphill", 0.3)) if climb > 0.0 else 1.0 - climb * float(c.get("downhill", 0.08))
