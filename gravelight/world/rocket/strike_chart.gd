extends CanvasLayer
## Click a position on the actual Crossroads minimap, or use named stops.
## The map is live in co-op. Selecting the inn requires a second, explicit press.
## T-568: on the joined map the chart opens on the whole front and has a tab per district, and every point of them is
## a live target: the rocket lands there this match (front_places(), on_front()).
const World := preload("res://gravelight/world/front_world.gd")
const HOME := &"map00_crossroads"
const MAPS := [HOME,&"map01_kaltenbrunn",&"map02_totenhafen"]
const FRONT := &"one_front"   # the joined map's whole sheet: a tab of the chart, never a level a rocket is sent to
const INN := Rect2(0,0,24,16)
const STOPS := {
	"INN": Vector2(12,8), "CHURCH": Vector2(15,-46), "YARD": Vector2(12,41),
	"AIRFIELD": Vector2(-91,40), "RUNWAY": Vector2(-216,66), "CLEARING": Vector2(105,42)
}
const LANDMARKS := {
	HOME: STOPS,
	&"map01_kaltenbrunn": {"MINEHEAD":Vector2(20,16),"RAIL YARD":Vector2(50,31),"BARRACKS":Vector2(12,39),"ADMIN":Vector2(-8,20)},
	&"map02_totenhafen": {"QUAY":Vector2(16,15),"CANNERY":Vector2(-15,15),"WORKSHOP":Vector2(47,15),"PEN HALL":Vector2(-8,58)}
}
const CREAM := Color("f2e2b7")
const RED := Color("ff8268")
var console: Node
var md: MapData
var sheet: TextureRect
var cursor: Label
var line: Label
var confirm: Button
var point := Vector2.INF
var armed := false
var mode: Input.MouseMode
var root: ColorRect
var frame: PanelContainer
var card: VBoxContainer
var instructions: Label
var landmarks: HBoxContainer
var target := HOME
var tabs: HBoxContainer
var origin := Vector2.ZERO   # where the shown sheet stands in the world (a district's own sheet is in its own metres)
var places: Array[Dictionary] = []   # One Front: {id, label, data, origin, stops} per tab, the whole sheet first


func _ready() -> void:
	layer = 48
	mode = Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	GameState.input_blocked = true
	md = MapData.for_map(HOME)
	if console != null and console.map.one_front:
		places = front_places(console.map)
	root = ColorRect.new()
	root.color = Color(0.012,0.019,0.024,0.82)
	add_child(root)
	root.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var center := CenterContainer.new()
	root.add_child(center)
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	frame = PanelContainer.new()
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color("152222")
	bg.border_color = Color("927844")
	bg.set_border_width_all(2)
	bg.set_content_margin_all(17)
	frame.add_theme_stylebox_override("panel",bg)
	center.add_child(frame)
	card = VBoxContainer.new()
	card.add_theme_constant_override("separation",9)
	frame.add_child(card)
	var title := _label("CROSSROADS    /    LAUNCH CONTROL",24)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	if not places.is_empty():
		tabs = HBoxContainer.new()
		card.add_child(tabs)
		for row: Dictionary in places:
			_button(tabs,str(row.label),switch_map.bind(row.id))
	elif Campaign.active:
		tabs = HBoxContainer.new()
		card.add_child(tabs)
		for id: StringName in MAPS:
			_button(tabs,Campaign.display_name(id).to_upper(),switch_map.bind(id))
	instructions = _label("",15)
	sheet = TextureRect.new()
	sheet.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	sheet.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	sheet.stretch_mode = TextureRect.STRETCH_SCALE
	sheet.mouse_default_cursor_shape = Control.CURSOR_CROSS
	sheet.gui_input.connect(_map_input)
	sheet.resized.connect(_cursor)
	card.add_child(sheet)
	cursor = Label.new()
	cursor.text = "⊕"
	cursor.add_theme_font_size_override("font_size",32)
	cursor.add_theme_color_override("font_color",RED)
	cursor.add_theme_color_override("font_outline_color",Color.BLACK)
	cursor.add_theme_constant_override("outline_size",7)
	cursor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	cursor.hide()
	sheet.add_child(cursor)
	landmarks = HBoxContainer.new()
	card.add_child(landmarks)
	line = _label("No destination selected",17)
	var commands := HBoxContainer.new()
	card.add_child(commands)
	_button(commands,"CLOSE    [ESC]",close)
	confirm = _button(commands,"LAUNCH",_confirm)
	confirm.disabled = true
	get_viewport().size_changed.connect(_layout)
	switch_map(HOME if places.is_empty() else StringName(places[0].id))
	(landmarks.get_child(0) as Button).grab_focus()


func switch_map(id: StringName) -> void:
	var choices: Dictionary
	if places.is_empty():
		if not MAPS.has(id) or (id!=HOME and not Campaign.active):
			return
		var data := MapData.for_map(id)
		if data==null:
			return
		md = data
		target = id
		choices = LANDMARKS[target]
		if tabs!=null:
			for i in MAPS.size():
				tabs.get_child(i).disabled = MAPS[i]==target
		instructions.text = "Select a point or a landmark. The match continues while you choose." if target==HOME else "Choose a point in "+Campaign.display_name(target)+". The last impact will be marked when you arrive."
	else:
		var row := tab(id)
		if row.is_empty():
			return
		md = row.data
		target = id
		origin = row.origin
		choices = row.stops
		for i in places.size():
			tabs.get_child(i).disabled = places[i].id==target
		instructions.text = "Select a point or a landmark in any district. The rocket lands there this match, and the match continues while you choose."
	sheet.texture = md.floor_texture(md.floor_at(Vector3(12,0,8)))
	for old in landmarks.get_children():
		landmarks.remove_child(old)
		old.queue_free()
	for key: String in choices:
		_button(landmarks,key,select.bind(choices[key]))
	point = Vector2.INF
	cursor.hide()
	armed = false
	confirm.text = "LAUNCH"
	confirm.disabled = true
	line.text = "No destination selected"
	line.modulate = CREAM
	_layout()


func _layout() -> void:
	var viewport := get_viewport().get_visible_rect().size
	var height := maxf(100,viewport.y-(320 if tabs!=null else 256))
	var width := minf(1120,minf(viewport.x*0.91,height*md.world_rect.size.aspect()))
	sheet.custom_minimum_size = Vector2(width,width/md.world_rect.size.aspect())
	frame.reset_size()


func _label(words: String,px: int) -> Label:
	var l := Label.new()
	l.text = words
	l.add_theme_font_size_override("font_size",px)
	l.add_theme_color_override("font_color",CREAM)
	card.add_child(l)
	return l


func _button(row: HBoxContainer, words: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = words
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.custom_minimum_size.y = 38
	button.pressed.connect(action)
	row.add_child(button)
	return button


func _map_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_LEFT:
		var world := md.uv_to_world(event.position/sheet.size)
		select(Vector2(world.x,world.z))
		get_viewport().set_input_as_handled()


func _cursor() -> void:
	if not point.is_finite() or cursor==null:
		return
	cursor.show()
	cursor.reset_size()
	cursor.position = md.world_to_uv(Vector3(point.x,0,point.y))*sheet.size-cursor.size*0.5


## The floor textures include large transparent margins between playable areas.
## Validate the same zones on the menu and the host, including campaign maps.
static func on_chart(data: MapData, at: Vector2) -> bool:
	return data != null and at.is_finite() and data.world_rect.has_point(at) and not data.zone_at(Vector3(at.x, 0.35, at.y)).is_empty()


static func _routes() -> GDScript:
	return load("res://gravelight/world/rocket/strike_routes.gd")   # (it preloads this chart: asked for when needed)


## What stands over a point of the chart: the first solid thing a falling rocket meets, down to the slab level a
## blast does not reach under. Empty over open water and outside the built world.
static func column(root: Node3D, at: Vector2) -> Dictionary:
	var cfg: Dictionary = _routes().config().front
	var ground := Vector3(at.x, 0.0, at.y)
	var ray := PhysicsRayQueryParameters3D.create(ground + Vector3.UP * float(cfg.probe_top_m),
		ground + Vector3.UP * float(cfg.probe_floor_m), 1)
	return root.get_world_3d().direct_space_state.intersect_ray(ray)


## T-568: One Front. A point of the world (metres) is a target when it lies in a charted area of any district, or
## over solid ground between them: a road, the railway, open country. Open water and the sheet's margin are not.
## The chart and the host ask the same question.
static func on_front(root: Node3D, at: Vector2) -> bool:
	var state := MapState.current()
	if state == null or not at.is_finite() or not state.data.world_rect.has_point(at):
		return false
	if not state.data.zone_at(Vector3(at.x, 0.35, at.y)).is_empty():
		return true
	return not column(root, at).is_empty()


## T-568: the joined map's tabs. The whole sheet with its own named stops (strike_routes.json "front") comes first,
## then the sheet of each district that stands in this world, moved to where it stands.
static func front_places(map: Node) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	var cfg: Dictionary = _routes().config().front
	var state := MapState.current()
	if state != null:
		var stops := {}
		for item: Array in cfg.landmarks:
			stops[str(item[0])] = Vector2(item[1][0], item[1][1])
		out.append({"id": FRONT, "label": str(cfg.label), "data": state.data, "origin": Vector2.ZERO, "stops": stops})
	for row: Dictionary in World.rows(map.links):
		var id := StringName(str(row.place))
		var data := MapData.for_map(id)
		if data == null or not LANDMARKS.has(id) or (int(row.region) != 0 and not map.districts.has(str(row.id))):
			continue
		var at: Vector3 = row.origin
		out.append({"id": id, "label": str(row.get("name", id)).to_upper(), "data": data,
			"origin": Vector2(at.x, at.z), "stops": LANDMARKS[id]})
	return out


func tab(id: StringName) -> Dictionary:
	for row: Dictionary in places:
		if row.id == id:
			return row
	return {}


## The chosen point in world metres (a district's own sheet is in its own).
func world_point() -> Vector2:
	return point + origin


func select(at: Vector2) -> void:
	point = at
	armed = false
	_cursor()
	var joined := not places.is_empty()
	var ruin: bool = (target==HOME or joined) and INN.has_point(world_point()) and not console.destroyed
	var label := md.zone_label_at(Vector3(at.x,0.35,at.y))
	var named := "Open ground" if label.is_empty() else label
	if joined:
		var where: Dictionary = _routes().place(console.map, Vector3(world_point().x, 0, world_point().y))
		named = str(where.name) + ("" if label.is_empty() and where.id == &"" else "    /    " + named)
	line.text = "INN    /    Permanent collapse this match. Opens bomber evacuation in Hangar 02." if ruin else "Selected    /    "+named
	line.modulate = RED if ruin else CREAM
	confirm.text = "LAUNCH"
	confirm.disabled = not (on_front(console.map, world_point()) if joined else on_chart(md, point))
	if confirm.disabled:
		line.text = "Nothing to hit there. Choose a district, a road or the railway." if joined else "Outside the playable area. Choose a marked area on the map."
		line.modulate = RED


func _confirm() -> void:
	if confirm.disabled:
		return
	var joined := not places.is_empty()
	if (target==HOME or joined) and INN.has_point(world_point()) and not console.destroyed and not armed:
		armed = true
		confirm.text = "CONFIRM   /   DESTROY INN"
		return
	console.submit(world_point(),HOME if joined else target)
	close()


func _input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") or (event is InputEventMouseButton and event.pressed and event.button_index==MOUSE_BUTTON_RIGHT):
		get_viewport().set_input_as_handled()
		close()


func _process(_delta: float) -> void:
	if GameState.phase!=GameState.Phase.PLAYING or not console.can_interact(console.map.player):
		close()


func close() -> void:
	if is_queued_for_deletion():
		return
	queue_free()
	_release()


func _exit_tree() -> void:
	_release()


func _release() -> void:
	if console!=null and console.chart==self:
		console.chart = null
		if GameState.phase==GameState.Phase.PLAYING and not console.bomber.departing:
			GameState.input_blocked = false
			Input.mouse_mode = mode
