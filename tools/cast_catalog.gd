extends RefCounted
## One lazy-loaded preview per distinct body. Identity aliases are scoped to
## the source table (the inn's Pohl and the airship's Pohl are different people).

const ACTOR := preload("res://gravelight/enemies/winder.gd")
const WINDER := preload("res://gravelight/enemies/winder.tscn")
const MOTION := preload("res://tools/cast_motion.gd")
const CREATURE := preload("res://tools/cast_creature.gd")
const CREATURES := ["noriker", "totenhund", "hoellenhund", "totenross", "nachtmahr"]
const HUMAN_GROUPS := {
	"The squad": ["dutch", "peg", "deacon", "wren"],
	"Crossroads Inn": ["jakub", "rother", "kubiak", "pohl"],
	"Inn regulars": ["trudi", "sobotta", "wiesner", "brandt"],
	"Field crew": ["kroll", "ammer", "petersen", "jette"],
	"Bank staff": ["teller", "teller_jessen", "teller_ruhland", "teller_pruitt"],
	"Hangar and aid station": ["ogpohl", "selwyn", "riedl", "medic"],
	"Salt works": ["miners", "miner_b", "miner_c", "radio"],
	"Kaltenbrunn": ["deserter", "widow", "courier", "dee"],
	"Factory and railway": ["hale", "siedlung_father", "railwayman", "harms"],
	"Coastal survivors": ["bartsch", "lenz", "schramm", "kahlke"],
	"Allied patrols": ["pietsch", "partisan", "soviet_scout", "volkssturm"],
	"Relief crews": ["commando", "shore_party", "paratrooper", "mp"],
}
const ENEMY_GROUPS := {
	"The fallen": ["soldier", "villager", "miner", "labstaff"],
	"Harbour": ["technician", "sailor", "dockworker", "nurse"],
	"The returned": ["soviet", "soviet_tunic", "soviet_burial", "fire_zombie"],
	"Flooded works": ["drowned", "drowned_diver", "bellringer", "glasshide"],
	"Air crew": ["airship_crew", "bordschuetze", "jumpjockey", "duesenlaeufer"],
	"Test range": ["suited", "burrower", "canary", "backorder"],
	"Pit bosses": ["foreman", "screamer", "der_kielholer", "der_koloss"],
	"The Cousins and Paul": ["cousin_hammer", "cousin_reach", "cousin_alix", "paul"],
	"Command": ["kranfuehrer", "bordwart", "account_manager", "testpilot"],
	"Night watch": ["the_slender", "fuhrmann", "villager_f", "ganger"],
}
const TITLES := {
	"winder": "Winder Operator",
	"noriker": "The carters’ Noriker",
	"totenross": "Das Totenross",
	"totenhund": "Totenhund",
	"hoellenhund": "Der Höllenhund",
	"miners": "Alois Brzezina",
	"miner_b": "Salt miner II",
	"miner_c": "Salt miner III",
	"riedl": "Anselm Riedl",
	"medic": "Matthias Roth",
	"radio": "Marta Seidl",
	"deserter": "Gerd Lanz",
	"widow": "Hanne Ebert",
	"courier": "Lotte Hager",
	"dee": "Sgt. Dee Marchetti",
	"hale": "Mr. Hale",
	"siedlung_father": "Erich Wendel",
	"railwayman": "Otto Brack",
	"harms": "Liese Harms",
	"bartsch": "Paul Bartsch",
	"lenz": "Martha Lenz",
	"schramm": "Hedda Schramm",
	"kahlke": "Hinrich Kahlke",
	"pietsch": "Jonas Pietsch",
	"mp": "Military police",
	"ganger": "Gänger",
	"villager_f": "Farmhand",
	"bordschuetze": "Bordschütze",
	"duesenlaeufer": "Düsenläufer",
	"fuhrmann": "Der Fuhrmann",
	"kranfuehrer": "Kranführer",
	"jumpjockey": "Jump Jockey",
	"labstaff": "Lab staff",
	"volkssturm": "Volkssturm",
	"testpilot": "Test pilot",
	"the_slender": "The Slender",
	"der_kielholer": "Der Kielholer",
	"der_koloss": "Der Koloss",
	"soviet": "Soviet winter coat",
	"soviet_burial": "Soviet burial shroud",
	"soviet_tunic": "Soviet tunic",
}
const EXTRA_IDS := {"ruhland": "teller_ruhland", "jessen": "teller_jessen", "pohl": "ogpohl"}
const ENEMY_IDS := {"kielholer": "drowned", "kielholer_diver": "drowned_diver"}

var ids := PackedStringArray()
var categories := {}
var living := {}
var people: Dictionary
var boss_scales := {}
var human_motion: AnimationLibrary


func _init() -> void:
	people = JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/art/people.json"))["people"]
	for table: String in ["koloss", "cousins", "map01", "map02", "map04"]:
		var path := "res://data/gravelight/bosses/%s.json" % table
		var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
		for boss: Dictionary in data.bosses.values():
			boss_scales[boss.boss_id] = boss.get("height", 1.0)
	_add_group("Crossroads Inn", ["winder"], false)
	for group: String in HUMAN_GROUPS:
		_add_group(group, HUMAN_GROUPS[group], true)
	for group: String in ENEMY_GROUPS:
		_add_group(group, ENEMY_GROUPS[group], false)
	_add_group("Creatures", CREATURES, false)


func _add_group(group: String, members: Array, human: bool) -> void:
	for key: String in members:
		ids.append(key)
		categories[key] = group
		living[key] = human


func title(key: String) -> String:
	return people.get(key, {}).get("name", TITLES.get(key, key.capitalize()))


func height(key: String) -> float:
	return boss_scales.get(key, people.get(key, {}).get("height", 1.0))


func make_actor(key: String) -> Node3D:
	if key in CREATURES:
		var creature := CREATURE.new()
		creature.setup(key)
		return creature
	if key == "winder":
		return WINDER.instantiate()
	if not categories.has(key):
		return null
	var scene := load("res://assets/ours/characters/cast/char_%s.glb" % key) as PackedScene
	if scene == null:
		return null
	var actor := ACTOR.new()
	actor.name = key
	actor.scale = Vector3.ONE * height(key)
	var model := scene.instantiate()
	model.name = "Model"
	actor.add_child(model)
	var player := AnimationPlayer.new()
	player.name = "AnimationPlayer"
	actor.add_child(player)
	if living[key]:
		if not human_motion:
			human_motion = MOTION.library()
		actor.motion = human_motion
	return actor
