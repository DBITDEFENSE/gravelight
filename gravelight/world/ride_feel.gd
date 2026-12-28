class_name RideFeel
extends RefCounted
## T-590 (the owner's brief of 27 December: "Speed / Rail vibration / Subtle procedural camera movement", "Train
## turning", "Braking / Temporary inertial forces"): what a rider's view does aboard a train under way. Two things,
## both small, both nothing at a stand:
##   the rails: the view is lifted and rolled by a millimetre or two as the wheels run over the track, more with
##   speed, with a double knock at every rail joint (the two bogies of the rider's coach). It is a function of the
##   metres run, so it is the same at every frame rate and it stops with the train;
##   the pull: the rider's body lags what the train does. Pulling away it sits back, braking it tips forward, and
##   in a curve it is carried outward while the coach, and the view with it, leans in. The acceleration is the
##   train's own (its run's speed curve, and the turn of the coach from one drawn frame to the next), followed by
##   a damped spring, so it never snaps.
## The numbers are the service's "feel" (its data file); a service without them has none (the ropeway, the bomber).
## The carrier calls `step` once a drawn frame, after it has stood its stock, and `rest` while it stands, and gives
## the answer to Player.carry_head / carry_pitch / carry_roll. Both parts are scaled by the player's comfort
## settings (reduce camera motion; screen shake for the rails as well).

var spec: Dictionary
var pull := Vector3.ZERO          # the acceleration the body has caught up with (world, m/s2)
var _pull_rate := Vector3.ZERO
var _along := Vector3.ZERO        # the way the train last went (unit, level)
var _was := Vector3.ZERO          # the same one drawn frame ago, when that frame was of the same run
var _target := Vector3.ZERO
var _origin := Vector3.ZERO
var _run_s := -1.0


## The rails under the wheels `s` metres into a run at `v` m/s: x = metres the view is lifted, y = radians the
## coach is rolled about its length. Nothing at a stand, full from `full_mps`. Pure.
static func rattle(s: float, v: float, c: Dictionary) -> Vector2:
	var k := clampf(v / maxf(0.1, float(c.full_mps)), 0.0, 1.0)
	if k <= 0.0:
		return Vector2.ZERO
	var lift := 0.0
	var waves: Array = c.waves_m
	var shares: Array = c.shares
	for i in waves.size():
		lift += float(shares[i]) * sin(TAU * s / float(waves[i]) + 1.7 * i)
	lift *= float(c.lift_mm) * 0.001
	# a joint every joint_m: the leading bogie knocks, then the trailing one bogies_m behind it, a little softer
	for i in 2:
		var d := fposmod(s - float(c.bogies_m) * i, float(c.joint_m))
		lift += float(c.joint_mm) * 0.001 * (1.0 - 0.2 * i) * exp(-d / float(c.joint_fade_m)) * sin(TAU * d / float(c.joint_wave_m))
	var sway: Array = c.roll_waves_m
	var roll := deg_to_rad(float(c.roll_deg)) * (0.7 * sin(TAU * s / float(sway[0]) + 0.6) + 0.3 * sin(TAU * s / float(sway[1])))
	return Vector2(lift, roll) * k


## The snow through an open coach at `v` m/s (the service's "feel" "drift"): x = the share of its flakes in the
## air (none below from_mps, all from full_mps), y and z = how fast they pass, slowest and fastest (a share of the
## train's speed: the air in a coach is dragged along). Pure.
static func drift(v: float, c: Dictionary) -> Vector3:
	var k := clampf((v - float(c.from_mps)) / maxf(0.1, float(c.full_mps) - float(c.from_mps)), 0.0, 1.0)
	return Vector3(k, v * float(c.share[0]), v * float(c.share[1]))


## `x` (moving at `rate`) following `target` as a critically damped spring of `hz` does, `dt` seconds on:
## [value, rate]. The exact curve, so it is the same at any frame rate. Pure.
static func follow(x: Vector3, rate: Vector3, target: Vector3, hz: float, dt: float) -> Array[Vector3]:
	var w := TAU * hz
	var off := x - target
	var c := rate + off * w
	var fade := exp(-w * dt)
	return [target + (off + c * dt) * fade, (c - (off + c * dt) * w) * fade]


## What the pull does to a view. `felt`: the acceleration the body has caught up with (world, m/s2); `along`: the
## way the train goes (unit, level); `body`: the player's own frame. {head: metres, in the body's frame; pitch,
## roll: radians, as Player.carry_pitch and carry_roll take them}. Pure.
static func view(felt: Vector3, along: Vector3, body: Basis, c: Dictionary) -> Dictionary:
	var a := Vector3(felt.x, 0.0, felt.z).limit_length(float(c.most_mps2))
	var fore := along * a.dot(along)   # with the train's way: pulling away; against it: braking
	var side := a - fore               # toward the inside of the curve
	# the body is left behind by whatever the train does; the coach leans into its curve and the view with it,
	# and it nods the way the body is thrown
	var lean := side * deg_to_rad(float(c.bank_deg_per_mps2)) - fore * deg_to_rad(float(c.nod_deg_per_mps2))
	var turn := body.inverse() * Vector3.UP.cross(lean)   # a small turn as a vector, in the body's frame
	return {"head": body.inverse() * (-a * float(c.head_m_per_mps2)), "pitch": turn.x, "roll": turn.z}


## One drawn frame of a run. `at`: the rider's coach as it is drawn; `run_s`: seconds into the run; `metres`: the
## service's own curve, Callable(seconds) -> metres run; `dt`: the frame's time; `body`: the player's frame;
## `motion`, `shake`: the comfort settings (0..1, 0..1.5). Returns {head, pitch, roll} for the player's view.
func step(at: Transform3D, run_s: float, metres: Callable, dt: float, body: Basis, motion: float, shake: float) -> Dictionary:
	var h := 1.0 / 120.0
	var m0: float = metres.call(run_s - h)
	var m1: float = metres.call(run_s)
	var m2: float = metres.call(run_s + h)
	var speed := absf(m2 - m0) / (2.0 * h)
	var gain := (m2 - 2.0 * m1 + m0) / (h * h)   # along the way: + pulling away, - braking
	var span := run_s - _run_s
	var moved := at.origin - _origin
	var fresh := _run_s < 0.0 or span <= 0.0 or span >= 0.25   # a new run, or the clock was put right: nothing to compare with
	var target := _target if fresh else Vector3.ZERO           # (held for that one frame)
	if not fresh and moved.length() > 0.0002:
		# the coach's own length says which way the rails lie (to a ten-millionth); which end leads, its movement
		var lie := Vector3(at.basis.x.x, 0.0, at.basis.x.z).normalized()
		var along := lie if lie.dot(moved) >= 0.0 else -lie
		target = along * gain
		if _was != Vector3.ZERO:
			target += (along - _was) * (speed / span)   # the turn of its way: toward the inside of the curve
		_was = along
		_along = along
	else:
		_was = Vector3.ZERO
	_target = target
	_origin = at.origin
	_run_s = run_s
	_follow(target, dt)
	var out := view(pull, _along, body, spec.pull)
	var knock := rattle(m1, speed, spec.rattle) * motion * shake
	var rolled := body.inverse() * (_along * knock.y)   # the coach rolls about its own length
	return {"head": (out.head as Vector3) * motion + Vector3(0.0, knock.x, 0.0), "pitch": float(out.pitch) * motion + rolled.x,
		"roll": float(out.roll) * motion + rolled.z}


## The train stands: the body comes to rest. The same answer as `step`.
func rest(dt: float, body: Basis, motion: float) -> Dictionary:
	_run_s = -1.0
	_was = Vector3.ZERO
	_target = Vector3.ZERO
	_follow(Vector3.ZERO, dt)
	var out := view(pull, _along, body, spec.pull)
	return {"head": (out.head as Vector3) * motion, "pitch": float(out.pitch) * motion, "roll": float(out.roll) * motion}


## Is there nothing left of the last run in the body?
func settled() -> bool:
	return pull.length() < 0.005 and _pull_rate.length() < 0.02


## The rider got off: the next ride starts from rest.
func clear() -> void:
	pull = Vector3.ZERO
	_pull_rate = Vector3.ZERO
	_along = Vector3.ZERO
	_was = Vector3.ZERO
	_target = Vector3.ZERO
	_run_s = -1.0


func _follow(target: Vector3, dt: float) -> void:
	var c: Dictionary = spec.pull
	var next := follow(pull, _pull_rate, target.limit_length(float(c.most_mps2) * 1.5), float(c.hz), minf(dt, 0.1))
	pull = next[0]
	_pull_rate = next[1]
