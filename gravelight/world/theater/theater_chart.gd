extends RefCounted
## The theatre on the pause map and the minimap (T-642): two sheets of its own, the house and the vaults under its
## stage, drawn from theater.json's zones and doors into this match's copy of the chart.
const PAPER := Color("211f1b")
const FLOOR := Color("c9b590")
const STAGE := Color("b28a5c")
const WAY := Color("ac966e")


static func paint(h: HollowTheater, md: MapData) -> void:
	var at: Vector3 = h.v3(h.cfg["origin"])
	var sheets: Array = [
		{"id": "HollowHouse", "name": "The Hollow Theater", "y0": -15.4, "y1": -3.0, "base": -13.6},
		{"id": "HollowUnder", "name": "Theater Catacombs", "y0": -18.7, "y1": -6.0, "base": -18.0}]
	for s: int in 2:
		var idx: int = md.floors.size()
		var row: Dictionary = sheets[s]
		md.floors.append({"index": idx, "id": row["id"], "name": row["name"], "rects": [], "y_min": row["y0"], "y_max": row["y1"], "base_y": row["base"], "cut": float(row["base"]) + 2.0, "image": ""})
		var img: Image = Image.create(md.image_size.x, md.image_size.y, false, Image.FORMAT_RGBA8)
		img.fill(PAPER)
		for z: Dictionary in h.cfg["zones"]:
			var under: bool = str(z["id"]) == "HOLLOW_UNDER"
			if under != (s == 1):
				continue
			var lo: Vector3 = at + h.v3(z["min"])
			var hi: Vector3 = at + h.v3(z["max"])
			md.own_sheets.append({"box": AABB(lo - Vector3(0.2, 0.6, 0.2), hi - lo + Vector3(0.4, 0.6, 0.4)), "index": idx})
			var a: Vector2i = Vector2i(md.world_to_pixel(Vector3(lo.x + 0.25, 0, lo.z + 0.25)))
			var b: Vector2i = Vector2i(md.world_to_pixel(Vector3(hi.x - 0.25, 0, hi.z - 0.25)))
			if str(z["name"]) != "Balcony":
				img.fill_rect(Rect2i(a, b - a).abs(), STAGE if str(z["name"]) == "Main Stage" else FLOOR)
			var poly: PackedVector2Array = PackedVector2Array([Vector2(lo.x, lo.z), Vector2(hi.x, lo.z), Vector2(hi.x, hi.z), Vector2(lo.x, hi.z)])
			var polys: Array[PackedVector2Array] = [poly]
			md.zones.push_front({"id": "HOLLOW_" + str(z["name"]).to_snake_case().to_upper(), "name": str(z["name"]), "polys": polys, "y_min": lo.y - 0.6, "y_max": hi.y})
		for d: Dictionary in h.cfg["doors"]:
			var low: bool = (d["zones"] as Array).has("HOLLOW_UNDER")
			if low != (s == 1):
				continue
			var p: Vector2i = Vector2i(md.world_to_pixel(at + h.v3(d["pos"])))
			var half: Vector2i = Vector2i(4, int(float(d["size"][0]) * md.px_per_m * 0.5)) if absf(float(d["yaw"])) > 45.0 else Vector2i(int(float(d["size"][0]) * md.px_per_m * 0.5), 4)
			img.fill_rect(Rect2i(p - half, half * 2), WAY)
		md._textures[idx] = ImageTexture.create_from_image(img)
	md.connectors.append({"kind": "stairs", "a": at + Vector3(10.5, -18.0, 20.6), "b": at + Vector3(10.5, -13.6, 29.0), "floor_a": md.floors.size() - 1, "floor_b": md.floors.size() - 2})
