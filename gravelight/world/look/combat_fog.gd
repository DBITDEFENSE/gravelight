extends RefCounted
## One combat modifier for the current zone. Never capture the modifier as
## part of the next room's base, or write to a flight camera's depth fog.
const CEILING := Vector2(0.025, 0.032)
var _scale := Vector2.ONE
var _base := Vector2.ZERO
var _last := Vector2.INF
var _tween: Tween


func baseline(env: Environment) -> Vector2:
	var actual := Weather.clean_fog(env)   # T-600: without the weather's share
	return _base if actual == _last else actual


func write(env: Environment, base: Vector2) -> void:
	if env.fog_mode == Environment.FOG_MODE_DEPTH:
		return
	_base = base
	# A map with its own denser authored storm must remain untouched.
	var density := (base * _scale).min(CEILING).max(base)
	env.fog_density = density.x
	env.volumetric_fog_density = density.y
	_last = Vector2(env.fog_density, env.volumetric_fog_density)


func transition(owner: Node, env: Environment, target: Vector2, seconds: float) -> void:
	if _tween != null and _tween.is_valid():
		_tween.kill()
	if seconds <= 0 or not owner.is_inside_tree():
		_apply(target, env)
		return
	_tween = owner.create_tween()
	_tween.tween_method(_apply.bind(env), _scale, target, seconds)


func _apply(value: Vector2, env: Environment) -> void:
	_scale = value
	write(env, baseline(env))
