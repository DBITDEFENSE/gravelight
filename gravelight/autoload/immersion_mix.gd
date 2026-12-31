extends RefCounted
## Claude Zombies one-shot routing. Reuse the existing listener room model and send the
## reflections through SFX so all the existing volume, ducking and vacuum controls still apply.

const ROOM_BUS: StringName = &"WorldReflections"
const ROOM_NAME: String = "GravelightReflections"
const DOWNED_NAME: String = "GravelightDowned"
const PRIORITY: StringName = &"gravelight_audio_priority"
const MAX_PROBES: int = 8

var downed: bool = false
var _room: AudioEffectReverb
var _poll: float = 0.0


static func is_report(key: String, entry: Dictionary) -> bool:
	if bool(entry.get("loop", false)):
		return false
	if key in ["gun_launcher", "fire_panzerschreck", "fire_bazooka"]:
		return true
	return str(entry.get("attenuation", "")) == "weapon" and (key.begins_with("fire_") or key.begins_with("gun_"))


static func routed_bus(key: String, bus: StringName, report: bool) -> StringName:
	if bus == &"SFX" and (report or key.begins_with("stage_") or key.begins_with("footstep_") \
			or key.begins_with("board_") or key.begins_with("reload_") or key == "nachtglas_layer"):
		return ROOM_BUS
	return bus


static func probe_needed(key: String) -> bool:
	return key.begins_with("footstep_") or key in ["zombie_step", "board_break", "board_slam", "stage_tear"]


## Distance is sampled at voice admission. Equal priorities are resolved by age within a key
## and round robin across the entire pool. A rejected sweetener can never evict the main cue.
static func priority(key: String, entry: Dictionary, distance_squared: float) -> int:
	var score: int = 52
	if entry.has("priority"):
		score = int(entry["priority"])
	elif str(entry.get("bus", "")) in ["VO", "Jingles", "VODry"] or key.begins_with("ui_") \
			or key.begins_with("player_") or key.begins_with("hit") or key.begins_with("kill") or key == "headshot":
		score = 96
	elif key in ["zombie_attack", "sprinter_pounce", "sprinter_scream", "gun_dry", "power_on", "heartbeat"] \
			or key.begins_with("boss_") or key.begins_with("reload_"):
		score = 84
	elif is_report(key, entry):
		score = 73
	elif key.begins_with("zombie_") or key.begins_with("footstep_"):
		score = 46
	elif str(entry.get("bus", "")) == "Ambience" or key.begins_with("gear_rattle"):
		score = 32
	return score - mini(28, int(sqrt(maxf(0.0, distance_squared)) * 0.9))


static func distance_blend(metres: float) -> float:
	return smoothstep(10.0, 28.0, metres)


static func _effect(bus: int, effect_name: String) -> int:
	for index: int in AudioServer.get_bus_effect_count(bus):
		if AudioServer.get_bus_effect(bus, index).resource_name == effect_name:
			return index
	return -1


func prepare() -> void:
	var bus: int = AudioServer.get_bus_index(ROOM_BUS)
	if bus < 0:
		bus = AudioServer.bus_count
		AudioServer.add_bus()
		AudioServer.set_bus_name(bus, ROOM_BUS)
	AudioServer.set_bus_send(bus, &"SFX")
	var index: int = _effect(bus, ROOM_NAME)
	if index < 0:
		_room = AudioEffectReverb.new()
		_room.resource_name = ROOM_NAME
		_room.wet = 0.0
		_room.dry = 1.0
		AudioServer.add_bus_effect(bus, _room)
		AudioServer.set_bus_effect_enabled(bus, AudioServer.get_bus_effect_count(bus) - 1, false)
	else:
		_room = AudioServer.get_bus_effect(bus, index) as AudioEffectReverb


func poll_room(delta: float, source: AudioEffectReverb) -> void:
	_poll -= delta
	if _poll > 0.0 or _room == null:
		return
	_poll = 0.10
	var wet: float = clampf(source.wet * 1.4, 0.0, 0.22) if source != null else 0.0
	if wet > 0.0:
		_room.room_size = source.room_size
		_room.damping = source.damping
		_room.spread = source.spread
		_room.hipass = source.hipass
		_room.predelay_msec = source.predelay_msec
		_room.predelay_feedback = source.predelay_feedback
	if (_room.wet > 0.0) != (wet > 0.0):
		var bus: int = AudioServer.get_bus_index(ROOM_BUS)
		if bus >= 0:
			var idx: int = _effect(bus, ROOM_NAME)
			if idx >= 0:
				AudioServer.set_bus_effect_enabled(bus, idx, wet > 0.0)
	_room.wet = wet


## Independent named filters let the scream, vacuum and last-stand effects overlap.
## Voices and music keep their intelligibility.
func set_downed(on: bool) -> void:
	if downed == on:
		return
	downed = on
	for key: StringName in [&"SFX", &"Ambience"]:
		var bus: int = AudioServer.get_bus_index(key)
		if bus < 0:
			continue
		var index: int = _effect(bus, DOWNED_NAME)
		if index < 0 and on:
			var low: AudioEffectLowPassFilter = AudioEffectLowPassFilter.new()
			low.resource_name = DOWNED_NAME
			low.cutoff_hz = 1750.0 if key == &"SFX" else 950.0
			low.resonance = 0.22
			AudioServer.add_bus_effect(bus, low)
			index = AudioServer.get_bus_effect_count(bus) - 1
		if index >= 0:
			AudioServer.set_bus_effect_enabled(bus, index, on)
