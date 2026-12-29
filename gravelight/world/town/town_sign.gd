class_name TownSign
extends RefCounted
## T-605 (the owner, 29 December: "make sure the text names look like real signs"): the town's lettering as a sign
## maker made it, not text on a plank. Letters are cut shapes with a thickness (TextMesh), so they catch the lamps
## and throw a shadow. Everything is Props geometry: the caller's Props.bake makes one mesh a material of it.
## Every piece stands at `at` on the wall's face, turned by `yaw`; the reader is on local -Z, as with Props.stencil.
##   painted  a framed board, gilt fillet, gilded letters with a painted shade: the shops;
##   letters  single letters fixed to a wall: the town hall, the bank's frieze, the barn's gable;
##   enamel   a plate with a ruled border, corner screws and chipped corners: the station, street names, notices;
##   hung     a board on an iron bracket out over the street, read from both sides.

const DIR: String = "res://assets/third_party/google_fonts/"
const PATHS: Dictionary = {"serif": "old-standard-tt/OldStandard-Bold.ttf", "italic": "old-standard-tt/OldStandard-Italic.ttf", "plate": "ibm-plex-sans/IBMPlexSans-Variable.ttf",
	"stencil": "stardos-stencil/StardosStencil-Bold.ttf"}
const PX: int = 48

static var _faces: Dictionary = {}


static func face(look: String) -> Font:
	if _faces.has(look):
		return _faces[look]
	var path: String = DIR + str(PATHS[look])
	var f: FontVariation = FontVariation.new()
	if ResourceLoader.exists(path):
		f.base_font = load(path)
	f.spacing_glyph = 3 if look == "serif" else (2 if look == "plate" else 1)
	if look == "plate":   # capitals only (the variable face's small a has crossing outlines, which TextMesh drops); the narrow grotesque of the railway and the street plates
		f.variation_opentype = {"wght": 640, "wdth": 85}
	_faces[look] = f
	return f


## One line of cut letters, `cap` metres high, centred on `at` (their backs on that plane), never wider than `room`:
## a long line is drawn narrower first, then smaller, as a sign writer would. Returns its width.
static func line(g: Node3D, text: String, at: Vector3, cap: float, key: String, look: String = "serif", room: float = 0.0, depth: float = 0.012, shade: String = "") -> float:
	var tm: TextMesh = TextMesh.new()
	tm.font = face(look)
	tm.font_size = PX
	tm.pixel_size = cap / (float(PX) * 0.7)
	tm.depth = depth
	tm.curve_step = 1.6
	tm.text = text.replace("ß", "ss").to_upper() if look == "plate" else text
	var box: AABB = tm.get_aabb()
	var sx: float = 1.0
	var sy: float = 1.0
	if room > 0.0 and box.size.x > room:
		sx = room / box.size.x
		sy = minf(1.0, sx / 0.8)
	for pass_i: int in 2 if shade != "" else 1:
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = tm
		mi.material_override = Mats.get_mat(key if pass_i == 0 else shade)
		var off: Vector3 = Vector3.ZERO if pass_i == 0 else Vector3(-cap * 0.075, -cap * 0.075, depth * 0.55)
		mi.position = at + off - Vector3(0, box.get_center().y * sy, depth * 0.5)
		mi.rotation.y = PI
		mi.scale = Vector3(sx, sy, 1.0)
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		g.add_child(mi)
	return box.size.x * sx


## A shop's board. rows: [text, cap height, y from the middle, face, colour key].
static func painted(parent: Node3D, at: Vector3, yaw: float, w: float, h: float, ground: String, rows: Array, frame: String = "walnut", trim: String = "gold_leaf", outdoors: bool = true) -> Node3D:
	var g: Node3D = Props.group(parent, "SignPainted", at, yaw)
	var x: float = w * 0.5
	var y: float = h * 0.5
	Props.block(g, Vector3(-x, -y, -0.05), Vector3(x, y, 0.0), ground)
	_border(g, x + 0.05, y + 0.05, 0.09, -0.1, 0.0, frame)
	_border(g, x - 0.09, y - 0.09, 0.018, -0.058, -0.05, trim)
	Props.block(g, Vector3(-x - 0.1, y + 0.05, -0.17), Vector3(x + 0.1, y + 0.1, 0.02), frame)   # the drip board, with its snow
	if outdoors:
		Props.block(g, Vector3(-x - 0.07, y + 0.1, -0.15), Vector3(x + 0.08, y + 0.135, 0.02), "snow", false)
	for r: Array in rows:
		line(g, str(r[0]), Vector3(0, float(r[2]), -0.05), float(r[1]), str(r[4]), str(r[3]), w - 0.42, 0.014, "black_paint" if float(r[1]) > 0.15 else "")
	return g


## An enamelled plate. rows as in painted; `ink` rules the border.
static func enamel(parent: Node3D, at: Vector3, yaw: float, w: float, h: float, ground: String, ink: String, rows: Array) -> Node3D:
	var g: Node3D = Props.group(parent, "SignEnamel", at, yaw)
	var x: float = w * 0.5
	var y: float = h * 0.5
	Props.block(g, Vector3(-x, -y, -0.014), Vector3(x, y, 0.0), ground)
	var m: float = minf(w, h) * 0.07
	_border(g, x - m * 0.55, y - m * 0.55, maxf(0.006, m * 0.28), -0.0165, -0.014, ink)
	for sx: float in [-1.0, 1.0]:
		for sy: float in [-1.0, 1.0]:
			var c: Vector3 = Vector3(sx * (x - m * 1.7), sy * (y - m * 1.7), -0.016)
			var s: float = clampf(m * 0.4, 0.008, 0.024)
			Props.cyl(g, c, s, 0.008, "steel", Vector3(90, 0, 0))
			if sx * sy > 0.0:   # rust has run from two of the four screws, and a corner is chipped
				Props.block(g, c + Vector3(-s * 0.3, -s * 3.4, 0.0008), c + Vector3(s * 0.3, 0, 0.0014), "rust", false)
				Props.cyl(g, Vector3(sx * x * 0.985, sy * y * 0.97, -0.0085), s * 1.5, 0.014, "rust", Vector3(90, 0, 0))
	for r: Array in rows:
		line(g, str(r[0]), Vector3(0, float(r[2]), -0.014), float(r[1]), str(r[4]), str(r[3]), w - m * 4.6, 0.003)
	return g


## A board on a wrought bracket, standing out from the wall; both sides carry the rows.
static func hung(parent: Node3D, at: Vector3, yaw: float, w: float, h: float, ground: String, rows: Array, trim: String = "gold_leaf") -> Node3D:
	var g: Node3D = Props.group(parent, "SignHung", at, yaw)
	var reach: float = w + 0.3
	Props.block(g, Vector3(-0.05, -0.55, -0.02), Vector3(0.05, 0.25, 0.0), "loco_black")
	Props.strut(g, Vector3(0, 0.12, 0), Vector3(0, 0.12, -reach), 0.035, "loco_black")
	Props.strut(g, Vector3(0, -0.45, 0), Vector3(0, 0.1, -0.5), 0.025, "loco_black")
	for i: int in 9:   # the scroll in the bracket's corner
		var a: float = TAU * float(i) / 8.0
		var b: float = a + TAU / 8.0
		if i < 7:
			Props.strut(g, Vector3(0, -0.02 + sin(a) * 0.09, -0.13 + cos(a) * 0.09), Vector3(0, -0.02 + sin(b) * 0.09, -0.13 + cos(b) * 0.09), 0.016, "loco_black")
	Props.ball(g, Vector3(0, 0.12, -reach), Vector3(0.07, 0.07, 0.07), "gilt")
	var mid: Vector3 = Vector3(0, -0.06 - h * 0.5, -0.22 - w * 0.5)
	for s: float in [-1.0, 1.0]:
		Props.strut(g, mid + Vector3(0, h * 0.5, s * w * 0.36), Vector3(0, 0.12, mid.z + s * w * 0.36), 0.014, "iron")
	for side: float in [-90.0, 90.0]:
		var f: Node3D = Props.group(g, "Face", mid, side)
		Props.block(f, Vector3(-w * 0.5, -h * 0.5, -0.02), Vector3(w * 0.5, h * 0.5, 0.0), ground)
		_border(f, w * 0.5 + 0.015, h * 0.5 + 0.015, 0.035, -0.032, 0.0, trim)
		for r: Array in rows:
			line(f, str(r[0]), Vector3(0, float(r[2]), -0.02), float(r[1]), str(r[4]), str(r[3]), w - 0.12, 0.006)
	return g


## Four strips round a field of half size (x, y), `t` wide, from z0 (front) to z1.
static func _border(g: Node3D, x: float, y: float, t: float, z0: float, z1: float, key: String) -> void:
	Props.block(g, Vector3(-x, y - t, z0), Vector3(x, y, z1), key, false)
	Props.block(g, Vector3(-x, -y, z0), Vector3(x, -y + t, z1), key, false)
	Props.block(g, Vector3(-x, -y + t, z0), Vector3(-x + t, y - t, z1), key, false)
	Props.block(g, Vector3(x - t, -y + t, z0), Vector3(x, y - t, z1), key, false)


## The gooseneck lamp over a sign: a bent pipe and a tin shade.
static func gooseneck(g: Node3D, at: Vector3, yaw: float) -> void:
	var l: Node3D = Props.group(g, "Gooseneck", at, yaw)
	Props.cyl(l, Vector3(0, 0, -0.01), 0.05, 0.02, "loco_black", Vector3(90, 0, 0))
	var last: Vector3 = Vector3.ZERO
	for p: Vector3 in [Vector3(0, 0.14, -0.1), Vector3(0, 0.22, -0.28), Vector3(0, 0.2, -0.46), Vector3(0, 0.08, -0.56)]:
		Props.strut(l, last, p, 0.024, "loco_black", true)
		last = p
	Props.cone(l, last + Vector3(0, -0.02, 0), 0.15, 0.13, "enamel_green")
	Props.ball(l, last + Vector3(0, -0.09, 0), Vector3(0.08, 0.08, 0.08), "bulb_warm")
