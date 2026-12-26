extends Node
## Smoke (T-582): the pages of a map's loading comic turn up in a match and can be picked up. A real start of
## Totenhafen with a new profile: nothing in the map's first round; on the first due round, after its delay, a page lies somewhere the
## player can walk to, in a zone, not on top of the player; while it lies there no second one comes; taking it files
## it and the loading card has one page more; nothing on a round that is not due; the match gives `per_match` pages
## and no more. The rounds are told to the watcher directly (the match's own rounds go on as they are).
## Run: --headless --audio-driver Dummy --path . res://gravelight/tools_src/smoke_comic_pages.tscn

const MAP: StringName = &"map02_totenhafen"

var _fails: PackedStringArray = []
var _checks: int = 0


func _ready() -> void:
	ProfileSave.path = "user://_qa_comic_pages_profile.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_comic_pages_settings.cfg"
	GLSettings.values["bot_local_ai"] = false
	GameState.bot_count = 0
	Campaign.reset()
	LoadingComic.disabled = false
	_run.call_deferred()


func _check(ok: bool, what: String) -> void:
	_checks += 1
	if not ok:
		_fails.append(what)
		print("[comic_pages] FAIL: ", what)


func _frames(n: int) -> void:
	for i: int in n:
		await get_tree().physics_frame


func _wait_page(pages: ComicPages, seconds: float) -> ComicPagePickup:
	var until: int = Time.get_ticks_msec() + int(seconds * 1000.0)
	while Time.get_ticks_msec() < until:
		await get_tree().physics_frame
		if is_instance_valid(pages) and is_instance_valid(pages.live):
			return pages.live
	return null


func _end() -> void:
	for tail: String in ["", ".bak1", ".bak2", ".bak3"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path + tail))
	print("[comic_pages] RESULT: %s (%d checks, %d failed%s)" % ["PASS" if _fails.is_empty() else "FAIL", _checks, _fails.size(),
		"" if _fails.is_empty() else ": " + "; ".join(_fails)])
	get_tree().quit(0 if _fails.is_empty() else 1)


func _run() -> void:
	var tree: SceneTree = get_tree()
	tree.current_scene = null   # this node stays under root through both scene changes
	LoadingScreen.go(tree, Campaign.scene_for(MAP), String(MAP))
	var map: MapRoot = null
	var deadline: int = Time.get_ticks_msec() + 180000
	while Time.get_ticks_msec() < deadline:
		await tree.process_frame
		var cur: MapRoot = tree.current_scene as MapRoot
		if cur != null and cur.is_node_ready() and is_instance_valid(cur.player) and not is_instance_valid(LoadPump.card):
			map = cur
			break
	_check(map != null, "the match started")
	if map == null:
		_end()
		return
	var pages: ComicPages = map.get_node_or_null(^"ComicPages") as ComicPages
	_check(pages != null, "the map watches its rounds for its comic")
	if pages == null:
		_end()
		return
	var key: String = pages.key
	var r: Dictionary = ComicPages.rules()
	var first: int = int(r.get("first_round", 2))
	var every: int = maxi(1, int(r.get("every_rounds", 2)))
	var per_match: int = int(r.get("per_match", 3))
	var near: float = float(r.get("min_distance_m", 8.0))
	_check(key == String(MAP) and pages.total >= 2 and GLBus.round_started.is_connected(pages._on_round), "it is this map's comic, and it hears the rounds")
	_check(LoadingComic.shown_pages(key, ProfileSave.comic_pages(key)).size() == 2, "a new profile's loading card: the first page and the page that says the rest are out there")
	var base: int = 1 if pages._first_round < 0 else pages._first_round
	pages._on_round(base, false)
	await _frames(30)
	_check(first <= 1 or (not pages.pending() and not is_instance_valid(pages.live) and pages.placed == 0), "no page in the map's first round")
	var delay: float = float(r.get("delay_s", 6.0))
	var asked: int = Time.get_ticks_msec()
	pages._on_round(base + first - 1, false)
	_check(pages.pending(), "a page is on its way on the first due round")
	var p1: ComicPagePickup = await _wait_page(pages, delay + 12.0)
	_check(p1 != null, "a page lies about on the first due round")
	if p1 != null:
		var at: Vector3 = p1.global_position
		var rid: RID = map.get_world_3d().navigation_map
		var path: PackedVector3Array = NavigationServer3D.map_get_path(rid, NavigationServer3D.map_get_closest_point(rid, map.player.global_position), at, true)
		_check(p1.page == 1 and p1.comic_key == key, "it is the comic's second page (the first is everyone's)")
		_check(float(Time.get_ticks_msec() - asked) >= (delay - 1.0) * 1000.0, "it came a moment into the round, after the round's own banner")
		_check(GameState.is_zone_open(ZoneVolume.zone_at(tree, at + Vector3.UP * 0.4)), "in a zone that is open")
		_check(at.distance_to(map.player.global_position) >= near - 0.5, "not on top of the player (%.1f m)" % at.distance_to(map.player.global_position))
		_check(ZoneVolume.zone_at(tree, at + Vector3.UP * 0.4) != &"", "inside one of the map's zones")
		_check(not path.is_empty() and path[path.size() - 1].distance_to(at) < 1.6, "somewhere the player can walk to")
		var nearest: float = INF
		for n: Node in tree.get_nodes_in_group(&"interactables"):
			if n != p1 and n is Node3D:
				nearest = minf(nearest, (n as Node3D).global_position.distance_to(at))
		_check(nearest >= float(r.get("clear_m", 3.0)) - 0.6, "not next to anything else the player can use (%.1f m)" % nearest)
		pages._on_round(base + first - 1 + every, false)
		await _frames(40)
		_check(pages.live == p1 and pages.placed == 1 and not pages.pending(), "while a page lies about no second one comes")
		p1.interact(map.player)
		await _frames(3)
		_check(ProfileSave.has_comic_page(key, 1) and not is_instance_valid(p1), "taking it files it")
		_check(LoadingComic.shown_pages(key, ProfileSave.comic_pages(key)).size() == 3, "the loading card has one page more")
	if every > 1:
		pages._on_round(base + first, false)
		await _frames(40)
		_check(not pages.pending() and not is_instance_valid(pages.live), "nothing on a round that is not due")
	var round_n: int = base + first - 1 + every
	var guard: int = 0
	while pages.placed < per_match and pages.to_find() >= 0 and guard < 8:
		guard += 1
		pages._on_round(round_n, false)
		var p: ComicPagePickup = await _wait_page(pages, delay + 12.0)
		_check(p != null, "a page on due round %d of the map" % (round_n - base + 1))
		if p == null:
			break
		_check(p.page == pages.placed, "pages come in reading order (page %d)" % (p.page + 1))
		p.interact(map.player)
		await _frames(3)
		round_n += every
	_check(pages.placed == mini(per_match, pages.total - 1), "the match gave its %d pages" % per_match)
	pages._on_round(round_n, false)
	await _frames(60)
	_check(not pages.pending() and not is_instance_valid(pages.live) and pages.placed <= per_match, "and no more than that")
	_check(ProfileSave.comic_pages(key).size() == pages.placed, "every page taken is on file")
	_end()
