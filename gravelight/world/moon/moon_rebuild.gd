class_name MoonRebuild
extends RefCounted
## T-617 to T-620 (the owner, 30 December: "Re work the moon map it's really bad right now"): Mondlicht rebuilt at load
## over the scene that was generated in November. What the act is made of stays where it was (rooms, doors, windows,
## prices, the columns, the Account, the quest's places); what one sees and where one can go is new:
##   MoonGround  the plain, its craters, rim and mountains, its walk mesh (T-618)
##   MoonBase    glass over the reception and the garden, a high store, the hall, the Account, their light (T-619)
##   MoonPlaces  the Express at its halt, the lander, the solar field, the drill, the hut, air, plates, risers (T-620)
##   MoonWest    over the Rille and the bridge: the Ring, the Ear, the wreck; the ice works (T-623)
##   MoonRing    the Easter egg at the Ring of Nine, the Suncatcher's parts and bench, the guns' stands (T-624, T-626)
##   MoonGate    the other end of the one under One Front (T-622)
##   MoonBuggy   the rover (T-620)
## Called by MapRoot before the lamps, shadows and bots look at the map. Every peer builds the same.


static func build(root: MapRoot) -> void:
	var t0: int = Time.get_ticks_msec()
	_sky(root)
	var ground: MoonGround = MoonGround.build(root)
	LoadPump.tick(&"moon ground")
	MoonBase.build(root)
	LoadPump.tick(&"moon base")
	MoonPlaces.build(root, ground)
	LoadPump.tick(&"moon places")
	var west: MoonWest = MoonWest.build(root, ground)
	MoonRing.build(root, west)   # T-626: the quest at the Ring, its three parts, the stands of the Moon's guns
	LoadPump.tick(&"moon quest")
	_views(root)
	MoonGate.attach(root)   # T-622: the other end of the one under One Front
	var tiles: int = ground.walk()
	preload("res://gravelight/world/transit_site.gd").finish(root)
	print("[MoonRebuild] %d tiles to walk on, %d ms" % [tiles, Time.get_ticks_msec() - t0])
	LoadPump.tick(&"moon")


## No air: no haze on the plain, a black sky, a hard white Sun; the shadows reach across the yard.
static func _sky(root: MapRoot) -> void:
	var we: WorldEnvironment = root.get_node_or_null("WorldEnvironment") as WorldEnvironment
	if we != null and we.environment != null:
		var e: Environment = we.environment
		e.fog_enabled = false
		e.volumetric_fog_enabled = false
		e.glow_enabled = true
	var sun: DirectionalLight3D = root.get_node_or_null("Moon") as DirectionalLight3D
	if sun != null:
		sun.light_color = Color(1.0, 0.985, 0.955)
		sun.light_energy = 2.55
		sun.directional_shadow_max_distance = 170.0
		sun.shadow_blur = 0.9
		sun.set("indoor_rects", [[14.0, 42.0, -44.0, -16.0]])   # (everywhere but in the Account there is glass to the sky now)
		sun.set("door_points", PackedVector3Array([Vector3(28, 0, -16)]))


## What can be seen from where (ViewCells): the plain is wider, the reception and the garden look out through glass.
static func _views(root: MapRoot) -> void:
	var vc: ViewCells = root.get_node_or_null("ViewCells") as ViewCells
	if vc == null:
		return
	for c: Dictionary in vc.cells:
		var n: String = str(c.get("name", ""))
		if n == "C_YARD":
			c["aabb"] = AABB(Vector3(-190, -24, 60), Vector3(310, 224, 150))
			c["show"] = PackedStringArray(["A_RECEPTION", "B_CONCOURSE", "C_YARD", "D_FULFILLMENT"])
		elif n in ["A_RECEPTION", "B_CONCOURSE"]:
			c["moon"] = true
			c["show"] = PackedStringArray(["A_RECEPTION", "B_CONCOURSE", "C_YARD", "D_FULFILLMENT"])
		elif n in ["D_FULFILLMENT", "E_HALL"]:
			c["moon"] = true
