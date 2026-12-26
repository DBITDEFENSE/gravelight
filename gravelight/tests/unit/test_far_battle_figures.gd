extends GutTest
## T-579: the far battles' people (FrontBattleFigures): the cast skinned once to fixed poses.
const Figures := preload("res://gravelight/world/front_battle_figures.gd")
var data: Dictionary


func before_all() -> void:
	data = GLData.load_json("res://data/gravelight/front_war.json").far_battles


func _tris(mesh: ArrayMesh) -> int:
	return (mesh.surface_get_arrays(0)[Mesh.ARRAY_INDEX] as PackedInt32Array).size() / 3


func _floor(mesh: ArrayMesh) -> float:
	var low := INF
	for v: Vector3 in (mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX] as PackedVector3Array):
		low = minf(low, v.y)
	return low


func test_attackers_are_four_moments_of_the_cast() -> void:
	var made: Dictionary = Figures.figure(str(data.casts.attack), "attack", str(data.attack_clip), int(data.figure_tris[0]))
	assert_eq((made.frames as Array).size(), 4)
	assert_null(made.hold)
	assert_not_null(made.texture)
	for mesh: ArrayMesh in made.frames:
		assert_between(_tris(mesh), 300, 1400)
		assert_almost_eq(_floor(mesh), 0.0, 0.001)
	var first: PackedVector3Array = (made.frames[0] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var third: PackedVector3Array = (made.frames[2] as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	assert_ne(first, third, "the stride moves the limbs")


func test_defenders_stand_to_fire_with_a_rifle() -> void:
	var made: Dictionary = Figures.figure(str(data.casts.defend), "defend", str(data.attack_clip), int(data.figure_tris[0]))
	assert_eq((made.frames as Array).size(), 4)
	assert_not_null(made.hold)
	var muzzle: Vector3 = made.muzzle
	assert_lt(muzzle.z, -0.6, "the muzzle is out in front")
	assert_between(muzzle.y, 1.1, 1.7)
	assert_almost_eq(_floor(made.hold as ArrayMesh), 0.0, 0.001)
	var plain := 0   # the rifle's vertices take no texture
	for c: Color in ((made.hold as ArrayMesh).surface_get_arrays(0)[Mesh.ARRAY_COLOR] as PackedColorArray):
		if c.a < 0.5:
			plain += 1
	assert_eq(plain, 72, "the rifle is three boxes")


func test_the_lighter_level_is_lighter_and_cached() -> void:
	var full: Dictionary = Figures.figure(str(data.casts.attack), "attack", str(data.attack_clip), int(data.figure_tris[0]))
	var light: Dictionary = Figures.figure(str(data.casts.attack), "attack", str(data.attack_clip), int(data.figure_tris[1]))
	assert_lt(_tris(light.frames[0] as ArrayMesh), _tris(full.frames[0] as ArrayMesh))
	assert_same(full, Figures.figure(str(data.casts.attack), "attack", str(data.attack_clip), int(data.figure_tris[0])))
	assert_true(Figures.figure("no_such_cast", "attack", str(data.attack_clip), 600).is_empty())
