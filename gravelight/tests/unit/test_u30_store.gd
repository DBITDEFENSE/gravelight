extends GutTest
## UPDATE 30 (T-399, docs/STORE.md): the Store's groundwork. The catalogue is sound (unique ids, every grant a real
## cosmetic row that only the Store unlocks, whole prices above 0); the wallet (buy, buy twice, cannot afford, never
## below 0, a failed purchase takes nothing); bundle arithmetic; the ledger; profile 4 / 5 -> 6 with nothing lost;
## the one-time gift, once; the one evaluator's "store" rule (Customize's "In the Store"); the earn arithmetic and the
## earn hook at the end of a match; Featured by the calendar week; a client cannot bring a store weapon the host does
## not own; and the rule that there is no real money anywhere in the table.

const FIXTURE: String = "res://gravelight/tests/fixtures/profile_v3.json"

var _saved_path: String = ""
var _b: LocalStoreBackend = null


func before_all() -> void:
	_saved_path = ProfileSave.path
	ProfileSave.path = "user://_test_profile_u30store_%d.json" % OS.get_process_id()


func before_each() -> void:
	Cosmetics.reload()
	StoreCatalog.reload()
	StoreCatalog.dev_override = 0
	ProfileSave.profile = ProfileSave.new_profile()
	ProfileSave.cur_match = {}
	ProfileSave.practice = false
	ProfileSave.live_banner = false
	ProfileSave.today_override = "2026-12-01"
	ProfileSave.clock_override = {}
	ProfileSave.reset_unlock_context()
	GLSettings.values[EggMode.SETTING] = "off"
	GLSettings.values["classic_rules"] = false
	GameState.egg_mode = "off"
	_b = LocalStoreBackend.new()
	_b.save_after = false
	_b.now_override = 1800000000
	_b.date_override = {"year": 2026, "month": 12, "day": 9}   # a Wednesday; week 48 from the epoch
	StoreBackend.use(_b)
	CrateManager.reset_match()


func after_each() -> void:
	StoreBackend.use(null)
	StoreCatalog.dev_override = -1
	CrateManager.reset_match()


func after_all() -> void:
	for suffix: String in ["", ".bak1", ".bak2", ".bak3", ".tmp"]:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(ProfileSave.path + suffix))
	ProfileSave.path = _saved_path
	ProfileSave.cur_match = {}
	ProfileSave.today_override = ""
	ProfileSave.profile = ProfileSave.new_profile()


func _give(n: int) -> void:
	StoreWallet.credit(ProfileSave.profile, n, "earn", "test", 1)


func _week_without(id: String) -> Dictionary:
	# a date whose Featured row does not hold `id`, so its price is the table's own
	for w: int in 12:
		if not StoreCatalog.featured_ids(w).has(id):
			var d: Dictionary = Time.get_datetime_dict_from_unix_time(int(Time.get_unix_time_from_datetime_dict(
				{"year": 2026, "month": 1, "day": 5, "hour": 0, "minute": 0, "second": 0})) + w * 7 * 86400 + 86400)
			return {"year": d["year"], "month": d["month"], "day": d["day"]}
	return {"year": 2026, "month": 1, "day": 6}


# ================================================================== the catalogue

func test_the_catalogue_is_sound() -> void:
	var bad: PackedStringArray = StoreCatalog.validate()
	assert_eq(bad.size(), 0, "store.json: " + "; ".join(bad))


func test_first_catalogue_size_and_kinds() -> void:
	var skins: int = 0
	var kinds: Dictionary = {}
	var bundles: int = 0
	for id: Variant in StoreCatalog.ids():
		var k: String = str(StoreCatalog.item(str(id))["kind"])
		if StoreCatalog.SKIN_KINDS.has(k):
			skins += 1
			kinds[k] = true
		elif k == "bundle":
			bundles += 1
	assert_between(skins, 12, 20, "12 to 20 skins on the first shelves")
	assert_gte(kinds.size(), 3, "at least three kinds of skin")
	assert_eq(bundles, 2, "two bundles")


func test_nothing_a_player_can_already_earn_is_sold() -> void:
	# every granted row unlocks by the store rule alone, and a fresh profile holds none of them by any other road
	var veteran: Dictionary = ProfileSave.new_profile()
	veteran["xp"] = ProfileSave.total_for_rank(60, ProfileSave.curve())
	veteran["prestige"] = ProfileSave.max_prestige()
	veteran["veteran_xp"] = 50000000
	veteran["dossiers"] = {"dutch": 99999999, "peg": 99999999, "deacon": 99999999, "wren": 99999999}
	ProfileSave.profile = veteran
	ProfileSave.reset_unlock_context()
	for id: Variant in StoreCatalog.ids(true):
		for g: Variant in StoreCatalog.item(str(id)).get("grants", []):
			var kind: String = str(g["kind"])
			var cid: String = str(g["id"])
			var u: Dictionary = Cosmetics.row(kind, cid)["unlock"]
			assert_eq(u, {"store": str(id)}, "%s unlocks only in the Store" % cid)
			assert_false(ProfileSave.cosmetic_unlocked(kind, cid), "%s: rank 60, top Prestige and every dossier still do not open it" % cid)


func test_every_new_skin_differs_from_the_ones_it_joins() -> void:
	# camos: no store tint within a whisker of an existing camo's; inks: no store ink equal to an existing one
	var seen: Array = []
	for r: Dictionary in Cosmetics.rows("camo"):
		var cl: Dictionary = WeaponModels.camo_look(StringName(str(r["id"])))
		if cl.is_empty():
			continue
		var c: Color = cl["tint"]
		if str(r.get("kind", "")) == "store":
			for o: Array in seen:
				var oc: Color = o[1]
				var d: float = Vector3(c.r - oc.r, c.g - oc.g, c.b - oc.b).length()
				assert_gt(d + absf(float(cl["metal"]) - float(o[2])) * 0.3, 0.14, "%s is not %s again" % [r["id"], o[0]])
		seen.append([str(r["id"]), c, float(cl["metal"])])
	var inks: Dictionary = {}
	for s: Dictionary in Cosmetics.rows("stamp"):
		assert_false(inks.has(str(s["ink"])), "%s: an ink of its own" % s["id"])
		inks[str(s["ink"])] = true
	for ch: Dictionary in Cosmetics.rows("chalk"):
		if str(ch["id"]).begins_with("chalk_store_"):
			var img: Image = ChalkMark.build_image(ch["art"], str(ch["id"]))
			var lit: int = 0
			for y: int in range(0, ChalkMark.TEX_PX, 2):
				for x: int in range(0, ChalkMark.TEX_PX, 2):
					if img.get_pixel(x, y).a > 0.3:
						lit += 1
			assert_gt(lit, 120, "%s draws a real mark (%d lit samples)" % [ch["id"], lit])


## docs/ART_BIBLE.md section 6: violet is the Nachtglas's own and red is blood's. Every map's grade keeps a saturated
## hue of 268 +- 20 (36 on Mondlicht) and 0 +- 12 (18 before T-208) at full strength, so a skin in those hues would
## read as Nachtglas or as blood. No store colour (a camo's tint, an ink, any part of an outfit) may sit there.
func test_no_store_colour_is_nachtglas_violet_or_blood_red() -> void:
	var colours: Array = []   # [what, Color]
	for r: Dictionary in Cosmetics.rows("camo"):
		if str(r.get("kind", "")) == "store":
			colours.append([str(r["id"]), WeaponModels.camo_look(StringName(str(r["id"])))["tint"]])
	for s: Dictionary in Cosmetics.rows("stamp"):
		if (s.get("unlock", {}) as Dictionary).has("store"):
			colours.append([str(s["id"]), Color(str(s["ink"]))])
	for o: Dictionary in Cosmetics.rows("outfit"):
		if (o.get("unlock", {}) as Dictionary).has("store"):
			for part: Variant in (o["look"] as Dictionary).keys():
				var c: Array = o["look"][part]["color"]
				colours.append(["%s %s" % [o["id"], part], Color(float(c[0]), float(c[1]), float(c[2]))])
	assert_gte(colours.size(), 13, "six camos, three inks and the outfits' parts were looked at")
	for e: Array in colours:
		var col: Color = e[1]
		if col.s < 0.3:
			continue   # greys, blacks, off-whites: no hue to speak of
		var hue: float = col.h * 360.0
		assert_false(hue >= 232.0 and hue <= 304.0, "%s is violet (hue %d): the Nachtglas's colour alone" % [e[0], int(hue)])
		assert_false(hue >= 342.0 or hue <= 18.0, "%s is blood red (hue %d): the second accent, kept for blood" % [e[0], int(hue)])


func test_no_real_money_anywhere_in_the_table() -> void:
	var text: String = FileAccess.get_file_as_string(StoreCatalog.PATH)
	var body: String = JSON.stringify(JSON.parse_string(text).get("items", [])) + JSON.stringify(JSON.parse_string(text).get("shelves", [])) \
		+ JSON.stringify(JSON.parse_string(text).get("currency", {})) + JSON.stringify(JSON.parse_string(text).get("store", {}))
	for sign: String in ["$", "€", "£", "¥", "USD", "EUR", "GBP", "dollar", "euro", "cents"]:
		assert_false(body.contains(sign), "no real currency (%s) in anything a player reads" % sign)
	assert_false(_b.takes_real_money(), "the only backend takes no money")
	assert_false(StoreBackend.new().takes_real_money())
	assert_false(_b.has_method("buy_currency") or _b.has_method("add_funds") or _b.has_method("top_up"), "no way to buy the currency")
	for id: Variant in StoreCatalog.ids(true):
		var r: Dictionary = StoreCatalog.item(str(id))
		assert_false(r.has("odds") or r.has("chance") or r.has("random") or r.has("pool") or r.has("rolls"), "%s: nothing random is sold" % id)


# ================================================================== buying

func test_buy_takes_the_price_and_grants_the_item() -> void:
	_b.date_override = _week_without("store_camo_sea_lane")
	_give(1000)
	assert_false(ProfileSave.camo_unlocked_on(&"thompson", "camo_store_sea_lane"))
	var r: Dictionary = _b.purchase("store_camo_sea_lane")
	assert_true(bool(r["ok"]))
	assert_eq(int(r["charged"]), 500)
	assert_eq(_b.wallet(), 500)
	assert_true(_b.owns("store_camo_sea_lane"))
	assert_true(ProfileSave.camo_unlocked_on(&"thompson", "camo_store_sea_lane"), "a bought camo is open on every weapon")
	assert_true(ProfileSave.camo_unlocked_on(&"m1911", "camo_store_sea_lane"))
	assert_true(ProfileSave.set_weapon_cosmetic(&"thompson", "camo", "camo_store_sea_lane"), "and Customize's setter takes it")
	assert_eq(ProfileSave.equipped_camo(&"thompson"), &"camo_store_sea_lane")


func test_buying_twice_charges_once() -> void:
	_b.date_override = _week_without("store_stamp_tin_leaf")
	_give(1000)
	assert_true(bool(_b.purchase("store_stamp_tin_leaf")["ok"]))
	var again: Dictionary = _b.purchase("store_stamp_tin_leaf")
	assert_true(bool(again["ok"]), "idempotent")
	assert_true(bool(again["already"]))
	assert_eq(int(again["charged"]), 0)
	assert_eq(_b.wallet(), 1000 - 180)
	assert_eq(_b.owned().count("store_stamp_tin_leaf"), 1, "owned once")
	assert_eq(_b.ledger().size(), 2, "the gift's line is absent (a new profile), one earn and ONE buy")


func test_cannot_afford_takes_nothing() -> void:
	_b.date_override = _week_without("store_outfit_peg_desert")
	_give(899)
	assert_eq(_b.wallet(), 899)   # the first read settles the one-time gift (nothing, on a new profile)
	var before: String = JSON.stringify(ProfileSave.profile["store"])
	var r: Dictionary = _b.purchase("store_outfit_peg_desert")
	assert_false(bool(r["ok"]))
	assert_eq(str(r["reason"]), "funds")
	assert_eq(int(r["short"]), 1, "it says how many more")
	assert_eq(JSON.stringify(ProfileSave.profile["store"]), before, "a failed purchase changes nothing at all")
	assert_false(ProfileSave.outfit_unlocked("outfit_peg_desert"))
	assert_false(bool(_b.purchase("store_no_such_thing")["ok"]))
	assert_eq(str(_b.purchase("store_no_such_thing")["reason"]), "unknown")
	assert_eq(JSON.stringify(ProfileSave.profile["store"]), before)


func test_the_wallet_never_goes_below_zero() -> void:
	var p: Dictionary = ProfileSave.new_profile()
	assert_false(StoreWallet.debit(p, 1, "x", 1), "nothing to take")
	assert_eq(StoreWallet.balance(p), 0)
	StoreWallet.credit(p, 50, "earn", "t", 1)
	assert_false(StoreWallet.debit(p, 51, "x", 1))
	assert_false(StoreWallet.debit(p, -5, "x", 1), "a negative price is refused")
	assert_eq(StoreWallet.balance(p), 50)
	assert_true(StoreWallet.debit(p, 50, "x", 1))
	assert_eq(StoreWallet.balance(p), 0)
	assert_eq(StoreWallet.credit(p, -40, "earn", "t", 1), 0, "a negative credit is nothing")
	p["store"]["wallet"] = -300   # a hand-edited file
	assert_eq(StoreWallet.balance(p), 0)
	assert_eq(int(StoreWallet.shape(p)["wallet"]), 0, "repaired, not trusted")
	p["store"] = "nonsense"
	assert_eq(StoreWallet.balance(p), 0)
	assert_eq(StoreWallet.owned(p), [])
	assert_eq(int(StoreWallet.shape(p)["wallet"]), 0)


func test_bundle_arithmetic() -> void:
	_b.date_override = _week_without("store_outfit_dutch_coastal")
	var pct: int = int(StoreCatalog.cfg()["bundle_discount_pct"])
	assert_eq(pct, 20)
	assert_eq(StoreCatalog.base_price("store_bundle_squad_colours"), 4 * 900 * 80 / 100, "four outfits less 20% = 2,880")
	assert_eq(StoreCatalog.base_price("store_bundle_harbour"), (900 + 500 + 180 + 240) * 80 / 100, "1,820 less 20% = 1,456")
	# a part already owned comes off the price
	assert_eq(StoreCatalog.base_price("store_bundle_squad_colours", ["store_outfit_dutch_coastal"]), 3 * 900 * 80 / 100)
	assert_eq(StoreCatalog.base_price("store_bundle_harbour", ["store_outfit_dutch_coastal", "store_stamp_sea_glass"]), (500 + 240) * 80 / 100)
	_give(5000)
	assert_true(bool(_b.purchase("store_outfit_dutch_coastal")["ok"]))
	var w0: int = _b.wallet()
	var r: Dictionary = _b.purchase("store_bundle_squad_colours")
	assert_true(bool(r["ok"]))
	assert_eq(int(r["charged"]), 2160, "three outfits left to buy: 2,700 less 20%")
	assert_eq(_b.wallet(), w0 - 2160)
	assert_eq((r["granted"] as Array).size(), 3, "the three parts it did not have")
	for s: String in ["dutch", "peg", "deacon", "wren"]:
		assert_true(_b.owns(str(StoreCatalog.item("store_bundle_squad_colours")["parts"][Cosmetics.SURVIVORS.find(s)])))
	assert_true(ProfileSave.outfit_unlocked("outfit_wren_greenwood"))
	assert_true(bool(_b.purchase("store_bundle_squad_colours")["already"]), "the bundle is owned")
	# every part bought one by one: the bundle is owned without ever being bought, and costs nothing
	ProfileSave.profile = ProfileSave.new_profile()
	_give(5000)
	for p: Variant in StoreCatalog.parts_of("store_bundle_harbour"):
		_b.purchase(str(p))
	assert_true(_b.owns("store_bundle_harbour"))
	assert_eq(_b.price("store_bundle_harbour"), 0)
	var w1: int = _b.wallet()
	assert_true(bool(_b.purchase("store_bundle_harbour")["already"]))
	assert_eq(_b.wallet(), w1)


func test_the_ledger_records_every_change() -> void:
	_b.date_override = _week_without("store_chalk_star")
	_give(600)
	_b.purchase("store_chalk_star")
	_b.purchase("store_chalk_star")
	_b.purchase("store_outfit_peg_desert")   # cannot afford: no line
	var l: Array = _b.ledger()
	assert_eq(l.size(), 2)
	assert_eq(str(l[0]["kind"]), "earn")
	assert_eq(int(l[0]["delta"]), 600)
	assert_eq(str(l[1]["kind"]), "buy")
	assert_eq(str(l[1]["ref"]), "store_chalk_star")
	assert_eq(int(l[1]["delta"]), -240)
	assert_eq(int(l[1]["balance"]), 360)
	var sum: int = 0
	for e: Dictionary in l:
		sum += int(e["delta"])
	assert_eq(sum, _b.wallet(), "the ledger adds up to the wallet")
	var s: Dictionary = ProfileSave.profile["store"]
	assert_eq(int(s["earned"]) - int(s["spent"]), int(s["wallet"]))
	# it keeps the newest lines only
	var p: Dictionary = ProfileSave.new_profile()
	for i: int in 30:
		StoreWallet.credit(p, 1, "earn", "m%d" % i, i, 10)
	assert_eq(StoreWallet.ledger(p).size(), 10)
	assert_eq(str(StoreWallet.ledger(p)[9]["ref"]), "m29")
	assert_eq(StoreWallet.balance(p), 30)


# ================================================================== the profile: 4 / 5 -> 6, and the gift

func test_profile_v3_and_v4_reach_v6_with_nothing_lost() -> void:
	var v3: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(FIXTURE))
	var before: Dictionary = v3.duplicate(true)
	var after: Dictionary = ProfileSave.migrate(v3)
	assert_eq(int(after["version"]), 6)
	assert_eq(ProfileSave.CURRENT_VERSION, 6)
	for k: Variant in before.keys():
		if str(k) != "version":
			assert_eq(JSON.stringify(after[k]), JSON.stringify(before[k]), "%s unchanged" % k)
	assert_eq(after["store"], StoreWallet.defaults(), "v6 adds the store with an empty wallet")
	var v4: Dictionary = ProfileSave.migrate(JSON.parse_string(FileAccess.get_file_as_string(FIXTURE)))
	v4.erase("store")
	v4["version"] = 4
	var keys4: Array = v4.keys()
	var up: Dictionary = ProfileSave.migrate(v4)
	assert_eq(int(up["version"]), 6)
	assert_eq(up.keys().size(), keys4.size() + 1, "exactly one new key")
	assert_true(up.has("store"))


func test_the_v6_step_is_right_whether_or_not_v5_has_run() -> void:
	# after the friends step (v5, another branch): its keys are there and are not touched
	var v5: Dictionary = ProfileSave.new_profile()
	v5.erase("store")
	v5["version"] = 5
	v5["friends"] = {"code": "ABCD-1234", "list": [{"code": "WXYZ-9999", "name": "Peg"}]}
	v5["friend_secret"] = "keep me"
	var up: Dictionary = ProfileSave._migrate_to_6(v5.duplicate(true))
	assert_eq(int(up["version"]), 6)
	assert_eq(JSON.stringify(up["friends"]), JSON.stringify(v5["friends"]), "the friends keys are left alone")
	assert_eq(str(up["friend_secret"]), "keep me")
	assert_eq(up["store"], StoreWallet.defaults())
	# before it (v4 straight to 6 on this branch): the same store key, nothing else added or removed
	var v4: Dictionary = ProfileSave.new_profile()
	v4.erase("store")
	v4["version"] = 4
	var n: int = v4.keys().size()
	var up4: Dictionary = ProfileSave._migrate_to_6(v4)
	assert_eq(up4.keys().size(), n + 1)
	assert_eq(up4["store"], StoreWallet.defaults())
	# twice: a wallet that exists is never reset
	up4["store"]["wallet"] = 777
	(up4["store"]["owned"] as Array).append("store_chalk_star")
	up4["version"] = 5
	var again: Dictionary = ProfileSave._migrate_to_6(up4)
	assert_eq(int(again["store"]["wallet"]), 777)
	assert_eq(again["store"]["owned"], ["store_chalk_star"])
	# a store that came back from JSON (numbers as floats) is repaired in place
	var round_trip: Dictionary = JSON.parse_string(JSON.stringify(again))
	var fixed: Dictionary = ProfileSave.migrate(round_trip)
	assert_eq(StoreWallet.balance(fixed), 777)
	assert_eq(typeof(StoreWallet.shape(fixed)["wallet"]), TYPE_INT, "the Store repairs the types when it reads the wallet")
	assert_eq(StoreWallet.owned(fixed), ["store_chalk_star"])
	assert_eq(ProfileSave.shape_error(fixed), "", "an exported v6 profile imports")


func test_the_gift_by_rank_is_given_once() -> void:
	var g: Dictionary = StoreCatalog.cfg()["grant"]
	assert_eq(StoreWallet.grant_amount(g, 1, 0, 0), 0, "a new profile: nothing")
	assert_eq(StoreWallet.grant_amount(g, 30, 0, 0), 0, "no matches played: nothing")
	assert_eq(StoreWallet.grant_amount(g, 30, 0, 12), 29 * 15)
	assert_eq(StoreWallet.grant_amount(g, 60, 0, 300), 59 * 15)
	assert_eq(StoreWallet.grant_amount(g, 20, 2, 900), 19 * 15 + 2 * 400)
	assert_eq(StoreWallet.grant_amount(g, 60, 10, 9000), 3000, "capped")
	# through the backend: the first read gives it, the second gives nothing
	var p: Dictionary = ProfileSave.new_profile()
	p["xp"] = ProfileSave.total_for_rank(30, ProfileSave.curve())
	p["stats"]["matches"] = 40
	ProfileSave.profile = p
	assert_eq(_b.wallet(), 29 * 15)
	assert_eq(_b.wallet(), 29 * 15, "read again: the same")
	assert_true(bool(p["store"]["grant_done"]))
	var l: Array = _b.ledger()
	assert_eq(l.size(), 1)
	assert_eq(str(l[0]["kind"]), "grant")
	p["xp"] = ProfileSave.total_for_rank(55, ProfileSave.curve())
	assert_eq(_b.wallet(), 29 * 15, "ranking up later pays no second gift")
	assert_eq(StoreWallet.grant_once(p, g, 60, 5, 1), 0)
	# a brand new profile: the flag is set, the wallet stays empty, no ledger line
	ProfileSave.profile = ProfileSave.new_profile()
	assert_eq(_b.wallet(), 0)
	assert_true(bool(ProfileSave.profile["store"]["grant_done"]))
	assert_eq(_b.ledger().size(), 0)


# ================================================================== the one evaluator

func test_the_evaluator_knows_owned_in_the_store() -> void:
	assert_true(CosmeticUnlocks.RULE_KEYS.has("store"))
	var p: Dictionary = ProfileSave.new_profile()
	var ctx: Dictionary = ProfileSave.unlock_context()
	assert_false(CosmeticUnlocks.rule_met({"store": "store_chalk_heart"}, p, ctx))
	StoreWallet.own(p, ["store_chalk_heart"])
	assert_true(CosmeticUnlocks.rule_met({"store": "store_chalk_heart"}, p, ctx))
	assert_false(CosmeticUnlocks.rule_met({"store": "store_chalk_star"}, p, ctx), "one item, not the shelf")
	assert_false(CosmeticUnlocks.rule_met({"store": ""}, p, ctx))
	# through ProfileSave, for each kind on the shelves
	_give(9000)
	for id: Variant in StoreCatalog.ids():
		for g: Variant in StoreCatalog.item(str(id)).get("grants", []):
			assert_false(ProfileSave.cosmetic_unlocked(str(g["kind"]), str(g["id"])), "%s locked before" % g["id"])
			assert_eq(CardUnlocks.rule_text(str(g["kind"]), str(g["id"])) if str(g["kind"]) != "camo" else MenuCosmetics.rule_text("camo", str(g["id"])),
				"In the Store", "%s says where it is" % g["id"])
			assert_eq(StoreCatalog.item_for(str(g["kind"]), str(g["id"])), str(id), "and Customize finds the way there")
	for id2: Variant in StoreCatalog.ids():
		if StoreCatalog.SKIN_KINDS.has(str(StoreCatalog.item(str(id2))["kind"])):
			assert_true(bool(_b.purchase(str(id2))["ok"]), "bought %s" % id2)
			var g2: Dictionary = StoreCatalog.item(str(id2))["grants"][0]
			assert_true(ProfileSave.cosmetic_unlocked(str(g2["kind"]), str(g2["id"])), "%s open after" % g2["id"])
	assert_eq(StoreCatalog.item_for("camo", "gold"), "", "an earned camo is not for sale")
	# the identity (what the squad sees) carries a store skin like any other id: the sanitizer needs no change
	assert_true(ProfileSave.set_outfit("wren", "outfit_wren_greenwood"))
	assert_true(ProfileSave.set_weapon_cosmetic(&"mp40", "camo", "camo_store_mint_tin"))
	assert_true(ProfileSave.set_weapon_cosmetic(&"mp40", "stamp", "stamp_store_tin_leaf"))
	var idn: Dictionary = PlayerIdentity.sanitize({"outfits": {"wren": "outfit_wren_greenwood"}, "chalk": "chalk_store_anchor",
		"weapons": {"mp40": {"camo": "camo_store_mint_tin", "stamp": "stamp_store_tin_leaf"}}})
	assert_eq(str(idn["outfits"]["wren"]), "outfit_wren_greenwood")
	assert_eq(str(idn["chalk"]), "chalk_store_anchor")
	assert_eq(str(idn["weapons"]["mp40"]["camo"]), "camo_store_mint_tin")
	assert_eq(str(idn["weapons"]["mp40"]["stamp"]), "stamp_store_tin_leaf")


func test_a_locked_store_item_cannot_be_equipped() -> void:
	assert_false(ProfileSave.set_outfit("dutch", "outfit_dutch_coastal"))
	assert_false(ProfileSave.set_weapon_cosmetic(&"m1911", "camo", "camo_store_primrose"))
	assert_false(ProfileSave.set_weapon_cosmetic(&"m1911", "stamp", "stamp_store_rose_madder"))
	ProfileSave.profile["outfits"]["dutch"] = "outfit_dutch_coastal"   # a hand-edited profile
	assert_eq(ProfileSave.outfit_of("dutch"), "default", "an outfit that is not owned is not worn")


# ================================================================== earning

func test_the_earn_arithmetic() -> void:
	var e: Dictionary = StoreCatalog.cfg()["earn"]
	assert_eq(int(StoreWallet.match_award(e, 1, 0, false)["total"]), 0, "died on round 1: no rounds survived")
	var a: Dictionary = StoreWallet.match_award(e, 11, 1, false)
	assert_eq(int(a["rounds"]), 60)
	assert_eq(int(a["challenges"]), 20)
	assert_eq(int(a["total"]), 80, "round 11 and one challenge")
	assert_eq(int(StoreWallet.match_award(e, 11, 1, true)["total"]), 110, "with the day's first-match bonus")
	assert_eq(int(StoreWallet.match_award(e, 13, 1, false)["total"]), 92)
	var big: Dictionary = StoreWallet.match_award(e, 60, 9, true)
	assert_eq(int(big["total"]), int(e["match_cap"]), "capped")
	assert_true(bool(big["capped"]))
	# the claims docs/STORE.md makes
	var cheapest: int = 1 << 30
	var dearest: int = 0
	for id: Variant in StoreCatalog.ids():
		var p: int = StoreCatalog.base_price(str(id))
		cheapest = mini(cheapest, p)
		dearest = maxi(dearest, p)
	var two_matches: int = int(StoreWallet.match_award(e, 11, 1, true)["total"]) + int(StoreWallet.match_award(e, 11, 1, false)["total"])
	assert_lte(cheapest, two_matches, "a first small item after two matches (%d <= %d)" % [cheapest, two_matches])
	assert_gt(cheapest, int(StoreWallet.match_award(e, 11, 1, true)["total"]), "but not after one")
	var week: int = 6 * int(StoreWallet.match_award(e, 13, 1, false)["total"]) + 3 * int(e["first_match_of_day"])
	assert_eq(week, 642)
	assert_between(float(dearest) / float(week), 3.0, 8.0, "the dearest is some weeks of regular play (%d / %d)" % [dearest, week])


func test_a_match_pays_the_wallet_and_the_summary() -> void:
	GameState.map_id = &"map00_crossroads"
	GameState.character_id = &"dutch"
	GameState.stats[&"round"] = 1
	ProfileSave._on_match_started(&"map00_crossroads")
	GameState.stats[&"round"] = 9
	(ProfileSave.cur_match["challenges"] as Array).append("A test challenge")
	ProfileSave.finish_match()
	var c: Dictionary = ProfileSave.last_summary["coupons"]
	assert_eq(int(c["rounds"]), 48)
	assert_eq(int(c["challenges"]), 20)
	assert_eq(int(c["daily"]), 30, "the first match of the day")
	assert_eq(int(c["total"]), 98)
	assert_eq(_b.wallet(), 98)
	assert_eq(str(_b.ledger()[0]["kind"]), "earn")
	# the second match the same day: no daily bonus
	ProfileSave._on_match_started(&"map00_crossroads")
	GameState.stats[&"round"] = 5
	ProfileSave.finish_match()
	assert_eq(int(ProfileSave.last_summary["coupons"]["total"]), 24)
	assert_eq(_b.wallet(), 122)
	# the next day pays the bonus again
	_b.date_override = {"year": 2026, "month": 12, "day": 10}
	ProfileSave._on_match_started(&"map00_crossroads")
	GameState.stats[&"round"] = 2
	ProfileSave.finish_match()
	assert_eq(int(ProfileSave.last_summary["coupons"]["total"]), 36)
	# a practice match (Easter Egg Mode) pays nothing
	var w: int = _b.wallet()
	GLSettings.values[EggMode.SETTING] = "sparse"
	GameState.egg_mode = "sparse"
	ProfileSave._on_match_started(&"map00_crossroads")
	GameState.stats[&"round"] = 30
	ProfileSave.finish_match()
	assert_eq(_b.wallet(), w, "practice earns no Coupons")
	GLSettings.values[EggMode.SETTING] = "off"
	GameState.egg_mode = "off"
	GameState.stats[&"round"] = 1


# ================================================================== Featured

func test_featured_turns_by_the_calendar_week() -> void:
	assert_eq(StoreCatalog.week_index({"year": 2026, "month": 1, "day": 5}), 0, "the epoch is week 0")
	assert_eq(StoreCatalog.week_index({"year": 2026, "month": 1, "day": 11}), 0, "Sunday is still that week")
	assert_eq(StoreCatalog.week_index({"year": 2026, "month": 1, "day": 12}), 1, "Monday turns it")
	assert_eq(StoreCatalog.week_index({"year": 2025, "month": 6, "day": 1}), 0, "before the epoch: week 0")
	var weeks: Array = StoreCatalog.cfg()["featured"]["weeks"]
	assert_eq(StoreCatalog.featured_ids(0), weeks[0])
	assert_eq(StoreCatalog.featured_ids(weeks.size()), weeks[0], "the list goes round")
	assert_ne(StoreCatalog.featured_ids(0), StoreCatalog.featured_ids(1))
	var id: String = str(weeks[0][0])
	var pct: int = StoreCatalog.featured_discount_pct()
	var base: int = StoreCatalog.base_price(id)
	assert_eq(StoreCatalog.price_of(id, [], 0), base * (100 - pct) / 100, "in the row: the week's discount")
	assert_eq(StoreCatalog.price_of(id, [], 1), base, "out of it: the usual price")
	_b.date_override = {"year": 2026, "month": 1, "day": 7}
	assert_eq(_b.featured(), weeks[0])
	_give(1000)
	var r: Dictionary = _b.purchase(id)
	assert_eq(int(r["charged"]), base * (100 - pct) / 100, "the backend charges what the page showed")


# ================================================================== weapons: the host's entitlement, never the client's

func test_no_weapon_ships_and_the_test_item_is_behind_the_dev_switch() -> void:
	assert_eq(StoreCatalog.shelf("weapon"), [], "the weapons shelf is empty for players")
	assert_false(StoreCatalog.ids().has("store_weapon_test"))
	_give(1000)
	assert_eq(str(_b.purchase("store_weapon_test")["reason"]), "unknown", "it cannot be bought without the switch")
	StoreWallet.own(ProfileSave.profile, ["store_weapon_test"])   # even a profile that claims it
	assert_eq(StoreCatalog.crate_rows(_b.owned()), [], "adds nothing to a match")
	CrateManager.reset_match()
	assert_eq(CrateManager.pool().size(), CrateManager.here(CrateManager.cfg()["pool"], GameState.map_id).size())
	StoreCatalog.dev_override = 1
	assert_eq(StoreCatalog.shelf("weapon"), ["store_weapon_test"])


func test_the_host_owning_it_puts_the_weapon_in_the_crate_for_everyone() -> void:
	StoreCatalog.dev_override = 1
	var base: Array = CrateManager.here(CrateManager.cfg()["pool"], GameState.map_id)   # (T-624: what this map's crate may hold)
	CrateManager.reset_match()
	assert_eq(CrateManager.pool().size(), base.size(), "not owned: the plain pool")
	_give(1000)
	assert_true(bool(_b.purchase("store_weapon_test")["ok"]))
	CrateManager.reset_match()
	var pool: Array = CrateManager.pool()
	assert_eq(pool.size(), base.size() + 1, "the host owns it: one more row")
	var row: Dictionary = pool[pool.size() - 1]
	assert_eq(str(row["id"]), "luger_p08")
	assert_eq(str(row["tier"]), "C")
	assert_eq(CrateManager.here(CrateManager.cfg()["pool"], GameState.map_id).size(), base.size(), "crate.json's own table is not changed")
	# the weapon is the weapons.json row everyone already has: no new stats, the crate's usual price
	var before: String = JSON.stringify(GLData.table("weapons")["weapons"]["luger_p08"])
	var got: Dictionary = CrateManager.pick(pool, [], PackedStringArray(["C"]), 0, 0.999)
	assert_eq(str(got["id"]), "luger_p08", "the crate can roll it")
	assert_eq(JSON.stringify(GLData.table("weapons")["weapons"]["luger_p08"]), before)
	assert_eq(CrateManager.cost(), int(CrateManager.cfg()["cost"]))
	# Classic Rules: the plain crate
	GLSettings.values["classic_rules"] = true
	CrateManager.reset_match()
	assert_eq(CrateManager.pool().size(), base.size(), "Classic Rules turn store weapons off")
	GLSettings.values["classic_rules"] = false
	# a weapon the pool already has is never added twice
	assert_eq(StoreArmory.rows_for(["store_weapon_test"], base + [{"id": "luger_p08", "tier": "C", "weight": 3}]), [])


func test_a_client_cannot_bring_a_store_weapon_the_host_does_not_own() -> void:
	StoreCatalog.dev_override = 1
	var base: Array = CrateManager.here(CrateManager.cfg()["pool"], GameState.map_id)   # (T-624: what this map's crate may hold)
	# this peer is a client that owns the weapon: its own pool stays plain (the host rolls the crate)
	StoreWallet.own(ProfileSave.profile, ["store_weapon_test"])
	var mode: Variant = Net.mode
	Net.mode = Net.Mode.CLIENT
	CrateManager.reset_match()
	assert_eq(StoreArmory.host_rows(base), [], "a client adds nothing")
	assert_eq(CrateManager.pool().size(), base.size())
	Net.mode = mode
	# this peer is the host and does NOT own it; a client's kits and identity that claim it change nothing
	ProfileSave.profile = ProfileSave.new_profile()
	CrateManager.reset_match()
	var kits: Dictionary = Muster.sanitize_kits({"dutch": {"pistol": "m1911", "habits": [], "store_weapons": ["luger_p08"], "store": {"owned": ["store_weapon_test"]}}})
	assert_false((kits["dutch"] as Dictionary).has("store_weapons"), "the Loadout's check drops what it does not know")
	assert_false((kits["dutch"] as Dictionary).has("store"))
	var idn: Dictionary = PlayerIdentity.sanitize({"store": {"owned": ["store_weapon_test"]}, "store_weapons": ["luger_p08"]})
	assert_false(idn.has("store") or idn.has("store_weapons"), "the identity carries no store claim")
	assert_eq(StoreArmory.sanitize_client_claim(["luger_p08", "store_weapon_test"]), [], "a claim off the wire is worth nothing")
	assert_eq(CrateManager.pool().size(), base.size(), "the host's pool is its own profile's only")
	for e: Variant in CrateManager.pool():
		assert_ne(str(e["id"]), "luger_p08")
