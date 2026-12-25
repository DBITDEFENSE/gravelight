extends Interactable
## Shared ritual. The host binds each toll to one living guardian. After
## the third fight the altar can bind the weapon to one survivor's seat.
const Guardian := preload("res://gravelight/world/bell_guardian.gd")
const Claim := preload("res://gravelight/world/bell_claim.gd")
const CHAPEL := &"deep_bell_chapel"
const SIDINGS := &"deep_bell_sidings"
const ECHOES := &"deep_bell_echoes"
static var GOAL: int:
	get: return int(Guardian.rules().echoes)


var _remote_phase := &""
var _remote_fx: Node
var _remote_actor: Zombie
var _remote_serial := -1
var _remote_retry := 0.0   # a client builds a guardian's presence once; a failed build is tried again after a beat, never every tick
const BOTTOM := &"deep_bell_bottom"
const PLACES := [
	[Vector3(21.23, -10, 10.91), 0.92, -90.0, "I   •   CHAPEL"],
	[Vector3(18, -19, 21.28), 0.8, 180.0, "II   •   SIDINGS"],
	[Vector3(26, -27, 8), 1.16, 0.0, "III   •   THE BOTTOM"],
]

var stage: int
var bell: Node3D
var crystal: MeshInstance3D
var glow: StandardMaterial3D
var last_active := false
var light: OmniLight3D
var encounter: Guardian


static func echoes() -> int:
	return int(GameState.flags.get(ECHOES, 0))


static func step() -> int:
	if not GameState.has_flag(CHAPEL):
		return 0
	if Guardian.rules().require_power_before_sidings and not GameState.has_flag(&"deep_lit_once"):
		return 1
	if not GameState.has_flag(SIDINGS):
		return 2
	if echoes() < GOAL and not (Guardian.rules().cache_substitutes_for_echoes and GameState.has_flag(&"deep_cache")):
		return 3
	return 5 if GameState.has_flag(BOTTOM) else 4


static func task(_pid: int) -> String:
	if Claim.owner() != 0:
		return ""
	if Guardian.current() >= 0:
		return Guardian.objective()
	match step():
		0: return "Ring the bell at the Smugglers’ Chapel altar"
		1: return "Take the lift down and restore power in Pump Hall"
		2: return "Follow the rails east and ring the Sidings bell"
		3: return "Echoes  %d / %d    •    Kill enemies below or break the Cache seal" % [echoes(), GOAL]
		4: return "Take the last shaft down and ring the bell at the Bottom"
	return "Claim Totenglocke at the Bottom   •   One owner per match"


func _ready() -> void:
	interact_offset = Vector3.UP * (float(PLACES[stage][1]) + 0.61)
	interact_size = Vector3(1.05, 1.32, 1.05)
	super._ready()
	if stage == 0:
		# A restored map has its cleared stages but no transient fight actor.
		if Net.is_authority() and Guardian.current() >= 0:
			Guardian.reset_active()
		GLBus.enemy_killed_at.connect(_on_kill)


## The existing world snapshot carries the latest cue for spectators and
## late arrivals. Wait for the matching puppet before consuming its serial.
func _physics_process(delta: float) -> void:
	if not Net.is_client() or Net.session == null:
		return
	_remote_retry = maxf(0.0, _remote_retry - delta)
	var cue: Dictionary = GameState.flags.get(Guardian.DUEL, {})
	if int(cue.get("stage", -1)) != stage:
		if is_instance_valid(_remote_fx):
			_remote_fx.end(GameState.has_flag(Guardian.CLEARED[stage]))
		_remote_fx = null
		_remote_actor = null
		_remote_serial = -1
		_remote_phase = &""
		_remote_retry = 0.0
		return
	var net_id := int(cue.get("actor", -1))
	if net_id < 0:
		return
	var actor: Zombie = Net.session.zombie_by_net_id(net_id)
	if not is_instance_valid(actor):
		return
	var arriving: bool = cue.get("state") == &"arriving"
	if _remote_actor != actor or not is_instance_valid(_remote_fx):
		# 2026-12-19 (the owner reported a freeze at the ring online; it did not reproduce in the loopback runs, so this
		# is a guard, not a proven cause): a presence that could not be built, or that went with a puppet the host
		# recycled, used to be built again on the very next tick, sixty times a second: its echo node, lamp, mist,
		# sounds and procedural fittings each time. One build per puppet; a second try waits a second.
		if _remote_actor == actor and _remote_retry > 0.0:
			return
		_remote_actor = actor
		_remote_serial = -1
		_remote_retry = 1.0
		actor.set_meta(&"bell_stage", stage)
		var stale: Node = actor.get_node_or_null(^"BellPresence")
		if stale != null:
			stale.name = "BellPresenceOld"
			stale.queue_free()   # never two on one body
		# The reliable _toll event owns the sound and swing. Snapshots only restore the guardian.
		_remote_fx = Guardian.attach_presence(actor, stage, float(cue.get("remaining", 0.0)) if arriving else 0.0)
		if not is_instance_valid(_remote_fx):
			return
	if int(cue.get("serial", -1)) != _remote_serial:
		_remote_serial = int(cue.get("serial", -1))
		var phase := StringName(cue.get("state", ""))
		if phase != _remote_phase:
			Guardian.trace(stage, "snapshot %s" % phase)
			_remote_phase = phase
		actor.visible = not arriving
		if not arriving:
			_remote_fx.apply_snapshot(cue)


func _on_kill(_enemy: StringName, at: Vector3, pid: int) -> void:
	if not Net.is_authority() or pid <= 0 or at.y >= -6.5 or not GameState.has_flag(CHAPEL):
		return
	if Guardian.current() >= 0:
		var station: Node = get_parent().bells[Guardian.current()]
		var boss: Zombie = station.encounter.actor if is_instance_valid(station.encounter) else null
		if is_instance_valid(boss) and boss.hp <= 0 and boss.global_position == at:
			return # The toll itself doesn't pay an echo.
	if echoes() < GOAL and not (Guardian.rules().cache_substitutes_for_echoes and GameState.has_flag(&"deep_cache")):
		GameState.set_flag(ECHOES, echoes() + 1)


func build_greybox() -> void:
	var frame := Node3D.new()
	frame.name = "Visual"
	frame.position.y = PLACES[stage][1]
	add_child(frame)
	if stage == 1:
		Props.obox(frame, Vector3(0,-0.4,0), Vector3(1.0,0.8,0.62), "beam")
	for side: float in [-1.0, 1.0]:
		Props.obox(frame,Vector3(side * 0.4,0.48,0),Vector3(0.085,0.96,0.14),"iron")
	Props.obox(frame,Vector3(0,0.96,0),Vector3(1.03,0.12,0.19),"beam")
	Props.obox(frame,Vector3(0,0.09,0),Vector3(1.08,0.18,0.24),"iron")
	var plate := Interactable.add_label(frame, PLACES[stage][3], Vector3(0,0.095,0.126), 19, Color("f3d593"))
	plate.rotation.y = 0.0
	preload("res://gravelight/world/deep_solids.gd").collect(self, frame)
	Props.bake(frame)
	bell = Node3D.new()
	bell.position.y = 0.91
	frame.add_child(bell)
	Props.cyl(bell,Vector3(0,-0.1,0),0.06,0.21,"iron")
	Props.ball(bell,Vector3(0,-0.26,0),Vector3(0.41,0.34,0.41),"brass")
	for i in 5:
		Props.cyl(bell,Vector3(0,-0.31-i*0.055,0),0.20+0.006*i*i,0.065,"brass")
	Props.cyl(bell,Vector3(0,-0.415,0),0.24,0.032,"iron")
	Props.bake(bell)
	crystal = Props.ball(bell,Vector3(0,-0.605,0),Vector3(0.15,0.17,0.15),"salt_crystal")
	glow = StandardMaterial3D.new()
	glow.emission_enabled = true
	crystal.material_override = glow
	light = OmniLight3D.new()
	light.position = Vector3(0,0.57,0.37)
	light.light_energy = 0.78
	light.omni_range = 2.1
	light.distance_fade_enabled = true
	light.distance_fade_begin = 6
	light.distance_fade_length = 3
	frame.add_child(light)
	_set_glow(false)


func _set_glow(active: bool) -> void:
	last_active = active
	glow.albedo_color = Color("79e2ce") if active else Color("ffc265")
	glow.emission = glow.albedo_color
	light.light_color = glow.albedo_color
	glow.emission_energy_multiplier = 1.7


func refresh(_pid: int) -> void:
	var active := GameState.has_flag(Guardian.CLEARED[stage])
	if active != last_active:
		_set_glow(active)


func can_interact(p: Player) -> bool:
	if p == null or p.is_bot or p.is_companion or p.spectating or not p.is_alive() or p.downed or p.carry != null:
		return false
	if Guardian.current() >= 0:
		return false
	if stage == 2 and step() == 5:
		return Claim.can_claim(p)
	return step() == stage * 2


func get_prompt(p: Player) -> String:
	if p == null:
		return ""
	if not can_interact(p):
		if stage == 2 and Claim.owner() > 0:
			return "Totenglocke is bound to you" if Claim.owner() == p.player_id else "Totenglocke claimed by another survivor"
		return task(p.player_id)
	var action := "Ring the bell   •   Face " + str(Guardian.spec(stage).name)
	if stage == 2 and step() == 5:
		action = "Reclaim Totenglocke" if Claim.owner() != 0 else "Claim Totenglocke   •   One owner per match"
		if p.weapons.slots.size() >= p.weapons.max_slots():
			action += "   •   Replaces held weapon"
	return "Hold [%s]   %s" % [prompt_key(&"interact"), action]


func hold_time(_p: Player) -> float:
	return 1.1 if stage == 2 and step() == 5 else 0.65


func interact(p: Player) -> void:
	if not Net.is_authority() or not can_interact(p) or p.global_position.distance_to(global_position) > 3.2:
		return
	if stage == 2 and step() == 5:
		if not Claim.claim(p):
			return
	else:
		encounter = Guardian.new()
		if not encounter.begin(stage, p, get_parent().map.director):
			encounter.free()
			encounter = null
			Guardian.trace(stage, "no spawn")
			_refused(p)
			return
		add_child(encounter)
	_toll()
	Net.mirror(self, &"_toll")


## The guardian found no ground to rise on (the room is packed, or the ringer stands off the floor): until now the
## held Use simply did nothing, on the host's screen and a guest's alike. The ringer hears the refusal and reads why.
func _refused(p: Player) -> void:
	Interactable.feedback_2d(p, "deny", -2.0)
	var line := "The bell will not answer yet. Clear the room around the altar and ring again."
	if is_instance_valid(Net.session):
		Net.session.notify_player(p.player_id, &"banner", [line, 3.0])
	elif p.is_local and get_parent().map.hud != null:
		get_parent().map.hud.show_banner(line, 3.0)


func _toll() -> void:
	Guardian.trace(stage, "toll begin")
	AudioDirector.play_3d("totenglocke_great" if stage == 2 else "totenglocke_toll", global_position, -5.0)
	var swing := create_tween().set_trans(Tween.TRANS_SINE)
	for angle: float in [0.48, -0.33, 0.21, -0.11, 0.0]:
		swing.tween_property(bell, "rotation:z", angle, 0.16)
	Guardian.trace(stage, "toll queued")
