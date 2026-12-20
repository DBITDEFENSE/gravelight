extends Node
## One continuous match, buying once from each of the two sites. Reset
## inventory between flavours, never modify the user's profile.
var failures := 0
var map: MapRoot
var machines: Array[PerkMachine] = []
var third: Array[PerkMachine] = []   # T-565: the harbour's own machines, a third site for the tonics it sells
const World := preload("res://gravelight/world/front_world.gd")

func _ready() -> void:
	ProfileSave.path = "user://_qa_cabinets.json"
	ProfileSave.profile = ProfileSave.new_profile()
	GLSettings.path = "user://_qa_cabinets.cfg"
	GLSettings.values["homage_bosses"] = false
	GameState.bot_count = 0
	Campaign.reset()
	run.call_deferred()

func check(ok: bool,label: String) -> void:
	if not ok:
		failures += 1
		print("[cabinets] FAIL ",label)

func run() -> void:
	map = (load("res://gravelight/maps/front_inn.tscn") as PackedScene).instantiate()
	map.auto_rounds = false
	get_tree().root.add_child(map)
	get_tree().current_scene = map
	GameState.god_mode = true
	for i in 45:
		await get_tree().physics_frame
	map.get_node("Gameplay/InnOpening").cancel()
	var p := map.player
	var costs := {}
	var dark := 0
	var purchases := 0
	var proxies := 0
	for n in get_tree().get_nodes_in_group(&"perk_machines"):
		if n is PerkMachine:
			if World.of(n) == "harbour":
				third.append(n)
			else:
				machines.append(n)
	check(machines.size()==30,"expected 30 physical machines, got %d"%machines.size())
	var pairs := {}
	for m in machines:
		var front := m._front
		check(front!=null,"joined art "+str(m.get_path()))
		if front==null:
			continue
		front.tick(1.0)
		for piece: MeshInstance3D in front.pieces:
			if piece.has_meta(PropShadows.BASE):
				var shadow := piece.get_node(NodePath(PropShadows.NAME)) as MeshInstance3D
				check(shadow.visible==front._cast and shadow.cast_shadow==GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY,"proxy shadow budget "+str(m.perk_id))
				proxies += 1
		check(front.levels.size()==3,"LODs "+str(m.perk_id))
		var part := WorldArt.part(m._cab,"Hatch")
		check(part!=null and m._cab_dispense_node!=null and m._cab_neon!=null and m._sign!=null,"moving parts "+str(m.perk_id))
		if not m.is_powered():
			dark += 1
			check(not m._light.visible and m._panel_mat.emission_energy_multiplier<=0.1 and not m.can_interact(p),"dead "+str(m.perk_id))
		front.set_level(2)
		check(front.level==2,"far "+str(m.perk_id))
		front.set_level(0)
		check(front.level==0 and WorldArt.part(m._cab,"Hatch")==part,"same pivots "+str(m.perk_id))
		if not pairs.has(m.perk_id):
			pairs[m.perk_id] = []
		pairs[m.perk_id].append(m)
	print("[cabinets] ",proxies," shadow proxies")
	check(dark>0 and pairs.size()==15,"powered classes and pair count")
	GameState.power_on = true
	GLBus.power_activated.emit()
	Economy.grant_raw(1,500000)
	for key in pairs:
		check(pairs[key].size()==2,"two sites for "+str(key))
		for m: PerkMachine in (pairs[key] as Array) + third.filter(func(t: PerkMachine) -> bool: return t.perk_id == key):
			var lid := WorldArt.part(m._cab,"Hatch")
			if not lid or not m._cab_dispense_node:
				continue
			var closed := lid.transform
			p.global_position = m.global_position-m.global_basis.z*1.6+Vector3.UP*0.05
			p.velocity = Vector3.ZERO
			p.look_at(m.global_position)
			m._front._next = 0
			for i in 4:
				await get_tree().physics_frame
			for piece: MeshInstance3D in m._front.pieces:
				if piece.has_meta(PropShadows.BASE):
					check((piece.get_node(NodePath(PropShadows.NAME)) as MeshInstance3D).visible,"near shadow restored "+str(key))
			check(m._light.visible and is_equal_approx(m._panel_mat.emission_energy_multiplier,float(m._front.cfg.backlight_energy)) and m.can_interact(p),"live "+str(m.get_path()))
			var before := Economy.get_scrip(1)
			var prior := m._front.stage
			m.interact(p)
			var price := before-Economy.get_scrip(1)
			check(price==PerkManager.price(key) and price>0,"price "+str(key))
			check(price==costs.get(key,price),"same price both sides "+str(key))
			costs[key] = price
			await get_tree().create_timer(0.25).timeout
			check(m._front.stage==prior+1 and not lid.transform.is_equal_approx(closed) and m._cab_dispense_node.visible,"real vend "+str(key))
			await get_tree().create_timer(float(GLData.table("perks").get("drink_seconds",1.2))).timeout
			check(lid.transform.is_equal_approx(closed) and not m._cab_dispense_node.visible and PerkManager.has_perk(1,key),"returned and granted "+str(key))
			if PerkManager.has_perk(1,key):
				purchases += 1
			PerkManager.remove(1,key)
	check(third.size()==7,"the harbour brings its seven machines, got %d"%third.size())
	for m in third:
		check(m._front!=null and pairs.has(m.perk_id),"a harbour machine sells a tonic the Inn sells too: "+str(m.perk_id))
	print("[cabinets] %d sites and %d at the harbour, %d dark, %d sales"%[machines.size(),third.size(),dark,purchases])
	print("RESULT smoke_front_cabinets ", "PASS" if failures==0 else "FAIL")
	get_tree().quit(failures)
