extends Node
## Loads every tuning table from res://data/gravelight/*.json once at startup.
## Logic reads numbers from here and never hardcodes them.

const DATA_DIR: String = "res://data/gravelight/"
const TABLES: PackedStringArray = [
	"movement",   # Update 02 §1: acceleration, sprint, mantle, camera feel (Player)
	"economy", "rounds", "player", "perks", "powerups", "crate", "traps",
	"weapons", "enemies", "input_defaults", "world", "map01", "net", "bots", "campaign", "anim",
	"bosses/cousins", "bosses/likeness",   # the homage bosses (HB1): table("bosses/cousins") reads data/gravelight/bosses/cousins.json
	"bosses/map01", "bosses/map02", "bosses/map03",   # UPDATE 10 C5: PAUL (map01), THE SLENDER + der Kielholer (map02), the Morgenrot hook (map03)
	"bosses/map04",   # Map 4 "Fernflug" bosses (UPDATE 07): the Kranführer, the Bordwart, the Test Pilot, the Account Manager
	"bank",   # T-136: the savings bank (BankAccount)
	"weapon_locker",   # T-263: the arms locker (WeaponLocker)
	"soundtrack",   # T-631: the album the radios, the jukebox and the music easter eggs play (Soundtrack)
	"fear", "snatch",   # T-419: the Deep's ambushes and the Fear Director (FearDirector, ScareSpot); T-420: the snatching Nachtmahr
	"online",   # T-138: online lobbies (LobbyService), WebRTC ICE servers, rejoin grace, timeouts
	"lobby",   # T-303: lobby tags, map vote, kick block, Play Again, recent squadmates, the 3D squad lineup
	"companions",   # T-135: one more companion per map (MapCompanion)
	"pilot",   # T-126: GRAVELIGHT ONE's trapped pilot (TrappedPilot), Map 0's wreck
	"squads",   # T-142: the relief squads (ReliefSquad, Soldier, SoldierBrain)
	"vfx",   # UPDATE 05 section 6 (T-095): muzzle flashes, casings, impact debris, atmosphere (Effects)
	"jet",   # T-295: the Ho 229 the players fly (JetFlight, JetRules), the Nachtmahr demons
	"squad_social",   # UPDATE 22 (T-304): gestures, chalk marks, quick chat, the feed, the lineup
	"voice_chat",   # T-564: the voice chat's format, jitter buffer, open-mic gate and relay limits (VoiceChat)
	"gunfeel",   # UPDATE 25 (T-350): the first-person feel that is not per weapon (camera, gun spring layers, off-hand, brass); GLFeel lays presets over it
	"melee",   # UPDATE 25 (T-355): knife lunge, shove, body shield, which enemies may be shoved or held
	# UPDATE 27 (T-360 contract): one table per section, so the sections do not share a file
	"takedowns",   # T-361: takedown rules, the move table, the chain and its rewards, enemy and boss flags
	"takedown_fx",   # T-362: how takedowns look, sound and feel
	"jet_assist",   # T-363: the Ho 229's assist levels (JetAssist: easy / assisted / direct)
	"jet_landing",   # T-364: the auto-land, the glide guide, the forgiving touchdown limits
	"jet_weapons",   # T-365: the guided missile, the rocket salvo, the lock-on, target marks, the bomb sight
	"flight_school",   # T-366: the flight school's lessons
	"v2_intercept",   # T-367: the rocket site's launches and the interception perk
	"bosses/totenvogel",   # T-369: the airship boss
	# UPDATE 27b (T-372 contract): the owner's follow-up, one table per section
	"jet_controls",   # T-374: key hints, the keyboard's ramps, ground avoidance (JetGcas)
	"jet_flak",   # T-375: flak past the map's edge
	"jet_bailout",   # T-376: the eject, the fall under the canopy, the demons on the way down
	"vehicle_bots",   # T-377: bot mode in the jet and the tank
	"jet_perf",   # T-373: flight-time visibility ranges and budgets
	"bosses/koloss",   # T-409: DER KOLOSS, the brute that comes every few rounds on Map 0 and Map 1 (Koloss, KolossRound)

]

var _tables: Dictionary = {}


func _ready() -> void:
	reload()


func reload() -> void:
	_tables.clear()
	for table_name: String in TABLES:
		_tables[table_name] = load_json(DATA_DIR + table_name + ".json")


func table(table_name: String) -> Dictionary:
	# 2026-12-11 cleanup: ~100-300 calls a frame. A debug build (the editor binary the launcher runs) formats an
	# assert's message on every call even when it passes, so the message is built only on a miss.
	var t: Variant = _tables.get(table_name)
	if t == null:
		assert(false, "Unknown data table: %s" % table_name)
	return t


static func load_json(path: String) -> Dictionary:
	var text: String = FileAccess.get_file_as_string(path)
	if text.is_empty():
		push_error("Data file missing or empty: %s" % path)
		return {}
	var parsed: Variant = JSON.parse_string(text)
	if parsed is Dictionary:
		return parsed
	push_error("Data file is not a JSON object: %s" % path)
	return {}
