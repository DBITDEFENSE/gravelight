extends RefCounted
## T-638: the moment at which a peer draws what the others sent (zombies, teammates, squad soldiers).
## It was the wall clock less a fixed 100 ms, read in each physics tick. Two faults a player sees over the internet:
## a far zombie is sent every 100 ms, so with any lateness at all the newest sample was already in the past (guessed
## ahead, then pulled back); and ticks run when a frame does, so the steps of a steady walk came out uneven.
## Now the clock moves by one whole tick at a time, eased by at most `rate` towards where it should be, and the delay
## grows with how late this link's packets really are (`late`: the lateness that about 19 of 20 stay under).
## Numbers: data/net.json "interp_delay_ms" (the least) and "play_clock".

var late: float = 0.0
var ms: float = -1.0        # the time being drawn; below 0 before the first tick
var least: float = 100.0
var most: float = 220.0
var cadence: float = 100.0
var margin: float = 10.0
var learn: float = 6.0
var snap: float = 200.0
var rate: float = 0.1
var ease: float = 400.0


func setup(cfg: Dictionary) -> void:
	least = float(cfg.get("interp_delay_ms", least))
	var c: Dictionary = cfg.get("play_clock", {})
	most = maxf(least, float(c.get("most_ms", most)))
	cadence = float(c.get("cadence_ms", cadence))
	margin = float(c.get("margin_ms", margin))
	learn = float(c.get("learn_ms", learn))
	snap = float(c.get("snap_ms", snap))
	rate = float(c.get("rate", rate))
	ease = maxf(1.0, float(c.get("ease_ms", ease)))


## One packet came in `late_ms` after the least-delayed one would have.
func note(late_ms: float) -> void:
	late = maxf(0.0, late + (learn * 0.95 if late_ms > late else -learn * 0.05))


func delay() -> float:
	return clampf(cadence + late + margin, least, most)


func tick(now_ms: float, step_ms: float) -> void:
	var want: float = now_ms - delay()
	if ms < 0.0 or absf(want - ms) > snap:
		ms = want
		return
	ms += step_ms * (1.0 + clampf((want - ms - step_ms) / ease, -rate, rate))


func at(now_ms: float) -> float:
	return ms if ms >= 0.0 else now_ms - delay()
