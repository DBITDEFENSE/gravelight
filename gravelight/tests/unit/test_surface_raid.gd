extends GutTest
const Leap := preload("res://gravelight/world/ride_leap.gd")
const Raid := preload("res://gravelight/world/surface_raid.gd")
var train: Dictionary
var rope: Dictionary

func before_all() -> void:
	train = GLData.load_json("res://data/gravelight/front_train.json").express_raid
	rope = GLData.load_json("res://data/gravelight/front_coast_line.json").boarding_raid

func test_no_leap_through_either_wall() -> void:
	for c: Dictionary in [train,rope]:
		for side: int in [-1,1]:
			var foot := Vector3(0,-2,side * float(c.approach_m))
			var grip := Vector3(c.window_m,1,side * (c.side_m+.3+c.skin_m))
			var path := Leap.path(c,foot,grip,side,.3)
			assert_eq(path.size(),int(c.segments)+1)
			for p in path:
				assert_gt(p.z * side,float(c.side_m)+.3)
			assert_almost_eq(Leap.sample(path,1.0),grip,Vector3.ONE*.001)
			assert_true(Leap.path(c,foot,grip,-side,.3).is_empty())
			assert_true(Leap.path(c,foot,grip*Vector3(1,1,-1),side,.3).is_empty())
			assert_true(Leap.path(c,foot,grip + Vector3.RIGHT * float(c.end_m),side,.3).is_empty())
			assert_true(Leap.path(c,foot - Vector3.UP * float(c.max_leap_m),grip,side,.3).is_empty())

func test_upright_capsule_sweep_and_occupied_landing() -> void:
	var z := Zombie.new()
	add_child_autofree(z)
	var block := StaticBody3D.new()
	var volume := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.1,.2,.1)
	volume.shape = shape
	block.add_child(volume)
	add_child_autofree(block)
	var a := Vector3(30,5,30)
	var b := a + Vector3.RIGHT * 5.0
	block.global_position = b + Vector3.UP
	await get_tree().physics_frame
	await get_tree().physics_frame
	assert_false(Leap.clear(z,a,b))
	assert_false(Leap.clear(z,a,b + Vector3.RIGHT))
	assert_true(Leap.clear(z,a,b-Vector3.RIGHT))

func test_per_ticket_damage_and_points_include_multipliers() -> void:
	var ledger := {"damage":float(train.damage_cap),"remaining":int(train.point_cap)}
	var taken := 0.0
	for i in 20:
		taken += Raid.damage_left(ledger,train.hit_damage)
	assert_eq(taken,float(train.damage_cap))
	var z := Zombie.new()
	autofree(z)
	z.boarding = {"budget":ledger}
	var before := Economy._scrip.duplicate()
	var mult := Economy.multiplier
	Economy.multiplier = 2
	for i in 8:
		z._combat_award(1,73)
	assert_eq(Economy.get_scrip(1)-int(before.get(1,0)),int(train.point_cap))
	assert_eq(ledger.remaining,0)
	Economy._scrip = before
	Economy.multiplier = mult

func test_round_progress_and_a_broken_line_raise_pressure() -> void:
	assert_lt(Raid.wave_size(train,1,1,false), Raid.wave_size(train,15,1,false))
	assert_lt(Raid.wave_size(train,1,1,false), Raid.wave_size(train,1,2,false))
	assert_lt(Raid.wave_size(train,1,1,false), Raid.wave_size(train,1,1,true))
	assert_lt(Raid.wave_size(rope,15,2,true), Raid.wave_size(train,15,2,true))
	assert_eq(Raid.wave_size(train,100,3,true),int(train.max_wave))
