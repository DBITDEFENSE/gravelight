extends RefCounted
## Combine both survey sheets in metres. Compose only floors the user opens.
## Work on match-local copies. The cached classic sheets are always immutable.
const Region := preload("res://gravelight/world/front_stream.gd")
const World := preload("res://gravelight/world/front_world.gd")
const FLOORS := [5,4,1,2] # Vault/Workings, Chapel/Galleries, surface, upper
const STATIONS := "res://data/gravelight/station_square.json"
# A front elevation printed in the same dark ink as the express railway.
const TRAIN_STAMP := [
	"....#####....",
	"..#########..",
	".###########.",
	".#....#....#.",
	".#....#....#.",
	".#....#....#.",
	".###########.",
	".##..###..##.",
	".###########.",
	"..#########..",
	"...##...##...",
	"..#########..",
	".##.......##.",
]
var inn: MapData
var mine: MapData
var cfg: Dictionary
var offset: Vector3
var bounds: Rect2
var ppm: float
var size: Vector2i
var station_rects: Array[Rect2] = []
var shaft_tops: Array[Vector2] = []
## T-565: the sheets of the districts past Kaltenbrunn: {data, offset, floors, rect, node, road}.
var more: Array[Dictionary] = []

## T-568: a district's levels as whole numbers. A data file gives 1.0, and Array.find(1) does not match 1.0, so
## `texture` never found the district's level and Totenhafen was missing from the drawn sheet.
static func whole(levels: Array) -> Array[int]:
	var out: Array[int] = []
	for level: Variant in levels:
		out.append(int(level))
	return out


static func compose(base: MapData, links: Dictionary) -> MapData:
	var chart = new()
	return chart._build(base,links)

func _build(base: MapData, links: Dictionary) -> MapData:
	cfg = links
	inn = base
	mine = MapData.for_map(&"map01_kaltenbrunn")
	var sheet := MapData.from_dict(inn.to_dict())
	offset = ClimbLink._v3(links.valley_origin)
	var flat := Vector2(offset.x,offset.z)
	var valley_rect := Rect2(mine.world_rect.position+flat,mine.world_rect.size)
	bounds = inn.world_rect.merge(valley_rect).merge(Region.rect(links.strip_rect).grow(cfg.chart.pad_m))
	for row: Dictionary in World.rows(links):
		if int(row.region) <= 2 or not row.has("chart_floors"):
			continue
		var plan := MapData.for_map(StringName(str(row.place)))
		if plan == null:
			continue
		var at: Vector3 = row.origin
		var road: Dictionary = links.get(str(row.get("road", "")), {})
		more.append({"data": plan, "offset": at, "floors": whole(row.chart_floors), "node": str(row.node), "id": str(row.id),
			"rect": Rect2(plan.world_rect.position + Vector2(at.x, at.z), plan.world_rect.size), "road": road})
		bounds = bounds.merge(more[-1].rect)
	ppm = float(cfg.chart.pixels_per_m)
	size = Vector2i((bounds.size*ppm).ceil())
	sheet.display_name = str(links.name)
	sheet.world_rect = bounds
	sheet.image_size = size
	sheet.px_per_m = ppm
	# GDScript method Callables do not retain the RefCounted atlas.
	sheet.set_meta(&"front_chart",self)
	sheet.floor_source = texture
	sheet.floor_lookup = floor_index
	for i in FLOORS.size():
		sheet.floors[FLOORS[i]].name = str(links.chart.names[i])
	for zone: Dictionary in mine.zones:
		var z := zone.duplicate(true)
		for j in z.polys.size():
			var pts: PackedVector2Array = z.polys[j]
			z.polys[j] = Transform2D(0.0,flat) * pts
		sheet.zones.append(z)
	for item: Dictionary in mine.pois:
		var poi := item.duplicate(true)
		poi.id = "Kaltenbrunn/" + str(poi.id)
		if poi.get("node_path","") != "":
			poi.node_path = "Kaltenbrunn/" + str(poi.node_path)
		poi.pos += offset
		poi.floor = FLOORS[int(poi.floor)]
		sheet.pois.append(poi)
		sheet._poi_index[poi.id] = poi
	for link: Dictionary in mine.connectors:
		var copy := link.duplicate(true)
		copy.a += offset
		copy.b += offset
		copy.floor_a = FLOORS[int(copy.floor_a)]
		copy.floor_b = FLOORS[int(copy.floor_b)]
		sheet.connectors.append(copy)
	for part: Dictionary in more:
		_join(sheet, part)
	_surface_landmarks(sheet)
	for key in ["road","train","bomber","fighter"]:
		var route: Array = links[key].points
		var a := ClimbLink._v3(route[0])
		var b := ClimbLink._v3(route[-1])
		sheet.connectors.append({"a":a,"b":b,"kind":key,"floor_a":floor_index(a),"floor_b":floor_index(b)})
	return sheet


## T-565: a further district's zones, places and stairs on the joined sheet, moved to where it stands.
func _join(sheet: MapData, part: Dictionary) -> void:
	var plan: MapData = part.data
	var at: Vector3 = part.offset
	var flat := Vector2(at.x, at.z)
	var levels: Array = part.floors
	var prefix := str(part.node) + "/"
	for zone: Dictionary in plan.zones:
		var z := zone.duplicate(true)
		for j in z.polys.size():
			var pts: PackedVector2Array = z.polys[j]
			z.polys[j] = Transform2D(0.0, flat) * pts
		sheet.zones.append(z)
	for item: Dictionary in plan.pois:
		var poi := item.duplicate(true)
		poi.id = prefix + str(poi.id)
		if poi.get("node_path", "") != "":
			poi.node_path = prefix + str(poi.node_path)
		poi.pos += at
		poi.floor = int(levels[int(poi.floor)])
		sheet.pois.append(poi)
		sheet._poi_index[poi.id] = poi
	for link: Dictionary in plan.connectors:
		var copy := link.duplicate(true)
		copy.a += at
		copy.b += at
		copy.floor_a = int(levels[int(copy.floor_a)])
		copy.floor_b = int(levels[int(copy.floor_b)])
		sheet.connectors.append(copy)
	var road: Dictionary = part.road
	if road.has("points"):
		var a := ClimbLink._v3(road.points[0])
		var b := ClimbLink._v3(road.points[-1])
		sheet.connectors.append({"a": a, "b": b, "kind": "road", "floor_a": floor_index(a), "floor_b": floor_index(b)})


func _surface_landmarks(sheet: MapData) -> void:
	var floor_band: Dictionary = sheet.floors[FLOORS[2]]
	var sites: Array = GLData.load_json(STATIONS).sites
	for i in sites.size():
		var site: Dictionary = sites[i]
		var centre := ClimbLink._v3(site.center)
		# Godot yaw rotates X toward -Z on a north-up plan.
		var frame := Transform2D(-deg_to_rad(float(site.yaw)), Vector2(centre.x, centre.z))
		var rect := Region.rect(site.bounds)
		var outline := PackedVector2Array([rect.position, Vector2(rect.end.x, rect.position.y),
			rect.end, Vector2(rect.position.x, rect.end.y)])
		var parts: Array[PackedVector2Array] = [frame * outline]
		# First match wins over the larger Grounds / Minehead polygons. Chart
		# names are deliberately independent of gameplay and spawn volumes.
		# T-567: the station's name reaches up over its raised platform (chart_top), not only the yard under it.
		sheet.zones.push_front({"id":"FRONT_STATION_%d" % i, "name":site.name,
			"polys":parts, "y_min":floor_band.y_min, "y_max":maxf(float(floor_band.y_max), float(site.get("chart_top", floor_band.y_max)))})
		station_rects.append(frame * rect)
	# The Deep and the valley lift already supply interactive chevrons. Give
	# those public landings a printed surround, without exposing hidden links.
	for link: Dictionary in sheet.connectors:
		if link.floor_a == FLOORS[1] and link.floor_b == FLOORS[2] and link.kind in ["ladder", "lift"]:
			var top: Vector3 = link.b
			shaft_tops.append(Vector2(top.x, top.z))


func _print_landmarks(canvas: Image, platforms: Array) -> void:
	var ink := Color("452e20")
	var paper := Color("f6d690")
	for i in station_rects.size():
		var rect := station_rects[i]
		var area := Rect2i(Vector2i(((rect.position-bounds.position)*ppm).round()), Vector2i((rect.size*ppm).round()))
		canvas.fill_rect(area, ink)
		canvas.fill_rect(area.grow(-1), paper)
		canvas.fill_rect(area.grow(-2), Color("b88045"))
		# Keep the stamp at the long end away from the ticket marker.
		var side := mini(area.size.y-4, area.size.x/2)
		var origin := area.position + Vector2i(2, (area.size.y-side)/2)
		if rect.get_center().x > float(platforms[i][0]):
			origin.x = area.end.x-side-2
		canvas.fill_rect(Rect2i(origin, Vector2i.ONE*side), paper)
		for y in side:
			var row: String = TRAIN_STAMP[y * TRAIN_STAMP.size() / side]
			for x in side:
				if row[x * row.length() / side] == "#":
					canvas.set_pixelv(origin + Vector2i(x,y), ink)
	for top in shaft_tops:
		var p := Vector2i(((top-bounds.position)*ppm).round())
		var r := int(cfg.chart.stroke)
		var well := Rect2i(p-Vector2i.ONE*r, Vector2i.ONE*(2*r+1))
		canvas.fill_rect(well.grow(2), ink)
		canvas.fill_rect(well.grow(1), Color("97c7bd"))
		canvas.fill_rect(well.grow(-1), Color("263e43"))


func floor_index(at: Vector3) -> int:
	for part: Dictionary in more:
		if (part.rect as Rect2).has_point(Vector2(at.x, at.z)):
			return int(part.floors[(part.data as MapData).floor_at(at - part.offset)])
	if Region.rect(cfg.valley_rect).has_point(Vector2(at.x,at.z)):
		return FLOORS[mine.floor_at(at-offset)]
	return inn.floor_at(at)

func _place(canvas: Image, source: MapData, i: int, shift: Vector2) -> void:
	var tex := source.floor_texture(i)
	if tex == null:
		return
	if DisplayServer.get_name() == "headless":
		return
	var img := tex.get_image()
	if img == null:
		return
	if img.is_compressed():
		img.decompress()
	img.convert(Image.FORMAT_RGBA8)
	var dims := Vector2i((source.world_rect.size*ppm).round())
	img.resize(dims.x,dims.y,Image.INTERPOLATE_BILINEAR)
	canvas.blit_rect(img,Rect2i(Vector2i.ZERO,dims),Vector2i(((source.world_rect.position+shift-bounds.position)*ppm).round()))

func _stroke(canvas: Image, route: Array, r: int, col: Color) -> void:
	var prev := Vector2.ZERO
	for i in route.size():
		var point := (Vector2(route[i][0], route[i][2])-bounds.position)*ppm
		if i:
			var n := maxi(1,ceili(point.distance_to(prev)))
			for step in n+1:
				var p := Vector2i(prev.lerp(point,float(step)/n))
				canvas.fill_rect(Rect2i(p-Vector2i(r,r),Vector2i.ONE*(2*r+1)),col)
		prev = point

func texture(i: int) -> Texture2D:
	var canvas := Image.create(size.x,size.y,false,Image.FORMAT_RGBA8)
	canvas.fill(Color("211f1b"))
	_place(canvas,inn,i,Vector2.ZERO)
	var local := FLOORS.find(i)
	if local >= 0:
		_place(canvas,mine,local,Vector2(offset.x,offset.z))
	for part: Dictionary in more:
		var level := (part.floors as Array).find(i)
		if level >= 0:
			_place(canvas, part.data, level, Vector2(part.offset.x, part.offset.z))
		if i == FLOORS[2] and (part.road as Dictionary).has("points"):
			_stroke(canvas, part.road.points, int(cfg.chart.stroke), Color("ac966e"))
			_stroke(canvas, part.road.points, 1, Color("453928"))
	if i == FLOORS[2] or i == FLOORS[1]:
		var path: Array = cfg.road.points if i == FLOORS[2] else cfg.train.points
		_stroke(canvas,path,int(cfg.chart.stroke),Color("ac966e"))
		_stroke(canvas,path,1,Color("453928"))
	if i == FLOORS[2]:
		var service := GLData.load_json("res://data/gravelight/front_express.json")
		var lines: Array = [service.points]
		for part: Dictionary in more:   # T-568: the branch to the quay halt, when that district is on the sheet
			if part.id != str(service.branch.district):
				continue
			var branch: Array = [service.points[int(service.branch.junction)]] + (service.branch.points as Array)
			for knot: Array in service.branch.harbour_points:
				branch.append([knot[0] + part.offset.x, knot[1], knot[2] + part.offset.z])
			if service.has("ring"):   # T-584: and on round to the Inn's station (the world's own frame)
				branch.append_array(service.ring.points)
				branch.append(service.points[0])
			lines.append(branch)
		for line: Array in lines:
			_stroke(canvas,line,int(cfg.chart.stroke),Color("d4b877"))
		for line: Array in lines:
			_stroke(canvas,line,1,Color("593d2c"))
		var strip := Region.rect(cfg.strip_rect)
		canvas.fill_rect(Rect2i(Vector2i((strip.position-bounds.position)*ppm),Vector2i(strip.size*ppm)),Color("ac966e"))
		_print_landmarks(canvas, service.platforms)
	return ImageTexture.create_from_image(canvas)
