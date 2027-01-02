extends GutTest
## T-639 to T-642: the rows of data/gravelight/theater.json that the Hollow Theater is built from.

const ROWS := "res://data/gravelight/theater.json"
const QUEST := "res://data/gravelight/quests/map00_theater.json"
const ZONES: Array[String] = ["HOLLOW_HOUSE", "HOLLOW_STAGE", "HOLLOW_WEST", "HOLLOW_EAST", "HOLLOW_UNDER"]

var t: Dictionary

func before_all() -> void:
	t = GLData.load_json(ROWS)

func _v(a: Array) -> Vector3:
	return Vector3(a[0], a[1], a[2])

func _zone_at(p: Vector3) -> String:
	for z: Dictionary in t.zones:
		var lo := _v(z.min)
		var hi := _v(z.max)
		if p.x >= lo.x and p.x <= hi.x and p.y >= lo.y - 0.3 and p.y <= hi.y and p.z >= lo.z and p.z <= hi.z:
			return z.id
	return ""

func test_every_zone_is_closed_off_and_has_two_ways_in() -> void:
	var ways := {}
	var outside := 0
	for d: Dictionary in t.doors:
		assert_gt(int(d.cost), 0, "%s has a price" % d.id)
		assert_eq((d.zones as Array).size(), 2, "%s joins two places" % d.id)
		for z: String in d.zones:
			if z in ZONES:
				# doors sharing a link are one purchase, but still separate ways through
				ways[z] = int(ways.get(z, 0)) + 1
			else:
				outside += 1
				assert_eq(z, "GALLERIES", "%s comes out on the map" % d.id)
	assert_eq(outside, 2, "two tunnels to the rest of the map")
	for z: String in ZONES:
		assert_gt(int(ways.get(z, 0)), 1, "%s is no dead end" % z)

func test_there_are_three_round_tours() -> void:
	# a connected plan with E joins between N places holds E - N + 1 independent loops
	var joins := {}
	for d: Dictionary in t.doors:
		joins[d.link if str(d.link) != "" else d.id] = d.zones
	var nodes := {}
	for k: String in joins:
		for z: String in joins[k]:
			nodes[z] = true
	assert_gt(joins.size() - nodes.size() + 1, 2)

func test_spawns_stand_in_their_zone_and_every_zone_has_some() -> void:
	var n := {}
	for s: Dictionary in t.spawns:
		assert_eq(_zone_at(_v(s.pos)), s.zone, "%s %s" % [s.name, s.pos])
		n[s.zone] = int(n.get(s.zone, 0)) + 1
	for z: String in ZONES:
		assert_gt(int(n.get(z, 0)), 3, z)

func test_rooms_hide_each_other_both_ways() -> void:
	var list: Dictionary = t.rooms.list
	var hidden: Dictionary = t.rooms.hidden
	for a: String in hidden:
		assert_true(list.has(a), a)
		for b: String in hidden[a]:
			assert_true(list.has(b), b)
			assert_ne(a, b)
			assert_true(a in (hidden.get(b, []) as Array), "%s hides %s, so %s hides %s" % [a, b, b, a])

func test_stock_sells_things_the_game_has() -> void:
	var perks: Dictionary = GLData.load_json("res://data/gravelight/perks.json")
	var text := JSON.stringify(perks)
	for p: Dictionary in t.stock.perks:
		assert_true(text.contains("\"%s\"" % p.perk), p.perk)
		assert_ne(_zone_at(_v(p.pos)), "", p.perk)
	var guns := FileAccess.get_file_as_string("res://data/gravelight/weapons.json")
	for g: Dictionary in t.stock.guns:
		assert_true(guns.contains("\"%s\"" % g.weapon), g.weapon)

func test_lamps_and_signs_belong_to_a_room() -> void:
	for key: String in ["lights", "motes", "fog", "bills", "signs"]:
		for row: Dictionary in t[key]:
			assert_true((t.rooms.list as Dictionary).has(row.room), "%s: %s" % [key, row.room])
	for r: String in t.power.rooms:
		assert_true((t.rooms.list as Dictionary).has(r), r)
	assert_eq((t.power.rooms as Array).size(), (t.rooms.list as Dictionary).size(), "the board lights every room")

func test_the_winter_king_can_be_played() -> void:
	var q: Dictionary = GLData.load_json(QUEST)
	assert_eq(q.map, "map00_crossroads")
	assert_eq((q.steps as Array).size(), 5)
	var seen := {}
	for s: Dictionary in q.steps:
		for need: String in s.requires:
			assert_true(seen.has(need), "%s comes after %s" % [s.id, need])
		seen[s.id] = true
	assert_eq(q.steps[0].params.flag, t.power.flag)
	assert_eq(int(q.steps[1].params.count), (t.quest.reels as Array).size())
