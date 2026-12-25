extends GutTest
const Battles := preload("res://gravelight/world/front_battles.gd")
var data: Dictionary

func before_all() -> void:
	data = GLData.load_json("res://data/gravelight/front_war.json").far_battles

func test_reconnect_uses_host_epoch() -> void:
	var peer := NetMatch.new()
	peer._clock.h = Time.get_ticks_msec() - 914500
	assert_almost_eq(peer.host_clock_seconds(), 914.5, 0.05)
	peer.free()
	for site: Dictionary in data.sites:
		var at := Battles.battle_state(data, 1944, site.id, 914.5, 20)
		var remote := Battles.battle_state(data, 1944, site.id, 900 + 14.5, 20)
		assert_eq_deep(at, remote)
		assert_ne(Battles.phase(1944, site.id, data.cycle_s), Battles.phase(1945, site.id, data.cycle_s))

func test_flash_precedes_sound_and_retreat() -> void:
	var start: float = data.cycle_s - Battles.phase(87, "pass", data.cycle_s)
	var flash := Battles.battle_state(data,87,"pass",start + .01,data.sound_mps)
	var heard := Battles.battle_state(data,87,"pass",start + 1.01,data.sound_mps)
	assert_eq(flash.heard + 1, flash.flash)
	assert_eq(heard.heard, flash.flash)
	assert_false(flash.broken)
	assert_true(Battles.battle_state(data,87,"pass",start + data.cycle_s * .8,0).broken)

func test_route_coverage() -> void:
	var ids := {}
	var routes := {"rope":0,"main":0,"north":0}
	for row: Dictionary in data.sites:
		assert_false(ids.has(row.id))
		ids[row.id] = true
		if row.has("route"):
			routes[row.route] += 1
	assert_gte(routes.rope,3)
	assert_gte(routes.main + routes.north,6)
	assert_lt(data.detail.low, data.detail.medium)
	assert_lt(data.detail.medium, data.detail.high)
