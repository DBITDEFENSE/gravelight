extends GutTest
## T-644: what Bruno can do, how he learns it, and the three dogs' models.

var _was: Dictionary = {}


func before_each() -> void:
	_was = ProfileSave.profile
	ProfileSave.profile = ProfileSave.new_profile()


func after_each() -> void:
	ProfileSave.profile = _was


func test_he_knows_the_first_tricks_and_learns_the_rest_in_order() -> void:
	var c: Dictionary = FarmDog.table()["tricks"]
	assert_eq(FarmDog.known(), int(c["known"]))
	assert_eq(FarmDog.known_ids().size(), int(c["known"]))
	assert_eq(str(FarmDog.known_ids()[0]), str(c["list"][0]["id"]))
	ProfileSave.profile[FarmDog.TRICKS_KEY] = 999
	assert_eq(FarmDog.known(), (c["list"] as Array).size(), "never more than there are")
	ProfileSave.profile[FarmDog.TRICKS_KEY] = 0
	assert_eq(FarmDog.known(), int(c["known"]), "never fewer than he starts with")


func test_every_trick_moves_him_and_ends_where_it_began() -> void:
	var rig: DogRig = DogRig.new("shepherd")
	add_child_autofree(rig)
	var names: Dictionary = {}
	for r: Dictionary in DogTricks.list():
		var id: String = str(r["id"])
		var n: float = float(r["s"])
		assert_false(names.has(r["name"]), "a name of its own")
		names[r["name"]] = true
		assert_between(n, 1.0, 6.0, id)
		DogTricks.apply(rig, id, n * 0.5, n)
		var moved: float = rig.sit + rig.down + rig.beg + rig.give + rig.bow + rig.curl + rig.collapse + absf(rig.roll) + absf(rig.turn) + rig.leap
		assert_gt(moved, 0.2, "%s is something to see" % id)
		DogTricks.apply(rig, id, n, n)
		assert_almost_eq(rig.sit + rig.down + rig.beg + rig.give + rig.bow + rig.collapse, 0.0, 0.02, "%s ends standing" % id)
		assert_almost_eq(rig.position.length(), 0.0, 0.02, "%s ends where it began" % id)
	DogTricks.rest(rig)
	assert_true(rig.transform.is_equal_approx(Transform3D.IDENTITY))


func test_a_trick_nobody_knows_is_no_trick() -> void:
	assert_true(DogTricks.row("drive").is_empty())


func test_the_three_dogs_have_their_models() -> void:
	for look: String in ["shepherd", "dead", "hound"]:
		var rig: DogRig = DogRig.new(look)
		add_child_autofree(rig)
		rig.speed = 5.0
		rig.tick(0.1)
		assert_gt(rig.find_children("*", "MeshInstance3D", true, false).size(), 0, look)
