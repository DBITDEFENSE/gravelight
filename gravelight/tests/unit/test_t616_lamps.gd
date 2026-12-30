extends GutTest
## T-616: which lamps are drawn and which cast a shadow, how far a lamp reaches on High and Ultra, and the ground the
## train's piers take out of a walk mesh (T-614).


func test_a_lamp_under_the_ground_is_not_drawn_from_above_it() -> void:
	var yard: Vector3 = Vector3(0, 1.7, 0)
	assert_true(LampAudit.hidden(Vector3(30, -4, 0), yard, -0.4), "a cellar's lamp far off")
	assert_false(LampAudit.hidden(Vector3(8, -4, 0), yard, -0.4), "one near a stairwell stays")
	assert_false(LampAudit.hidden(Vector3(30, 3, 0), yard, -0.4), "a lamp on the same side stays")
	assert_false(LampAudit.hidden(Vector3(30, -2, 0), yard, -4.5), "the harbour's docks are open to the sky")


func test_a_lamp_over_the_ground_is_not_drawn_from_below() -> void:
	var cellar: Vector3 = Vector3(0, -4, 0)
	assert_true(LampAudit.hidden(Vector3(30, 3, 0), cellar, -0.4))
	assert_false(LampAudit.hidden(Vector3(30, -3, 0), cellar, -0.4))
	assert_false(LampAudit.hidden(Vector3(30, 3, 0), Vector3(0, -0.8, 0), -0.4), "half way up the stairs both sides are lit")


func test_only_a_strong_lamp_overhead_gets_a_shadow() -> void:
	assert_true(LampAudit.may_key("YardLamp3", 4.0, 3.0, 12.0))
	assert_false(LampAudit.may_key("MoonBounce", 4.0, 3.0, 12.0), "light that stands for the sky has none")
	assert_false(LampAudit.may_key("YardLamp3", 0.8, 3.0, 12.0), "a lantern on the floor")
	assert_false(LampAudit.may_key("YardLamp3", 4.0, 0.9, 12.0), "too weak for its shadow to be seen")
	assert_false(LampAudit.may_key("YardLamp3", 4.0, 3.0, 40.0), "a flood over a whole field")


func test_every_lamp_fades_somewhere_on_every_setting() -> void:
	for lod: String in ["low", "medium", "high", "ultra"]:
		assert_gt(LightRange.end_for(lod), 0.0, lod)
	assert_gt(LightRange.end_for("ultra"), LightRange.end_for("high"))
	assert_gt(LightRange.end_for("high"), LightRange.end_for("medium"))


func test_keys_keep_their_distance() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	for i: int in 6:
		var l: OmniLight3D = OmniLight3D.new()
		l.name = "Lamp%d" % i
		l.light_energy = 2.0 + i * 0.1
		l.omni_range = 10.0
		root.add_child(l)
		l.position = Vector3(i * 4.0, 4.0, 0)
	var n: int = LampAudit.key(root)
	assert_eq(n, 2, "20 m of lamps, one shadow every 11 m")
	assert_true((root.get_node("Lamp5") as Light3D).shadow_enabled, "the strongest first")


func test_the_walk_goes_round_a_pier_on_new_ground() -> void:
	var root: Node3D = Node3D.new()
	add_child_autofree(root)
	var line: Node3D = Node3D.new()
	line.name = "FrontExpress"
	root.add_child(line)
	var body: StaticBody3D = StaticBody3D.new()
	line.add_child(body)
	for at: Vector3 in [Vector3(5, -1, 5), Vector3(50, -1, 5), Vector3(5, 7, 5)]:   # on the ground, off it, a deck overhead
		var cs: CollisionShape3D = CollisionShape3D.new()
		var b: BoxShape3D = BoxShape3D.new()
		b.size = Vector3(1, 8 if at.y < 0 else 1, 3)
		cs.shape = b
		body.add_child(cs)
		cs.position = at
	assert_eq(StartYards.mind_piers(root, Rect2(0, 0, 20, 20)), 1)
	var marks: Array = body.get_children().filter(func(n: Node) -> bool: return n.is_in_group(&"transit_footprints"))
	assert_eq(marks.size(), 1)
	assert_true((marks[0] as CollisionShape3D).disabled, "a mark for the mesh, not a second wall")
	for m: Node in marks:
		m.remove_from_group(&"transit_footprints")
