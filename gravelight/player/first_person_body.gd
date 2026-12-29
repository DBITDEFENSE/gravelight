extends Node3D
## One skeleton for the full cast shadow and the local jacket, trousers and boots.
## The camera and weapon holder remain independent of the body motion.
var rig: PersonRig
var suit: MeshInstance3D
var _player: Player
var _stride: RefCounted
var _identity := ""
var _outfit := ""
static var _suit_shader: Shader


func _ready() -> void:
	_player = get_parent() as Player
	process_priority = _player.process_priority + 1
	_stride = preload("res://gravelight/player/local_stride.gd").new()
	_dress()


func _dress() -> void:
	var character := String(_player.character_id)
	var outfit := _player.weapons._arms_outfit
	if character == _identity and outfit == _outfit:
		return
	if rig != null:
		rig.hide()
		rig.queue_free()
		suit = null
	_identity = character
	_outfit = outfit
	rig = PersonRig.new()
	add_child(rig)
	if not rig.setup(character, false, outfit):
		return
	rig.body.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
	var mesh := rig.body.mesh
	if not mesh.has_meta("first_person_mesh") or not mesh.has_meta("cast_fabric"):
		return
	suit = MeshInstance3D.new()
	suit.name = "Uniform"
	suit.mesh = mesh.get_meta("first_person_mesh")
	suit.layers = rig.body.layers
	suit.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rig.skeleton.add_child(suit)
	suit.skeleton = NodePath("..")
	suit.skin = rig.body.skin
	var cloth: ShaderMaterial = mesh.get_meta("cast_fabric")
	if _suit_shader == null:
		_suit_shader = Shader.new()
		_suit_shader.code = "#define LOCAL_SUIT\n" + cloth.shader.code
	var local := ShaderMaterial.new()
	local.shader = _suit_shader
	for uniform: Dictionary in cloth.shader.get_shader_uniform_list():
		var key: StringName = uniform.name
		var value: Variant = cloth.get_shader_parameter(key)
		if value != null:
			local.set_shader_parameter(key, value)
	suit.set_surface_override_material(0, local)
	if suit.mesh.get_surface_count() > 1:
		var gear := local.duplicate(false) as ShaderMaterial
		gear.set_shader_parameter("cast_atlas", false)
		gear.set_shader_parameter("cast_has_normal", false)
		gear.set_shader_parameter("cast_has_orm", false)
		suit.set_surface_override_material(1, gear)


func _process(delta: float) -> void:
	var p := _player
	visible = p.camera.current and not p.spectating and not p.noclip and not p.downed \
			and (p.carry == null or p.carry is LadderClimb)
	if not visible:
		return
	_dress()
	if rig.skeleton == null:
		return
	# Match the interpolated eye position while keeping hips behind the eyes.
	var offset := Vector3.ZERO
	if p.smooth_view and p._view_live and p._tick_prev.is_finite() and p._tick_cur.is_finite():
		var target := p._tick_prev.lerp(p._tick_cur, Engine.get_physics_interpolation_fraction())
		offset = p.global_basis.inverse() * (target - p.global_position)
	position = Vector3(0, 0, 0.34) + offset
	_stride.call("update", rig, p, delta)
	if suit != null:
		suit.visible = not p.prone and not p.sliding
