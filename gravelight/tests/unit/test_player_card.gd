extends GutTest
## UPDATE 22 section 2 (T-301, docs/u22/t301_player_card.md): the Player Card. One cached renderer in three sizes
## from the same fields, animated frames, the PNG export, the content (cards, emblems, titles, art for every id),
## the unlock rules in plain words, the editor's save path, bot cards, the lobby row's host card, the Customize page.

const PROFILE_QA: String = "user://_qa_player_card_profile.json"
const EXPORT_QA: String = "user://_qa_cards/"

var _saved_profile: Dictionary = {}
var _saved_path: String = ""


func before_each() -> void:
	Cosmetics.reload()
	_saved_profile = ProfileSave.profile.duplicate(true)
	_saved_path = ProfileSave.path
	ProfileSave.path = PROFILE_QA
	ProfileSave.profile = ProfileSave.new_profile()


func after_each() -> void:
	ProfileSave.profile = _saved_profile
	ProfileSave.path = _saved_path
	Net.invalidate_identity()


func _identity(bg: String = "card_inn_lamplight") -> Dictionary:
	var d: Dictionary = PlayerIdentity.default_identity()
	d["tag"] = "DBIT"
	d["rank"] = 37
	d["prestige"] = 2
	d["card"] = {"bg": bg, "emblem": "emblem_anchor", "title": "title_night_shift",
		"showcase": ["stat_kills", "egg_map01_requiem", "camo_gold"], "values": [12840, 5, 7], "favorite": "peg"}
	return PlayerIdentity.sanitize(d)


# ================================================================== content

func test_content_counts_and_rules() -> void:
	var new_cards: int = 0
	var animated: int = 0
	for r: Dictionary in Cosmetics.rows("calling_card"):
		if bool(r.get("legacy", false)):
			continue
		new_cards += 1
		if str(r.get("anim", "")) != "":
			animated += 1
		assert_true(r.get("unlock", null) is Dictionary or bool(r.get("free", false)), "%s has an unlock rule" % r["id"])
	assert_gte(new_cards, 30, "at least 30 new calling cards")
	assert_gte(animated, 10, "at least 10 of them animated")
	var new_emblems: int = 0
	for e: Dictionary in Cosmetics.rows("emblem"):
		if not bool(e.get("legacy", false)) and str(e["id"]) != Cosmetics.default_of("emblem"):
			new_emblems += 1
			assert_true(e.get("unlock", null) is Dictionary, "%s has an unlock rule" % e["id"])
	assert_gte(new_emblems, 15, "at least 15 new emblems")
	assert_gte(Cosmetics.rows("title").size(), 40, "at least 40 titles")
	for kind: String in ["calling_card", "emblem", "title", "showcase"]:
		for r2: Dictionary in Cosmetics.rows(kind):
			var rule: Variant = r2.get("unlock", null)
			if rule is Dictionary and not (rule as Dictionary).is_empty():
				for k: Variant in (rule as Dictionary).keys():
					assert_true(CardUnlocks.RULE_KEYS.has(str(k)), "%s %s: a known rule key %s" % [kind, r2["id"], k])
				var rank_one: bool = (rule as Dictionary).has("rank") and int((rule as Dictionary)["rank"]) <= 1 and int((rule as Dictionary).get("prestige", 0)) == 0
				if not bool(r2.get("free", false)) and not rank_one:
					assert_ne(CardUnlocks.rule_text(kind, str(r2["id"])), "", "%s %s says how to unlock it" % [kind, r2["id"]])


func test_every_card_and_emblem_has_art() -> void:
	for r: Dictionary in Cosmetics.rows("calling_card"):
		var id: String = str(r["id"])
		assert_true(ResourceLoader.exists(PlayerCard.ART_BG % id), "background art for %s" % id)
		if str(PlayerCard.art_spec("calling_card", id).get("anim", "")) != "":
			assert_true(ResourceLoader.exists(PlayerCard.ART_ANIM % id), "animation strip for %s" % id)
	for e: Dictionary in Cosmetics.rows("emblem"):
		assert_true(ResourceLoader.exists(PlayerCard.ART_EMBLEM % str(e["id"])), "emblem art for %s" % e["id"])
	for s: String in Cosmetics.SURVIVORS:
		assert_true(ResourceLoader.exists(PlayerCard.ART_PORTRAIT % s), "portrait for %s" % s)


func test_no_old_menu_words_in_card_names() -> void:
	for kind: String in ["calling_card", "emblem", "title"]:
		for r: Dictionary in Cosmetics.rows(kind):
			var nm: String = PlayerCard.item_name(kind, str(r["id"]))
			for w: String in ["Commendation", "Muster", "Dossier"]:
				assert_false(nm.contains(w), "%s reads %s (T-267 plain words)" % [nm, w])


# ================================================================== the renderer

func test_three_sizes_from_the_same_fields() -> void:
	var id: Dictionary = _identity()
	var ref: Dictionary = {}
	var ref_rects: Dictionary = {}
	for s: int in [PlayerCard.Size.SMALL, PlayerCard.Size.MEDIUM, PlayerCard.Size.LARGE]:
		var px: Vector2i = PlayerCard.size_px(s)
		var t: Texture2D = PlayerCard.texture(id, "Devin", s)
		assert_eq(Vector2i(t.get_size()), px, "size %d is %s" % [s, px])
		var items: Array = PlayerCard.layout(id, "Devin", px)
		var got: Dictionary = {}
		var rects: Dictionary = {}
		for it: Dictionary in items:
			got[str(it["field"])] = str(it.get("full", ""))
			rects[str(it["field"])] = (it["rect"] as Rect2).position / float(px.x)
		if ref.is_empty():
			ref = got
			ref_rects = rects
		else:
			assert_eq(got, ref, "the same fields and values at every size")
			for f: String in ["emblem", "portrait", "badge_box", "showcase0_box", "showcase2_box", "title"]:
				assert_almost_eq((rects[f] as Vector2).x, (ref_rects[f] as Vector2).x, 0.01, "%s sits at the same place, scaled" % f)
				assert_almost_eq((rects[f] as Vector2).y, (ref_rects[f] as Vector2).y, 0.01, "%s sits at the same place, scaled" % f)
	assert_eq(ref["name"], "Devin")
	assert_eq(ref["tag"], "[DBIT]")
	assert_eq(ref["title"], "Night Shift")
	assert_eq(ref["badge"], "P2")
	assert_eq(ref["showcase0_main"], "12,840", "a stat shows its number")
	assert_eq(ref["showcase1_sub"], "Easter egg")
	assert_eq(ref["portrait"], "peg")


func test_cached_once_per_card() -> void:
	PlayerCard.clear_cache()
	var id: Dictionary = _identity()
	var n0: int = PlayerCard.composed
	var a: Texture2D = PlayerCard.texture(id, "Devin", PlayerCard.Size.MEDIUM)
	var b: Texture2D = PlayerCard.texture(id.duplicate(true), "Devin", PlayerCard.Size.MEDIUM)
	assert_eq(PlayerCard.composed, n0 + 1, "one composition for the same card")
	assert_same(a, b, "the same texture object")
	var id2: Dictionary = id.duplicate(true)
	id2["tag"] = "ABCD"
	assert_ne(PlayerCard.cache_key(id, "Devin", Vector2i(600, 120)), PlayerCard.cache_key(id2, "Devin", Vector2i(600, 120)), "a new tag is a new card")
	assert_ne(PlayerCard.cache_key(id, "Devin", Vector2i(600, 120)), PlayerCard.cache_key(id, "Peg", Vector2i(600, 120)), "a new name is a new card")
	assert_not_same(PlayerCard.texture(id2, "Devin", PlayerCard.Size.MEDIUM), a)


func test_the_card_draws_text_and_art() -> void:
	var img: Image = PlayerCard.compose(_identity(), "Devin", Vector2i(600, 120))
	assert_eq(img.get_size(), Vector2i(600, 120))
	# the name sits on the dark left shade: some bright text pixels in its box
	var bright: int = 0
	for y: int in range(18, 40):
		for x: int in range(160, 300):
			var c: Color = img.get_pixel(x, y)
			if c.v > 0.75:
				bright += 1
	assert_gt(bright, 40, "the name's letters are drawn (headless, no viewport)")
	var blank: Image = PlayerCard.compose(_identity(), "", Vector2i(600, 120))
	assert_ne(img.get_data(), blank.get_data(), "a different name gives a different picture")


func test_animated_card_has_frames() -> void:
	var id: Dictionary = _identity("card_kb_requiem")
	assert_true(PlayerCard.is_animated(id))
	assert_eq(PlayerCard.frame_count(id), 8)
	var f0: Image = (PlayerCard.texture(id, "Devin", PlayerCard.Size.SMALL, 0) as ImageTexture).get_image()
	var f4: Image = (PlayerCard.texture(id, "Devin", PlayerCard.Size.SMALL, 4) as ImageTexture).get_image()
	assert_ne(f0.get_data(), f4.get_data(), "the background moves")
	assert_eq(PlayerCard.frame_at(id, 0.0), 0)
	assert_eq(PlayerCard.frame_at(id, 1.0 / PlayerCard.anim_fps() * 3.0 + 0.001), 3)
	assert_false(PlayerCard.is_animated(_identity("card_ledger_stamp")), "a still card is one frame")
	assert_eq(PlayerCard.frame_at(_identity("card_ledger_stamp"), 5.0), 0)


func test_png_export_writes_both_shapes() -> void:
	var out: Dictionary = PlayerCard.export_png(_identity(), "Devin", EXPORT_QA)
	assert_true(out.has("landscape") and out.has("portrait"), "two pictures")
	var a: Image = Image.load_from_file(str(out.get("landscape", "")))
	var b: Image = Image.load_from_file(str(out.get("portrait", "")))
	assert_not_null(a)
	assert_not_null(b)
	if a != null and b != null:
		assert_eq(a.get_size(), Vector2i(1920, 1080))
		assert_eq(b.get_size(), Vector2i(1080, 1920))
	for p: Variant in out.values():
		DirAccess.remove_absolute(str(p))


func test_view_animates_only_animated_cards() -> void:
	var v: PlayerCardView = PlayerCardView.new(_identity("card_kb_requiem"), "Devin", PlayerCard.Size.SMALL)
	add_child_autofree(v)
	assert_true(v.is_processing(), "an animated card steps its frames")
	assert_eq(v.custom_minimum_size, Vector2(PlayerCard.size_px(PlayerCard.Size.SMALL)))
	v.set_card(_identity("card_ledger_stamp"), "Devin", PlayerCard.Size.SMALL)
	assert_false(v.is_processing(), "a still card does no work")


# ================================================================== unlock rules

func test_unlock_rules() -> void:
	var p: Dictionary = ProfileSave.new_profile()
	assert_true(CardUnlocks.unlocked("calling_card", "card_ledger_stamp", p), "the default card")
	assert_true(CardUnlocks.unlocked("title", "title_recruit", p), "a free title")
	assert_false(CardUnlocks.unlocked("calling_card", "card_th_searchlight", p), "prestige 1 card locked at P0")
	assert_eq(CardUnlocks.rule_text("calling_card", "card_th_searchlight"), "Reach Prestige 1")
	assert_eq(CardUnlocks.rule_text("calling_card", "card_kr_clouds"), "Reach Prestige 3")
	assert_eq(CardUnlocks.rule_text("calling_card", "card_inn_taproom"), "Reach Rank 12")
	assert_eq(CardUnlocks.rule_text("title", "title_requiem"), "Finish Requiem for Kaltenbrunn")
	assert_eq(CardUnlocks.rule_text("title", "title_first_aider"), "Revive 50 teammates")
	assert_string_contains(CardUnlocks.rule_text("calling_card", "card_th_harbour"), "Reach round 15 on Totenhafen")
	assert_string_contains(CardUnlocks.rule_text("emblem", "emblem_wrench"), "character level 3 with Deacon")
	p["prestige"] = 1
	assert_true(CardUnlocks.unlocked("calling_card", "card_th_searchlight", p))
	assert_true(CardUnlocks.unlocked("calling_card", "card_inn_taproom", p), "a rank rule holds after a prestige")
	p["eggs_done"] = {"map01_requiem": true}
	assert_true(CardUnlocks.unlocked("title", "title_requiem", p))
	p["best_round"] = {"map02_totenhafen": 15}
	assert_true(CardUnlocks.unlocked("calling_card", "card_th_harbour", p))
	assert_false(CardUnlocks.unlocked("calling_card", "card_th_spring_flood", p), "round 25 not reached")
	p["stats"]["revives"] = 50
	assert_true(CardUnlocks.unlocked("title", "title_first_aider", p))
	p["weapon_kills"] = {"m1911": 2000}
	assert_true(CardUnlocks.unlocked("showcase", "camo_gold", p))
	assert_true(CardUnlocks.unlocked("showcase", "stat_kills", p), "every stat can be shown")
	p["unlocked"] = ["card_md_smile"]
	assert_true(CardUnlocks.unlocked("calling_card", "card_md_smile", p), "an id in profile.unlocked is unlocked")
	assert_eq(CardUnlocks.rule_text("emblem", "commendation_3"), "Reach Prestige 3")


# ================================================================== identity and editor

func test_showcase_values_in_the_identity() -> void:
	var p: Dictionary = ProfileSave.new_profile()
	p["stats"]["kills"] = 4321
	p["best_round"] = {"map00_crossroads": 22, "map01_kaltenbrunn": 31}
	p["card"]["showcase"] = ["stat_kills", "stat_best_round", "egg_map01_requiem"]
	var d: Dictionary = PlayerIdentity.sanitize(PlayerIdentity.build_local(p))
	assert_eq(d["card"]["values"], [4321, 31, 0], "the numbers travel with the ids; not-stats are 0")
	var raw: Dictionary = d.duplicate(true)
	raw["card"]["values"] = [99999999999, "x", 55]
	var c: Dictionary = PlayerIdentity.sanitize(raw)
	assert_eq(c["card"]["values"], [PlayerIdentity.SHOWCASE_VALUE_MAX, 0, 0], "clamped, junk -> 0, a non-stat slot -> 0")


func test_editor_saves_only_unlocked_parts() -> void:
	var p: Dictionary = ProfileSave.new_profile()
	var d: Dictionary = MenuCardEditor.draft_from_profile(p)
	assert_eq(str(d["bg"]), Cosmetics.default_of("calling_card"))
	d["bg"] = "card_p10_gold_ledger"   # locked at P0
	d["emblem"] = "emblem_crosshair"   # locked
	d["title"] = "title_survivor"      # free
	d["tag"] = "db!t-99"
	d["showcase"] = ["stat_kills", "camo_nachtglas", ""]
	d["favorite"] = "wren"
	MenuCardEditor.apply_draft(p, d)
	assert_ne(str(p["equipped"]["calling_card"]), "card_p10_gold_ledger", "a locked card is never saved")
	assert_ne(str(p["equipped"]["emblem"]), "emblem_crosshair", "a locked emblem is never saved")
	assert_eq(str(p["card"]["title"]), "title_survivor")
	assert_eq(str(p["card"]["tag"]), "DBT9", "clean_tag: A-Z 0-9, four")
	assert_eq(p["card"]["showcase"], ["stat_kills", "", ""], "a locked showcase entry is dropped")
	assert_eq(str(p["card"]["favorite"]), "wren")
	d["bg"] = "card_snow_fence"
	p["rank"] = 3
	MenuCardEditor.apply_draft(p, d)
	assert_eq(str(p["equipped"]["calling_card"]), "card_snow_fence", "an unlocked card is saved")


func test_editor_page_save_and_png() -> void:
	ProfileSave.profile["rank"] = 5
	var e: MenuCardEditor = MenuCardEditor.new()
	add_child_autofree(e)
	await wait_physics_frames(2)
	assert_not_null(e.preview, "the live preview")
	assert_eq(e.preview.custom_minimum_size, Vector2(1000, 200))
	var grid: Node = e.content.find_child("Grid_calling_card", true, false)
	assert_not_null(grid, "the calling card picker")
	var locked: Button = grid.find_child("Pick_card_p10_gold_ledger", true, false) as Button
	assert_not_null(locked)
	if locked != null:
		assert_true(locked.disabled, "a locked card is greyed out")
		var rule: Label = locked.get_parent().find_child("Rule", false, false) as Label
		assert_not_null(rule, "with its unlock rule under it")
		if rule != null:
			assert_eq(rule.text, "Reach Prestige 10")
	e.call("_choose", "calling_card", "card_snow_fence")
	e.draft["tag"] = "QA"
	e.save_card()
	assert_eq(str(ProfileSave.profile["equipped"]["calling_card"]), "card_snow_fence", "Save writes equipped.calling_card")
	assert_eq(str(ProfileSave.profile["card"]["tag"]), "QA", "and the card block")
	assert_eq(str(Net.identity(Net.local_player_id())["card"]["bg"]), "card_snow_fence", "the identity follows the save")
	var out: Dictionary = e.save_png()
	assert_false(out.is_empty(), "Save as PNG wrote the pictures")
	for p: Variant in out.values():
		assert_true(FileAccess.file_exists(str(p)), str(p))
		assert_true(str(p).contains("cards"), "under user://cards/")
		DirAccess.remove_absolute(str(p))
	e.call("_pick_section", "tag")
	await wait_physics_frames(1)
	var field: LineEdit = e.content.find_child("TagField", true, false) as LineEdit
	assert_not_null(field)
	if field != null:
		field.text = "ab-cd9"
		field.text_changed.emit("ab-cd9")
		assert_eq(field.text, "ABCD", "the tag is cleaned as you type")


# ================================================================== bots, lobby rows, screens

func test_every_survivor_bot_has_a_real_card() -> void:
	for s: String in Cosmetics.SURVIVORS:
		var b: Dictionary = PlayerIdentity.bot_identity(3, s)
		var c: Dictionary = b["card"]
		assert_true(ResourceLoader.exists(PlayerCard.ART_BG % str(c["bg"])), "%s's bot card has art" % s)
		assert_ne(str(c["title"]), "", "%s's bot has a title" % s)
		assert_ne(str(c["showcase"][0]), "", "%s's bot shows a stat" % s)
		assert_gt(int(c["values"][0]), 0, "with a number")
		assert_eq(PlayerCard.texture(b, s.capitalize(), PlayerCard.Size.SMALL).get_size(), Vector2(PlayerCard.size_px(PlayerCard.Size.SMALL)))


func test_lobby_row_carries_the_host_card() -> void:
	var id: Dictionary = _identity()
	var lc: Dictionary = PlayerIdentity.lobby_card(id)
	assert_lt(JSON.stringify(lc).length(), 400, "small enough for the lobby row")
	var row: Dictionary = {"players": [{"name": "Hosty", "pid": 1, "card": lc}, {"name": "B", "pid": 2}]}
	var back: Dictionary = LobbyService.host_card(row)
	assert_eq(str(back["card"]["bg"]), "card_inn_lamplight")
	assert_eq(str(back["tag"]), "DBIT")
	assert_eq(int(back["prestige"]), 2)
	assert_eq(LobbyService.host_card({"players": [{"pid": 1}]}), PlayerIdentity.default_identity(), "an old row: the default card")
	var junk: Dictionary = LobbyService.host_card({"players": [{"pid": 1, "card": {"card": {"bg": "../../x"}, "rank": 9999}}]})
	assert_eq(str(junk["card"]["bg"]), Cosmetics.default_of("calling_card"), "sanitized")
	assert_eq(int(junk["rank"]), 60)


func test_customize_page_lists_sections() -> void:
	var c: MenuCustomize = MenuCustomize.new()
	add_child_autofree(c)
	await wait_physics_frames(2)
	var pc: Button = c.content.find_child("PlayerCard", true, false) as Button
	assert_not_null(pc, "Player Card is there")
	if pc != null:
		assert_false(pc.disabled, "and live")
	var out: Button = c.content.find_child("Outfits", true, false) as Button
	assert_not_null(out)
	if out != null:
		assert_false(out.disabled, "T-302: Outfits is live")
	var qc: Button = c.content.find_child("QuickChat", true, false) as Button
	if qc != null:
		assert_false(qc.disabled, "T-304: Quick Chat is live")
		assert_false(qc.text.contains("coming soon"))
	pc.pressed.emit()
	await wait_physics_frames(2)
	assert_not_null(_child_of_type(c, "MenuCardEditor"), "Player Card opens the editor")


func _child_of_type(n: Node, cls: String) -> Node:
	for ch: Node in n.get_children():
		if ch.get_script() != null and (ch.get_script() as Script).get_global_name() == cls:
			return ch
	return null


func test_scoreboard_and_toast_use_cards() -> void:
	var me: int = Net.local_player_id()
	assert_true(CoopHud.has_card(me), "you have a card offline")
	assert_false(CoopHud.has_card(9), "Jakub (a companion) has none")
	assert_eq(CoopHud.Scoreboard.row_h({"pid": me}), float(PlayerCard.size_px(PlayerCard.Size.MEDIUM).y) + CoopHud.CardToast.PAD)
	assert_eq(CoopHud.Scoreboard.row_h({"pid": 9, "companion": true}), 44.0)
	var t: CoopHud.CardToast = CoopHud.CardToast.new()
	add_child_autofree(t)
	t.show_card(me, "revived you", Color.WHITE)
	assert_true(t.showing())
	await wait_seconds(CoopHud.CardToast.SHOW_S + 0.3)
	assert_false(t.showing(), "it goes away by itself")


func test_exfil_end_card_shows_the_squad() -> void:
	var e: ExfilEndCard = ExfilEndCard.new()
	e.pids = [Net.local_player_id()]
	add_child_autofree(e)
	await wait_physics_frames(2)
	var v: PlayerCardView = e.find_child("Card%d" % Net.local_player_id(), true, false) as PlayerCardView
	assert_not_null(v, "your card on the end card")
	if v != null:
		assert_eq(v.card_size, PlayerCard.Size.MEDIUM)
	assert_true(ExfilEndCard.squad_pids().has(Net.local_player_id()))


func test_challenge_rewards_show_in_the_editor() -> void:
	# section 4's challenge_rewards.json rows come through Cosmetics.rows: they get art, a rule, and a Sealed Order's
	# reward reads "???" until it is earned
	var sealed: String = ""
	for r: Dictionary in Cosmetics.rows("calling_card"):
		if bool(r.get("sealed", false)):
			sealed = str(r["id"])
			break
	if sealed == "":
		pass_test("no sealed rewards in this build")
		return
	assert_true(CardUnlocks.hidden("calling_card", sealed), "hidden while locked")
	assert_ne(CardUnlocks.rule_text("calling_card", sealed), "")
	var e: MenuCardEditor = MenuCardEditor.new()
	add_child_autofree(e)
	await wait_physics_frames(2)
	var b: Button = e.content.find_child("Pick_" + sealed, true, false) as Button
	assert_not_null(b, "the sealed reward is listed")
	if b != null:
		assert_eq(b.text, "???", "its name stays hidden")
		assert_null(b.icon, "and so does its picture")
	if Cosmetics.known("calling_card", "card_sq_planks"):
		var sq: Button = e.content.find_child("Pick_card_sq_planks", true, false) as Button
		assert_not_null(sq, "a squad-order card is listed")
		if sq != null:
			assert_eq(sq.text, PlayerCard.item_name("calling_card", "card_sq_planks"))
		assert_string_contains(CardUnlocks.rule_text("calling_card", "card_sq_planks"), "Complete the challenge")
	(ProfileSave.profile["unlocked"] as Array).append(sealed)
	assert_false(CardUnlocks.hidden("calling_card", sealed), "earned: the name shows")


func test_no_id_is_defined_twice() -> void:
	# a later table silently replaces an earlier row with the same id (Cosmetics._add): every id once
	var seen: Dictionary = {}
	for fn: String in DirAccess.get_files_at("res://data/gravelight/cosmetics/"):
		if not fn.ends_with(".json"):
			continue
		var d: Dictionary = GLData.load_json("res://data/gravelight/cosmetics/" + fn)
		for k: Variant in d.keys():
			if not (d[k] is Array) or not Cosmetics.KINDS.has(str(k)):
				continue
			for r: Variant in d[k]:
				if r is Dictionary and (r as Dictionary).has("id"):
					var key: String = "%s/%s" % [k, (r as Dictionary)["id"]]
					assert_false(seen.has(key), "%s in %s and %s" % [key, seen.get(key, ""), fn])
					seen[key] = fn
