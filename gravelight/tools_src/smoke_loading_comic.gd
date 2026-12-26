extends Node
## Smoke (T-581): a real load through the loading card of a map that has a comic. The comic is up with its pages, a
## press turns a page in a frame of the game and in the middle of the map's build (LoadPump), the card lifts and the
## match is there. Headless is enough: the presses are put on the window's own signal, which is where the comic
## listens (that Windows' own clicks and keys arrive there mid-build was checked by hand: DECISIONS T-581).
## Run: --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_loading_comic.tscn

const MAP: StringName = &"map02_totenhafen"

var _card: LoadingScreen = null
var _had_card: bool = false
var _pump_frames: int = 0
var _build_turns: int = 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_comic_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_comic_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GameState.bot_count = 0
	Campaign.reset()
	LoadingComic.disabled = false
	_run.call_deferred()


func _press() -> void:
	var ev: InputEventMouseButton = InputEventMouseButton.new()
	ev.button_index = MOUSE_BUTTON_LEFT
	ev.pressed = true
	get_tree().root.window_input.emit(ev)


## LoadPump.on_frame: after a frame the card drew for itself in the middle of the map's build.
func _on_pump_frame() -> void:
	_pump_frames += 1
	if _pump_frames % 12 != 0 or not is_instance_valid(_card) or _card.comic == null:
		return
	var was: int = _card.comic.page
	_press()
	if _card.comic.page != was and LoadPump.drawing():
		_build_turns += 1


func _run() -> void:
	var tree: SceneTree = get_tree()
	tree.current_scene = null   # this node stays under root through both scene changes
	LoadPump.on_frame = _on_pump_frame
	LoadingScreen.go(tree, Campaign.scene_for(MAP), String(MAP))
	var pages: int = 0
	var turned_before: bool = false
	var deadline: int = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		if not _had_card:
			for c: Node in tree.root.get_children():
				if c is LoadingScreen:
					_card = c as LoadingScreen
					_had_card = true
			continue
		if is_instance_valid(_card):
			if _card.comic != null and pages == 0:
				pages = _card.comic.pages.size()
				var first: int = _card.comic.page
				_press()
				turned_before = _card.comic.page == LoadingComic.turned(first, 1, pages)
			continue
		if tree.current_scene is MapRoot:
			break
	LoadPump.on_frame = Callable()
	var last: Dictionary = LoadingScreen.last
	var in_match: bool = tree.current_scene is MapRoot
	var ok: bool = pages >= 2 and turned_before and _build_turns >= 1 and str(last.get("comic", "")) == String(MAP) \
		and int(last.get("comic_turns", 0)) >= 1 + _build_turns and str(last.get("clip", "x")) == "" and in_match and not is_instance_valid(_card)
	print("[loading_comic] RESULT: %s (%d pages, a press turned one before the build: %s, %d turned mid-build in %d card frames, card's record: %s turns on %s, match started: %s)" % [
		"PASS" if ok else "FAIL", pages, turned_before, _build_turns, _pump_frames, last.get("comic_turns", "-"), last.get("comic", "-"), in_match])
	tree.quit(0 if ok else 1)
