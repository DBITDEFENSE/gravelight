extends RefCounted
## Each block has its own schema. Repair missing fields without overwriting
## unknown fields written by a more recent build.
const REG := {
	"record":{"bytes":12288,"merge":"max","seed":{
		"v":1,"seeded":false,"time":{"map":{},"char":{},"crew":{},"classic":0.0},
		"matches":0,"rounds":0,"kills":{"total":0,"head":0,"melee":0,"explosive":0,"vehicle":0,"enemy":{},"boss":{}},
		"acc":{"shots":0,"hits":0},"dmg":{"dealt":0,"taken":0},"downs":0,"revives":0,"deaths":0,
		"scrip":{"earned":0,"spent":0},"doors":0,"perks":0,"crate":0,"crucible":0,"boards":0,
		"bosses":{},"eggs":{},"vehicles":{},"roles":{},"sundries":{"used":{}},"challenges":0,
		"base":{"key":"","row":{}}
	}},
	"best_runs":{"bytes":12288,"merge":"best","seed":{"v":1,"maps":{}}},
	"gun_history":{"bytes":18432,"merge":"max","seed":{"v":1,"guns":{}}},
	"unseen":{"bytes":3072,"merge":"union","seed":{"v":1,"items":[]}}
}


static func _shape(value: Variant, seed: Dictionary) -> Dictionary:
	var out: Dictionary = value if value is Dictionary else {}
	for key: String in seed:
		var expected: Variant = seed[key]
		var current: Variant = out.get(key)
		if expected is Dictionary:
			out[key] = _shape(current, expected)
		elif expected is Array:
			if not current is Array:
				out[key] = []
		elif expected is int or expected is float:
			var valid := (current is int or current is float) and is_finite(float(current)) and float(current) >= 0.0
			if not valid:
				out[key] = expected
			elif expected is int:
				out[key] = int(current)
		elif typeof(current) != typeof(expected):
			out[key] = expected
	return out


static func shape_all(p: Dictionary) -> void:
	for key: String in REG:
		p[key] = _shape(p.get(key), REG[key].seed)


static func defaults() -> Dictionary:
	var p := {}
	shape_all(p)
	return p


static func sizes(p: Dictionary) -> Dictionary:
	var out := {}
	for key: String in REG:
		out[key] = JSON.stringify(p.get(key)).to_utf8_buffer().size()
	return out
