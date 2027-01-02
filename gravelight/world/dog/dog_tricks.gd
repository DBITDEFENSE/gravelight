class_name DogTricks
extends RefCounted
## What Bruno can do when he is asked (T-644; names and lengths in dog.json "tricks"). apply() poses the rig for a moment
## of a trick; the rig's own poses are cleared by rest(). A trick also moves him a little: a hop, a turn, a roll.


## The trick rows, in the order he learns them.
static func list() -> Array:
	return FarmDog.table()["tricks"]["list"]


static func row(id: String) -> Dictionary:
	for r: Dictionary in list():
		if str(r["id"]) == id:
			return r
	return {}


static func rest(rig: DogRig) -> void:
	rig.down = 0.0
	rig.beg = 0.0
	rig.give = 0.0
	rig.bow = 0.0
	rig.curl = 0.0
	rig.roll = 0.0
	rig.collapse = 0.0
	rig.transform = Transform3D.IDENTITY


## In over `a` seconds, out over the last `b` of `n`.
static func _hold(t: float, n: float, a: float, b: float) -> float:
	return smoothstep(0.0, a, t) * (1.0 - smoothstep(n - b, n, t))


## Poses `rig` at `t` seconds of trick `id`, `n` seconds long.
static func apply(rig: DogRig, id: String, t: float, n: float) -> void:
	rest(rig)
	var k: float = _hold(t, n, 0.45, 0.5)
	rig.sit = 0.0
	rig.leap = 0.0
	rig.bite = 0.0
	rig.howl = 0.0
	rig.wag = 0.7
	rig.turn = 0.0
	match id:
		"sit":
			rig.sit = k
		"give":
			rig.sit = k
			rig.give = smoothstep(0.55, 0.9, t) * (1.0 - smoothstep(n - 0.8, n - 0.4, t))
			rig.look_pitch = 0.15 * k
		"down":
			rig.down = k
		"speak":
			rig.sit = k
			var b: float = absf(sin((t - 0.5) * 7.4)) if t > 0.5 and t < n - 0.6 else 0.0
			rig.bite = 0.55 * b * b
			rig.howl = 0.18 * b
		"spin":
			rig.turn = 1.0
			rig.rotation.y = TAU * 2.0 * smoothstep(0.1, n - 0.1, t)
			rig.wag = 1.0
		"roll":
			var d: float = _hold(t, n, 0.45, 0.45)
			var r: float = smoothstep(0.55, n - 0.6, t)
			rig.down = d
			rig.curl = smoothstep(0.45, 0.75, t) * (1.0 - smoothstep(n - 0.75, n - 0.45, t))
			rig.roll = TAU * r
			rig.position = rig.basis * Vector3(-0.85 * sin(PI * r) * 0.5, 0.0, 0.0)
		"bow":
			rig.bow = k
			rig.wag = 1.0
		"beg":
			rig.sit = k
			rig.beg = smoothstep(0.5, 0.95, t) * (1.0 - smoothstep(n - 0.95, n - 0.5, t))
		"play_dead":
			rig.collapse = smoothstep(0.1, 0.75, t) * (1.0 - smoothstep(n - 0.6, n, t))
			rig.bite = 0.2 * rig.collapse
			rig.wag = 0.35 if t > n * 0.6 and t < n - 0.7 else 0.0   # (the tail gives him away)
		"flip":
			rig.crouch = smoothstep(0.0, 0.3, t) * (1.0 - smoothstep(0.3, 0.4, t)) + smoothstep(n - 0.45, n - 0.3, t) * (1.0 - smoothstep(n - 0.3, n, t)) * 0.8
			var u: float = clampf((t - 0.36) / (n - 0.8), 0.0, 1.0)
			rig.leap = 0.35 * sin(PI * u)
			rig.curl = 0.0
			var c: Vector3 = Vector3(0, 0.46, 0)
			var turn: Basis = Basis(Vector3.RIGHT, TAU * u * u * (3.0 - 2.0 * u))
			rig.transform = Transform3D(turn, c - turn * c + Vector3(0, 1.05 * 4.0 * u * (1.0 - u), 0.35 * sin(PI * u)))
