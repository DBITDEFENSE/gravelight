extends GutTest
## T-610: from the air no district of the joined map is put away, and what comes back is drawn for the air until the
## flight is over.

const Stream := preload("res://gravelight/world/front_stream.gd")


func _box(size: float) -> MeshInstance3D:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var b: BoxMesh = BoxMesh.new()
	b.size = Vector3.ONE * size
	mi.mesh = b
	mi.visibility_range_end = 60.0
	return mi


func test_who_looks_from_above() -> void:
	var c: Camera3D = add_child_autofree(Camera3D.new())
	c.global_position = Vector3(0, 1.7, 0)
	assert_false(Stream.aloft(c), "a walker")
	c.global_position = Vector3(0, 12.0, 0)
	assert_false(Stream.aloft(c), "a rider on the raised line")
	c.global_position = Vector3(0, 40.0, 0)
	assert_true(Stream.aloft(c), "an eye this high")
	c.global_position = Vector3(0, 1.7, 0)
	c.add_to_group(&"flight_camera")
	assert_true(Stream.aloft(c), "a jet still on the runway")
	assert_false(Stream.aloft(null))


func test_a_piece_that_comes_back_is_drawn_for_the_air_and_put_back() -> void:
	var map: Node3D = add_child_autofree(Node3D.new())
	var home: Node3D = Node3D.new()
	home.name = "Harbour"
	map.add_child(home)
	var fv: FlightView = FlightView.attach(map)
	var c: Camera3D = Camera3D.new()
	map.add_child(c)
	fv.set_process(false)
	fv.cam = c
	fv.active = true
	var hall: MeshInstance3D = _box(20.0)
	var crate: MeshInstance3D = _box(1.0)
	home.add_child(hall)
	home.add_child(crate)
	fv.take_in(hall)
	fv.take_in(crate)
	assert_gt(hall.visibility_range_end, 2000.0, "a hall is seen from across the map")
	assert_eq(hall.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
	assert_between(crate.visibility_range_end, 100.0, 500.0, "a crate while it is over a few pixels tall")
	assert_eq(crate.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_OFF)
	fv.exit_profile()
	assert_eq(hall.visibility_range_end, 60.0)
	assert_eq(crate.visibility_range_end, 60.0)
	assert_eq(crate.cast_shadow, GeometryInstance3D.SHADOW_CASTING_SETTING_ON)
