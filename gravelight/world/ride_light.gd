class_name RideLight
extends RefCounted
## T-592 (the owner's brief of 27 December: "Passing tunnels / Dynamic exposure and lighting"): the rider's eye.
## A train that runs in under the snow gallery's roof takes its rider out of the day faster than an eye follows,
## and brings him back out into it the same way. Two things move the picture's exposure:
##   the place   under the roof by day the picture is darker (`dark`, by how far in he is and how much day there
##               is): the day does not reach in, and what lights the coach is its own lamps and the gallery's.
##               (The map's own light under a roof is not darker: the day cycle takes a roof for a lit room.)
##   the eye     one number per rider, what his eye is used to, follows the brightness of the place he is in (to
##               the dark over dark_s, to the light over light_s), and the exposure is also the place's brightness
##               over that number to a power, held inside `gain`: darker still for the first moments under the
##               roof, and too bright for a moment after it. Once the eye has come round it is 1.
## The place's brightness is the day's light (0 the night, 1 noon) times the share of it that reaches him (1 in the
## open, `shade` under the roof), over the night's own; the gallery's lamps add a little after dark. Only the local
## rider's picture moves (Player.carry_exposure, on his camera's own attributes: the map's Environment stays
## whoever's it is); Reduce camera motion turns it off.
## The numbers are the service's "feel" "eye" (data/gravelight/front_express.json). `brightness`, `adapt`,
## `exposure` and `look` are pure (test_ride_light).

var spec: Dictionary
## What the eye is used to: a place's brightness, 0..1 and over. Under 0: nowhere yet (it takes the first place it
## is in as it finds it).
var eye := -1.0
## The picture's exposure as of the last frame (1: the map's own).
var gain := 1.0


## How bright a place is. `day`: the day's light, 0 the night to 1 noon; `share`: how much of it reaches the place,
## 1 in the open; `lamps`: 0..1, how far under the gallery's lamps it is. Pure.
static func brightness(day: float, share: float, lamps: float, c: Dictionary) -> float:
	var sun := clampf(day, 0.0, 1.0)
	return lerpf(float(c.night), 1.0, sun * clampf(share, 0.0, 1.0)) + float(c.lamps) * clampf(lamps, 0.0, 1.0) * (1.0 - sun)


## The eye one frame on, in a place of brightness `bright`: to the light over light_s, to the dark over dark_s. Pure.
static func adapt(eye_was: float, bright: float, dt: float, c: Dictionary) -> float:
	if eye_was < 0.0:
		return bright
	var over := float(c.light_s) if bright > eye_was else float(c.dark_s)
	return lerpf(eye_was, bright, 1.0 - exp(-maxf(dt, 0.0) / maxf(0.01, over)))


## The picture's exposure in a place of brightness `bright` for an eye used to `eye_was`: under 1 when the place
## is darker than the eye is used to, over 1 when it is brighter, 1 when they agree. Pure.
static func exposure(eye_was: float, bright: float, c: Dictionary) -> float:
	if eye_was <= 0.0 or bright <= 0.0:
		return 1.0
	return clampf(pow(bright / eye_was, float(c.power)), float(c.gain[0]), float(c.gain[1]))


## The picture's own exposure in a place `under` a roof (0 the open to 1 well under it) by a day of `day`: 1 in the
## open and after dark, `dark` under the roof at noon. Pure.
static func look(day: float, under: float, c: Dictionary) -> float:
	return lerpf(1.0, float(c.dark), clampf(under, 0.0, 1.0) * clampf(day, 0.0, 1.0))


## One drawn frame aboard. `day`: the day's light, 0..1; `under`: how far under the gallery's roof the rider is,
## 0..1; `calm`: 0..1, how much of it his settings leave (Player.camera_motion_scale). Returns the picture's
## exposure.
func step(day: float, under: float, dt: float, calm := 1.0) -> float:
	var bright := brightness(day, lerpf(1.0, float(spec.shade), clampf(under, 0.0, 1.0)), under, spec)
	if eye < 0.0:
		eye = bright
	gain = lerpf(1.0, look(day, under, spec) * exposure(eye, bright, spec), clampf(calm, 0.0, 1.0))
	eye = adapt(eye, bright, dt, spec)
	return gain


## Off the train: the picture goes back to the map's own over off_s, and the eye starts again with the next ride.
func rest(dt: float) -> float:
	eye = -1.0
	gain = lerpf(gain, 1.0, 1.0 - exp(-maxf(dt, 0.0) * 3.0 / maxf(0.01, float(spec.get("off_s", 0.6)))))
	if absf(gain - 1.0) < 0.004:
		gain = 1.0
	return gain


func settled() -> bool:
	return eye < 0.0 and gain == 1.0
