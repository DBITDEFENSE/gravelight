extends GutTest
const Book := preload("res://gravelight/progression/record_book.gd")
const Ledger := preload("res://gravelight/progression/stat_ledger.gd")
const History := preload("res://gravelight/progression/match_history.gd")
const QA := preload("res://gravelight/progression/test_profiles.gd")
const PATH := "user://_qa_u40_history_unit.json"


func test_v6_keeps_every_field_and_seeds_once() -> void:
	var p: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://gravelight/tests/fixtures/profile_v6.json"))
	var before := p.duplicate(true)
	p = ProfileSave.migrate(p)
	assert_eq(p.version,7)
	for key in before:
		if key != "version":
			assert_eq(JSON.stringify(p[key]),JSON.stringify(before[key]),key)
	assert_eq(p.record.kills.total,20279)
	assert_eq(p.gun_history.guns.ashlight.k,1019)
	p.record.extension = {"future":42}
	var snapshot := JSON.stringify(p)
	assert_eq(JSON.stringify(ProfileSave.migrate(p)),snapshot)
	p.record.time = "wrong"
	p = ProfileSave.migrate(p)
	assert_eq(p.record.time.map,{})
	assert_eq(p.record.extension.future,42)


func test_rejoin_and_reordered_rows_only_add_the_new_delta() -> void:
	var p := ProfileSave.new_profile()
	var latch := {"key":"a","pid":1,"date":"today","map":"map00_crossroads"}
	var a := {"mk":"a","pid":1,"s":80,"r":3,"k":7,"hs":3,"w":{"m1911":[7,3]},"e":{"ganger":7}}
	var b := a.duplicate(true)
	b.k = 9
	b.w.m1911[0] = 9
	b.e.ganger = 9
	for row in [a,b,a,b]:
		Book.commit(p,row,latch,Ledger.limits())
	assert_eq(p.record.matches,1)
	assert_eq(p.record.kills.total,9)
	assert_eq(p.record.rounds,3)
	assert_eq(p.gun_history.guns.m1911.k,9)
	assert_eq(p.record.kills.enemy.ganger,9)
	assert_eq(p.record.kills.head,3)


func test_limits_and_malformed_claims() -> void:
	var cfg := Ledger.limits()
	var row := Ledger.trim({"k":999999,"hs":999999,"s":30,"w":{"junk":[],"bad":"foo"},"e":false},cfg)
	assert_eq(row.k,int(cfg.per_minute.k))
	assert_eq(row.hs,row.k)
	assert_has(row.sus,"k")
	assert_eq(row.w,{})
	assert_eq(row.e,{})
	assert_lte(var_to_bytes(row).size(),int(cfg.row_max_bytes))


func test_history_is_local_newest_first_and_replaces_rejoins() -> void:
	assert_true(History.write_own(PATH,{"id":"a","k":1}))
	for i in 52:
		assert_true(History.write_own(PATH,{"id":str(i)}))
	assert_true(History.write_own(PATH,{"id":"50","k":9}))
	var rows := History.read(PATH)
	assert_eq(rows.size(),50)
	assert_eq(rows[0].id,"50")
	assert_eq(int(rows[0].k),9)
	assert_eq(rows[1].id,"51")
	assert_eq(rows[2].id,"49")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(History.path_for(PATH)))


func test_test_profile_paths_cannot_escape_user_data() -> void:
	for id in ["../live","","A","a b","x".repeat(33)]:
		assert_eq(QA.arg_profile(PackedStringArray(["--qa-profile="+id])),"")
	assert_eq(QA.arg_profile(PackedStringArray(["--qa-profile=run_12"])),"run_12")


func test_first_match_does_not_import_current_flat_totals() -> void:
	var p := ProfileSave.new_profile()
	p.stats.kills = 2
	p.stats.matches = 1
	Book.commit(p,{"mk":"first","pid":1,"s":20,"r":1,"k":2},{"key":"first","pid":1},Ledger.limits())
	assert_eq(p.record.kills.total,2)
	assert_eq(p.record.matches,1)
	var capped := Ledger.trim({"s":99999999,"r":999999,"k":99999999},Ledger.limits())
	assert_has(capped.sus,"s")
	assert_has(capped.sus,"r")
