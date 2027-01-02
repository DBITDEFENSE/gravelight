class_name BodyStride
extends RefCounted
## T-647: the legs of everybody seen from outside (co-op players, the squad). They walked by a swinging thigh whatever
## the direction, so a body that strafed or backed up slid over the ground with its legs going forward. Now the sole's
## path comes first: it lands ahead along the way the body really moves, stays where it landed while the body passes
## over it, and swings back; the leg's angles follow from that. Rules and a little state, no nodes; the numbers are
## movement.json "body_stride".

var way: float = 0.0          # the way of travel against the facing, radians (0 ahead, + to the left)
var back: bool = false        # the legs run backwards (way past the side)
var yaw: float = 0.0          # what the legs' plane turns from the facing
var weight: float = 0.0       # 0 standing .. 1 stepping
var _last: Vector3 = Vector3.INF


static func cfg() -> Dictionary:
	return GLData.table("movement").get("body_stride", {})


static func enabled() -> bool:
	return bool(cfg().get("enabled", false))


## [stride (m, one step), stance (share of the cycle a sole is down), lift (m)] at `speed`.
static func gait(speed: float, c: Dictionary) -> Array:
	var rows: Array = c.get("by_speed", [])
	if rows.is_empty():
		return [0.75, 0.45, 0.1]   # literal-ok: an empty table
	var a: Array = rows[0]
	var b: Array = rows[0]
	for r: Array in rows:
		b = r
		if float(r[0]) >= speed:
			break
		a = r
	var span: float = float(b[0]) - float(a[0])
	var k: float = clampf((speed - float(a[0])) / span, 0.0, 1.0) if span > 0.0001 else 0.0
	return [lerpf(a[1], b[1], k), lerpf(a[2], b[2], k), lerpf(a[3], b[3], k)]


## One leg at `phase` (0..1: it lands at 0): [thigh, knee, foot pitch] in radians, for two bones of `bone` metres and a
## hip `drop` over the ankle. The sole goes back exactly as fast as the body goes on.
static func leg(phase: float, stride: float, stance: float, lift: float, drop: float, bone: float) -> Array:
	var swing: float = clampf((phase - stance) / (1.0 - stance), 0.0, 1.0)
	var ahead: float = stride * (stance - 2.0 * phase + 2.0 * smoothstep(0.0, 1.0, swing))
	var arc: float = sin(PI * swing)
	var d: float = drop - lift * arc * arc
	var most: float = 4.0 * bone * bone * 0.996   # literal-ok: a leg never quite straightens
	if ahead * ahead + d * d > most:
		ahead = signf(ahead) * sqrt(maxf(0.0, most - d * d))   # out of reach: the sole stays on the floor, a little nearer
	var reach2: float = ahead * ahead + d * d
	var knee: float = acos(clampf((reach2 - 2.0 * bone * bone) / (2.0 * bone * bone), -1.0, 1.0))
	var thigh: float = atan2(ahead, d) + atan2(bone * sin(knee), bone + bone * cos(knee))
	return [thigh, -knee, -arc * sin(TAU * swing) * lift * 1.6]


## Follows the body: the way it moved since the last call, in its own frame, and which way the legs turn for it.
## `pivot_yaw` is what the body's look already turns (the side-on stance behind a rifle).
func follow(at: Transform3D, speed: float, pivot_yaw: float, delta: float, c: Dictionary) -> void:
	var step: Vector3 = at.origin - _last if _last != Vector3.INF else Vector3.ZERO
	_last = at.origin
	weight = move_toward(weight, 1.0 if speed > 0.3 else 0.0, delta * float(c.get("start_rate", 6.0)))
	step.y = 0.0
	if speed > 0.3 and step.length_squared() > 0.000004 and step.length() < 1.0:
		var local: Vector3 = at.basis.orthonormalized().inverse() * step
		var now: float = atan2(-local.x, -local.z)
		way = lerp_angle(way, now, 1.0 - exp(-float(c.get("way_rate", 12.0)) * delta))
	elif speed <= 0.3:
		way = lerp_angle(way, 0.0, 1.0 - exp(-4.0 * delta))
	var from_hips: float = wrapf(way - pivot_yaw, -PI, PI)
	var turn_at: float = deg_to_rad(float(c.get("backward_deg", 105.0)))
	var slack: float = deg_to_rad(6.0)   # literal-ok: a dead band, so that a body at the edge does not flicker
	if absf(from_hips) > turn_at + (-slack if back else slack):
		back = true
	elif absf(from_hips) < turn_at - slack:
		back = false
	var want: float = wrapf(from_hips + PI, -PI, PI) if back else from_hips
	want = clampf(want, -deg_to_rad(float(c.get("yaw_max_deg", 78.0))), deg_to_rad(float(c.get("yaw_max_deg", 78.0)))) * weight
	yaw = lerpf(yaw, want, 1.0 - exp(-float(c.get("yaw_rate", 10.0)) * delta))


func reset() -> void:
	_last = Vector3.INF
	way = 0.0
	back = false
	yaw = 0.0
	weight = 0.0
