class_name NavIslands
extends RefCounted
## T-587: the walkable patch a navmesh bake leaves INSIDE a bake-only box, taken out when the map loads.
##
## A "bake_only" box only shapes the navmesh: MapRoot takes its collision off and the art's fitted hull (T-180) is
## what stops a body. Recast does not fill a closed box, so a box taller than the agent bakes a floor patch inside
## itself (T-051) that joins nothing. Where the fitted hull is slimmer than its box a body can step into the box's
## footprint. Its nearest navmesh is then that patch, every path it asks for starts and ends on it, and it stands
## pressed against the hull until the rescue teleport. Totenhafen's beached cutter did this to the squad round
## the harbourmaster's hut: 21 stuck episodes in one bot-mode match, all under the cutter's stern.
##
## Only a patch that lies wholly inside the box, under its lid, and shares no corner with the rest of the mesh
## goes. The patch on the lid stays (nothing on the floor is nearer to it than to the floor's own mesh), and so
## does anything joined to a polygon outside: that is a walkway, not a patch.

const LID_CLEAR_M: float = 0.9     # a polygon this far under the box's top (or further) is inside it, not on its lid
const FLOOR_SLACK_M: float = 0.6   # the bake floats its mesh up to a cell above the floor the box stands on
const SIDE_SLACK_M: float = 0.01
const UPRIGHT_DOT: float = 0.999   # a tilted box is a ramp or a brace: its bounds say nothing about what is inside
const WELD_PER_M: float = 100.0    # two corners within a centimetre are one corner (the server joins them)
const LOW_BOX_M: float = 1.6       # NAV_SOLID_H: the generators keep a stand-in this low so that no agent fits inside


## `node`'s transform in `root`'s space. Works outside the tree, where global_transform does not.
static func xf_in(root: Node, node: Node3D) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var n: Node = node
	while n != null and n != root:
		if n is Node3D:
			xf = (n as Node3D).transform * xf
		n = n.get_parent()
	return xf


## The polygons of `mesh` that lie wholly inside an upright box and under its lid. `to_box` takes a vertex of the
## mesh into the box's own space, where the box is centred on the origin and `size` wide.
static func inside(mesh: NavigationMesh, to_box: Transform3D, size: Vector3) -> PackedInt32Array:
	var out := PackedInt32Array()
	if mesh == null:
		return out
	var half := size * 0.5
	var verts := mesh.get_vertices()
	var local := PackedVector3Array()
	local.resize(verts.size())
	for i: int in verts.size():
		local[i] = to_box * verts[i]
	for p: int in mesh.get_polygon_count():
		var poly := mesh.get_polygon(p)
		var all_in := not poly.is_empty()
		for id: int in poly:
			var v := local[id]
			if absf(v.x) > half.x + SIDE_SLACK_M or absf(v.z) > half.z + SIDE_SLACK_M \
					or v.y < -half.y - FLOOR_SLACK_M or v.y > half.y - LID_CLEAR_M:
				all_in = false
				break
		if all_in:
			out.append(p)
	return out


## True when no polygon outside `idx` has a corner where a polygon of `idx` has one.
static func isolated(mesh: NavigationMesh, idx: PackedInt32Array) -> bool:
	var verts := mesh.get_vertices()
	var mine := {}
	for p: int in idx:
		for id: int in mesh.get_polygon(p):
			mine[_key(verts[id])] = true
	for p: int in mesh.get_polygon_count():
		if idx.has(p):
			continue
		for id: int in mesh.get_polygon(p):
			if mine.has(_key(verts[id])):
				return false
	return true


## A copy of `mesh` without the polygons in `idx` (their corners stay in the vertex list, unused).
static func without(mesh: NavigationMesh, idx: PackedInt32Array) -> NavigationMesh:
	var copy := mesh.duplicate() as NavigationMesh
	copy.clear_polygons()
	for p: int in mesh.get_polygon_count():
		if not idx.has(p):
			copy.add_polygon(mesh.get_polygon(p))
	return copy


## Takes the patch inside every tall bake-only box of `bodies` out of the navmesh regions under `root`. A region
## that loses polygons gets a pruned copy of its mesh; the scene's own resource is left as it was baked. Returns
## how many polygons went. A map without a tall bake-only box costs one pass over `bodies` and nothing else.
static func strip(root: Node, bodies: Array) -> int:
	var boxes: Array[Dictionary] = []   # [{xf: the box in root's space, size, height}]
	for n: Variant in bodies:
		var body := n as CollisionObject3D
		if body == null or not root.is_ancestor_of(body):
			continue
		for c: Node in body.get_children():
			var cs := c as CollisionShape3D
			if cs == null or not (cs.shape is BoxShape3D):
				continue
			var size: Vector3 = (cs.shape as BoxShape3D).size
			var xf := xf_in(root, cs)
			var up := xf.basis.y
			var height := size.y * up.length()
			if height <= LOW_BOX_M + 0.001 or up.normalized().dot(Vector3.UP) < UPRIGHT_DOT:
				continue   # (most are low: the perk spots' and the crate spots' boxes cost nothing more than this)
			boxes.append({"xf": xf, "size": size, "height": height})
	if boxes.is_empty():
		return 0
	var gone: int = 0
	for r: Node in root.find_children("*", "NavigationRegion3D", true, false):
		var region := r as NavigationRegion3D
		if region.navigation_mesh == null or region.navigation_mesh.get_polygon_count() == 0:
			continue
		var region_xf := xf_in(root, region)
		var bounds := _bounds(region.navigation_mesh, region_xf)
		for b: Dictionary in boxes:
			var mesh := region.navigation_mesh
			if float(b.height) <= mesh.agent_height:
				continue   # too low for the bake to stand an agent inside it
			var box_xf: Transform3D = b.xf
			var size: Vector3 = b.size
			if not bounds.intersects(box_xf * AABB(size * -0.5, size)):
				continue
			var idx := inside(mesh, box_xf.affine_inverse() * region_xf, size)
			if idx.is_empty() or not isolated(mesh, idx):
				continue
			region.navigation_mesh = without(mesh, idx)
			gone += idx.size()
	return gone


static func _key(v: Vector3) -> Vector3i:
	return Vector3i(roundi(v.x * WELD_PER_M), roundi(v.y * WELD_PER_M), roundi(v.z * WELD_PER_M))


static func _bounds(mesh: NavigationMesh, xf: Transform3D) -> AABB:
	var verts := mesh.get_vertices()
	if verts.is_empty():
		return AABB()
	var box := AABB(xf * verts[0], Vector3.ZERO)
	for i: int in range(1, verts.size()):
		box = box.expand(xf * verts[i])
	return box.grow(0.1)
