class_name ComicPagePickup
extends Interactable
## A page of the map's loading comic, where a round left it (ComicPages, T-582): the page's own picture on a sheet
## that hangs at chest height, turned to whoever looks, under a thin shaft of violet light (the glint the banner
## tells the player to look for). Taking it files it in the profile; the next loading card of the map shows it. Personal, like Intel:
## each peer finds its own.

const SHEET_Y: float = 1.05

## T-638: kept for the whole run. The engine drops a material's shader with the last material that uses it and makes it
## again for the next: 55 ms in the tick that puts a page down.
static var _paper: StandardMaterial3D = null
static var _glow: StandardMaterial3D = null

var comic_key: String = ""
var page: int = 0
var total: int = 0
var _taken: bool = false
var _sheet: Node3D = null
var _mat: StandardMaterial3D = null
var _art: String = ""
var _t: float = 0.0


func _ready() -> void:
	interact_size = Vector3(1.1, 1.7, 1.1)
	interact_offset = Vector3(0, 0.85, 0)
	super._ready()


func build_greybox() -> void:
	_sheet = Node3D.new()
	_sheet.name = "Sheet"
	_sheet.position = Vector3(0, SHEET_Y, 0)
	add_child(_sheet)
	var quad: QuadMesh = QuadMesh.new()
	quad.size = Vector2(0.96, 0.54)
	# (unshaded and turned to whoever looks: the picture reads the same in a dark pen and on a lit quay)
	if _paper == null:
		_paper = StandardMaterial3D.new()
		_paper.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_paper.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_paper.cull_mode = BaseMaterial3D.CULL_DISABLED
	_mat = _paper   # (one page lies about at a time: no copy, which cost 26 ms)
	_mat.albedo_color = Color(0.5, 0.47, 0.43)
	_mat.albedo_texture = null
	var mi: MeshInstance3D = MeshInstance3D.new()
	mi.mesh = quad
	mi.material_override = _mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.add_child(mi)
	# the violet glint: a thin shaft of light over the page that turns to face whoever looks, and a pool on the floor
	var shaft: QuadMesh = QuadMesh.new()
	shaft.size = Vector2(0.1, 2.6)
	if _glow == null:
		_glow = StandardMaterial3D.new()
		_glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		_glow.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_glow.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		_glow.billboard_mode = BaseMaterial3D.BILLBOARD_FIXED_Y
		_glow.albedo_color = Color(0.66, 0.42, 1.0, 0.5)
		_glow.disable_receive_shadows = true
	var beam: MeshInstance3D = MeshInstance3D.new()
	beam.name = "Glint"
	beam.mesh = shaft
	beam.material_override = _glow
	beam.position = Vector3(0, 2.6, 0)
	beam.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(beam)
	var pool: OmniLight3D = OmniLight3D.new()
	pool.light_color = Color(0.72, 0.5, 1.0)
	pool.light_energy = 1.0
	pool.omni_range = 3.2
	pool.position = Vector3(0, 0.9, 0)
	add_child(pool)
	# the page's picture, read on a thread (a full panel is not loaded in the middle of a round's first seconds)
	var pages: Array = LoadingComic.pages_for(comic_key)
	if page >= 0 and page < pages.size():
		_art = LoadingComic.art_path(comic_key, pages[page] as Dictionary)
		if ResourceLoader.load_threaded_request(_art, "Texture2D") != OK:
			_art = ""


func _exit_tree() -> void:
	if _mat != null:
		_mat.albedo_texture = null


func _process(delta: float) -> void:
	_t += delta
	if _sheet != null:
		_sheet.position.y = SHEET_Y + sin(_t * 1.6) * 0.05
	if _art != "" and ResourceLoader.load_threaded_get_status(_art) != ResourceLoader.THREAD_LOAD_IN_PROGRESS:
		var tex: Texture2D = ResourceLoader.load_threaded_get(_art) as Texture2D
		_art = ""
		if tex != null and _mat != null:
			_mat.albedo_color = Color(0.6, 0.6, 0.6)
			_mat.albedo_texture = tex


func get_prompt(_player: Player) -> String:
	return "" if _taken else "Hold [%s] to take: a page of the comic" % prompt_key(&"interact")


func can_interact(_player: Player) -> bool:
	return not _taken


## A page is personal (each peer finds its own): never sent to the host.
func net_local() -> bool:
	return true


func interact(_player: Player) -> void:
	if _taken:
		return
	_taken = true
	ProfileSave.add_comic_page(comic_key, page)
	GLBus.comic_page_found.emit(comic_key, page)
	AudioDirector.play_2d("intel_pickup", 0.0, 0.0)
	var hud: Node = get_tree().get_first_node_in_group(&"hud")
	if hud != null:
		var r: Dictionary = ComicPages.rules()
		var have: int = LoadingComic.open_pages(total, ProfileSave.comic_pages(comic_key), int(r.get("free_pages", 1))).size()
		hud.call("show_banner", str(r.get("found", "COMIC PAGE FOUND  %d / %d")) % [have, total], 3.0)
	queue_free()
