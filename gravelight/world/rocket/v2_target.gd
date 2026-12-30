class_name V2Target
extends Node3D
## UPDATE 27 section 7 (T-367): the Wiederkehr rocket as a jet_target (JetTargets): the child "V2Target" of the
## site's RocketLaunch, at the same path on every peer. It is a ground target while the rocket stands on the table
## and a lockable air target (kind &"v2", the lock takes lock_mult times longer) from lift-off until the rocket is
## out of sight. Where it is and whether it can be hit is RocketLaunch's state (every peer plays the same timeline);
## its health and its end are the HOST's: a client's copy answers "remote" so T-365's weapons send the hit through the
## JetHub, which applies it here on the host (take_hit) and tells everyone.
## Numbers: data/gravelight/v2_intercept.json "flight" (health, pad_health, radii, lock_mult).

var launch: RocketLaunch
var hp: float = 0.0
var max_hp: float = 0.0
var mode_name: StringName = &"off"   # the mode the health was set for (host)
var damagers: Dictionary = {}        # player id -> damage dealt in this mode (host)
var destroyed: bool = false


func _ready() -> void:
	name = "V2Target"
	add_to_group(JetTargets.GROUP)
	add_to_group(RocketHunt.GROUP)


## &"off", &"pad" (armed for a launch, the rocket still on the table) or &"air" (flying and not shot down).
func mode() -> StringName:
	return launch.target_mode() if launch != null and is_instance_valid(launch) else &"off"


func fcfg() -> Dictionary:
	return V2Schedule.sec("flight")


func jet_target_info() -> Dictionary:
	var m: StringName = mode()
	var f: Dictionary = fcfg()
	var air: bool = m == &"air"
	var names: Dictionary = V2Schedule.sec("names")
	return {
		"pos": launch.rocket_center() if launch != null else global_position,
		"vel": launch.rocket_velocity() if air and launch != null else Vector3.ZERO,
		"radius": float(f.get("radius_air_m", 3.0)) if air else float(f.get("radius_pad_m", 6.0)),
		"kind": &"v2",
		"hostile": true,
		"lock": air,
		"lock_mult": float(f.get("lock_mult", 2.0)),
		"air": air,
		"label": str(names.get("short", "")),
		"remote": launch != null and launch.puppet,
	}


## T-611: the body a launcher's shot may meet: the flying rocket's, never the one on its table (a blast there is
## sabotage, RocketLaunch.blast_at).
func launcher_axis() -> Array:
	if mode() != &"air" or launch == null:
		return []
	var up: Vector3 = launch.rocket.global_transform.basis.y.normalized()
	return [launch.rocket.global_position, launch.rocket.global_position + up * V2Model.LENGTH]


## T-611: a launcher's rocket went off beside it: one brings it down. A client asks the host.
func launcher_struck(by_player: int, _at: Vector3) -> void:
	if launch == null:
		return
	if launch.puppet:
		if Net.session != null:
			Net.session.request_call(launch, &"net_by_launcher", [])
		return
	take_hit(float(RocketHunt.cfg().get("damage", 5000.0)), by_player, &"explosive")


func is_alive() -> bool:
	return not destroyed and mode() != &"off"


## Host: damage from a jet weapon or a blast. True when it destroyed the rocket. A puppet's copy never applies one
## (the JetHub sends it to the host first).
func take_hit(amount: float, by_player: int, _kind: StringName = &"cannon") -> bool:
	if launch == null or launch.puppet or amount <= 0.0 or destroyed:
		return false
	var m: StringName = mode()
	if m == &"off":
		return false
	_arm(m)
	hp -= amount
	if by_player > 0:
		damagers[by_player] = float(damagers.get(by_player, 0.0)) + amount
	if hp > 0.0:
		return false
	destroyed = true
	launch.host_rocket_destroyed(m, by_player, damagers.duplicate())
	return true


## A mirror's owner says the rocket was destroyed (JetHub.net_target_killed): the presentation is RocketLaunch's own
## mirrored call, so nothing is left to do here.
func jet_target_killed() -> void:
	pass


## The health of a mode starts full when the mode starts (the pad's, then the air's: damage on the table is not
## carried into the air).
func _arm(m: StringName) -> void:
	if mode_name == m:
		return
	mode_name = m
	max_hp = float(fcfg().get("pad_health", 4500.0)) if m == &"pad" else float(fcfg().get("health", 1900.0))
	hp = max_hp
	damagers.clear()


## Back to a fresh rocket (a new one on the table, the next launch).
func reset() -> void:
	mode_name = &"off"
	hp = 0.0
	max_hp = 0.0
	damagers.clear()
	destroyed = false
