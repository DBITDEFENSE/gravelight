class_name SquadLineup
extends Control
## UPDATE 22 section 6 (T-303): the squad standing in the co-op lobby. Each player's survivor (PersonRig, in their
## outfit) holds their Loadout sidearm with their camo (WeaponModels.build, the camo from their identity), and their
## Player Card floats above them (a 2D overlay projected from the 3D head position). A player joining steps up
## (scale and rise), one leaving steps down; Ready raises the pistol to a two-handed carry and puts a tick on the
## card. Every slot has a fixed place by player number, so nobody jumps when someone else leaves.
## The stage is its own small 3D world, the same way MenuModelView is (T-267): a SubViewport with its own World3D,
## three lights, no shadows, no sky, so it costs nothing while the lobby room page is closed (the viewport only
## draws while visible) and looks the same on Forward+ and Compatibility. Numbers: data/gravelight/lobby.json
## "lineup". Everything a slot shows comes from Net (roster, kits, Net.identity, Net.label_name): rows_from_net().
## Outfits: section 5 fills `dresser` (Callable(rig: PersonRig, survivor: String, outfit_id: String)) with
## OutfitLook.dress_rig (T-302): each survivor wears their owner's outfit; the sidearm carries the owner's charm and
## kill tally too (WeaponCosmetics.dress from the identity). The card is PlayerCard's small size.

const BODY_BOX: Vector3 = Vector3(0.72, 1.86, 0.44)
const TICK_COLOR: Color = Color(0.55, 0.85, 0.35)

## Section 5's hook: dresses a built survivor in an outfit (null = default kits only).
static var dresser: Callable = OutfitLook.dress_rig   # T-302: section 5 fills it (the outfit's colourway)

const CARD_GAP_PX: float = 6.0   # the least gap between two cards over neighbouring heads

var cfg: Dictionary = {}
var viewport: SubViewport = null
var camera: Camera3D = null
var stage: Node3D = null
var overlay: Control = null
## pid -> {root, rig, gun, key, card_key, card, tick, ready, ready_k, survivor, height}
var slots: Dictionary = {}
var joins: int = 0          # tests: how many slots stepped in / out / changed ready, and how many models were built
var leaves: int = 0
var readies: int = 0
var builds: int = 0
var _t: float = 0.0
var _max_slots: int = 4


func _init() -> void:
	name = "SquadLineup"
	cfg = (GLData.table("lobby").get("lineup", {}) as Dictionary) if GLData.table("lobby").get("lineup", {}) is Dictionary else {}
	var view: Vector2i = Vector2i(_v2(cfg.get("view", [720, 430]), Vector2(720, 430)))
	custom_minimum_size = Vector2(view)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	focus_mode = Control.FOCUS_NONE
	clip_contents = true   # T-397: a card over a head never draws outside the stage (it sat on the page's rule)
	var svc: SubViewportContainer = SubViewportContainer.new()
	svc.name = "View"
	svc.stretch = true
	svc.set_anchors_preset(Control.PRESET_FULL_RECT)
	svc.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(svc)
	viewport = SubViewport.new()
	viewport.name = "Stage"
	viewport.own_world_3d = true
	viewport.world_3d = World3D.new()
	viewport.transparent_bg = true
	viewport.size = view
	viewport.msaa_3d = Viewport.MSAA_2X
	viewport.render_target_update_mode = SubViewport.UPDATE_WHEN_VISIBLE
	viewport.gui_disable_input = true
	viewport.positional_shadow_atlas_size = 0
	svc.add_child(viewport)
	var env: Environment = Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0, 0, 0, 0)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.7, 0.68, 0.74)
	env.ambient_light_energy = 0.9
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	var we: WorldEnvironment = WorldEnvironment.new()
	we.environment = env
	viewport.add_child(we)
	for row: Array in [[Vector3(-38, 30, 0), Color(1.0, 0.93, 0.8), 2.0], [Vector3(-12, -58, 0), Color(0.62, 0.7, 0.95), 0.9],
			[Vector3(-22, 168, 0), Color(0.8, 0.66, 1.0), 1.2]]:
		var l: DirectionalLight3D = DirectionalLight3D.new()
		l.rotation_degrees = row[0]
		l.light_color = row[1]
		l.light_energy = row[2]
		l.shadow_enabled = false
		viewport.add_child(l)
	camera = Camera3D.new()
	camera.fov = float(cfg.get("fov", 30.0))
	camera.near = 0.05
	camera.far = 40.0
	camera.current = true
	viewport.add_child(camera)
	camera.position = _v3(cfg.get("camera", [0.0, 1.3, 5.4]), Vector3(0.0, 1.3, 5.4))
	camera.look_at_from_position(camera.position, _v3(cfg.get("look", [0.0, 1.05, 0.0]), Vector3(0.0, 1.05, 0.0)), Vector3.UP)
	stage = Node3D.new()
	stage.name = "Squad"
	viewport.add_child(stage)
	overlay = Control.new()
	overlay.name = "Cards"
	overlay.set_anchors_preset(Control.PRESET_FULL_RECT)
	overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(overlay)
	resized.connect(_fit_camera)
	_fit_camera()


## T-397: all four places stay in frame whatever shape the panel has. The stage was drawn for `view` (720 x 430) with a
## fixed vertical field of view; the lobby gives it a panel taller than that, and the outer two survivors were cut by
## its edges. A panel narrower than the design keeps the design's width in view (more floor and sky instead); a
## wider one keeps its height, as before.
func _fit_camera() -> void:
	if camera == null:
		return
	var view: Vector2 = _v2(cfg.get("view", [720, 430]), Vector2(720, 430))
	var design: float = view.x / maxf(1.0, view.y)
	var fov_v: float = float(cfg.get("fov", 30.0))
	if size.y > 0.0 and size.x / size.y < design:
		camera.keep_aspect = Camera3D.KEEP_WIDTH
		camera.fov = rad_to_deg(2.0 * atan(tan(deg_to_rad(fov_v) * 0.5) * design))
	else:
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		camera.fov = fov_v


static func _v2(v: Variant, fallback: Vector2) -> Vector2:
	return Vector2(float(v[0]), float(v[1])) if v is Array and (v as Array).size() >= 2 else fallback


static func _v3(v: Variant, fallback: Vector3) -> Vector3:
	return Vector3(float(v[0]), float(v[1]), float(v[2])) if v is Array and (v as Array).size() >= 3 else fallback


# ================================================================== what each slot shows (pure / Net reads)

## The outfit a player's identity has on for `survivor` ("default" when none).
static func outfit_of(identity: Dictionary, survivor: String) -> String:
	var o: Variant = identity.get("outfits", {})
	return str((o as Dictionary).get(survivor, "default")) if o is Dictionary else "default"


## The camo a player's identity shows on `weapon_id` ("" = none).
static func camo_of(identity: Dictionary, weapon_id: String) -> String:
	var w: Variant = identity.get("weapons", {})
	if not (w is Dictionary) or not ((w as Dictionary).get(weapon_id, null) is Dictionary):
		return ""
	return str(((w as Dictionary)[weapon_id] as Dictionary).get("camo", ""))


## One row per roster player: {pid, survivor, outfit, pistol, camo, ready, name, identity, bot}. Your own pistol is
## the profile's (fresh); everyone else's comes from the kits they sent (T-079), their camo from Net.identity.
static func rows_from_net() -> Array:
	var out: Array = []
	for pid: int in Net.player_ids():
		var r: Dictionary = Net.roster[pid]
		var sv: String = String(Net.character_of(pid))
		var ident: Dictionary = Net.identity(pid)
		var pistol: String = Muster.default_pistol()
		if pid == Net.local_player_id():
			pistol = str(Muster.loadout_for(sv, ProfileSave.profile).get("pistol", pistol))
		else:
			var kits: Variant = r.get("kits", {})
			if kits is Dictionary and (kits as Dictionary).get(sv, null) is Dictionary:
				pistol = str(((kits as Dictionary)[sv] as Dictionary).get("pistol", pistol))
		out.append({"pid": pid, "survivor": sv, "outfit": outfit_of(ident, sv), "pistol": pistol, "camo": camo_of(ident, pistol),
			"ready": bool(r.get("ready", false)) or bool(r.get("bot", false)), "name": Net.label_name(pid), "identity": ident,
			"bot": bool(r.get("bot", false))})
	return out


## The x of player `pid`'s place among `n` slots (fixed by number: P1 on the left).
static func slot_x(pid: int, n: int, spacing: float) -> float:
	return (float(pid) - (float(maxi(1, n)) + 1.0) * 0.5) * spacing


## The Player Card above a survivor: PlayerCard's small card (section 2, cached), the same one the lobby rows show.
## null only if it couldn't be made (the slot then draws a plain card: name, rank, squad tag from the identity).
static func card_texture(identity: Dictionary, display_name: String) -> Texture2D:
	return PlayerCard.texture(identity, display_name, PlayerCard.Size.SMALL)


## The plain card's text when no card texture could be made: "[TAG] Name" and "Rank 37  ·  Prestige 2".
static func plain_card_lines(identity: Dictionary, display_name: String) -> PackedStringArray:
	var tag: String = str(identity.get("tag", ""))
	var top: String = ("[%s] " % tag if tag != "" else "") + display_name
	var rank: String = "Rank %d" % int(identity.get("rank", 1))
	if int(identity.get("prestige", 0)) > 0:
		rank += "  ·  Prestige %d" % int(identity.get("prestige", 0))
	return PackedStringArray([top, rank])


# ================================================================== sync

## Brings the stage in line with `rows` (rows_from_net()): joins step in, leavers step out, a changed survivor /
## outfit / pistol / camo swaps the model, a changed card redraws, a Ready change raises or lowers the pistol.
func sync(rows: Array, max_slots: int = 4) -> void:
	_max_slots = maxi(1, max_slots)
	var seen: Dictionary = {}
	for v: Variant in rows:
		if not (v is Dictionary):
			continue
		var row: Dictionary = v
		var pid: int = int(row.get("pid", 0))
		seen[pid] = true
		var key: String = "%s|%s|%s|%s" % [row.get("survivor", ""), row.get("outfit", ""), row.get("pistol", ""), row.get("camo", "")]
		key += "|" + _cos_key(row)   # T-302: a new charm or ink on the sidearm redraws it
		if not slots.has(pid) or bool((slots[pid] as Dictionary).get("leaving", false)):
			if slots.has(pid):
				_free_slot(pid)
			_add_slot(pid, row, key)
		elif str((slots[pid] as Dictionary)["key"]) != key:
			_rebuild_model(pid, row, key)
		_update_card(pid, row)
		_set_ready(pid, bool(row.get("ready", false)))
	for pid2: Variant in slots.keys():
		if not seen.has(int(pid2)) and not bool((slots[pid2] as Dictionary).get("leaving", false)):
			_remove_slot(int(pid2))
	_place_all()


## T-302: the sidearm's charm and ink from the row's identity ("" when none).
static func _cos_key(row: Dictionary) -> String:
	var ident: Variant = row.get("identity", {})
	var weps: Variant = (ident as Dictionary).get("weapons", {}) if ident is Dictionary else {}
	var e: Variant = (weps as Dictionary).get(str(row.get("pistol", "m1911")), {}) if weps is Dictionary else {}
	if not (e is Dictionary):
		return ""
	return "%s/%s/%d" % [(e as Dictionary).get("charm", ""), (e as Dictionary).get("stamp", ""), WeaponCosmetics.tally_marks(int((e as Dictionary).get("tally", 0)), true)]


func _spacing() -> float:
	return float(cfg.get("spacing", 0.95))


func _place_all() -> void:
	for pid: Variant in slots.keys():
		var s: Dictionary = slots[pid]
		var root: Node3D = s["root"]
		var x: float = slot_x(int(pid), _max_slots, _spacing())
		root.position.x = x
		root.rotation.y = PI - deg_to_rad(float(cfg.get("turn_in_deg", 9.0))) * signf(x) * minf(1.0, absf(x))


func _add_slot(pid: int, row: Dictionary, key: String) -> void:
	var root: Node3D = Node3D.new()
	root.name = "P%d" % pid
	stage.add_child(root)
	var s: Dictionary = {"root": root, "rig": null, "gun": null, "key": "", "card_key": "", "card": null, "tick": null,
		"ready": false, "ready_k": 0.0, "survivor": "", "height": BODY_BOX.y, "leaving": false, "phase": float(pid) * 1.37}
	slots[pid] = s
	_rebuild_model(pid, row, key)
	var card: Control = Control.new()
	card.name = "Card%d" % pid
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	overlay.add_child(card)
	s["card"] = card
	var tick: TickMark = TickMark.new()
	tick.name = "Tick"
	tick.visible = false
	card.add_child(tick)
	s["tick"] = tick
	joins += 1
	var dur: float = float(cfg.get("join_s", 0.32))
	if MenuMotion.reduced() or not is_inside_tree():
		root.scale = Vector3.ONE
		return
	root.scale = Vector3.ONE * 0.01
	root.position.y = -0.25
	card.modulate.a = 0.0
	var tw: Tween = create_tween()
	tw.tween_property(root, "scale", Vector3.ONE, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(root, "position:y", 0.0, dur).set_ease(Tween.EASE_OUT)
	tw.parallel().tween_property(card, "modulate:a", 1.0, dur)


func _remove_slot(pid: int) -> void:
	var s: Dictionary = slots[pid]
	s["leaving"] = true
	leaves += 1
	var dur: float = float(cfg.get("leave_s", 0.22))
	if MenuMotion.reduced() or not is_inside_tree():
		_free_slot(pid)
		return
	var tw: Tween = create_tween()
	tw.tween_property(s["root"] as Node3D, "scale", Vector3.ONE * 0.01, dur).set_ease(Tween.EASE_IN)
	tw.parallel().tween_property(s["card"] as Control, "modulate:a", 0.0, dur)
	tw.tween_callback(func() -> void:
		if slots.has(pid) and bool((slots[pid] as Dictionary).get("leaving", false)) and slots[pid] == s:
			_free_slot(pid))


func _free_slot(pid: int) -> void:
	var s: Dictionary = slots.get(pid, {})
	slots.erase(pid)
	for k: String in ["root", "card"]:
		var n: Variant = s.get(k, null)
		if n is Node and is_instance_valid(n):
			(n as Node).queue_free()


## (Re)builds the survivor and their sidearm for a slot.
func _rebuild_model(pid: int, row: Dictionary, key: String) -> void:
	var s: Dictionary = slots[pid]
	var root: Node3D = s["root"]
	for ch: Node in root.get_children():
		ch.queue_free()
	builds += 1
	s["key"] = key
	var sv: String = str(row.get("survivor", "dutch"))
	s["survivor"] = sv
	var rig: PersonRig = PersonRig.new()
	if rig.setup(sv):
		root.add_child(rig)
		s["rig"] = rig
		s["height"] = BODY_BOX.y * rig.scale_k
		if dresser.is_valid():
			dresser.call(rig, sv, str(row.get("outfit", "default")))
	else:
		rig.free()
		s["rig"] = null
		var body: MeshInstance3D = MeshInstance3D.new()   # no built body for this survivor: a plain stand-in
		var cap: CapsuleMesh = CapsuleMesh.new()
		cap.radius = 0.24
		cap.height = 1.75
		body.mesh = cap
		body.position.y = 0.875
		root.add_child(body)
	var gun: Node3D = null
	var w: WeaponInstance = WeaponInstance.create(StringName(str(row.get("pistol", "m1911"))))
	if w != null:
		gun = WeaponModels.build(w.base_id(), false, StringName(str(row.get("camo", ""))))
		var ident: Variant = row.get("identity", {})
		var weps: Variant = (ident as Dictionary).get("weapons", {}) if ident is Dictionary else {}
		var ent: Variant = (weps as Dictionary).get(String(w.base_id()), {}) if weps is Dictionary else {}
		if ent is Dictionary:
			WeaponCosmetics.dress(gun, w.base_id(), ent as Dictionary)   # T-302: the owner's charm and tally
	if gun != null:
		for n: Node in gun.find_children("*", "Light3D", true, false):
			(n as Light3D).visible = false
		var kf: Node3D = gun.get_node_or_null("KitFlash") as Node3D
		if kf != null:
			kf.hide()
		gun.name = "Sidearm"
		root.add_child(gun)
	s["gun"] = gun
	_pose(s, _t)


func _update_card(pid: int, row: Dictionary) -> void:
	var s: Dictionary = slots[pid]
	var ident: Dictionary = row.get("identity", {}) if row.get("identity", {}) is Dictionary else {}
	var nm: String = str(row.get("name", ""))
	var ck: String = "%s|%d" % [nm, hash(ident)]
	if str(s["card_key"]) == ck:
		return
	s["card_key"] = ck
	var card: Control = s["card"]
	for ch: Node in card.get_children():
		if ch != s["tick"]:
			ch.queue_free()
	var px: Vector2 = _v2(cfg.get("card_px", [176, 66]), Vector2(176, 66))
	card.size = px
	var tex: Texture2D = card_texture(ident, nm)
	if tex != null:
		var tr: TextureRect = TextureRect.new()
		tr.name = "PlayerCard"
		tr.texture = tex
		tr.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		tr.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		tr.size = px
		tr.mouse_filter = Control.MOUSE_FILTER_IGNORE
		card.add_child(tr)
	else:
		var p: PanelContainer = PanelContainer.new()
		p.name = "PlainCard"
		var sb: StyleBoxFlat = MenuKit.paper_box(0.92)
		sb.set_content_margin_all(6)
		p.add_theme_stylebox_override("panel", sb)
		p.size = px
		p.custom_minimum_size = px
		p.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var vb: VBoxContainer = VBoxContainer.new()
		vb.add_theme_constant_override("separation", 0)
		p.add_child(vb)
		var lines: PackedStringArray = plain_card_lines(ident, nm)
		for i: int in lines.size():
			var l: Label = Label.new()
			l.text = lines[i]
			l.clip_text = true
			l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
			l.add_theme_font_override("font", MenuKit.type_font())
			l.add_theme_font_size_override("font_size", 18 if i == 0 else 15)
			l.add_theme_color_override("font_color", Color(0.2, 0.13, 0.09) if i == 0 else Color(0.45, 0.12, 0.1))
			vb.add_child(l)
		card.add_child(p)
	var tick: Control = s["tick"]
	card.move_child(tick, card.get_child_count() - 1)
	tick.position = Vector2(px.x - 22.0, -8.0)


func _set_ready(pid: int, on: bool) -> void:
	var s: Dictionary = slots[pid]
	if bool(s["ready"]) == on:
		return
	s["ready"] = on
	readies += 1
	var tick: TickMark = s["tick"]
	tick.visible = on
	var dur: float = float(cfg.get("ready_s", 0.25))
	if MenuMotion.reduced() or not is_inside_tree():
		s["ready_k"] = 1.0 if on else 0.0
		tick.scale = Vector2.ONE
		return
	var tw: Tween = create_tween()
	var set_k: Callable = func(k: float) -> void:
		if slots.has(pid):
			(slots[pid] as Dictionary)["ready_k"] = k
	tw.tween_method(set_k, float(s["ready_k"]), 1.0 if on else 0.0, dur).set_ease(Tween.EASE_OUT)
	if on:
		tick.pivot_offset = tick.size * 0.5
		tick.scale = Vector2.ONE * 0.2
		tw.parallel().tween_property(tick, "scale", Vector2.ONE, dur).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


# ================================================================== per frame

func _process(delta: float) -> void:
	if not is_visible_in_tree():
		return
	_t += delta
	# T-397: the cards are wider than the gap between two survivors: every second one sits a card higher
	var k: float = size.x / float(viewport.size.x) if viewport.size.x > 0 else 1.0
	var pitch: float = absf(camera.unproject_position(Vector3(_spacing(), 1.0, 0.0)).x - camera.unproject_position(Vector3(0.0, 1.0, 0.0)).x) * k
	for pid: Variant in slots.keys():
		var s: Dictionary = slots[pid]
		_pose(s, _t)
		var card: Control = (s.get("card", null) if is_instance_valid(s.get("card", null)) else null) as Control
		var tight: bool = card != null and is_instance_valid(card) and pitch < card.size.x + CARD_GAP_PX
		_place_card(s, card.size.y + float(MenuKit.menu("card_lift", 16)) if tight and int(pid) % 2 == 0 else 0.0)


## Standing at ease with the pistol held low (ready_k 0) or raised two-handed (ready_k 1).
func _pose(s: Dictionary, t: float) -> void:
	var k: float = float(s.get("ready_k", 0.0))
	var ph: float = float(s.get("phase", 0.0))
	var reduced: bool = MenuMotion.reduced()
	var tt: float = 0.0 if reduced else t + ph
	var hand_low: Vector3 = Vector3(0.21, 0.84, -0.14)
	var hand_up: Vector3 = Vector3(0.1, 1.16, -0.34)
	var hand: Vector3 = hand_low.lerp(hand_up, k)
	var gun: Node3D = (s.get("gun", null) if is_instance_valid(s.get("gun", null)) else null) as Node3D
	if gun != null and is_instance_valid(gun):
		gun.position = hand + Vector3(0.0, 0.02, -0.04)
		gun.rotation = Vector3(lerpf(-1.05, -0.12, k), 0.0, 0.0)   # muzzle toward the floor, then forward
	var rig: PersonRig = (s.get("rig", null) if is_instance_valid(s.get("rig", null)) else null) as PersonRig
	if rig == null or not is_instance_valid(rig):
		return
	var breathe: float = sin(tt * 1.7) * 0.006
	var chest: Basis = Basis.from_euler(Vector3(0.03 - 0.05 * k, sin(tt * 0.21) * 0.04 * (1.0 - k), 0.0))
	var head: Basis = Basis.from_euler(Vector3(-0.04 + 0.04 * k, sin(tt * 0.33) * 0.15 * (1.0 - k), 0.0))
	var left: Variant = null if k < 0.35 else Vector3(0.02, 1.13, -0.31).lerp(hand_up + Vector3(-0.06, -0.02, 0.02), k)
	rig.drive({"hips": Vector3(0.0, 0.95 + breathe, 0.0), "chest": chest, "head": head,
		"legs": [[0.04, -0.06], [-0.05 - 0.04 * k, -0.1]], "hands": [left, hand],
		"poles": [Vector3(-0.6, -1.0, 0.3), Vector3(0.7, -0.6, 0.2)], "plant": true})


func _tallest() -> float:
	var h: float = 0.0
	for pid: Variant in slots.keys():
		h = maxf(h, float((slots[pid] as Dictionary).get("height", BODY_BOX.y)))
	return h if h > 0.0 else BODY_BOX.y


## The card over the survivor's head, wherever the camera puts it.
func _place_card(s: Dictionary, lift_px: float = 0.0) -> void:
	var card: Control = (s.get("card", null) if is_instance_valid(s.get("card", null)) else null) as Control
	var root: Node3D = s.get("root", null) as Node3D
	if card == null or root == null or not is_instance_valid(card) or not root.is_inside_tree() or camera == null:
		return
	# T-397: every card at one height over the tallest survivor (each at its own head put the short ones' cards across
	# their neighbours'), every second one a row higher when they are wider than the gap between two places
	var head: Vector3 = root.global_transform * Vector3(0.0, _tallest() + float(cfg.get("card_above_m", 0.42)), 0.0)
	if camera.is_position_behind(head):
		return
	var p: Vector2 = camera.unproject_position(head)
	var k: Vector2 = size / Vector2(viewport.size) if viewport.size.x > 0 and viewport.size.y > 0 else Vector2.ONE
	card.position = p * k - Vector2(card.size.x * 0.5, card.size.y + lift_px)


## The small tick on a ready player's card (drawn, so no font needs the glyph).
class TickMark extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(26, 26)
		size = Vector2(26, 26)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		draw_circle(Vector2(13, 13), 12.0, Color(0.08, 0.07, 0.06, 0.9))
		draw_polyline(PackedVector2Array([Vector2(6.5, 13.5), Vector2(11, 18), Vector2(19.5, 8)]), SquadLineup.TICK_COLOR, 3.0, true)
