class_name LoadPump
extends RefCounted
## T-580 (the owner: "build the maps behind loading screen"). A map is built in one long frame: MapRoot._enter_tree,
## its children's _ready, MapRoot._ready and the calls they defer, about 37 s for the joined map on a fast PC. A frame
## that has not ended draws nothing, so the loading card's clip could only play before it, and the wait itself was a
## black screen.
## The build's steps now call LoadPump.tick() between themselves. While a loading card is up, a tick that comes at
## least `frame_ms` after the last drawn frame lets the card move its clip on, lets the window answer the system and
## draws one frame (RenderingServer.force_draw); then the build goes on. Nothing else happens in such a frame: no
## node is processed, no deferred call, timer, tween or packet is handled, and what the player presses is not passed
## on. The build is what it was, one frame of the game; only the picture moves.
## Most of a build adds nodes, so every node that enters the tree is a tick too (SceneTree.node_added); a step that
## only computes (a navmesh, merged meshes) calls tick() itself. Meshes enter the tree by the thousand in a few
## milliseconds, and what the renderer then has to prepare is seconds of work: a frame is also drawn after every
## `eye_batch` of them, however little time has passed.
## The world behind the card is not drawn in these frames (a half-built map has no shadow budget, no cut-offs: one
## frame of it took 0.4 s). The renderer prepares every new mesh the first time anything in 3D is drawn after it
## was added, whether it is in view or not (6 to 9 s for the joined map, which stood at the end of the old load as
## the first frame); the card's `eye`, a camera looking at nothing in a viewport of a few pixels, is drawn with
## every frame, so that work is done a little at a time as the nodes come in.
## These frames are drawn with V-Sync off, and it is given back when the card lifts: with it on, every frame drawn
## from inside the build waits for the screen's next one. In an off-screen window (a rendered smoke) that wait was a
## quarter to half a second, and the Inn's build of 27 s took over five minutes.
## T-581: the window's events are taken between the build's steps. A card that wants what the player presses in the
## meantime (its comic's pages) sets `input_ms`: they are then also taken in a frame a node's arrival draws, at most
## that often. The tree's input stays shut either way; only who listens to the window itself hears a press.
## With no card up (a test, a tool, a direct start) a tick is one comparison. Tuning: data/gravelight/loading.json.

const CFG: String = "res://data/gravelight/loading.json"
const TIMES: String = "user://load_times.cfg"

## The loading card a map is being built under (null: every tick returns at once).
static var card: Node = null
## Tools: the time spent before each step's tick while `profile` is set, what the frames drawn mid-build cost, and a
## call after each of them (a recorder).
static var profile: bool = false
static var steps: Dictionary = {}
static var stats: Dictionary = {}
static var on_frame: Callable = Callable()
## T-581: see above (0: only between the build's steps). The card sets it after `begin`; `end` clears it.
static var input_ms: int = 0

static var _cfg: Dictionary = {}
static var _frame_us: int = 40000
static var _note_us: int = 250000
static var _last_us: int = 0
static var _mark_us: int = 0
static var _busy: bool = false
static var _step: StringName = &""
static var _meshes: int = 0
static var _batch: int = 64
static var _draws: bool = true
static var _vsync_was: int = -1
static var _events_us: int = 0


static func cfg() -> Dictionary:
	if _cfg.is_empty():
		_cfg = GLData.load_json(CFG)
	return _cfg


## A loading card starts drawing for itself: `c` answers pump(seconds since its last frame).
static func begin(c: Node) -> void:
	if c == null:
		return
	var d: Dictionary = cfg()
	_frame_us = int(float(d.get("frame_ms", 40.0)) * 1000.0)
	_note_us = int(float(d.get("note_ms", 250.0)) * 1000.0)
	_batch = maxi(1, int(d.get("eye_batch", 64)))
	_meshes = 0
	_draws = DisplayServer.get_name() != "headless"
	card = c
	_busy = false
	_last_us = Time.get_ticks_usec()
	_mark_us = _last_us
	steps = {}
	var tree: SceneTree = c.get_tree()
	if not tree.node_added.is_connected(_node_in):
		tree.node_added.connect(_node_in)
	stats = {"frames": 0, "draw_us": 0, "longest_us": 0, "longest_at": "", "stalls": [], "slow_draws": []}


## The card is gone (only the card that began may end).
static func end(c: Node = null) -> void:
	if c != null and c != card:
		return
	if is_instance_valid(card) and card.is_inside_tree() and card.get_tree().node_added.is_connected(_node_in):
		card.get_tree().node_added.disconnect(_node_in)
	card = null
	input_ms = 0
	_give_back()


## V-Sync as it was before the card drew for itself.
static func _give_back() -> void:
	if _vsync_was < 0:
		return
	DisplayServer.window_set_vsync_mode(_vsync_was as DisplayServer.VSyncMode)
	_vsync_was = -1


## A node entered the tree while a card is up: a tick. It comes in the middle of the tree's own work, so the frame it
## may draw leaves the window's events alone.
static func _node_in(_node: Node) -> void:
	if card == null:
		return
	if _node is Node3D:
		# Every body, mesh and lamp of a build waits for the frame's end to hear where it stands (2 s in one piece
		# for the joined map, and the renderer had placed each mesh once at the origin by then). Told as it comes in,
		# that work is spread over the build; a node moved again later is told again as before.
		(_node as Node3D).force_update_transform()
	if _node is GeometryInstance3D:
		_meshes += 1
	var now: int = Time.get_ticks_usec()
	if (now - _last_us < _frame_us and _meshes < _batch) or _busy:
		return
	_frame(now, StringName("after %s, at %s" % [_step, str(_node.get_path()).right(70)]) if profile else &"nodes", input_ms > 0 and now - _events_us >= input_ms * 1000)
	if profile:
		_mark_us = Time.get_ticks_usec()


## Is this the middle of a frame the card draws for itself? (What follows RenderingServer.frame_post_draw asks: such
## a frame is not one of the game's.)
static func drawing() -> bool:
	return _busy


## Between two steps of a build. `step` names the one that has just finished (tools read it).
static func tick(step: StringName = &"") -> void:
	if card == null:
		return
	var now: int = Time.get_ticks_usec()
	_step = step
	if profile:
		steps[step] = int(steps.get(step, 0)) + now - _mark_us
		_mark_us = now
	if now - _last_us < _frame_us or _busy:
		return
	_frame(now, step, true)
	if profile:
		_mark_us = Time.get_ticks_usec()


static func _frame(now: int, step: StringName, events: bool) -> void:
	if not is_instance_valid(card) or not card.is_inside_tree():
		card = null
		_give_back()
		return
	_busy = true
	_meshes = 0
	var gap: int = now - _last_us
	stats.frames = int(stats.frames) + 1
	if gap > int(stats.longest_us):
		stats.longest_us = gap
		stats.longest_at = String(step)
	if gap >= _note_us:
		(stats.stalls as Array).append([gap / 1000, String(step)])
		if profile:
			print("[pump] stall %d ms before %s" % [gap / 1000, step])
	var root: Window = card.get_tree().root
	if _draws and events:
		# the window answers the system (it is not marked as hung). What was pressed is not passed to the map: the
		# tree's input is shut, and only who listens to the window itself hears it (the card's comic, T-581)
		var input_was: bool = root.gui_disable_input
		root.gui_disable_input = true
		DisplayServer.process_events()
		root.gui_disable_input = input_was
		_events_us = now
	if not is_instance_valid(card) or not card.is_inside_tree():
		card = null
		_give_back()
		_busy = false
		return
	card.call(&"pump", float(gap) * 0.000001)
	if _draws:
		if DisplayServer.window_can_draw():
			# asked before every frame: the map applies the player's display settings in the middle of its build
			var sync: int = DisplayServer.window_get_vsync_mode()
			if sync != DisplayServer.VSYNC_DISABLED:
				_vsync_was = sync
				DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
			var off: bool = root.disable_3d
			root.disable_3d = true
			var from_us: int = Time.get_ticks_usec()
			RenderingServer.force_draw(true, float(gap) * 0.000001)
			root.disable_3d = off
			if Time.get_ticks_usec() - from_us >= _note_us / 4:
				(stats.slow_draws as Array).append([(Time.get_ticks_usec() - from_us) / 1000, String(step)])
	if on_frame.is_valid():
		on_frame.call()
	_last_us = Time.get_ticks_usec()
	stats.draw_us = int(stats.draw_us) + _last_us - now
	_busy = false


## How long the build under the card took last time on this machine (0 when it is not known, and always in a
## headless run: a tool's load keeps the old order, the clip and then the build).
static func expected_s(key: String) -> float:
	if key == "" or DisplayServer.get_name() == "headless":
		return 0.0
	var f: ConfigFile = ConfigFile.new()
	if f.load(TIMES) != OK:
		return 0.0
	return maxf(0.0, float(f.get_value("build_s", key, 0.0))) * float(cfg().get("expect_share", 0.9))


static func remember(key: String, seconds: float) -> void:
	if key == "" or seconds <= 0.0 or DisplayServer.get_name() == "headless":
		return
	var f: ConfigFile = ConfigFile.new()
	f.load(TIMES)
	f.set_value("build_s", key, snappedf(seconds, 0.1))
	f.save(TIMES)


## The scenes a map was found to mount the last time it was loaded on this machine: the card asks for them at
## once, beside the map's own scene, where it would otherwise learn of them only when that scene is in.
static func known_mounts(key: String) -> PackedStringArray:
	var f: ConfigFile = ConfigFile.new()
	if key == "" or DisplayServer.get_name() == "headless" or f.load(TIMES) != OK:
		return PackedStringArray()
	return PackedStringArray(f.get_value("mounts", key, PackedStringArray()))


static func remember_mounts(key: String, paths: PackedStringArray) -> void:
	if key == "" or DisplayServer.get_name() == "headless":
		return
	var f: ConfigFile = ConfigFile.new()
	f.load(TIMES)
	if PackedStringArray(f.get_value("mounts", key, PackedStringArray())) == paths:
		return
	f.set_value("mounts", key, paths)
	f.save(TIMES)
