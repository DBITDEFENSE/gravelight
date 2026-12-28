class_name RideRock
extends RefCounted
## T-594 (the owner's brief of 27 December: "Explosions / Reactive suspension and environmental damage"): what a
## blast does to a train that stands or runs near it. Every car's body rides on springs over its bogies. A blast
## shoves the body away from it: it rolls about the rails (its roof goes the furthest), lifts a little and slides a
## little across; then the springs swing it back, each swing smaller than the last, in about three swings.
## Blast on blast adds up; however many there are and whenever they come, the body's stops hold it at `most` times
## what one blast felt whole gives.
## Only the picture moves: the body stays on its wheels, the train's run and its rules do not read this, and each
## machine works it from the blasts it shows (Effects.exploded). The carrier gives every blast to `shove`, calls
## `step` once a drawn frame and lays `lean(i)` over each vehicle's place on the rails.
## The numbers are the service's "rock" (its data file). `reach`, `felt`, `push`, `first_swing`, `swing`, `stopped`
## and `lamp` are pure (test_ride_rock).

var spec: Dictionary
## How much of it this machine shows (the player's comfort setting when he is aboard: 0 with Reduce camera motion).
var share := 1.0
var _x: Array[Vector3] = []   # per vehicle: x = radians rolled about its length, y = metres lifted, z = metres across
var _v: Array[Vector3] = []   # and how fast each changes
var _stop := Vector3.ZERO     # the stops: how far a body can be from rest, in those three
var _fast := Vector3.ZERO     # and how fast blasts can set it moving


func _init(c: Dictionary = {}, vehicles: int = 0) -> void:
	spec = c
	if not c.is_empty():
		_stop = Vector3(deg_to_rad(float(c.roll_deg)), float(c.heave_m), float(c.slide_m)) * float(c.most)
		_fast = _stop * (TAU * float(c.hz) / first_swing(float(c.damp)))
	for i in vehicles:
		_x.append(Vector3.ZERO)
		_v.append(Vector3.ZERO)


## How far from a car's body a blast of `radius` still moves it (metres). Pure.
static func reach(radius: float, c: Dictionary) -> float:
	return radius * float(c.reach) + float(c.reach_m)


## From the nearest point of a car's middle line to a blast at `at` (the world), in the car's own frame. The car
## stands at `car` (its origin on the rails, +X along it) and its body runs from `span.x` to `span.y` along that.
static func _off(at: Vector3, car: Transform3D, span: Vector2, c: Dictionary) -> Vector3:
	var here := car.affine_inverse() * at
	return here - Vector3(clampf(here.x, span.x, span.y), float(c.body_m), 0.0)


## How hard a blast at `at` of `radius` meets that car: 0 (out of reach) to 1 (one of full_radius_m and more,
## at the body itself). By the square of how near it is, and by its size down to `least`. Pure.
static func felt(at: Vector3, radius: float, car: Transform3D, span: Vector2, c: Dictionary) -> float:
	if radius <= 0.0:
		return 0.0
	var far := reach(radius, c)
	var d := _off(at, car, span, c).length()
	if d >= far:
		return 0.0
	var k := 1.0 - d / far
	return k * k * clampf(radius / float(c.full_radius_m), float(c.least), 1.0)


## How far a body gets on its first swing when it is set moving from rest at one unit a second, in units of what
## `hz` turns in a second (under 1, and less with more damping). Pure.
static func first_swing(damp: float) -> float:
	var z := clampf(damp, 0.001, 0.99)
	var root := sqrt(1.0 - z * z)
	return exp(-z * atan(root / z) / root)


## What that blast gives that car: how fast its body starts to move, x = radians a second rolled about its
## length, y = metres a second lifted, z = metres a second across. Away from the blast: one beside the car rolls
## its roof away and slides it across (out to roll_deg and slide_m when it is felt whole), one under it lifts it
## (heave_m), one over it presses it down, one past its end does none of these. Pure.
static func push(at: Vector3, radius: float, car: Transform3D, span: Vector2, c: Dictionary) -> Vector3:
	var k := felt(at, radius, car, span, c)
	if k <= 0.0:
		return Vector3.ZERO
	var off := _off(at, car, span, c)
	var from := off.normalized() if off.length() > 0.001 else Vector3.DOWN   # (one inside the body lifts it)
	var rate := TAU * float(c.hz) / first_swing(float(c.damp)) * k
	# a point over the rails goes toward +Z when the body turns about +X: away from a blast on the +Z side is -X
	return Vector3(-from.z * deg_to_rad(float(c.roll_deg)), -from.y * float(c.heave_m), -from.z * float(c.slide_m)) * rate


## A spring of `hz` and damping ratio `damp` (under 1) left to itself for `dt` seconds from `x` moving at `v`:
## [x, v]. The exact curve, so it is the same at any frame rate. Pure.
static func swing(x: Vector3, v: Vector3, hz: float, damp: float, dt: float) -> Array[Vector3]:
	var w := TAU * hz
	var z := clampf(damp, 0.0, 0.99)
	var wd := w * sqrt(1.0 - z * z)
	var fade := exp(-z * w * dt)
	var b := (v + x * (z * w)) / wd
	var co := cos(wd * dt)
	var si := sin(wd * dt)
	var now := (x * co + b * si) * fade
	return [now, (b * co - x * si) * (wd * fade) - now * (z * w)]


## A coach's lamps `t` seconds after a blast shook it: the share of their light that is left. Out for dark_s,
## then back over flicker_s through a flutter of `hz` that dies away; 1 before it and after it. Pure.
static func lamp(t: float, c: Dictionary) -> float:
	if t < 0.0:
		return 1.0
	if t < float(c.dark_s):
		return float(c.low)
	var u := (t - float(c.dark_s)) / maxf(0.01, float(c.flicker_s))
	if u >= 1.0:
		return 1.0
	var flutter := 0.5 + 0.25 * (sin(TAU * float(c.hz) * t) + sin(TAU * float(c.hz) * 0.37 * t + 1.3))   # 0..1
	return clampf(lerpf(float(c.low) + (1.0 - float(c.low)) * flutter, 1.0, u * u), float(c.low), 1.0)


## A body that has swung to `x` and moves at `v`, with stops at `stop` either side of rest (each of the three on
## its own): [x, v]. It goes no further out than a stop, and one that stands against a stop no longer moves
## outward (it does not bounce): it swings back from there. Pure.
static func stopped(x: Vector3, v: Vector3, stop: Vector3) -> Array[Vector3]:
	var rate := v
	for k in 3:
		if absf(x[k]) >= stop[k] and v[k] * x[k] > 0.0:
			rate[k] = 0.0
	return [x.clamp(-stop, stop), rate]


## A blast at `at` of `radius` meets vehicle `i`, which stands at `car` with its body from span.x to span.y.
## Blast on blast adds up: to `most` times the speed one that is felt whole gives (so several at once swing a body
## at rest out to `most` times roll_deg, heave_m and slide_m), and `step` stops it there whenever they come.
func shove(i: int, at: Vector3, radius: float, car: Transform3D, span: Vector2) -> void:
	var kick := push(at, radius, car, span, spec)
	if kick == Vector3.ZERO:
		return
	_v[i] = (_v[i] + kick).clamp(-_fast, _fast)


## One drawn frame on. True while any vehicle still moves.
func step(dt: float) -> bool:
	var moving := false
	for i in _x.size():
		if _x[i] == Vector3.ZERO and _v[i] == Vector3.ZERO:
			continue
		var next := swing(_x[i], _v[i], float(spec.hz), float(spec.damp), minf(dt, 0.1))
		next = stopped(next[0], next[1], _stop)
		_x[i] = next[0]
		_v[i] = next[1]
		# at rest once it is under a hundredth of a degree and a tenth of a millimetre and hardly moves
		if absf(_x[i].x) < 0.00015 and absf(_x[i].y) < 0.0001 and absf(_x[i].z) < 0.0001 and absf(_v[i].x) < 0.001 and absf(_v[i].y) < 0.0007 and absf(_v[i].z) < 0.0007:
			_x[i] = Vector3.ZERO
			_v[i] = Vector3.ZERO
		else:
			moving = true
	return moving


## Is every vehicle at rest?
func settled() -> bool:
	for i in _x.size():
		if _x[i] != Vector3.ZERO or _v[i] != Vector3.ZERO:
			return false
	return true


## Everything back at rest at once (a new match, the train put somewhere else).
func clear() -> void:
	for i in _x.size():
		_x[i] = Vector3.ZERO
		_v[i] = Vector3.ZERO


## Vehicle `i`'s body against its place on the rails: rolled about the rails under it, lifted, slid across.
func lean(i: int) -> Transform3D:
	var x := _x[i] * share
	return Transform3D(Basis(Vector3.RIGHT, x.x), Vector3(0.0, x.y, x.z))


## How far vehicle `i` is from rest: x = degrees rolled, y = metres lifted, z = metres across (the tools read it).
func state(i: int) -> Vector3:
	return Vector3(rad_to_deg(_x[i].x), _x[i].y, _x[i].z)
