extends RefCounted
const Ledger := preload("res://gravelight/progression/stat_ledger.gd")
const Blocks := preload("res://gravelight/progression/profile_blocks.gd")
const FIELDS := {"dn":"downs","rv":"revives","de":"deaths","do":"doors","pk":"perks","cr":"crate","cu":"crucible","bd":"boards"}
const SEED := ["matches","rounds","revives"]


static func seed_from_v6(p: Dictionary) -> void:
	Blocks.shape_all(p)
	var r: Dictionary = p.record
	if r.seeded:
		return
	var st: Dictionary = p.get("stats",{}) if p.get("stats") is Dictionary else {}
	for k in SEED:
		r[k] = maxi(r[k], Ledger.count(st.get(k)))
	r.kills.total = maxi(r.kills.total,Ledger.count(st.get("kills")))
	r.kills.head = maxi(r.kills.head,Ledger.count(st.get("headshots")))
	if p.get("weapon_kills") is Dictionary:
		for id in p.weapon_kills:
			var g := gun(p,str(id))
			g.k = maxi(g.k, Ledger.count(p.weapon_kills[id]))
	r.seeded = true


static func gun(p: Dictionary,id: String) -> Dictionary:
	var guns: Dictionary = p.gun_history.guns
	if not guns.get(id) is Dictionary:
		guns[id] = {}
	return preload("res://gravelight/progression/profile_blocks.gd")._shape(guns[id],
		{"k":0,"h":0,"bk":0,"m":0,"best_r":0,"first":"","last":"","maps":[],"bosses":[]})


static func add_time(p: Dictionary,latch: Dictionary,secs: float) -> void:
	if secs <= 0 or not is_finite(secs) or not latch.get("active",false) or not p.has("record"):
		return
	var t: Dictionary = p.record.time
	for dimension in ["map","char","crew"]:
		var id := str(latch.get("character" if dimension == "char" else dimension,""))
		if id != "":
			t[dimension][id] = float(t[dimension].get(id,0)) + secs
	if latch.get("classic",false):
		t.classic += secs


static func earlier(p: Dictionary,dim: String) -> float:
	var secs := float(p.get("playtime_seconds",0))
	for value in p.record.time.get(dim,{}).values():
		secs -= float(value)
	return maxf(0,secs)


static func commit(p: Dictionary,raw: Dictionary,latch: Dictionary,cfg: Dictionary) -> Dictionary:
	if raw.is_empty() or str(raw.get("mk","")) == "" or raw.get("mk") != latch.get("key") or raw.get("pid") != latch.get("pid"):
		return {"added":{},"suspect":["missing"]}
	seed_from_v6(p)
	var r: Dictionary = p.record
	var same: bool = r.base.key == raw.mk
	var base := Ledger.trim(r.base.row,cfg) if same else {}
	var row := Ledger.merge_max(Ledger.trim(raw,cfg),base)
	var added := Ledger.diff(row,base)
	r.base = {"key":row.mk,"row":row}
	if not same:
		r.matches += 1
	r.rounds += maxi(0, int(row.r)-maxi(int(base.get("r",0)),int(latch.get("round_from",1))-1))
	r.kills.total += added.k
	r.kills.head += added.hs
	r.kills.melee += added.ml
	r.kills.explosive += added.ex
	r.dmg.dealt += added.dd
	r.acc.hits += added.ht
	r.scrip.earned += added.se
	r.scrip.spent += added.ss
	for key in FIELDS:
		r[FIELDS[key]] += added[key]
	for id in added.e:
		r.kills.enemy[id] = Ledger.count(r.kills.enemy.get(id)) + int(added.e[id])
	for id in added.w:
		var g := gun(p,id)
		g.k += added.w[id][0]
		g.h += added.w[id][1]
		if added.w[id][0] > 0:
			if not base.get("w",{}).has(id):
				g.m += 1
			g.best_r = maxi(g.best_r,row.r)
			g.last = str(latch.date)
			if g.first == "":
				g.first = g.last
			if not g.maps.has(latch.map):
				g.maps.append(latch.map)
	for id in added.q:
		var q: Array = row.q[id]
		if q[3] != 0:
			continue
		var egg: Dictionary = r.eggs.get(id,{"steps":0,"done":0,"best_s":0})
		egg.steps += added.q[id][0]
		if added.q[id][1] > 0 and int(q[2]) >= int(cfg.egg_floor_s):
			egg.done += 1
			if egg.best_s <= 0 or egg.best_s > q[2]:
				egg.best_s = q[2]
		r.eggs[id] = egg
	return {"added":added,"suspect":row.sus}


static func commit_self(p: Dictionary,own: Dictionary,latch: Dictionary,cfg: Dictionary) -> void:
	var r: Dictionary = p.record
	var minutes := maxi(1,ceili(float(latch.get("seconds",0))/60.0))
	r.acc.shots += mini(Ledger.count(own.get("shots")), minutes*int(cfg.per_minute.shots))
	r.dmg.taken += mini(Ledger.count(own.get("taken")), minutes*int(cfg.per_minute.taken))
	r.challenges += mini(Ledger.count(own.get("challenges")),int(cfg.challenges_per_match))


static func note_run(p: Dictionary,latch: Dictionary,reached: int,seconds: int,ended: Dictionary) -> Array:
	var maps: Dictionary = p.best_runs.maps
	var group := "squad" if latch.crew == "squad" else "solo"
	var runs: Dictionary = maps.get(latch.map,{})
	if reached <= int(runs.get(group,{}).get("round",0)):
		return []
	var best := {"round":reached,"secs":seconds,"date":latch.date,"humans":latch.humans,
		"bots":latch.bots,"char":latch.character,"ended":ended,"classic":latch.classic}
	runs[group] = best
	maps[latch.map] = runs
	return [best]
