extends SceneTree
## Generates Map 1 "Kaltenbrunn" from docs/MAPS.md: the collision shell, per-zone navmesh regions on separate
## navigation layers, an art-dressing pass (procedural materials, props, weather, lighting, post), and every
## gameplay node.
## Usage: godot --headless --path . --script res://gravelight/tools_src/gen_map01.gd
## Source of truth for the map (D-024). Vertical distances are compressed (D-043):
## surface y = 0, depths (Chapel/Generator/Lab) y = -12, the Core y = -18.
##
## Layers are kept apart on purpose (as in gen_map00):
##   - build_surface() .. build_closets(): the collision shell ("Geometry"). Only its StaticBodies feed the
##     navmesh bake, and node names/collisions are unchanged from the greybox.
##   - build_dressing(): everything decorative ("Dressing"), non-colliding, so the art never changes navigation.
##     Greybox stand-in visuals listed in HIDE keep their colliders but are redrawn by the dressing pass.
##   - Lamps that need power put their glowing parts in a per-zone holder that ends up parented under that
##     zone's power light, so the PowerSwitch's light sweep turns them on with the light (no extra script).
## Static meshes are merged into per-material batches at bake time (merge_static_meshes).
##
## Frame: +X east, +Z south. Yard north wall at z = 0.

const OUT: String = "res://gravelight/maps/map01_kaltenbrunn/map01.tscn"
const SPINNER: String = "res://gravelight/maps/map01_kaltenbrunn/power_spinner.gd"
const GRADE: String = "res://gravelight/maps/map01_kaltenbrunn/depth_grade.gd"
const T: float = 0.3
const DY: float = -12.0      # depths floor
const CY: float = -18.0      # core floor
const SILL: float = 0.9
const WTOP: float = 2.2
const DOOR_H: float = 2.4
const DW: float = 2.6        # a doorway's width (door()'s default, the Door nodes' size.x)

## Nav layer bit per zone (1-based).
const ZONE_BITS: Dictionary = {
	"A_MINEHEAD": 1, "B_RAILYARD": 2, "C_ADMIN": 3, "D_BARRACKS": 4, "E_LIFT": 5, "M_STAIRS": 6,
	"F_CHAPEL": 7, "G_GENERATOR": 8, "H_LAB": 9, "I_CORE": 10,
}
const ADJ: Dictionary = {
	"A_MINEHEAD": ["B_RAILYARD", "C_ADMIN"], "B_RAILYARD": ["A_MINEHEAD", "D_BARRACKS"],
	"C_ADMIN": ["A_MINEHEAD", "D_BARRACKS"], "D_BARRACKS": ["B_RAILYARD", "C_ADMIN", "E_LIFT", "M_STAIRS"],
	"E_LIFT": ["D_BARRACKS", "F_CHAPEL"], "M_STAIRS": ["D_BARRACKS", "F_CHAPEL"],
	"F_CHAPEL": ["E_LIFT", "M_STAIRS", "G_GENERATOR", "I_CORE"], "G_GENERATOR": ["F_CHAPEL", "H_LAB", "I_CORE"],
	"H_LAB": ["G_GENERATOR", "I_CORE"], "I_CORE": ["F_CHAPEL", "G_GENERATOR", "H_LAB"],
}
## Navigation / zone boxes: [zone, min, max]. Boxes must not overlap.
const ZONE_BOXES: Array = [
	["A_MINEHEAD", Vector3(0, -1, 0), Vector3(40, 9, 32)],
	["B_RAILYARD", Vector3(40, -1, 14), Vector3(60, 9, 48)],
	["C_ADMIN", Vector3(-16, -1, 8), Vector3(0, 9, 32)],
	["D_BARRACKS", Vector3(-16, -1, 32), Vector3(40, 9, 46)],
	["E_LIFT", Vector3(20, -13, 46), Vector3(30, 9, 60)],
	["M_STAIRS", Vector3(-16, -13, 46), Vector3(-4, 5, 60)],
	["F_CHAPEL", Vector3(-16, -13, 60), Vector3(40, 3, 90)],
	["G_GENERATOR", Vector3(40, -13, 60), Vector3(84, -1, 82)],
	["H_LAB", Vector3(52, -13, 82), Vector3(102, -7, 98)],
	["I_CORE", Vector3(17, -19, 82), Vector3(77, -12.4, 139)],
]
## Navigation links through every doorway: [from, to, zone whose layer gates the link].
## Regions are baked per zone, so their edges stop short of the door; links bridge the gap.
const LINKS: Array = [
	[Vector3(38.8, 0, 25), Vector3(41.2, 0, 25), "B_RAILYARD"],
	[Vector3(1.2, 0, 25), Vector3(-1.2, 0, 25), "C_ADMIN"],
	[Vector3(-8, 0, 30.6), Vector3(-8, 0, 33.4), "D_BARRACKS"],
	[Vector3(41.2, 0, 40), Vector3(38.8, 0, 40), "D_BARRACKS"],
	[Vector3(25, 0, 44.6), Vector3(25, 0, 47.4), "E_LIFT"],
	[Vector3(-10, 0, 44.6), Vector3(-10, 0, 47.2), "M_STAIRS"],
	[Vector3(-12, -12, 58.6), Vector3(-12, -12, 61.4), "M_STAIRS"],
	[Vector3(25, -12, 58.6), Vector3(25, -12, 61.4), "E_LIFT"],
	[Vector3(38.6, -12, 72), Vector3(41.4, -12, 72), "G_GENERATOR"],
	[Vector3(60, -12, 80.6), Vector3(60, -12, 83.4), "H_LAB"],
	[Vector3(20, -12, 88.6), Vector3(20, -12.7, 91.4), "I_CORE"],
	[Vector3(44.5, -12, 80.6), Vector3(44.5, -12.7, 84.2), "I_CORE"],
	[Vector3(74, -12, 96.6), Vector3(74, -12.7, 99.8), "I_CORE"],
]

## Windows: [id, zone, floor pos on the wall line, inward yaw].
const WINDOWS: Array = [
	["W_A_N1", "A_MINEHEAD", Vector3(8, 0, 0), 0.0], ["W_A_N2", "A_MINEHEAD", Vector3(32, 0, 0), 0.0],
	["W_A_W", "A_MINEHEAD", Vector3(0, 0, 4), 90.0], ["W_A_E", "A_MINEHEAD", Vector3(40, 0, 7), -90.0],
	["W_B_N1", "B_RAILYARD", Vector3(45, 0, 14), 0.0], ["W_B_N2", "B_RAILYARD", Vector3(55, 0, 14), 0.0],
	["W_B_S", "B_RAILYARD", Vector3(50, 0, 48), 180.0],
	["W_C_N", "C_ADMIN", Vector3(-8, 0, 8), 0.0], ["W_C_UN", "C_ADMIN", Vector3(-8, 3.8, 8), 0.0],
	["W_C_BAL", "C_ADMIN", Vector3(0, 3.8, 14), -90.0],
	["W_D_W", "D_BARRACKS", Vector3(-16, 0, 39), 90.0], ["W_D_S1", "D_BARRACKS", Vector3(-2, 0, 46), 180.0],
	["W_D_S2", "D_BARRACKS", Vector3(14, 0, 46), 180.0],
	["W_E", "E_LIFT", Vector3(30, 0, 51), -90.0],
	["W_F_W", "F_CHAPEL", Vector3(-16, DY, 72), 90.0], ["W_F_S1", "F_CHAPEL", Vector3(-6, DY, 90), 180.0],
	["W_F_S2", "F_CHAPEL", Vector3(32, DY, 90), 180.0], ["W_F_N", "F_CHAPEL", Vector3(8, DY, 60), 0.0],
	["W_G_N1", "G_GENERATOR", Vector3(52, DY, 60), 0.0], ["W_G_N2", "G_GENERATOR", Vector3(76, DY, 60), 0.0],
	["W_H_N", "H_LAB", Vector3(93, DY, 82), 0.0], ["W_H_E1", "H_LAB", Vector3(102, DY, 85), -90.0],
	["W_H_E2", "H_LAB", Vector3(102, DY, 95), -90.0], ["W_H_S", "H_LAB", Vector3(56, DY, 98), 180.0],
]
## Wall-buys: [weapon, pos (wall surface), yaw so local -Z faces the room]. Wall linings leave these bare.
const BUYS: Array = [
	["kar98k", Vector3(8, 1.5, 10.02), 180.0], ["m1_carbine", Vector3(33, 1.5, 10.02), 180.0],
	["gewehr43", Vector3(-12, 1.5, 8.17), 180.0],
	["mp40", Vector3(59.83, 1.5, 36), 90.0], ["frag", Vector3(59.83, 1.5, 42), 90.0],
	["trench_gun", Vector3(-4, 1.5, 32.17), 180.0],
	["bar", Vector3(-15.83, DY + 1.5, 78), -90.0],
	["stg44", Vector3(56, DY + 1.5, 81.83), 0.0], ["etool", Vector3(51, DY + 1.5, 81.83), 0.0],
	# UPDATE 28 (T-384): the Mosin-Nagant on the Rail Yard's west wall (the eastern wagons' Beutewaffe; added to the scene
	# by hand, audited by probe_u28_wallbuy_spots)
	["mosin_nagant", Vector3(40.19, 1.5, 29.07), -90.0],
]
## Perk machines: [perk, pos (floor), yaw so local -Z faces the room]. T-226: their footprints are baked into the navmesh
## (build_perk_blocks, as Map 0 has done since T-027), and Skyhook Sekt stands in the Core Vault: the installers set the
## ELEVATION cabinet (Consignment W.T., Werk Thalbach's) under the north wall between the two ramp doors, where the lab's
## cable run comes down, a few metres from the Crucible's apron.
const PERKS: Array = [
	["second_wind", Vector3(-15.2, 0, 14), -90.0], ["ironhide_stout", Vector3(24, 0, 32.8), 180.0],
	["marathon_malt", Vector3(2, DY, 60.8), 180.0], ["twin_barrel", Vector3(34, DY, 60.8), 180.0],
	["trigger_tonic", Vector3(68, DY, 81.2), 0.0],
	["hawkeye_brandy", Vector3(55, DY, 88.8), 180.0], ["packmule_porter", Vector3(96, DY, 88.8), 180.0],
	["blastproof_bock", Vector3(64, DY, 97.2), 0.0],
	# Overclock Cordial (T-034): in the Generator Hall, wired into the north-wall switchgear in the gap between
	# the first two panel sections (x 59.5-61), facing the turbines. The hall's own bus feeds the coil.
	["overclock_cordial", Vector3(60.25, DY, 60.45), 180.0],
	# Ledger Lager (T-141): the pay office's original cabinet, bolted beside Fenske's desk wall, 3 m north of
	# Second Wind and the Bergmannskasse's counter (the bank branch is at z 15.75..20.75)
	["ledger_lager", Vector3(-15.2, 0, 11.0), -90.0],
	["skyhook_sekt", Vector3(34.5, CY, 101.6), 180.0],   # T-226: the Core Vault's north wall, between the F and G ramp doors
]
## Same as PerkMachine._shape_footprint (that script needs the autoloads, which a --script run doesn't have). Keep in step.
const MACHINE_FOOTPRINTS: Dictionary = {
	"barrel": Vector3(1.2, 1.9, 1.2), "cabinet": Vector3(0.8, 2.3, 0.6), "crate": Vector3(1.0, 2.0, 0.65),
	"twin": Vector3(1.2, 2.1, 0.6), "teardrop": Vector3(1.0, 2.4, 0.9), "periscope": Vector3(0.9, 1.8, 0.65),
	"wagon": Vector3(1.7, 1.7, 0.85), "safe": Vector3(1.1, 1.9, 0.95), "coil": Vector3(0.8, 2.3, 0.6),
	"register": Vector3(1.0, 2.2, 0.75), "glider": Vector3(0.8, 2.4, 0.7), "bandit": Vector3(0.9, 2.3, 0.65),
}
## T-272 (the perk deal, T-251's, on this map): PERK_SPOTS are the places a dealt machine may stand; each match the host
## deals PERK_DEALT onto them from the match seed (PerkShuffle / PerkLayout, data/gravelight/perk_layout.json "map01") and
## the spots left over show their filler crate (PerkSpot). The scene is saved with the seed-0 deal. Three machines are
## NOT dealt: they belong where they stand (PERKS): Ledger Lager is the pay office's own cabinet beside Fenske's desk
## (T-141), Overclock Cordial is wired into the Generator Hall's switchgear (T-034), Skyhook Sekt is the cabinet the
## installers set up in the Core Vault (T-226). [spot id, zone, floor position, yaw (local -Z faces the room), flags]:
## "outdoor" (under the snow: only perk_layout.json's outdoor shapes), "near" (one bought door from the Minehead yard:
## where Second Wind may stand), "flush" (the back on the wall, the fine print on that local side). Every origin is
## 0.65 m out from its wall's face (the deepest machine's back 0.05 m off it; PerkSpot.stand_transform moves a shallower
## cabinet back to the same line). The first eight are where the dealt machines stood before T-272 (the ids keep the
## deal stable); the other six were measured on the running map (every one: the wall 0.65 m behind, nothing solid in
## the 1.7 x 1.2 m footprint, the front on the navmesh, no door, window or spawn within 2.4 m).
const PERK_DEALT: Array = ["second_wind", "ironhide_stout", "marathon_malt", "twin_barrel", "trigger_tonic", "hawkeye_brandy",
	"packmule_porter", "blastproof_bock"]
const PERK_SPOTS: Array = [
	["pay_office", "C_ADMIN", Vector3(-15.2, 0, 14), -90.0, {"near": true, "flush": -1}],
	["mess_west", "D_BARRACKS", Vector3(24, 0, 32.8), 180.0, {"flush": 1}],
	["chapel_nw", "F_CHAPEL", Vector3(2, DY, 60.8), 180.0, {"flush": 1}],
	["chapel_ne", "F_CHAPEL", Vector3(34, DY, 60.8), 180.0, {"flush": -1}],
	["gen_south", "G_GENERATOR", Vector3(68, DY, 81.2), 0.0, {"flush": 1}],
	["lab_hall_west", "H_LAB", Vector3(55, DY, 88.8), 180.0, {"flush": 1}],
	["lab_hall_east", "H_LAB", Vector3(96, DY, 88.8), 180.0, {"flush": 1}],
	["lab_south", "H_LAB", Vector3(64, DY, 97.2), 0.0, {"flush": 1}],
	# the Administration's upper floor, on its east wall at the stair head's end (Reinholt's side of the partition)
	["admin_upper", "C_ADMIN", Vector3(-0.83, 3.8, 29.0), 90.0, {"near": true, "flush": 1}],
	# The Rail Yard's west wall. Mount the fine print to the north so even the wide
	# Packmule wagon keeps the required 2.5 m clear of the hitching rail across the wall.
	["railyard_west", "B_RAILYARD", Vector3(40.8, 0, 16.6), -90.0, {"outdoor": true, "near": true, "flush": -1}],
	# the mess hall's north wall, east of Ironhide's old place
	["mess_east", "D_BARRACKS", Vector3(32.0, 0, 32.8), 180.0, {"flush": 1}],
	# the lift house's west wall, opposite the cage
	["lift_house", "E_LIFT", Vector3(20.81, 0, 54.2), -90.0, {"flush": -1}],
	# the foot of the maintenance stairs, on the stair house's east wall
	["stairs_foot", "M_STAIRS", Vector3(-4.82, DY, 56.5), 90.0, {"flush": 1}],
	# the Generator Hall's north wall east of the switchgear
	["gen_north", "G_GENERATOR", Vector3(70.0, DY, 60.8), 180.0, {"flush": 1}],
]
const PERK_SPOT_W: float = 1.7     # the widest machine (the Packmule wagon) ...
const PERK_SPOT_D: float = 1.2     # ... by the deepest (the Ironhide barrel): the floor every spot keeps (baked)
const PerkShuffleScript: Script = preload("res://gravelight/world/perk_shuffle.gd")

## T-226: the Core Vault's solid dressing (hidden colliders drawn by _dress_core): the installers' bench and crates in the
## east wall's south corner, the cable drums by the G ramp door, oil drums in the north-east corner. [name, min, max].
const CORE_PROPS: Array = [
	["CorePropBench", Vector3(48.15, CY, 127.6), Vector3(48.85, CY + 0.95, 129.4)],
	["CorePropCrates", Vector3(47.8, CY, 129.6), Vector3(48.85, CY + 1.6, 130.7)],
	["CorePropDrums", Vector3(47.9, CY, 105.4), Vector3(48.85, CY + 0.95, 107.0)],
	["CorePropCableDrums", Vector3(40.0, CY, 101.3), Vector3(41.3, CY + 1.2, 102.6)],
]
## T-239 (the owner: "make sure the maps feel smooth and everything looks logically placed"): every floor prop that reads
## solid IS solid. Until now most of the dressing had no collider (the ore carts, the drums and braziers, the desks, the
## bunks' foot lockers, the mess benches, the hoist motor, the lab's gurneys and cabinets, the votive racks...): a player
## and every zombie walked straight through them (gravelight/tools_src/probe_snags lists them as GHOST). Each has a hidden
## collider here ([name, low corner, high corner], built before the bake so the navmesh goes round it) and stands where
## it does not catch a player moving backwards: against a wall with the collider carried to the wall face (no pocket
## behind it), in a corner, or as one flush block with its neighbour. Small things (a lantern, a bucket, a coal heap, a
## chair pushed under its desk) stay visual. docs/u15/t239_kaltenbrunn_pass.md has the list by zone.
const SOLID_PROPS: Array = [
	# A_MINEHEAD: the spur's carts on the north wall, the crates by the winding house door, the night shift's drums on the
	# east wall, the crate and the sandbags under the Administration's balcony
	["Prop_A_SpurCarts", Vector3(12.4, 0, 0.15), Vector3(16.3, 1.15, 1.65)],
	["Prop_A_SpurCart3", Vector3(26.55, 0, 0.15), Vector3(28.65, 1.15, 1.9)],
	["Prop_A_ShedCrates", Vector3(27.0, 0, 4.25), Vector3(28.0, 1.5, 5.25)],
	["Prop_A_EastDrums", Vector3(39.18, 0, 11.92), Vector3(39.85, 0.92, 13.88)],
	["Prop_A_WestCrate", Vector3(0.15, 0, 9.9), Vector3(1.08, 0.8, 10.8)],
	["Prop_A_WestSandbags", Vector3(0.15, 0, 10.8), Vector3(0.95, 0.48, 13.6)],
	# B_RAILYARD: the two ore carts on track 3, the coal in the north-east corner
	["Prop_B_OreCarts", Vector3(56.35, 0, 34.2), Vector3(57.65, 1.3, 38.1)],
	["Prop_B_CoalHeap", Vector3(57.55, 0, 14.15), Vector3(59.85, 0.75, 16.4)],
	["Prop_B_LocoBuffers", Vector3(50.6, 0, 25.3), Vector3(54.4, 1.4, 26.0)],   # the locomotive's buffer beam, 0.7 m ahead of its body's collider
	# C_ADMIN: the safe in the lobby's north-east corner, the clerks' desks against the walls; upstairs Reinholt's desk, the
	# cabinets, the plan table and the waiting bench, Fasbender's cot in the radio room
	["Prop_C_Safe", Vector3(-1.3, 0, 8.15), Vector3(-0.15, 1.1, 9.2)],
	["Prop_C_DeskN", Vector3(-4.8, 0, 8.15), Vector3(-3.2, 0.78, 9.4)],
	["Prop_C_DeskE1", Vector3(-1.4, 0, 11.8), Vector3(-0.15, 0.78, 13.4)],
	["Prop_C_DeskE2", Vector3(-1.4, 0, 17.2), Vector3(-0.15, 0.78, 18.8)],
	["Prop_C_OfficeDesk", Vector3(-7.05, 3.8, 25.55), Vector3(-4.95, 4.58, 26.78)],
	["Prop_C_UpperCabinets", Vector3(-9.5, 3.8, 31.25), Vector3(-6.5, 5.3, 31.85)],
	["Prop_C_PlanTable", Vector3(-1.55, 3.8, 21.6), Vector3(-0.15, 4.7, 24.4)],
	["Prop_C_UpperBench", Vector3(-7.5, 3.8, 16.15), Vector3(-3.5, 4.27, 16.6)],
	["Prop_C_Cot", Vector3(-6.1, 3.8, 8.15), Vector3(-4.0, 4.35, 9.15)],
	# D_BARRACKS: the lockers on the north wall, the quartermaster's shelf, the stove in its corner (the foot lockers and
	# the mess benches are built from their loops in build_solid_props)
	["Prop_D_Lockers", Vector3(0.6, 0, 32.15), Vector3(6.55, 1.9, 32.67)],
	["Prop_D_QmShelf", Vector3(-15.85, 0, 34.5), Vector3(-15.3, 2.2, 37.5)],
	["Prop_D_Stove", Vector3(-15.85, 0, 44.5), Vector3(-14.55, 1.0, 45.85)],
	# E_LIFT: the hoist motor in the lift house's corner
	["Prop_E_HoistMotor", Vector3(27.6, 0, 53.6), Vector3(29.85, 1.4, 55.85)],
	# F_CHAPEL: the altar's steps either side of the reliquary, the four votive racks
	["Prop_F_AltarStepsW", Vector3(6.4, DY, 81.0), Vector3(10.0, DY + 0.33, 82.0)],
	["Prop_F_AltarStepsW2", Vector3(6.4, DY, 81.5), Vector3(10.0, DY + 0.66, 82.0)],
	["Prop_F_AltarStepsE", Vector3(14.0, DY, 81.0), Vector3(17.6, DY + 0.33, 82.0)],
	["Prop_F_AltarStepsE2", Vector3(14.0, DY, 81.5), Vector3(17.6, DY + 0.66, 82.0)],
	["Prop_F_VotiveW1", Vector3(-15.85, DY, 68.1), Vector3(-15.08, DY + 0.85, 69.5)],
	["Prop_F_VotiveW2", Vector3(-15.85, DY, 79.1), Vector3(-15.08, DY + 0.85, 80.5)],
	["Prop_F_VotiveE1", Vector3(39.08, DY, 64.3), Vector3(39.85, DY + 0.85, 65.7)],
	["Prop_F_VotiveE2", Vector3(39.08, DY, 84.5), Vector3(39.85, DY + 0.85, 85.9)],
	# G_GENERATOR: the drums and the crate in the south-west corner (they stood in the vault ramp's blast door)
	["Prop_G_SwDrums", Vector3(40.15, DY, 79.55), Vector3(41.95, DY + 0.95, 81.85)],
	# H_LAB: cabinets, gurneys, trolleys, the hall's crate and benches, the operating table, the coils, the cold store
	["Prop_H_Cabinet1", Vector3(62.8, DY, 82.15), Vector3(65.2, DY + 2.1, 82.7)],
	["Prop_H_Gurney1", Vector3(62.25, DY, 87.05), Vector3(64.35, DY + 0.85, 87.85)],
	["Prop_H_Trolley1", Vector3(56.1, DY, 82.15), Vector3(56.9, DY + 0.85, 82.8)],
	["Prop_H_HallCrate", Vector3(52.15, DY, 90.95), Vector3(53.05, DY + 0.8, 91.85)],
	["Prop_H_HallBench1", Vector3(64.85, DY, 91.4), Vector3(67.15, DY + 0.47, 91.85)],
	["Prop_H_HallBench2", Vector3(85.35, DY, 91.4), Vector3(87.65, DY + 0.47, 91.85)],
	["Prop_H_Cabinet2", Vector3(83.15, DY, 83.8), Vector3(83.85, DY + 2.1, 86.2)],
	["Prop_H_OpTable", Vector3(78.1, DY, 84.9), Vector3(81.1, DY + 0.97, 86.1)],
	["Prop_H_CoilN", Vector3(52.15, DY, 93.1), Vector3(52.9, DY + 1.5, 93.9)],
	["Prop_H_CoilS", Vector3(52.15, DY, 95.6), Vector3(52.9, DY + 1.5, 96.4)],
	["Prop_H_IntakeBench", Vector3(68.15, DY, 94.05), Vector3(68.6, DY + 0.47, 96.95)],
	["Prop_H_Gurney2", Vector3(92.45, DY, 97.05), Vector3(94.55, DY + 0.85, 97.85)],
	["Prop_H_Gurney3", Vector3(97.85, DY, 97.05), Vector3(99.95, DY + 0.85, 97.85)],
	["Prop_H_Fridge", Vector3(100.9, DY, 92.15), Vector3(101.85, DY + 2.0, 93.6)],
	# I_CORE: the Ledger's lectern, stood in front of the drawers
	["Prop_I_Lectern", Vector3(33.6, CY, 136.75), Vector3(34.4, CY + 1.15, 137.5)],
	# the 0.7 m slot between the Crucible and the south-east pillar (a body fitted it exactly: 11 sweeps of probe_snags
	# wedged there) is closed by the installers' crates; the alcove behind is entered from the south, 2 m wide
	["Prop_I_CrucibleGap", Vector3(45.05, CY, 125.3), Vector3(45.95, CY + 1.3, 126.0)],
]
## T-239: the round ones ([name, centre on the floor, radius, height]): a capsule slides round a drum where a box's corner
## would stop it dead. The west brazier by the Administration door, the water crane's column, the three Resonance Pylons
## (a 2.6 m lattice mast on a concrete foot that the squad ran through during its own holdout).
const SOLID_ROUND: Array = [
	["Prop_A_WestBrazier", Vector3(0.62, 0, 20.4), 0.32, 0.92],
	["Prop_A_EastBrazier", Vector3(38.86, 0, 12.9), 0.32, 0.92],
	["Prop_B_WaterCrane", Vector3(47.2, 0, 47.3), 0.3, 3.4],
	["Prop_A_Pylon", Vector3(20, 0, 21.5), 0.45, 1.0],   # (the foot and the mast's lower bay; shots pass the lattice above)
	["Prop_F_Pylon", Vector3(-2, DY, 84), 0.45, 1.0],
	["Prop_H_Pylon", Vector3(60, DY, 95), 0.45, 1.0],
]
## T-239: the Hauptschalter's dais (SwitchDais, a 0.3 m step 1.85 m out of the north wall in the Generator Hall's north
## lane) is skirted by a ramp DAIS_SKIRT wide on its three open sides: a player backing along the wall walks up and over it
## instead of stopping dead on an ankle-high edge (the worst LOW finding of probe_snags: 199 sweeps).
const DAIS_SKIRT: float = 0.55

## Ammo boxes (Update 02 section 4, T-049): [name, floor pos, yaw so local -Z faces the room]. One per zone the brief
## names, each on a bare wall 4 m+ from any perk machine or the Crucible, clear of windows, doors and the ore-cart
## track and the dressing: the Rail Yard's west wall between its two doors; the bunk room's north wall by the
## trench-gun chalk (west of the lockers); the Chapel's east wall between a pilaster and the side-altar niche; the
## Lab's south-middle (intake) room, on its east wall.
const AMMO_BOXES: Array = [
	["Yard", Vector3(20.0, 0, 31.52), 0.0],   # T-123: the spawn yard's own, on its bare south wall
	["RailYard", Vector3(40.48, 0, 32.5), -90.0], ["Barracks", Vector3(-1.6, 0, 32.48), 180.0],
	["SaltChapel", Vector3(39.43, DY, 78.5), 90.0], ["LabWing", Vector3(83.5, DY, 95.0), 90.0],
]
## T-225 (the owner: "rework the starting area on map 2"): the squad starts inside the WASCHKAUE, the miners' changing
## house built against the yard's south wall (x KAUE_X0..KAUE_X1, z KAUE_Z0..the wall; brick, a flat roof at KAUE_H under
## the 4 m wall), open to the yard through two wide doorways in its north face either side of a pier. Inside: the benches
## along the west and east walls, the lockers and the stove on the south wall, the tag board and the lamp rack, and the
## clothes baskets on their chains under the roof (every miner's clothes went up on a chain while he was below; the ones
## still hanging are the men still down there). Lit before the power by the stove and the lanterns. The four spawns
## face north out of the doorways at the headframe. Zone A_MINEHEAD, no door of its own; the headframe loop's 6 m south
## lane (z 20..26) is untouched, the lane west of it (x 0..4) keeps the ground spawn at (3, 29) and the way to the
## Administration door.
const KAUE_X0: float = 4.0
const KAUE_X1: float = 16.0
const KAUE_Z0: float = 26.0
const KAUE_H: float = 3.4
const KAUE_DOORS: Array = [[4.6, 9.0], [11.0, 15.4]]   # the two doorways' x spans in the north face (the pier x 9..11)
const KAUE_BACK: float = 4.0   # the lean-to roof meets the yard wall at its top; its eaves are the front wall's top (KAUE_H)
const KAUE_ZW: float = 31.85   # the yard wall's inner face

## T-123: the spawn yard's solid props (drawn by _dress_yard_south): [collider name, low corner, high corner].
## Built before the bake (build_yard_prop_blocks) so the navmesh goes round them. T-225: the Kaue's furniture is here
## too (benches, lockers, the stove, the lamp rack), and the brazier moved out to the lane by the Administration door.
const YARD_PROPS: Array = [
	["YardPropLockers", Vector3(4.7, 0, 31.35), Vector3(9.1, 1.9, 31.85)],
	["YardPropStove", Vector3(9.75, 0, 30.3), Vector3(10.55, 1.25, 31.85)],   # (T-239: to the wall; the pocket behind it held a player)
	["YardPropRack", Vector3(13.6, 0, 31.45), Vector3(15.3, 1.9, 31.85)],
	["YardPropSled", Vector3(16.25, 0, 29.9), Vector3(17.05, 0.55, 31.3)],   # (T-239: in the corner against the Kaue's wall; it stood 0.85 m off it)
	["YardPropTimber", Vector3(22.4, 0, 30.6), Vector3(26.6, 0.95, 31.85)],
	["YardPropSet", Vector3(27.4, 0, 31.35), Vector3(29.6, 2.6, 31.85)],
	["YardPropBench", Vector3(30.45, 0, 31.0), Vector3(32.55, 0.95, 31.85)],
	["YardPropCart", Vector3(34.0, 0, 30.2), Vector3(36.0, 1.1, 31.6)],
	["YardPropCrates", Vector3(36.6, 0, 30.9), Vector3(38.45, 0.9, 31.85)],   # (T-239: the stack's own footprint; the top crate is YardPropCratesTop)
	["YardPropCratesTop", Vector3(37.05, 0.9, 31.1), Vector3(37.75, 1.55, 31.85)],
]

## T-225: the Kaue's own benches (hidden colliders drawn by _dress_kaue), inside it along its west and east walls; the
## test's rules for them are the Kaue's (inside its walls, clear of its doorways and spawns), not T-123's wall rules.
const KAUE_PROPS: Array = [
	# (T-239: both run to the back wall. They stopped 0.95 m short of it, leaving a 0.55 m pocket in each back corner between
	# the bench's end, the wall and the lockers / the lamp rack: PAUL, 1.3 x a man, came to rest on the west bench's end
	# there in smoke_paul, off the floor at y 0.25, and could not walk out)
	["KauePropBenchW", Vector3(KAUE_X0 + 0.15, 0, 27.2), Vector3(KAUE_X0 + 0.6, 0.45, KAUE_ZW)],
	["KauePropBenchE", Vector3(KAUE_X1 - 0.6, 0, 27.2), Vector3(KAUE_X1 - 0.15, 0.45, KAUE_ZW)],
]

## The Armorer's Bench (UPDATE_04 section 6, T-068): [floor position against the wall, yaw so local -Z faces the yard].
## At the gatehouse, against its east face north of the Kar98k corner, clear of the shelf by its door.
const ARMORERS_BENCH: Array = [Vector3(12.01, 0, 8.8), -90.0]

## T-272: the north gate's opening in the yard wall (the brick pillars' inner faces; the pillars are _dress_yard's) and
## the plane its leaves hang in (inside the Gate collider, z -0.55..-0.15).
const GATE_X0: float = 17.6
const GATE_X1: float = 22.4
const GATE_Z: float = -0.45
const GATE_H: float = 3.6

## T-272: the headframe as the map's tower. The hoist house's flat roof (TowerBase, x 15..25, z 10..20, 6 m up) is the
## deck: an iron railing round its edge (three collider bars, closed all round as on Map 0's tower: the climbs and the
## zip mounts carry over it), colliders for the frame's four feet and the shaft collar in its middle (a 2.1 m walk all
## round), one ladder up the west face for the players and the dead (map01.json ladders / climb_links), and two zip
## lines from davit arms on the frame's south legs down into the yard (ZIP_LINES; map01.json ziplines).
const HF_X0: float = 15.0
const HF_X1: float = 25.0
const HF_Z0: float = 10.0
const HF_Z1: float = 20.0
const HF_DECK: float = 6.0
const HF_FOOT: float = 0.38          # the frame feet's half width (pads and colliders)
const HF_BRACE_Y: float = 8.4        # the frame's lowest braces start here: 2.4 m over the deck, over every head
const HF_LADDER: Vector3 = Vector3(14.86, 0.0, 15.0)   # Props.ladder's foot on the west face (the cornice's outer face is x 14.88)
## The zip lines: [name, the cable's top (a bracket on a davit off a south leg, HF_DECK + 2, a step outside the railing),
## the landing post's foot]. The cable's low end is ZIP_POST_H up the post; the rider is set down 0.9 m short of it.
const ZIP_POST_H: float = 2.75
const ZIP_LINES: Array = [
	["EastZip", Vector3(25.25, HF_DECK + 2.0, 18.3), Vector3(36.4, 0.0, 26.8)],   # down the east lane to the Rail Yard door's corner
	["WestZip", Vector3(14.75, HF_DECK + 2.0, 18.3), Vector3(3.6, 0.0, 22.6)],    # down the west lane to the Administration door
]

## Greybox colour keys -> material library keys (world/materials.gd).
const MAT_MAP: Dictionary = {
	"wall": "stucco", "brick": "brick", "concrete": "concrete", "salt": "halite", "rock": "rock_dark", "snow": "snow",
	"floor_wood": "floorboards", "floor_stone": "rock_floor", "metal": "iron", "roof": "roof", "furniture": "furniture",
	"stairs": "concrete", "rail": "steel", "wreck": "rust", "lab": "paint_cream", "nachtglas": "nachtglas", "pew": "furniture",
	"turbine": "machine_green",
}
## Per-node material overrides (String.match patterns, first match wins).
const MAT_RULES: Array = [
	["ChapelRoof", "halite"], ["ChapelFloor", "halite_floor"], ["ChapelN*", "concrete"], ["ChapelE*", "concrete"],
	["SaltColumn", "halite_carved"],
	["GenRoof", "concrete"], ["GenFloor", "concrete_floor"], ["SwitchDais", "steel_grate"],
	["LabRoof", "paint_cream"], ["LabFloor", "tile_floor"], ["MorgueDrawers", "steel"],
	["CoreRoof", "rock_dark"], ["CoreFloor", "rock_floor"], ["PitRim", "machine_grey"],
	["LedgerRoof", "concrete"], ["LedgerFloor", "concrete_floor"], ["LedgerCabinets", "machine_grey"],
	["LiftBayRoof", "concrete"], ["LiftBayFloor", "concrete_floor"], ["LiftFloor*", "concrete_floor"], ["LiftHouseRoof", "concrete"],
	["CorrHFloor", "rock_floor"], ["CorrHRoof", "rock_dark"], ["Ramp?Roof", "rock_dark"], ["Ramp?", "rock_floor"],
	["StairPit", "concrete_floor"], ["StairRoof", "concrete"],
	["AdminURoof", "plaster"], ["AdminPart*", "plaster_upper"], ["AdminRail", "iron"],
	["AdminNLedge", "roof"], ["BalconyLedge", "planks"],
	["BarrRoof", "planks"], ["Barr*", "planks"], ["BunkMess*", "planks"],
	["TowerBase", "concrete"], ["Closet*", "halite"],
	["KaueRoof", "concrete"], ["Kaue*", "brick"],
]
## Greybox visuals replaced by dressing (colliders stay). Also the faces of walls that coincide with a
## neighbour's wall (the neighbour's visual is kept, and the hidden side gets a lining instead).
const HIDE: Array = [
	"YardProp*",   # T-123: the yard's props are drawn by _dress_yard_south; these are their colliders
	"YardS_*", "YardW_1*", "YardW_end", "AdminGS_*", "BarrE_*", "LiftHouseN_*", "LedgerN_*",
	"Rail", "TowerLeg", "TowerHead", "SnowMound?", "Drift", "Boxcar", "Locomotive", "LocoCab", "BufferStop", "SignalBox",
	"Gate", "FilingA", "Bunk", "MessTable", "ServingLine", "Pews", "Altar", "AltarTop", "Bell", "Font", "ChandelierVis",
	"Confessional", "Turbine", "Catwalk", "Tank", "NurseryBed", "AdminStairs", "FlightA", "FlightB", "FlightC",
	"NavBlock_Ammo*", "NavBlock_ArmorersBench", "NavBlock_Crucible*", "NavBlock_Perk*", "CoreProp*", "KaueProp*", "KaueRoof", "NavBlock_Kaue*",
	"Prop_*", "AdminStairString*", "DaisSkirt",   # T-239: the solid dressing's colliders; the stair strings are drawn as panelled walls
	"HFRail*",   # T-272: the headframe deck's railing bars (drawn by _dress_headframe_deck)
]
const SODIUM: Color = Color(1.0, 0.66, 0.36)
const INCAND: Color = Color(1.0, 0.78, 0.55)
const FLOOD: Color = Color(1.0, 0.84, 0.64)    # incandescent floods: warm pools on the moon-blue snow (T-062)
const CHAPEL_LAMP: Color = Color(1.0, 0.75, 0.5)   # the salt chandeliers: warm white, so the salt reads pale
const LAB_LAMP: Color = Color(1.0, 0.84, 0.66)   # the lab's enamel pendants: a whiter, clinical incandescent
const AMBER: Color = Color(1.0, 0.52, 0.16)    # the glowing cracks in the Nachtglas (GDD 17: violet with amber cracks)
const RED: Color = Color(1.0, 0.22, 0.14)
const VIOLET: Color = Color(0.62, 0.28, 1.0)
const POWER_GAIN: float = 2.2      # power-light energy scale (the specs below are relative)
const LAMP_GAIN: float = 1.7       # always-on lamp energy scale

var map_root: Node3D
var geo: Node3D
var dress: Node3D
var gameplay: Node3D
var _count: int = 0
var _frames: int = 0
var _closets: Array = []
var _stairs: Array = []           # [x0, x1, z_low, z_high, y_low, y_high, tread key, riser key]
var _glow: Dictionary = {}        # zone -> Node3D holder of glowing (powered) parts
var _power: Array = []            # power light specs (Dictionary)
var _static_lights: Array = []    # always-on light specs (Dictionary)
var _decal_tex: Dictionary = {}
var _decals: Node3D


func _initialize() -> void:
	map_root = Node3D.new()
	map_root.name = "Map01Kaltenbrunn"
	get_root().add_child(map_root)
	geo = Node3D.new()
	geo.name = "Geometry"
	map_root.add_child(geo)
	dress = Node3D.new()   # a sibling of Geometry: the bake parses Geometry only
	dress.name = "Dressing"
	map_root.add_child(dress)
	build_surface()
	build_stairs_and_lift()
	build_chapel()
	build_generator()
	build_lab()
	build_core()
	build_closets()
	build_ammo_blocks()
	build_yard_prop_blocks()
	build_perk_blocks()
	build_core_prop_blocks()
	build_solid_props()


func _process(_delta: float) -> bool:
	_frames += 1
	if _frames < 3:
		return false
	bake_regions()
	get_root().remove_child(map_root)
	build_dressing()
	_dress_buy_lamps()
	if _audit_wall_buys() > 0:   # T-227: never save a scene with a chalk hidden behind the dressing
		push_error("gen_map01: a wall-buy is blocked; the scene was NOT saved")
		map_root.free()
		return true
	var merged: int = merge_static_meshes()
	print("merged %d static meshes into batches" % merged)
	build_lights()
	build_landscape()
	build_gameplay()
	build_reactive()
	_prune(dress)
	_prune(geo)
	_own(map_root)
	var named: int = _name_noise_textures(map_root)
	print("named %d noise textures" % named)
	var packed: PackedScene = PackedScene.new()
	var err: int = packed.pack(map_root)
	if err == OK:
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://gravelight/maps/map01_kaltenbrunn"))
		err = ResourceSaver.save(packed, OUT)
	print("Saved %s (%d boxes) err=%d" % [OUT, _count, err])
	map_root.free()
	return true


# ================================================================== helpers

func _mk(n: String, key: String) -> String:
	for r: Array in MAT_RULES:
		if n.match(str(r[0])):
			return str(r[1])
	return str(MAT_MAP.get(key, key))


func _hidden(n: String) -> bool:
	for p: String in HIDE:
		if n.match(p):
			return true
	return false


## Axis-aligned box from two corners. collide = a static collider on the "world" layer (navmesh source).
## The visual uses the shared unit box + a library material; HIDE'd names get no visual (dressing redraws them).
func box(parent: Node3D, n: String, a: Vector3, b: Vector3, mat_key: String, collide: bool = true) -> Node3D:
	var lo: Vector3 = Vector3(minf(a.x, b.x), minf(a.y, b.y), minf(a.z, b.z))
	var hi: Vector3 = Vector3(maxf(a.x, b.x), maxf(a.y, b.y), maxf(a.z, b.z))
	var size: Vector3 = hi - lo
	if size.x < 0.001 or size.y < 0.001 or size.z < 0.001:
		return null
	_count += 1
	Props.probe_geo(n, a, b, mat_key)   # (T-230: GL_PROBE_BOX names a piece seen in a render)
	var mi: MeshInstance3D = null
	if not _hidden(n):
		mi = MeshInstance3D.new()
		mi.mesh = Props.unit_box()
		mi.scale = size
		mi.material_override = Mats.get_mat(_mk(n, mat_key))
	if not collide:
		if mi == null:
			return null
		mi.name = n
		mi.position = (lo + hi) * 0.5
		parent.add_child(mi)
		return mi
	var body: StaticBody3D = StaticBody3D.new()
	body.name = n
	body.position = (lo + hi) * 0.5
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = size
	cs.shape = shape
	body.add_child(cs)
	if mi != null:
		body.add_child(mi)
	parent.add_child(body)
	return body


## Wall along X at depth z from x0..x1, y0..y1. openings: [[xa, xb, ya, yb], ...] (absolute y).
## lines: lining panels (dressing) [[side +1/-1 (face toward +Z/-Z), key, height (0 = full), thickness], ...].
func wall_x(n: String, z: float, x0: float, x1: float, y0: float, y1: float, openings: Array, mk: String, lines: Array = []) -> void:
	openings.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var cur: float = x0
	var i: int = 0
	var rects: Array = []
	for o: Array in openings:
		box(geo, "%s_%d" % [n, i], Vector3(cur, y0, z - T * 0.5), Vector3(float(o[0]), y1, z + T * 0.5), mk)
		box(geo, "%s_%db" % [n, i], Vector3(float(o[0]), y0, z - T * 0.5), Vector3(float(o[1]), float(o[2]), z + T * 0.5), mk)
		box(geo, "%s_%dt" % [n, i], Vector3(float(o[0]), float(o[3]), z - T * 0.5), Vector3(float(o[1]), y1, z + T * 0.5), mk)
		rects.append([cur, float(o[0]), y0, y1])
		rects.append([float(o[0]), float(o[1]), y0, float(o[2])])
		rects.append([float(o[0]), float(o[1]), float(o[3]), y1])
		cur = float(o[1])
		i += 1
	box(geo, n + "_end", Vector3(cur, y0, z - T * 0.5), Vector3(x1, y1, z + T * 0.5), mk)
	rects.append([cur, x1, y0, y1])
	for l: Array in lines:
		for r: Array in rects:
			_line(true, z, int(l[0]), r, y0, l)


func wall_z(n: String, x: float, z0: float, z1: float, y0: float, y1: float, openings: Array, mk: String, lines: Array = []) -> void:
	openings.sort_custom(func(p: Array, q: Array) -> bool: return float(p[0]) < float(q[0]))
	var cur: float = z0
	var i: int = 0
	var rects: Array = []
	for o: Array in openings:
		box(geo, "%s_%d" % [n, i], Vector3(x - T * 0.5, y0, cur), Vector3(x + T * 0.5, y1, float(o[0])), mk)
		box(geo, "%s_%db" % [n, i], Vector3(x - T * 0.5, y0, float(o[0])), Vector3(x + T * 0.5, float(o[2]), float(o[1])), mk)
		box(geo, "%s_%dt" % [n, i], Vector3(x - T * 0.5, float(o[3]), float(o[0])), Vector3(x + T * 0.5, y1, float(o[1])), mk)
		rects.append([cur, float(o[0]), y0, y1])
		rects.append([float(o[0]), float(o[1]), y0, float(o[2])])
		rects.append([float(o[0]), float(o[1]), float(o[3]), y1])
		cur = float(o[1])
		i += 1
	box(geo, n + "_end", Vector3(x - T * 0.5, y0, cur), Vector3(x + T * 0.5, y1, z1), mk)
	rects.append([cur, z1, y0, y1])
	for l: Array in lines:
		for r: Array in rects:
			_line(false, x, int(l[0]), r, y0, l)


## One lining panel over a wall rect [a, b, ya, yb] on the face `side` of a wall centred on `plane`.
## Panels skip the strip around a wall-buy on that face, so chalk outlines stay visible.
func _line(along_x: bool, plane: float, side: int, r: Array, y0: float, l: Array) -> void:
	var key: String = str(l[1])
	var h: float = float(l[2])
	var th: float = float(l[3])
	var ya: float = float(r[2])
	var yb: float = float(r[3])
	if h > 0.0:
		yb = minf(yb, y0 + h)
	if yb - ya < 0.02 or float(r[1]) - float(r[0]) < 0.02:
		return
	var face: float = plane + float(side) * T * 0.5
	var segs: Array = [[float(r[0]), float(r[1])]]
	for b: Array in BUYS:
		var p: Vector3 = b[1]
		var pf: float = p.z if along_x else p.x
		var pa: float = p.x if along_x else p.z
		if absf(pf - face) > 0.3 or p.y < ya - 0.8 or p.y > yb + 0.8:
			continue
		var nxt: Array = []
		for s: Array in segs:
			if pa + 0.9 <= float(s[0]) or pa - 0.9 >= float(s[1]):
				nxt.append(s)
				continue
			if pa - 0.9 > float(s[0]):
				nxt.append([float(s[0]), pa - 0.9])
			if pa + 0.9 < float(s[1]):
				nxt.append([pa + 0.9, float(s[1])])
		segs = nxt
	for s: Array in segs:
		if float(s[1]) - float(s[0]) < 0.02:
			continue
		if along_x:
			Props.block(dress, Vector3(float(s[0]), ya, face), Vector3(float(s[1]), yb, face + float(side) * th), key)
		else:
			Props.block(dress, Vector3(face, ya, float(s[0])), Vector3(face + float(side) * th, yb, float(s[1])), key)


## Rectangular room shell (4 walls), openings per side: {"n": [...], "s": [...], "w": [...], "e": [...]}.
## lin / lout: linings on the inner / outer faces, [[key, height (0 = full), thickness], ...].
func room(n: String, x0: float, x1: float, z0: float, z1: float, y0: float, y1: float, op: Dictionary, mk: String, roof: bool,
		floor_mk: String = "", lin: Array = [], lout: Array = []) -> void:
	wall_x(n + "N", z0, x0 - T * 0.5, x1 + T * 0.5, y0, y1, op.get("n", []), mk, _sides(lin, lout, 1))
	wall_x(n + "S", z1, x0 - T * 0.5, x1 + T * 0.5, y0, y1, op.get("s", []), mk, _sides(lin, lout, -1))
	wall_z(n + "W", x0, z0, z1, y0, y1, op.get("w", []), mk, _sides(lin, lout, 1))
	wall_z(n + "E", x1, z0, z1, y0, y1, op.get("e", []), mk, _sides(lin, lout, -1))
	if roof:
		box(geo, n + "Roof", Vector3(x0 - T * 0.5, y1, z0 - T * 0.5), Vector3(x1 + T * 0.5, y1 + 0.3, z1 + T * 0.5), "roof")
	if floor_mk != "":
		box(geo, n + "Floor", Vector3(x0, y0 - 0.5, z0), Vector3(x1, y0, z1), floor_mk)


func _sides(lin: Array, lout: Array, inner: int) -> Array:
	var out: Array = []
	for l: Array in lin:
		out.append([inner, l[0], l[1], l[2]])
	for l2: Array in lout:
		out.append([-inner, l2[0], l2[1], l2[2]])
	return out


## Window opening helper: [a, b, sill_y, top_y] around center c on a floor at y.
func win(c: float, y: float) -> Array:
	return [c - 0.8, c + 0.8, y + SILL, y + WTOP]


func door(c: float, y: float, w: float = 2.6) -> Array:
	return [c - w * 0.5, c + w * 0.5, y, y + DOOR_H]


## Ramp along Z between two heights (top surface follows the line between the endpoints).
func ramp_z(n: String, x0: float, x1: float, z_low: float, z_high: float, y_low: float, y_high: float,
		treads: String = "", risers: String = "") -> void:
	var run: float = absf(z_high - z_low)
	var rise: float = y_high - y_low
	var length: float = sqrt(run * run + rise * rise)
	var dir: float = signf(z_high - z_low)
	var basis: Basis = Basis(Vector3.RIGHT, -atan2(rise, run) * dir)
	var mid: Vector3 = Vector3((x0 + x1) * 0.5, (y_low + y_high) * 0.5, (z_low + z_high) * 0.5)
	var body: StaticBody3D = StaticBody3D.new()
	body.name = n
	body.collision_layer = 1
	body.transform = Transform3D(basis, mid - (basis * Vector3.UP) * 0.1)
	var cs: CollisionShape3D = CollisionShape3D.new()
	var shape: BoxShape3D = BoxShape3D.new()
	shape.size = Vector3(absf(x1 - x0), 0.2, length)
	cs.shape = shape
	body.add_child(cs)
	if not _hidden(n):
		var mi: MeshInstance3D = MeshInstance3D.new()
		mi.mesh = Props.unit_box()
		mi.scale = shape.size
		mi.material_override = Mats.get_mat(_mk(n, "stairs"))
		body.add_child(mi)
	geo.add_child(body)
	_count += 1
	if treads != "":
		_stairs.append([x0, x1, z_low, z_high, y_low, y_high, treads, risers])


## A closet behind a depths/upper window so window zombies have floor to stand on.
func closet(window_pos: Vector3, yaw_deg: float) -> void:
	_closets.append([window_pos, yaw_deg])


## T-239: every code-built NoiseTexture2D a material in the scene uses gets a scene id made from what it is (its noise and
## its colour ramp), so the id is the same after every regeneration. The look pass keys its per-texture fixes
## (data/look/_materials.json tex_fix, written by tools/look/material_audit) by "<scene>::<id>": with the ids the saver
## hands out those keys went stale at each regeneration, and where an old id came back on another texture that texture
## took the other's fix (the pit-prop timber, "pine", took a red paint's 0.07 saturation: grey bunks, mess benches and
## pit props on the owner's renderer, bright green ones in the WSL captures). Returns how many it named.
func _name_noise_textures(root: Node) -> int:
	var seen: Dictionary = {}
	var used: Dictionary = {}
	for n: Node in root.find_children("*", "GeometryInstance3D", true, false):
		var mats: Array = []
		var gi: GeometryInstance3D = n as GeometryInstance3D
		if gi.material_override != null:
			mats.append(gi.material_override)
		if gi is MeshInstance3D and (gi as MeshInstance3D).mesh != null:
			var mesh: Mesh = (gi as MeshInstance3D).mesh
			for s: int in mesh.get_surface_count():
				mats.append((gi as MeshInstance3D).get_surface_override_material(s))
				mats.append(mesh.surface_get_material(s))
		for m: Variant in mats:
			if not (m is BaseMaterial3D):
				continue
			for prop: String in ["albedo_texture", "normal_texture", "roughness_texture", "detail_albedo", "emission_texture"]:
				var t: Variant = (m as BaseMaterial3D).get(prop)
				if not (t is NoiseTexture2D) or seen.has(t):
					continue
				seen[t] = true
				var nt: NoiseTexture2D = t
				var sig: String = "%d|%d|%s|%s" % [nt.width, nt.height, str(nt.as_normal_map), str(nt.bump_strength)]
				if nt.noise is FastNoiseLite:
					var fn: FastNoiseLite = nt.noise
					sig += "|%d|%d|%s|%d|%d|%s|%d" % [fn.seed, fn.noise_type, str(fn.frequency), fn.fractal_octaves, fn.cellular_return_type,
						str(fn.cellular_jitter), fn.cellular_distance_function]
				if nt.color_ramp != null:
					sig += "|" + str(nt.color_ramp.offsets) + str(nt.color_ramp.colors)
				var id: String = "NoiseTexture2D_m1%s" % sig.md5_text().substr(0, 8)
				while used.has(id):
					id += "x"
				used[id] = true
				nt.resource_scene_unique_id = id
	return used.size()


func _own(n: Node) -> void:
	for c: Node in n.get_children():
		if c.owner == null:
			c.owner = map_root
		_own(c)


## Dressing shorthands.
func B(a: Vector3, b: Vector3, key: String, shadows: bool = true) -> MeshInstance3D:
	return Props.block(dress, a, b, key, shadows)


func OB(c: Vector3, size: Vector3, key: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return Props.obox(dress, c, size, key, rot)


func CYL(c: Vector3, r: float, h: float, key: String, rot: Vector3 = Vector3.ZERO) -> MeshInstance3D:
	return Props.cyl(dress, c, r, h, key, rot)


func _noshadow(mi: GeometryInstance3D) -> void:
	if mi != null:
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _label(text: String, pos: Vector3, yaw: float, size: int = 40, color: Color = Color(0.85, 0.82, 0.72, 0.85), parent: Node3D = null) -> void:
	var l: Label3D = Label3D.new()
	l.text = text
	l.font_size = size
	l.pixel_size = 0.004
	l.modulate = color
	l.outline_size = 0
	l.position = pos
	l.rotation.y = deg_to_rad(yaw)
	SurfaceText.apply(l)   # T-247: the surface look (period face, lit, toned down)
	(parent if parent != null else dress).add_child(l)


# ================================================================== surface (y = 0)

func build_surface() -> void:
	# Ground: the surface play area, with no slab over the lift shaft / stair house.
	box(geo, "Ground", Vector3(-40, -0.5, -25), Vector3(100, 0, 46), "snow")
	box(geo, "GroundS1", Vector3(-4, -0.5, 46), Vector3(20, 0, 52), "snow")
	box(geo, "GroundS2", Vector3(30, -0.5, 46), Vector3(46, 0, 58), "snow")
	box(geo, "GroundS3", Vector3(46, -0.5, 46), Vector3(62, 0, 52), "snow")
	# A_MINEHEAD yard walls (4 m brick, open sky)
	# T-272: the north gate is a real gateway now (GATE_X0..GATE_X1, the pillars' inner faces), for the round-25 Sherman
	# (map01.json sherman_event). Its collider (Gate) stays shut across it for ever, so nobody leaves the yard and the bake
	# is the same with the leaves open or shut; the leaves are YardGate's drawing (_build_yard_gate, yard_gate.gd)
	room("Yard", 0, 40, 0, 32, 0, 4.0, {
		"n": [win(8, 0), win(32, 0), [GATE_X0, GATE_X1, 0.0, 4.0]],
		"w": [win(4, 0), door(25, 0)],
		"e": [win(7, 0), door(25, 0)],
	}, "brick", false)
	box(geo, "Gate", Vector3(GATE_X0 - 0.1, 0, -0.55), Vector3(GATE_X1 + 0.1, 4.5, -0.15), "metal")
	box(geo, "Gatehouse", Vector3(4, 0, 4), Vector3(12, 3.5, 10), "brick")
	box(geo, "CoalShed", Vector3(28, 0, 4), Vector3(38, 3.0, 10), "brick")
	box(geo, "TowerBase", Vector3(15, 0, 10), Vector3(25, 6, 20), "concrete")
	for corner: Vector2 in [Vector2(15.5, 10.5), Vector2(24.5, 10.5), Vector2(15.5, 19.5), Vector2(24.5, 19.5)]:
		box(geo, "TowerLeg", Vector3(corner.x - 0.4, 6, corner.y - 0.4), Vector3(corner.x + 0.4, 28, corner.y + 0.4), "metal", false)
	box(geo, "TowerHead", Vector3(15, 26, 10), Vector3(25, 29, 20), "metal", false)
	build_headframe_deck()
	box(geo, "SnowMound1", Vector3(35, 0, 1), Vector3(39, 0.4, 5), "snow", false)
	box(geo, "SnowMound2", Vector3(1, 0, 27), Vector3(3.7, 0.4, 31), "snow", false)   # (short of the Kaue's west wall, T-225)
	build_kaue()
	# C_ADMIN (x -16..0, z 8..32): ground floor 0..3.5, upper 3.8..7. Plaster + wainscot inside, a plinth outside.
	room("AdminG", -16, 0, 8, 32, 0, 3.5, {
		"n": [win(-8, 0)],
		"e": [door(25, 0)],
		"s": [door(-8, 0)],
	}, "wall", false, "", [["plaster", 0.0, 0.012], ["wainscot", 1.1, 0.025]], [["concrete", 0.6, 0.05]])
	room("AdminU", -16, 0, 8, 32, 3.8, 7.0, {
		"n": [win(-8, 3.8)],
		"e": [win(14, 3.8)],
	}, "wall", true, "", [["plaster_upper", 0.0, 0.012], ["wainscot", 1.0, 0.025]])
	# upper floor slab with a stairwell hole (x -15..-12, z 21..28)
	box(geo, "AdminSlab1", Vector3(-16, 3.5, 8), Vector3(0, 3.8, 21), "floor_wood")
	box(geo, "AdminSlab2", Vector3(-12, 3.5, 21), Vector3(0, 3.8, 28), "floor_wood")
	box(geo, "AdminSlab3", Vector3(-16, 3.5, 28), Vector3(0, 3.8, 32), "floor_wood")
	ramp_z("AdminStairs", -15.2, -12.2, 28.0, 21.0, 0.0, 3.8, "furniture", "beam")
	box(geo, "AdminRail", Vector3(-12.2, 3.8, 21), Vector3(-12.0, 4.8, 27.5), "metal")
	# UPDATE 07 QA (T-107): closed stair strings on both sides of the Admin stairs. The bake used to run the navmesh
	# over the ramp's low east edge (0.27 m at z 27.5, under max_climb), so paths entered the stairs from the side
	# and a bot stood against the ramp's face for minutes ("lost 956 s" at (-11.8, 0, 27.4)); with the strings the
	# navmesh enters the stairs only at their foot and head.
	box(geo, "AdminStairStringE", Vector3(-12.25, 0, 21.0), Vector3(-12.05, 3.5, 28.3), "furniture")
	box(geo, "AdminStairStringW", Vector3(-15.35, 0, 21.0), Vector3(-15.15, 3.5, 28.3), "furniture")
	box(geo, "Switchboard", Vector3(-6, 0, 29.5), Vector3(-1, 2.2, 31.6), "furniture")
	box(geo, "FilingA", Vector3(-15.6, 0, 9), Vector3(-14.3, 1.6, 10.45), "furniture")   # (T-226: one cabinet; Ledger Lager stood inside the second since T-141)
	wall_x("AdminPart", 16.0, -16, -2.5, 3.8, 7.0, [door(-9, 3.8, 1.6)], "wall", [[1, "wainscot", 1.0, 0.025], [-1, "wainscot", 1.0, 0.025]])
	box(geo, "RadioDesk", Vector3(-15.5, 3.8, 9), Vector3(-13, 4.6, 12), "furniture")
	# balcony ledge in the yard (zombies climb onto it to reach the upper east window)
	box(geo, "BalconyLedge", Vector3(0.15, 3.5, 12), Vector3(2.6, 3.8, 16), "roof")
	box(geo, "AdminNLedge", Vector3(-10, 3.5, 5.5), Vector3(-6, 3.8, 7.85), "roof")
	# B_RAILYARD (x 40..60, z 14..48), open sky
	room("Rail", 40, 60, 14, 48, 0, 4.0, {
		"n": [win(45, 0), win(55, 0)],
		"s": [win(50, 0)],
		"w": [door(25, 0), door(40, 0)],
	}, "brick", false)
	for x: float in [43.3, 44.7, 51.3, 52.7]:
		box(geo, "Rail", Vector3(x - 0.06, 0, 14.2), Vector3(x + 0.06, 0.12, 47.8), "rail", false)
	box(geo, "Boxcar", Vector3(55.5, 0, 18), Vector3(58.5, 3.4, 30), "wreck")
	box(geo, "Locomotive", Vector3(50.5, 0, 26), Vector3(54.5, 3.8, 40), "metal")
	box(geo, "LocoCab", Vector3(50.5, 3.8, 36), Vector3(54.5, 4.8, 40), "metal", false)
	box(geo, "BufferStop", Vector3(42.5, 0, 47), Vector3(45.5, 1.0, 47.8), "metal")
	box(geo, "SignalBox", Vector3(57.5, 0, 44.5), Vector3(59.8, 1.0, 47.8), "wall")
	# (T-239: drawn only, and 0.3 m deep. As a collider it was a 10 cm board at hip height standing 0.5 m into the 3 m lane
	# between the gatehouse and the headframe, beside the Armorer's Bench: 39 sweeps of probe_snags stopped on it)
	box(geo, "GatehouseShelf", Vector3(12.0, 0.9, 6.4), Vector3(12.3, 1.0, 7.6), "furniture", false)
	# D_BARRACKS & MESS (x -16..40, z 32..46): timber hut, plank-lined inside
	room("Barr", -16, 40, 32, 46, 0, 4.0, {
		"n": [door(-8, 0)],
		"w": [win(39, 0)],
		"s": [win(-2, 0), win(14, 0), door(-10, 0), door(25, 0)],
		"e": [door(40, 0)],
	}, "wall", true, "", [["planks", 0.0, 0.012]])
	# the Yard's south wall coincides with the Barracks' north wall from x 0..40 (its visual is hidden).
	wall_z("BunkMess", 8.0, 32, 46, 0, 4.0, [[38.0, 41.0, 0.0, 2.6]], "wall")
	for bx: float in [-11.5, -6.0, -0.5, 4.0]:
		box(geo, "Bunk", Vector3(bx, 0, 40), Vector3(bx + 2.0, 1.8, 44), "furniture")
	for i: int in 3:
		box(geo, "MessTable", Vector3(12 + i * 8, 0, 37), Vector3(17 + i * 8, 0.8, 38.5), "furniture")
	box(geo, "ServingLine", Vector3(30, 0, 44.6), Vector3(38, 1.0, 45.6), "furniture")
	# E_LIFT house (x 20..30, z 46..56), floor with the shaft hole (x 23..27, z 49..53)
	room("LiftHouse", 20, 30, 46, 56, 0, 6.0, {"n": [door(25, 0)], "e": [win(51, 0)]}, "brick", true, "", [["brick", 0.0, 0.012]])
	box(geo, "LiftFloorN", Vector3(20, -0.5, 46), Vector3(30, 0, 49), "concrete")
	box(geo, "LiftFloorS", Vector3(20, -0.5, 53), Vector3(30, 0, 56), "concrete")
	box(geo, "LiftFloorW", Vector3(20, -0.5, 49), Vector3(23, 0, 53), "concrete")
	box(geo, "LiftFloorE", Vector3(27, -0.5, 49), Vector3(30, 0, 53), "concrete")
	# drifts outside the yard for silhouette
	box(geo, "Drift", Vector3(-30, 0, -10), Vector3(-20, 1.2, 0), "snow", false)


## T-272: the headframe deck's colliders (HF_*): the railing's three bars on each edge (drawn by _dress_headframe_deck),
## the frame's four feet up to over head height, the shaft collar, and the zip lines' landing posts.
func build_headframe_deck() -> void:
	var y: float = HF_DECK
	var c: Array = [Vector3(HF_X0 + 0.05, 0, HF_Z0 + 0.05), Vector3(HF_X1 - 0.05, 0, HF_Z0 + 0.05), Vector3(HF_X1 - 0.05, 0, HF_Z1 - 0.05), Vector3(HF_X0 + 0.05, 0, HF_Z1 - 0.05)]
	for k: int in 4:
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 4]
		for r: Array in [[0.06, 0.06, 0.12], [0.55, 0.04, 0.04], [1.05, 0.06, 0.07]]:   # [centre height over the deck, width, height]
			var hy: float = y + float(r[0])
			var hw: float = float(r[1]) * 0.5
			var hh: float = float(r[2]) * 0.5
			box(geo, "HFRail_%d%s" % [k, ["L", "M", "T"][int(r[0] * 2.0)]], Vector3(minf(a.x, b.x) - hw, hy - hh, minf(a.z, b.z) - hw), Vector3(maxf(a.x, b.x) + hw, hy + hh, maxf(a.z, b.z) + hw), "metal")
	for fx: float in [15.5, 24.5]:
		for fz: float in [10.5, 19.5]:
			box(geo, "Prop_A_FrameFoot_%s%s" % ["W" if fx < 20.0 else "E", "N" if fz < 15.0 else "S"], Vector3(fx - HF_FOOT, y, fz - HF_FOOT), Vector3(fx + HF_FOOT, HF_BRACE_Y, fz + HF_FOOT), "metal")
	box(geo, "Prop_A_ShaftCollar", Vector3(17.2, y, 12.2), Vector3(22.8, y + 0.5, 17.8), "metal")
	for zl: Array in ZIP_LINES:
		var zp: Vector3 = zl[2]
		box(geo, "ZipPost_" + str(zl[0]), zp + Vector3(-0.12, 0, -0.12), zp + Vector3(0.12, ZIP_POST_H + 0.15, 0.12), "metal")


# ================================================================== maintenance stairs + lift shaft

func build_stairs_and_lift() -> void:
	# Stair house x -16..-4, z 46..60, from y 0 down to -12 in three switchback flights.
	wall_z("StairW", -16.0, 46, 60, DY, 4.0, [], "concrete", [[1, "paint_green", 1.4, 0.015]])
	wall_z("StairE", -4.0, 46, 60, DY, 4.0, [], "concrete", [[-1, "paint_green", 1.4, 0.015]])
	wall_x("StairS", 60.0, -16, -4, DY, 4.0, [door(-12, DY, 3.0)], "concrete", [[-1, "paint_green", 1.4, 0.015]])
	box(geo, "StairRoof", Vector3(-16.2, 4.0, 46), Vector3(-3.8, 4.3, 60.2), "roof")
	wall_x("StairN", 46.0, -16, -4, DY, -0.5, [], "concrete", [[1, "paint_green", 1.4, 0.015]])
	box(geo, "StairPit", Vector3(-12.1, DY - 0.5, 48), Vector3(-4, DY, 54), "concrete")
	box(geo, "StairTop", Vector3(-16, -0.5, 46), Vector3(-4, 0, 48), "concrete")
	ramp_z("FlightA", -15.7, -12.3, 54.0, 48.0, -4.0, 0.0, "concrete", "concrete")
	box(geo, "Landing1", Vector3(-16, -4.5, 54), Vector3(-4, -4.0, 57), "concrete")
	ramp_z("FlightB", -9.0, -5.0, 48.0, 54.0, -8.0, -4.0, "concrete", "concrete")
	box(geo, "Landing2", Vector3(-16, -8.5, 46), Vector3(-4, -8.0, 48), "concrete")
	ramp_z("FlightC", -15.7, -12.3, 54.0, 48.0, DY, -8.0, "concrete", "concrete")
	box(geo, "Landing3", Vector3(-16, DY - 0.5, 54), Vector3(-4, DY, 60), "concrete")
	# Rails keep players from dropping off the landings into the stairwell void.
	box(geo, "Wall_A_C", Vector3(-12.3, DY, 48), Vector3(-12.1, -4.5, 54), "concrete")
	# Lift shaft (x 22.8..27.2, z 48.8..53.2) from -12 to 0, and the arrival bay south into the Chapel.
	wall_z("ShaftW", 22.7, 48.8, 53.2, DY, -0.5, [], "concrete")
	wall_z("ShaftE", 27.3, 48.8, 53.2, DY, -0.5, [], "concrete")
	wall_x("ShaftN", 48.7, 22.7, 27.3, DY, -0.5, [], "concrete")
	room("LiftBay", 21, 29, 53.2, 60, DY, DY + 3.5, {"n": [[23.0, 27.0, DY, DY + 3.5]], "s": [door(25, DY, 4.0)]}, "concrete", true, "concrete",
		[["paint_green", 1.4, 0.015]])
	wall_x("ShaftS", 53.2, 22.7, 27.3, DY + 3.5, -0.5, [], "concrete")
	box(geo, "ShaftPit", Vector3(21, DY - 1.5, 48.8), Vector3(29, DY - 1.0, 53.2), "concrete")


# ================================================================== F_CHAPEL (y -12)

func build_chapel() -> void:
	var y: float = DY
	# The N and E walls coincide with the stair house / lift bay / Generator walls (concrete); every inner
	# face is lined with dressed salt.
	room("Chapel", -16, 40, 60, 90, y, y + 14.0, {
		"n": [door(-12, y, 3.0), door(25, y, 4.0), win(8, y)],
		"w": [win(72, y)],
		"s": [win(-6, y), win(32, y), door(20, y, 4.0)],
		"e": [door(72, y)],
	}, "salt", true, "salt", [["halite", 0.0, 0.03]])
	for bx: float in [-10.0, 2.0, 14.0, 26.0]:
		box(geo, "Pews", Vector3(bx, y, 64), Vector3(bx + 8, y + 0.9, 78), "pew")
	box(geo, "Altar", Vector3(6, y, 82), Vector3(18, y + 1.0, 88), "salt")
	box(geo, "AltarTop", Vector3(10, y + 1.0, 84), Vector3(14, y + 1.6, 86), "salt", false)
	box(geo, "Bell", Vector3(11, y + 9.5, 84), Vector3(13, y + 12, 86), "metal", false)
	box(geo, "Font", Vector3(11.4, y, 61.2), Vector3(12.6, y + 1.0, 62.4), "salt")
	for x: float in [-4.0, 10.0, 24.0, 34.0]:
		box(geo, "SaltColumn", Vector3(x - 0.7, y, 79.5), Vector3(x + 0.7, y + 14.0, 80.9), "salt")
	for cz: float in [66.0, 71.0, 76.0]:
		box(geo, "ChandelierVis", Vector3(11.0, y + 8.5, cz - 1.0), Vector3(13.0, y + 10.0, cz + 1.0), "salt", false)
	box(geo, "Confessional", Vector3(-16, y, 81), Vector3(-14.6, y + 2.5, 84.4), "pew")
	closet(Vector3(-16, y, 72), 90.0)
	closet(Vector3(-6, y, 90), 180.0)
	closet(Vector3(32, y, 90), 180.0)
	closet(Vector3(8, y, 60), 0.0)


# ================================================================== G_GENERATOR (y -12)

func build_generator() -> void:
	var y: float = DY
	room("Gen", 40, 84, 60, 82, y, y + 10.0, {
		"n": [win(52, y), win(76, y)],
		"s": [door(44.5, y, 5.0), door(60, y)],
		"w": [door(72, y)],
	}, "concrete", true, "concrete", [["black_paint", 1.56, 0.01], ["paint_green", 1.5, 0.02]])
	for tx: float in [45.0, 58.0, 71.0]:
		box(geo, "Turbine", Vector3(tx, y, 67), Vector3(tx + 9, y + 5.0, 73), "turbine")
	box(geo, "Catwalk", Vector3(44, y + 5.5, 74), Vector3(81, y + 5.7, 75.5), "metal", false)
	box(geo, "SwitchDais", Vector3(44.5, y, 60.15), Vector3(48.5, y + 0.3, 62.0), "metal")
	box(geo, "Workbench", Vector3(40.3, y, 60.3), Vector3(43.0, y + 1.0, 62.0), "furniture")
	box(geo, "ForemanDesk", Vector3(80.5, y, 60.4), Vector3(83.6, y + 0.9, 62.0), "furniture")
	closet(Vector3(52, y, 60), 0.0)
	closet(Vector3(76, y, 60), 0.0)


# ================================================================== H_LAB (y -12)

func build_lab() -> void:
	var y: float = DY
	var h: float = y + 3.5
	var tiles_in: Array = [["tile_wall", 1.6, 0.015]]
	# Outer shell x 52..102, z 82..98. The north wall is shared with the Generator for x 52..84.
	wall_x("LabN", 82.0, 84, 102 + T * 0.5, y, h, [win(93, y)], "lab", [[1, tiles_in[0][0], 1.6, 0.015]])
	wall_x("LabS", 98.0, 52 - T * 0.5, 102 + T * 0.5, y, h, [win(56, y), door(74, y, 4.0)], "lab", [[-1, "tile_wall", 1.6, 0.015]])
	wall_z("LabW", 52.0, 82, 98, y, h, [], "lab", [[1, "tile_wall", 1.6, 0.015]])
	wall_z("LabE", 102.0, 82, 98, y, h, [win(85, y), win(95, y)], "lab", [[-1, "tile_wall", 1.6, 0.015]])
	box(geo, "LabRoof", Vector3(52, h, 82), Vector3(102, h + 0.3, 98), "roof")
	box(geo, "LabFloor", Vector3(52, y - 0.5, 82), Vector3(102, y, 98), "lab")
	# Rooms: north row z 82..88, hall z 88..92, south row z 92..98
	var both: Array = [[1, "tile_wall", 1.6, 0.015], [-1, "tile_wall", 1.6, 0.015]]
	wall_x("LabHallN", 88.0, 52, 102, y, h, [door(60, y), door(76, y), door(93, y)], "lab", both.duplicate(true))
	wall_x("LabHallS", 92.0, 52, 102, y, h, [door(60, y), door(76, y), door(93, y)], "lab", both.duplicate(true))
	for x: float in [68.0, 84.0]:
		wall_z("LabRoomN", x, 82, 88, y, h, [], "lab", both.duplicate(true))
		wall_z("LabRoomS", x, 92, 98, y, h, [], "lab", both.duplicate(true))
	for tz: Array in [[52.5, 83.0], [52.5, 85.5], [65.5, 83.0]]:
		box(geo, "Tank", Vector3(float(tz[0]), y, float(tz[1])), Vector3(float(tz[0]) + 2.0, y + 2.6, float(tz[1]) + 2.0), "nachtglas", true)
	box(geo, "FasbenderBench", Vector3(70, y, 82.4), Vector3(74, y + 1.0, 83.6), "furniture")
	# (T-239: a child's cot, 2.0 x 1.1 m with its rail at 1.0 m; the greybox was a 4 x 2.5 m slab and the bars a cage round it)
	box(geo, "NurseryBed", Vector3(87.0, y, 82.3), Vector3(89.0, y + 1.0, 83.4), "furniture")
	box(geo, "IntakeBoard", Vector3(77.5, y + 1.0, 97.6), Vector3(83.5, y + 2.8, 97.8), "furniture", false)
	box(geo, "MorgueDrawers", Vector3(85, y, 93), Vector3(88.5, y + 2.5, 97.6), "metal")
	box(geo, "NurseryDresser", Vector3(99, y, 86), Vector3(101.5, y + 1.0, 87.6), "furniture")
	box(geo, "IntakeTable", Vector3(70, y, 93), Vector3(72.5, y + 0.9, 94.5), "furniture")
	closet(Vector3(93, y, 82), 0.0)
	closet(Vector3(102, y, 85), -90.0)
	closet(Vector3(102, y, 95), -90.0)
	closet(Vector3(56, y, 98), 180.0)


# ================================================================== I_CORE (y -18) and its three ramps

func build_core() -> void:
	var y: float = CY
	room("Core", 19, 49, 101, 131, y, y + 12.0, {
		"n": [door(20, y, 4.0), door(44.5, y, 5.0)],
		"e": [door(115, y, 4.0)],
		"s": [door(34, y, 4.0)],
	}, "rock", true, "floor_stone")
	# pit with a railing wall and the Nachtglas heart above it. "Geometry/Heart" is a plain Node3D (the
	# Requiem ending scales it away); the dressing pass hangs the crystal heart under it.
	box(geo, "PitRim", Vector3(29, y, 111), Vector3(39, y + 1.1, 121), "metal")
	var heart: Node3D = Node3D.new()
	heart.name = "Heart"
	heart.position = Vector3(34, y + 7, 116)
	heart.set_meta("keep", true)
	geo.add_child(heart)
	_count += 1
	for c: Vector2 in [Vector2(23, 105), Vector2(45, 105), Vector2(23, 127), Vector2(45, 127)]:
		box(geo, "Pillar", Vector3(c.x - 1, y, c.y - 1), Vector3(c.x + 1, y + 12, c.y + 1), "rock")
	room("Ledger", 28, 40, 131, 139, y, y + 5.0, {"n": [door(34, y, 4.0)]}, "concrete", true, "concrete", [["concrete", 0.0, 0.012]])
	box(geo, "LedgerCabinets", Vector3(29, y, 137.5), Vector3(39, y + 2.6, 138.7), "metal")
	# F ramp: Chapel crypt (z 90, y -12) -> Core north (z 101, y -18)
	wall_z("RampFW", 17.5, 90, 101, y, DY + 3.0, [], "rock")
	wall_z("RampFE", 22.5, 90, 101, y, DY + 3.0, [], "rock")
	box(geo, "RampFRoof", Vector3(17.5, DY + 3.0, 90), Vector3(22.5, DY + 3.3, 101), "roof")
	ramp_z("RampF", 18.0, 22.0, 101.0, 90.0, y, DY)
	# (2026-11-12: the ramp runs 1.5 m west of the Core's west wall at x 19; its foot left a slit there into the void)
	wall_x("RampFFoot", 101.0, 17.35, 19.0, y, DY + 3.0, [], "rock")
	# G ramp: Generator south (z 82, y -12) -> Core north (z 101)
	wall_z("RampGW", 41.5, 82, 101, y, DY + 3.0, [], "rock")
	wall_z("RampGE", 47.5, 82, 101, y, DY + 3.0, [], "rock")
	box(geo, "RampGRoof", Vector3(41.5, DY + 3.0, 82), Vector3(47.5, DY + 3.3, 101), "roof")
	ramp_z("RampG", 42.0, 47.0, 101.0, 82.0, y, DY)
	# H ramp: Lab south (z 98, y -12) -> (z 112, y -18), then west along z 112..118 into the Core east door
	wall_z("RampHW", 71.5, 98, 112, y, DY + 3.0, [], "rock")
	wall_z("RampHE", 76.5, 98, 118, y, DY + 3.0, [], "rock")
	box(geo, "RampHRoof", Vector3(71.5, DY + 3.0, 98), Vector3(76.5, DY + 3.3, 112), "roof")
	ramp_z("RampH", 72.0, 76.0, 112.0, 98.0, y, DY)
	wall_x("CorrHN", 112.0, 49, 71.5, y, y + 3.5, [], "rock")
	wall_x("CorrHS", 118.0, 49, 76.5, y, y + 3.5, [], "rock")
	box(geo, "CorrHFloor", Vector3(49, y - 0.5, 112), Vector3(76.5, y, 118), "floor_stone")
	box(geo, "CorrHRoof", Vector3(49, y + 3.5, 112), Vector3(76.5, y + 3.8, 118), "roof")
	# 2026-11-12 (the owner's screenshot: a mine tunnel ending in "a box of sky"): the H ramp's roof is at DY + 3 and the
	# corridor's at y + 3.5, 5.5 m lower; nothing closed the step between them where the ramp meets the corridor (z 112),
	# so from the ramp and the corridor's east end you looked over the corridor's roof into the void and the sky dome.
	# A rock header wall fills it (found by tools: drawn-geometry rays from every walkable point, see DECISIONS T-241).
	wall_x("RampHHead", 112.0, 71.5, 76.5, y + 3.5, DY + 3.0, [], "rock")


func build_closets() -> void:
	for c: Array in _closets:
		var p: Vector3 = c[0]
		var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(c[1])))
		var out_dir: Vector3 = basis * Vector3(0, 0, -1)
		var side: Vector3 = basis * Vector3(1, 0, 0)
		var center: Vector3 = p + out_dir * 1.5
		var half_side: Vector3 = side.abs() * 1.4
		var half_out: Vector3 = out_dir.abs() * 1.4
		var lo: Vector3 = center - half_side - half_out
		var hi: Vector3 = center + half_side + half_out
		box(geo, "ClosetFloor", Vector3(lo.x, p.y - 0.5, lo.z), Vector3(hi.x, p.y, hi.z), "rock")
		box(geo, "ClosetRoof", Vector3(lo.x, p.y + 3.0, lo.z), Vector3(hi.x, p.y + 3.3, hi.z), "rock")
		# back wall and two side walls
		var back: Vector3 = p + out_dir * 2.9
		box(geo, "ClosetBack", back - half_side + Vector3(0, 0, 0) - out_dir.abs() * 0.15 + Vector3(0, p.y - back.y, 0),
			back + half_side + out_dir.abs() * 0.15 + Vector3(0, 3.0, 0), "rock")
		for s: float in [-1.0, 1.0]:
			var sp: Vector3 = center + side * 1.4 * s
			box(geo, "ClosetSide", sp - half_out - side.abs() * 0.15 + Vector3(0, p.y - sp.y, 0),
				sp + half_out + side.abs() * 0.15 + Vector3(0, 3.0, 0), "rock")


## T-123: the yard props' hidden colliders (YARD_PROPS), in the Geometry the bake parses.
func build_yard_prop_blocks() -> void:
	for yp: Array in YARD_PROPS + KAUE_PROPS:
		box(geo, str(yp[0]), yp[1], yp[2], "furniture")


## T-226: the perk machines' footprints as hidden colliders (they make their own runtime bodies after the bake), so the
## navmesh goes round them instead of into them (T-027 on Map 0); capped under the agent height so no block leaves a
## walkable island on top of itself (T-051).
func build_perk_blocks() -> void:
	var pdata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/perks.json"))["perks"]
	for pk: Array in PERKS:
		if PERK_DEALT.has(str(pk[0])):
			continue   # T-272: a dealt machine's floor is its spot's (below), whichever spot it stands on
		var fp: Vector3 = MACHINE_FOOTPRINTS.get(str((pdata[str(pk[0])] as Dictionary).get("shape", "cabinet")), Vector3(1.0, 2.0, 0.7))
		if absf(float(pk[2])) == 90.0:
			fp = Vector3(fp.z, fp.y, fp.x)
		var c: Vector3 = pk[1]
		box(geo, "NavBlock_Perk_" + str(pk[0]), c - Vector3(fp.x * 0.5, 0, fp.z * 0.5), c + Vector3(fp.x * 0.5, minf(fp.y, 1.6), fp.z * 0.5), "metal")
	# T-272: every perk spot's floor (PERK_SPOT_W x PERK_SPOT_D), baked whichever machine or crate stands on it; bake only
	# (MapRoot clears its layer: the machine's or the crate's own body is what stops you)
	for sp: Array in PERK_SPOTS:
		var w: float = PERK_SPOT_W if absf(float(sp[3])) != 90.0 else PERK_SPOT_D
		var d: float = PERK_SPOT_D if absf(float(sp[3])) != 90.0 else PERK_SPOT_W
		var c2: Vector3 = sp[2]
		var nb: Node3D = box(geo, "NavBlock_PerkSpot_" + str(sp[0]), c2 - Vector3(w * 0.5, 0, d * 0.5), c2 + Vector3(w * 0.5, 1.6, d * 0.5), "metal")
		nb.add_to_group(&"bake_only", true)


## T-226: the Core Vault's solid dressing (CORE_PROPS), baked.
func build_core_prop_blocks() -> void:
	for cp: Array in CORE_PROPS:
		box(geo, str(cp[0]), cp[1], cp[2], "metal")


## T-239: the solid dressing's hidden colliders (SOLID_PROPS, SOLID_ROUND), the bunks' foot lockers and the mess tables'
## benches (flush with the bunk / table they belong to, so a body slides along one face), and the dais' skirt.
func build_solid_props() -> void:
	for sp: Array in SOLID_PROPS:
		box(geo, str(sp[0]), sp[1], sp[2], "furniture")
	for bx: float in [-11.5, -6.0, -0.5, 4.0]:
		box(geo, "Prop_D_FootLockers", Vector3(bx, 0, 39.3), Vector3(bx + 2.0, 0.5, 40.0), "furniture")
	for i: int in 3:
		var x0: float = 12.0 + i * 8.0
		box(geo, "Prop_D_MessBenches", Vector3(x0, 0, 36.2), Vector3(x0 + 5.0, 0.47, 39.3), "furniture")   # (the table's length: one outline)
	for sr: Array in SOLID_ROUND:
		round_body(str(sr[0]), sr[1], float(sr[2]), float(sr[3]))
	# the dais' skirt: one convex wedge round the 0.3 m step (its foot DAIS_SKIRT out on the west, south and east sides)
	var a: Vector3 = Vector3(44.5, DY, 60.15)
	var b: Vector3 = Vector3(48.5, DY + 0.3, 62.0)
	var pts: PackedVector3Array = PackedVector3Array([
		Vector3(a.x - DAIS_SKIRT, a.y, a.z), Vector3(b.x + DAIS_SKIRT, a.y, a.z), Vector3(b.x + DAIS_SKIRT, a.y, b.z + DAIS_SKIRT),
		Vector3(a.x - DAIS_SKIRT, a.y, b.z + DAIS_SKIRT), Vector3(a.x, b.y, a.z), Vector3(b.x, b.y, a.z), Vector3(b.x, b.y, b.z), Vector3(a.x, b.y, b.z)])
	var body: StaticBody3D = StaticBody3D.new()
	body.name = "DaisSkirt"
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var hull: ConvexPolygonShape3D = ConvexPolygonShape3D.new()
	hull.points = pts
	cs.shape = hull
	body.add_child(cs)
	geo.add_child(body)
	_count += 1


## T-239: a hidden upright cylinder collider on the world layer (a drum, a column, a mast): `at` is its foot's centre.
func round_body(n: String, at: Vector3, radius: float, height: float) -> void:
	var body: StaticBody3D = StaticBody3D.new()
	body.name = n
	body.position = at + Vector3(0, height * 0.5, 0)
	body.collision_layer = 1
	body.collision_mask = 0
	var cs: CollisionShape3D = CollisionShape3D.new()
	var shape: CylinderShape3D = CylinderShape3D.new()
	shape.radius = radius
	shape.height = height
	cs.shape = shape
	body.add_child(cs)
	geo.add_child(body)
	_count += 1


## T-225: the WASCHKAUE's shell (see KAUE_*): brick walls west, east and north (two wide doorways either side of the pier,
## under 0.5 m lintels) up to the flat roof below the yard wall's coping; the yard's own south wall is its back wall. Its
## furniture is YARD_PROPS' hidden colliders (the benches, the lockers, the stove, the lamp rack), drawn by _dress_kaue.
func build_kaue() -> void:
	var zw: float = 32.0 - T * 0.5   # the yard wall's inner face
	wall_z("KaueW", KAUE_X0, KAUE_Z0, zw, 0, KAUE_H, [], "brick")
	wall_z("KaueE", KAUE_X1, KAUE_Z0, zw, 0, KAUE_H, [], "brick")
	var ops: Array = []
	for d: Array in KAUE_DOORS:
		ops.append([float(d[0]), float(d[1]), 0.0, KAUE_H - 0.5])
	wall_x("KaueN", KAUE_Z0, KAUE_X0 - T * 0.5, KAUE_X1 + T * 0.5, 0, KAUE_H, ops, "brick")
	box(geo, "KaueRoof", Vector3(KAUE_X0 - T * 0.5, KAUE_H, KAUE_Z0 - T * 0.5), Vector3(KAUE_X1 + T * 0.5, KAUE_H + 0.2, zw), "concrete")
	# the night shift's brazier in front of the pier (its light is the facade's before the power); a hidden collider so
	# the navmesh goes round the drum (the headframe loop's lane loses 0.7 m of its 6 at one point)
	# (T-239: carried to the front wall: the 0.55 m slot between the drum and the pier wedged a player backing along it)
	box(geo, "NavBlock_KaueBrazier", Vector3(9.65, 0, 24.6), Vector3(10.35, 1.0, KAUE_Z0 - T * 0.5), "metal")


## The ammo boxes' footprints as hidden colliders, so the navmesh is cut round them (the boxes are placed in
## build_gameplay and make their own runtime collision).
func build_ammo_blocks() -> void:
	for ab: Array in AMMO_BOXES:
		var h: Vector3 = Vector3(0.52, 0, 0.3) if absf(float(ab[2])) != 90.0 else Vector3(0.3, 0, 0.52)
		var p: Vector3 = ab[1]
		box(geo, "NavBlock_Ammo_" + str(ab[0]), p - h, p + h + Vector3(0, 0.62, 0), "metal")
	var bp: Vector3 = ARMORERS_BENCH[0]   # the Armorer's Bench: 0.72 m out from the gatehouse, 1.5 m along it
	box(geo, "NavBlock_ArmorersBench", bp + Vector3(0, 0, -0.75), bp + Vector3(0.72, 0.9, 0.75), "metal")
	# T-393 (found by T-391's shop probe): the navmesh ran under the Crucible (the machine builds its own collision at
	# load, after the bake), so a squad bot coming from the alcove behind it was routed through the machine's south end
	# and wedged against the installers' crates (Prop_I_CrucibleGap). Its footprint, 1.6 m deep and 2 m wide round
	# (46.2, 124), as on Map 0 and Totenhafen; bake-only (map_root takes its collision off at load). 1.6 m high: a
	# taller box bakes a walkable island inside itself. Under the vault's 12 m roof the bake then put an island on
	# its lid instead (0.75 x 1 m), so a ridge half a metre wide lies along the lid: what is left either side of it,
	# and its own top, are narrower than an agent
	box(geo, "NavBlock_Crucible", Vector3(45.4, CY, 123.0), Vector3(47.0, CY + 1.6, 125.0), "metal").add_to_group(&"bake_only", true)
	box(geo, "NavBlock_CrucibleRidge", Vector3(45.95, CY + 1.6, 123.0), Vector3(46.45, CY + 3.2, 125.0), "metal").add_to_group(&"bake_only", true)


# ================================================================== navigation

func bake_regions() -> void:
	var nav_holder: Node3D = Node3D.new()
	nav_holder.name = "Navigation"
	map_root.add_child(nav_holder)
	var base: NavigationMesh = _navmesh()
	var src: NavigationMeshSourceGeometryData3D = NavigationMeshSourceGeometryData3D.new()
	NavigationServer3D.parse_source_geometry_data(base, src, geo)
	var i: int = 0
	for zb: Array in ZONE_BOXES:
		var nm: NavigationMesh = _navmesh()
		var lo: Vector3 = zb[1]
		var hi: Vector3 = zb[2]
		nm.filter_baking_aabb = AABB(lo, hi - lo)
		NavigationServer3D.bake_from_source_geometry_data(nm, src)
		var r: NavigationRegion3D = NavigationRegion3D.new()
		r.name = "Nav_%s_%d" % [zb[0], i]
		r.navigation_mesh = nm
		r.navigation_layers = 1 << (int(ZONE_BITS[zb[0]]) - 1)
		nav_holder.add_child(r)
		print("  %-14s box %d: %d polys" % [zb[0], i, nm.get_polygon_count()])
		i += 1
	var li: int = 0
	for l: Array in LINKS:
		var link: NavigationLink3D = NavigationLink3D.new()
		link.name = "Link_%d_%s" % [li, l[2]]
		link.start_position = l[0]
		link.end_position = l[1]
		link.bidirectional = true
		link.navigation_layers = 1 << (int(ZONE_BITS[l[2]]) - 1)
		nav_holder.add_child(link)
		li += 1


func _navmesh() -> NavigationMesh:
	var nm: NavigationMesh = NavigationMesh.new()
	nm.agent_radius = 0.5
	nm.agent_height = 1.75
	nm.agent_max_climb = 0.25
	nm.agent_max_slope = 42.0
	nm.cell_size = 0.25
	nm.cell_height = 0.25
	nm.geometry_parsed_geometry_type = NavigationMesh.PARSED_GEOMETRY_STATIC_COLLIDERS
	nm.geometry_collision_mask = 1
	return nm


# ================================================================== art dressing: fixtures

## Holder for one zone's powered glow parts (merged under that zone's first power light later).
func G(zone: String) -> Node3D:
	if not _glow.has(zone):
		var h: Node3D = Node3D.new()
		h.name = "PowerGlow_" + zone
		h.set_meta("keep", true)
		dress.add_child(h)
		_glow[zone] = h
	return _glow[zone]


## Registers a power light (OmniLight3D in group "power_lights", dark until its zone's sweep).
func power(zone: String, pos: Vector3, range_: float, energy: float, color: Color = SODIUM, shadow: bool = false,
		spot: Dictionary = {}, fog: float = -1.0) -> void:
	_power.append({"zone": zone, "pos": pos, "range": range_, "energy": energy, "color": color, "shadow": shadow, "spot": spot,
		"fog": fog})


## Registers an always-on light.
func lamp(pos: Vector3, color: Color, energy: float, range_: float, flicker: float = 0.0, fog: float = 0.0, shadow: bool = false,
		speed: float = 9.0) -> void:
	_static_lights.append({"pos": pos, "color": color, "energy": energy, "range": range_, "flicker": flicker, "fog": fog,
		"shadow": shadow, "speed": speed})


## Hanging lamp: cord, enamel shade, bulb. The lit bulb belongs to the zone's power holder.
func pendant(zone: String, p: Vector3, ceil_y: float, shade: String = "enamel_green", s: float = 1.0, glow_key: String = "bulb_warm") -> void:
	_noshadow(B(p + Vector3(-0.012, 0.2 * s, -0.012), Vector3(p.x + 0.012, ceil_y, p.z + 0.012), "iron", false))
	Props.cone(dress, p + Vector3(0, 0.12 * s, 0), 0.3 * s, 0.22 * s, shade)
	_noshadow(Props.ball(dress, p, Vector3(0.12, 0.15, 0.12) * s, "bulb_off"))
	_noshadow(Props.ball(G(zone), p, Vector3(0.14, 0.17, 0.14) * s, glow_key))


## Caged bulkhead lamp on a wall (local -Z faces the room).
func bulkhead(zone: String, p: Vector3, yaw: float, glow_key: String = "bulb_warm") -> void:
	var g: Node3D = Props.group(dress, "Bulkhead", p, yaw)
	Props.block(g, Vector3(-0.12, -0.12, -0.04), Vector3(0.12, 0.12, 0.0), "iron")
	Props.cyl(g, Vector3(0, 0, -0.1), 0.09, 0.14, "bulb_off", Vector3(90, 0, 0))
	for a: float in [0.0, 60.0, 120.0]:
		Props.obox(g, Vector3(0, 0, -0.12), Vector3(0.22, 0.015, 0.2), "iron", Vector3(0, 0, a))
	if zone == "":
		return
	var gg: Node3D = Props.group(G(zone), "BulkheadGlow", p, yaw)
	_noshadow(Props.cyl(gg, Vector3(0, 0, -0.1), 0.1, 0.15, glow_key, Vector3(90, 0, 0)))


## Emergency lamp: a red caged lamp that is always lit, with its own light.
func emergency(p: Vector3, yaw: float, energy: float = 0.9, range_: float = 9.0, flick: float = 0.12) -> void:
	var g: Node3D = Props.group(dress, "Emergency", p, yaw)
	Props.block(g, Vector3(-0.1, -0.1, -0.04), Vector3(0.1, 0.1, 0.0), "iron")
	_noshadow(Props.cyl(g, Vector3(0, 0, -0.1), 0.08, 0.14, "emergency_red", Vector3(90, 0, 0)))
	for a: float in [0.0, 90.0]:
		Props.obox(g, Vector3(0, 0, -0.11), Vector3(0.2, 0.015, 0.18), "iron", Vector3(0, 0, a))
	var out: Vector3 = Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, -0.5)
	lamp(p + out, RED, energy * 1.3, range_ + 2.0, flick, 0.0, false, 3.0)


## Floodlight on a bracket aimed at `aim`; lens glow and a cold spot come on with the zone's power.
func flood(zone: String, p: Vector3, aim: Vector3, spot_range: float = 30.0, spot_energy: float = 5.0, angle: float = 38.0) -> void:
	var dir: Vector3 = (aim - p).normalized()
	var up: Vector3 = Vector3.UP if absf(dir.y) < 0.95 else Vector3.FORWARD
	var basis: Basis = Basis.looking_at(dir, up)
	var g: Node3D = Node3D.new()
	g.name = "Flood"
	g.transform = Transform3D(basis, p)
	dress.add_child(g)
	Props.block(g, Vector3(-0.32, -0.25, -0.05), Vector3(0.32, 0.25, 0.45), "machine_grey")
	Props.block(g, Vector3(-0.36, -0.29, -0.1), Vector3(0.36, 0.29, -0.04), "iron")
	_noshadow(Props.block(g, Vector3(-0.28, -0.21, -0.07), Vector3(0.28, 0.21, -0.05), "bulb_off"))
	var gg: Node3D = Node3D.new()
	gg.transform = g.transform
	G(zone).add_child(gg)
	_noshadow(Props.block(gg, Vector3(-0.29, -0.22, -0.085), Vector3(0.29, 0.22, -0.06), "bulb_warm"))
	power(zone, p + dir * 0.6, 7.0, 0.8, FLOOD, false, {"dir": dir, "range": spot_range, "energy": spot_energy, "angle": angle}, 0.3)


## Gooseneck yard lamp on a wall bracket (local -Z faces the yard): an enamel shade over a sodium bulb that
## comes on with the zone's power, and its warm pool on the snow.
func goose(zone: String, p: Vector3, yaw: float, energy: float = 1.4, range_: float = 10.0) -> void:
	var g: Node3D = Props.group(dress, "Gooseneck", p, yaw)
	Props.block(g, Vector3(-0.08, -0.25, -0.03), Vector3(0.08, 0.1, 0.0), "iron")
	Props.strut(g, Vector3(0, 0, -0.03), Vector3(0, 0.25, -0.45), 0.035, "iron")
	Props.strut(g, Vector3(0, 0.25, -0.45), Vector3(0, 0.12, -0.8), 0.035, "iron")
	Props.cone(g, Vector3(0, 0.05, -0.8), 0.28, 0.2, "enamel_green")
	_noshadow(Props.ball(g, Vector3(0, -0.04, -0.8), Vector3(0.1, 0.12, 0.1), "bulb_off"))
	var gg: Node3D = Props.group(G(zone), "GooseGlow", p, yaw)
	_noshadow(Props.ball(gg, Vector3(0, -0.04, -0.8), Vector3(0.12, 0.14, 0.12), "sodium"))
	var out: Vector3 = Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, -0.3, -0.85)
	power(zone, p + out, range_, energy, SODIUM, false, {}, 0.5)


## Flat radial stain/decal projected downward.
func decal(pos: Vector3, size: Vector3, color: Color, yaw: float = 0.0) -> void:
	if _decals == null:
		_decals = Node3D.new()
		_decals.name = "Decals"
		map_root.add_child(_decals)
	var key: String = color.to_html()
	if not _decal_tex.has(key):
		var t: GradientTexture2D = GradientTexture2D.new()
		t.fill = GradientTexture2D.FILL_RADIAL
		t.fill_from = Vector2(0.5, 0.5)
		t.fill_to = Vector2(1.0, 0.5)
		t.width = 128
		t.height = 128
		var g: Gradient = Gradient.new()
		g.offsets = PackedFloat32Array([0.0, 0.45, 1.0])
		g.colors = PackedColorArray([color, Color(color.r, color.g, color.b, color.a * 0.75), Color(color.r, color.g, color.b, 0.0)])
		t.gradient = g
		_decal_tex[key] = t
	var d: Decal = Decal.new()
	d.size = size
	d.position = pos
	d.rotation.y = deg_to_rad(yaw)
	d.texture_albedo = _decal_tex[key]
	d.cull_mask = 1
	_decals.add_child(d)


## A Node3D whose children spin (flywheels, the heart). Excluded from the global batches.
func spinner(parent: Node3D, n: String, pos: Vector3, axis: Vector3, speed: float, needs_power: bool) -> Node3D:
	var s: Node3D = Node3D.new()
	s.set_script(load(SPINNER))
	s.name = n
	s.position = pos
	s.set("axis", axis)
	s.set("speed", speed)
	s.set("needs_power", needs_power)
	s.set_meta("keep", true)
	parent.add_child(s)
	return s


# ================================================================== art dressing

func build_dressing() -> void:
	_dress_ground()
	_dress_yard()
	_dress_headframe()
	_dress_headframe_deck()
	_dress_hoist_house()
	_dress_yard_south()
	_dress_admin()
	_dress_barracks()
	_dress_railyard()
	_dress_lifthouse()
	_dress_stairwell()
	_dress_chapel()
	_dress_generator()
	_dress_lab()
	_dress_core()
	_dress_ramps()
	_dress_windows()
	_dress_doors()
	_dress_treads()
	_dress_readability()
	_dress_weather()
	_dress_detail()
	_dress_u29()   # last: its power lights take the highest indices, the yard floods' shadows go by index


func _dress_ground() -> void:
	# trodden paths through the yard, round the headframe and out to both doors
	for r: Array in [[12.2, 15.0, 0.2, 31.8], [25.0, 27.8, 0.2, 31.8], [0.2, 39.8, 21.5, 28.5], [15.0, 25.0, 20.0, 23.0],
			[2.0, 12.2, 10.0, 12.5], [27.8, 39.8, 10.0, 12.0]]:
		_noshadow(B(Vector3(float(r[0]), 0.0, float(r[2])), Vector3(float(r[1]), 0.012, float(r[3])), "snow_trodden", false))
	# Rail yard: walkway between the tracks, ballast beds under them
	_noshadow(B(Vector3(45.6, 0.0, 14.2), Vector3(50.4, 0.012, 47.8), "snow_trodden", false))
	for cx: float in [44.0, 52.0, 57.0]:
		_noshadow(B(Vector3(cx - 1.6, 0.0, 14.2), Vector3(cx + 1.6, 0.04, 47.8), "ballast", false))
	# interior floors on the surface (the ground slab is the floor there)
	B(Vector3(-15.85, 0.0, 8.15), Vector3(-0.15, 0.015, 31.85), "floorboards")
	B(Vector3(-15.85, 0.0, 32.15), Vector3(39.85, 0.015, 45.85), "floorboards")
	# drifts against the yard walls and outside
	var drifts: Array = [
		[Vector3(3.5, 0, 0.7), Vector3(4.5, 0.6, 1.6)], [Vector3(36.2, 0, 0.6), Vector3(4.0, 0.5, 1.3)],
		[Vector3(0.6, 0, 1.2), Vector3(1.4, 0.5, 2.4)], [Vector3(39.3, 0, 30.5), Vector3(1.6, 0.5, 3.0)],
		[Vector3(1.0, 0, 30.6), Vector3(2.0, 0.5, 2.4)], [Vector3(59.3, 0, 15.5), Vector3(1.6, 0.5, 2.5)],
		[Vector3(-25, 0, -5), Vector3(12, 2.4, 10)], [Vector3(10, 0, -4), Vector3(16, 1.8, 6)], [Vector3(30, 0, -3), Vector3(14, 1.4, 4)],
		[Vector3(62, 0, 30), Vector3(4, 1.6, 30)], [Vector3(-19, 0, 20), Vector3(5, 1.6, 20)], [Vector3(50, 0, 10), Vector3(16, 1.6, 6)],
		[Vector3(2, 0, 49.5), Vector3(8, 1.0, 4)], [Vector3(35, 0, 54), Vector3(10, 1.2, 6)], [Vector3(53, 0, 50.5), Vector3(14, 1.0, 3)],
		[Vector3(12, 0, 49.5), Vector3(10, 0.9, 3.5)],
	]
	for d: Array in drifts:
		Props.snow_drift(dress, d[0], d[1])


func _coping_and_wire(a: Vector3, b: Vector3, out: Vector3, wire: bool) -> void:
	var lo: Vector3 = Vector3(minf(a.x, b.x) - 0.25, 4.0, minf(a.z, b.z) - 0.25)
	var hi: Vector3 = Vector3(maxf(a.x, b.x) + 0.25, 4.12, maxf(a.z, b.z) + 0.25)
	B(lo, hi, "concrete")
	_noshadow(B(lo + Vector3(0.03, 0.12, 0.03), hi + Vector3(-0.03, 0.06, -0.03), "snow", false))
	if wire:
		var off: Vector3 = out.normalized() * 0.12
		Props.barbed_wire(dress, a + Vector3(0, 4.12, 0) + off, b + Vector3(0, 4.12, 0) + off, out, 0.75)


func _dress_yard() -> void:
	_coping_and_wire(Vector3(0, 0, 0), Vector3(GATE_X0, 0, 0), Vector3(0, 0, -1), true)   # (T-272: not over the gateway)
	_coping_and_wire(Vector3(GATE_X1, 0, 0), Vector3(40, 0, 0), Vector3(0, 0, -1), true)
	# T-272: the north road to the gate, trodden through the snow from the rail line's terrace (the way the Sherman comes)
	for rs: Array in [[Vector3(20.3, 0.004, -6.4), Vector3(3.4, 0.012, 12.6), 0.0], [Vector3(26.5, 0.004, -13.0), Vector3(3.4, 0.012, 12.0), 100.3],
			[Vector3(39.0, 0.004, -15.5), Vector3(3.4, 0.012, 15.0), 102.1], [Vector3(47.0, 0.004, -20.5), Vector3(3.4, 0.012, 8.0), 164.0]]:
		_noshadow(OB(rs[0], rs[1], "snow_trodden", Vector3(0, float(rs[2]), 0)))
	_coping_and_wire(Vector3(40, 0, 0), Vector3(40, 0, 14), Vector3(1, 0, 0), true)
	_coping_and_wire(Vector3(40, 0, 14), Vector3(40, 0, 48), Vector3(1, 0, 0), false)
	_coping_and_wire(Vector3(0, 0, 0), Vector3(0, 0, 8), Vector3(-1, 0, 0), true)
	_coping_and_wire(Vector3(40, 0, 14), Vector3(60, 0, 14), Vector3(0, 0, -1), true)
	_coping_and_wire(Vector3(60, 0, 14), Vector3(60, 0, 48), Vector3(1, 0, 0), true)
	_coping_and_wire(Vector3(40, 0, 48), Vector3(60, 0, 48), Vector3(0, 0, 1), true)
	# the yard's west wall north of the Admin Block (its greybox piece is hidden with the shared part)
	B(Vector3(-0.15, 0, 4.8), Vector3(0.15, 4.0, 8.0), "brick")
	# gate pillars and the mine's name board, seen over the north wall
	for gx: float in [17.1, 22.9]:
		B(Vector3(gx - 0.5, 0, -1.2), Vector3(gx + 0.5, 5.0, 0.0), "brick")
		B(Vector3(gx - 0.6, 5.0, -1.3), Vector3(gx + 0.6, 5.25, 0.1), "concrete")
		_noshadow(Props.ball(dress, Vector3(gx, 5.45, -0.6), Vector3(0.36, 0.36, 0.36), "lantern_glass"))
		lamp(Vector3(gx, 5.45, -0.1), Color(1.0, 0.68, 0.38), 0.7, 6.0, 0.08)
	B(Vector3(17.6, 4.55, -0.95), Vector3(22.4, 5.35, -0.8), "planks")
	_noshadow(B(Vector3(17.6, 5.35, -0.97), Vector3(22.4, 5.42, -0.78), "snow", false))
	_label("SALZBERGWERK KALTENBRUNN", Vector3(20, 4.95, -0.79), 0.0, 44, Color(0.9, 0.86, 0.74, 0.9))
	# Gatehouse: flat roof with a lip, chimney, lit windows, door
	B(Vector3(3.8, 3.5, 3.8), Vector3(12.2, 3.6, 10.2), "concrete")
	_noshadow(B(Vector3(3.85, 3.6, 3.85), Vector3(12.15, 3.67, 10.15), "snow", false))
	B(Vector3(4.3, 3.5, 4.3), Vector3(5.3, 4.9, 5.3), "brick")
	Props.smoke(dress, Vector3(4.8, 5.0, 4.8), 0.2, 0.6, 12)
	for wx: float in [5.2, 10.8]:
		B(Vector3(wx - 0.55, 1.15, 10.0), Vector3(wx + 0.55, 2.25, 10.05), "concrete")
		_noshadow(B(Vector3(wx - 0.45, 1.25, 10.04), Vector3(wx + 0.45, 2.15, 10.07), "lantern_glass", false))
		B(Vector3(wx - 0.03, 1.25, 10.05), Vector3(wx + 0.03, 2.15, 10.09), "beam")
		B(Vector3(wx - 0.6, 1.1, 10.0), Vector3(wx + 0.6, 1.17, 10.25), "concrete")
	B(Vector3(3.95, 0.0, 6.4), Vector3(4.0, 2.2, 7.6), "planks")
	Props.wall_lamp(dress, Vector3(3.95, 2.45, 8.0), 90.0)
	lamp(Vector3(3.2, 2.3, 8.0), Color(1.0, 0.68, 0.38), 1.0, 7.0, 0.1)
	_label("WACHE", Vector3(8, 2.75, 10.03), 0.0, 36, Color(0.85, 0.82, 0.72, 0.8))
	# Winding-engine house (the old coal shed): gable roof, a tall stack, high windows
	B(Vector3(27.7, 3.0, 3.7), Vector3(38.3, 3.1, 10.3), "concrete")
	Props.gable_roof(dress, Vector3(27.7, 3.1, 3.7), Vector3(38.3, 3.1, 10.3), 1.4, true)
	CYL(Vector3(36.8, 7.0, 5.0), 0.5, 8.0, "brick")
	CYL(Vector3(36.8, 11.1, 5.0), 0.58, 0.25, "concrete")
	Props.smoke(dress, Vector3(36.8, 11.3, 5.0), 0.3, 1.0, 20)
	for wx2: float in [30.0, 36.3]:
		B(Vector3(wx2 - 0.6, 1.7, 10.0), Vector3(wx2 + 0.6, 2.6, 10.05), "concrete")
		_noshadow(B(Vector3(wx2 - 0.5, 1.8, 10.04), Vector3(wx2 + 0.5, 2.5, 10.07), "window_dark", false))
	B(Vector3(27.95, 0, 6.2), Vector3(28.0, 2.3, 7.8), "planks")
	_label("FÖRDERMASCHINE", Vector3(33, 2.75, 10.03), 0.0, 32, Color(0.85, 0.82, 0.72, 0.8))
	# narrow-gauge spur along the north wall with ore carts
	for k: int in 31:
		var sx: float = 10.6 + k * 0.62
		B(Vector3(sx - 0.07, 0.0, 0.45), Vector3(sx + 0.07, 0.07, 1.55), "beam")
	for rz: float in [0.72, 1.28]:
		B(Vector3(10.5, 0.07, rz - 0.03), Vector3(29.8, 0.14, rz + 0.03), "rust")
	Props.ore_cart(dress, Vector3(13.4, 0.07, 1.0), 90.0)
	Props.ore_cart(dress, Vector3(15.3, 0.07, 1.0), 90.0)
	# (T-239, all of these over their Prop_A_* colliders: the third cart stands on the spur, tipped toward the yard with its
	# salt spilled beside it, not across the rails with a knee-high heap in the lane to the ground spawn)
	Props.ore_cart(dress, Vector3(27.6, 0.07, 1.0), 90.0, "ore_salt", 12.0)
	_noshadow(Props.ball(dress, Vector3(27.7, 0.0, 2.0), Vector3(1.7, 0.26, 0.8), "ore_salt"))
	# the night shift's drums against the east wall, their brazier (an upright open drum: it lay on its side under its own
	# flames) at the row's yard end
	for dp: Vector3 in [Vector3(39.52, 0, 12.25), Vector3(39.52, 0, 12.9), Vector3(39.52, 0, 13.55)]:
		Props.oil_drum(dress, dp, "rust")
	Props.oil_drum(dress, Vector3(38.86, 0, 12.9), "rust")   # (Prop_A_EastBrazier, round, against the row)
	Props.flames(dress, Vector3(38.86, 0.92, 12.9), 0.42, 0.55, 20)
	Props.embers(dress, Vector3(38.86, 1.1, 12.9), 0.2, 8)
	lamp(Vector3(38.4, 1.6, 12.9), Color(1.0, 0.5, 0.2), 2.0, 9.0, 0.35, 0.6)
	# crates by the winding house door, against its wall (they stood 0.75 m off it in the 3 m lane)
	Props.crate(dress, Vector3(27.5, 0, 4.75), 0.9, 3.0)
	Props.crate(dress, Vector3(27.55, 0.9, 4.75), 0.6, -12.0)
	# under the Administration's balcony: a crate and a sandbag wall, one line against the wall
	Props.crate(dress, Vector3(0.62, 0, 10.35), 0.8, 3.0)
	Props.sandbags(dress, Vector3(0.55, 0, 10.9), Vector3(0.55, 0, 13.5), 2)
	# the brazier in the lane by the Administration door (Prop_A_WestBrazier, a round collider): against the wall between
	# the window and the door's canopy, under the gooseneck
	Props.oil_drum(dress, Vector3(0.62, 0, 20.4), "rust")
	Props.flames(dress, Vector3(0.62, 0.92, 20.4), 0.45, 0.6, 22)
	Props.embers(dress, Vector3(0.62, 1.1, 20.4), 0.2, 8)
	lamp(Vector3(1.1, 1.6, 20.4), Color(1.0, 0.5, 0.2), 2.4, 10.0, 0.35, 0.6)
	# the gatehouse lane (the Armorer's Bench) and the corner behind the winding house (a ground spawn, two windows) had
	# no light of their own before the power: a lantern on the gatehouse's east wall and one on the north wall
	Props.wall_lamp(dress, Vector3(12.03, 2.45, 5.6), -90.0)
	lamp(Vector3(12.8, 2.3, 5.6), Color(1.0, 0.68, 0.38), 1.0, 7.0, 0.1)
	Props.wall_lamp(dress, Vector3(34.5, 2.45, 0.17), 180.0)
	lamp(Vector3(34.5, 2.3, 0.9), Color(1.0, 0.68, 0.38), 1.0, 8.0, 0.1)
	# sodium goosenecks on the yard walls (dark until the sweep reaches the yard)
	for gn: Array in [[Vector3(12.0, 3.5, 0.15), 180.0], [Vector3(28.0, 3.5, 0.15), 180.0], [Vector3(39.85, 3.5, 18.0), 90.0],
			[Vector3(18.6, 3.4, 31.85), 0.0], [Vector3(31.0, 3.4, 31.85), 0.0], [Vector3(0.15, 3.0, 21.0), -90.0],
			[Vector3(6.8, KAUE_H - 0.3, KAUE_Z0 - 0.22), 0.0], [Vector3(13.2, KAUE_H - 0.3, KAUE_Z0 - 0.22), 0.0]]:   # (T-225: the Kaue's front, on its lintel band)
		goose("A_MINEHEAD", gn[0], float(gn[1]))


## T-123: the headframe's base (TowerBase, a bare 10 x 10 x 6 m concrete block) dressed as the hoist house: a brick
## plinth, corner pilasters and a cornice, barred high windows, the shaft's signal box and conduit, the notices. Visual
## only and flush to the faces (0.12 m at most), so the collider, the navmesh and the headframe loop are unchanged.
func _dress_hoist_house() -> void:
	var x0: float = 15.0
	var x1: float = 25.0
	var z0: float = 10.0
	var z1: float = 20.0
	B(Vector3(x0 - 0.06, 0.0, z0 - 0.06), Vector3(x1 + 0.06, 0.9, z1 + 0.06), "brick")
	B(Vector3(x0 - 0.08, 0.9, z0 - 0.08), Vector3(x1 + 0.08, 0.98, z1 + 0.08), "concrete")
	B(Vector3(x0 - 0.12, 5.55, z0 - 0.12), Vector3(x1 + 0.12, 6.0, z1 + 0.12), "concrete")
	_noshadow(B(Vector3(x0 - 0.1, 6.0, z0 - 0.1), Vector3(x1 + 0.1, 6.06, z1 + 0.1), "snow", false))
	for cx: float in [x0, x1]:
		for cz: float in [z0, z1]:
			var sx: float = -1.0 if cx == x0 else 1.0
			var sz: float = -1.0 if cz == z0 else 1.0
			B(Vector3(minf(cx + sx * 0.1, cx - sx * 0.5), 0.98, minf(cz + sz * 0.1, cz - sz * 0.5)),
				Vector3(maxf(cx + sx * 0.1, cx - sx * 0.5), 5.55, maxf(cz + sz * 0.1, cz - sz * 0.5)), "brick")
	# barred high windows: two on each side face and on the south face either side of the stencil
	var wins: Array = [   # [centre on the face, outward normal]
		[Vector3(16.6, 3.9, z1), Vector3(0, 0, 1)], [Vector3(23.4, 3.9, z1), Vector3(0, 0, 1)],
		[Vector3(x0, 3.9, 12.6), Vector3(-1, 0, 0)], [Vector3(x0, 3.9, 17.4), Vector3(-1, 0, 0)],
		[Vector3(x1, 3.9, 12.6), Vector3(1, 0, 0)], [Vector3(x1, 3.9, 17.4), Vector3(1, 0, 0)],
	]
	for w: Array in wins:
		var c: Vector3 = w[0]
		var nrm: Vector3 = w[1]
		var along: Vector3 = Vector3(absf(nrm.z), 0, absf(nrm.x))   # the face's horizontal direction
		B(c - along * 0.55 + Vector3(0, -0.8, 0), c + along * 0.55 + Vector3(0, 0.8, 0) + nrm * 0.08, "concrete")
		_noshadow(B(c - along * 0.45 + Vector3(0, -0.7, 0) + nrm * 0.07, c + along * 0.45 + Vector3(0, 0.7, 0) + nrm * 0.1, "window_dark", false))
		for k: int in 4:
			var bp: Vector3 = c + along * (-0.33 + 0.22 * k) + nrm * 0.11
			B(bp + Vector3(-0.015, -0.7, -0.015), bp + Vector3(0.015, 0.7, 0.015), "iron")
		B(c - along * 0.6 + Vector3(0, -0.88, 0), c + along * 0.6 + Vector3(0, -0.8, 0) + nrm * 0.12, "concrete")
	# south face (the side the squad starts on): the shaft-signal box, its conduit and bell, the closure notice
	Props.fuse_box(dress, Vector3(23.6, 1.6, z1), 180.0, 0.6, 0.8)
	Props.pipe(dress, Vector3(23.75, 2.0, z1 + 0.06), Vector3(23.75, 5.5, z1 + 0.06), 0.035, "iron")
	CYL(Vector3(23.1, 2.55, z1 + 0.1), 0.13, 0.16, "brass")
	B(Vector3(23.05, 2.7, z1), Vector3(23.15, 2.78, z1 + 0.12), "iron")
	B(Vector3(15.7, 1.05, z1), Vector3(17.25, 1.95, z1 + 0.05), "planks")
	_noshadow(B(Vector3(15.8, 1.12, z1 + 0.05), Vector3(17.15, 1.88, z1 + 0.06), "paper", false))
	_label("SEILFAHRT\nEINGESTELLT", Vector3(16.47, 1.5, z1 + 0.07), 0.0, 22, Color(0.2, 0.17, 0.14, 0.95))
	# north face: a lintel over the iron door, the warning, a bulkhead lamp
	B(Vector3(18.4, 2.4, z0 - 0.1), Vector3(21.6, 2.65, z0), "concrete")
	_label("BETRETEN VERBOTEN", Vector3(20.0, 2.95, z0 - 0.02), 180.0, 30, Color(0.85, 0.82, 0.72, 0.85))
	Props.bulkhead_lamp(dress, Vector3(20.0, 3.45, z0), 0.0)
	# east face: the cable conduit to the winding engine
	Props.pipe(dress, Vector3(x1 + 0.06, 0.98, 15.0), Vector3(x1 + 0.06, 5.5, 15.0), 0.05, "iron")
	Props.pipe(dress, Vector3(x1 + 0.06, 0.98, 15.3), Vector3(x1 + 0.06, 5.5, 15.3), 0.035, "iron")


## T-123 / T-225: the yard's south side, where the squad starts. T-123 dressed the bare wall (the tag board, the lamp
## rack, pit props, a workbench, a tipped ore cart, crates); T-225 built the WASCHKAUE over the west half of it (see
## KAUE_*, _dress_kaue) and moved the brazier out to the lane by the Administration door. East of the Kaue: the squad's
## sled with its kit by the east doorway, the yard's ammo box under its lantern, the pit props and the spare set, the
## workbench under the gooseneck, the tipped ore cart in its salt, crates and sacks in the corner. Every solid prop has a
## hidden YardProp* collider (YARD_PROPS), baked into the navmesh.
func _dress_yard_south() -> void:
	var wz: float = 31.85   # the south wall's yard face
	_dress_kaue()
	# the squad's sled against the wall east of the Kaue (over YardPropSled): iron runners, slats, the kit crate from the
	# inn, a rolled blanket and a coil of rope; their trail trodden in from the gate, down the gatehouse lane to the west
	# doorway (the night shift's brazier in the lane by the Admin door is _dress_yard's)
	for sx: float in [16.37, 16.93]:   # (T-239: the sled stands in the corner against the Kaue's wall, 0.75 m west)
		OB(Vector3(sx, 0.08, 30.6), Vector3(0.05, 0.1, 1.5), "iron")
	B(Vector3(16.3, 0.16, 30.0), Vector3(17.0, 0.21, 31.2), "planks")
	Props.crate(dress, Vector3(16.65, 0.21, 30.65), 0.55, 5.0, "KREUZWEG")
	OB(Vector3(16.65, 0.86, 31.0), Vector3(0.5, 0.2, 0.2), "cloth_red", Vector3(0, 8, 0))
	Props.rope_coil(dress, Vector3(16.65, 0.21, 30.15), 0.14)
	_noshadow(OB(Vector3(16.75, 0.006, 5.85), Vector3(1.3, 0.012, 11.3), "snow_trodden", Vector3(0, -34.95, 0)))
	_noshadow(B(Vector3(12.85, 0.0, 10.4), Vector3(14.15, 0.012, 21.2), "snow_trodden", false))
	_noshadow(OB(Vector3(10.15, 0.006, 23.4), Vector3(1.3, 0.012, 8.2), "snow_trodden", Vector3(0, -54.4, 0)))
	# a lantern over the yard's ammo box (unpowered, like the gatehouse's)
	Props.wall_lamp(dress, Vector3(20.0, 2.4, wz), 0.0)
	lamp(Vector3(20.0, 2.2, 31.1), Color(1.0, 0.68, 0.38), 1.2, 8.0, 0.08)
	# a stack of pit props (timber for the roof sets below) and a spare set stood against the wall
	for layer: int in 3:
		var n: int = 4 - layer
		for li2: int in n:
			var lz: float = 30.85 + (li2 + layer * 0.5) * 0.3
			CYL(Vector3(24.5, 0.15 + layer * 0.27, lz), 0.14, 4.0, "pine", Vector3(0, 0, 90))
	for stx: float in [22.5, 26.5]:
		B(Vector3(stx - 0.06, 0, 30.6), Vector3(stx + 0.06, 1.0, 30.72), "beam")
	Props.pit_prop(dress, Vector3(28.5, 0, 31.6), 0.0, 2.2, 2.4)
	# (T-239: lagging boards stood inside the set, so the frame its collider closes reads closed)
	for lb: int in 6:
		OB(Vector3(27.78 + lb * 0.29, 1.0, 31.68 - (lb % 2) * 0.05), Vector3(0.26, 2.0 - (lb % 3) * 0.12, 0.04), "planks", Vector3(-4, 0, 0))
	# the workbench under the gooseneck, picks and shovels on a board over it
	Props.workbench(dress, Vector3(31.5, 0, 31.45), 0.0, 2.0, 0.7)
	B(Vector3(30.6, 1.25, wz - 0.04), Vector3(32.4, 2.15, wz), "planks")
	for tx: float in [30.9, 31.5, 32.1]:
		Props.strut(dress, Vector3(tx, 1.3, wz - 0.08), Vector3(tx, 2.05, wz - 0.08), 0.035, "pine", true)
	B(Vector3(30.7, 1.95, wz - 0.12), Vector3(31.1, 2.02, wz - 0.05), "iron")
	B(Vector3(31.3, 1.95, wz - 0.12), Vector3(31.7, 2.02, wz - 0.05), "iron")
	B(Vector3(31.97, 1.25, wz - 0.12), Vector3(32.23, 1.5, wz - 0.06), "iron")
	# a tipped ore cart that spilled its salt
	Props.ore_cart(dress, Vector3(35.0, 0.0, 30.9), 90.0, "", 14.0)
	_noshadow(Props.ball(dress, Vector3(33.6, 0.0, 30.5), Vector3(1.1, 0.32, 0.9), "ore_salt"))
	_noshadow(Props.ball(dress, Vector3(34.6, 0.0, 29.9), Vector3(0.8, 0.2, 0.6), "ore_salt"))
	# crates and sacks in the corner (the drift beyond them is the old one)
	# (T-239: stacked square to the wall with the sacks on top of the bottom row; two sacks stood loose in front of it)
	Props.crate(dress, Vector3(37.07, 0, 31.38), 0.9, 2.0)
	Props.crate(dress, Vector3(38.0, 0, 31.4), 0.86, -3.0)
	Props.crate(dress, Vector3(37.4, 0.9, 31.48), 0.62, 9.0)
	Props.sack(dress, Vector3(38.05, 0.86, 31.45), 70.0, 0.9)
	# a trodden strip along the wall: the squad's way from the Kaue's east door to the box and the bench
	_noshadow(B(Vector3(16.3, 0.0, 28.6), Vector3(36.5, 0.012, 30.6), "snow_trodden", false))


## T-225 (touched up after the owner's look): the Waschkaue inside and out. Its shell is build_kaue's; the flat slab is
## hidden and the roof drawn as a lean-to against the yard wall (zinc sheets under snow, the eaves on the front wall's
## top with rafter tails, a fascia, a gutter and downpipes, barge boards on the gables, brick wedges closing the gable
## walls under the slope, the stove's brick stack through it). The front: a plinth, corner pilasters, one lintel band
## over both doorways, a string course under the eaves, steel sliding doors slid back over the pier on their rail, the
## name on a board over the pier, a lantern on a bracket at each corner and the night shift's brazier before the pier
## (the yard before the power was a black box with two black holes). Lit windows in the gable ends. Inside: the floor
## and its drain, the boarded underside of the lean-to on its rafters, the benches with boots and a lunch pail, the
## lockers (two hanging open, a jacket in one), the stove with its glow, the coal and the poker, the tag board (a brass
## tag per man; the empty hooks the men still down there), the lamp rack, the clothes baskets on their chains under the
## rafters (the high ones hauled up, their men below), the wash trough and shift board on the pier, the broom and bucket,
## the hurricane lanterns on the benches, the lantern over the lockers (the spawn lit before the power) and the two
## enamel pendants that come on with the yard.
func _dress_kaue() -> void:
	var x0: float = KAUE_X0 + 0.15
	var x1: float = KAUE_X1 - 0.15
	var z0: float = KAUE_Z0 + 0.15
	var zf: float = KAUE_Z0 - 0.15   # the front face
	var wz: float = KAUE_ZW
	var slope: float = (KAUE_BACK - KAUE_H) / (wz - zf)
	var ang: float = rad_to_deg(atan(slope))
	# ---- the roof: sheets on the slope with an overhang at the front and the sides, snow, the fascia and rafter tails,
	# a gutter and two downpipes, barge boards, the brick wedges over the gable walls, the stack
	var zr0: float = zf - 0.45
	var r_len: float = (wz - zr0) / cos(atan(slope))
	var r_mid: Vector3 = Vector3(10.0, _kaue_roof_y((zr0 + wz) * 0.5), (zr0 + wz) * 0.5)
	OB(r_mid, Vector3(12.9, 0.06, r_len), "zinc", Vector3(-ang, 0, 0))
	_noshadow(OB(r_mid + Vector3(0, 0.08, 0), Vector3(12.8, 0.1, r_len * 0.98), "snow", Vector3(-ang, 0, 0)))
	for k: int in 7:   # the sheets' seams
		var sx: float = 4.0 + k * 2.0
		OB(Vector3(sx, r_mid.y + 0.035, r_mid.z), Vector3(0.05, 0.03, r_len), "iron", Vector3(-ang, 0, 0))
	OB(Vector3(10.0, _kaue_roof_y(zr0) - 0.08, zr0 + 0.02), Vector3(12.9, 0.2, 0.04), "planks")   # the fascia
	for k2: int in 13:   # the rafter tails under the overhang
		OB(Vector3(4.0 + k2 * 1.0, _kaue_roof_y(zf - 0.22) - 0.12, zf - 0.22), Vector3(0.08, 0.14, 0.5), "beam", Vector3(-ang, 0, 0))
	CYL(Vector3(10.0, _kaue_roof_y(zr0) - 0.2, zr0 - 0.02), 0.07, 12.9, "zinc", Vector3(0, 0, 90))   # the gutter
	for dx: float in [3.7, 16.3]:
		Props.pipe(dress, Vector3(dx, _kaue_roof_y(zr0) - 0.2, zr0 - 0.02), Vector3(dx, 0.35, zr0 + 0.1), 0.045, "zinc")
		Props.pipe(dress, Vector3(dx, 0.35, zr0 + 0.1), Vector3(dx + (0.25 if dx < 10.0 else -0.25), 0.1, zr0 + 0.1), 0.045, "zinc")
	for bx: float in [3.57, 16.43]:   # barge boards
		OB(Vector3(bx, r_mid.y - 0.1, r_mid.z), Vector3(0.04, 0.2, r_len), "planks", Vector3(-ang, 0, 0))
	for wx: float in [KAUE_X0, KAUE_X1]:   # the brick wedges that close the gable walls under the slope
		_wedge_z(Vector3(wx, KAUE_H, (zf + wz) * 0.5), wz - zf, KAUE_BACK - KAUE_H, T, "brick")
	B(Vector3(9.85, KAUE_H - 0.2, 30.4), Vector3(10.45, 5.0, 31.0), "brick")   # the stove's stack
	B(Vector3(9.78, 5.0, 30.33), Vector3(10.52, 5.12, 31.07), "concrete")
	CYL(Vector3(10.15, 5.3, 30.7), 0.09, 0.4, "iron")
	Props.smoke(dress, Vector3(10.15, 5.55, 30.7), 0.15, 0.6, 10)
	# ---- the front: plinth, corner pilasters, the lintel band, the string course, the name board, the sliding doors
	# (T-239: the plinth stops at the doorways; it ran across both of them as a 0.45 m kerb the squad walked through)
	for ps: Array in [[3.75, float(KAUE_DOORS[0][0])], [float(KAUE_DOORS[0][1]), float(KAUE_DOORS[1][0])], [float(KAUE_DOORS[1][1]), 16.25]]:
		B(Vector3(float(ps[0]), 0, zf - 0.08), Vector3(float(ps[1]), 0.45, zf), "concrete")
	for px: Array in [[3.75, 4.25], [15.75, 16.25]]:
		B(Vector3(float(px[0]), 0.45, zf - 0.15), Vector3(float(px[1]), KAUE_H, zf), "brick")
		B(Vector3(float(px[0]) - 0.03, 0.45, zf - 0.18), Vector3(float(px[1]) + 0.03, 0.53, zf), "concrete")
	B(Vector3(3.75, 0, zf - 0.1), Vector3(3.85, 0.45, wz), "concrete")
	B(Vector3(16.15, 0, zf - 0.1), Vector3(16.25, 0.45, wz), "concrete")
	B(Vector3(3.75, KAUE_H - 0.5, zf - 0.07), Vector3(16.25, KAUE_H - 0.24, zf), "concrete")   # the lintel band over both doorways
	for d: Array in KAUE_DOORS:   # the doorways' inner lintels and reveals
		B(Vector3(float(d[0]) - 0.2, KAUE_H - 0.5, z0 - 0.02), Vector3(float(d[1]) + 0.2, KAUE_H - 0.26, z0 + 0.06), "concrete")
		for rx: float in [float(d[0]), float(d[1])]:
			B(Vector3(rx - 0.06, 0, zf), Vector3(rx + 0.06, KAUE_H - 0.5, z0), "concrete")
	B(Vector3(3.75, KAUE_H - 0.18, zf - 0.05), Vector3(16.25, KAUE_H - 0.1, zf), "concrete")   # the string course under the eaves
	B(Vector3(8.3, KAUE_H - 0.48, zf - 0.13), Vector3(11.7, KAUE_H - 0.04, zf - 0.07), "planks")   # the name board
	_label("WASCHKAUE", Vector3(10.0, KAUE_H - 0.26, zf - 0.135), 180.0, 30, Color(0.85, 0.82, 0.72, 0.9))
	# the sliding doors: a rail on brackets along the front, two steel leaves slid back over the pier (one from each
	# doorway, on their own planes), their hangers and wheels, a handle each
	B(Vector3(4.5, KAUE_H - 0.62, zf - 0.2), Vector3(15.5, KAUE_H - 0.56, zf - 0.14), "iron")
	var bx2: float = 4.6
	while bx2 < 15.5:
		B(Vector3(bx2 - 0.03, KAUE_H - 0.64, zf - 0.14), Vector3(bx2 + 0.03, KAUE_H - 0.54, zf), "iron")
		bx2 += 1.2
	for leaf: Array in [[8.95, zf - 0.32], [9.05, zf - 0.40]]:   # [west x, face z]
		var lx: float = float(leaf[0])
		var lz: float = float(leaf[1])
		B(Vector3(lx, 0.08, lz), Vector3(lx + 2.0, 2.62, lz + 0.05), "machine_grey")
		for fy: Array in [[0.08, 0.16], [2.54, 2.62], [1.3, 1.36]]:
			B(Vector3(lx - 0.01, float(fy[0]), lz - 0.015), Vector3(lx + 2.01, float(fy[1]), lz + 0.065), "iron")
		for fx: float in [lx, lx + 1.93]:
			B(Vector3(fx - 0.01, 0.08, lz - 0.015), Vector3(fx + 0.08, 2.62, lz + 0.065), "iron")
		for hx: float in [lx + 0.4, lx + 1.6]:
			B(Vector3(hx - 0.03, 2.5, lz + 0.05), Vector3(hx + 0.03, KAUE_H - 0.6, zf - 0.17), "iron")
			CYL(Vector3(hx, KAUE_H - 0.56, zf - 0.17), 0.07, 0.03, "steel", Vector3(0, 0, 90))
		var hxx: float = lx + 0.3 if lx < 9.0 else lx + 1.7
		B(Vector3(hxx - 0.02, 1.1, lz - 0.06), Vector3(hxx + 0.02, 1.5, lz), "iron")
	# the corner lanterns on their brackets, the night shift's brazier before the pier (over NavBlock_KaueBrazier)
	for cx: float in [4.0, 16.0]:
		Props.strut(dress, Vector3(cx, 2.4, zf - 0.15), Vector3(cx, 2.36, zf - 0.55), 0.03, "iron")
		Props.strut(dress, Vector3(cx, 2.1, zf - 0.15), Vector3(cx, 2.34, zf - 0.5), 0.02, "iron")
		_hurricane(Vector3(cx, 2.02, zf - 0.55), 1.0)
	Props.oil_drum(dress, Vector3(10.0, 0, 24.95), "rust")
	Props.flames(dress, Vector3(10.0, 0.92, 24.95), 0.42, 0.55, 20)
	Props.embers(dress, Vector3(10.0, 1.1, 24.95), 0.2, 8)
	lamp(Vector3(10.0, 1.6, 24.95), Color(1.0, 0.5, 0.2), 2.2, 10.0, 0.35, 0.6)
	_noshadow(B(Vector3(9.0, 0.0, 24.0), Vector3(11.0, 0.012, 25.6), "snow_trodden", false))
	# ---- the gable windows: a steel three-light with bars in each end wall, lit from inside; its frame on the inner face
	for side: Array in [[KAUE_X0 - 0.15, -1.0], [KAUE_X1 + 0.15, 1.0]]:
		var fx2: float = float(side[0])
		var o: float = float(side[1])
		var wa: Vector3 = Vector3(fx2, 1.7, 28.5)
		var wb: Vector3 = Vector3(fx2 + o * 0.08, 2.5, 29.7)
		B(Vector3(minf(wa.x, wb.x), wa.y - 0.1, wa.z - 0.1), Vector3(maxf(wa.x, wb.x), wb.y + 0.1, wb.z + 0.1), "concrete")
		_noshadow(B(Vector3(minf(fx2 + o * 0.07, fx2 + o * 0.1), 1.75, 28.55), Vector3(maxf(fx2 + o * 0.07, fx2 + o * 0.1), 2.45, 29.65), "lantern_glass", false))
		for mz: float in [28.9, 29.3]:
			B(Vector3(minf(fx2 + o * 0.1, fx2 + o * 0.12), 1.75, mz - 0.015), Vector3(maxf(fx2 + o * 0.1, fx2 + o * 0.12), 2.45, mz + 0.015), "iron")
		B(Vector3(minf(fx2 + o * 0.1, fx2 + o * 0.12), 2.08, 28.55), Vector3(maxf(fx2 + o * 0.1, fx2 + o * 0.12), 2.12, 29.65), "iron")
		B(Vector3(minf(fx2, fx2 + o * 0.14), 1.58, 28.4), Vector3(maxf(fx2, fx2 + o * 0.14), 1.7, 29.8), "concrete")   # the sill
		lamp(Vector3(fx2 + o * 0.5, 2.1, 29.1), Color(1.0, 0.7, 0.4), 0.7, 5.0, 0.08)
		var ix: float = fx2 - o * T   # the inner face
		B(Vector3(minf(ix, ix - o * 0.06), 1.6, 28.4), Vector3(maxf(ix, ix - o * 0.06), 2.6, 29.8), "beam")
		_noshadow(B(Vector3(minf(ix - o * 0.02, ix - o * 0.07), 1.7, 28.5), Vector3(maxf(ix - o * 0.02, ix - o * 0.07), 2.5, 29.7), "window_dark", false))
		B(Vector3(minf(ix - o * 0.07, ix - o * 0.09), 1.7, 29.08), Vector3(maxf(ix - o * 0.07, ix - o * 0.09), 2.5, 29.12), "beam")
	# ---- inside: the floor and its drain, the boarded underside of the lean-to on its rafters, the wall plates
	_noshadow(B(Vector3(x0, 0.0, z0), Vector3(x1, 0.012, wz), "concrete_floor", false))
	_noshadow(CYL(Vector3(10.15, 0.014, 29.2), 0.3, 0.004, "steel_grate"))
	var c_mid: Vector3 = Vector3(10.0, _kaue_roof_y((z0 + wz) * 0.5) - 0.07, (z0 + wz) * 0.5)
	var c_len: float = (wz - z0) / cos(atan(slope))
	_noshadow(OB(c_mid, Vector3(x1 - x0, 0.03, c_len), "planks", Vector3(-ang, 0, 0)))
	for jx: float in [4.65, 5.5, 6.5, 7.5, 8.5, 9.5, 10.5, 11.5, 12.5, 13.5, 14.5, 15.35]:
		OB(Vector3(jx, c_mid.y - 0.16, c_mid.z), Vector3(0.1, 0.16, c_len), "beam", Vector3(-ang, 0, 0))
	B(Vector3(x0, KAUE_H - 0.5, z0), Vector3(x1, KAUE_H - 0.26, z0 + 0.08), "beam")   # the front wall plate over the lintels
	B(Vector3(x0, KAUE_BACK - 0.3, wz - 0.1), Vector3(x1, KAUE_BACK - 0.08, wz), "beam")   # the back plate on the yard wall
	# the benches (over KauePropBenchW / E), boots and a lunch pail under the west one, clogs under the east one
	for bx: Array in [[x0, x0 + 0.45], [x1 - 0.45, x1]]:
		B(Vector3(float(bx[0]), 0.4, 27.2), Vector3(float(bx[1]), 0.45, wz), "planks")
		for bz: float in [27.4, 28.85, 30.3, 31.7]:
			B(Vector3(float(bx[0]) + 0.05, 0, bz - 0.03), Vector3(float(bx[1]) - 0.05, 0.4, bz + 0.03), "beam")
	for k3: int in 2:
		OB(Vector3(x0 + 0.22, 0.12, 28.1 + k3 * 0.16), Vector3(0.3, 0.24, 0.11), "leather", Vector3(0, -8 + k3 * 16, 0))
	CYL(Vector3(x0 + 0.25, 0.1, 29.6), 0.09, 0.2, "zinc")
	for k4: int in 2:
		OB(Vector3(x1 - 0.22, 0.06, 30.1 + k4 * 0.15), Vector3(0.28, 0.12, 0.1), "beam", Vector3(0, 5, 0))
	# the lockers (over YardPropLockers): eleven steel doors, vents and handles, two hanging open, a jacket in one
	B(Vector3(4.7, 0, 31.35), Vector3(9.1, 1.9, wz), "machine_grey")
	for k5: int in 11:
		var lx2: float = 4.7 + k5 * 0.4
		if k5 == 3 or k5 == 8:
			B(Vector3(lx2 + 0.03, 0.08, 31.36), Vector3(lx2 + 0.37, 1.84, 31.4), "black_paint")
			OB(Vector3(lx2 + 0.37, 0.96, 31.15), Vector3(0.03, 1.76, 0.36), "machine_green", Vector3(0, 70, 0))
			if k5 == 3:
				OB(Vector3(lx2 + 0.2, 1.3, 31.5), Vector3(0.28, 0.7, 0.12), "feldgrau")
		else:
			B(Vector3(lx2 + 0.02, 0.05, 31.33), Vector3(lx2 + 0.38, 1.85, 31.35), "machine_green")
			for vy: float in [0.3, 0.38, 1.6, 1.68]:
				B(Vector3(lx2 + 0.1, vy, 31.325), Vector3(lx2 + 0.3, vy + 0.03, 31.33), "black_paint")
		B(Vector3(lx2 + 0.3, 0.95, 31.31), Vector3(lx2 + 0.34, 1.05, 31.33), "steel")
		_label(str(k5 + 1), Vector3(lx2 + 0.2, 1.75, 31.32), 180.0, 12, Color(0.9, 0.88, 0.8, 0.8))
	# the stove (over YardPropStove): a cast-iron drum on its plate, the flue up into the stack, the fire door's glow,
	# the coal scuttle and the poker; its warm light is the one the spawn has before the power
	CYL(Vector3(10.15, 0.04, 30.7), 0.4, 0.08, "iron")
	CYL(Vector3(10.15, 0.68, 30.7), 0.3, 1.0, "iron")
	CYL(Vector3(10.15, 1.21, 30.7), 0.34, 0.06, "iron")
	CYL(Vector3(10.15, 2.5, 30.7), 0.08, 2.6, "iron")
	_noshadow(B(Vector3(10.0, 0.35, 30.385), Vector3(10.3, 0.55, 30.4), "ember"))
	for gy: float in [0.4, 0.47]:
		B(Vector3(10.0, gy, 30.38), Vector3(10.3, gy + 0.015, 30.385), "iron")
	Props.embers(dress, Vector3(10.15, 0.5, 30.3), 0.1, 6)
	lamp(Vector3(10.15, 0.9, 29.9), Color(1.0, 0.5, 0.2), 2.2, 10.0, 0.3, 0.5)
	# (T-239: the stove stands on a brick hearth out from the wall with its coal box behind it, and the scuttle beside the
	# box: YardPropStove now reaches the wall, and the scuttle stood loose in the middle of the floor)
	B(Vector3(9.7, 0.0, 30.25), Vector3(10.6, 0.04, wz), "brick")
	B(Vector3(9.78, 0.04, 31.2), Vector3(10.52, 0.62, wz), "planks")
	for cbx: float in [9.78, 10.47]:
		B(Vector3(cbx, 0.04, 31.18), Vector3(cbx + 0.05, 0.66, 31.24), "beam")
	_noshadow(Props.ball(dress, Vector3(10.15, 0.62, 31.5), Vector3(0.66, 0.2, 0.5), "coal"))
	CYL(Vector3(9.45, 0.2, 31.55), 0.16, 0.4, "iron")
	Props.ball(dress, Vector3(9.45, 0.4, 31.55), Vector3(0.26, 0.1, 0.26), "coal")
	Props.strut(dress, Vector3(10.75, 0.0, 31.8), Vector3(10.9, 1.1, 31.6), 0.02, "iron", true)
	# the miners' tag board: a brass tag on a hook per man; the empty hooks are the men still down there
	B(Vector3(11.0, 1.15, wz - 0.06), Vector3(13.2, 2.3, wz), "planks")
	B(Vector3(10.95, 2.3, wz - 0.1), Vector3(13.25, 2.38, wz), "beam")
	_label("MARKENKONTROLLE", Vector3(12.1, 2.55, wz - 0.02), 180.0, 26, Color(0.85, 0.82, 0.72, 0.85))
	var trng: RandomNumberGenerator = RandomNumberGenerator.new()
	trng.seed = 1938
	for row: int in 4:
		for col: int in 10:
			var tp: Vector3 = Vector3(11.2 + col * 0.2, 2.1 - row * 0.24, wz - 0.06)
			B(tp + Vector3(-0.008, 0.02, -0.04), tp + Vector3(0.008, 0.05, 0.0), "iron")
			if trng.randf() < 0.35:
				continue
			_noshadow(B(tp + Vector3(-0.035, -0.06, -0.035), tp + Vector3(0.035, 0.02, -0.02), "brass"))
	# the lamp rack (over YardPropRack): two shelves of miners' lamps
	for rx2: float in [13.65, 15.25]:
		B(Vector3(rx2 - 0.04, 0, 31.47), Vector3(rx2 + 0.04, 1.9, wz), "beam")
	for sy: float in [0.95, 1.55]:
		B(Vector3(13.6, sy, 31.47), Vector3(15.3, sy + 0.04, wz), "planks")
		for li: int in 6:
			var lx3: float = 13.8 + li * 0.27
			if (li + int(sy * 10.0)) % 4 == 0:
				continue   # a lamp gone with its man
			CYL(Vector3(lx3, sy + 0.14, 31.66), 0.06, 0.2, "brass")
			_noshadow(CYL(Vector3(lx3, sy + 0.27, 31.66), 0.045, 0.06, "lantern_glass"))
	# the clothes baskets on their chains under the rafters: two rows over a bar each; the high ones are still down there
	for row2: Array in [[28.1, 0], [29.9, 1]]:
		var bz2: float = float(row2[0])
		var ry: float = _kaue_roof_y(bz2) - 0.3
		B(Vector3(x0, ry - 0.04, bz2 - 0.04), Vector3(x1, ry + 0.04, bz2 + 0.04), "iron")
		for k6: int in 9:
			var bx3: float = 5.2 + k6 * 1.3
			if absf(bx3 - 10.15) < 0.75 and bz2 > 29.0:
				continue   # the stove's flue
			var high: bool = (k6 + int(row2[1])) % 3 == 0
			var by: float = ry - 0.45 if high else 2.6
			Props.strut(dress, Vector3(bx3, ry, bz2), Vector3(bx3, by, bz2), 0.02, "iron", true)
			CYL(Vector3(bx3, by - 0.15, bz2), 0.21, 0.3, "steel_grate")   # the wire basket
			CYL(Vector3(bx3, by - 0.3, bz2), 0.22, 0.02, "iron")
			CYL(Vector3(bx3, by, bz2), 0.23, 0.02, "iron")
			for a: float in [0.0, 90.0]:
				OB(Vector3(bx3, by - 0.15, bz2), Vector3(0.015, 0.3, 0.015), "iron", Vector3(0, a, 0))
			if high:
				continue
			if k6 % 2 == 0:
				OB(Vector3(bx3 + 0.12, by - 0.45, bz2), Vector3(0.26, 0.4, 0.1), "feldgrau" if k6 % 4 == 0 else "cloth_navy", Vector3(0, 20, 6))
			else:
				OB(Vector3(bx3, by - 0.02, bz2 + 0.05), Vector3(0.12, 0.26, 0.3), "leather", Vector3(0, 30, 0))
	for k7: int in 6:   # the chains' cleats along the west wall
		B(Vector3(x0, 1.55, 27.4 + k7 * 0.6), Vector3(x0 + 0.08, 1.65, 27.5 + k7 * 0.6), "iron")
	# the wash trough on the pier, its taps and pipe; the shift board over it
	B(Vector3(9.1, 0.78, z0), Vector3(10.9, 0.86, z0 + 0.42), "zinc")
	B(Vector3(9.12, 0.8, z0 + 0.02), Vector3(10.88, 0.9, z0 + 0.4), "puddle")
	for lz2: float in [9.2, 10.8]:
		B(Vector3(lz2 - 0.03, 0, z0 + 0.1), Vector3(lz2 + 0.03, 0.78, z0 + 0.16), "iron")
	B(Vector3(9.1, 1.18, z0), Vector3(10.9, 1.22, z0 + 0.04), "iron")
	for tx2: float in [9.5, 10.0, 10.5]:
		CYL(Vector3(tx2, 1.08, z0 + 0.08), 0.02, 0.22, "brass")
		OB(Vector3(tx2, 0.98, z0 + 0.14), Vector3(0.03, 0.03, 0.14), "brass")
	B(Vector3(9.4, 1.6, z0), Vector3(10.6, 2.3, z0 + 0.04), "black_paint")
	B(Vector3(9.36, 1.56, z0), Vector3(10.64, 1.6, z0 + 0.06), "beam")
	B(Vector3(9.36, 2.3, z0), Vector3(10.64, 2.34, z0 + 0.06), "beam")
	_label("SCHICHT III - 23. XII.", Vector3(10.0, 2.1, z0 + 0.05), 0.0, 20, Color(0.9, 0.9, 0.86, 0.85))
	# (T-247: the timetable's small print under the shift board is gone)
	# the broom and the bucket in the north-east corner, a coat on the wall, duckboards along the benches
	Props.strut(dress, Vector3(15.55, 0.02, 26.6), Vector3(15.75, 1.45, 26.35), 0.025, "pine", true)
	OB(Vector3(15.5, 0.03, 26.7), Vector3(0.3, 0.06, 0.1), "straw_floor", Vector3(0, -30, 0))
	CYL(Vector3(15.35, 0.15, 27.0), 0.14, 0.3, "zinc")
	OB(Vector3(x1 - 0.08, 1.5, 28.4), Vector3(0.1, 0.9, 0.42), "cloth_navy", Vector3(0, 0, 0))
	for dxx: Array in [[x0 + 0.5, x0 + 1.3], [x1 - 1.3, x1 - 0.5]]:
		for sz: int in 7:
			B(Vector3(float(dxx[0]), 0.012, 27.3 + sz * 0.5), Vector3(float(dxx[1]), 0.042, 27.42 + sz * 0.5), "planks")
	# light: two hurricane lanterns on the benches, the lantern over the lockers, the two pendants that come on with the yard
	_hurricane(Vector3(x0 + 0.22, 0.45, 27.4), 0.9)
	_hurricane(Vector3(x1 - 0.22, 0.45, 30.7), 0.9)
	Props.wall_lamp(dress, Vector3(7.0, 2.5, wz), 0.0)
	lamp(Vector3(7.0, 2.3, 31.1), Color(1.0, 0.68, 0.38), 1.3, 9.0, 0.08)
	for pxx: float in [7.0, 13.0]:
		pendant("A_MINEHEAD", Vector3(pxx, KAUE_H - 0.95, 29.0), _kaue_roof_y(29.0) - 0.1, "enamel_green")
		power("A_MINEHEAD", Vector3(pxx, KAUE_H - 1.05, 29.0), 8.0, 1.1, INCAND)
	_dress_kaue_detail()


## T-568 (the owner's "more detail to the starting location"): what a shift leaves behind in the Waschkaue and before
## it. Inside: the men's coats, helmets and towels on hook rails over both benches, a shelf of helmets and lunch tins
## over the west one, mugs, a newspaper and a flask on the benches, the hot-water tank over the tag board with its
## pipe under the rafters down to the trough's taps, a clock, the "GLÜCK AUF" board over the lockers, the notice
## board and the dressing box by the doors, grating mats, snow trodden in and wet prints to the benches. Outside:
## icicles along the gutter, enamel plates on the corner pilasters, a shovel and a broom against them, boards laid
## from each doorway into the yard, the eaves' drain with ice under the downpipes, a vent with steam on the roof, the
## siren horn and the wires to the hoist house and the Administration. All of it is dressing: nothing here has a
## collider, and it lies flat, hangs on a wall, sits on a solid bench or hangs overhead, so the yard's navigation and
## the squad's way through the doors are as they were.
func _dress_kaue_detail() -> void:
	var x0: float = KAUE_X0 + 0.15
	var x1: float = KAUE_X1 - 0.15
	var z0: float = KAUE_Z0 + 0.15
	var zf: float = KAUE_Z0 - 0.15
	var wz: float = KAUE_ZW
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 2312
	var cloths: Array = ["cloth_navy", "feldgrau", "leather", "cloth_cream", "cloth_navy", "feldgrau"]
	# ---- the hook rails over the benches (clear of the gable windows): a coat, a helmet, a towel or a satchel a hook
	for side: Array in [[x0, 1.0], [x1, -1.0]]:
		var wx: float = float(side[0])
		var o: float = float(side[1])
		for run: Array in [[27.35, 28.25], [29.95, 31.35]]:
			B(Vector3(minf(wx, wx + o * 0.03), 1.78, float(run[0])), Vector3(maxf(wx, wx + o * 0.03), 1.86, float(run[1])), "beam")
			var hz: float = float(run[0]) + 0.12
			while hz < float(run[1]) - 0.05:
				Props.strut(dress, Vector3(wx + o * 0.03, 1.81, hz), Vector3(wx + o * 0.1, 1.83, hz), 0.014, "iron", true)
				var pick: int = rng.randi_range(0, 5)
				var hx: float = wx + o * 0.11
				if pick <= 1:   # a work coat, its collar on the hook
					OB(Vector3(hx, 1.42, hz), Vector3(0.11, 0.78, 0.34), str(cloths[rng.randi_range(0, 5)]), Vector3(0, rng.randf_range(-7, 7), o * -3.0))
					OB(Vector3(hx, 1.78, hz), Vector3(0.12, 0.1, 0.2), "leather")
				elif pick == 2:   # a helmet by its strap
					_noshadow(Props.ball(dress, Vector3(hx + o * 0.04, 1.68, hz), Vector3(0.25, 0.17, 0.27), "helmet"))
					Props.strut(dress, Vector3(hx, 1.82, hz), Vector3(hx + o * 0.04, 1.74, hz), 0.012, "leather")
				elif pick == 3:   # a towel
					OB(Vector3(hx - o * 0.03, 1.5, hz), Vector3(0.03, 0.6, 0.22), "linen", Vector3(0, 0, o * -2.0))
				elif pick == 4:   # a satchel on its strap
					Props.strut(dress, Vector3(hx - o * 0.03, 1.82, hz), Vector3(hx, 1.4, hz), 0.014, "leather")
					OB(Vector3(hx, 1.27, hz), Vector3(0.1, 0.26, 0.3), "leather", Vector3(0, 0, o * -4.0))
				hz += 0.26
	# the west wall's shelf over the window (the east wall's baskets hang against it): helmets, lunch tins, a folded blanket
	B(Vector3(x0, 2.72, 27.3), Vector3(x0 + 0.26, 2.75, 31.3), "planks")
	for bz: float in [27.5, 28.2, 30.0, 31.1]:   # (clear of the window's frame)
		Props.strut(dress, Vector3(x0 + 0.02, 2.5, bz), Vector3(x0 + 0.24, 2.72, bz), 0.02, "iron")
	var sz: float = 27.5
	while sz < 31.2:
		var kind: int = rng.randi_range(0, 4)
		if kind <= 1:
			_noshadow(Props.ball(dress, Vector3(x0 + 0.13, 2.83, sz), Vector3(0.24, 0.17, 0.26), "helmet"))
			B(Vector3(x0 + 0.02, 2.75, sz - 0.14), Vector3(x0 + 0.24, 2.765, sz + 0.14), "helmet")   # its brim
		elif kind == 2:
			OB(Vector3(x0 + 0.13, 2.81, sz), Vector3(0.14, 0.11, 0.22), "tin", Vector3(0, rng.randf_range(-12, 12), 0))
			Props.cable(dress, Vector3(x0 + 0.13, 2.865, sz - 0.08), Vector3(x0 + 0.13, 2.865, sz + 0.08), -0.05, 0.005, 4, "iron")
		elif kind == 3:
			OB(Vector3(x0 + 0.13, 2.8, sz), Vector3(0.2, 0.09, 0.3), "cloth_cream" if rng.randf() < 0.5 else "feldgrau", Vector3(0, rng.randf_range(-6, 6), 0))
		sz += rng.randf_range(0.38, 0.52)
	# ---- on the benches (their tops are solid): a mug, soap on a folded towel and a newspaper on the west one; a flask,
	# a lunch tin, a helmet and a pair of gloves on the east one
	CYL(Vector3(x0 + 0.2, 0.5, 28.75), 0.045, 0.09, "enamel_white")
	Props.strut(dress, Vector3(x0 + 0.245, 0.47, 28.75), Vector3(x0 + 0.275, 0.53, 28.75), 0.012, "enamel_white")
	OB(Vector3(x0 + 0.24, 0.47, 29.15), Vector3(0.24, 0.04, 0.32), "linen", Vector3(0, 6, 0))
	OB(Vector3(x0 + 0.24, 0.505, 29.12), Vector3(0.07, 0.03, 0.1), "wax", Vector3(0, 25, 0))
	_noshadow(OB(Vector3(x0 + 0.23, 0.455, 30.35), Vector3(0.3, 0.008, 0.42), "paper_old", Vector3(0, -9, 0)))
	_noshadow(OB(Vector3(x0 + 0.27, 0.462, 30.33), Vector3(0.28, 0.006, 0.2), "paper", Vector3(0, -3, 0)))
	OB(Vector3(x0 + 0.2, 0.47, 31.2), Vector3(0.24, 0.04, 0.12), "leather", Vector3(0, 14, 0))
	OB(Vector3(x0 + 0.26, 0.47, 31.34), Vector3(0.24, 0.04, 0.12), "leather", Vector3(0, -8, 0))
	CYL(Vector3(x1 - 0.2, 0.58, 27.75), 0.045, 0.26, "chrome_worn")
	CYL(Vector3(x1 - 0.2, 0.725, 27.75), 0.035, 0.03, "black_paint")
	OB(Vector3(x1 - 0.24, 0.5, 28.1), Vector3(0.15, 0.1, 0.23), "tin", Vector3(0, -12, 0))
	_noshadow(Props.ball(dress, Vector3(x1 - 0.23, 0.54, 29.35), Vector3(0.25, 0.17, 0.27), "helmet"))
	B(Vector3(x1 - 0.36, 0.45, 29.2), Vector3(x1 - 0.1, 0.465, 29.5), "helmet")
	OB(Vector3(x1 - 0.22, 0.49, 29.85), Vector3(0.3, 0.08, 0.36), "cloth_navy", Vector3(0, 4, 0))
	# ---- the back wall: the hot-water tank over the tag board on its brackets, fed from the stove's stack; its pipe runs
	# under the boards of the roof beside a rafter to the pier and drops to the taps, a stop valve at hand height
	CYL(Vector3(11.85, 3.3, 31.55), 0.26, 1.5, "zinc", Vector3(0, 0, 90))
	for tx: float in [11.25, 11.85, 12.45]:
		CYL(Vector3(tx, 3.3, 31.55), 0.268, 0.04, "iron", Vector3(0, 0, 90))
	for tx2: float in [11.35, 12.35]:
		B(Vector3(tx2 - 0.03, 3.0, 31.3), Vector3(tx2 + 0.03, 3.05, wz), "iron")
		Props.strut(dress, Vector3(tx2, 2.75, wz - 0.02), Vector3(tx2, 3.0, 31.36), 0.03, "iron")
	Props.pipe(dress, Vector3(10.3, 3.36, 31.0), Vector3(10.3, 3.36, 31.55), 0.035, "copper")   # out of the stack's back
	Props.pipe(dress, Vector3(10.3, 3.36, 31.55), Vector3(11.1, 3.36, 31.55), 0.035, "copper")
	Props.gauge(dress, Vector3(12.25, 3.3, 31.28), 0.0, 0.07)
	var px: float = 10.75
	var py: float = _kaue_roof_y(z0 + 0.12) - 0.12
	Props.pipe(dress, Vector3(11.1, 3.5, 31.55), Vector3(px, _kaue_roof_y(31.55) - 0.12, 31.55), 0.03, "copper")
	Props.pipe(dress, Vector3(px, _kaue_roof_y(31.55) - 0.12, 31.55), Vector3(px, py, z0 + 0.12), 0.03, "copper")
	Props.pipe(dress, Vector3(px, py, z0 + 0.12), Vector3(px, 1.22, z0 + 0.12), 0.03, "copper")
	for cy: float in [1.75, 2.45]:   # its clips on the pier
		B(Vector3(px - 0.05, cy, z0), Vector3(px + 0.05, cy + 0.03, z0 + 0.16), "iron")
	Props.valve_wheel(dress, Vector3(px, 1.5, z0 + 0.19), 0.0, 0.07)
	# the clock over the lamp rack (ten to eleven: the night shift is an hour in) and the greeting over the lockers
	CYL(Vector3(14.45, 2.62, wz - 0.03), 0.23, 0.06, "brass", Vector3(90, 0, 0))
	_noshadow(CYL(Vector3(14.45, 2.62, wz - 0.065), 0.2, 0.012, "gauge_face", Vector3(90, 0, 0)))
	# (the dial faces north, so its left is the world's +X: the hour hand 35 degrees before twelve, the minute hand on ten)
	_noshadow(OB(Vector3(14.45 + 0.034, 2.62 + 0.049, wz - 0.075), Vector3(0.014, 0.12, 0.006), "black_paint", Vector3(0, 0, -35)))
	_noshadow(OB(Vector3(14.45 + 0.074, 2.62 + 0.043, wz - 0.078), Vector3(0.01, 0.17, 0.006), "black_paint", Vector3(0, 0, -60)))
	_noshadow(CYL(Vector3(14.45, 2.62, wz - 0.08), 0.015, 0.012, "brass", Vector3(90, 0, 0)))
	B(Vector3(5.5, 3.0, wz - 0.035), Vector3(8.5, 3.36, wz), "enamel_green")
	B(Vector3(5.46, 2.96, wz - 0.03), Vector3(8.54, 3.4, wz - 0.005), "black_paint")
	_label("GLÜCK  AUF", Vector3(7.0, 3.18, wz - 0.04), 180.0, 44, Color(0.93, 0.9, 0.8, 0.95))
	# ---- by the doors: the notice board on the west wall (the roster, the safety rules, a hand-written note), the
	# dressing box inside the east doorway
	B(Vector3(x0, 1.22, 26.3), Vector3(x0 + 0.025, 2.08, 27.14), "board_wood")
	B(Vector3(x0, 2.08, 26.27), Vector3(x0 + 0.045, 2.13, 27.17), "beam")
	_label("AUSHANG", Vector3(x0 + 0.03, 2.2, 26.72), 90.0, 16, Color(0.85, 0.82, 0.72, 0.85))
	for sheet: Array in [[26.35, 1.55, 0.3, 0.44, "paper", 2.0], [26.7, 1.62, 0.24, 0.34, "paper_old", -3.0],
			[26.98, 1.52, 0.14, 0.2, "paper", 5.0], [26.7, 1.28, 0.38, 0.26, "paper_old", 1.0], [26.36, 1.27, 0.26, 0.2, "paper", -4.0]]:
		_noshadow(OB(Vector3(x0 + 0.03, float(sheet[1]) + float(sheet[3]) * 0.5, float(sheet[0]) + float(sheet[2]) * 0.5),
			Vector3(0.004, float(sheet[3]), float(sheet[2])), str(sheet[4]), Vector3(float(sheet[5]), 0, 0)))
	B(Vector3(15.5, 1.58, z0), Vector3(15.8, 2.0, z0 + 0.13), "enamel_white")   # (over the broom's handle)
	B(Vector3(15.49, 1.77, z0 + 0.13), Vector3(15.81, 1.8, z0 + 0.135), "iron")
	B(Vector3(15.63, 1.68, z0 + 0.13), Vector3(15.67, 1.73, z0 + 0.15), "brass")
	_label("VERBAND", Vector3(15.65, 1.91, z0 + 0.14), 0.0, 9, Color(0.12, 0.12, 0.14, 0.9))
	# ---- the floor: a grating mat in each doorway, the snow trodden in over it, wet prints to both benches, the wet
	# round the drain and under the trough
	for d: Array in KAUE_DOORS:
		var dc: float = (float(d[0]) + float(d[1])) * 0.5
		_noshadow(B(Vector3(dc - 0.9, 0.012, zf - 0.05), Vector3(dc + 0.9, 0.028, z0 + 0.4), "steel_grate", false))
		for edge: float in [dc - 0.93, dc + 0.9]:
			_noshadow(B(Vector3(edge, 0.012, zf - 0.08), Vector3(edge + 0.03, 0.032, z0 + 0.43), "iron", false))
		_noshadow(Props.ball(dress, Vector3(dc + 0.2, 0.03, z0 + 0.05), Vector3(1.3, 0.02, 0.7), "snow_trodden"))
		_noshadow(Props.ball(dress, Vector3(dc - 0.5, 0.016, z0 + 0.75), Vector3(0.6, 0.012, 0.45), "snow_dust"))
		var to_x: float = x0 + 1.5 if dc < 10.0 else x1 - 1.5   # (they stop at the duckboards)
		for step: int in 7:
			var t: float = float(step) / 6.0
			var fp: Vector3 = Vector3(lerpf(dc, to_x, t), 0.014, lerpf(z0 + 0.7, 28.2, t))
			var across: float = 0.11 if step % 2 == 0 else -0.11
			_noshadow(OB(fp + Vector3(across, 0, 0), Vector3(0.1, 0.004, 0.26), "wet_concrete",
				Vector3(0, rad_to_deg(atan2(to_x - dc, 28.2 - (z0 + 0.7))) + (6.0 if step % 2 == 0 else -6.0), 0)))
	_noshadow(Props.ball(dress, Vector3(10.15, 0.0125, 29.2), Vector3(1.7, 0.005, 1.3), "wet_concrete"))   # (under the grate's top)
	_noshadow(B(Vector3(9.0, 0.012, z0 + 0.02), Vector3(11.0, 0.016, z0 + 0.75), "wet_concrete", false))
	# ---- outside. Icicles along the gutter and at the barge boards' ends, longest where the downpipes choke
	var zr0: float = zf - 0.45
	var gy: float = _kaue_roof_y(zr0) - 0.27
	var ix: float = 3.75
	while ix < 16.3:
		var near_pipe: float = minf(absf(ix - 3.7), absf(ix - 16.3))
		var len_i: float = rng.randf_range(0.1, 0.32) + (0.3 if near_pipe < 0.9 else 0.0)
		if rng.randf() < 0.82 and absf(ix - 16.0) > 0.24:   # (none through the siren horn)
			_noshadow(Props._mesh(dress, Props.unit_tip(), Vector3(ix, gy - len_i * 0.5, zr0 - 0.02 + rng.randf_range(-0.03, 0.03)),
				Vector3(rng.randf_range(0.035, 0.07), len_i, rng.randf_range(0.035, 0.07)), "frosted", Vector3(180, 0, 0)))
		ix += rng.randf_range(0.16, 0.42)
	# enamel plates on the corner pilasters, under their lanterns
	for plate: Array in [[4.0, "SCHICHTWECHSEL\n6  ·  14  ·  22"], [16.0, "ZUTRITT NUR\nFÜR BELEGSCHAFT"]]:
		var cx: float = float(plate[0])
		B(Vector3(cx - 0.22, 1.5, zf - 0.165), Vector3(cx + 0.22, 1.84, zf - 0.15), "black_paint")
		B(Vector3(cx - 0.205, 1.515, zf - 0.172), Vector3(cx + 0.205, 1.825, zf - 0.163), "enamel_white")
		_label(str(plate[1]), Vector3(cx, 1.67, zf - 0.176), 180.0, 11, Color(0.1, 0.1, 0.12, 0.95))
	# a snow shovel against the west pilaster and a yard broom against the east one (flat to the wall, out of the doorways)
	# (east and west of the downpipes' shoes)
	Props.strut(dress, Vector3(4.1, 0.3, zf - 0.42), Vector3(4.14, 1.45, zf - 0.19), 0.03, "pine", true)
	OB(Vector3(4.1, 0.18, zf - 0.45), Vector3(0.3, 0.36, 0.02), "zinc", Vector3(-11, 0, 0))
	Props.strut(dress, Vector3(15.9, 0.1, zf - 0.4), Vector3(15.86, 1.45, zf - 0.19), 0.028, "pine", true)
	OB(Vector3(15.9, 0.07, zf - 0.41), Vector3(0.34, 0.14, 0.07), "straw_floor", Vector3(-10, 0, 0))
	# boards laid from each doorway out to the trodden lane, snow banked along them; the eaves' drain under the drip
	# line, ice where the downpipes spill
	for d2: Array in KAUE_DOORS:
		var bc: float = (float(d2[0]) + float(d2[1])) * 0.5
		for k: int in 5:
			var bx: float = bc - 0.56 + k * 0.28
			_noshadow(OB(Vector3(bx, 0.03, 24.35 + (k % 2) * 0.07), Vector3(0.25, 0.035, 2.5 - (k % 3) * 0.12), "planks", Vector3(0, (k % 2) * 1.2 - 0.6, 0)))
		for cz: float in [23.5, 24.4, 25.2]:
			_noshadow(B(Vector3(bc - 0.72, 0.0, cz - 0.05), Vector3(bc + 0.72, 0.016, cz + 0.05), "beam", false))
		# (low and wide, in the trodden snow's material: a steep bank in the yard's own snow stood dark beside the lit boards)
		for bank: float in [bc - 1.02, bc + 1.02]:
			_noshadow(Props.ball(dress, Vector3(bank, 0, 24.3), Vector3(0.66, 0.07, 2.7), "snow_trodden"))
	_noshadow(B(Vector3(4.35, 0.012, zr0 - 0.12), Vector3(15.65, 0.02, zr0 + 0.1), "steel_grate", false))
	for dx: float in [3.95, 16.05]:
		_noshadow(Props.ball(dress, Vector3(dx, 0.014, zr0 + 0.1), Vector3(1.1, 0.014, 0.8), "puddle"))
		_noshadow(Props.ball(dress, Vector3(dx, 0.02, zr0 + 0.1), Vector3(0.45, 0.07, 0.36), "frosted"))
	decal(Vector3(10.0, 0.0, 24.95), Vector3(3.0, 0.6, 3.0), Color(0.05, 0.04, 0.035, 0.6))   # the brazier's soot on the snow
	# ---- on the roof: the wash room's vent with its steam, west of the stove's stack
	var vy: float = _kaue_roof_y(29.0)
	CYL(Vector3(6.5, vy + 0.32, 29.0), 0.11, 0.7, "zinc")
	_noshadow(Props.cone(dress, Vector3(6.5, vy + 0.74, 29.0), 0.2, 0.14, "zinc"))
	Props.smoke(dress, Vector3(6.5, vy + 0.9, 29.0), 0.12, 0.5, 8)
	# ---- the siren horn on the east corner and the wires: horn to the hoist house, the west corner to the Administration
	# (the horn under the gutter, over the corner lantern's bracket; [insulator, where its bracket meets the wall])
	B(Vector3(15.97, 2.7, zf - 0.42), Vector3(16.03, 2.75, zf - 0.15), "iron")
	_noshadow(Props.cone(dress, Vector3(16.0, 2.78, zf - 0.5), 0.17, 0.34, "machine_grey", Vector3(90, 0, 0)))
	CYL(Vector3(16.0, 2.78, zf - 0.3), 0.06, 0.12, "black_paint", Vector3(90, 0, 0))
	Props.cable(dress, Vector3(16.0, 2.78, zf - 0.24), Vector3(16.2, 3.3, zf - 0.2), -0.04, 0.008, 4, "rubber")
	for post: Array in [[Vector3(16.2, 3.3, zf - 0.2), Vector3(16.2, 3.25, zf - 0.15), Vector3(17.0, 5.3, 19.84), Vector3(17.0, 5.25, 20.0)],
			[Vector3(3.8, 3.3, zf - 0.2), Vector3(3.8, 3.25, zf - 0.15), Vector3(0.3, 3.75, 22.6), Vector3(0.15, 3.7, 22.6)]]:
		for k2: int in 2:
			var ins: Vector3 = post[k2 * 2]
			Props.strut(dress, post[k2 * 2 + 1], ins, 0.02, "iron")
			CYL(ins + Vector3(0, 0.06, 0), 0.03, 0.1, "enamel_white")
			CYL(ins + Vector3(0, 0.02, 0), 0.012, 0.16, "iron")
		Props.cable(dress, (post[0] as Vector3) + Vector3(0, 0.09, 0), (post[2] as Vector3) + Vector3(0, 0.09, 0), 0.22, 0.008, 10, "rubber")


## The Kaue's lean-to roof line at z (the eaves at the front wall, KAUE_BACK at the yard wall).
func _kaue_roof_y(z: float) -> float:
	return KAUE_H + (KAUE_BACK - KAUE_H) * clampf((z - (KAUE_Z0 - 0.15)) / (KAUE_ZW - (KAUE_Z0 - 0.15)), 0.0, 1.0)


## A right-triangle wedge along Z (a gable wall's top under a lean-to): base at c.y, rising to c.y + h at the +Z end.
func _wedge_z(c: Vector3, len_z: float, h: float, thick: float, key: String) -> void:
	var mi: MeshInstance3D = MeshInstance3D.new()
	var pm: PrismMesh = PrismMesh.new()
	pm.size = Vector3.ONE
	pm.left_to_right = 1.0
	mi.mesh = pm
	mi.material_override = Mats.get_mat(key)
	mi.position = c + Vector3(0, h * 0.5, 0)
	mi.rotation_degrees = Vector3(0, -90, 0)
	mi.scale = Vector3(len_z, h, thick)
	dress.add_child(mi)


func _dress_headframe() -> void:
	var base: Array = [Vector2(15.5, 10.5), Vector2(24.5, 10.5), Vector2(24.5, 19.5), Vector2(15.5, 19.5)]
	var top: Array = [Vector2(17.0, 12.0), Vector2(23.0, 12.0), Vector2(23.0, 18.0), Vector2(17.0, 18.0)]
	var y0: float = 6.0
	var y1: float = 27.0
	var tiers: int = 4
	for i: int in 4:
		var bp: Vector2 = base[i]
		var tp: Vector2 = top[i]
		Props.strut(dress, Vector3(bp.x, y0, bp.y), Vector3(tp.x, y1, tp.y), 0.55, "iron")
		# (T-272: the pads are the feet's colliders' size, HF_FOOT; at 1.2 m they reached past the roof's edge and into the walk)
		B(Vector3(bp.x - HF_FOOT, y0, bp.y - HF_FOOT), Vector3(bp.x + HF_FOOT, y0 + 0.3, bp.y + HF_FOOT), "concrete")
	for t: int in tiers + 1:
		var f: float = float(t) / float(tiers)
		var y: float = lerpf(y0, y1, f)
		if t == 0:
			# T-272: the roof is a deck now. No ring beam lying across it, and the lowest tier's cross-bracing starts on a
			# ring at HF_BRACE_Y, 2.4 m over the deck (nobody walks or shoots through a brace, as on Map 0's tower)
			f = (HF_BRACE_Y - y0) / (y1 - y0)
			y = HF_BRACE_Y
		for i2: int in 4:
			var a: Vector2 = (base[i2] as Vector2).lerp(top[i2], f)
			var b: Vector2 = (base[(i2 + 1) % 4] as Vector2).lerp(top[(i2 + 1) % 4], f)
			Props.strut(dress, Vector3(a.x, y, a.y), Vector3(b.x, y, b.y), 0.3, "iron")
			if t < tiers:
				var f2: float = float(t + 1) / float(tiers)
				var y2: float = lerpf(y0, y1, f2)
				var a2: Vector2 = (base[i2] as Vector2).lerp(top[i2], f2)
				var b2: Vector2 = (base[(i2 + 1) % 4] as Vector2).lerp(top[(i2 + 1) % 4], f2)
				Props.strut(dress, Vector3(a.x, y, a.y), Vector3(b2.x, y2, b2.y), 0.14, "iron")
				Props.strut(dress, Vector3(b.x, y, b.y), Vector3(a2.x, y2, a2.y), 0.14, "iron")
	# head platform, railing and the two sheave wheels (axles along Z, ropes run east to the engine house)
	B(Vector3(16.4, 27.0, 11.4), Vector3(23.6, 27.4, 18.6), "steel_grate")
	for e: Array in [[Vector3(16.4, 27.4, 11.4), Vector3(23.6, 27.4, 11.4)], [Vector3(23.6, 27.4, 11.4), Vector3(23.6, 27.4, 18.6)],
			[Vector3(23.6, 27.4, 18.6), Vector3(16.4, 27.4, 18.6)], [Vector3(16.4, 27.4, 18.6), Vector3(16.4, 27.4, 11.4)]]:
		Props.strut(dress, (e[0] as Vector3) + Vector3(0, 1.0, 0), (e[1] as Vector3) + Vector3(0, 1.0, 0), 0.06, "iron")
	for wz: float in [13.6, 16.4]:
		var hub: Vector3 = Vector3(20.0, 30.0, wz)
		var r: float = 2.2
		var prev: Vector3 = hub + Vector3(r, 0, 0)
		for k: int in 20:
			var ang: float = TAU * float(k + 1) / 20.0
			var p: Vector3 = hub + Vector3(cos(ang) * r, sin(ang) * r, 0)
			Props.strut(dress, prev, p, 0.2, "iron")
			prev = p
		for k2: int in 6:
			var ang2: float = TAU * float(k2) / 6.0
			Props.strut(dress, hub, hub + Vector3(cos(ang2) * r, sin(ang2) * r, 0), 0.09, "iron")
		CYL(hub, 0.3, 0.5, "iron", Vector3(90, 0, 0))
		for sx: float in [-1.0, 1.0]:
			Props.strut(dress, Vector3(20.0 + sx * 2.4, 27.4, wz), hub, 0.22, "iron")
		# ropes: down the shaft and across to the winding engine
		Props.strut(dress, Vector3(17.8, 30.0, wz), Vector3(17.8, 6.0, wz), 0.05, "iron", true)
		Props.strut(dress, Vector3(21.2, 31.9, wz), Vector3(28.2, 2.6, 6.2 + (wz - 13.6) * 0.5), 0.05, "iron", true)
	# raking back-legs to the engine house roof
	Props.strut(dress, Vector3(23.0, 27.0, 12.4), Vector3(33.6, 3.5, 5.2), 0.45, "iron")
	Props.strut(dress, Vector3(23.0, 27.0, 17.6), Vector3(33.6, 3.5, 8.8), 0.45, "iron")
	Props.strut(dress, Vector3(27.0, 17.6, 9.6), Vector3(27.0, 17.6, 10.4), 0.3, "iron")
	# the shaft collar on top of the tower base: snow, hatch, stencil, a girder for the bell
	_noshadow(B(Vector3(15.05, 6.0, 10.05), Vector3(24.95, 6.08, 19.95), "snow", false))
	B(Vector3(17.2, 6.0, 12.2), Vector3(22.8, 6.5, 17.8), "iron")
	B(Vector3(17.6, 6.5, 12.6), Vector3(22.4, 6.55, 17.4), "black_paint")
	B(Vector3(17.5, 2.0, 20.0), Vector3(22.5, 2.05, 20.05), "yellow_paint")
	_label("SCHACHT II", Vector3(20, 3.6, 20.05), 0.0, 90, Color(0.85, 0.82, 0.72, 0.85))
	B(Vector3(18.6, 0.0, 9.95), Vector3(21.4, 2.4, 10.0), "iron")
	# floodlights on the frame (powered)
	flood("A_MINEHEAD", Vector3(20.0, 22.0, 18.6), Vector3(17.0, 0.0, 28.0), 38.0, 3.2, 26.0)
	flood("A_MINEHEAD", Vector3(20.0, 22.0, 11.4), Vector3(22.0, 0.0, 2.0), 34.0, 2.6, 26.0)
	flood("A_MINEHEAD", Vector3(4.0, 4.6, 0.45), Vector3(10.0, 0.0, 14.0), 22.0, 3.0, 45.0)
	flood("A_MINEHEAD", Vector3(36.0, 4.6, 0.45), Vector3(31.0, 0.0, 16.0), 22.0, 3.0, 45.0)
	for fp: Vector3 in [Vector3(4.0, 4.12, 0.3), Vector3(36.0, 4.12, 0.3)]:
		Props.strut(dress, fp, fp + Vector3(0, 0.45, 0.1), 0.08, "iron")


## T-272: the headframe deck. An iron railing on the roof's edge over its collider bars (posts, a top rail, a knee rail and
## a toe plate, snow on the top rail), the ladder up the west face on stand-offs with a lantern on a post at its head, the
## frame's ring at HF_BRACE_Y, and the two zip lines (ZIP_LINES): a davit off a south leg with the cable's bracket and a
## marker lamp, the cable down to its landing post with a stay, a snow cap, a lantern, a coil of rope and trodden snow
## where you land (the trolleys are the ZipLines' own). Visual only: the colliders are build_headframe_deck's.
func _dress_headframe_deck() -> void:
	var y: float = HF_DECK
	var c: Array = [Vector3(HF_X0 + 0.05, 0, HF_Z0 + 0.05), Vector3(HF_X1 - 0.05, 0, HF_Z0 + 0.05), Vector3(HF_X1 - 0.05, 0, HF_Z1 - 0.05), Vector3(HF_X0 + 0.05, 0, HF_Z1 - 0.05)]
	for k: int in 4:
		var a: Vector3 = c[k]
		var b: Vector3 = c[(k + 1) % 4]
		var lo: Vector3 = Vector3(minf(a.x, b.x), 0, minf(a.z, b.z))
		var hi: Vector3 = Vector3(maxf(a.x, b.x), 0, maxf(a.z, b.z))
		B(lo + Vector3(-0.025, y + 1.02, -0.025), hi + Vector3(0.025, y + 1.08, 0.025), "iron")   # the top rail
		B(lo + Vector3(-0.015, y + 0.53, -0.015), hi + Vector3(0.015, y + 0.57, 0.015), "iron")   # the knee rail
		B(lo + Vector3(-0.01, y, -0.01), hi + Vector3(0.01, y + 0.14, 0.01), "iron")   # the toe plate
		_noshadow(B(lo + Vector3(-0.03, y + 1.08, -0.03), hi + Vector3(0.03, y + 1.11, 0.03), "snow", false))
		var n: int = int(ceil(a.distance_to(b) / 1.25))
		for j: int in n:   # the posts (the corner one is the next side's first)
			var p: Vector3 = a.lerp(b, float(j) / float(n))
			B(p + Vector3(-0.025, y, -0.025), p + Vector3(0.025, y + 1.08, 0.025), "iron")
	# the ladder up the west face to the deck, its stiles carried 0.9 m over the deck to hold on to, stand-offs to the wall
	Props.ladder(dress, HF_LADDER, 90.0, HF_DECK + 0.9, "iron")
	for sy: float in [0.9, 2.5, 4.1, 5.3]:
		for sz: float in [-0.2, 0.2]:
			_noshadow(B(Vector3(HF_LADDER.x - 0.14, sy, HF_LADDER.z + sz - 0.02), Vector3(HF_X0 - 0.06, sy + 0.05, HF_LADDER.z + sz + 0.02), "iron"))
	# the lantern at the ladder's head: a post on the railing, an arm out over the ladder
	var lp: Vector3 = Vector3(HF_X0 + 0.08, y, HF_LADDER.z + 0.7)
	B(lp + Vector3(-0.03, 0, -0.03), lp + Vector3(0.03, 2.25, 0.03), "iron")
	_noshadow(B(Vector3(HF_X0 - 0.4, y + 2.19, lp.z - 0.015), Vector3(lp.x + 0.03, y + 2.22, lp.z + 0.015), "iron"))
	var lan: Vector3 = Vector3(HF_X0 - 0.35, y + 1.95, lp.z)
	_noshadow(B(lan + Vector3(-0.08, -0.12, -0.08), lan + Vector3(0.08, 0.12, 0.08), "lantern_glass", false))
	_noshadow(B(lan + Vector3(-0.1, 0.12, -0.1), lan + Vector3(0.1, 0.16, 0.1), "iron"))
	lamp(lan, Color(1.0, 0.66, 0.36), 1.6, 9.0, 0.08)
	# the zip lines
	for zl: Array in ZIP_LINES:
		var top: Vector3 = zl[1]
		var foot: Vector3 = zl[2]
		var post_top: Vector3 = foot + Vector3(0, ZIP_POST_H, 0)
		var flat: Vector3 = Vector3(foot.x - top.x, 0, foot.z - top.z).normalized()
		var side: Vector3 = Vector3(-flat.z, 0, flat.x)
		var leg: Vector3 = Vector3(24.5 if top.x > 20.0 else 15.5, HF_BRACE_Y + 0.3, 19.5)   # the south leg it hangs from
		Props.strut(dress, leg, top + Vector3(0, 0.06, 0), 0.08, "iron")   # the davit (all of it over head height on the deck)
		_noshadow(Props.strut(dress, leg + Vector3(0, 0.9, 0), top + Vector3(0, 0.08, 0), 0.03, "iron"))   # its tie up to the leg
		B(top + Vector3(-0.08, -0.1, -0.08), top + Vector3(0.08, 0.1, 0.08), "iron")
		_noshadow(B(top + Vector3(-0.05, 0.1, -0.05), top + Vector3(0.05, 0.4, 0.05), "iron"))
		_noshadow(B(top + Vector3(-0.06, 0.16, -0.06), top + Vector3(0.06, 0.34, 0.06), "lantern_glass", false))   # its marker lamp
		Props.cable(dress, top, post_top, 0.3, 0.022, 16, "iron")
		B(post_top + Vector3(-0.09, -0.08, -0.09), post_top + Vector3(0.09, 0.08, 0.09), "iron")
		var stay: Vector3 = foot + flat * 1.6
		_noshadow(Props.strut(dress, post_top + Vector3(0, -0.2, 0), stay, 0.02, "iron"))   # the stay to its ground anchor, in line with the pull
		_noshadow(B(stay + Vector3(-0.1, 0, -0.1), stay + Vector3(0.1, 0.25, 0.1), "iron"))
		_noshadow(B(foot + Vector3(-0.14, ZIP_POST_H + 0.15, -0.14), foot + Vector3(0.14, ZIP_POST_H + 0.22, 0.14), "snow", false))
		var pl: Vector3 = foot + side * 0.2 + Vector3(0, 2.1, 0)   # a lantern hung on the post, so the landing reads at night
		_noshadow(B(foot + side * 0.1 + Vector3(-0.015, 2.3, -0.015), foot + side * 0.24 + Vector3(0.015, 2.33, 0.015), "iron"))
		_noshadow(B(pl + Vector3(-0.07, -0.11, -0.07), pl + Vector3(0.07, 0.11, 0.07), "lantern_glass", false))
		_noshadow(B(pl + Vector3(-0.08, 0.11, -0.08), pl + Vector3(0.08, 0.14, 0.08), "iron"))
		lamp(pl - flat * 0.25, Color(1.0, 0.62, 0.32), 1.6, 6.5, 0.08)
		Props.rope_coil(dress, foot + side * 0.45 - flat * 0.3, 0.14)
		var land: Vector3 = foot - flat * 0.9
		_noshadow(OB(land + Vector3(0, 0.006, 0), Vector3(1.8, 0.012, 2.4), "snow_trodden", Vector3(0, rad_to_deg(atan2(flat.x, flat.z)), 0)))


func _dress_admin() -> void:
	# exterior: cornice between the floors, eaves, gable roof and chimneys
	B(Vector3(-16.45, 3.45, 7.55), Vector3(0.45, 3.85, 7.85), "stucco_trim")
	B(Vector3(0.15, 3.45, 7.55), Vector3(0.45, 3.85, 32.0), "stucco_trim")
	B(Vector3(-16.45, 3.45, 7.55), Vector3(-16.15, 3.85, 32.0), "stucco_trim")
	B(Vector3(-16.5, 6.9, 7.5), Vector3(0.5, 7.3, 32.5), "stucco_trim")
	Props.gable_roof(dress, Vector3(-16.8, 7.3, 7.2), Vector3(0.8, 7.3, 32.8), 3.2, false)
	for cp: Vector3 in [Vector3(-12.5, 7.3, 12.0), Vector3(-3.5, 7.3, 27.0)]:
		B(cp + Vector3(-0.45, 0, -0.45), cp + Vector3(0.45, 3.8, 0.45), "brick")
		B(cp + Vector3(-0.55, 3.8, -0.55), cp + Vector3(0.55, 4.0, 0.55), "concrete")
	Props.smoke(dress, Vector3(-12.5, 11.4, 12.0), 0.2, 0.7, 14)
	# fake windows that give the facade its rhythm (exterior face only): [pos on the face, yaw facing out]
	var fakes: Array = [
		[Vector3(-13, 0, 7.85), 180.0], [Vector3(-3, 0, 7.85), 180.0], [Vector3(-13, 3.8, 7.85), 180.0], [Vector3(-3, 3.8, 7.85), 180.0],
		[Vector3(0.15, 0, 12.0), 90.0], [Vector3(0.15, 0, 18.0), 90.0], [Vector3(0.15, 3.8, 20.0), 90.0], [Vector3(0.15, 3.8, 26.0), 90.0],
		[Vector3(-16.15, 0, 14.0), -90.0], [Vector3(-16.15, 0, 22.0), -90.0], [Vector3(-16.15, 3.8, 14.0), -90.0], [Vector3(-16.15, 3.8, 24.0), -90.0],
	]
	var fi: int = 0
	for f: Array in fakes:
		var g: Node3D = Props.group(dress, "FakeWindow", f[0], float(f[1]))   # local +Z = outward
		var pane: MeshInstance3D = Props.block(g, Vector3(-0.8, SILL, 0.0), Vector3(0.8, WTOP, 0.02), "window_dark")
		# the rooms with an oil lamp burning show it at the glass (night lamp, upstairs lantern, the filing room)
		if fi in [0, 5, 7] and pane != null:
			pane.material_override = _lit_window()
			_noshadow(pane)
		fi += 1
		Props.block(g, Vector3(-0.04, SILL, 0.0), Vector3(0.04, WTOP, 0.05), "beam")
		Props.block(g, Vector3(-0.8, (SILL + WTOP) * 0.5 - 0.03, 0.0), Vector3(0.8, (SILL + WTOP) * 0.5 + 0.03, 0.05), "beam")
		_admin_surround(g, true)
	# door canopy and sign on the yard side
	B(Vector3(0.15, 2.65, 23.4), Vector3(1.3, 2.8, 26.6), "roof")
	_noshadow(B(Vector3(0.2, 2.8, 23.45), Vector3(1.28, 2.86, 26.55), "snow", false))
	for bz: float in [23.6, 26.4]:
		Props.strut(dress, Vector3(0.15, 2.0, bz), Vector3(1.2, 2.66, bz), 0.07, "iron")
	_label("VERWALTUNG", Vector3(0.18, 3.1, 25.0), 90.0, 40)
	Props.wall_lamp(dress, Vector3(0.17, 2.3, 23.2), -90.0)
	lamp(Vector3(0.9, 2.2, 23.2), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	# balcony brackets and railing; the north canopy's brackets
	for bz2: float in [12.3, 14.0, 15.7]:
		Props.strut(dress, Vector3(0.15, 2.7, bz2), Vector3(2.4, 3.5, bz2), 0.12, "beam")
	for e: Array in [[Vector3(2.5, 3.8, 12.05), Vector3(2.5, 3.8, 15.95)], [Vector3(0.2, 3.8, 12.05), Vector3(2.5, 3.8, 12.05)],
			[Vector3(0.2, 3.8, 15.95), Vector3(2.5, 3.8, 15.95)]]:
		Props.strut(dress, (e[0] as Vector3) + Vector3(0, 0.95, 0), (e[1] as Vector3) + Vector3(0, 0.95, 0), 0.05, "iron")
		var n: int = int((e[0] as Vector3).distance_to(e[1]) / 0.5)
		for k: int in n + 1:
			var p: Vector3 = (e[0] as Vector3).lerp(e[1], float(k) / float(maxi(1, n)))
			B(p + Vector3(-0.015, 0, -0.015), p + Vector3(0.015, 0.95, 0.015), "iron")
	_noshadow(B(Vector3(0.2, 3.8, 12.05), Vector3(2.55, 3.86, 15.95), "snow", false))
	for bx: float in [-9.6, -6.4]:
		Props.strut(dress, Vector3(bx, 2.8, 7.85), Vector3(bx, 3.5, 5.7), 0.1, "beam")
	_noshadow(B(Vector3(-9.95, 3.8, 5.55), Vector3(-6.05, 3.87, 7.8), "snow", false))
	# ground floor: ceiling beams, filing cabinets, desks, the safe, maps
	for bz3: float in [10.5, 13.5, 16.5, 19.5, 23.0, 26.0, 29.5]:
		var x0: float = -12.0 if (bz3 > 21.0 and bz3 < 28.0) else -15.85
		B(Vector3(x0, 3.28, bz3 - 0.12), Vector3(-0.15, 3.5, bz3 + 0.12), "beam")
		B(Vector3(-15.85, 6.78, bz3 - 0.1), Vector3(-0.15, 7.0, bz3 + 0.1), "beam")
	B(Vector3(-1.62, 6.65, 8.15), Vector3(-1.38, 7.0, 15.85), "beam")   # rafter for the balcony bell
	for fz: Array in [[9.0, 10.45]]:   # (T-226: the second cabinet, z 10.55..12, was drawn through Ledger Lager's register)
		B(Vector3(-15.6, 0, float(fz[0])), Vector3(-14.3, 1.6, float(fz[1])), "machine_grey")
		for k2: int in 4:
			var dy: float = 0.15 + k2 * 0.38
			B(Vector3(-14.3, dy, float(fz[0]) + 0.08), Vector3(-14.27, dy + 0.32, float(fz[1]) - 0.08), "machine_green")
			B(Vector3(-14.27, dy + 0.2, (float(fz[0]) + float(fz[1])) * 0.5 - 0.1), Vector3(-14.24, dy + 0.23, (float(fz[0]) + float(fz[1])) * 0.5 + 0.1), "brass")
	# (T-239: the clerks' desks stand against the walls with their chairs pushed in (Prop_C_Desk*): one under the map on the
	# north wall, two along the east wall under the windows. They stood loose in the middle of the lobby, one of them in
	# front of the Bergmannskasse's counter, and nobody collided with any of them. The safe is in the corner.)
	for dp: Array in [[Vector3(-4.0, 0, 8.62), 0.0], [Vector3(-0.62, 0, 12.6), -90.0], [Vector3(-0.62, 0, 18.0), -90.0]]:
		_desk(dp[0], float(dp[1]), 1.5, 0.52)
	B(Vector3(-1.3, 0, 8.2), Vector3(-0.2, 1.1, 9.2), "iron")
	Props.gauge(dress, Vector3(-0.75, 0.75, 9.22), 180.0, 0.1)
	_dress_admin_stair_strings()
	Props.picture(dress, Vector3(-3.0, 2.1, 8.2), 180.0, 2.4, 1.4)
	Props.picture(dress, Vector3(-15.8, 2.2, 18.5), -90.0, 1.0, 0.8)
	Props.coat_rack(dress, Vector3(-0.45, 0, 21.4))
	Props.gauge(dress, Vector3(-0.2, 2.6, 19.5), 90.0, 0.2)
	_label("AMT KALTENBRUNN", Vector3(-3.5, 2.75, 29.45), 180.0, 26, Color(0.9, 0.8, 0.55, 0.85))
	for k3: int in 5:
		B(Vector3(-5.8 + k3 * 1.0, 0.9, 29.45), Vector3(-5.0 + k3 * 1.0, 1.95, 29.48), "black_paint")
	# upper floor: the radio room (north) and Reinholt's office (south)
	B(Vector3(-15.3, 4.6, 11.0), Vector3(-14.3, 5.1, 11.9), "machine_grey")
	Props.gauge(dress, Vector3(-14.8, 4.85, 10.98), 0.0, 0.07)
	Props.gauge(dress, Vector3(-14.55, 4.85, 10.98), 0.0, 0.05)
	B(Vector3(-15.9, 4.6, 9.2), Vector3(-15.6, 5.6, 9.8), "machine_green")
	Props.picture(dress, Vector3(-12.6, 5.6, 8.2), 180.0, 2.0, 1.2)   # west of the window (it hung across half of it)
	Props.chair(dress, Vector3(-13.7, 3.8, 10.5), 90.0)
	_desk(Vector3(-6.0, 3.8, 26.0), 0.0, 2.0, 0.54)   # (T-239: one chair, pushed in; a second stood behind it facing the wall)
	_dress_admin_upper()
	B(Vector3(-11.0, 3.81, 22.0), Vector3(-3.0, 3.825, 29.0), "rug")
	B(Vector3(-15.85, 3.8, 22.0), Vector3(-15.45, 5.9, 26.0), "furniture")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 7
	for shelf: int in 4:
		var sy: float = 4.0 + shelf * 0.5
		B(Vector3(-15.85, sy - 0.03, 22.0), Vector3(-15.45, sy, 26.0), "beam")
		var z: float = 22.1
		while z < 25.8:
			var bw: float = rng.randf_range(0.05, 0.1)
			var key: String = ["cloth_red", "cloth_green", "linen", "furniture"][rng.randi() % 4]
			B(Vector3(-15.8, sy, z), Vector3(-15.5, sy + rng.randf_range(0.3, 0.42), z + bw), key)
			z += bw + 0.01
	Props.picture(dress, Vector3(-0.2, 5.5, 24.0), 90.0, 1.2, 0.9)
	# lamps (powered) + the old emergency lantern
	pendant("C_ADMIN", Vector3(-8, 2.95, 13.0), 3.28, "enamel_white")
	pendant("C_ADMIN", Vector3(-8, 2.95, 24.0), 3.28, "enamel_white")
	pendant("C_ADMIN", Vector3(-8, 6.45, 12.0), 6.78, "enamel_white")
	pendant("C_ADMIN", Vector3(-8, 6.45, 24.0), 6.78, "enamel_white")
	power("C_ADMIN", Vector3(-8, 2.8, 13.0), 10.0, 1.4, INCAND)
	power("C_ADMIN", Vector3(-8, 2.8, 24.0), 10.0, 1.4, INCAND)
	power("C_ADMIN", Vector3(-8, 6.3, 12.0), 9.0, 1.5, INCAND)
	power("C_ADMIN", Vector3(-8, 6.3, 24.0), 10.0, 1.5, INCAND)
	# a green banker's lamp on the upstairs desk (comes on with the Admin sweep)
	CYL(Vector3(-6.75, 4.6, 25.85), 0.07, 0.03, "brass")
	CYL(Vector3(-6.75, 4.75, 25.85), 0.012, 0.3, "brass")
	Props.cone(dress, Vector3(-6.75, 4.92, 25.85), 0.14, 0.1, "enamel_green")
	_noshadow(Props.ball(dress, Vector3(-6.75, 4.86, 25.85), Vector3(0.07, 0.05, 0.07), "bulb_off"))
	_noshadow(Props.ball(G("C_ADMIN"), Vector3(-6.75, 4.86, 25.85), Vector3(0.08, 0.06, 0.08), "bulb_warm"))
	power("C_ADMIN", Vector3(-6.75, 4.75, 25.75), 6.0, 0.9, INCAND, false, {}, 0.3)
	Props.lantern(dress, Vector3(-8.0, 2.6, 18.0), 3.28)
	lamp(Vector3(-8.0, 2.45, 18.0), Color(1.0, 0.7, 0.4), 1.1, 9.0, 0.08)
	_hurricane(Vector3(-14.95, 1.6, 10.5), 1.0)
	Props.wall_lamp(dress, Vector3(-15.8, 2.3, 18.5), -90.0)
	lamp(Vector3(-15.1, 2.2, 18.5), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	Props.wall_lamp(dress, Vector3(-11.4, 2.3, 31.8), 0.0)
	lamp(Vector3(-11.4, 2.2, 31.1), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	Props.wall_lamp(dress, Vector3(-0.2, 2.3, 21.6), 90.0)   # (T-239: the lobby's east side by the yard door was unlit)
	lamp(Vector3(-0.9, 2.2, 21.6), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	Props.lantern(dress, Vector3(-4.0, 6.1, 28.0), 6.78)
	lamp(Vector3(-4.0, 5.95, 28.0), Color(1.0, 0.7, 0.4), 1.1, 9.0, 0.08)


## T-239: the Administration stairs' closed strings (AdminStairStringE / W, T-107's colliders: 3.5 m slabs the height of the
## room, drawn until now as two bare dark boards 7 m long: the big black block in the middle of the lobby). They are the
## walls of a boxed staircase: plaster over a wainscot like the room's own walls, a skirting and a chair rail, a timber
## post at each end, and the opening's head trimmed at the stair foot.
func _dress_admin_stair_strings() -> void:
	for sx: Array in [[-12.25, -12.05], [-15.35, -15.15]]:
		var xa: float = float(sx[0])
		var xb: float = float(sx[1])
		for f: Array in [[xa, -1.0], [xb, 1.0]]:
			var fx: float = float(f[0])
			var o: float = float(f[1])
			B(Vector3(minf(fx, fx + o * 0.012), 0.0, 21.0), Vector3(maxf(fx, fx + o * 0.012), 3.5, 28.3), "plaster")
			B(Vector3(minf(fx, fx + o * 0.03), 0.0, 21.0), Vector3(maxf(fx, fx + o * 0.03), 1.1, 28.3), "wainscot")
			B(Vector3(minf(fx, fx + o * 0.045), 1.1, 21.0), Vector3(maxf(fx, fx + o * 0.045), 1.16, 28.3), "beam")
			B(Vector3(minf(fx, fx + o * 0.04), 0.0, 21.0), Vector3(maxf(fx, fx + o * 0.04), 0.12, 28.3), "beam")
		for pz: Array in [[28.22, 28.42], [20.95, 21.1]]:
			B(Vector3(xa - 0.05, 0.0, float(pz[0])), Vector3(xb + 0.05, 3.5, float(pz[1])), "beam")
	B(Vector3(-15.4, 3.3, 28.22), Vector3(-12.0, 3.5, 28.42), "beam")   # the head of the stair's opening at its foot
	# T-239 follow-up: the lobby face of the east wall was 7 x 2 m of bare plaster. What a mine office hangs by its stairs
	# (drawn only, at most 8 cm off the face): the shift board with a brass tally per man on its hook, the wall clock, the
	# framed plan of the workings, the notice board with its pinned papers, and a lantern over the shift board.
	var fx: float = -12.038
	B(Vector3(fx, 1.45, 21.6), Vector3(fx + 0.03, 2.8, 24.0), "planks")
	for fr: Array in [[1.41, 1.45], [2.8, 2.84], [2.5, 2.53]]:
		B(Vector3(fx, float(fr[0]), 21.56), Vector3(fx + 0.045, float(fr[1]), 24.04), "beam")
	for fz: float in [21.56, 24.0]:
		B(Vector3(fx, 1.41, fz), Vector3(fx + 0.045, 2.84, fz + 0.04), "beam")
	_label("SCHICHTTAFEL", Vector3(fx + 0.05, 2.66, 22.8), 90.0, 26, Color(0.9, 0.86, 0.74, 0.9))
	for ci: int in 3:
		_label(["FRÜH", "MITTAG", "NACHT"][ci], Vector3(fx + 0.05, 2.42, 22.0 + ci * 0.8), 90.0, 14, Color(0.9, 0.86, 0.74, 0.8))
	var srng: RandomNumberGenerator = RandomNumberGenerator.new()
	srng.seed = 1944
	for col: int in 12:
		for row: int in 5:
			var hp: Vector3 = Vector3(fx + 0.03, 2.28 - row * 0.17, 21.78 + col * 0.19 + (0.06 if col >= 4 else 0.0) + (0.06 if col >= 8 else 0.0))
			B(hp + Vector3(0, 0.0, -0.006), hp + Vector3(0.03, 0.02, 0.006), "iron")
			if srng.randf() < (0.25 if col >= 8 else 0.7):   # the night shift's hooks are mostly bare: they went down
				_noshadow(B(hp + Vector3(0.012, -0.075, -0.03), hp + Vector3(0.022, 0.0, 0.03), "brass"))
	Props.wall_lamp(dress, Vector3(-12.03, 3.05, 22.8), -90.0)
	lamp(Vector3(-11.4, 2.9, 22.8), Color(1.0, 0.68, 0.38), 0.8, 6.0, 0.1)
	# the clock (stopped) over the plan
	CYL(Vector3(fx + 0.04, 2.95, 25.3), 0.2, 0.07, "furniture", Vector3(0, 0, 90))
	_noshadow(CYL(Vector3(fx + 0.078, 2.95, 25.3), 0.17, 0.006, "paper", Vector3(0, 0, 90)))
	_noshadow(OB(Vector3(fx + 0.085, 3.0, 25.3), Vector3(0.004, 0.11, 0.012), "black_paint"))
	_noshadow(OB(Vector3(fx + 0.085, 2.96, 25.345), Vector3(0.004, 0.012, 0.1), "black_paint", Vector3(20, 0, 0)))
	# the plan of the workings: a frame, the sheet, the levels and the shafts inked on it
	B(Vector3(fx, 1.55, 24.45), Vector3(fx + 0.04, 2.6, 26.15), "furniture")
	_noshadow(B(Vector3(fx + 0.04, 1.62, 24.52), Vector3(fx + 0.046, 2.53, 26.08), "paper", false))
	for lv: int in 3:
		_noshadow(B(Vector3(fx + 0.046, 2.3 - lv * 0.25, 24.65), Vector3(fx + 0.049, 2.312 - lv * 0.25, 25.95 - lv * 0.2), "black_paint", false))
	for sh: float in [24.9, 25.55]:
		_noshadow(B(Vector3(fx + 0.046, 1.8, sh), Vector3(fx + 0.049, 2.45, sh + 0.012), "black_paint", false))
	_noshadow(B(Vector3(fx + 0.046, 1.78, 25.2), Vector3(fx + 0.049, 1.9, 25.5), "red_paint", false))
	# (T-247: the mine plan's 12 px caption is gone)
	# the notice board: orders, the ration list, a torn poster
	B(Vector3(fx, 1.5, 26.6), Vector3(fx + 0.03, 2.55, 27.9), "linen")
	for nf: Array in [[1.46, 1.5], [2.55, 2.59]]:
		B(Vector3(fx, float(nf[0]), 26.56), Vector3(fx + 0.045, float(nf[1]), 27.94), "beam")
	for nz: float in [26.56, 27.9]:
		B(Vector3(fx, 1.46, nz), Vector3(fx + 0.045, 2.59, nz + 0.04), "beam")
	for np: Array in [[26.72, 2.2, 0.26, 0.3, 4.0], [27.05, 2.25, 0.22, 0.28, -3.0], [27.4, 2.15, 0.3, 0.4, 2.0], [26.8, 1.8, 0.3, 0.22, -5.0],
			[27.2, 1.78, 0.2, 0.26, 6.0], [27.62, 1.72, 0.2, 0.3, -2.0]]:
		_noshadow(Props.obox(dress, Vector3(fx + 0.034, float(np[1]), float(np[0]) + float(np[2]) * 0.5), Vector3(0.004, float(np[3]), float(np[2])),
			"paper", Vector3(float(np[4]), 0, 0)))
	# (T-247: the notice board's 12 px heading is gone; the sheets on it stay)


## T-239: the Administration's upper floor was a 16 x 16 m room with one desk on a rug, and the radio room an empty
## floor with a table in a corner. Reinholt's office gets what an office has, all of it against the walls (Prop_C_*
## colliders): a row of filing cabinets on the south wall, the plan table under the picture on the east wall with the
## mine's sections rolled on it, a waiting bench against the partition; Fasbender's radio room gets the cot he slept on
## (MAPS.md: "his cot, his ashtray, and a half-written letter") and the lantern he wrote by, which is also the room's
## light before the power (the room and the balcony window beside it were black).
func _dress_admin_upper() -> void:
	var y: float = 3.8
	for k: int in 3:   # the filing cabinets (as the ground floor's)
		var x0: float = -9.5 + k * 1.0
		B(Vector3(x0 + 0.02, y, 31.25), Vector3(x0 + 0.98, y + 1.5, 31.85), "machine_grey")
		for dr: int in 4:
			var dy: float = y + 0.1 + dr * 0.35
			B(Vector3(x0 + 0.08, dy, 31.22), Vector3(x0 + 0.92, dy + 0.3, 31.25), "machine_green")
			B(Vector3(x0 + 0.4, dy + 0.18, 31.19), Vector3(x0 + 0.6, dy + 0.21, 31.22), "brass")
	B(Vector3(-9.3, y + 1.5, 31.4), Vector3(-8.7, y + 1.52, 31.8), "paper")
	# the plan table: a heavy top on two trestle ends, a drawer rail, rolled sections and an open one held by a rule
	B(Vector3(-1.55, y + 0.82, 21.6), Vector3(-0.15, y + 0.9, 24.4), "furniture")
	for tz: float in [21.75, 24.25]:
		B(Vector3(-1.45, y, tz - 0.06), Vector3(-0.25, y + 0.82, tz + 0.06), "furniture")
	B(Vector3(-1.5, y + 0.62, 21.8), Vector3(-1.46, y + 0.8, 24.2), "furniture")
	B(Vector3(-1.4, y + 0.9, 22.3), Vector3(-0.35, y + 0.905, 23.7), "paper")
	B(Vector3(-1.3, y + 0.905, 22.35), Vector3(-1.24, y + 0.925, 23.65), "brass")
	for rk: int in 4:
		CYL(Vector3(-0.42 - rk * 0.07, y + 0.94, 23.9 - rk * 0.03), 0.035, 0.9, "paper", Vector3(0, 90, 90))
	# the waiting bench against the partition
	B(Vector3(-7.5, y + 0.4, 16.17), Vector3(-3.5, y + 0.45, 16.6), "furniture")
	B(Vector3(-7.5, y + 0.45, 16.16), Vector3(-3.5, y + 0.95, 16.2), "furniture")
	for bx: float in [-7.4, -5.5, -3.6]:
		B(Vector3(bx - 0.04, y, 16.2), Vector3(bx + 0.04, y + 0.4, 16.58), "furniture")
	# Fasbender's cot under the north wall, east of the window; his lantern on the radio desk
	B(Vector3(-6.1, y + 0.28, 8.2), Vector3(-4.0, y + 0.33, 9.1), "iron")
	for cl: Vector2 in [Vector2(-6.07, 8.23), Vector2(-4.03, 8.23), Vector2(-6.07, 9.07), Vector2(-4.03, 9.07)]:
		B(Vector3(cl.x - 0.025, y, cl.y - 0.025), Vector3(cl.x + 0.025, y + 0.5, cl.y + 0.025), "iron")
	B(Vector3(-6.05, y + 0.33, 8.24), Vector3(-4.05, y + 0.43, 9.06), "linen")
	B(Vector3(-5.5, y + 0.43, 8.23), Vector3(-4.04, y + 0.48, 9.07), "feldgrau")
	B(Vector3(-6.02, y + 0.43, 8.35), Vector3(-5.6, y + 0.52, 8.95), "linen")
	_hurricane(Vector3(-13.3, y + 0.8, 9.7), 1.2)


func _desk(p: Vector3, yaw: float, w: float = 1.5, chair_z: float = 0.7) -> void:
	var g: Node3D = Props.group(dress, "Desk", p, yaw)
	Props.block(g, Vector3(-w * 0.5, 0.72, -0.4), Vector3(w * 0.5, 0.78, 0.4), "furniture")
	Props.block(g, Vector3(-w * 0.5, 0, -0.38), Vector3(-w * 0.5 + 0.45, 0.72, 0.38), "furniture")
	Props.block(g, Vector3(w * 0.5 - 0.06, 0, -0.38), Vector3(w * 0.5, 0.72, 0.38), "furniture")
	Props.block(g, Vector3(-0.25, 0.78, -0.25), Vector3(0.2, 0.92, 0.05), "black_paint")
	Props.block(g, Vector3(0.3, 0.78, -0.2), Vector3(0.6, 0.79, 0.2), "paper")
	Props.block(g, Vector3(-0.6, 0.78, 0.05), Vector3(-0.35, 0.8, 0.3), "paper")
	Props.chair(g, Vector3(0, 0, chair_z), 0.0)


## Stucco surround, sill and green shutters for an admin window (local +Z = outward when `outward`).
func _admin_surround(g: Node3D, outward: bool) -> void:
	var s: float = 1.0 if outward else -1.0
	var f: float = 0.0
	Props.block(g, Vector3(-0.98, SILL - 0.12, f), Vector3(0.98, SILL, f + s * 0.16), "stucco_trim")
	Props.block(g, Vector3(-0.98, WTOP, f), Vector3(0.98, WTOP + 0.22, f + s * 0.08), "stucco_trim")
	for sx: float in [-1.0, 1.0]:
		Props.block(g, Vector3(sx * 0.8 - 0.09, SILL, f), Vector3(sx * 0.8 + 0.09, WTOP, f + s * 0.06), "stucco_trim")
		var sh: Node3D = Props.group(g, "Shutter", Vector3(sx * 0.98, SILL, f + s * 0.03), 0.0)
		sh.rotation.y = deg_to_rad(sx * s * -15.0)
		Props.block(sh, Vector3(minf(0.0, sx * 0.78), 0, -0.025), Vector3(maxf(0.0, sx * 0.78), WTOP - SILL, 0.025), "shutter_green")
	var cap: MeshInstance3D = Props.block(g, Vector3(-0.92, SILL, f + s * 0.02), Vector3(0.92, SILL + 0.07, f + s * 0.15), "snow", false)
	_noshadow(cap)


func _dress_barracks() -> void:
	# roof: a gable over the hut (east of the Admin Block) and a lean-to against the Admin Block
	Props.gable_roof(dress, Vector3(0.15, 4.3, 31.5), Vector3(40.6, 4.3, 46.5), 2.2, true)
	var lean: MeshInstance3D = OB(Vector3(-8.2, 4.95, 39.2), Vector3(16.8, 0.25, 14.6), "roof", Vector3(5.1, 0, 0))
	lean.name = "LeanTo"
	_noshadow(OB(Vector3(-8.2, 5.1, 39.2), Vector3(16.6, 0.08, 14.4), "snow", Vector3(5.1, 0, 0)))
	B(Vector3(-16.4, 4.0, 45.85), Vector3(0.15, 4.4, 46.4), "beam")
	B(Vector3(-16.4, 4.0, 31.6), Vector3(-16.15, 4.3, 46.4), "beam")
	# exterior corner posts / sill beam of the timber hut
	for cx: float in [-16.15, 40.15]:
		for cz: float in [31.85, 46.15]:
			B(Vector3(cx - 0.15, 0, cz - 0.15), Vector3(cx + 0.15, 4.0, cz + 0.15), "beam")
	B(Vector3(0.15, 0, 31.8), Vector3(40.2, 0.35, 31.85), "beam")
	_label("UNTERKUNFT  ·  KANTINE", Vector3(20.0, 3.3, 31.83), 180.0, 40)
	# ceiling beams, posts
	for bx: float in [-12.0, -4.0, 4.0, 12.0, 20.0, 28.0, 36.0]:
		B(Vector3(bx - 0.12, 3.75, 32.15), Vector3(bx + 0.12, 4.0, 45.85), "beam")
	for bz: float in [35.5, 42.0]:
		B(Vector3(-15.85, 3.62, bz - 0.12), Vector3(39.85, 3.95, bz + 0.12), "beam")
	# bunks: two-tier timber frames on the bunk colliders (the upper mattress top is the collider top, 1.8)
	for bx2: float in [-11.5, -6.0, -0.5, 4.0]:
		for c: Vector2 in [Vector2(bx2 + 0.05, 40.05), Vector2(bx2 + 1.95, 40.05), Vector2(bx2 + 0.05, 43.95), Vector2(bx2 + 1.95, 43.95)]:
			B(Vector3(c.x - 0.05, 0, c.y - 0.05), Vector3(c.x + 0.05, 1.95, c.y + 0.05), "pine")
		for ty: float in [0.3, 1.45]:
			B(Vector3(bx2, ty, 40.0), Vector3(bx2 + 2.0, ty + 0.1, 44.0), "pine")
			B(Vector3(bx2 + 0.1, ty + 0.1, 40.1), Vector3(bx2 + 1.9, ty + 0.3, 43.9), "linen")
			B(Vector3(bx2 + 0.08, ty + 0.3, 41.2), Vector3(bx2 + 1.92, ty + 0.35, 43.92), "cloth_green")
			B(Vector3(bx2 + 0.3, ty + 0.3, 40.2), Vector3(bx2 + 1.7, ty + 0.4, 40.75), "linen")
		# (T-239: two foot lockers a bunk, one a man, the bunk's own width (Prop_D_FootLockers): one narrow trunk stood
		# at each bunk's foot with nothing to collide with)
		Props.trunk(dress, Vector3(bx2 + 0.04, 0, 39.34), Vector3(bx2 + 0.97, 0.48, 39.98))
		Props.trunk(dress, Vector3(bx2 + 1.03, 0, 39.34), Vector3(bx2 + 1.96, 0.48, 39.98))
	# lockers along the north wall, a quartermaster's shelf in the NW corner
	for lx: int in 6:
		var x: float = 0.6 + lx * 1.0
		B(Vector3(x, 0, 32.17), Vector3(x + 0.95, 1.9, 32.65), "machine_green")
		for vy: float in [1.5, 1.6, 1.7]:
			B(Vector3(x + 0.3, vy, 32.65), Vector3(x + 0.65, vy + 0.03, 32.67), "black_paint")
	B(Vector3(-15.85, 0, 34.5), Vector3(-15.35, 2.2, 37.5), "pine")
	for sy: float in [0.6, 1.2, 1.8]:
		B(Vector3(-15.85, sy, 34.5), Vector3(-15.3, sy + 0.05, 37.5), "planks")
		Props.crate(dress, Vector3(-15.55, sy + 0.05, 35.2 + sy), 0.4, 10.0)
	# stove (always burning), its flue, a coal scuttle
	CYL(Vector3(-15.0, 0.45, 45.0), 0.38, 0.9, "loco_black")
	CYL(Vector3(-15.0, 0.95, 45.0), 0.42, 0.1, "iron")
	_noshadow(B(Vector3(-14.7, 0.25, 44.85), Vector3(-14.6, 0.45, 45.15), "ember", false))
	CYL(Vector3(-15.0, 2.5, 45.0), 0.09, 3.0, "iron")
	lamp(Vector3(-14.3, 0.6, 45.0), Color(1.0, 0.45, 0.15), 2.0, 9.0, 0.3)
	# (T-239: the stove stands on a sheet-iron plate in its corner with the coal in a box between it and the wall)
	B(Vector3(-15.85, 0.0, 44.5), Vector3(-14.55, 0.02, 45.85), "iron")
	B(Vector3(-15.83, 0.02, 44.52), Vector3(-15.5, 0.5, 45.0), "planks")
	_noshadow(Props.ball(dress, Vector3(-15.66, 0.5, 44.76), Vector3(0.3, 0.14, 0.42), "coal"))
	# mess: trestle tables, benches, crockery; the serving line
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 33
	for i: int in 3:
		var x0: float = 12.0 + i * 8.0
		B(Vector3(x0, 0.72, 37.0), Vector3(x0 + 5.0, 0.8, 38.5), "planks")
		for lx2: float in [x0 + 0.4, x0 + 4.6]:
			B(Vector3(lx2 - 0.05, 0, 37.2), Vector3(lx2 + 0.05, 0.72, 38.3), "pine")
		for bz2: float in [36.35, 39.15]:
			B(Vector3(x0 + 0.2, 0.42, bz2 - 0.15), Vector3(x0 + 4.8, 0.47, bz2 + 0.15), "planks")
			for lx3: float in [x0 + 0.5, x0 + 4.5]:
				B(Vector3(lx3 - 0.04, 0, bz2 - 0.12), Vector3(lx3 + 0.04, 0.42, bz2 + 0.12), "pine")
		for k: int in 6:
			var mp: Vector3 = Vector3(x0 + 0.5 + rng.randf() * 4.0, 0.8, 37.2 + rng.randf() * 1.1)
			CYL(mp + Vector3(0, 0.06, 0), 0.05, 0.12, "stein" if k % 2 == 0 else "iron")
	B(Vector3(30, 0, 44.6), Vector3(38, 0.95, 45.6), "planks")
	B(Vector3(29.95, 0.95, 44.55), Vector3(38.05, 1.0, 45.65), "steel")
	for kx: float in [31.0, 33.0, 34.8]:
		CYL(Vector3(kx, 1.25, 45.1), 0.32, 0.5, "steel")
		CYL(Vector3(kx, 1.52, 45.1), 0.34, 0.04, "iron")
	B(Vector3(30, 1.7, 45.55), Vector3(38, 1.74, 45.85), "planks")
	for tx: int in 14:
		CYL(Vector3(30.3 + tx * 0.55, 1.84, 45.7), 0.07, 0.2, "brass" if tx % 3 == 0 else "iron")
	# lights: wagon-wheel chandelier over the mess, pendants elsewhere
	var hub: Vector3 = Vector3(24.0, 3.75, 39.0)
	var prev: Vector3 = hub + Vector3(0.9, 0, 0)
	for k2: int in 16:
		var ang: float = TAU * float(k2 + 1) / 16.0
		var p: Vector3 = hub + Vector3(cos(ang) * 0.9, 0, sin(ang) * 0.9)
		Props.strut(dress, prev, p, 0.07, "beam")
		prev = p
	for k3: int in 6:
		var a3: float = TAU * float(k3) / 6.0
		var bp: Vector3 = hub + Vector3(cos(a3) * 0.9, 0.08, sin(a3) * 0.9)
		Props.strut(dress, hub, bp - Vector3(0, 0.08, 0), 0.05, "beam")
		_noshadow(Props.ball(dress, bp, Vector3(0.09, 0.11, 0.09), "bulb_off"))
		_noshadow(Props.ball(G("D_BARRACKS"), bp, Vector3(0.11, 0.13, 0.11), "bulb_warm"))
	B(Vector3(23.9, 3.7, 38.9), Vector3(24.1, 4.0, 39.1), "iron")
	for pp: Vector3 in [Vector3(-12.0, 3.3, 37.0), Vector3(-4.0, 3.3, 37.0), Vector3(2.0, 3.3, 37.0), Vector3(14.0, 3.3, 41.0), Vector3(34.0, 3.3, 41.0)]:
		pendant("D_BARRACKS", pp, 4.0)
	power("D_BARRACKS", Vector3(-8.0, 3.1, 37.0), 11.0, 1.3, INCAND)
	power("D_BARRACKS", Vector3(2.0, 3.1, 37.0), 11.0, 1.3, INCAND)
	power("D_BARRACKS", Vector3(24.0, 3.4, 39.0), 14.0, 1.5, INCAND)
	power("D_BARRACKS", Vector3(34.0, 3.1, 41.0), 9.0, 1.1, INCAND)
	for ln: Array in [[Vector3(-4.0, 2.8, 42.6), 3.62], [Vector3(17.0, 2.8, 35.5), 3.62], [Vector3(30.0, 2.8, 42.6), 4.0],
			[Vector3(-12.0, 2.8, 35.5), 3.62], [Vector3(6.0, 2.8, 35.5), 3.62], [Vector3(34.0, 2.8, 35.5), 3.62]]:
		Props.lantern(dress, ln[0], float(ln[1]))
		lamp((ln[0] as Vector3) + Vector3(0, -0.15, 0), Color(1.0, 0.7, 0.4), 1.15, 9.0, 0.08)
	for ht: Vector3 in [Vector3(14.6, 0.8, 37.75), Vector3(31.2, 0.8, 37.6)]:
		_hurricane(ht, 0.9)
	# signs over the stair and lift doors (inside, on the south wall)
	_label("TREPPE  ·  SOHLE I", Vector3(-10.0, 2.75, 45.83), 180.0, 30)
	_label("AUFZUG  ·  SCHACHT III", Vector3(25.0, 2.75, 45.83), 180.0, 30)


## T-387: a RailStock vehicle (drawn at load; no collider) in the Dressing at `pos`, its front -Z. "keep": never merged.
func _rail_stock(n: String, kind: String, pos: Vector3) -> void:
	var node: Node3D = Node3D.new()
	node.set_script(load("res://gravelight/world/railyard/rail_stock.gd"))
	node.name = "RailStock_" + n
	node.set("kind", kind)
	node.position = pos
	node.set_meta("keep", true)
	dress.add_child(node)


func _dress_railyard() -> void:
	# sleepers and rails (track 1 matches the ore-cart trap's own rails, gauge 0.9; tracks 2/3 standard gauge)
	var tracks: Array = [[44.0, 0.45, 15.4, 46.9], [52.0, 0.72, 14.4, 47.6], [57.0, 0.72, 14.4, 47.6]]
	for t: Array in tracks:
		var cx: float = float(t[0])
		var half: float = float(t[1])
		var z: float = float(t[2]) - 0.6
		while z < float(t[3]) + 0.6:
			B(Vector3(cx - half - 0.5, 0.0, z - 0.12), Vector3(cx + half + 0.5, 0.11, z + 0.12), "beam")
			z += 0.72
		for s: float in [-1.0, 1.0]:
			var rx: float = cx + s * half
			B(Vector3(rx - 0.05, 0.04, 14.2), Vector3(rx + 0.05, 0.19, 47.8), "rust")
			B(Vector3(rx - 0.04, 0.19, 14.2), Vector3(rx + 0.04, 0.22, 47.8), "steel")
	# T-387 (UPDATE 28 item 6): the boxcar on track 3 and the locomotive on track 2 are RailStock models built in code at
	# load (gravelight/world/railyard/rail_stock.gd, data/gravelight/rail_stock.json), fitted inside their unchanged
	# colliders (Boxcar 55.5..58.5 x 18..30 to 3.4, a bell may sit on its roof at 3.75; Locomotive 50.5..54.5 x 26..40 to
	# 3.8, LocoCab to 4.8, Prop_B_LocoBuffers). They replace the boxes drawn here since T-120 / T-239.
	_rail_stock("Boxcar", "boxcar", Vector3(57.0, 0.0, 24.0))
	_rail_stock("Locomotive", "locomotive", Vector3(52.5, 0.0, 33.0))
	# buffer stop at the end of track 1
	B(Vector3(42.6, 0.0, 47.0), Vector3(45.4, 1.0, 47.7), "beam")
	B(Vector3(42.4, 0.6, 46.85), Vector3(45.6, 0.95, 47.05), "red_paint")
	for bsx: float in [43.0, 45.0]:
		Props.strut(dress, Vector3(bsx, 0.1, 46.0), Vector3(bsx, 0.95, 47.0), 0.1, "rust")
	_noshadow(Props.ball(dress, Vector3(44.0, 1.25, 47.3), Vector3(0.22, 0.22, 0.1), "emergency_red"))
	# signal box lever frame (collider top 1.0; a radio may sit on it at z 46)
	B(Vector3(57.5, 0, 44.5), Vector3(59.8, 0.95, 47.8), "machine_green")
	B(Vector3(57.45, 0.95, 44.45), Vector3(59.85, 1.0, 47.85), "steel")
	for k: int in 6:
		var lz: float = 44.75 + k * 0.17
		Props.obox(dress, Vector3(59.4, 1.35, lz), Vector3(0.04, 0.75, 0.04), "red_paint" if k % 2 == 0 else "steel", Vector3(-12, 0, 0))
	_label("STELLWERK", Vector3(57.48, 0.6, 46.1), -90.0, 26)
	# parked carts, a coal heap, a water crane
	Props.ore_cart(dress, Vector3(57.0, 0.22, 35.2), 0.0)
	Props.ore_cart(dress, Vector3(57.0, 0.22, 37.1), 0.0, "coal")
	# (T-239: the coal lies heaped into the corner behind a plank (Prop_B_CoalHeap); the water crane stands by the south
	# wall clear of the window (Prop_B_WaterCrane, round): it stood in the walkway between the tracks and nobody hit it)
	Props.ball(dress, Vector3(58.75, 0.0, 15.2), Vector3(2.5, 1.5, 2.5), "coal")
	B(Vector3(57.5, 0.0, 14.2), Vector3(57.56, 0.55, 16.4), "planks")
	B(Vector3(57.5, 0.0, 16.36), Vector3(59.8, 0.55, 16.42), "planks")
	CYL(Vector3(47.2, 1.7, 47.3), 0.18, 3.4, "loco_black")
	Props.strut(dress, Vector3(47.2, 3.3, 47.3), Vector3(48.6, 3.3, 46.6), 0.14, "loco_black")
	Props.strut(dress, Vector3(48.6, 3.3, 46.6), Vector3(48.7, 2.2, 46.5), 0.1, "rubber", true)
	CYL(Vector3(47.2, 0.15, 47.3), 0.4, 0.3, "loco_black")
	# floodlights on the walls (powered)
	flood("B_RAILYARD", Vector3(40.35, 4.7, 22.0), Vector3(50.0, 0.0, 27.0), 28.0, 4.0, 45.0)
	flood("B_RAILYARD", Vector3(59.65, 4.7, 40.0), Vector3(48.0, 0.0, 37.0), 28.0, 4.0, 45.0)
	for fp: Vector3 in [Vector3(40.3, 4.12, 22.0), Vector3(59.7, 4.12, 40.0)]:
		Props.strut(dress, fp, fp + Vector3(0, 0.6, 0), 0.08, "iron")
	Props.wall_lamp(dress, Vector3(40.17, 2.4, 44.0), -90.0)
	lamp(Vector3(40.9, 2.3, 44.0), Color(1.0, 0.68, 0.38), 0.8, 8.0, 0.1)
	# (T-239: the east lane (both chalks) and the north-east corner behind the boxcar were black before the power)
	Props.wall_lamp(dress, Vector3(59.83, 2.5, 39.0), 90.0)
	lamp(Vector3(59.1, 2.35, 39.0), Color(1.0, 0.68, 0.38), 1.0, 8.5, 0.1)
	Props.wall_lamp(dress, Vector3(57.4, 2.5, 14.17), 180.0)
	lamp(Vector3(57.4, 2.35, 14.9), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	# a hurricane lantern left on the ballast by the locomotive's cab, the signal frame's red hand lamp
	_hurricane(Vector3(49.4, 0.0, 38.6), 1.3)
	_noshadow(Props.ball(dress, Vector3(58.6, 1.12, 47.4), Vector3(0.12, 0.14, 0.12), "emergency_red"))
	lamp(Vector3(58.4, 1.4, 47.0), RED, 0.5, 6.0, 0.1, 0.0, false, 3.0)
	for gn: Array in [[Vector3(40.15, 3.5, 33.0), -90.0], [Vector3(59.85, 3.5, 22.0), 90.0], [Vector3(50.0, 3.5, 14.15), 180.0]]:
		goose("B_RAILYARD", gn[0], float(gn[1]))


func _dress_lifthouse() -> void:
	# brick above the barracks roof where the shared wall's visual is hidden; roof snow
	B(Vector3(19.85, 4.0, 45.85), Vector3(30.15, 6.0, 46.15), "brick")
	_noshadow(B(Vector3(19.85, 6.3, 45.85), Vector3(30.15, 6.38, 56.15), "snow", false))
	B(Vector3(19.75, 6.0, 45.75), Vector3(30.25, 6.3, 56.25), "concrete")
	# winding gear: beams under the roof, a sheave over the shaft, the hoist motor
	for bz: float in [50.0, 52.0]:
		B(Vector3(20.15, 5.5, bz - 0.12), Vector3(29.85, 5.85, bz + 0.12), "iron")
	var hub: Vector3 = Vector3(25.0, 4.95, 51.0)
	var prev: Vector3 = hub + Vector3(0, 0, 0.75)
	for k: int in 16:
		var a: float = TAU * float(k + 1) / 16.0
		var p: Vector3 = hub + Vector3(0, sin(a) * 0.75, cos(a) * 0.75)
		Props.strut(dress, prev, p, 0.1, "iron")
		prev = p
	CYL(hub, 0.12, 4.0, "steel", Vector3(0, 0, 90))
	B(Vector3(27.6, 0.0, 53.6), Vector3(29.7, 1.4, 55.7), "machine_green")
	CYL(Vector3(28.65, 1.8, 54.65), 0.45, 1.6, "iron", Vector3(0, 0, 90))
	Props.gauge(dress, Vector3(28.65, 1.0, 53.58), 0.0, 0.1)
	Props.strut(dress, Vector3(28.65, 2.25, 54.65), Vector3(25.0, 5.7, 51.0), 0.04, "iron", true)
	# safety rails on both open sides of the shaft
	for sx: float in [22.85, 27.15]:
		for pz: float in [49.0, 51.0, 53.0]:
			B(Vector3(sx - 0.03, 0, pz - 0.03), Vector3(sx + 0.03, 1.1, pz + 0.03), "yellow_paint")
		B(Vector3(sx - 0.03, 1.05, 49.0), Vector3(sx + 0.03, 1.1, 53.0), "yellow_paint")
		B(Vector3(sx - 0.03, 0.55, 49.0), Vector3(sx + 0.03, 0.6, 53.0), "yellow_paint")
	# guide rails and buntons down the shaft (fake depth: the fog volume hides the bottom)
	for gx: float in [22.86, 27.14]:
		for gz: float in [49.6, 52.4]:
			B(Vector3(gx - 0.06, DY, gz - 0.07), Vector3(gx + 0.06, 0.0, gz + 0.07), "steel")
		var yb: float = DY + 1.0
		while yb < -0.5:
			B(Vector3(gx - 0.05, yb, 48.85), Vector3(gx + 0.05, yb + 0.18, 53.15), "iron")
			yb += 2.5
	# lamps: one under the roof (powered), one in the arrival bay (powered), the bay's emergency lamp
	pendant("E_LIFT", Vector3(25.0, 4.6, 54.6), 6.0, "enamel_green")
	power("E_LIFT", Vector3(25.0, 4.4, 54.6), 9.0, 1.3)
	bulkhead("E_LIFT", Vector3(25.0, DY + 3.1, 59.8), 0.0)
	power("E_LIFT", Vector3(25.0, DY + 3.0, 58.6), 10.0, 2.2)   # (T-393: 8 m at 1.2 left the bay a red box after the power)
	emergency(Vector3(21.17, DY + 2.6, 57.0), -90.0, 0.7, 6.0)
	Props.wall_lamp(dress, Vector3(28.83, DY + 2.3, 56.4), 90.0)   # (T-239: the arrival bay had only the red lamp)
	lamp(Vector3(28.2, DY + 2.2, 56.4), Color(1.0, 0.68, 0.38), 0.9, 7.0, 0.1)
	_hurricane(Vector3(28.2, 1.4, 54.0), 1.1)
	Props.wall_lamp(dress, Vector3(20.17, 2.4, 53.0), -90.0)
	lamp(Vector3(20.9, 2.3, 53.0), Color(1.0, 0.68, 0.38), 1.0, 8.0, 0.1)
	_label("PERSONENAUFZUG — HÖCHSTENS 8 MANN", Vector3(29.83, 2.0, 50.0), -90.0, 24)


func _dress_stairwell() -> void:
	# pipes and a cable run down the north-west corner, level stencils, emergency lamps
	for px: Array in [[-15.7, "copper", 0.07], [-15.45, "rust", 0.1], [-15.2, "rubber", 0.04]]:
		CYL(Vector3(float(px[0]), -4.0, 46.25), float(px[2]), 16.0, str(px[1]))
	for yb: float in [-10.0, -6.0, -2.0, 2.0]:
		B(Vector3(-15.85, yb, 46.15), Vector3(-15.0, yb + 0.06, 46.4), "iron")
	_label("SOHLE I  ·  SALZKAPELLE", Vector3(-7.0, DY + 2.3, 59.83), 180.0, 36, Color(0.85, 0.82, 0.72, 0.8))
	_label("↓  SOHLE I", Vector3(-4.17, -2.0, 55.5), -90.0, 40, Color(0.85, 0.82, 0.72, 0.8))
	_label("TAGESSOHLE", Vector3(-10.0, 2.8, 46.17), 0.0, 34, Color(0.85, 0.82, 0.72, 0.8))
	# landing edges painted yellow
	for e: Array in [[Vector3(-16, -4.0, 54.0), Vector3(-4, -3.99, 54.12)], [Vector3(-16, -8.0, 47.88), Vector3(-4, -7.99, 48.0)],
			[Vector3(-16, DY, 54.0), Vector3(-12.3, DY + 0.01, 54.12)]]:
		B(e[0], e[1], "yellow_paint")
	emergency(Vector3(-4.17, -1.6, 52.0), 90.0, 0.8, 10.0)
	emergency(Vector3(-9.0, DY + 2.8, 59.83), 0.0, 0.8, 8.0)
	emergency(Vector3(-15.83, -6.0, 55.5), -90.0, 0.6, 8.0)
	bulkhead("", Vector3(-10.0, 3.2, 46.17), 180.0)
	for hl: Vector3 in [Vector3(-5.0, -4.0, 56.5), Vector3(-6.0, -8.0, 46.6), Vector3(-5.0, DY, 58.8), Vector3(-15.4, -4.0, 56.6)]:
		_hurricane(hl, 1.6)   # (T-393: 1.3; the foot of the stairs was the darkest place on the way down)
	for bh: Array in [[Vector3(-15.83, -1.4, 55.5), -90.0], [Vector3(-4.17, -5.4, 47.0), 90.0], [Vector3(-4.17, DY + 2.6, 57.5), 90.0]]:
		bulkhead("E_LIFT", bh[0], float(bh[1]), "sodium")
		power("E_LIFT", (bh[0] as Vector3) + Basis(Vector3.UP, deg_to_rad(float(bh[1]))) * Vector3(0, -0.2, -0.6), 12.0, 2.2, SODIUM, false, {}, 0.4)   # (T-393: 10 m at 1.2: the flights stayed red after the power)
	lamp(Vector3(-10.0, 3.0, 46.8), Color(1.0, 0.7, 0.42), 0.8, 7.0, 0.06)
	# pit props at the foot of the stairs
	Props.pit_prop(dress, Vector3(-12.0, DY, 59.6), 0.0, 3.4, 2.5)


func _dress_chapel() -> void:
	var y: float = DY
	var carved: String = "halite_carved"
	# plinth and cornice round the hall (on the lined faces)
	for r: Array in [[Vector3(-15.97, y, 60.2), Vector3(-15.75, y + 0.45, 89.8)], [Vector3(39.75, y, 60.2), Vector3(39.97, y + 0.45, 70.9)], [Vector3(39.75, y, 73.1), Vector3(39.97, y + 0.45, 89.8)]]:
		B(r[0], r[1], carved)
	for xs: Array in [[-15.8, -6.9], [-5.1, 17.9], [22.1, 31.1], [32.9, 39.8]]:
		B(Vector3(float(xs[0]), y, 89.62), Vector3(float(xs[1]), y + 0.45, 89.82), carved)
	B(Vector3(-15.82, y + 7.6, 60.18), Vector3(39.82, y + 7.75, 60.35), carved)
	B(Vector3(-15.82, y + 7.6, 89.65), Vector3(39.82, y + 7.75, 89.82), carved)
	B(Vector3(-15.82, y + 7.6, 60.18), Vector3(-15.65, y + 7.75, 89.82), carved)
	B(Vector3(39.65, y + 7.6, 60.18), Vector3(39.82, y + 7.75, 89.82), carved)
	B(Vector3(-15.82, y + 8.0, 60.18), Vector3(39.82, y + 8.45, 60.55), carved)
	B(Vector3(-15.82, y + 8.0, 89.45), Vector3(39.82, y + 8.45, 89.82), carved)
	B(Vector3(-15.82, y + 8.0, 60.18), Vector3(-15.45, y + 8.45, 89.82), carved)
	B(Vector3(39.45, y + 8.0, 60.18), Vector3(39.82, y + 8.45, 89.82), carved)
	# pilasters: [pos on the lined face, yaw facing the room]
	var pil: Array = []
	for x: float in [-7.0, -1.0, 5.0, 11.0, 17.0, 21.0, 30.0, 37.5]:
		pil.append([Vector3(x, y, 60.18), 0.0])
	for x2: float in [-12.0, -2.0, 2.0, 5.5, 17.3, 25.0, 28.5, 36.5]:
		pil.append([Vector3(x2, y, 89.82), 180.0])
	for z: float in [63.0, 67.5, 75.5, 86.5]:
		pil.append([Vector3(-15.82, y, z), 90.0])
	for z2: float in [63.0, 67.5, 76.5, 86.5]:
		pil.append([Vector3(39.82, y, z2), -90.0])
	for p: Array in pil:
		var g: Node3D = Props.group(dress, "Pilaster", p[0], float(p[1]))   # local +Z = into the room
		Props.block(g, Vector3(-0.42, 0, 0), Vector3(0.42, 7.6, 0.28), carved)
		Props.block(g, Vector3(-0.55, 0, 0), Vector3(0.55, 0.55, 0.4), carved)
		Props.block(g, Vector3(-0.55, 7.1, 0), Vector3(0.55, 7.6, 0.42), carved)
		Props.block(g, Vector3(-0.12, 0.7, 0.28), Vector3(0.12, 6.9, 0.33), carved)
		# a sconce on every pilaster (powered with the chapel)
		Props.block(g, Vector3(-0.06, 3.0, 0.28), Vector3(0.06, 3.3, 0.5), "brass")
		_noshadow(Props.ball(g, Vector3(0, 3.42, 0.48), Vector3(0.11, 0.15, 0.11), "bulb_off"))
		var gg: Node3D = Props.group(G("F_CHAPEL"), "SconceGlow", p[0], float(p[1]))
		_noshadow(Props.ball(gg, Vector3(0, 3.42, 0.48), Vector3(0.13, 0.17, 0.13), "bulb_warm"))
	# ceiling ribs (coffers)
	for rx: float in [-10.0, -2.0, 6.0, 18.0, 26.0, 34.0]:
		B(Vector3(rx - 0.3, y + 13.3, 60.15), Vector3(rx + 0.3, y + 14.0, 89.85), carved)
	for rz: float in [65.0, 70.5, 76.0, 82.0, 87.0]:
		B(Vector3(-15.85, y + 13.4, rz - 0.25), Vector3(39.85, y + 14.0, rz + 0.25), carved)
	# relief panels between pilasters
	var reliefs: Array = [
		[Vector3(-15.82, y + 2.9, 71.5), 90.0, 6.2, 3.8, 1], [Vector3(-15.82, y + 2.9, 81.0), 90.0, 6.4, 3.8, 2],
		[Vector3(39.82, y + 2.9, 72.0), -90.0, 6.4, 3.8, 3], [Vector3(39.82, y + 4.0, 81.5), -90.0, 6.4, 3.0, 4],
		[Vector3(2.0, y + 2.9, 60.18), 0.0, 4.6, 3.6, 5], [Vector3(25.5, y + 3.3, 60.18), 0.0, 6.4, 3.4, 6],
		[Vector3(-4.0, y + 2.9, 60.18), 0.0, 4.6, 3.6, 7],
		[Vector3(-7.0, y + 2.9, 89.82), 180.0, 7.0, 3.8, 8], [Vector3(32.5, y + 2.9, 89.82), 180.0, 5.4, 3.8, 9],
	]
	for rl: Array in reliefs:
		_relief(rl[0], float(rl[1]), float(rl[2]), float(rl[3]), int(rl[4]))
	# salt columns: base, corner rolls, astragal and capital
	for cx: float in [-4.0, 10.0, 24.0, 34.0]:
		B(Vector3(cx - 0.76, y, 79.44), Vector3(cx + 0.76, y + 0.6, 80.96), carved)   # (T-239: the base is the collider's; it stood 0.25 m proud all round)
		B(Vector3(cx - 1.0, y + 12.9, 79.2), Vector3(cx + 1.0, y + 13.9, 81.2), carved)
		B(Vector3(cx - 0.85, y + 7.6, 79.35), Vector3(cx + 0.85, y + 7.85, 81.05), carved)
		for c: Vector2 in [Vector2(-0.7, -0.7), Vector2(0.7, -0.7), Vector2(-0.7, 0.7), Vector2(0.7, 0.7)]:
			CYL(Vector3(cx + c.x, y + 7.0, 80.2 + c.y), 0.16, 12.6, carved)
		Props.crystal_cluster(dress, Vector3(cx + 0.55, y + 0.6, 80.8), int(cx * 13.0) + 101, 0.5, "salt_crystal")
	# pews (7 per block on the pew colliders). T-393: scrubbed pine boards between stained oak ends (they were stained oak
	# between black timber ends, and every upright face was a black slab 6 m and more from any lamp)
	for bx: float in [-10.0, 2.0, 14.0, 26.0]:
		for k: int in 7:
			var z0: float = 64.0 + k * 2.0
			B(Vector3(bx + 0.05, y + 0.42, z0 + 0.55), Vector3(bx + 7.95, y + 0.5, z0 + 1.15), "pine")
			B(Vector3(bx + 0.05, y + 0.5, z0 + 1.1), Vector3(bx + 7.95, y + 0.95, z0 + 1.2), "pine")
			B(Vector3(bx + 0.05, y + 0.12, z0 + 0.15), Vector3(bx + 7.95, y + 0.2, z0 + 0.35), "pine")
			for ex: float in [bx + 0.0, bx + 7.92]:
				B(Vector3(ex, y, z0 + 0.45), Vector3(ex + 0.08, y + 0.98, z0 + 1.25), "furniture")
			B(Vector3(bx + 0.1, y, z0 + 0.6), Vector3(bx + 7.9, y + 0.42, z0 + 0.66), "pine")
	# floor: a darker salt runner down the aisle and round the altar
	_noshadow(B(Vector3(10.3, y, 60.6), Vector3(13.7, y + 0.012, 81.0), "halite", false))
	_noshadow(B(Vector3(-15.0, y, 78.6), Vector3(39.0, y + 0.012, 79.2), "halite", false))
	# the altar: dais, carved front, table with cloth, candles; the great relief behind it
	B(Vector3(6.0, y, 82.0), Vector3(18.0, y + 0.92, 88.0), carved)
	B(Vector3(5.9, y + 0.92, 81.9), Vector3(18.1, y + 1.0, 88.1), carved)
	for k2: int in 5:
		var px: float = 7.0 + k2 * 2.5
		B(Vector3(px - 0.9, y + 0.15, 81.88), Vector3(px + 0.9, y + 0.8, 81.95), "halite")
		B(Vector3(px - 0.7, y + 0.25, 81.85), Vector3(px + 0.7, y + 0.7, 81.88), carved)
	# (T-239: the steps are solid (Prop_F_AltarSteps*) and stop 2 m either side of the reliquary: 4 m of clear floor in front
	# of it instead of 2.8 between two flights nobody could stand on)
	for sx: Array in [[6.4, 10.0], [14.0, 17.6]]:
		B(Vector3(float(sx[0]), y, 81.0), Vector3(float(sx[1]), y + 0.33, 82.0), carved)
		B(Vector3(float(sx[0]), y + 0.33, 81.5), Vector3(float(sx[1]), y + 0.66, 82.0), carved)
	B(Vector3(10.0, y + 1.0, 84.0), Vector3(14.0, y + 1.6, 86.0), carved)
	B(Vector3(9.9, y + 1.6, 83.9), Vector3(14.1, y + 1.63, 86.1), "linen")
	B(Vector3(10.6, y + 1.05, 83.86), Vector3(13.4, y + 1.6, 83.9), "cloth_red")
	for cxp: float in [10.4, 11.2, 12.8, 13.6]:
		CYL(Vector3(cxp, y + 1.78, 85.6), 0.05, 0.3, "brass")
		_noshadow(CYL(Vector3(cxp, y + 2.02, 85.6), 0.03, 0.18, "candle"))
	for sxp: float in [7.0, 17.0]:
		CYL(Vector3(sxp, y + 1.9, 87.2), 0.06, 1.8, "brass")
		CYL(Vector3(sxp, y + 1.05, 87.2), 0.25, 0.1, "brass")
		for o: float in [-0.3, 0.0, 0.3]:
			_noshadow(CYL(Vector3(sxp + o, y + 2.95, 87.2), 0.035, 0.22, "candle"))
		B(Vector3(sxp - 0.35, y + 2.78, 87.17), Vector3(sxp + 0.35, y + 2.82, 87.23), "brass")
	lamp(Vector3(12.0, y + 2.6, 85.2), Color(1.0, 0.62, 0.3), 2.0, 11.0, 0.18, 0.6)
	lamp(Vector3(7.0, y + 3.3, 87.0), Color(1.0, 0.62, 0.3), 0.6, 5.0, 0.2)
	lamp(Vector3(17.0, y + 3.3, 87.0), Color(1.0, 0.62, 0.3), 0.6, 5.0, 0.2)
	_altar_relief(y)
	# bell yoke (the scripted bell hangs below it) and its chains
	B(Vector3(10.4, y + 11.75, 84.8), Vector3(13.6, y + 12.1, 85.2), "beam")
	for chx: float in [10.8, 13.2]:
		_noshadow(B(Vector3(chx - 0.03, y + 12.1, 84.97), Vector3(chx + 0.03, y + 14.0, 85.03), "iron"))
	# standing candelabras halfway down the centre aisle (warm light on the aisle and pews before the power)
	for fz: Array in [[9.7, 63.72], [14.3, 63.72]]:   # (T-239: at the pew blocks' corners; they stood loose in the cross aisle)
		var fp: Vector3 = Vector3(float(fz[0]), y, float(fz[1]))
		CYL(fp + Vector3(0, 0.8, 0), 0.05, 1.6, "brass")
		CYL(fp + Vector3(0, 0.05, 0), 0.22, 0.1, "brass")
		_noshadow(CYL(fp + Vector3(0, 1.72, 0), 0.03, 0.2, "candle"))
		lamp(fp + Vector3(0, 2.0, 0), Color(1.0, 0.62, 0.3), 1.0, 8.0, 0.2, 0.4)
	for cdx: float in [10.25, 13.75]:
		CYL(Vector3(cdx, y + 0.8, 71.0), 0.05, 1.6, "brass")
		CYL(Vector3(cdx, y + 0.05, 71.0), 0.22, 0.1, "brass")
		B(Vector3(cdx, y + 1.6, 70.7), Vector3(cdx + 0.04, y + 1.64, 71.3), "brass")
		for o2: float in [-0.25, 0.0, 0.25]:
			_noshadow(CYL(Vector3(cdx, y + 1.75, 71.0 + o2), 0.03, 0.2, "candle"))
		lamp(Vector3(cdx, y + 2.1, 71.0), Color(1.0, 0.62, 0.3), 1.2, 9.0, 0.2, 0.4)
	# font
	CYL(Vector3(12.0, y + 0.35, 61.8), 0.3, 0.7, carved)
	CYL(Vector3(12.0, y + 0.85, 61.8), 0.58, 0.3, carved)
	_noshadow(CYL(Vector3(12.0, y + 0.98, 61.8), 0.48, 0.05, "window_dark"))
	# confessional (top at 2.5: a cylinder can rest on it)
	B(Vector3(-15.85, y, 81.0), Vector3(-14.6, y + 0.1, 84.4), "furniture")
	B(Vector3(-15.85, y + 2.38, 80.95), Vector3(-14.55, y + 2.5, 84.45), "furniture")
	for cz: float in [81.0, 82.1, 83.3, 84.35]:
		B(Vector3(-15.85, y, cz - 0.05), Vector3(-14.6, y + 2.38, cz + 0.05), "beam")
	B(Vector3(-15.85, y + 0.1, 81.05), Vector3(-15.75, y + 2.38, 84.35), "furniture")
	B(Vector3(-14.68, y + 1.0, 82.15), Vector3(-14.6, y + 2.38, 83.25), "furniture")
	for cz2: Array in [[81.05, 82.05], [83.35, 84.3]]:
		B(Vector3(-14.66, y + 0.25, float(cz2[0])), Vector3(-14.62, y + 2.2, float(cz2[1])), "cloth_red")
	# side altar niche for the crate (east wall)
	for nz: float in [80.5, 83.5]:
		B(Vector3(39.4, y, nz - 0.2), Vector3(39.82, y + 3.2, nz + 0.2), carved)
	B(Vector3(39.4, y + 3.2, 80.3), Vector3(39.82, y + 3.6, 83.7), carved)
	B(Vector3(39.5, y + 1.25, 80.7), Vector3(39.82, y + 1.32, 83.3), carved)
	for ncz: float in [81.0, 81.6, 82.4, 83.0]:
		_noshadow(CYL(Vector3(39.66, y + 1.45, ncz), 0.03, 0.22, "candle"))
	lamp(Vector3(39.0, y + 1.8, 82.0), Color(1.0, 0.62, 0.3), 0.6, 5.0, 0.2)
	# salt crystals growing at the wall feet and on the cornice
	var spots: Array = [Vector3(-15.3, y, 60.8), Vector3(39.3, y, 60.8), Vector3(-15.3, y, 89.2), Vector3(39.3, y, 89.2),
		Vector3(-15.4, y, 65.3), Vector3(-15.4, y, 88.0), Vector3(39.4, y, 69.0), Vector3(39.4, y, 87.5), Vector3(30.0, y, 89.4),
		Vector3(-9.0, y, 89.4), Vector3(-15.5, y + 8.45, 74.0), Vector3(39.5, y + 8.45, 70.0), Vector3(5.0, y + 8.45, 89.6)]
	var si: int = 0
	for sp: Vector3 in spots:
		Props.crystal_cluster(dress, sp, 500 + si, 0.9 if sp.y < y + 1.0 else 0.6, "salt_crystal")
		si += 1
	# decorative salt chandeliers over the side aisles (powered) + the four chapel power lights
	for cp: Vector3 in [Vector3(0.0, y + 8.6, 68.0), Vector3(0.0, y + 8.6, 75.5), Vector3(24.0, y + 8.6, 68.0), Vector3(24.0, y + 8.6, 75.5)]:
		_salt_chandelier(cp, y + 14.0)
		power("F_CHAPEL", cp + Vector3(0, -0.4, 0), 17.0, 1.7, CHAPEL_LAMP, false, {}, 0.6)
	power("F_CHAPEL", Vector3(12.0, y + 6.0, 85.0), 14.0, 1.8, CHAPEL_LAMP, false, {}, 0.5)
	power("F_CHAPEL", Vector3(12.0, y + 7.6, 66.0), 18.0, 1.4, CHAPEL_LAMP, false, {}, 0.5)
	power("F_CHAPEL", Vector3(12.0, y + 7.6, 76.0), 18.0, 1.4, CHAPEL_LAMP, false, {}, 0.5)
	# votive racks: warm pools in the dark nave before the power comes on
	# (T-239: solid (Prop_F_Votive*) and between the pilasters: two of the four stood inside a pilaster's shaft)
	for vr: Array in [[Vector3(-15.3, y, 68.8), 90.0], [Vector3(-15.3, y, 79.8), 90.0], [Vector3(39.3, y, 65.0), -90.0], [Vector3(39.3, y, 85.2), -90.0]]:
		var vg: Node3D = Props.group(dress, "Votive", vr[0], float(vr[1]))
		Props.block(vg, Vector3(-0.7, 0, -0.2), Vector3(0.7, 0.8, 0.2), "iron")
		for row: int in 2:
			Props.block(vg, Vector3(-0.7, 0.8 + row * 0.25, -0.2 + row * 0.12), Vector3(0.7, 0.84 + row * 0.25, 0.2), "iron")
			for k: int in 7:
				_noshadow(Props.cyl(vg, Vector3(-0.6 + k * 0.2, 0.92 + row * 0.25, 0.0 + row * 0.08), 0.025, 0.12, "candle"))
		lamp((vr[0] as Vector3) + Basis(Vector3.UP, deg_to_rad(float(vr[1]))) * Vector3(0, 1.3, 0.6), Color(1.0, 0.6, 0.28), 1.3, 8.0, 0.2, 0.5)
	# timber frames at the doorways (crossbeam at 2.6: the lift-side bell hangs just above it)
	Props.pit_prop(dress, Vector3(-12.0, y, 60.42), 0.0, 3.5, 2.5)
	Props.pit_prop(dress, Vector3(25.0, y, 60.42), 0.0, 4.5, 2.5)
	Props.pit_prop(dress, Vector3(39.55, y, 72.0), 90.0, DW + 0.6, 2.5)   # (T-239: its legs stand either side of the doorway; at 2.6 they stood in it)
	Props.pit_prop(dress, Vector3(20.0, y, 89.55), 0.0, 4.6, 3.1)
	emergency(Vector3(-9.6, y + 2.9, 60.36), 180.0, 1.0, 10.0)
	emergency(Vector3(22.2, y + 2.9, 60.36), 180.0, 0.9, 9.0)
	emergency(Vector3(22.6, y + 3.4, 89.64), 0.0, 0.7, 8.0)


## A carved bas-relief panel: a recessed field in a frame with two or three figures (local -Z faces the room
## after the 180° flip, so build toward +Z = into the room with the group yaw = facing yaw).
func _relief(pos: Vector3, yaw: float, w: float, h: float, seed_v: int) -> void:
	var carved: String = "halite_carved"
	var g: Node3D = Props.group(dress, "Relief", pos, yaw)   # local +Z = into the room
	Props.block(g, Vector3(-w * 0.5, 0, 0), Vector3(w * 0.5, h, 0.05), "halite")
	Props.block(g, Vector3(-w * 0.5 - 0.15, -0.15, 0), Vector3(w * 0.5 + 0.15, 0.0, 0.18), carved)
	Props.block(g, Vector3(-w * 0.5 - 0.15, h, 0), Vector3(w * 0.5 + 0.15, h + 0.2, 0.2), carved)
	for s: float in [-1.0, 1.0]:
		Props.block(g, Vector3(s * w * 0.5 - 0.15, 0, 0), Vector3(s * w * 0.5 + 0.15, h, 0.18), carved)
	Props.block(g, Vector3(-w * 0.5, 0.0, 0.05), Vector3(w * 0.5, 0.18, 0.14), carved)   # ground line
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var n: int = 2 if w < 5.0 else 3
	for i: int in n:
		var fx: float = -w * 0.5 + w * (float(i) + 0.5) / float(n) + rng.randf_range(-0.25, 0.25)
		var f: Node3D = Node3D.new()
		f.position = Vector3(fx, 0.18, 0.06)
		f.scale = Vector3(1, 1, 0.35)   # flattened into the wall
		g.add_child(f)
		var tall: float = rng.randf_range(2.1, 2.6)
		Props.cone(f, Vector3(0, tall * 0.36, 0), 0.38, tall * 0.72, carved)
		Props.ball(f, Vector3(0, tall * 0.8, 0), Vector3(0.36, 0.42, 0.36), carved)
		Props.ball(f, Vector3(0, tall * 0.9, -0.02), Vector3(0.42, 0.18, 0.42), carved)   # cap
		var pose: int = rng.randi() % 3
		match pose:
			0:   # a miner swinging a pick
				Props.strut(f, Vector3(-0.2, tall * 0.62, 0), Vector3(0.45, tall * 0.92, 0.1), 0.12, carved)
				Props.strut(f, Vector3(0.45, tall * 0.92, 0.1), Vector3(0.75, tall * 0.55, 0.1), 0.08, carved)
				Props.strut(f, Vector3(0.95, tall * 1.02, 0.1), Vector3(0.55, tall * 0.5, 0.1), 0.07, carved)
			1:   # a figure holding up a lamp
				Props.strut(f, Vector3(0.2, tall * 0.62, 0), Vector3(0.4, tall * 1.02, 0.1), 0.11, carved)
				Props.ball(f, Vector3(0.42, tall * 1.08, 0.1), Vector3(0.2, 0.26, 0.2), carved)
				Props.strut(f, Vector3(-0.2, tall * 0.62, 0), Vector3(-0.3, tall * 0.35, 0.05), 0.1, carved)
			_:   # hands together, head bowed
				Props.strut(f, Vector3(-0.2, tall * 0.62, 0), Vector3(0.0, tall * 0.55, 0.25), 0.1, carved)
				Props.strut(f, Vector3(0.2, tall * 0.62, 0), Vector3(0.0, tall * 0.55, 0.25), 0.1, carved)
	# an arch of rays over the scene
	for k: int in 7:
		var a: float = PI * (0.15 + 0.7 * float(k) / 6.0)
		Props.strut(g, Vector3(cos(a) * w * 0.3, h - 0.25 - sin(a) * 0.1, 0.06), Vector3(cos(a) * w * 0.42, h - 0.1, 0.06), 0.06, carved)


func _altar_relief(y: float) -> void:
	var carved: String = "halite_carved"
	var g: Node3D = Props.group(dress, "AltarRelief", Vector3(12.0, y + 1.2, 89.82), 180.0)   # local +Z = into the room
	Props.block(g, Vector3(-5.4, 0, 0), Vector3(5.4, 8.2, 0.05), "halite")
	Props.block(g, Vector3(-5.6, -0.2, 0), Vector3(5.6, 0.0, 0.25), carved)
	Props.block(g, Vector3(-5.6, 8.2, 0), Vector3(5.6, 8.5, 0.3), carved)
	for s: float in [-1.0, 1.0]:
		Props.block(g, Vector3(s * 5.4 - 0.2, 0, 0), Vector3(s * 5.4 + 0.2, 8.2, 0.25), carved)
		# twisted columns either side of the cross
		for k: int in 12:
			Props.ball(g, Vector3(s * 4.3, 0.4 + k * 0.6, 0.22), Vector3(0.42, 0.62, 0.42), carved)
	Props.block(g, Vector3(-0.32, 0.6, 0.05), Vector3(0.32, 7.3, 0.45), carved)
	Props.block(g, Vector3(-2.0, 5.3, 0.05), Vector3(2.0, 5.9, 0.45), carved)
	var c: Vector3 = Vector3(0, 5.6, 0.12)
	var prev: Vector3 = c + Vector3(1.55, 0, 0)
	for k2: int in 24:
		var a: float = TAU * float(k2 + 1) / 24.0
		var p: Vector3 = c + Vector3(cos(a) * 1.55, sin(a) * 1.55, 0)
		Props.strut(g, prev, p, 0.14, carved)
		prev = p
	for k3: int in 16:
		var a2: float = TAU * float(k3) / 16.0
		Props.strut(g, c + Vector3(cos(a2) * 1.7, sin(a2) * 1.7, 0), c + Vector3(cos(a2) * 2.5, sin(a2) * 2.5, 0), 0.07, carved)
	# kneeling figures
	for s2: float in [-1.0, 1.0]:
		var f: Node3D = Node3D.new()
		f.position = Vector3(s2 * 2.6, 0.2, 0.08)
		f.scale = Vector3(1, 1, 0.4)
		g.add_child(f)
		Props.cone(f, Vector3(0, 0.75, 0), 0.5, 1.5, carved)
		Props.ball(f, Vector3(-s2 * 0.1, 1.65, 0), Vector3(0.42, 0.48, 0.42), carved)
		Props.strut(f, Vector3(-s2 * 0.1, 1.3, 0), Vector3(-s2 * 0.45, 1.55, 0.2), 0.12, carved)
	# Nachtglas set into the cross: the only colour in the hall
	_noshadow(Props.block(g, Vector3(-0.18, 5.42, 0.45), Vector3(0.18, 5.78, 0.5), "nachtglas_dim"))


func _salt_chandelier(c: Vector3, ceil_y: float) -> void:
	_noshadow(B(c + Vector3(-0.025, 0.4, -0.025), Vector3(c.x + 0.025, ceil_y, c.z + 0.025), "iron", false))
	var r: float = 1.1
	var prev: Vector3 = c + Vector3(r, 0, 0)
	for k: int in 14:
		var a: float = TAU * float(k + 1) / 14.0
		var p: Vector3 = c + Vector3(cos(a) * r, 0, sin(a) * r)
		Props.strut(dress, prev, p, 0.07, "brass")
		prev = p
	for k2: int in 4:
		var a2: float = TAU * float(k2) / 4.0
		Props.strut(dress, c + Vector3(0, 0.4, 0), c + Vector3(cos(a2) * r, 0, sin(a2) * r), 0.03, "iron")
	for k3: int in 14:
		var a3: float = TAU * (float(k3) + 0.5) / 14.0
		var dp: Vector3 = c + Vector3(cos(a3) * r, -0.32, sin(a3) * r)
		_noshadow(Props.hexcol(dress, dp, 0.05, 0.5, "salt_crystal"))
		if k3 % 2 == 0:
			var bp: Vector3 = c + Vector3(cos(a3) * r, 0.12, sin(a3) * r)
			_noshadow(Props.ball(dress, bp, Vector3(0.08, 0.12, 0.08), "bulb_off"))
			_noshadow(Props.ball(G("F_CHAPEL"), bp, Vector3(0.1, 0.14, 0.1), "bulb_warm"))
	_noshadow(Props.cone(dress, c + Vector3(0, -0.5, 0), 0.35, 1.0, "salt_crystal", Vector3(180, 0, 0)))
	_noshadow(Props.cone(G("F_CHAPEL"), c + Vector3(0, -0.5, 0), 0.36, 1.02, "salt_crystal_lit", Vector3(180, 0, 0)))


func _dress_generator() -> void:
	var y: float = DY
	# turbines: plinth, generator drum, exciter, flywheel (spins up with the power), terminal box
	var gi: int = 1
	for tx: float in [45.0, 58.0, 71.0]:
		B(Vector3(tx, y, 67.0), Vector3(tx + 9.0, y + 0.7, 73.0), "concrete")
		for e: Array in [[Vector3(tx - 0.6, y, 66.4), Vector3(tx + 9.6, y + 0.01, 66.5)], [Vector3(tx - 0.6, y, 73.5), Vector3(tx + 9.6, y + 0.01, 73.6)],
				[Vector3(tx - 0.6, y, 66.4), Vector3(tx - 0.5, y + 0.01, 73.6)], [Vector3(tx + 9.5, y, 66.4), Vector3(tx + 9.6, y + 0.01, 73.6)]]:
			_noshadow(B(e[0], e[1], "yellow_paint", false))
		CYL(Vector3(tx + 5.2, y + 2.75, 70.0), 2.05, 4.6, "machine_green", Vector3(0, 0, 90))
		for bx: float in [tx + 3.0, tx + 5.2, tx + 7.4]:
			CYL(Vector3(bx, y + 2.75, 70.0), 2.1, 0.16, "iron", Vector3(0, 0, 90))
		for ex: float in [tx + 2.8, tx + 7.6]:
			CYL(Vector3(ex, y + 2.75, 70.0), 1.75, 0.3, "machine_grey", Vector3(0, 0, 90))
		CYL(Vector3(tx + 8.35, y + 2.2, 70.0), 0.95, 1.2, "machine_green", Vector3(0, 0, 90))
		for fz: float in [68.0, 72.0]:
			B(Vector3(tx + 3.2, y + 0.7, fz - 0.35), Vector3(tx + 7.2, y + 1.2, fz + 0.35), "machine_grey")
		CYL(Vector3(tx + 5.0, y + 2.6, 70.0), 0.22, 8.4, "steel", Vector3(0, 0, 90))
		for px: float in [tx + 0.6, tx + 2.3]:
			B(Vector3(px - 0.3, y + 0.7, 69.4), Vector3(px + 0.3, y + 2.4, 70.6), "machine_grey")
		B(Vector3(tx + 4.2, y + 4.75, 69.2), Vector3(tx + 6.2, y + 5.15, 70.8), "machine_grey")
		for ix: float in [tx + 4.6, tx + 5.2, tx + 5.8]:
			CYL(Vector3(ix, y + 5.35, 70.0), 0.09, 0.4, "enamel_white")
			Props.cable(dress, Vector3(ix, y + 5.55, 70.0), Vector3(ix + 0.3, y + 9.6, 63.0 + (ix - tx) * 0.3), 0.8, 0.05)
		B(Vector3(tx + 4.4, y + 2.4, 67.9), Vector3(tx + 6.0, y + 2.9, 67.92), "brass")
		_label("GENERATOR %s  ·  1938" % ["I", "II", "III"][gi - 1], Vector3(tx + 5.2, y + 2.65, 67.88), 180.0, 20, Color(0.15, 0.1, 0.05, 0.95))
		Props.gauge(dress, Vector3(tx + 3.6, y + 3.8, 68.15), 20.0, 0.16)
		Props.gauge(dress, Vector3(tx + 6.8, y + 3.8, 68.15), -20.0, 0.16)
		var fw: Node3D = spinner(dress, "Flywheel%d" % gi, Vector3(tx + 1.45, y + 2.6, 70.0), Vector3(1, 0, 0), 2.6 + gi * 0.3, true)
		var prev: Vector3 = Vector3(0, 0, 2.3)
		for k: int in 22:
			var a: float = TAU * float(k + 1) / 22.0
			var p: Vector3 = Vector3(0, sin(a) * 2.3, cos(a) * 2.3)
			Props.strut(fw, prev, p, 0.42, "iron")
			prev = p
		for k2: int in 6:
			var a2: float = TAU * float(k2) / 6.0
			Props.strut(fw, Vector3.ZERO, Vector3(0, sin(a2) * 2.2, cos(a2) * 2.2), 0.18, "machine_grey")
		Props.cyl(fw, Vector3.ZERO, 0.45, 0.55, "machine_grey", Vector3(0, 0, 90))
		Props.block(fw, Vector3(-0.23, 1.9, -0.2), Vector3(0.23, 2.3, 0.2), "red_paint")
		_bake_local(fw, false)
		gi += 1
	# catwalk (deck height 5.7, hung from the ceiling), its railings and a ladder at the east end
	B(Vector3(44.0, y + 5.5, 74.0), Vector3(81.0, y + 5.7, 75.5), "steel_grate")
	for sz: float in [73.95, 75.55]:
		B(Vector3(44.0, y + 5.35, sz - 0.05), Vector3(81.0, y + 5.7, sz + 0.05), "iron")
		var x: float = 44.0
		while x <= 81.01:
			B(Vector3(x - 0.025, y + 5.7, sz - 0.025), Vector3(x + 0.025, y + 6.75, sz + 0.025), "iron")
			x += 1.5
		B(Vector3(44.0, y + 6.72, sz - 0.03), Vector3(81.0, y + 6.78, sz + 0.03), "iron")
		B(Vector3(44.0, y + 6.2, sz - 0.02), Vector3(81.0, y + 6.24, sz + 0.02), "iron")
		var hx: float = 46.0
		while hx < 81.0:
			_noshadow(B(Vector3(hx - 0.02, y + 6.78, sz - 0.02), Vector3(hx + 0.02, y + 10.0, sz + 0.02), "iron"))
			hx += 6.0
	for lz: float in [75.6, 76.1]:
		B(Vector3(81.25, y, lz - 0.03), Vector3(81.31, y + 6.7, lz + 0.03), "iron")
	var ry: float = y + 0.3
	while ry < y + 5.7:
		B(Vector3(81.25, ry, 75.6), Vector3(81.31, ry + 0.04, 76.1), "iron")
		ry += 0.3
	# ceiling trusses, crane runway on corbels, the gantry crane and its hook
	for tx2: float in [44.0, 50.0, 56.0, 62.0, 68.0, 74.0, 80.0]:
		B(Vector3(tx2 - 0.15, y + 9.4, 60.15), Vector3(tx2 + 0.15, y + 10.0, 81.85), "iron")
		B(Vector3(tx2 - 0.3, y + 9.35, 60.15), Vector3(tx2 + 0.3, y + 9.45, 81.85), "iron")
	for rz: float in [60.6, 81.4]:
		B(Vector3(40.15, y + 7.55, rz - 0.3), Vector3(83.85, y + 7.85, rz + 0.3), "iron")
		var cx: float = 43.0
		while cx < 84.0:
			B(Vector3(cx - 0.3, y + 6.9, rz - 0.4), Vector3(cx + 0.3, y + 7.55, rz + 0.4), "concrete")
			cx += 6.0
	B(Vector3(63.4, y + 7.85, 60.6), Vector3(64.6, y + 8.55, 81.4), "yellow_paint")
	B(Vector3(63.2, y + 8.55, 69.2), Vector3(64.8, y + 9.1, 70.8), "machine_grey")
	_noshadow(B(Vector3(63.96, y + 6.3, 69.96), Vector3(64.04, y + 7.85, 70.04), "iron"))
	B(Vector3(63.7, y + 5.9, 69.8), Vector3(64.3, y + 6.3, 70.2), "yellow_paint")
	Props.strut(dress, Vector3(64.0, y + 5.9, 70.0), Vector3(64.0, y + 5.5, 70.25), 0.08, "iron")
	_label("20 t", Vector3(64.61, y + 8.2, 74.0), 90.0, 40, Color(0.1, 0.08, 0.05, 0.9))
	# north wall: the Hauptschalter's marble panel and the switchboards (gauges and indicator lamps)
	B(Vector3(44.0, y + 0.3, 60.15), Vector3(49.0, y + 3.9, 60.32), "stucco_trim")
	B(Vector3(43.9, y + 3.9, 60.15), Vector3(49.1, y + 4.1, 60.4), "machine_grey")
	_label("HAUPTSCHALTER", Vector3(46.5, y + 3.6, 60.34), 0.0, 46, Color(0.15, 0.1, 0.05, 0.95))
	for gx: float in [44.6, 45.6, 47.4, 48.4]:
		Props.gauge(dress, Vector3(gx, y + 2.9, 60.33), 180.0, 0.2)
	for kx: float in [44.5, 48.5]:
		B(Vector3(kx - 0.25, y + 1.4, 60.32), Vector3(kx + 0.25, y + 2.2, 60.36), "machine_grey")
		Props.strut(dress, Vector3(kx, y + 1.8, 60.38), Vector3(kx, y + 2.15, 60.6), 0.05, "copper")
	for seg: Array in [[54.0, 59.5], [61.0, 66.5], [67.5, 73.5]]:
		var x0: float = float(seg[0])
		var x1: float = float(seg[1])
		B(Vector3(x0, y, 60.15), Vector3(x1, y + 2.5, 60.65), "machine_grey")
		B(Vector3(x0, y + 2.5, 60.15), Vector3(x1, y + 2.6, 60.75), "iron")
		var gxp: float = x0 + 0.5
		while gxp < x1 - 0.3:
			Props.gauge(dress, Vector3(gxp, y + 2.0, 60.66), 180.0, 0.14)
			_noshadow(Props.ball(dress, Vector3(gxp, y + 1.55, 60.66), Vector3(0.07, 0.07, 0.04), "bulb_off"))
			_noshadow(Props.ball(G("G_GENERATOR"), Vector3(gxp, y + 1.55, 60.67), Vector3(0.08, 0.08, 0.05),
				"emergency_red" if int(gxp) % 3 == 0 else "gauge_lit"))
			B(Vector3(gxp - 0.05, y + 1.0, 60.65), Vector3(gxp + 0.05, y + 1.2, 60.72), "black_paint")
			gxp += 0.9
	# big cables from the switch panel up the wall and over to the turbines; a tray along the north wall
	for k3: int in 3:
		var cx2: float = 45.3 + k3 * 0.6
		CYL(Vector3(cx2, y + 7.0, 60.25), 0.07, 6.2, "rubber")
		Props.cable(dress, Vector3(cx2, y + 9.9, 60.3), Vector3(49.0 + k3 * 13.0, y + 9.0, 69.0), 0.9, 0.07)
	B(Vector3(40.15, y + 6.0, 60.15), Vector3(83.85, y + 6.05, 60.55), "iron")
	for k4: int in 4:
		_noshadow(CYL(Vector3(62.0, y + 6.12, 60.25 + k4 * 0.09), 0.04, 43.7, "rubber", Vector3(0, 0, 90)))
	# pipes high on the south wall
	for pp: Array in [[y + 6.6, 0.16, "rust"], [y + 7.0, 0.1, "copper"]]:
		CYL(Vector3(62.0, float(pp[0]), 81.45), float(pp[1]), 43.7, str(pp[2]), Vector3(0, 0, 90))
	var bxp: float = 42.0
	while bxp < 84.0:
		B(Vector3(bxp - 0.05, y + 6.4, 81.3), Vector3(bxp + 0.05, y + 7.15, 81.85), "iron")
		bxp += 4.0
	# workbench corner: tool board over the bench
	B(Vector3(40.19, y + 1.3, 60.4), Vector3(40.24, y + 2.6, 62.6), "planks")
	for tz: float in [60.7, 61.1, 61.5, 61.9, 62.3]:
		Props.obox(dress, Vector3(40.28, y + 1.95, tz), Vector3(0.04, 0.55, 0.05), "iron", Vector3(0, 0, 8))
	B(Vector3(40.3, y + 0.95, 60.3), Vector3(43.0, y + 1.0, 62.0), "steel")
	# the Foreman's corner: desk lamp, papers, a chalk board
	B(Vector3(80.5, y + 0.9, 60.4), Vector3(83.6, y + 0.93, 62.0), "machine_grey")
	B(Vector3(81.0, y + 0.93, 61.3), Vector3(81.5, y + 0.95, 61.8), "paper")
	CYL(Vector3(83.1, y + 1.15, 60.7), 0.03, 0.45, "iron")
	Props.cone(dress, Vector3(83.1, y + 1.4, 60.85), 0.12, 0.15, "enamel_green")
	_noshadow(Props.ball(G("G_GENERATOR"), Vector3(83.1, y + 1.33, 60.85), Vector3(0.08, 0.08, 0.08), "bulb_warm"))
	B(Vector3(83.8, y + 1.2, 63.5), Vector3(83.85, y + 2.6, 66.5), "black_paint")
	_label("SCHICHTPLAN", Vector3(83.78, y + 2.35, 65.0), -90.0, 26, Color(0.8, 0.8, 0.75, 0.7))
	Props.chair(dress, Vector3(82.0, y, 62.6), 180.0)
	# drums and crates in the south-west corner; oil stains
	# (T-239: all of it in the corner west of the vault ramp's blast door (Prop_G_SwDrums). The crate stood 0.5 m in front
	# of the door's west leaf and a drum on its jamb.)
	for dp: Vector3 in [Vector3(41.6, y, 81.45), Vector3(41.6, y, 80.75), Vector3(40.6, y, 80.2), Vector3(41.35, y, 80.0)]:
		Props.oil_drum(dress, dp, "machine_green")
	Props.crate(dress, Vector3(40.68, y, 81.33), 0.9, 3.0)
	# the dais' skirt (DaisSkirt): chequer plate ramps on its three open sides, a painted edge
	var da: Vector3 = Vector3(44.5, y, 60.15)
	var db: Vector3 = Vector3(48.5, y + 0.3, 62.0)
	var sl: float = sqrt(DAIS_SKIRT * DAIS_SKIRT + 0.09)
	var sa: float = rad_to_deg(atan2(0.3, DAIS_SKIRT))
	OB(Vector3((da.x + db.x) * 0.5, y + 0.15, db.z + DAIS_SKIRT * 0.5), Vector3(db.x - da.x, 0.02, sl), "steel_grate", Vector3(sa, 0, 0))
	OB(Vector3(da.x - DAIS_SKIRT * 0.5, y + 0.15, (da.z + db.z) * 0.5), Vector3(sl, 0.02, db.z - da.z), "steel_grate", Vector3(0, 0, sa))
	OB(Vector3(db.x + DAIS_SKIRT * 0.5, y + 0.15, (da.z + db.z) * 0.5), Vector3(sl, 0.02, db.z - da.z), "steel_grate", Vector3(0, 0, -sa))
	for cxs: Array in [[da.x, -1.0], [db.x, 1.0]]:   # the two corner pieces (a hip each)
		var hx: float = float(cxs[0])
		var ho: float = float(cxs[1])
		OB(Vector3(hx + ho * DAIS_SKIRT * 0.5, y + 0.15, db.z + DAIS_SKIRT * 0.5), Vector3(sl, 0.02, sl), "steel_grate", Vector3(sa * 0.72, 0, -ho * sa * 0.72))
	for ed: Array in [[Vector3(da.x, db.y, db.z - 0.04), Vector3(db.x, db.y + 0.005, db.z)], [Vector3(da.x, db.y, da.z), Vector3(da.x + 0.04, db.y + 0.005, db.z)],
			[Vector3(db.x - 0.04, db.y, da.z), Vector3(db.x, db.y + 0.005, db.z)]]:
		_noshadow(B(ed[0], ed[1], "yellow_paint", false))
	# the catwalk's ladder is shut (T-229's rule: a drawn ladder that is no climb gets a chain and a tag)
	Props.ladder_chain(dress, Vector3(81.28, y, 75.85), 90.0)
	# the Foreman's lantern on his desk: the hall's east end had only the red lamps before the power
	_hurricane(Vector3(81.3, y + 0.93, 60.75), 1.2)
	for st: Array in [[Vector3(52.0, y, 70.0), 2.6], [Vector3(64.0, y, 74.5), 1.8], [Vector3(77.0, y, 65.0), 2.2], [Vector3(42.5, y, 79.5), 1.6]]:
		decal(st[0], Vector3(float(st[1]), 1.0, float(st[1]) * 0.7), Color(0.02, 0.02, 0.015, 0.75), float(st[1]) * 40.0)
	# lights: industrial pendants hung from the trusses (powered), emergency lamps
	for lp: Vector3 in [Vector3(50.0, y + 7.2, 64.0), Vector3(62.0, y + 7.2, 64.0), Vector3(74.0, y + 7.2, 64.0),
			Vector3(50.0, y + 7.2, 77.5), Vector3(62.0, y + 7.2, 77.5), Vector3(74.0, y + 7.2, 77.5)]:
		pendant("G_GENERATOR", lp, y + 9.35, "enamel_green", 1.7, "sodium")
	# (T-393: 2.0/1.8/1.6 over 16 m: the hall whose switch lights the mine was itself the dimmest lit room after it)
	power("G_GENERATOR", Vector3(50.0, y + 6.9, 64.0), 19.0, 3.4, SODIUM, false, {}, 0.5)
	power("G_GENERATOR", Vector3(74.0, y + 6.9, 64.0), 19.0, 3.4, SODIUM, false, {}, 0.5)
	power("G_GENERATOR", Vector3(50.0, y + 6.9, 77.5), 19.0, 3.2, SODIUM, false, {}, 0.5)
	power("G_GENERATOR", Vector3(74.0, y + 6.9, 77.5), 19.0, 3.2, SODIUM, false, {}, 0.5)
	power("G_GENERATOR", Vector3(62.0, y + 6.9, 70.0), 17.0, 3.0, SODIUM, false, {}, 0.5)
	emergency(Vector3(42.5, y + 2.8, 60.33), 180.0, 1.0, 10.0)
	emergency(Vector3(83.83, y + 2.8, 78.0), 90.0, 0.8, 10.0)


func _dress_lab() -> void:
	var y: float = DY
	# the Generator wall seen from the lab's north rooms: cream paint over tiles
	for r: Array in [[52.0, 59.0, y, y + 3.5], [59.0, 61.0, y + DOOR_H, y + 3.5], [61.0, 84.0, y, y + 3.5]]:
		_line(true, 82.0, 1, r, y, [1, "paint_cream", 0.0, 0.012])
		_line(true, 82.0, 1, r, y, [1, "tile_wall", 1.6, 0.025])
	# skirting and a dado rail along the tiles (hall)
	# (T-239: the rail stops at the six doorways; it ran across every one of them as a bar at eye height)
	for hz: Array in [[88.15, 1], [91.85, -1]]:
		for hx: Array in [[52.15, 60.0 - DW * 0.5 - 0.14], [60.0 + DW * 0.5 + 0.14, 76.0 - DW * 0.5 - 0.14], [76.0 + DW * 0.5 + 0.14, 93.0 - DW * 0.5 - 0.14],
				[93.0 + DW * 0.5 + 0.14, 101.85]]:
			B(Vector3(float(hx[0]), y + 1.6, float(hz[0])), Vector3(float(hx[1]), y + 1.66, float(hz[0]) + float(hz[1]) * 0.05), "enamel_green")
	# specimen tanks
	var ti: int = 0
	for tz: Array in [[53.5, 84.0], [53.5, 86.5], [66.5, 84.0]]:
		var c: Vector3 = Vector3(float(tz[0]), y, float(tz[1]))
		CYL(c + Vector3(0, 0.18, 0), 0.98, 0.36, "machine_grey")
		CYL(c + Vector3(0, 2.45, 0), 0.98, 0.3, "machine_grey")
		_noshadow(CYL(c + Vector3(0, 1.38, 0), 0.92, 1.8, "glass"))
		_noshadow(CYL(c + Vector3(0, 1.22, 0), 0.86, 1.6, "nachtglas_liquid"))
		for k: int in 4:
			var a: float = TAU * float(k) / 4.0 + 0.4
			B(c + Vector3(cos(a) * 0.95 - 0.03, 0.36, sin(a) * 0.95 - 0.03), c + Vector3(cos(a) * 0.95 + 0.03, 2.3, sin(a) * 0.95 + 0.03), "iron")
		Props.ball(dress, c + Vector3(0.1, 1.3, 0.05), Vector3(0.45, 0.6, 0.4), "black_paint")
		Props.ball(dress, c + Vector3(0.05, 1.75, 0.0), Vector3(0.26, 0.3, 0.26), "black_paint")
		for px: float in [-0.5, 0.5]:
			CYL(c + Vector3(px, 3.05, 0), 0.06, 0.9, "copper")
		Props.gauge(dress, c + Vector3(0.0, 0.2, 0.98), 180.0, 0.08)
		_bubbles(c + Vector3(0, 0.5, 0), 0.6)
		# the tanks' glow stays close to the glass (deep violet bleeding onto the tiles), not a room-wide wash (T-062)
		lamp(c + Vector3(0, 1.5, 0), Color(0.58, 0.22, 1.0), 1.5, 6.0, 0.08, 0.2, false, 2.0)
		ti += 1
	# specimen room: cabinet on the generator wall, a gurney, instrument trolley
	Props.cabinet(dress, Vector3(64.0, y, 82.45), 180.0, 2.4, 2.1, 0.45)
	# (T-239: the gurney against the hall wall east of the door, the trolley against the generator wall (Prop_H_Gurney1,
	# Prop_H_Trolley1); both stood loose in the room between its two doors and nobody collided with either)
	Props.gurney(dress, Vector3(63.3, y, 87.45), 90.0, true)
	_trolley(Vector3(56.5, y, 82.5))
	# a crate of specimen jars left in the hall's west end on the way to the cold store: their violet is the
	# corridor's cool light before the power (T-062 second pass)
	Props.crate(dress, Vector3(52.6, y, 91.4), 0.8, 4.0)
	for jx: Array in [[52.4, 91.25], [52.8, 91.55], [52.7, 91.15]]:
		_noshadow(CYL(Vector3(float(jx[0]), y + 0.95, float(jx[1])), 0.11, 0.3, "glass"))
		_noshadow(CYL(Vector3(float(jx[0]), y + 0.92, float(jx[1])), 0.09, 0.22, "nachtglas_liquid"))
	lamp(Vector3(53.2, y + 1.3, 91.0), Color(0.58, 0.22, 1.0), 1.2, 9.0, 0.08, 0.2, false, 2.0)
	_hurricane(Vector3(56.3, y + 0.83, 82.42), 0.9)
	# Fasbender's laboratory: bench top and glassware, operating table under the big lamp
	B(Vector3(69.95, y + 0.95, 82.35), Vector3(74.05, y + 1.02, 83.65), "enamel_white")
	Props.bottles(dress, Vector3(70.3, y + 1.02, 82.8), Vector3(73.7, y + 1.02, 82.8), 12, 21)
	Props.cabinet(dress, Vector3(83.4, y, 85.0), 90.0, 2.4, 2.1, 0.45)
	# (T-239: the operating table is a table: a top on a pedestal with a foot plate, a crank and a head rest, its instrument
	# trolley at its head (Prop_H_OpTable, one block). It was a steel box under a sheet, 1.5 m from the cabinet; it stands
	# half a metre west so the way round it is 2 m.)
	B(Vector3(79.5, y, 85.2), Vector3(80.5, y + 0.05, 85.8), "steel")
	CYL(Vector3(80.0, y + 0.42, 85.5), 0.14, 0.74, "steel")
	CYL(Vector3(80.0, y + 0.74, 85.5), 0.2, 0.1, "machine_grey")
	B(Vector3(79.0, y + 0.79, 85.05), Vector3(81.0, y + 0.85, 85.95), "steel")
	B(Vector3(78.95, y + 0.85, 84.95), Vector3(81.05, y + 0.92, 86.05), "enamel_white")
	B(Vector3(79.1, y + 0.92, 85.0), Vector3(80.95, y + 0.97, 86.0), "linen")
	for dz: float in [84.94, 86.04]:   # the sheet hangs down both long sides
		B(Vector3(79.0, y + 0.3, dz), Vector3(81.0, y + 0.93, dz + 0.02), "linen")
	B(Vector3(78.94, y + 0.3, 84.95), Vector3(78.96, y + 0.93, 86.05), "linen")
	B(Vector3(80.75, y + 0.97, 85.3), Vector3(81.0, y + 1.05, 85.7), "leather")
	Props.strut(dress, Vector3(80.0, y + 0.6, 85.5), Vector3(80.0, y + 0.6, 85.05), 0.03, "steel", true)
	CYL(Vector3(80.0, y + 0.6, 85.02), 0.07, 0.03, "black_paint", Vector3(90, 0, 0))
	_noshadow(B(Vector3(79.7, y + 0.97, 85.2), Vector3(80.1, y + 0.975, 85.5), "cloth_red", false))
	CYL(Vector3(80.0, y + 3.05, 85.5), 0.03, 0.9, "iron")
	Props.cone(dress, Vector3(80.0, y + 2.5, 85.5), 0.55, 0.3, "enamel_white")
	_noshadow(CYL(Vector3(80.0, y + 2.34, 85.5), 0.38, 0.03, "bulb_off"))
	_noshadow(Props.cyl(G("H_LAB"), Vector3(80.0, y + 2.33, 85.5), 0.4, 0.035, "bulb_warm"))
	_trolley(Vector3(78.5, y, 85.5))
	Props.chair(dress, Vector3(72.0, y, 83.9), 180.0)
	# nursery: iron crib with bars, a small chair, toy blocks, a frieze above the tiles
	# (T-239: a child's cot against the wall, 2.0 x 1.1 m (NurseryBed): the bars stood round a 3.9 x 2.4 m platform, a cage
	# in the middle of the room; a folded blanket and a small pillow on it)
	B(Vector3(87.05, y + 0.32, 82.35), Vector3(88.95, y + 0.42, 83.35), "steel")
	B(Vector3(87.1, y + 0.42, 82.4), Vector3(88.9, y + 0.56, 83.3), "linen")
	B(Vector3(87.9, y + 0.56, 82.42), Vector3(88.88, y + 0.6, 83.28), "cloth_red")
	B(Vector3(87.14, y + 0.56, 82.55), Vector3(87.5, y + 0.64, 83.15), "linen")
	for e: Array in [[Vector3(87.05, y, 82.35), Vector3(88.95, y, 82.35)], [Vector3(87.05, y, 83.35), Vector3(88.95, y, 83.35)],
			[Vector3(87.05, y, 82.35), Vector3(87.05, y, 83.35)], [Vector3(88.95, y, 82.35), Vector3(88.95, y, 83.35)]]:
		var n: int = int((e[0] as Vector3).distance_to(e[1]) / 0.18)
		for k2: int in n + 1:
			var p: Vector3 = (e[0] as Vector3).lerp(e[1], float(k2) / float(n))
			B(p + Vector3(-0.012, 0, -0.012), p + Vector3(0.012, 1.0, 0.012), "steel")
		B((e[0] as Vector3) + Vector3(-0.02, 0.98, -0.02), (e[1] as Vector3) + Vector3(0.02, 1.03, 0.02), "steel")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 91
	for k3: int in 7:
		var bp: Vector3 = Vector3(92.5 + rng.randf() * 3.0, y, 85.5 + rng.randf() * 1.8)
		Props.obox(dress, bp + Vector3(0, 0.06, 0), Vector3(0.12, 0.12, 0.12), ["red_paint", "shutter_green", "yellow_paint", "linen"][k3 % 4],
			Vector3(0, rng.randf() * 90.0, 0))
	Props.chair(dress, Vector3(97.5, y, 84.0), -30.0)
	var fx: float = 84.3
	while fx < 101.7:
		if fx > 91.9 and fx < 93.9:
			fx += 0.4
			continue
		B(Vector3(fx, y + 1.7, 82.17), Vector3(fx + 0.25, y + 1.85, 82.19), ["red_paint", "shutter_green", "yellow_paint"][int(fx * 4.0) % 3])
		fx += 0.4
	_noshadow(B(Vector3(87.985, y + 1.75, 82.835), Vector3(88.015, y + 3.5, 82.865), "iron"))   # the mobile over the cot
	for mk: int in 4:
		var ma: float = TAU * float(mk) / 4.0
		Props.strut(dress, Vector3(88.0, y + 1.76, 82.85), Vector3(88.0 + cos(ma) * 0.3, y + 1.72, 82.85 + sin(ma) * 0.3), 0.01, "iron", true)
		_noshadow(Props.ball(dress, Vector3(88.0 + cos(ma) * 0.3, y + 1.62, 82.85 + sin(ma) * 0.3), Vector3(0.1, 0.1, 0.1), "linen"))
	# hall: room signs over the doors, benches
	var signs: Array = [[60.0, 88.0, "PRÄPARATE"], [76.0, 88.0, "LABOR · DR. F."], [93.0, 88.0, "KINDERSTATION"],
		[60.0, 92.0, "RESONANZ"], [76.0, 92.0, "AUFNAHME"], [93.0, 92.0, "KÜHLRAUM"]]
	for sg: Array in signs:
		var face: float = float(sg[1]) + (0.17 if float(sg[1]) < 90.0 else -0.17)
		B(Vector3(float(sg[0]) - 0.8, y + 2.55, face - 0.02), Vector3(float(sg[0]) + 0.8, y + 2.85, face + 0.02), "enamel_white")
		_label(str(sg[2]), Vector3(float(sg[0]), y + 2.7, face + (0.03 if float(sg[1]) < 90.0 else -0.03)), 0.0 if float(sg[1]) < 90.0 else 180.0,
			24, Color(0.1, 0.1, 0.1, 0.95))
	for bx: float in [66.0, 86.5]:
		Props.bench(dress, Vector3(bx, y, 91.6), 0.0, 2.2)
	# resonance room: copper coils on the west wall, cables to the pylon
	for cz: float in [93.5, 96.0]:
		B(Vector3(52.2, y, cz - 0.4), Vector3(52.9, y + 0.4, cz + 0.4), "machine_grey")
		for k4: int in 9:
			CYL(Vector3(52.55, y + 0.5 + k4 * 0.18, cz), 0.32, 0.08, "copper")
		_noshadow(CYL(Vector3(52.55, y + 1.3, cz), 0.12, 1.6, "nachtglas_dim"))
		Props.cable(dress, Vector3(52.9, y + 0.2, cz), Vector3(59.5, y + 0.05, 95.0), 0.0, 0.04, 6)
	# intake: typewriter, papers and tags on the board, waiting bench
	B(Vector3(70.2, y + 0.9, 93.1), Vector3(70.9, y + 1.05, 93.6), "black_paint")
	B(Vector3(71.8, y + 0.9, 94.0), Vector3(72.3, y + 0.92, 94.4), "paper")
	for k5: int in 26:
		var px2: float = 77.8 + rng.randf() * 5.4
		var py: float = y + 1.15 + rng.randf() * 1.45
		if absf(px2 - 80.0) < 0.35 and absf(py - (y + 1.4)) < 0.3:
			continue
		Props.obox(dress, Vector3(px2, py, 97.58), Vector3(0.2, 0.26, 0.01), "paper", Vector3(0, 0, rng.randf_range(-8, 8)))
	B(Vector3(77.4, y + 0.95, 97.55), Vector3(83.6, y + 1.0, 97.85), "furniture")
	B(Vector3(77.4, y + 2.8, 97.55), Vector3(83.6, y + 2.85, 97.85), "furniture")
	Props.bench(dress, Vector3(68.38, y, 95.5), 90.0, 2.8)   # (T-239: against the wall, Prop_H_IntakeBench)
	Props.chair(dress, Vector3(71.2, y, 92.4), 0.0)
	# cold store: drawer fronts with handles, refrigeration pipe (a bell can hang from it), sheeted gurneys
	for dz: int in 3:
		for dyy: int in 3:
			var zc: float = 93.6 + dz * 1.33
			var yc: float = y + 0.45 + dyy * 0.8
			B(Vector3(88.5, yc - 0.33, zc - 0.58), Vector3(88.53, yc + 0.33, zc + 0.58), "steel")
			B(Vector3(88.53, yc - 0.03, zc - 0.25), Vector3(88.58, yc + 0.03, zc + 0.25), "brass")
	CYL(Vector3(93.0, y + 3.3, 96.5), 0.09, 17.6, "steel", Vector3(0, 0, 90))
	_noshadow(CYL(Vector3(97.5, y + 3.3, 96.5), 0.11, 6.0, "salt_crystal", Vector3(0, 0, 90)))
	CYL(Vector3(93.0, y + 3.1, 97.0), 0.06, 17.6, "copper", Vector3(0, 0, 90))
	# (T-239: both gurneys in a row along the south wall (Prop_H_Gurney2 / 3); one stood across the middle of the room)
	Props.gurney(dress, Vector3(93.5, y, 97.45), 90.0, true)
	Props.gurney(dress, Vector3(98.9, y, 97.45), 90.0, true)
	B(Vector3(100.9, y, 92.4), Vector3(101.85, y + 2.0, 93.6), "machine_grey")
	# stains
	for st: Array in [[Vector3(80.0, y, 86.4), 1.2], [Vector3(93.6, y, 96.4), 1.6], [Vector3(62.0, y, 90.0), 1.0], [Vector3(55.0, y, 84.7), 1.4]]:
		decal(st[0], Vector3(float(st[1]), 0.8, float(st[1]) * 0.8), Color(0.18, 0.03, 0.02, 0.55), float(st[1]) * 70.0)
	# lights (powered): a pendant per room and three in the hall
	var lamps: Array = [[Vector3(60.0, y + 2.75, 85.0), 8.0], [Vector3(76.0, y + 2.75, 84.6), 8.0], [Vector3(93.0, y + 2.75, 85.2), 8.0],
		[Vector3(57.0, y + 2.75, 90.0), 0.0], [Vector3(76.0, y + 2.75, 90.0), 9.0], [Vector3(95.0, y + 2.75, 90.0), 8.0],
		[Vector3(60.0, y + 2.75, 95.0), 8.0], [Vector3(76.0, y + 2.75, 95.0), 8.0], [Vector3(93.0, y + 2.75, 95.0), 8.0]]
	for lp: Array in lamps:
		pendant("H_LAB", lp[0], y + 3.5, "enamel_white")
		if float(lp[1]) > 0.0:
			power("H_LAB", (lp[0] as Vector3) + Vector3(0, -0.2, 0), float(lp[1]), 1.15, LAB_LAMP, false, {}, 0.3)
	power("H_LAB", Vector3(80.0, y + 2.1, 85.5), 5.0, 1.0, Color(0.95, 0.95, 1.0))
	emergency(Vector3(68.0, y + 2.75, 88.17), 180.0, 0.8, 9.0)
	emergency(Vector3(86.0, y + 2.75, 91.83), 0.0, 0.6, 8.0)


func _trolley(p: Vector3) -> void:
	B(p + Vector3(-0.35, 0.8, -0.25), p + Vector3(0.35, 0.83, 0.25), "steel")
	B(p + Vector3(-0.35, 0.3, -0.25), p + Vector3(0.35, 0.33, 0.25), "steel")
	for c: Vector2 in [Vector2(-0.32, -0.22), Vector2(0.32, -0.22), Vector2(-0.32, 0.22), Vector2(0.32, 0.22)]:
		B(p + Vector3(c.x - 0.015, 0.05, c.y - 0.015), p + Vector3(c.x + 0.015, 0.83, c.y + 0.015), "steel")
	for k: int in 4:
		Props.obox(dress, p + Vector3(-0.2 + k * 0.13, 0.84, 0.0), Vector3(0.02, 0.01, 0.18), "steel", Vector3(0, k * 10.0, 0))
	CYL(p + Vector3(0.22, 0.9, 0.1), 0.05, 0.14, "bottle_amber")


func _bubbles(pos: Vector3, extent: float) -> void:
	var p: GPUParticles3D = GPUParticles3D.new()
	p.name = "Bubbles"
	p.position = pos
	p.amount = 14
	p.lifetime = 2.4
	p.visibility_aabb = AABB(Vector3(-1, -0.5, -1), Vector3(2, 3, 2))
	var pm: ParticleProcessMaterial = ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(extent * 0.5, 0.05, extent * 0.5)
	pm.direction = Vector3(0, 1, 0)
	pm.spread = 5.0
	pm.initial_velocity_min = 0.4
	pm.initial_velocity_max = 0.7
	pm.gravity = Vector3(0, 0.1, 0)
	pm.scale_min = 0.5
	pm.scale_max = 1.2
	p.process_material = pm
	var q: QuadMesh = QuadMesh.new()
	q.size = Vector2(0.05, 0.05)
	q.material = Props._particle_mat(Color(0.8, 0.6, 1.0), Color(0.6, 0.3, 1.0), 2.0, true)
	p.draw_pass_1 = q
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	dress.add_child(p)


func _dress_core() -> void:
	var y: float = CY
	# pillars: iron bands
	for c: Vector2 in [Vector2(23, 105), Vector2(45, 105), Vector2(23, 127), Vector2(45, 127)]:
		for by: float in [y + 0.5, y + 6.0, y + 11.2]:
			B(Vector3(c.x - 1.06, by, c.y - 1.06), Vector3(c.x + 1.06, by + 0.3, c.y + 1.06), "iron")
	# the pit: a black void with glowing cracks inside a riveted rim, railing on top
	_noshadow(B(Vector3(29.35, y + 1.1, 111.35), Vector3(38.65, y + 1.115, 120.65), "black_paint", false))
	for e: Array in [[Vector3(29.0, y, 110.95), Vector3(39.0, y, 110.95)], [Vector3(29.0, y, 121.05), Vector3(39.0, y, 121.05)],
			[Vector3(28.95, y, 111.0), Vector3(28.95, y, 121.0)], [Vector3(39.05, y, 111.0), Vector3(39.05, y, 121.0)]]:
		var n: int = int((e[0] as Vector3).distance_to(e[1]) / 0.5)
		for k2: int in n + 1:
			var rp: Vector3 = (e[0] as Vector3).lerp(e[1], float(k2) / float(n))
			_noshadow(B(rp + Vector3(-0.03, 0.22, -0.03), rp + Vector3(0.03, 0.28, 0.03), "steel"))
			_noshadow(B(rp + Vector3(-0.03, 0.82, -0.03), rp + Vector3(0.03, 0.88, 0.03), "steel"))
		B((e[0] as Vector3) + Vector3(-0.03, 0.4, -0.03), (e[1] as Vector3) + Vector3(0.03, 0.7, 0.03), "yellow_paint")
	for rc: Vector2 in [Vector2(29.2, 111.2), Vector2(38.8, 111.2), Vector2(29.2, 120.8), Vector2(38.8, 120.8), Vector2(34.0, 111.2),
			Vector2(34.0, 120.8), Vector2(29.2, 116.0), Vector2(38.8, 116.0)]:
		B(Vector3(rc.x - 0.04, y + 1.1, rc.y - 0.04), Vector3(rc.x + 0.04, y + 2.05, rc.y + 0.04), "iron")
	for e2: Array in [[Vector3(29.2, y + 2.05, 111.2), Vector3(38.8, y + 2.05, 111.2)], [Vector3(29.2, y + 2.05, 120.8), Vector3(38.8, y + 2.05, 120.8)],
			[Vector3(29.2, y + 2.05, 111.2), Vector3(29.2, y + 2.05, 120.8)], [Vector3(38.8, y + 2.05, 111.2), Vector3(38.8, y + 2.05, 120.8)]]:
		Props.strut(dress, e2[0], e2[1], 0.06, "iron")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 1945
	for k3: int in 14:
		var a3: float = TAU * float(k3) / 14.0 + rng.randf_range(-0.1, 0.1)
		var start: Vector3 = Vector3(34.0 + cos(a3) * 1.0, y + 1.12, 116.0 + sin(a3) * 1.0)
		_vein(start, Vector3(cos(a3), 0, sin(a3)), 3.6, rng, y + 1.12, Rect2(29.4, 111.4, 9.2, 9.2), 0, _amber_vein())
	for k4: int in 6:
		var a4: float = TAU * float(k4) / 6.0 + 0.3
		Props.crystal_cluster(dress, Vector3(34.0 + cos(a4) * 3.0, y + 1.1, 116.0 + sin(a4) * 3.0), 700 + k4, 1.6, "nachtglas_crystal")
	# floor veins: from the pit out across the vault, one leading to the Crucible
	for k5: int in 16:
		var a5: float = TAU * float(k5) / 16.0 + rng.randf_range(-0.12, 0.12)
		var st: Vector3 = Vector3(34.0 + cos(a5) * 5.4, y + 0.004, 116.0 + sin(a5) * 5.4)
		_vein(st, Vector3(cos(a5), 0, sin(a5)), rng.randf_range(3.0, 7.0), rng, y + 0.004, Rect2(19.4, 101.4, 29.2, 29.2), 0,
			_amber_vein() if k5 % 3 == 0 else null)
	_vein(Vector3(39.2, y + 0.004, 118.0), Vector3(1.0, 0, 0.8).normalized(), 7.5, rng, y + 0.004, Rect2(19.4, 101.4, 29.2, 29.2))
	# the heart: a crystal mass in an iron cage, hung on chains (lives under Geometry/Heart)
	var heart: Node3D = geo.get_node("Heart") as Node3D
	var core: Node3D = spinner(heart, "HeartCrystals", Vector3.ZERO, Vector3.UP, 0.18, false)
	Props.crystal_cluster(core, Vector3(0, -1.6, 0), 4471, 3.6, "nachtglas_crystal")
	Props.crystal_cluster(core, Vector3(0, 1.4, 0), 4472, 2.6, "nachtglas_crystal", Vector3.DOWN)
	Props.ball(core, Vector3.ZERO, Vector3(2.2, 3.0, 2.2), "nachtglas_crystal")
	for k6: int in 8:
		var a6: float = TAU * float(k6) / 8.0
		var prev: Vector3 = Vector3(0, 3.0, 0)
		for s: int in 8:
			var t: float = float(s + 1) / 8.0
			var ang: float = PI * t
			var rr: float = sin(ang) * 2.6
			var p6: Vector3 = Vector3(cos(a6) * rr, cos(ang) * 3.0, sin(a6) * rr)
			Props.strut(heart, prev, p6, 0.14, "iron")
			prev = p6
	for ry: float in [-1.5, 0.0, 1.5]:
		var rr2: float = sqrt(maxf(0.0, 1.0 - (ry / 3.0) * (ry / 3.0))) * 2.6
		var prev2: Vector3 = Vector3(rr2, ry, 0)
		for k7: int in 16:
			var a7: float = TAU * float(k7 + 1) / 16.0
			var p7: Vector3 = Vector3(cos(a7) * rr2, ry, sin(a7) * rr2)
			Props.strut(heart, prev2, p7, 0.12, "iron")
			prev2 = p7
	for ch: Vector2 in [Vector2(-1.2, -1.2), Vector2(1.2, -1.2), Vector2(-1.2, 1.2), Vector2(1.2, 1.2)]:
		_noshadow(Props.strut(dress, Vector3(34.0 + ch.x * 0.4, y + 10.0, 116.0 + ch.y * 0.4), Vector3(34.0 + ch.x * 3.0, y + 12.0, 116.0 + ch.y * 3.0), 0.08, "iron"))
	_heart_cracks(core)
	_core_crystals(heart)
	_bake_local(heart, true)
	_bake_local(core, false)
	# crystal formations: wall feet and hanging from the roof
	# (T-239: they grow at the wall feet, at most a body's width into the room: sized 1.2 to 2.4 they leaned up to 1.4 m
	# into the ring the squad runs round the pit, two of them stood free beside the pillars (one filled the view between
	# the south-east pillar and the installers' bench), and nobody collided with any. The two by the pillars are on the
	# west and south walls.)
	var walls: Array = [Vector3(26.5, y, 101.45), Vector3(31.0, y, 101.45), Vector3(38.0, y, 101.45), Vector3(48.55, y, 108.5),
		Vector3(48.55, y, 120.0), Vector3(22.5, y, 130.55), Vector3(40.5, y, 130.55), Vector3(27.5, y, 130.55), Vector3(19.45, y, 128.5),
		Vector3(19.45, y, 116.5), Vector3(19.45, y, 106.0), Vector3(19.45, y, 111.5), Vector3(44.8, y, 130.55)]
	var wi: int = 0
	for wp: Vector3 in walls:
		Props.crystal_cluster(dress, wp, 800 + wi, rng.randf_range(0.8, 1.25), "nachtglas_crystal" if wi % 3 != 1 else "nachtglas_dim")
		# the bright clusters bleed violet into the rock round them (T-062)
		if wi % 3 != 1 and wi % 2 == 0:
			var inward: Vector3 = (Vector3(34.0, y, 116.0) - wp).normalized()
			lamp(wp + inward * 0.8 + Vector3(0, 1.0, 0), Color(0.66, 0.22, 1.0), 0.7, 6.5, 0.12, 0.3, false, 1.3)
		wi += 1
	for cp: Vector3 in [Vector3(27, y + 12, 108), Vector3(41, y + 12, 108), Vector3(27, y + 12, 124), Vector3(41, y + 12, 124),
			Vector3(34, y + 12, 104), Vector3(22, y + 12, 117), Vector3(46, y + 12, 112)]:
		Props.crystal_cluster(dress, cp, 900 + wi, rng.randf_range(1.0, 1.8), "nachtglas_dim", Vector3.DOWN)
		wi += 1
	# the Crucible's setting: a riveted back plate, iron columns, a crystal crown, pipes to the heart
	B(Vector3(48.6, y, 121.4), Vector3(48.85, y + 5.2, 126.6), "machine_grey")
	for bz: float in [121.6, 126.4]:
		B(Vector3(47.9, y, bz - 0.3), Vector3(48.6, y + 4.6, bz + 0.3), "iron")
	B(Vector3(47.8, y + 4.6, 121.2), Vector3(48.7, y + 5.1, 126.8), "iron")
	for rv: int in 9:
		for rh: int in 2:
			var rvp: Vector3 = Vector3(48.58, y + 0.5 + rv * 0.52, 122.4 + rh * 3.2)
			_noshadow(B(rvp - Vector3(0.04, 0.04, 0.04), rvp + Vector3(0.04, 0.04, 0.04), "steel"))
	Props.crystal_cluster(dress, Vector3(48.2, y + 5.1, 124.0), 1001, 1.6, "nachtglas_crystal")
	_core_crystals(dress)
	CYL(Vector3(46.4, y + 7.9, 124.0), 0.14, 7.6, "copper")
	Props.cable(dress, Vector3(46.4, y + 11.6, 124.0), Vector3(36.5, y + 11.0, 117.5), 0.6, 0.09, 10, "copper")
	Props.cable(dress, Vector3(46.0, y + 11.4, 123.6), Vector3(36.0, y + 10.6, 117.0), 1.0, 0.06, 10)
	_noshadow(CYL(Vector3(43.8, y + 0.008, 124.0), 1.3, 0.016, "steel_grate"))
	_noshadow(CYL(Vector3(43.8, y + 0.012, 124.0), 1.0, 0.016, "nachtglas_dim"))
	lamp(Vector3(44.6, y + 1.4, 124.0), Color(1.0, 0.55, 0.25), 0.9, 6.0, 0.25)
	# the Ledger: archive drawers, a lectern with the book, shelves of ledgers
	for dz: int in 10:
		for dy: int in 4:
			B(Vector3(29.1 + dz * 1.0, y + 0.15 + dy * 0.62, 137.47), Vector3(29.95 + dz * 1.0, y + 0.7 + dy * 0.62, 137.5), "machine_green")
			B(Vector3(29.4 + dz * 1.0, y + 0.4 + dy * 0.62, 137.44), Vector3(29.65 + dz * 1.0, y + 0.45 + dy * 0.62, 137.47), "brass")
	# (T-239: the lectern stands in front of the drawers (Prop_I_Lectern), a turned post on a foot under its desk)
	B(Vector3(33.65, y, 136.8), Vector3(34.35, y + 0.08, 137.45), "furniture")
	B(Vector3(33.85, y + 0.08, 136.98), Vector3(34.15, y + 0.95, 137.28), "furniture")
	B(Vector3(33.7, y + 0.95, 136.85), Vector3(34.3, y + 1.0, 137.42), "furniture")
	OB(Vector3(34.0, y + 1.1, 137.1), Vector3(0.9, 0.08, 0.7), "furniture", Vector3(-20, 0, 0))
	OB(Vector3(34.0, y + 1.18, 137.1), Vector3(0.8, 0.06, 0.6), "paper", Vector3(-20, 0, 0))
	for sx: float in [28.17, 39.83]:
		for sy: float in [0.6, 1.3, 2.0, 2.7]:
			B(Vector3(minf(sx, sx + signf(34.0 - sx) * 0.4), y + sy, 132.0), Vector3(maxf(sx, sx + signf(34.0 - sx) * 0.4), y + sy + 0.04, 136.5), "beam")
			B(Vector3(minf(sx, sx + signf(34.0 - sx) * 0.35), y + sy + 0.04, 132.1), Vector3(maxf(sx, sx + signf(34.0 - sx) * 0.35), y + sy + 0.42, 136.4),
				"cloth_red" if sy < 1.5 else "furniture")
	pendant("I_CORE", Vector3(34.0, y + 3.9, 134.5), y + 5.0, "enamel_green")
	power("I_CORE", Vector3(34.0, y + 3.7, 134.5), 9.0, 1.2, INCAND)
	# power: the vault's violet floods come on with the sweep
	power("I_CORE", Vector3(34.0, y + 9.0, 116.0), 30.0, 2.4, Color(0.62, 0.26, 1.0), false, {}, 1.0)
	power("I_CORE", Vector3(44.0, y + 4.0, 124.0), 8.0, 1.2, Color(1.0, 0.6, 0.35))
	_dress_core_installers(y)


## T-226 (the owner: "the pack a punch area in map 2 needs work, more details and a perk machine down there"): the Core
## Vault's working detail round the Crucible and Skyhook's cabinet. The installers' corner on the east wall south of the
## Crucible's setting (CORE_PROPS colliders): the bench with its vice, a gauge and the tool board, the crates of retained
## items, a hose coil; oil drums in the north-east corner, the cable drum by the G ramp door; the resonance instruments:
## four brass gauge stands on the pit rim, cabled up to the cage; the conduit from the F ramp door along the north wall
## past the junction box over the cabinet and on down the east wall to the Crucible's plate; caged lamps on the four
## pillars and over the cabinet (power) and a red emergency lamp at each of the four doors (always on); a jib crane on
## the east wall with its chain and hook over the Crucible's apron; salt crust and puddles at the wall feet; and
## luminous-paint guide lines on the floor from every door round the pit to the Crucible (_dress_core_guides).
func _dress_core_installers(y: float) -> void:
	Props.workbench(dress, Vector3(48.5, y, 128.5), 90.0, 1.8, 0.7)
	B(Vector3(48.7, y + 1.3, 127.7), Vector3(48.84, y + 2.2, 129.3), "planks")
	for tz: float in [127.9, 128.25, 128.6, 128.95, 129.2]:
		Props.strut(dress, Vector3(48.66, y + 1.4, tz), Vector3(48.66, y + 2.05, tz), 0.03, "iron", true)
	B(Vector3(48.55, y + 2.1, 127.8), Vector3(48.7, y + 2.15, 129.2), "iron")
	B(Vector3(48.25, y + 0.95, 127.75), Vector3(48.55, y + 1.2, 128.0), "iron")
	Props.gauge(dress, Vector3(48.6, y + 1.05, 128.8), 90.0, 0.1)
	Props.crate(dress, Vector3(45.5, y, 125.66), 0.66, 2.0, "R-E 7")   # (T-239, Prop_I_CrucibleGap: between the Crucible and the pillar)
	Props.crate(dress, Vector3(45.52, y + 0.66, 125.66), 0.6, -6.0)
	Props.crate(dress, Vector3(48.3, y, 130.15), 0.95, 4.0, "R-E 7")
	Props.crate(dress, Vector3(48.35, y + 0.95, 130.1), 0.6, -12.0, "RETAINED")
	Props.rope_coil(dress, Vector3(47.5, y, 130.55), 0.3)
	Props.oil_drum(dress, Vector3(48.35, y, 105.75), "rust")
	Props.oil_drum(dress, Vector3(48.35, y, 106.55), "machine_grey")
	CYL(Vector3(40.65, y + 0.6, 101.95), 0.6, 0.5, "beam", Vector3(90, 0, 0))
	CYL(Vector3(40.65, y + 0.6, 101.95), 0.46, 0.44, "rubber", Vector3(90, 0, 0))
	# the resonance instruments on the pit rim
	for gp: Vector2 in [Vector2(31.5, 111.2), Vector2(36.5, 111.2), Vector2(31.5, 120.8), Vector2(36.5, 120.8)]:
		var base: Vector3 = Vector3(gp.x, y + 1.1, gp.y)
		for k: int in 3:
			var a: float = TAU * float(k) / 3.0
			Props.strut(dress, base + Vector3(cos(a) * 0.3, 0, sin(a) * 0.3), base + Vector3(0, 1.0, 0), 0.03, "iron", true)
		CYL(base + Vector3(0, 1.05, 0), 0.08, 0.1, "brass")
		Props.gauge(dress, base + Vector3(0, 1.25, 0), 0.0 if gp.y < 116.0 else 180.0, 0.13)
		var toward: Vector3 = (Vector3(gp.x, 0, gp.y) - Vector3(34.0, 0, 116.0)).normalized()
		Props.cable(dress, base + Vector3(0, 1.3, 0), Vector3(34.0, y + 8.0, 116.0) + toward * 2.6, 0.5, 0.025, 8, "rubber")
	# conduit: the north wall from the F ramp door to the east wall (over the G ramp door), the junction box over Skyhook's
	# cabinet, then down the east wall to the Crucible's plate
	Props.pipe(dress, Vector3(22.2, y + 2.8, 101.3), Vector3(48.7, y + 2.8, 101.3), 0.04, "iron")
	Props.pipe(dress, Vector3(48.7, y + 2.8, 101.3), Vector3(48.7, y + 2.8, 121.0), 0.04, "iron")
	Props.pipe(dress, Vector3(48.7, y + 2.8, 121.0), Vector3(48.7, y + 4.8, 121.35), 0.04, "iron")
	Props.fuse_box(dress, Vector3(36.2, y + 2.2, 101.16), 180.0, 0.45, 0.6)
	Props.pipe(dress, Vector3(36.2, y + 2.5, 101.3), Vector3(36.2, y + 2.8, 101.3), 0.03, "iron")
	Props.pipe(dress, Vector3(36.0, y + 2.2, 101.4), Vector3(34.9, y + 2.42, 101.5), 0.03, "iron")
	# caged lamps on the pillars and over the cabinet (power), red lamps at the four doors (always on)
	for bl: Array in [[Vector3(24.02, y + 2.5, 105.0), -90.0], [Vector3(43.98, y + 2.5, 105.0), 90.0], [Vector3(24.02, y + 2.5, 127.0), -90.0],
			[Vector3(43.98, y + 2.5, 127.0), 90.0], [Vector3(34.5, y + 2.75, 101.17), 180.0]]:
		bulkhead("I_CORE", bl[0], float(bl[1]))
		var o: Vector3 = Basis(Vector3.UP, deg_to_rad(float(bl[1]))) * Vector3(0, 0, -0.3)
		power("I_CORE", (bl[0] as Vector3) + o, 10.0, 1.7, INCAND)   # (T-393: 7 m at 1.0)
	emergency(Vector3(23.4, y + 2.7, 101.4), 180.0)
	emergency(Vector3(41.2, y + 2.7, 101.4), 180.0)
	emergency(Vector3(48.6, y + 2.7, 112.3), 90.0)
	emergency(Vector3(31.4, y + 2.7, 130.6), 0.0)
	# the jib crane over the Crucible's apron
	CYL(Vector3(48.45, y + 2.9, 119.3), 0.14, 5.8, "iron")
	Props.strut(dress, Vector3(48.45, y + 5.5, 119.3), Vector3(44.2, y + 5.5, 122.8), 0.16, "iron")
	Props.strut(dress, Vector3(48.45, y + 6.3, 119.3), Vector3(44.4, y + 5.55, 122.65), 0.08, "iron")
	Props.strut(dress, Vector3(44.4, y + 5.45, 122.65), Vector3(44.4, y + 3.4, 122.65), 0.03, "iron", true)
	OB(Vector3(44.4, y + 3.25, 122.65), Vector3(0.14, 0.3, 0.1), "iron")
	Props.strut(dress, Vector3(44.4, y + 3.1, 122.65), Vector3(44.55, y + 2.95, 122.65), 0.04, "iron", true)
	# salt crust at the wall feet, puddles
	# (T-239: the "salt crust" is gone: four bright white 1.8 m discs lying on the dark floor, the kind of piece the owner
	# called floating white discs on Totenhafen)
	Props.puddle(dress, Vector3(26.0, y, 112.0), 1.6, 1.1, 20.0)
	Props.puddle(dress, Vector3(42.0, y, 128.0), 1.4, 1.0, -15.0)
	_dress_core_guides(y)


## T-226: luminous-paint guide lines (the readability pass's Leuchtfarbe, _lumi_line) on the Core's floor from each of the
## four doors, round the pit, to the Crucible's apron.
func _dress_core_guides(y: float) -> void:
	var f: float = y + 0.035
	for seg: Array in [[Vector3(21.5, f, 102.8), Vector3(41.0, f, 109.0)], [Vector3(41.0, f, 109.0), Vector3(42.0, f, 120.5)],
			[Vector3(43.0, f, 103.0), Vector3(42.5, f, 121.4)], [Vector3(47.9, f, 117.0), Vector3(45.2, f, 122.2)],
			[Vector3(34.0, f, 130.4), Vector3(42.0, f, 126.0)], [Vector3(42.0, f, 126.0), Vector3(44.0, f, 123.0)]]:
		_lumi_line(seg[0], seg[1], 0.07)


var _amber: StandardMaterial3D
var _litwin: StandardMaterial3D


## A curtained window with an oil lamp somewhere behind it (Map 1's own: dimmer and warmer than lantern glass).
func _lit_window() -> StandardMaterial3D:
	if _litwin == null:
		_litwin = StandardMaterial3D.new()
		_litwin.albedo_color = Color(0.08, 0.05, 0.03)
		_litwin.roughness = 0.4
		_litwin.emission_enabled = true
		_litwin.emission = Color(1.0, 0.6, 0.3)
		_litwin.emission_energy_multiplier = 1.1
	return _litwin
var _core_mats: Dictionary = {}


## The vault's Nachtglas is Map 1's own deep violet (the shared keys read lavender under the vault's light):
## swaps the shared crystal materials under `root` for it, in the Core only (z > 100, below the depths floor).
func _core_crystals(root: Node3D) -> void:
	if _core_mats.is_empty():
		var c: StandardMaterial3D = StandardMaterial3D.new()
		c.albedo_color = Color(0.22, 0.05, 0.4)
		c.roughness = 0.12
		c.metallic_specular = 1.0
		c.emission_enabled = true
		c.emission = Color(0.62, 0.1, 1.0)
		c.emission_energy_multiplier = 0.42
		var d: StandardMaterial3D = c.duplicate() as StandardMaterial3D
		d.albedo_color = Color(0.06, 0.015, 0.12)
		d.emission = Color(0.5, 0.08, 0.85)
		d.emission_energy_multiplier = 0.25
		_core_mats[Mats.get_mat("nachtglas_crystal")] = c
		_core_mats[Mats.get_mat("nachtglas_dim")] = d
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if mi.material_override == null or not _core_mats.has(mi.material_override):
			continue
		var o: Vector3 = _xform_to_root(mi).origin
		if o.z > 100.5 and o.y < -5.0:
			mi.material_override = _core_mats[mi.material_override]


## Amber cracks running over the heart's crystal mass (they turn with it).
func _heart_cracks(core: Node3D) -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 4473
	var r: Vector3 = Vector3(1.12, 1.52, 1.12)
	for k: int in 16:
		var th: float = rng.randf_range(0.5, 2.6)
		var ph: float = rng.randf_range(0.0, TAU)
		var prev: Vector3 = Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph)) * r - Vector3(0, 0.0, 0)
		for s: int in 5:
			th = clampf(th + rng.randf_range(-0.3, 0.3), 0.3, 2.8)
			ph += rng.randf_range(-0.35, 0.35)
			var p: Vector3 = Vector3(sin(th) * cos(ph), cos(th), sin(th) * sin(ph)) * r
			var mi: MeshInstance3D = Props.strut(core, prev * 1.06, p * 1.06, 0.06, "nachtglas_vein")
			if mi != null:
				mi.material_override = _amber_vein()
				_noshadow(mi)
			prev = p


## The amber of the Nachtglas cracks (Map 1's own material: the shared nachtglas keys stay violet).
func _amber_vein() -> StandardMaterial3D:
	if _amber == null:
		_amber = StandardMaterial3D.new()
		_amber.roughness = 0.6
		_amber.albedo_color = AMBER
		_amber.emission_enabled = true
		_amber.emission = AMBER
		_amber.emission_energy_multiplier = 3.0
	return _amber


## A branching glowing crack across a floor, clipped to a rectangle (x, z).
func _vein(start: Vector3, dir: Vector3, length: float, rng: RandomNumberGenerator, fy: float, clip: Rect2, depth: int = 0,
		mat: Material = null) -> void:
	var p: Vector3 = start
	var d: Vector3 = dir.normalized()
	var left: float = length
	while left > 0.0:
		var step: float = minf(left, rng.randf_range(0.35, 0.9))
		d = (d.rotated(Vector3.UP, rng.randf_range(-0.7, 0.7))).normalized()
		var q: Vector3 = p + d * step
		if not clip.has_point(Vector2(q.x, q.z)):
			return
		var mi: MeshInstance3D = Props.strut(dress, Vector3(p.x, fy, p.z), Vector3(q.x, fy, q.z), 0.035 if depth == 0 else 0.022, "nachtglas_vein")
		if mi != null:
			var bb: Basis = mi.transform.basis
			mi.transform = Transform3D(Basis(bb.x, bb.y, bb.z * 0.25), mi.transform.origin)
			_noshadow(mi)
			if mat != null:
				mi.material_override = mat
		if depth < 1 and rng.randf() < 0.25:
			_vein(q, d.rotated(Vector3.UP, rng.randf_range(-1.0, 1.0)), left * 0.5, rng, fy, clip, depth + 1, mat)
		p = q
		left -= step


func _dress_ramps() -> void:
	# pit props along the three ramps and the H corridor; narrow-gauge rails down the Generator ramp
	var ramps: Array = [[17.5, 22.5, 90.0, 101.0, DY, CY, "I_CORE"], [41.5, 47.5, 82.0, 101.0, DY, CY, "I_CORE"],
		[71.5, 76.5, 98.0, 112.0, DY, CY, "I_CORE"]]
	for r: Array in ramps:
		var x0: float = float(r[0])
		var x1: float = float(r[1])
		var z0: float = float(r[2])
		var z1: float = float(r[3])
		var z: float = z0 + 1.2
		while z < z1 - 0.8:
			var t: float = (z - z0) / (z1 - z0)
			var fy: float = lerpf(float(r[4]), float(r[5]), t)
			for sx: float in [x0 + 0.3, x1 - 0.3]:
				CYL(Vector3(sx, (fy + DY + 3.0) * 0.5, z), 0.14, DY + 3.0 - fy, "pine")
			B(Vector3(x0 + 0.15, DY + 2.7, z - 0.15), Vector3(x1 - 0.15, DY + 3.0, z + 0.15), "pine")
			z += 2.6
		var mid_t: float = 0.5
		var mz: float = lerpf(z0, z1, mid_t)
		var my: float = lerpf(float(r[4]), float(r[5]), mid_t)
		bulkhead("I_CORE", Vector3(x0 + 0.17, my + 2.4, mz), -90.0, "sodium")
		power("I_CORE", Vector3(x0 + 0.8, my + 2.3, mz), 11.0, 2.0)   # (T-393: 9 m at 1.2)
		var tz: float = lerpf(z0, z1, 0.25)
		var ty: float = lerpf(float(r[4]), float(r[5]), 0.25)
		bulkhead("I_CORE", Vector3(x1 - 0.17, ty + 2.2, tz), 90.0, "sodium")
		power("I_CORE", Vector3(x1 - 0.8, ty + 2.1, tz), 10.0, 1.8)   # (T-393: 8 m at 1.0)
		# unpowered: a lantern left halfway down, and the heart's violet climbing the ramp from the vault door
		_hurricane(Vector3(x0 + 0.55, lerpf(float(r[4]), float(r[5]), 0.45) - 0.05, lerpf(z0, z1, 0.45)), 1.3)   # (T-393: 0.9)
		lamp(Vector3((x0 + x1) * 0.5, float(r[5]) + 1.6, z1 - 1.2), Color(0.58, 0.2, 1.0), 0.9, 8.0, 0.1, 0.3, false, 1.4)
		emergency(Vector3(x1 - 0.17, float(r[4]) + 2.4, z0 + 1.0), 90.0, 0.6, 7.0)
	for rx: float in [44.05, 44.95]:
		Props.strut(dress, Vector3(rx, DY + 0.06, 82.2), Vector3(rx, CY + 0.06, 100.8), 0.06, "rust")
	var sz: float = 82.6
	while sz < 100.6:
		var sy: float = lerpf(DY, CY, (sz - 82.0) / 19.0)
		OB(Vector3(44.5, sy + 0.02, sz), Vector3(1.4, 0.08, 0.2), "beam", Vector3(rad_to_deg(atan2(6.0, 19.0)), 0, 0))
		sz += 0.8
	var cx: float = 50.5
	while cx < 71.0:
		for cz: float in [112.3, 117.7]:
			CYL(Vector3(cx, CY + 1.75, cz), 0.14, 3.5, "pine")
		B(Vector3(cx - 0.15, CY + 3.2, 112.15), Vector3(cx + 0.15, CY + 3.5, 117.85), "pine")
		cx += 3.0
	bulkhead("I_CORE", Vector3(60.0, CY + 2.6, 112.17), 180.0, "sodium")
	power("I_CORE", Vector3(60.0, CY + 2.4, 113.0), 10.0, 1.9)   # (T-393: 9 m at 1.1, alone in 27 m of drift)
	emergency(Vector3(66.0, CY + 2.6, 117.83), 0.0, 0.6, 7.0)

# ================================================================== the detail pass over the thin places
## The owner's "improve Kaltenbrunn, add more details" (2026-12-22): the wall faces, ceilings and solid tops that the
## survey frames showed bare: the yard's walls and houses, the rail yard, the Administration's upper floor, the
## barracks and mess, the lift house and its bay, the stair shaft, the ramps. Everything here is drawing only: on a
## wall (0.3 m deep at most), overhead, on a solid top or a thin mark on the floor, clear of the windows, doors,
## wall-buys, perks, ammo boxes, bells and quest parts. No collider, no light, no change to a walk mesh.

const DETAIL_INK: Color = Color(0.1, 0.1, 0.12, 0.95)
const DETAIL_CREAM: Color = Color(0.93, 0.9, 0.8, 0.95)
const DETAIL_STENCIL: Color = Color(0.85, 0.82, 0.72, 0.85)


func _dress_detail() -> void:
	var before: Dictionary = {}
	var have: Dictionary = {}
	for holder: Node in [geo, dress]:
		for n: Node in holder.find_children("*", "MeshInstance3D", true, false):
			before[n] = true
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh is PrimitiveMesh and mi.material_override != null:
				have[_batch_key(mi, mi.cast_shadow)] = true
	_detail_yard_walls()
	_detail_yard_houses()
	_detail_railyard()
	_detail_admin_upper()
	_detail_barracks()
	_detail_mess()
	_detail_lift()
	_detail_stairs()
	_detail_ramps()
	# The static merge makes one draw call per material, shadow setting and 22 m cell. Where a new piece's material is
	# already drawn in its cell with the other shadow setting, it takes that setting; where the material is new to the
	# cell but a look-alike (DETAIL_KIN) is drawn there, it takes the look-alike. Either way it costs no draw call.
	var joined: int = 0
	var fresh: int = 0
	var count: int = 0
	for n2: Node in dress.find_children("*", "MeshInstance3D", true, false):
		var mi2: MeshInstance3D = n2 as MeshInstance3D
		if before.has(n2) or not (mi2.mesh is PrimitiveMesh) or mi2.material_override == null:
			continue
		count += 1
		var on: int = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		var other: int = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF if mi2.cast_shadow == on else on
		if have.has(_batch_key(mi2, mi2.cast_shadow)):
			continue
		if have.has(_batch_key(mi2, other)):
			mi2.cast_shadow = other as GeometryInstance3D.ShadowCastingSetting
			joined += 1
			continue
		var key: String = str(Mats._cache.find_key(mi2.material_override))
		var done: bool = false
		for kin: Array in DETAIL_KIN:
			if not kin.has(key):
				continue
			for alt: String in kin:
				var am: Material = Mats.get_mat(alt)
				for sh: int in [mi2.cast_shadow, other]:
					if not done and alt != key and have.has(_batch_key(mi2, sh, am)):
						mi2.material_override = am
						mi2.cast_shadow = sh as GeometryInstance3D.ShadowCastingSetting
						done = true
		if done:
			joined += 1
		else:
			have[_batch_key(mi2, mi2.cast_shadow)] = true
			fresh += 1
	print("  detail pass: %d pieces, %d joined a batch already drawn, %d new batches" % [count, joined, fresh])


## Materials that read alike at a prop's size: a detail piece whose own material is not drawn in its cell takes one of
## its kin that is.
const DETAIL_KIN: Array = [
	["black_paint", "frame_black", "bakelite", "rubber"],
	["enamel_white", "enamel_plate", "limewash"],
	["walnut", "frame_walnut", "furniture", "board_wood", "wainscot", "beam"],
	["pine", "planks"],
	["paper", "paper_old"],
	["sandbag", "rope", "straw_floor", "cardboard"],
	["tin", "zinc", "steel", "lead", "machine_grey"],
	["brass", "brass_plate", "gilt", "frame_gold"],
	["feldgrau", "olive_drab", "tarp", "helmet"],
	["cloth_cream", "linen"],
	["red_paint", "wood_red", "cloth_red"],
	["cloth_green", "felt_green", "shutter_green", "enamel_green"],
]


## The static merge's batch key for a mesh (see merge_static_meshes) with the shadow setting `shadow` (and, when
## given, the material `mat` in place of its own).
func _batch_key(mi: MeshInstance3D, shadow: int, mat: Material = null) -> String:
	var c: Vector3 = _xform_to_root(mi).origin
	var cell: Vector3i = Vector3i(floori(c.x / 22.0), floori((c.y + 3.0) / 9.0), floori(c.z / 22.0))
	if absf(c.x - 30.0) > 120.0 or absf(c.z - 40.0) > 120.0:
		cell = Vector3i(9999, 0, 0)
	return "%d|%d|%s" % [(mat if mat != null else mi.material_override).get_instance_id(), shadow, cell]


## A wall frame: its origin on the wall's face (and on the floor the heights are measured from), local -Z into the room
## (the props' yaw convention: a wall on the room's south side 0, north 180, east 90, west -90). The helpers below take
## the WORLD coordinate along the wall (x or z), a height over the frame's floor and a depth out of the wall.
func _wall(p: Vector3, yaw: float, n: String = "Detail") -> Node3D:
	return Props.group(dress, n, p, yaw)


func _u(g: Node3D, a: float) -> float:
	var c: float = cos(g.rotation.y)
	var s: float = sin(g.rotation.y)
	if absf(c) > 0.5:   # the wall runs along X (local +X is the world's (cos, 0, -sin))
		return (a - g.position.x) * signf(c)
	return (g.position.z - a) * signf(s)


func _wp(g: Node3D, a: float, y: float, d: float) -> Vector3:
	return Vector3(_u(g, a), y, -d)


func _wb(g: Node3D, a0: float, y0: float, a1: float, y1: float, d0: float, d1: float, key: String, shadow: bool = true) -> MeshInstance3D:
	var u0: float = _u(g, a0)
	var u1: float = _u(g, a1)
	return Props.block(g, Vector3(minf(u0, u1), y0, -d1), Vector3(maxf(u0, u1), y1, -d0), key, shadow)


func _wl(g: Node3D, text: String, a: float, y: float, d: float, px: int, color: Color = DETAIL_INK) -> void:
	_label(text, g.transform * _wp(g, a, y, d), rad_to_deg(g.rotation.y) + 180.0, px, color)


## An enamel plate (a black edge, a face) with its text.
func _plate(g: Node3D, a: float, y: float, w: float, h: float, text: String, px: int, face: String = "enamel_white", ink: Color = DETAIL_INK) -> void:
	_wb(g, a - w * 0.5 - 0.015, y - h * 0.5 - 0.015, a + w * 0.5 + 0.015, y + h * 0.5 + 0.015, 0.0, 0.012, "black_paint", false)
	_wb(g, a - w * 0.5, y - h * 0.5, a + w * 0.5, y + h * 0.5, 0.012, 0.02, face, false)
	if text != "":
		_wl(g, text, a, y, 0.026, px, ink)


## A brick pier on a wall: a wider foot, a weathered cap, snow on the cap out of doors.
func _pier(g: Node3D, a: float, h: float, snow: bool = true, w: float = 0.5, d: float = 0.12) -> void:
	_wb(g, a - w * 0.5, 0.0, a + w * 0.5, h - 0.08, 0.0, d, "brick")
	_wb(g, a - w * 0.5 - 0.04, 0.0, a + w * 0.5 + 0.04, 0.5, 0.0, d + 0.04, "brick")
	_wb(g, a - w * 0.5 - 0.03, h - 0.08, a + w * 0.5 + 0.03, h, 0.0, d + 0.03, "concrete")
	if snow:
		_noshadow(_wb(g, a - w * 0.5 - 0.02, h, a + w * 0.5 + 0.02, h + 0.04, 0.0, d + 0.02, "snow", false))


## A pipe along a wall, a clip every `step`.
func _wall_pipe(g: Node3D, a0: float, a1: float, y: float, d: float, r: float, key: String, step: float = 1.8) -> void:
	Props.pipe(g, _wp(g, a0, y, d), _wp(g, a1, y, d), r, key)
	var a: float = minf(a0, a1) + 0.35
	while a < maxf(a0, a1) - 0.1:
		_wb(g, a - 0.025, y - r - 0.02, a + 0.025, y + r + 0.02, 0.0, d + r + 0.012, "iron")
		a += step


## Two wires along a wall's head on white pots, a bracket at each station.
func _wall_wires(g: Node3D, stations: Array, y: float, sag: float = 0.14) -> void:
	for k: int in stations.size():
		var a: float = float(stations[k])
		_wb(g, a - 0.03, y - 0.17, a + 0.03, y - 0.11, 0.0, 0.32, "iron")
		for wd: float in [0.14, 0.26]:
			Props.cyl(g, _wp(g, a, y - 0.06, wd), 0.03, 0.1, "enamel_white")
			if k > 0:
				Props.cable(g, _wp(g, float(stations[k - 1]), y, wd), _wp(g, a, y, wd), sag, 0.008, 10, "rubber")


## A row of icicles under an edge (world points).
func _icicles(a: Vector3, b: Vector3, rng: RandomNumberGenerator, max_len: float = 0.3, density: float = 0.6) -> void:
	var n: float = a.distance_to(b)
	var t: float = 0.1
	while t < n - 0.05:
		if rng.randf() < density:
			var len_i: float = rng.randf_range(0.08, max_len)
			_noshadow(Props._mesh(dress, Props.unit_tip(), a.lerp(b, t / n) - Vector3(0, len_i * 0.5, 0),
				Vector3(rng.randf_range(0.03, 0.06), len_i, rng.randf_range(0.03, 0.06)), "frosted", Vector3(180, 0, 0)))
		t += rng.randf_range(0.18, 0.5)


## A notice board: pinned sheets under a header rail.
func _notice_board(g: Node3D, a: float, y: float, w: float, h: float, seed_v: int) -> void:
	_wb(g, a - w * 0.5, y - h * 0.5, a + w * 0.5, y + h * 0.5, 0.0, 0.03, "board_wood")
	_wb(g, a - w * 0.5 - 0.04, y + h * 0.5, a + w * 0.5 + 0.04, y + h * 0.5 + 0.05, 0.0, 0.05, "beam")
	_wb(g, a - w * 0.5 - 0.04, y - h * 0.5 - 0.04, a + w * 0.5 + 0.04, y - h * 0.5, 0.0, 0.045, "beam")
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = seed_v
	var x: float = a - w * 0.5 + 0.06
	while x < a + w * 0.5 - 0.22:
		var sw: float = rng.randf_range(0.16, 0.3)
		var sh: float = rng.randf_range(0.2, minf(0.42, h - 0.12))
		if x + sw > a + w * 0.5 - 0.04:
			break
		var cy: float = y + rng.randf_range(-1.0, 1.0) * (h - sh - 0.08) * 0.5
		_noshadow(Props.obox(g, _wp(g, x + sw * 0.5, cy, 0.034), Vector3(sw, sh, 0.004), "paper" if rng.randf() < 0.6 else "paper_old",
			Vector3(0, 0, rng.randf_range(-4, 4))))
		x += sw + rng.randf_range(0.03, 0.08)


## A wall clock, stopped at ten to eleven like the wash house's (`d`: how far its back stands off the wall).
func _wall_clock(g: Node3D, a: float, y: float, r: float = 0.2, d: float = 0.0) -> void:
	Props.cyl(g, _wp(g, a, y, d + 0.03), r + 0.03, 0.06, "brass", Vector3(90, 0, 0))
	_noshadow(Props.cyl(g, _wp(g, a, y, d + 0.065), r, 0.012, "gauge_face", Vector3(90, 0, 0)))
	for hand: Array in [[-35.0, r * 0.55, 0.014], [-60.0, r * 0.82, 0.01]]:
		var ph: float = deg_to_rad(float(hand[0]))
		var ln: float = float(hand[1])
		_noshadow(Props.obox(g, _wp(g, a, y, d + 0.076) + Vector3(-sin(ph), cos(ph), 0) * ln * 0.5, Vector3(float(hand[2]), ln, 0.006), "black_paint",
			Vector3(0, 0, float(hand[0]))))
	_noshadow(Props.cyl(g, _wp(g, a, y, d + 0.08), 0.015, 0.012, "brass", Vector3(90, 0, 0)))


## A shelf on iron brackets, its top at `y`.
func _wall_shelf(g: Node3D, a0: float, a1: float, y: float, depth: float = 0.24, key: String = "planks") -> void:
	_wb(g, a0, y - 0.03, a1, y, 0.0, depth, key)
	var lo: float = minf(a0, a1)
	var hi: float = maxf(a0, a1)
	var n: int = maxi(2, int((hi - lo) / 1.1) + 1)
	for k: int in n:
		var a: float = lerpf(lo + 0.12, hi - 0.12, float(k) / float(n - 1))
		Props.strut(g, _wp(g, a, y - 0.24, 0.02), _wp(g, a, y - 0.03, depth - 0.03), 0.02, "iron")


## A hook rail with a thing on each hook: "coat", "cap", "helmet", "towel", "satchel" or "" (an empty hook).
func _hook_rail(g: Node3D, a0: float, a1: float, y: float, rng: RandomNumberGenerator, kinds: Array, cloths: Array) -> void:
	_wb(g, a0, y - 0.04, a1, y + 0.04, 0.0, 0.03, "beam")
	var a: float = minf(a0, a1) + 0.16
	while a < maxf(a0, a1) - 0.1:
		Props.strut(g, _wp(g, a, y, 0.03), _wp(g, a, y + 0.02, 0.1), 0.014, "iron", true)
		var kind: String = str(kinds[rng.randi() % kinds.size()])
		var key: String = str(cloths[rng.randi() % cloths.size()])
		match kind:
			"coat":
				Props.obox(g, _wp(g, a, y - 0.4, 0.11), Vector3(0.34, 0.78, 0.11), key, Vector3(0, 0, rng.randf_range(-3, 3)))
				Props.obox(g, _wp(g, a, y - 0.03, 0.11), Vector3(0.2, 0.1, 0.12), key)
			"cap":
				_noshadow(Props.ball(g, _wp(g, a, y - 0.07, 0.12), Vector3(0.24, 0.12, 0.22), key))
				_noshadow(Props.obox(g, _wp(g, a, y - 0.12, 0.2), Vector3(0.2, 0.015, 0.1), "black_paint", Vector3(-20, 0, 0)))
			"helmet":
				_noshadow(Props.ball(g, _wp(g, a, y - 0.14, 0.14), Vector3(0.27, 0.17, 0.25), "helmet"))
				Props.strut(g, _wp(g, a, y, 0.1), _wp(g, a, y - 0.08, 0.14), 0.012, "leather")
			"towel":
				Props.obox(g, _wp(g, a, y - 0.3, 0.08), Vector3(0.22, 0.6, 0.03), "linen", Vector3(0, 0, rng.randf_range(-2, 2)))
			"satchel":
				Props.strut(g, _wp(g, a, y, 0.08), _wp(g, a, y - 0.42, 0.11), 0.014, "leather")
				Props.obox(g, _wp(g, a, y - 0.55, 0.11), Vector3(0.3, 0.26, 0.1), "leather", Vector3(0, 0, rng.randf_range(-4, 4)))
		a += 0.4 if kind == "coat" else 0.32


## A bucket on its hook (the hook at `y`).
func _bucket(g: Node3D, a: float, y: float, key: String = "red_paint") -> void:
	Props.strut(g, _wp(g, a, y, 0.0), _wp(g, a, y, 0.16), 0.014, "iron", true)
	Props.cyl(g, _wp(g, a, y - 0.25, 0.16), 0.12, 0.26, key)
	_noshadow(Props.cyl(g, _wp(g, a, y - 0.115, 0.16), 0.128, 0.02, "iron"))
	Props.cable(g, _wp(g, a - 0.11, y - 0.12, 0.16), _wp(g, a + 0.11, y - 0.12, 0.16), -0.11, 0.006, 5, "iron")


## A wall telephone: the box, the mouthpiece, the receiver on its hook, the crank, its conduit to `top`.
func _wall_phone(g: Node3D, a: float, y: float, top: float) -> void:
	_wb(g, a - 0.15, y - 0.22, a + 0.15, y + 0.22, 0.0, 0.14, "walnut")
	_wb(g, a - 0.17, y + 0.22, a + 0.17, y + 0.25, 0.0, 0.16, "walnut")
	_noshadow(Props.cone(g, _wp(g, a, y + 0.06, 0.2), 0.05, 0.12, "bakelite", Vector3(90, 0, 0)))
	_noshadow(Props.cyl(g, _wp(g, a + 0.2, y - 0.02, 0.07), 0.028, 0.2, "bakelite"))
	_noshadow(Props.cyl(g, _wp(g, a + 0.2, y + 0.09, 0.07), 0.042, 0.03, "bakelite"))
	Props.strut(g, _wp(g, a + 0.15, y + 0.03, 0.07), _wp(g, a + 0.2, y + 0.03, 0.07), 0.014, "brass")
	Props.strut(g, _wp(g, a - 0.15, y - 0.05, 0.07), _wp(g, a - 0.21, y - 0.05, 0.07), 0.014, "iron")
	Props.strut(g, _wp(g, a - 0.21, y - 0.05, 0.07), _wp(g, a - 0.21, y - 0.12, 0.07), 0.014, "iron")
	Props.cable(g, _wp(g, a + 0.2, y - 0.12, 0.07), _wp(g, a + 0.05, y - 0.22, 0.07), 0.14, 0.006, 6, "black_paint")
	Props.pipe(g, _wp(g, a, y + 0.25, 0.04), _wp(g, a, top, 0.04), 0.014, "iron")


# ---------------------------------------------------------------- the yard's walls

func _detail_yard_walls() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5691
	# ---- the east wall (the rail yard behind it): piers, the steam main from the winding house on its clips with an
	# expansion loop over the night shift's drums, a hydrant and its hose, the fire point south of the door, two wires
	var ge: Node3D = _wall(Vector3(39.85, 0, 0), 90.0, "DetailYardE")
	var piers_e: Array = [2.2, 9.9, 15.4, 21.4, 30.3]
	for pz: float in piers_e:
		_pier(ge, pz, 3.6)
	_wall_wires(ge, piers_e, 3.83)
	var my: float = 2.75
	Props.pipe(dress, Vector3(38.0, my, 9.0), Vector3(39.65, my, 9.0), 0.07, "zinc")   # over the lane, clear of every head
	for fx: float in [38.03, 39.6]:
		CYL(Vector3(fx, my, 9.0), 0.11, 0.04, "iron", Vector3(0, 0, 90))
	_wall_pipe(ge, 9.0, 12.4, my, 0.2, 0.07, "zinc")
	Props.pipe(ge, _wp(ge, 12.4, my, 0.2), _wp(ge, 12.4, my + 0.5, 0.2), 0.07, "zinc")
	Props.pipe(ge, _wp(ge, 12.4, my + 0.5, 0.2), _wp(ge, 13.4, my + 0.5, 0.2), 0.07, "zinc")
	Props.pipe(ge, _wp(ge, 13.4, my + 0.5, 0.2), _wp(ge, 13.4, my, 0.2), 0.07, "zinc")
	_wall_pipe(ge, 13.4, 22.9, my, 0.2, 0.07, "zinc")
	Props.pipe(ge, _wp(ge, 22.9, my, 0.2), _wp(ge, 22.9, my, 0.0), 0.07, "zinc")   # through the wall, to the water crane
	_wb(ge, 22.74, my - 0.16, 23.06, my + 0.16, 0.0, 0.03, "iron")
	# the hydrant: a red standpipe off the main, its wheel at hand height, the outlet, the hose coiled on its saddle
	Props.pipe(ge, _wp(ge, 17.2, my, 0.2), _wp(ge, 17.2, 0.95, 0.2), 0.045, "red_paint")
	for cy: float in [1.75, 2.3]:
		_wb(ge, 17.14, cy, 17.26, cy + 0.04, 0.0, 0.26, "iron")
	Props.valve_wheel(ge, _wp(ge, 17.2, 1.3, 0.27), 0.0, 0.1)
	Props.cyl(ge, _wp(ge, 17.2, 0.98, 0.27), 0.05, 0.14, "brass", Vector3(90, 0, 0))
	Props.cyl(ge, _wp(ge, 16.45, 1.45, 0.09), 0.3, 0.14, "sandbag", Vector3(90, 0, 0))
	_noshadow(Props.cyl(ge, _wp(ge, 16.45, 1.45, 0.165), 0.14, 0.02, "iron", Vector3(90, 0, 0)))
	_wb(ge, 16.4, 1.72, 16.5, 1.78, 0.0, 0.2, "iron")
	Props.cyl(ge, _wp(ge, 16.45, 1.05, 0.12), 0.035, 0.22, "brass")
	# the fire point: a red board, two buckets, an axe, the long hook on its pegs over them
	_wb(ge, 27.25, 0.95, 28.95, 2.15, 0.0, 0.02, "black_paint", false)
	_wb(ge, 27.28, 0.98, 28.92, 2.12, 0.02, 0.03, "red_paint", false)
	_plate(ge, 28.1, 2.0, 1.0, 0.14, "FEUERLÖSCHGERÄT", 18)
	for bz: float in [27.6, 28.05]:
		_bucket(ge, bz, 1.72)
	Props.strut(ge, _wp(ge, 28.45, 1.1, 0.06), _wp(ge, 28.72, 1.85, 0.06), 0.035, "pine", true)
	Props.obox(ge, _wp(ge, 28.7, 1.82, 0.06), Vector3(0.26, 0.1, 0.03), "steel", Vector3(0, 0, 20))
	Props.strut(ge, _wp(ge, 26.9, 2.38, 0.1), _wp(ge, 29.5, 2.38, 0.1), 0.035, "pine", true)
	Props.obox(ge, _wp(ge, 29.56, 2.34, 0.1), Vector3(0.05, 0.16, 0.03), "steel", Vector3(0, 0, 25))
	for pg: float in [27.3, 29.1]:
		_wb(ge, pg - 0.025, 2.3, pg + 0.025, 2.34, 0.0, 0.15, "iron")
	# ---- the north wall, either side of the gate: piers, the tool rack in the gatehouse lane, the notices by the gate,
	# a ladder on its hooks behind the winding house, icicles under the coping
	var gn: Node3D = _wall(Vector3(0, 0, 0.15), 180.0, "DetailYardN")
	for px: float in [1.4, 5.6, 10.4, 14.6, 25.6, 29.6, 34.0, 39.2]:
		_pier(gn, px, 3.6)
	_wb(gn, 2.2, 2.0, 5.0, 2.08, 0.0, 0.04, "beam")
	var tools: Array = ["shovel", "pick", "shovel", "sledge", "pick"]
	for k: int in tools.size():
		var tx: float = 2.6 + k * 0.5
		var lean: float = rng.randf_range(-0.03, 0.03)
		for pg2: float in [-0.05, 0.05]:
			_wb(gn, tx + pg2 - 0.012, 1.93, tx + pg2 + 0.012, 1.96, 0.04, 0.14, "iron")
		match str(tools[k]):
			"shovel":
				Props.strut(gn, _wp(gn, tx, 1.98, 0.09), _wp(gn, tx + lean, 0.98, 0.09), 0.03, "pine", true)
				Props.obox(gn, _wp(gn, tx, 2.0, 0.09), Vector3(0.14, 0.035, 0.035), "pine")
				Props.obox(gn, _wp(gn, tx + lean, 0.82, 0.09), Vector3(0.24, 0.34, 0.02), "steel")
			"pick":
				Props.strut(gn, _wp(gn, tx, 1.99, 0.09), _wp(gn, tx + lean, 1.08, 0.09), 0.035, "pine", true)
				Props.obox(gn, _wp(gn, tx, 2.0, 0.09), Vector3(0.44, 0.045, 0.045), "iron", Vector3(0, 0, 4))
			"sledge":
				Props.strut(gn, _wp(gn, tx, 1.99, 0.09), _wp(gn, tx + lean, 1.15, 0.09), 0.035, "pine", true)
				Props.obox(gn, _wp(gn, tx, 2.02, 0.09), Vector3(0.2, 0.09, 0.09), "iron")
	_notice_board(gn, 24.3, 1.6, 1.2, 0.9, 77)
	_plate(gn, 24.3, 2.24, 0.95, 0.13, "BEKANNTMACHUNGEN", 18)
	_plate(gn, 23.0, 1.75, 0.6, 0.3, "ANMELDUNG\nBEI DER WACHE", 14)
	Props.ladder_stowed(gn, _wp(gn, 37.0, 1.95, 0.0), 0.0, 3.4, "pine")
	_icicles(Vector3(0.4, 4.0, 0.25), Vector3(16.4, 4.0, 0.25), rng, 0.3, 0.45)
	_icicles(Vector3(23.6, 4.0, 0.25), Vector3(39.6, 4.0, 0.25), rng, 0.3, 0.45)
	# ---- the hut's yard face east of the wash house: the gutter under its eaves with its icicles and downpipe, skis on
	# their rail, a ladder over the pit props, a sledge on its hook
	var gs: Node3D = _wall(Vector3(0, 0, 31.85), 0.0, "DetailYardS")
	Props.pipe(dress, Vector3(16.5, 4.2, 31.42), Vector3(39.75, 4.2, 31.42), 0.07, "zinc")
	var gx: float = 17.5
	while gx < 39.5:
		Props.strut(dress, Vector3(gx, 4.32, 31.52), Vector3(gx, 4.13, 31.4), 0.02, "iron")
		gx += 2.2
	Props.pipe(dress, Vector3(39.6, 4.16, 31.42), Vector3(39.6, 3.8, 31.74), 0.05, "zinc")
	Props.pipe(dress, Vector3(39.6, 3.8, 31.74), Vector3(39.6, 0.35, 31.74), 0.05, "zinc")
	Props.pipe(dress, Vector3(39.6, 0.35, 31.74), Vector3(39.6, 0.16, 31.5), 0.05, "zinc")
	for cy2: float in [1.2, 2.7]:
		_wb(gs, 39.53, cy2, 39.67, cy2 + 0.04, 0.0, 0.17, "iron")
	_noshadow(Props.ball(dress, Vector3(39.55, 0.014, 31.3), Vector3(0.9, 0.014, 0.7), "puddle"))
	_noshadow(Props.ball(dress, Vector3(39.58, 0.02, 31.4), Vector3(0.4, 0.07, 0.32), "frosted"))
	_icicles(Vector3(16.6, 4.12, 31.4), Vector3(39.3, 4.12, 31.4), rng, 0.34, 0.8)
	_wb(gs, 16.95, 1.5, 17.85, 1.56, 0.0, 0.03, "beam")
	for sk: Array in [[17.1, "pine", 1.95], [17.22, "pine", 1.95], [17.5, "wood_red", 1.8], [17.62, "wood_red", 1.8]]:
		var sx: float = float(sk[0])
		var sl: float = float(sk[2])
		_wb(gs, sx - 0.04, 0.02, sx + 0.04, sl - 0.2, 0.05, 0.07, str(sk[1]))
		Props.obox(gs, _wp(gs, sx, sl - 0.1, 0.1), Vector3(0.08, 0.24, 0.02), str(sk[1]), Vector3(-22, 0, 0))
		_wb(gs, sx - 0.05, 0.95, sx + 0.05, 0.98, 0.07, 0.09, "leather", false)
	for pl: float in [17.33, 17.4, 17.74, 17.8]:
		Props.strut(gs, _wp(gs, pl, 0.03, 0.07), _wp(gs, pl + 0.01, 1.4, 0.05), 0.016, "pine", true)
		_noshadow(Props.cyl(gs, _wp(gs, pl, 0.14, 0.07), 0.05, 0.01, "leather", Vector3(90, 0, 0)))
	Props.ladder_stowed(gs, _wp(gs, 24.4, 2.55, 0.0), 0.0, 4.0, "pine")
	var sc: float = 33.45
	_wb(gs, sc - 0.03, 2.0, sc + 0.03, 2.05, 0.0, 0.27, "iron")
	for side: float in [-0.17, 0.17]:
		_wb(gs, sc + side - 0.02, 0.9, sc + side + 0.02, 2.0, 0.22, 0.26, "pine")
		_noshadow(_wb(gs, sc + side - 0.022, 0.9, sc + side + 0.022, 2.0, 0.26, 0.268, "iron", false))
		Props.obox(gs, _wp(gs, sc + side, 2.07, 0.19), Vector3(0.04, 0.22, 0.04), "pine", Vector3(35, 0, 0))
		for uy: float in [1.15, 1.75]:
			_wb(gs, sc + side - 0.02, uy, sc + side + 0.02, uy + 0.04, 0.06, 0.22, "pine")
	for slat: float in [-0.13, 0.0, 0.13]:
		_wb(gs, sc + slat - 0.05, 1.05, sc + slat + 0.05, 1.9, 0.04, 0.06, "pine")
	# ---- the Administration's lane: piers, the works railway's timetable in its frame by the door, the letter box
	var ga: Node3D = _wall(Vector3(0.15, 0, 0), -90.0, "DetailYardW")
	for pz3: Array in [[5.9, 3.6], [9.3, 3.6], [14.8, 3.0], [27.0, 3.6], [31.2, 3.6]]:
		_pier(ga, float(pz3[0]), float(pz3[1]), float(pz3[1]) > 3.2)
	_wb(ga, 27.9, 1.1, 28.7, 2.1, 0.0, 0.03, "frame_black")
	_noshadow(_wb(ga, 27.95, 1.15, 28.65, 2.05, 0.03, 0.035, "paper", false))
	_noshadow(_wb(ga, 28.0, 1.95, 28.6, 2.02, 0.035, 0.037, "black_paint", false))
	for row: int in 9:
		_noshadow(_wb(ga, 28.0, 1.2 + row * 0.08, 28.6 - (row % 3) * 0.07, 1.212 + row * 0.08, 0.035, 0.037, "black_paint", false))
	_wl(ga, "FAHRPLAN  ·  WERKSBAHN", 28.3, 2.22, 0.02, 14, DETAIL_INK)   # ink: the stencil cream was lost on the stucco
	_wb(ga, 29.22, 1.2, 29.58, 1.62, 0.0, 0.14, "black_paint")
	_wb(ga, 29.2, 1.62, 29.6, 1.65, 0.0, 0.17, "black_paint")
	_noshadow(_wb(ga, 29.27, 1.5, 29.53, 1.53, 0.14, 0.145, "brass", false))


# ---------------------------------------------------------------- the yard's houses

func _detail_yard_houses() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5692
	# ---- the hoist house's west face: the air main up to the deck with its wheel and gauge, the notice by the
	# ladder, a junction box and its conduit; icicles under the cornice on three sides (none over the ladder)
	var gh: Node3D = _wall(Vector3(15.0, 0, 0), 90.0, "DetailHoistW")
	Props.pipe(gh, _wp(gh, 11.3, 0.98, 0.14), _wp(gh, 11.3, 5.55, 0.14), 0.05, "machine_grey")
	for cy: float in [1.95, 3.3, 4.7]:
		_wb(gh, 11.22, cy, 11.38, cy + 0.04, 0.0, 0.2, "iron")
	Props.valve_wheel(gh, _wp(gh, 11.3, 1.45, 0.22), 0.0, 0.09)
	Props.gauge(gh, _wp(gh, 11.62, 1.75, 0.0), 0.0, 0.08)
	Props.strut(gh, _wp(gh, 11.3, 1.75, 0.14), _wp(gh, 11.56, 1.75, 0.05), 0.02, "copper", true)
	_plate(gh, 14.05, 1.7, 0.54, 0.4, "BETRETEN DES\nFÖRDERTURMS\nVERBOTEN", 13)
	Props.fuse_box(gh, _wp(gh, 18.75, 1.6, 0.0), 0.0, 0.5, 0.7)
	Props.pipe(gh, _wp(gh, 18.85, 1.98, 0.05), _wp(gh, 18.85, 5.55, 0.05), 0.022, "iron")
	_icicles(Vector3(14.9, 5.55, 10.3), Vector3(14.9, 5.55, 14.5), rng, 0.4, 0.5)
	_icicles(Vector3(14.9, 5.55, 15.5), Vector3(14.9, 5.55, 19.7), rng, 0.4, 0.5)
	_icicles(Vector3(25.1, 5.55, 10.3), Vector3(25.1, 5.55, 19.7), rng, 0.4, 0.5)
	_icicles(Vector3(15.3, 5.55, 9.9), Vector3(24.7, 5.55, 9.9), rng, 0.4, 0.5)
	# ---- the winding house and the gatehouse, their yard faces: a concrete plinth, brick pilasters, the coal hatch
	# with its spill, icicles under the roof slabs (none over the gatehouse's bell)
	var gw: Node3D = _wall(Vector3(0, 0, 10.0), 180.0, "DetailHousesS")
	_wb(gw, 28.0, 0.0, 38.0, 0.45, 0.0, 0.05, "concrete")
	for px: float in [28.25, 31.4, 34.75, 37.75]:
		_wb(gw, px - 0.2, 0.45, px + 0.2, 2.9, 0.0, 0.06, "brick")
	_wb(gw, 35.06, 0.5, 35.62, 1.08, 0.05, 0.08, "iron")
	for hy: float in [0.62, 0.94]:
		_noshadow(_wb(gw, 35.02, hy, 35.2, hy + 0.04, 0.08, 0.095, "black_paint", false))
	_wb(gw, 35.5, 0.74, 35.56, 0.84, 0.08, 0.12, "iron")
	_noshadow(Props.ball(dress, Vector3(35.35, 0.02, 10.5), Vector3(0.85, 0.32, 0.55), "coal"))   # a heap, not a flat patch (it read as a hole in the snow)
	for cl: int in 7:
		_noshadow(Props.ball(dress, Vector3(35.35 + rng.randf_range(-0.5, 0.5), 0.04, 10.3 + rng.randf_range(0.0, 0.5)),
			Vector3(0.12, 0.08, 0.1) * rng.randf_range(0.6, 1.2), "coal"))
	_icicles(Vector3(27.8, 3.0, 10.28), Vector3(32.2, 3.0, 10.28), rng, 0.3, 0.6)
	_icicles(Vector3(33.8, 3.0, 10.28), Vector3(38.2, 3.0, 10.28), rng, 0.3, 0.6)
	_wb(gw, 4.0, 0.0, 12.0, 0.4, 0.0, 0.05, "concrete")
	_icicles(Vector3(3.9, 3.5, 10.18), Vector3(7.0, 3.5, 10.18), rng, 0.3, 0.6)
	_icicles(Vector3(9.0, 3.5, 10.18), Vector3(12.1, 3.5, 10.18), rng, 0.3, 0.6)
	var gwe: Node3D = _wall(Vector3(38.0, 0, 0), -90.0, "DetailWindE")
	_wb(gwe, 4.0, 0.0, 10.0, 0.45, 0.0, 0.05, "concrete")
	for pz: float in [4.25, 9.75]:
		_wb(gwe, pz - 0.2, 0.45, pz + 0.2, 2.9, 0.0, 0.06, "brick")


# ---------------------------------------------------------------- the rail yard

func _detail_railyard() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5693
	# ---- the west wall: piers, the platelayers' rack, the telephone, sleepers stacked flat to the wall
	var gw: Node3D = _wall(Vector3(40.15, 0, 0), -90.0, "DetailRailW")
	for pz: float in [18.6, 21.2, 27.4, 35.2, 42.6]:
		_pier(gw, pz, 3.6)
	_wb(gw, 19.0, 2.0, 20.9, 2.08, 0.0, 0.04, "beam")
	for sp: Array in [[19.2, 0.9], [19.45, 0.75], [19.7, 1.05]]:   # spanners, the jaw down
		var sa: float = float(sp[0])
		Props.strut(gw, _wp(gw, sa, 1.98, 0.07), _wp(gw, sa, 1.98 - float(sp[1]), 0.07), 0.035, "steel")
		Props.obox(gw, _wp(gw, sa, 1.93 - float(sp[1]), 0.07), Vector3(0.11, 0.1, 0.03), "steel")
		_wb(gw, sa - 0.012, 1.99, sa + 0.012, 2.02, 0.04, 0.12, "iron")
	Props.strut(gw, _wp(gw, 20.05, 2.0, 0.08), _wp(gw, 20.08, 0.7, 0.08), 0.03, "iron", true)   # the crowbar
	Props.strut(gw, _wp(gw, 20.5, 1.99, 0.08), _wp(gw, 20.52, 1.2, 0.08), 0.035, "pine", true)   # the spike hammer
	Props.obox(gw, _wp(gw, 20.5, 2.02, 0.08), Vector3(0.3, 0.06, 0.06), "iron")
	_wb(gw, 19.1, 1.36, 20.8, 1.4, 0.05, 0.09, "yellow_paint")   # the track gauge on its two pegs
	for lug: float in [19.12, 20.72]:
		_wb(gw, lug, 1.28, lug + 0.06, 1.4, 0.05, 0.1, "iron")
		_wb(gw, lug + 0.01, 1.33, lug + 0.05, 1.36, 0.0, 0.12, "iron")
	_wall_phone(gw, 34.3, 1.5, 3.95)
	_plate(gw, 34.3, 1.92, 0.42, 0.11, "FERNSPRECHER", 11)
	for tier: int in 4:
		_wb(gw, 35.7 + (tier % 2) * 0.06, tier * 0.15, 38.2 + (tier % 2) * 0.06, tier * 0.15 + 0.14, 0.01, 0.26, "beam")
	_noshadow(_wb(gw, 35.72, 0.6, 38.24, 0.63, 0.0, 0.27, "snow", false))
	# ---- the east wall: piers, the point rodding from the signal box along its foot, brake shoes and coupling chains
	# in the lane behind the boxcar
	var ge: Node3D = _wall(Vector3(59.85, 0, 0), 90.0, "DetailRailE")
	for pz2: float in [17.2, 20.0, 24.4, 28.4, 33.8, 40.2, 43.6]:
		_pier(ge, pz2, 3.6)
	for rod: Array in [[0.26, 0.2], [0.34, 0.26]]:
		Props.strut(ge, _wp(ge, 44.4, float(rod[0]), float(rod[1])), _wp(ge, 17.6, float(rod[0]), float(rod[1])), 0.03, "steel", true)
	var rz: float = 43.9
	while rz > 17.6:
		_wb(ge, rz - 0.05, 0.0, rz + 0.05, 0.42, 0.14, 0.32, "iron")
		rz -= 3.0
	_wb(ge, 25.2, 1.05, 27.6, 1.11, 0.0, 0.05, "iron")
	for k: int in 5:
		var ba: float = 25.5 + k * 0.45
		Props.strut(ge, _wp(ge, ba, 1.08, 0.05), _wp(ge, ba, 1.0, 0.11), 0.014, "iron", true)
		Props.obox(ge, _wp(ge, ba, 0.82, 0.11), Vector3(0.12, 0.34, 0.07), "yellow_paint" if k % 2 == 0 else "rust", Vector3(0, 0, rng.randf_range(-5, 5)))
		Props.obox(ge, _wp(ge, ba, 0.66, 0.15), Vector3(0.12, 0.05, 0.14), "iron")
	for ch: float in [28.95, 29.35]:
		_wb(ge, ch - 0.02, 1.9, ch + 0.02, 1.94, 0.0, 0.12, "iron")
	for ch2: Array in [[28.95, 29.35, 0.55], [28.95, 29.35, 0.8]]:
		Props.cable(ge, _wp(ge, float(ch2[0]), 1.9, 0.1), _wp(ge, float(ch2[1]), 1.9, 0.1), float(ch2[2]), 0.02, 10, "iron")
	# ---- the north wall: the track numbers over the three roads (bars for I, II, III on a white plate), icicles
	var gn: Node3D = _wall(Vector3(0, 0, 14.15), 180.0, "DetailRailN")
	var roads: Array = [44.0, 52.0, 57.0]
	for k2: int in roads.size():
		var ra: float = float(roads[k2])
		_wb(gn, ra - 0.3, 2.78, ra + 0.3, 3.32, 0.0, 0.012, "black_paint", false)
		_wb(gn, ra - 0.28, 2.8, ra + 0.28, 3.3, 0.012, 0.02, "enamel_white", false)
		var bars: int = k2 + 1
		for b: int in bars:
			var bx: float = ra + (float(b) - float(bars - 1) * 0.5) * 0.11
			_noshadow(_wb(gn, bx - 0.025, 2.9, bx + 0.025, 3.2, 0.02, 0.024, "black_paint", false))
		for sy: float in [2.88, 3.19]:
			_noshadow(_wb(gn, ra - float(bars) * 0.055 - 0.03, sy, ra + float(bars) * 0.055 + 0.03, sy + 0.03, 0.02, 0.024, "black_paint", false))
	_icicles(Vector3(40.4, 4.0, 14.25), Vector3(59.6, 4.0, 14.25), rng, 0.3, 0.4)
	# ---- the south wall: the red stop boards where roads II and III end, the telegraph's wires along its head
	var gs: Node3D = _wall(Vector3(0, 0, 47.85), 0.0, "DetailRailS")
	for stop: float in [52.0, 57.0]:
		_wb(gs, stop - 0.4, 1.0, stop + 0.4, 1.5, 0.0, 0.02, "enamel_white", false)
		_noshadow(_wb(gs, stop - 0.34, 1.06, stop + 0.34, 1.44, 0.02, 0.03, "red_paint", false))
		for post: float in [stop - 0.3, stop + 0.3]:
			_wb(gs, post - 0.03, 0.0, post + 0.03, 1.0, 0.0, 0.05, "iron")
	_wall_wires(gs, [41.2, 46.2, 51.6, 56.6], 3.83)


# ---------------------------------------------------------------- the Administration's upper floor

func _detail_admin_upper() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5694
	var fy: float = 3.8
	var lin: float = 0.012   # just proud of the plaster (the dado below 1 m is 0.03: only solid things hang there)
	var gw: Node3D = _wall(Vector3(-15.85 + lin, fy, 0), -90.0, "DetailAdminW")
	var gn: Node3D = _wall(Vector3(0, fy, 8.15 + lin), 180.0, "DetailAdminN")
	var ge: Node3D = _wall(Vector3(-0.15 - lin, fy, 0), 90.0, "DetailAdminE")
	var gp: Node3D = _wall(Vector3(0, fy, 15.85 - lin), 0.0, "DetailAdminPartN")
	var gq: Node3D = _wall(Vector3(0, fy, 16.15 + lin), 180.0, "DetailAdminPartS")
	var gs: Node3D = _wall(Vector3(0, fy, 31.85 - lin), 0.0, "DetailAdminS")
	# ---- the radio room. West wall: the schedules pinned over the desk, the headphones on their hook, the aerial's
	# lead-in down to the set, the accumulators on their shelf, the clock
	_notice_board(gw, 11.0, 2.15, 1.7, 0.8, 91)
	Props.strut(gw, _wp(gw, 9.95, 1.62, 0.0), _wp(gw, 9.95, 1.64, 0.08), 0.012, "iron", true)
	Props.cable(gw, _wp(gw, 9.87, 1.5, 0.06), _wp(gw, 10.03, 1.5, 0.06), -0.13, 0.008, 6, "black_paint")
	for ear: float in [9.87, 10.03]:
		_noshadow(Props.cyl(gw, _wp(gw, ear, 1.46, 0.06), 0.045, 0.03, "bakelite", Vector3(0, 0, 90)))
	Props.cyl(gw, _wp(gw, 12.05, 2.85, 0.07), 0.035, 0.14, "enamel_white", Vector3(90, 0, 0))
	Props.cable(gw, _wp(gw, 11.8, 1.32, 0.7), _wp(gw, 12.05, 2.85, 0.14), 0.2, 0.006, 10, "copper")
	Props.pipe(gw, _wp(gw, 12.05, 2.85, 0.03), _wp(gw, 12.05, 3.15, 0.03), 0.012, "iron")
	_wall_shelf(gw, 12.4, 13.9, 0.78, 0.28, "furniture")
	for k: int in 4:
		var ja: float = 12.62 + k * 0.35
		_wb(gw, ja - 0.11, 0.78, ja + 0.11, 1.02, 0.04, 0.25, "bakelite")
		_noshadow(_wb(gw, ja - 0.1, 1.02, ja + 0.1, 1.035, 0.05, 0.24, "lead", false))
		for term: float in [-0.06, 0.06]:
			_noshadow(Props.cyl(gw, _wp(gw, ja + term, 1.06, 0.14), 0.012, 0.05, "brass"))
		if k > 0:
			Props.cable(gw, _wp(gw, ja - 0.29, 1.08, 0.14), _wp(gw, ja - 0.06, 1.08, 0.14), -0.04, 0.005, 4, "copper")
	_wall_clock(gw, 14.8, 2.3, 0.17)
	# North wall: a shelf over the cot (books, a photograph, his mug), his coat and cap on their hooks; the case and
	# boots under the cot (inside its collider), a runner beside it
	_wall_shelf(gn, -5.9, -4.2, 1.55, 0.2, "furniture")
	var bx: float = -5.8
	for k2: int in 6:
		var bw: float = rng.randf_range(0.04, 0.07)
		var bk: String = ["cloth_red", "cloth_green", "leather", "cloth_navy"][rng.randi() % 4]
		_wb(gn, bx, 1.55, bx + bw, 1.55 + rng.randf_range(0.17, 0.24), 0.03, 0.17, bk)
		bx += bw + 0.005
	Props.painting(gn, _wp(gn, -4.75, 1.69, 0.06), 0.0, 0.14, 0.18, "photo", 2, "frame_black")
	PropsStory.mug(gn, _wp(gn, -4.4, 1.55, 0.1))
	_hook_rail(gn, -3.5, -2.3, 1.75, rng, ["coat", "cap", "satchel"], ["feldgrau"])
	B(Vector3(-5.5, fy, 8.4), Vector3(-4.75, fy + 0.22, 8.9), "leather")
	for st: float in [-5.3, -4.95]:
		_noshadow(B(Vector3(st - 0.02, fy, 8.39), Vector3(st + 0.02, fy + 0.225, 8.91), "black_paint", false))
	for bt: float in [-5.95, -5.82]:
		B(Vector3(bt, fy, 8.85), Vector3(bt + 0.1, fy + 0.26, 8.97), "leather")
		B(Vector3(bt, fy, 8.97), Vector3(bt + 0.1, fy + 0.1, 9.12), "leather")
	_noshadow(B(Vector3(-6.3, fy + 0.001, 9.25), Vector3(-3.9, fy + 0.012, 10.2), "runner", false))
	# East wall: a landscape over the chart rack
	Props.painting(ge, _wp(ge, 10.4, 2.0, 0.0), 0.0, 1.3, 0.85, "landscape", 1)
	for hk: float in [9.95, 10.85]:
		_wb(ge, hk - 0.02, 1.0, hk + 0.02, 1.04, 0.0, 0.17, "iron")
		_wb(ge, hk - 0.02, 1.04, hk + 0.02, 1.12, 0.15, 0.17, "iron")
	for roll: Array in [[1.08, 0.05, "paper"], [1.08, 0.125, "paper_old"], [1.15, 0.085, "paper"], [1.22, 0.07, "paper_old"]]:
		_noshadow(Props.cyl(ge, _wp(ge, 10.4 + rng.randf_range(-0.05, 0.05), float(roll[0]), float(roll[1])), 0.036, 1.1, str(roll[2]), Vector3(0, 0, 90)))
	# The partition: the district's map with its pins east of the door, the dressing box; three frames and the light
	# switch west of it
	_wb(gp, -7.1, 1.25, -5.1, 2.5, 0.0, 0.02, "frame_walnut")
	_noshadow(_wb(gp, -7.04, 1.31, -5.16, 2.44, 0.02, 0.026, "paper_old", false))
	for ln: Array in [[-6.6, 1.6, 0.9, 24.0, "cloth_navy"], [-5.85, 1.95, 0.8, 18.0, "cloth_navy"], [-6.3, 2.15, 1.1, -12.0, "black_paint"],
			[-5.6, 1.55, 0.7, -30.0, "black_paint"], [-6.1, 1.85, 0.5, 70.0, "black_paint"], [-6.75, 2.0, 0.4, 55.0, "rust"]]:
		_noshadow(Props.obox(gp, _wp(gp, float(ln[0]), float(ln[1]), 0.028), Vector3(float(ln[2]), 0.01, 0.002), str(ln[4]), Vector3(0, 0, float(ln[3]))))
	for pin: Array in [[-6.1, 1.86, "red_paint"], [-5.5, 2.05, "red_paint"], [-6.7, 1.7, "yellow_paint"], [-5.9, 1.5, "enamel_white"], [-6.45, 2.25, "red_paint"]]:
		_noshadow(Props.ball(gp, _wp(gp, float(pin[0]), float(pin[1]), 0.04), Vector3(0.03, 0.03, 0.03), str(pin[2])))
	Props.strut(gp, _wp(gp, -6.1, 1.86, 0.045), _wp(gp, -5.5, 2.05, 0.045), 0.005, "cloth_red")
	_wb(gp, -3.5, 1.3, -3.05, 1.85, 0.0, 0.14, "enamel_white")
	_noshadow(_wb(gp, -3.5, 1.62, -3.05, 1.68, 0.14, 0.145, "enamel_green", false))
	_noshadow(_wb(gp, -3.3, 1.5, -3.25, 1.56, 0.14, 0.16, "brass", false))
	var frames: Array = [["photo", 1, 0.4], ["licence", 0, 0.62], ["photo", 2, 0.4]]
	for k3: int in 3:
		Props.painting(gp, _wp(gp, -14.2 + k3 * 1.2, 1.9, 0.0), 0.0, 0.5, float(frames[k3][2]), str(frames[k3][0]), int(frames[k3][1]),
			"frame_black", rng.randf_range(-1.5, 1.5), true)
	_noshadow(Props.cyl(gp, _wp(gp, -10.2, 1.3, 0.02), 0.04, 0.04, "bakelite", Vector3(90, 0, 0)))
	Props.pipe(gp, _wp(gp, -10.2, 1.34, 0.015), _wp(gp, -10.2, 3.1, 0.015), 0.012, "iron")
	# on the radio desk: the key, the log and its pencil, a mug
	B(Vector3(-13.36, 4.6, 10.92), Vector3(-13.2, 4.62, 11.12), "walnut")
	Props.strut(dress, Vector3(-13.28, 4.64, 10.94), Vector3(-13.28, 4.65, 11.1), 0.014, "brass")
	_noshadow(CYL(Vector3(-13.28, 4.67, 11.1), 0.018, 0.02, "bakelite"))
	_noshadow(OB(Vector3(-13.3, 4.61, 10.1), Vector3(0.26, 0.02, 0.2), "paper_old", Vector3(0, 8, 0)))
	_noshadow(OB(Vector3(-13.3, 4.622, 10.1), Vector3(0.24, 0.004, 0.18), "paper", Vector3(0, 8, 0)))
	Props.strut(dress, Vector3(-13.22, 4.63, 10.04), Vector3(-13.14, 4.63, 10.17), 0.008, "yellow_paint", true)
	PropsStory.mug(dress, Vector3(-13.2, 4.6, 11.6))
	# ---- the director's office. West wall, north of the stair head: the regulator clock, two photographs over the
	# plan rack; a still life in the corner by the phonograph
	_wb(gw, 16.85, 1.5, 17.15, 2.3, 0.0, 0.14, "walnut")
	_wb(gw, 16.82, 2.3, 17.18, 2.36, 0.0, 0.16, "walnut")
	_wall_clock(gw, 17.0, 2.13, 0.1, 0.11)
	_noshadow(_wb(gw, 16.91, 1.56, 17.09, 1.96, 0.14, 0.144, "window_dark", false))
	Props.strut(gw, _wp(gw, 17.0, 1.98, 0.15), _wp(gw, 17.02, 1.7, 0.15), 0.008, "brass")
	_noshadow(Props.cyl(gw, _wp(gw, 17.02, 1.68, 0.15), 0.04, 0.008, "brass", Vector3(90, 0, 0)))
	Props.painting(gw, _wp(gw, 18.4, 1.95, 0.0), 0.0, 0.5, 0.38, "photo", 1, "frame_black", 0.0, true)
	Props.painting(gw, _wp(gw, 19.6, 1.95, 0.0), 0.0, 0.5, 0.38, "photo", 2, "frame_black", 0.0, true)
	_wall_shelf(gw, 17.9, 20.2, 1.02, 0.26, "furniture")
	for k4: int in 7:
		_noshadow(Props.cyl(gw, _wp(gw, 18.1 + k4 * 0.16, 1.062 + (k4 % 2) * 0.008, 0.13), 0.04, 0.24, "paper" if k4 % 3 != 0 else "paper_old", Vector3(90, 0, 0)))
	_wb(gw, 19.4, 1.02, 19.75, 1.1, 0.03, 0.25, "cloth_red")
	_wb(gw, 19.42, 1.1, 19.73, 1.17, 0.04, 0.24, "cloth_green")
	Props.painting(gw, _wp(gw, 29.9, 2.0, 0.0), 0.0, 0.9, 0.62, "stilllife", 0)
	# South wall: a landscape over the filing cabinets, box files and a plant on their tops, the key board, a hunting piece
	Props.painting(gs, _wp(gs, -8.0, 2.4, 0.0), 0.0, 1.4, 0.8, "landscape", 2)
	for k5: int in 3:
		B(Vector3(-8.35 + k5 * 0.24, fy + 1.5, 31.45), Vector3(-8.15 + k5 * 0.24, fy + 1.82, 31.78), "cardboard")
		_noshadow(B(Vector3(-8.3 + k5 * 0.24, fy + 1.6, 31.44), Vector3(-8.2 + k5 * 0.24, fy + 1.68, 31.45), "paper", false))
	CYL(Vector3(-6.85, fy + 1.58, 31.55), 0.09, 0.16, "brick")
	for leaf: Vector3 in [Vector3(-6.85, fy + 1.8, 31.55), Vector3(-6.95, fy + 1.74, 31.6), Vector3(-6.76, fy + 1.75, 31.5)]:
		_noshadow(Props.ball(dress, leaf, Vector3(0.2, 0.24, 0.2), "cloth_green"))
	_wb(gs, -12.6, 1.3, -11.2, 2.1, 0.0, 0.03, "walnut")
	for row: int in 3:
		for col: int in 8:
			var ka: float = -12.48 + col * 0.165
			var ky: float = 1.95 - row * 0.24
			_noshadow(_wb(gs, ka - 0.006, ky, ka + 0.006, ky + 0.012, 0.03, 0.05, "iron", false))
			if (row * 8 + col) % 5 != 3:
				_noshadow(Props.obox(gs, _wp(gs, ka, ky - 0.05, 0.045), Vector3(0.022, 0.09, 0.006), "brass", Vector3(0, 0, rng.randf_range(-8, 8))))
	Props.painting(gs, _wp(gs, -4.0, 2.0, 0.0), 0.0, 1.0, 0.7, "hunting", 0)
	# The partition's office side: the output chart over the waiting bench, visitors' hooks west of the door, a paper
	# and a hat left on the bench
	_wb(gq, -7.2, 1.3, -3.8, 2.5, 0.0, 0.02, "frame_black")
	_noshadow(_wb(gq, -7.14, 1.36, -3.86, 2.44, 0.02, 0.026, "paper", false))
	var chart: Array = [1.62, 1.78, 1.74, 1.92, 2.05, 1.98, 2.12, 1.85, 1.6]
	for cx: int in 9:
		var ca: float = -7.0 + cx * 0.385
		_noshadow(_wb(gq, ca - 0.003, 1.42, ca + 0.003, 2.2, 0.026, 0.028, "tin", false))
		if cx > 0:
			Props.strut(gq, _wp(gq, ca - 0.385, float(chart[cx - 1]), 0.032), _wp(gq, ca, float(chart[cx]), 0.032), 0.012, "red_paint")
	for cy: int in 4:
		_noshadow(_wb(gq, -7.0, 1.42 + cy * 0.26, -3.92, 1.426 + cy * 0.26, 0.026, 0.028, "tin", false))
	_wl(gq, "FÖRDERUNG  ·  TONNEN JE WOCHE", -5.5, 2.33, 0.03, 16)
	_hook_rail(gq, -13.4, -11.4, 1.75, rng, ["coat", "cap", ""], ["cloth_navy", "feldgrau", "leather"])
	_noshadow(OB(Vector3(-4.3, fy + 0.457, 16.4), Vector3(0.3, 0.012, 0.22), "paper_old", Vector3(0, 12, 0)))
	_noshadow(Props.ball(dress, Vector3(-6.6, fy + 0.52, 16.4), Vector3(0.2, 0.14, 0.22), "felt_green"))
	_noshadow(CYL(Vector3(-6.6, fy + 0.457, 16.4), 0.16, 0.012, "felt_green"))
	# East wall: the mine's section in its frame (the shaft, the stair shaft, both levels, the ramps down to the vault),
	# the coat hooks by the plan table
	_wb(ge, 17.4, 1.15, 20.4, 2.65, 0.0, 0.025, "frame_walnut")
	_noshadow(_wb(ge, 17.47, 1.22, 20.33, 2.58, 0.025, 0.03, "paper_old", false))
	var ink: Array = [   # [z, y] to [z, y]
		[17.6, 2.3, 20.2, 2.3], [18.1, 2.3, 18.2, 2.5], [18.2, 2.5, 18.3, 2.3], [18.2, 2.3, 18.2, 1.85],
		[17.78, 2.3, 17.92, 2.15], [17.92, 2.15, 17.78, 2.0], [17.78, 2.0, 17.92, 1.85], [17.75, 1.85, 19.6, 1.85],
		[18.45, 2.0, 19.0, 2.0], [18.45, 1.85, 18.45, 2.0], [19.0, 1.85, 19.0, 2.0],
		[19.2, 1.85, 19.75, 1.5], [19.6, 1.85, 20.05, 1.5], [19.5, 1.5, 20.2, 1.5],
	]
	for seg: Array in ink:
		Props.strut(ge, _wp(ge, float(seg[0]), float(seg[1]), 0.034), _wp(ge, float(seg[2]), float(seg[3]), 0.034), 0.012, "black_paint")
	_noshadow(_wb(ge, 18.47, 1.86, 18.98, 1.99, 0.03, 0.032, "linen", false))
	_noshadow(_wb(ge, 19.85, 1.5, 20.1, 1.62, 0.03, 0.034, "cloth_red", false))
	for tick: int in 9:
		var tz: float = 18.5 + tick * 0.2
		Props.strut(ge, _wp(ge, tz, 2.29, 0.033), _wp(ge, tz + 0.07, 2.21, 0.033), 0.006, "black_paint")
	_wl(ge, "GRUBENRISS  KALTENBRUNN", 19.1, 2.46, 0.036, 14)
	_hook_rail(ge, 25.3, 27.1, 1.75, rng, ["coat", "cap", ""], ["cloth_navy", "leather"])
	# on the desk: the ink stand, two ledgers, a mug; on the plan table: the T-square, two weights, the dividers
	B(Vector3(-5.3, 4.58, 25.68), Vector3(-5.1, 4.6, 25.82), "walnut")
	_noshadow(CYL(Vector3(-5.25, 4.63, 25.75), 0.022, 0.06, "bottle_green"))
	_noshadow(CYL(Vector3(-5.15, 4.63, 25.75), 0.022, 0.06, "bottle_amber"))
	OB(Vector3(-5.22, 4.6, 26.2), Vector3(0.22, 0.04, 0.3), "cloth_red", Vector3(0, -8, 0))
	OB(Vector3(-5.2, 4.64, 26.21), Vector3(0.2, 0.035, 0.28), "cloth_green", Vector3(0, 5, 0))
	PropsStory.mug(dress, Vector3(-6.88, 4.58, 26.3))
	_noshadow(OB(Vector3(-0.8, 4.715, 22.62), Vector3(0.9, 0.012, 0.05), "pine", Vector3(0, 6, 0)))
	_noshadow(OB(Vector3(-0.34, 4.716, 22.57), Vector3(0.05, 0.014, 0.3), "pine", Vector3(0, 6, 0)))
	for wt: Vector3 in [Vector3(-0.5, 4.72, 23.5), Vector3(-1.1, 4.72, 22.42)]:
		_noshadow(CYL(wt, 0.035, 0.03, "lead"))
	Props.strut(dress, Vector3(-0.7, 4.712, 23.1), Vector3(-0.55, 4.712, 23.3), 0.008, "brass")
	Props.strut(dress, Vector3(-0.7, 4.712, 23.1), Vector3(-0.78, 4.712, 23.34), 0.008, "brass")


# ---------------------------------------------------------------- the bunk room

func _detail_barracks() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5695
	var lin: float = 0.012   # the plank lining
	var gn: Node3D = _wall(Vector3(0, 0, 32.15 + lin), 180.0, "DetailBarrN")
	var gs: Node3D = _wall(Vector3(0, 0, 45.85 - lin), 0.0, "DetailBarrS")
	var gw: Node3D = _wall(Vector3(-15.85 + lin, 0, 0), -90.0, "DetailBarrW")
	var gp: Node3D = _wall(Vector3(7.85, 0, 0), 90.0, "DetailBarrPart")
	# ---- on the lockers (their tops are solid): helmets, kit boxes, a rolled blanket, a mess tin
	for lx: int in 6:
		var x: float = 0.6 + lx * 1.0 + 0.47
		match rng.randi() % 5:
			0:
				PropsStory.helmet(dress, Vector3(x, 1.9, 32.42), rng.randf_range(-40, 40))
			1:
				OB(Vector3(x, 2.02, 32.42), Vector3(0.5, 0.24, 0.34), "cardboard", Vector3(0, rng.randf_range(-6, 6), 0))
			2:
				CYL(Vector3(x, 2.0, 32.42), 0.1, 0.6, "feldgrau", Vector3(0, 0, 90))
				for st: float in [-0.18, 0.18]:
					_noshadow(CYL(Vector3(x + st, 2.0, 32.42), 0.103, 0.03, "leather", Vector3(0, 0, 90)))
			3:
				PropsStory.mess_tin(dress, Vector3(x - 0.12, 1.9, 32.42), rng.randf_range(-30, 30))
				PropsStory.helmet(dress, Vector3(x + 0.25, 1.9, 32.4), rng.randf_range(-40, 40))
			_:
				OB(Vector3(x, 1.97, 32.42), Vector3(0.44, 0.14, 0.3), "leather", Vector3(0, rng.randf_range(-8, 8), 0))
	# the shaving mirror and its shelf between the door and the chalk
	Props.mirror(gn, _wp(gn, -5.75, 1.62, 0.0), 0.0, 0.34, 0.46, "frame_black")
	_wall_shelf(gn, -6.1, -5.4, 1.22, 0.14, "furniture")
	PropsStory.mug(gn, _wp(gn, -5.6, 1.22, 0.07))
	_noshadow(Props.obox(gn, _wp(gn, -5.9, 1.235, 0.07), Vector3(0.08, 0.03, 0.05), "wax"))
	# ---- the west wall, between the window and the stove: the hooks, the boot shelf under them
	_hook_rail(gw, 40.8, 44.2, 1.8, rng, ["coat", "coat", "cap", "helmet", "towel", "satchel"], ["feldgrau", "cloth_navy", "leather", "cloth_cream"])
	_wall_shelf(gw, 40.9, 44.1, 0.3, 0.26)
	var bz: float = 41.05
	while bz < 43.85:
		if rng.randf() < 0.8:
			for ft: float in [0.0, 0.13]:
				_wb(gw, bz + ft, 0.3, bz + ft + 0.1, 0.56, 0.02, 0.12, "leather")
				_wb(gw, bz + ft, 0.3, bz + ft + 0.1, 0.4, 0.12, 0.25, "leather")
		bz += rng.randf_range(0.4, 0.6)
	# ---- the south wall. By the stove: split logs stacked to the wall, the coffee shelf over them, the kettle on the
	# stove; the room's rules on their board; kit on a shelf over the hooks; the tub and the broom
	for row: int in 5:
		for col: int in 11:
			_noshadow(Props.cyl(gs, _wp(gs, -14.25 + col * 0.165 + (row % 2) * 0.08, 0.08 + row * 0.145, 0.15), rng.randf_range(0.062, 0.078), 0.3,
				"pine" if rng.randf() < 0.7 else "beam", Vector3(90, 0, 0)))
	_wall_shelf(gs, -14.2, -12.4, 1.6, 0.24)
	Props.cyl(gs, _wp(gs, -13.85, 1.7, 0.12), 0.08, 0.2, "enamel_white")
	Props.strut(gs, _wp(gs, -13.78, 1.72, 0.12), _wp(gs, -13.66, 1.8, 0.12), 0.025, "enamel_white", true)
	for mk: float in [-13.4, -13.2, -12.72]:
		PropsStory.mug(gs, _wp(gs, mk, 1.6, 0.12))
	Props.cyl(gs, _wp(gs, -12.98, 1.69, 0.12), 0.07, 0.18, "tin")
	CYL(Vector3(-14.8, 1.065, 44.8), 0.1, 0.13, "iron")
	Props.strut(dress, Vector3(-14.72, 1.07, 44.74), Vector3(-14.6, 1.15, 44.66), 0.025, "iron", true)
	Props.cable(dress, Vector3(-14.87, 1.13, 44.85), Vector3(-14.73, 1.13, 44.75), -0.09, 0.006, 5, "iron")
	_notice_board(gs, -6.0, 1.6, 1.5, 0.9, 41)
	_plate(gs, -6.0, 2.24, 0.72, 0.13, "STUBENORDNUNG", 16)
	_wall_shelf(gs, 0.3, 3.5, 1.98, 0.26)
	for k: int in 4:
		var ck: String = ["leather", "cardboard", "leather", "cloth_cream"][k]
		Props.obox(gs, _wp(gs, 0.75 + k * 0.78, 2.11, 0.13), Vector3(0.56, 0.26, 0.22), ck, Vector3(0, rng.randf_range(-5, 5), 0))
	_hook_rail(gs, 0.4, 3.4, 1.62, rng, ["coat", "cap", "helmet", "towel", ""], ["feldgrau", "cloth_navy", "cloth_cream"])
	Props.cyl(gs, _wp(gs, 6.6, 1.45, 0.1), 0.36, 0.2, "zinc", Vector3(90, 0, 0))
	_noshadow(Props.cyl(gs, _wp(gs, 6.6, 1.45, 0.205), 0.33, 0.01, "tin", Vector3(90, 0, 0)))
	_wb(gs, 6.58, 1.8, 6.62, 1.84, 0.0, 0.22, "iron")
	Props.strut(gs, _wp(gs, 5.4, 0.2, 0.08), _wp(gs, 5.44, 1.6, 0.05), 0.028, "pine", true)
	Props.obox(gs, _wp(gs, 5.4, 0.1, 0.09), Vector3(0.34, 0.16, 0.07), "straw_floor")
	# ---- the partition: the wash stand's shelf with basin, jug and mirror north of the door, hooks south of it
	_wall_shelf(gp, 34.5, 35.7, 0.86, 0.3, "furniture")
	Props.cyl(gp, _wp(gp, 35.25, 0.9, 0.15), 0.17, 0.08, "enamel_white")
	_noshadow(Props.cyl(gp, _wp(gp, 35.25, 0.935, 0.15), 0.15, 0.02, "enamel_plate"))
	Props.cyl(gp, _wp(gp, 34.75, 0.97, 0.14), 0.07, 0.22, "enamel_white")
	Props.mirror(gp, _wp(gp, 35.1, 1.62, 0.0), 0.0, 0.4, 0.5, "frame_black")
	Props.obox(gp, _wp(gp, 35.95, 1.2, 0.05), Vector3(0.24, 0.5, 0.03), "linen")
	_wb(gp, 35.93, 1.45, 35.97, 1.49, 0.0, 0.07, "iron")
	_hook_rail(gp, 41.7, 45.4, 1.8, rng, ["coat", "cap", "helmet", "satchel", ""], ["feldgrau", "cloth_navy", "leather"])
	# ---- a washing line under the roof between two beams, over every head: shirts, long johns, socks, a towel
	var la: Vector3 = Vector3(-11.88, 3.8, 36.2)
	var lb: Vector3 = Vector3(3.88, 3.8, 36.2)
	Props.cable(dress, la, lb, 0.38, 0.006, 16, "rope")
	var t: float = 0.1
	while t < 0.92:
		var lp: Vector3 = la.lerp(lb, t) - Vector3(0, 0.38 * 4.0 * t * (1.0 - t), 0)
		match rng.randi() % 4:
			0:   # a shirt
				OB(lp + Vector3(0, -0.3, 0), Vector3(0.5, 0.58, 0.02), "linen" if rng.randf() < 0.6 else "cloth_cream", Vector3(0, 0, rng.randf_range(-3, 3)))
				for sl: float in [-0.3, 0.3]:
					OB(lp + Vector3(sl, -0.22, 0), Vector3(0.14, 0.4, 0.02), "linen", Vector3(0, 0, sl * 40.0))
			1:   # long johns
				OB(lp + Vector3(0, -0.12, 0), Vector3(0.36, 0.22, 0.02), "cloth_cream")
				for lg: float in [-0.1, 0.1]:
					OB(lp + Vector3(lg, -0.46, 0), Vector3(0.15, 0.5, 0.02), "cloth_cream", Vector3(0, 0, lg * 25.0))
			2:   # a pair of socks
				for sk: float in [-0.08, 0.08]:
					OB(lp + Vector3(sk, -0.16, 0), Vector3(0.09, 0.3, 0.02), "feldgrau", Vector3(0, 0, sk * 60.0))
			_:   # a towel
				OB(lp + Vector3(0, -0.26, 0), Vector3(0.4, 0.5, 0.02), "linen")
		t += rng.randf_range(0.065, 0.1)
	# ---- on the foot lockers (solid tops) and the lower bunks (inside the bunks' colliders): tins, a folded blanket,
	# a book and a mug, letters, a kit bag. The first bunk is left as it is (the bell frame's part lies on its top)
	var bunks: Array = [-11.5, -6.0, -0.5, 4.0]
	for bi: int in bunks.size():
		var b0: float = float(bunks[bi])
		PropsStory.mess_tin(dress, Vector3(b0 + 0.5, 0.48, 39.66), rng.randf_range(-40, 40))
		if bi % 2 == 0:
			OB(Vector3(b0 + 1.5, 0.53, 39.66), Vector3(0.5, 0.1, 0.36), "feldgrau", Vector3(0, rng.randf_range(-5, 5), 0))
		else:
			OB(Vector3(b0 + 1.45, 0.5, 39.66), Vector3(0.16, 0.035, 0.22), "cloth_red", Vector3(0, 20, 0))
			PropsStory.mug(dress, Vector3(b0 + 1.75, 0.48, 39.6))
		if bi > 0:
			_noshadow(OB(Vector3(b0 + 0.9, 0.657, 42.2), Vector3(0.2, 0.006, 0.14), "paper", Vector3(0, rng.randf_range(-30, 30), 0)))
			_noshadow(OB(Vector3(b0 + 1.15, 0.657, 42.35), Vector3(0.16, 0.006, 0.11), "paper_old", Vector3(0, rng.randf_range(-30, 30), 0)))
			Props.ball(dress, Vector3(b0 + 1.4, 0.8, 43.3), Vector3(0.5, 0.3, 0.4), "cloth_cream")


# ---------------------------------------------------------------- the mess

func _detail_mess() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5696
	var lin: float = 0.012
	var gn: Node3D = _wall(Vector3(0, 0, 32.15 + lin), 180.0, "DetailMessN")
	var gs: Node3D = _wall(Vector3(0, 0, 45.85 - lin), 0.0, "DetailMessS")
	var ge: Node3D = _wall(Vector3(39.85 - lin, 0, 0), 90.0, "DetailMessE")
	var gp: Node3D = _wall(Vector3(8.15, 0, 0), -90.0, "DetailMessPart")
	# ---- the north wall: the clock over two fire buckets, the crockery shelves with the mugs on their hooks, the
	# diners' hooks, the bill of fare between the two machines, an alpine view by the stage
	_wall_clock(gn, 10.0, 2.55, 0.24)
	for bk: float in [9.75, 10.25]:
		_bucket(gn, bk, 1.6)
	for sh: float in [1.3, 1.8]:
		_wall_shelf(gn, 12.4, 16.6, sh, 0.26)
		var px: float = 12.62
		while px < 16.4:
			match rng.randi() % 4:
				0:   # a stack of plates
					var n: int = rng.randi_range(3, 8)
					Props.cyl(gn, _wp(gn, px, sh + n * 0.009, 0.13), 0.11, n * 0.018, "enamel_plate")
				1:   # bowls
					for bw: int in rng.randi_range(2, 4):
						_noshadow(Props.cyl(gn, _wp(gn, px, sh + 0.03 + bw * 0.035, 0.13), 0.075, 0.06, "enamel_plate"))
				2:   # a jug
					Props.cyl(gn, _wp(gn, px, sh + 0.11, 0.13), 0.07, 0.22, "enamel_white")
				_:   # a bread tin
					Props.obox(gn, _wp(gn, px, sh + 0.09, 0.13), Vector3(0.26, 0.18, 0.2), "tin", Vector3(0, rng.randf_range(-6, 6), 0))
			px += rng.randf_range(0.32, 0.46)
	for mg: int in 9:
		_noshadow(Props.cyl(gn, _wp(gn, 12.75 + mg * 0.42, 1.2, 0.2), 0.04, 0.09, "enamel_plate"))
		_noshadow(_wb(gn, 12.745 + mg * 0.42, 1.24, 12.755 + mg * 0.42, 1.27, 0.19, 0.21, "iron", false))
	_hook_rail(gn, 17.6, 21.8, 1.8, rng, ["coat", "coat", "cap", "cap", "satchel", ""], ["feldgrau", "cloth_navy", "leather", "cloth_cream"])
	_wb(gn, 27.1, 1.25, 28.9, 2.35, 0.0, 0.02, "frame_walnut")
	_noshadow(_wb(gn, 27.17, 1.32, 28.83, 2.28, 0.02, 0.026, "black_paint", false))
	for row: int in 6:
		var ry: float = 1.42 + row * 0.115
		var cut: float = rng.randf_range(27.7, 28.2)
		_noshadow(_wb(gn, 27.3, ry, cut, ry + 0.012, 0.026, 0.028, "enamel_plate", false))
		_noshadow(_wb(gn, cut + 0.08, ry, 28.7 - rng.randf_range(0.0, 0.35), ry + 0.012, 0.026, 0.028, "enamel_plate", false))
	_wl(gn, "SPEISEPLAN", 28.0, 2.17, 0.03, 22, DETAIL_CREAM)
	Props.painting(gn, _wp(gn, 35.0, 2.1, 0.0), 0.0, 1.6, 1.0, "landscape", 2)
	# ---- the partition: trays and cutlery on a shelf with the cooks' aprons under it; a hand basin, its pipe and the
	# roller towel south of the door
	_wall_shelf(gp, 33.2, 36.8, 1.5, 0.28)
	for tr: int in 3:
		var n2: int = rng.randi_range(3, 7)
		Props.obox(gp, _wp(gp, 33.6 + tr * 0.62, 1.5 + n2 * 0.01, 0.14), Vector3(0.5, n2 * 0.02, 0.26), "tin")
	_wb(gp, 35.6, 1.5, 35.95, 1.62, 0.03, 0.25, "furniture")
	_wb(gp, 36.05, 1.5, 36.4, 1.62, 0.03, 0.25, "furniture")
	Props.cyl(gp, _wp(gp, 36.6, 1.57, 0.14), 0.05, 0.14, "enamel_white")
	for ap: float in [33.9, 35.0, 36.1]:
		PropsStory.apron_on_hook(gp, _wp(gp, ap, 1.36, 0.0), 0.0)
	_wb(gp, 42.9, 0.78, 43.5, 0.92, 0.0, 0.3, "zinc")
	_noshadow(_wb(gp, 42.94, 0.9, 43.46, 0.925, 0.03, 0.27, "tin", false))
	for br: float in [42.98, 43.42]:
		Props.strut(gp, _wp(gp, br, 0.5, 0.02), _wp(gp, br, 0.78, 0.26), 0.025, "iron")
	Props.pipe(gp, _wp(gp, 43.2, 1.15, 0.04), _wp(gp, 43.2, 3.6, 0.04), 0.018, "copper")
	Props.strut(gp, _wp(gp, 43.2, 1.15, 0.04), _wp(gp, 43.2, 1.12, 0.16), 0.022, "brass", true)
	Props.strut(gp, _wp(gp, 43.2, 1.12, 0.16), _wp(gp, 43.2, 1.05, 0.16), 0.022, "brass", true)
	Props.pipe(gp, _wp(gp, 43.2, 0.78, 0.15), _wp(gp, 43.2, 0.1, 0.06), 0.025, "lead")
	Props.cyl(gp, _wp(gp, 44.3, 1.5, 0.07), 0.045, 0.42, "pine", Vector3(0, 0, 90))
	Props.obox(gp, _wp(gp, 44.3, 1.2, 0.08), Vector3(0.36, 0.6, 0.02), "linen")
	for eb: float in [44.07, 44.53]:
		_wb(gp, eb - 0.015, 1.44, eb + 0.015, 1.56, 0.0, 0.12, "furniture")
	# ---- the south wall: the broom corner, the shift's photograph, the serving hours by the counter, pans and ladles
	# on a rail over the counter (over the shelf's mugs)
	Props.strut(gs, _wp(gs, 9.2, 0.2, 0.08), _wp(gs, 9.24, 1.6, 0.05), 0.028, "pine", true)
	Props.obox(gs, _wp(gs, 9.2, 0.1, 0.09), Vector3(0.34, 0.16, 0.07), "straw_floor")
	Props.strut(gs, _wp(gs, 9.7, 0.15, 0.08), _wp(gs, 9.72, 1.55, 0.05), 0.028, "pine", true)
	Props.obox(gs, _wp(gs, 9.7, 0.08, 0.09), Vector3(0.3, 0.1, 0.06), "linen")
	_bucket(gs, 10.5, 1.2, "zinc")
	Props.painting(gs, _wp(gs, 19.5, 2.0, 0.0), 0.0, 1.5, 0.8, "photo", 1, "frame_black", 0.0, true)
	_plate(gs, 28.2, 1.8, 0.72, 0.32, "ESSENSAUSGABE\n6  ·  12  ·  18 UHR", 14)
	_wb(gs, 30.4, 2.75, 37.6, 2.78, 0.05, 0.08, "iron")
	for rb: float in [30.5, 32.8, 35.2, 37.5]:
		_wb(gs, rb - 0.015, 2.74, rb + 0.015, 2.79, 0.0, 0.08, "iron")
	var pa: float = 30.8
	var pk: int = 0
	while pa < 37.4:
		var hang: float = rng.randf_range(0.12, 0.2)
		Props.strut(gs, _wp(gs, pa, 2.75, 0.065), _wp(gs, pa, 2.75 - hang, 0.065), 0.012, "iron")
		if pk % 3 == 2:   # a ladle
			Props.strut(gs, _wp(gs, pa, 2.75 - hang, 0.065), _wp(gs, pa, 2.4 - hang, 0.065), 0.014, "steel", true)
			_noshadow(Props.ball(gs, _wp(gs, pa, 2.37 - hang, 0.075), Vector3(0.1, 0.06, 0.1), "steel"))
		else:   # a pan by its handle
			var pr: float = rng.randf_range(0.12, 0.17)
			Props.strut(gs, _wp(gs, pa, 2.75 - hang, 0.065), _wp(gs, pa, 2.57 - hang, 0.065), 0.022, "iron")
			Props.cyl(gs, _wp(gs, pa, 2.57 - hang - pr, 0.07), pr, 0.05, "iron" if pk % 2 == 0 else "copper", Vector3(90, 0, 0))
		pa += rng.randf_range(0.55, 0.8)
		pk += 1
	# on the counter: bowls by the first pot, plates and a loaf by the last, a tray of mugs (clear of the wireless)
	for st: int in 5:
		_noshadow(CYL(Vector3(32.0, 1.03 + st * 0.035, 44.85), 0.075, 0.06, "enamel_plate"))
	CYL(Vector3(35.85, 1.05, 44.85), 0.11, 0.1, "enamel_plate")
	PropsStory.loaf(dress, Vector3(35.8, 1.0, 45.35), 15.0)
	B(Vector3(30.1, 1.0, 44.7), Vector3(30.6, 1.015, 45.05), "tin")
	for mg2: Vector2 in [Vector2(30.22, 44.8), Vector2(30.36, 44.94), Vector2(30.5, 44.8)]:
		PropsStory.mug(dress, Vector3(mg2.x, 1.015, mg2.y))
	# ---- the east wall: hooks north of the door, the store shelves south of it
	_hook_rail(ge, 35.2, 38.0, 1.8, rng, ["coat", "cap", "coat", ""], ["feldgrau", "cloth_navy", "leather"])
	Props.shelves(ge, _wp(ge, 43.6, 0.0, 0.0), 0.0, 3.2, 2.0, 0.3, 4, 571)
	# ---- the tables: plates, bowls, a loaf and a jug on each, clear of the mugs and the two lanterns already there
	var taken: Array = [Vector2(13.0, 37.56), Vector2(14.24, 37.24), Vector2(14.38, 37.58), Vector2(14.54, 37.58), Vector2(14.6, 37.75),
		Vector2(15.65, 37.96), Vector2(16.16, 38.2), Vector2(22.55, 37.98), Vector2(23.37, 38.02), Vector2(23.39, 37.52), Vector2(23.56, 37.83),
		Vector2(23.79, 37.71), Vector2(24.35, 37.78), Vector2(28.8, 37.29), Vector2(29.44, 37.52), Vector2(31.06, 38.14), Vector2(31.2, 37.6),
		Vector2(31.24, 37.36), Vector2(31.78, 37.22), Vector2(32.26, 37.68)]
	var loaves: Array = [Vector2(15.0, 38.1), Vector2(21.3, 37.75), Vector2(30.2, 37.8)]
	var jugs: Array = [Vector2(12.5, 37.75), Vector2(22.0, 37.4), Vector2(32.6, 38.2)]
	for i: int in 3:
		var x0: float = 12.0 + i * 8.0
		var lf: Vector2 = loaves[i]
		var jg: Vector2 = jugs[i]
		PropsStory.loaf(dress, Vector3(lf.x, 0.8, lf.y), rng.randf_range(-30, 30))
		CYL(Vector3(jg.x, 0.9, jg.y), 0.06, 0.2, "enamel_white")
		for k: int in 5:
			var tp: Vector3 = Vector3(x0 + 0.5 + k * 1.0 + rng.randf_range(-0.2, 0.2), 0.8, 37.16 if k % 2 == 0 else 38.34)
			var clear: bool = Vector2(tp.x - lf.x, tp.z - lf.y).length() > 0.42 and Vector2(tp.x - jg.x, tp.z - jg.y).length() > 0.3
			for tk: Vector2 in taken:
				if Vector2(tp.x - tk.x, tp.z - tk.y).length() < 0.3:
					clear = false
			if not clear:
				continue
			if rng.randf() < 0.6:
				PropsStory.plate_meal(dress, tp, rng.randf_range(0, 360), rng.randf())
			else:
				PropsStory.soup_bowl(dress, tp, rng.randf_range(0, 360), rng.randf())


# ---------------------------------------------------------------- the lift house and the arrival bay

## A miner's lamp standing on a shelf (its foot at `y`).
func _pit_lamp(g: Node3D, a: float, y: float, d: float) -> void:
	Props.cyl(g, _wp(g, a, y + 0.07, d), 0.045, 0.14, "brass")
	_noshadow(Props.cyl(g, _wp(g, a, y + 0.16, d), 0.03, 0.04, "brass"))
	_noshadow(Props.cyl(g, _wp(g, a, y + 0.12, d + 0.06), 0.05, 0.012, "tin", Vector3(90, 0, 0)))
	Props.cable(g, _wp(g, a - 0.04, y + 0.18, d), _wp(g, a + 0.04, y + 0.18, d), -0.07, 0.004, 4, "iron")


func _detail_lift() -> void:
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 5697
	var lin: float = 0.012   # the brick lining
	var gn: Node3D = _wall(Vector3(0, 0, 46.15 + lin), 180.0, "DetailLiftN")
	var gs: Node3D = _wall(Vector3(0, 0, 55.85 - lin), 0.0, "DetailLiftS")
	var gw: Node3D = _wall(Vector3(20.15 + lin, 0, 0), -90.0, "DetailLiftW")
	var ge: Node3D = _wall(Vector3(29.85 - lin, 0, 0), 90.0, "DetailLiftE")
	# ---- the north wall, either side of the door: the shaft signals and their pull, the telephone and the fuses
	_plate(gn, 28.05, 1.75, 1.3, 1.0, "SCHACHTSIGNALE\n1 x  HALT\n2 x  AUF\n3 x  HÄNGEN\n4 x  SEILFAHRT", 24)
	Props.strut(gn, _wp(gn, 29.35, 1.15, 0.1), _wp(gn, 29.35, 5.5, 0.1), 0.012, "iron")
	Props.cyl(gn, _wp(gn, 29.35, 1.12, 0.1), 0.02, 0.14, "pine", Vector3(0, 0, 90))
	for cl: float in [2.4, 4.0]:
		_wb(gn, 29.32, cl, 29.38, cl + 0.03, 0.0, 0.12, "iron")
	_wall_phone(gn, 22.6, 1.5, 5.4)
	Props.fuse_box(gn, _wp(gn, 21.2, 1.6, 0.0), 0.0, 0.6, 0.8)
	Props.pipe(gn, _wp(gn, 21.3, 2.03, 0.05), _wp(gn, 21.3, 5.4, 0.05), 0.02, "iron")
	# ---- the west wall: the lamp shelf with the helmets under it, three fire buckets on their band
	_wall_shelf(gw, 47.0, 50.6, 1.62, 0.22)
	var la: float = 47.25
	while la < 50.5:
		if rng.randf() < 0.85:
			_pit_lamp(gw, la, 1.62, 0.11)
		la += rng.randf_range(0.36, 0.5)
	_hook_rail(gw, 47.1, 50.5, 1.3, rng, ["helmet", "helmet", "satchel", "helmet", ""], ["leather"])
	_noshadow(_wb(gw, 51.0, 1.42, 52.7, 1.62, 0.0, 0.015, "red_paint", false))
	for bk: float in [51.3, 51.85, 52.4]:
		_bucket(gw, bk, 1.52)
	# ---- the south wall: the stretcher on its hooks over the dressing box, the depth dial with its hand on the bank
	for pl: float in [1.86, 2.0]:
		Props.strut(gs, _wp(gs, 21.9, pl, 0.1), _wp(gs, 24.2, pl, 0.1), 0.035, "pine", true)
	Props.cyl(gs, _wp(gs, 23.05, 1.93, 0.11), 0.075, 1.7, "cloth_cream", Vector3(0, 0, 90))
	for hk: float in [22.2, 23.9]:
		_wb(gs, hk - 0.02, 1.76, hk + 0.02, 1.8, 0.0, 0.2, "iron")
		_wb(gs, hk - 0.02, 1.8, hk + 0.02, 1.9, 0.18, 0.2, "iron")
	_wb(gs, 22.5, 1.15, 22.95, 1.6, 0.0, 0.14, "enamel_white")
	_noshadow(_wb(gs, 22.5, 1.42, 22.95, 1.48, 0.14, 0.145, "enamel_green", false))
	Props.cyl(gs, _wp(gs, 25.7, 2.4, 0.03), 0.38, 0.06, "black_paint", Vector3(90, 0, 0))
	_noshadow(Props.cyl(gs, _wp(gs, 25.7, 2.4, 0.065), 0.34, 0.012, "gauge_face", Vector3(90, 0, 0)))
	for tk: int in 9:
		var ang: float = deg_to_rad(-120.0 + tk * 30.0)
		_noshadow(Props.obox(gs, _wp(gs, 25.7, 2.4, 0.074) + Vector3(-sin(ang), cos(ang), 0) * 0.29, Vector3(0.016, 0.07 if tk % 4 == 0 else 0.04, 0.004),
			"black_paint", Vector3(0, 0, rad_to_deg(ang))))
	var ha: float = deg_to_rad(-120.0)
	_noshadow(Props.obox(gs, _wp(gs, 25.7, 2.4, 0.08) + Vector3(-sin(ha), cos(ha), 0) * 0.13, Vector3(0.02, 0.28, 0.006), "red_paint", Vector3(0, 0, -120.0)))
	_noshadow(Props.cyl(gs, _wp(gs, 25.7, 2.4, 0.085), 0.03, 0.014, "brass", Vector3(90, 0, 0)))
	# ---- the east wall: the fitters' board north of the window, oil cans on a shelf south of it
	_wb(ge, 46.6, 1.1, 48.6, 2.0, 0.0, 0.025, "board_wood")
	for sp: Array in [[46.85, 0.5], [47.1, 0.62], [47.35, 0.42]]:
		Props.strut(ge, _wp(ge, float(sp[0]), 1.85, 0.045), _wp(ge, float(sp[0]), 1.85 - float(sp[1]), 0.045), 0.03, "steel")
		Props.obox(ge, _wp(ge, float(sp[0]), 1.81 - float(sp[1]), 0.045), Vector3(0.09, 0.08, 0.025), "steel")
	Props.strut(ge, _wp(ge, 47.75, 1.9, 0.05), _wp(ge, 47.75, 1.4, 0.05), 0.03, "pine", true)
	Props.obox(ge, _wp(ge, 47.75, 1.9, 0.05), Vector3(0.2, 0.07, 0.06), "iron")
	_noshadow(Props.obox(ge, _wp(ge, 48.25, 1.58, 0.04), Vector3(0.12, 0.6, 0.006), "steel", Vector3(0, 0, 4)))
	Props.obox(ge, _wp(ge, 48.25, 1.93, 0.05), Vector3(0.14, 0.12, 0.03), "pine")
	_wall_shelf(ge, 52.2, 53.4, 1.25, 0.2)
	for oc: Array in [[52.45, 0.06, 0.16, "olive_drab"], [52.75, 0.08, 0.22, "tin"], [53.1, 0.05, 0.12, "red_paint"]]:
		Props.cyl(ge, _wp(ge, float(oc[0]), 1.25 + float(oc[2]) * 0.5, 0.1), float(oc[1]), float(oc[2]), str(oc[3]))
		_noshadow(Props.cone(ge, _wp(ge, float(oc[0]), 1.25 + float(oc[2]) + 0.04, 0.1), float(oc[1]) * 0.6, 0.08, str(oc[3])))
	# ---- the collar: hazard stripes on the floor round the shaft
	for bd: Array in [[22.3, 48.6, 27.7, 49.0, true], [22.3, 53.0, 27.7, 53.4, true], [22.3, 49.0, 22.7, 53.0, false], [27.3, 49.0, 27.7, 53.0, false]]:
		var along_x: bool = bool(bd[4])
		var hi: float = float(bd[2]) if along_x else float(bd[3])
		var p: float = float(bd[0]) if along_x else float(bd[1])
		var k: int = 0
		while p < hi - 0.01:
			var q: float = minf(p + 0.45, hi)
			var key: String = "yellow_paint" if k % 2 == 0 else "black_paint"
			if along_x:
				_noshadow(B(Vector3(p, 0.004, float(bd[1])), Vector3(q, 0.012, float(bd[3])), key, false))
			else:
				_noshadow(B(Vector3(float(bd[0]), 0.004, p), Vector3(float(bd[2]), 0.012, q), key, false))
			p = q
			k += 1
	# ---- overhead: a chain block on the winding beam, its hand chain looped down (well over every head)
	B(Vector3(21.45, 5.3, 49.85), Vector3(21.75, 5.5, 50.15), "iron")
	Props.strut(dress, Vector3(21.6, 5.3, 50.0), Vector3(21.6, 3.5, 50.0), 0.016, "iron")
	_noshadow(Props.ball(dress, Vector3(21.6, 3.42, 50.0), Vector3(0.16, 0.2, 0.16), "iron"))
	Props.strut(dress, Vector3(21.6, 3.32, 50.0), Vector3(21.66, 3.2, 50.0), 0.02, "iron", true)
	Props.cable(dress, Vector3(21.5, 5.3, 50.08), Vector3(21.7, 5.3, 50.08), 2.4, 0.008, 14, "iron")
	# ---- the arrival bay on Sohle I: the cable tray under the roof, oilskins on their hooks, the call box; the air
	# main with its drop and wheel, the filter tins on their shelf; the station's name; the plate at the shaft's lip
	var by: float = DY
	var bw: Node3D = _wall(Vector3(21.15 + 0.002, by, 0), -90.0, "DetailBayW")
	var be: Node3D = _wall(Vector3(28.85 - 0.002, by, 0), 90.0, "DetailBayE")
	var bn: Node3D = _wall(Vector3(0, by, 53.35 + 0.002), 180.0, "DetailBayN")
	_wb(bw, 53.5, 3.1, 59.7, 3.13, 0.05, 0.37, "steel_grate")
	for tz: float in [53.9, 55.4, 56.9, 58.4, 59.5]:
		_wb(bw, tz - 0.02, 3.05, tz + 0.02, 3.1, 0.0, 0.38, "iron")
		Props.strut(bw, _wp(bw, tz, 3.1, 0.37), _wp(bw, tz, 3.45, 0.37), 0.02, "iron")
	for cb: Array in [[0.12, 0.03, "rubber"], [0.21, 0.022, "rubber"], [0.29, 0.03, "black_paint"]]:
		Props.strut(bw, _wp(bw, 53.5, 3.13 + float(cb[1]), float(cb[0])), _wp(bw, 59.7, 3.13 + float(cb[1]), float(cb[0])), float(cb[1]) * 2.0, str(cb[2]), true)
	_hook_rail(bw, 54.2, 56.2, 1.8, rng, ["coat", "helmet", "coat", ""], ["rubber", "tarp", "olive_drab"])
	Props.fuse_box(bw, _wp(bw, 58.4, 1.5, 0.0), 0.0, 0.4, 0.5)
	Props.pipe(bw, _wp(bw, 58.4, 1.78, 0.05), _wp(bw, 58.4, 3.1, 0.05), 0.016, "iron")
	_wall_pipe(be, 53.5, 59.7, 3.2, 0.14, 0.07, "zinc", 1.5)
	Props.pipe(be, _wp(be, 54.4, 3.2, 0.14), _wp(be, 54.4, 1.2, 0.14), 0.035, "zinc")
	Props.valve_wheel(be, _wp(be, 54.4, 1.45, 0.2), 0.0, 0.08)
	Props.cyl(be, _wp(be, 54.4, 1.17, 0.2), 0.04, 0.12, "brass", Vector3(90, 0, 0))
	_wall_shelf(be, 57.4, 59.2, 1.45, 0.22)
	for cn: int in 5:
		Props.cyl(be, _wp(be, 57.65 + cn * 0.27, 1.57, 0.11), 0.06, 0.24, "olive_drab")
		_noshadow(Props.cyl(be, _wp(be, 57.65 + cn * 0.27, 1.7, 0.11), 0.063, 0.02, "iron"))
	Props.obox(be, _wp(be, 59.0, 1.5, 0.11), Vector3(0.28, 0.1, 0.2), "feldgrau")
	_plate(bn, 27.95, 2.4, 1.3, 0.2, "FÜLLORT  ·  SOHLE I", 22)
	_noshadow(B(Vector3(23.0, by + 0.003, 53.35), Vector3(27.0, by + 0.014, 54.1), "steel_grate", false))
	_noshadow(B(Vector3(23.0, by + 0.014, 53.35), Vector3(27.0, by + 0.018, 53.47), "yellow_paint", false))
	Props.puddle(dress, Vector3(27.9, by, 54.5), 0.9, 0.6, 20.0)
	Props.puddle(dress, Vector3(22.1, by, 58.6), 0.7, 0.5, -30.0)


# ---------------------------------------------------------------- the stair shaft

func _detail_stairs() -> void:
	var lin: float = 0.002   # bare concrete (the green dado is only at the foot of the shaft)
	var gw: Node3D = _wall(Vector3(-15.85 + lin, 0, 0), -90.0, "DetailStairW")
	var gn: Node3D = _wall(Vector3(0, 0, 46.15 + lin), 180.0, "DetailStairN")
	var gs: Node3D = _wall(Vector3(0, 0, 59.85 - lin), 0.0, "DetailStairS")
	# ---- a wall rail down flights A and C
	for fl: Array in [[0.0, -4.0], [-8.0, DY]]:
		var ya: float = float(fl[0]) + 0.95
		var yb: float = float(fl[1]) + 0.95
		Props.strut(dress, Vector3(-15.78, ya, 48.0), Vector3(-15.78, yb, 54.0), 0.04, "iron", true)
		for bt: float in [0.08, 0.5, 0.92]:
			var rp: Vector3 = Vector3(-15.78, lerpf(ya, yb, bt), lerpf(48.0, 54.0, bt))
			B(rp + Vector3(-0.07, -0.07, -0.02), rp + Vector3(0.01, -0.02, 0.02), "iron")
	# ---- the depth on a plate at each landing, the hose reel on the first
	_plate(gw, 56.3, -2.3, 0.62, 0.2, "TEUFE  4 m", 22)
	_plate(gn, -13.6, -6.3, 0.62, 0.2, "TEUFE  8 m", 22)
	Props.cyl(gw, _wp(gw, 54.6, -2.6, 0.03), 0.32, 0.03, "red_paint", Vector3(90, 0, 0))
	Props.cyl(gw, _wp(gw, 54.6, -2.6, 0.11), 0.27, 0.13, "sandbag", Vector3(90, 0, 0))
	_noshadow(Props.cyl(gw, _wp(gw, 54.6, -2.6, 0.185), 0.32, 0.02, "red_paint", Vector3(90, 0, 0)))
	_noshadow(Props.cyl(gw, _wp(gw, 54.6, -2.6, 0.2), 0.08, 0.02, "brass", Vector3(90, 0, 0)))
	Props.pipe(gw, _wp(gw, 54.6, -2.28, 0.06), _wp(gw, 54.6, -0.6, 0.06), 0.03, "red_paint")
	Props.cyl(gw, _wp(gw, 55.02, -3.0, 0.08), 0.03, 0.2, "brass")
	_wb(gw, 54.98, -3.02, 55.06, -2.98, 0.0, 0.12, "iron")
	# ---- the miners' patron in her niche on the second landing: Saint Barbara with her tower, a candle, a sprig of fir
	var sa: float = -10.6
	var sy: float = -6.8
	_wb(gn, sa - 0.32, sy, sa + 0.32, sy + 0.04, 0.0, 0.22, "walnut")
	for sd: float in [-0.3, 0.26]:
		_wb(gn, sa + sd, sy + 0.04, sa + sd + 0.04, sy + 0.72, 0.0, 0.18, "walnut")
	_noshadow(_wb(gn, sa - 0.26, sy + 0.04, sa + 0.26, sy + 0.72, 0.0, 0.015, "cloth_navy", false))
	for rf: float in [-1.0, 1.0]:
		Props.obox(gn, _wp(gn, sa, sy + 0.82, 0.1) + Vector3(rf * 0.17, 0, 0), Vector3(0.42, 0.03, 0.24), "walnut", Vector3(0, 0, rf * -28.0))
	_noshadow(Props.cone(gn, _wp(gn, sa, sy + 0.23, 0.1), 0.085, 0.38, "cloth_cream"))
	_noshadow(Props.obox(gn, _wp(gn, sa, sy + 0.25, 0.065), Vector3(0.15, 0.34, 0.03), "cloth_red"))
	_noshadow(Props.ball(gn, _wp(gn, sa, sy + 0.46, 0.1), Vector3(0.075, 0.085, 0.075), "wax"))
	_noshadow(Props.cyl(gn, _wp(gn, sa, sy + 0.515, 0.1), 0.03, 0.025, "gilt"))
	Props.cyl(gn, _wp(gn, sa - 0.14, sy + 0.14, 0.1), 0.04, 0.2, "limewash")
	_noshadow(Props.cone(gn, _wp(gn, sa - 0.14, sy + 0.275, 0.1), 0.05, 0.07, "roof"))
	Props.cyl(gn, _wp(gn, sa + 0.17, sy + 0.09, 0.14), 0.014, 0.1, "wax")
	_noshadow(Props.cyl(gn, _wp(gn, sa + 0.17, sy + 0.045, 0.14), 0.03, 0.01, "brass"))
	_noshadow(Props.obox(gn, _wp(gn, sa + 0.02, sy + 0.05, 0.18), Vector3(0.18, 0.015, 0.05), "shutter_green", Vector3(0, 25, 0)))
	_plate(gn, sa, sy - 0.12, 0.8, 0.12, "HL. BARBARA  ·  GLÜCK AUF", 12, "brass_plate")
	# ---- the top landing: the lamp shelf by the door and its rule
	_wall_shelf(gn, -7.9, -5.5, 1.45, 0.2)
	for lk: int in 5:
		_pit_lamp(gn, -7.65 + lk * 0.48, 1.45, 0.1)
	_plate(gn, -6.7, 2.0, 0.84, 0.14, "NUR MIT GELEUCHT", 18)
	# ---- the south wall over the foot of the stairs: the air duct up to the roof, a cable tray across, seep marks
	_wb(gs, -5.95, DY + 3.3, -5.35, 3.95, 0.0, 0.28, "zinc")
	var fy: float = DY + 3.3
	while fy < 3.9:
		_wb(gs, -5.98, fy, -5.32, fy + 0.05, 0.0, 0.31, "iron")
		fy += 1.6
	_noshadow(_wb(gs, -5.9, DY + 3.28, -5.4, DY + 3.3, 0.03, 0.25, "steel_grate", false))
	_wb(gs, -15.6, -7.33, -6.1, -7.3, 0.04, 0.3, "steel_grate")
	var tx: float = -15.2
	while tx < -6.2:
		_wb(gs, tx - 0.02, -7.5, tx + 0.02, -7.33, 0.0, 0.31, "iron")
		tx += 2.2
	for cb: Array in [[0.1, 0.03, "rubber"], [0.18, 0.022, "rubber"], [0.25, 0.03, "black_paint"]]:
		Props.strut(gs, _wp(gs, -15.6, -7.3 + float(cb[1]), float(cb[0])), _wp(gs, -6.1, -7.3 + float(cb[1]), float(cb[0])), float(cb[1]) * 2.0, str(cb[2]), true)
	for sm: Array in [[-15.2, -6.9, 0.6, 3.2], [-12.8, -3.0, 0.8, 2.6], [-7.6, -1.2, 0.5, 2.2]]:
		_noshadow(B(Vector3(float(sm[0]), float(sm[1]) - float(sm[3]), 59.846), Vector3(float(sm[0]) + float(sm[2]), float(sm[1]), 59.849), "water_stain", false))
	# ---- the depth scale painted on the east wall beside flight B: a tick a metre, a long one every four
	for m: int in range(1, 12):
		var off: float = 0.017 if -float(m) < DY + 1.4 else 0.002
		_noshadow(B(Vector3(-4.15 - off - 0.002, -float(m) - 0.015, 54.25), Vector3(-4.15 - off, -float(m) + 0.015, 54.25 + (0.5 if m % 4 == 0 else 0.25)), "enamel_plate", false))
	# ---- wet on the landings, webs under the roof
	Props.puddle(dress, Vector3(-7.6, DY, 58.0), 1.1, 0.7, 15.0)
	Props.puddle(dress, Vector3(-14.3, -8.0, 47.1), 0.8, 0.5, -20.0)
	Props.cobweb(dress, Vector3(-15.85, 3.98, 59.85), 90.0, 1.0)
	Props.cobweb(dress, Vector3(-4.15, 3.98, 59.85), 180.0, 1.0)
	Props.cobweb(dress, Vector3(-4.15, 3.98, 46.15), -90.0, 0.8)


# ---------------------------------------------------------------- the ramps

func _detail_ramps() -> void:
	# an air main on the east posts of each ramp and two cables on the west ones, both following the floor 2.75 m up:
	# over every head and over the bulkhead lamps
	for r: Array in [[17.5, 22.5, 90.0, 101.0], [41.5, 47.5, 82.0, 101.0], [71.5, 76.5, 98.0, 112.0]]:
		var x0: float = float(r[0])
		var x1: float = float(r[1])
		var z0: float = float(r[2])
		var z1: float = float(r[3])
		var za: float = z0 + 0.3
		var zb: float = z1 - 0.3
		Props.pipe(dress, Vector3(x1 - 0.58, lerpf(DY, CY, (za - z0) / (z1 - z0)) + 2.75, za),
			Vector3(x1 - 0.58, lerpf(DY, CY, (zb - z0) / (z1 - z0)) + 2.75, zb), 0.07, "zinc")
		for ze: float in [za, zb]:
			var ey: float = lerpf(DY, CY, (ze - z0) / (z1 - z0)) + 2.75
			Props.pipe(dress, Vector3(x1 - 0.58, ey, ze), Vector3(x1 - 0.15, ey, ze), 0.07, "zinc")
		var prev: Vector3 = Vector3(x0 + 0.5, lerpf(DY, CY, (za - z0) / (z1 - z0)) + 2.85, za)
		var z: float = z0 + 1.2
		while z < z1 - 0.8:
			var fy: float = lerpf(DY, CY, (z - z0) / (z1 - z0))
			B(Vector3(x1 - 0.67, fy + 2.66, z - 0.02), Vector3(x1 - 0.44, fy + 2.84, z + 0.02), "iron")
			var cur: Vector3 = Vector3(x0 + 0.5, fy + 2.85, z)
			B(Vector3(x0 + 0.44, fy + 2.83, z - 0.02), Vector3(x0 + 0.6, fy + 2.87, z + 0.02), "iron")
			for off: float in [0.0, 0.07]:
				Props.cable(dress, prev + Vector3(off, 0, 0), cur + Vector3(off, 0, 0), 0.1, 0.012, 6, "rubber")
			prev = cur
			z += 2.6


## T-393 (UPDATE 29): lamps for the places the capture audit found black (docs/u29/t393_kaltenbrunn.md has the list
## with its cameras). Every lamp has its fixture; none has a shadow or a collider; the lanterns stand against a wall
## or on the ballast beside the rolling stock, where nothing walks. Called last by build_dressing.
func _dress_u29() -> void:
	var y: float = CY
	# Core Vault: the four pillars carried a caged lamp on the face toward the pit only, so the aisles behind them,
	# the pillars' own backs and the installers' bench in the south-east corner stayed black after the power
	for bl: Array in [[Vector3(21.98, y + 2.5, 105.0), 90.0], [Vector3(46.02, y + 2.5, 105.0), -90.0],
			[Vector3(21.98, y + 2.5, 127.0), 90.0], [Vector3(46.02, y + 2.5, 127.0), -90.0]]:
		bulkhead("I_CORE", bl[0], float(bl[1]))
		power("I_CORE", (bl[0] as Vector3) + Basis(Vector3.UP, deg_to_rad(float(bl[1]))) * Vector3(0, 0, -0.4), 10.0, 1.7, INCAND)
	# the lab's drift (x 49..76.5 at the Core's level): one lamp in 27 m; two more on alternate walls, and a
	# lantern for the way through before the power
	bulkhead("I_CORE", Vector3(55.0, y + 2.6, 117.83), 0.0, "sodium")   # (mid-bay: the drift's props stand at 50.5 + 3 k)
	power("I_CORE", Vector3(55.0, y + 2.4, 117.0), 10.0, 1.9)
	bulkhead("I_CORE", Vector3(67.0, y + 2.6, 112.17), 180.0, "sodium")
	power("I_CORE", Vector3(67.0, y + 2.4, 113.0), 10.0, 1.9)
	_hurricane(Vector3(58.0, y, 117.55), 1.2)
	# the three ramps: a second lantern near the head of each (from the top the way down was a black hole)
	for r: Array in [[17.5, 22.5, 90.0, 101.0], [41.5, 47.5, 82.0, 101.0], [71.5, 76.5, 98.0, 112.0]]:
		var t: float = 2.5 / (float(r[3]) - float(r[2]))   # 2.5 m down: between the first two sets of props on every ramp
		_hurricane(Vector3(float(r[1]) - 0.55, lerpf(DY, CY, t) - 0.04, float(r[2]) + 2.5), 1.2)
	# Rail Yard before the power: the locomotive and the boxcar were two black shapes (by day as well); a lantern on
	# the ballast shoulder by the locomotive's smokebox and one in the six-foot beside the boxcar
	_hurricane(Vector3(50.2, 0.0, 28.4), 1.4)
	_hurricane(Vector3(55.1, 0.0, 25.6), 1.3)
	# the gatehouse lane: the hoist house's north face (the wall a player sees coming down the lane) carried a caged
	# lamp over its iron door that never lit. It comes on with the yard's power now (its glow and its light)
	var hg: Node3D = Props.group(G("A_MINEHEAD"), "BulkheadGlow", Vector3(20.0, 3.45, 10.0), 0.0)
	_noshadow(Props.cyl(hg, Vector3(0, 0, -0.1), 0.1, 0.15, "sodium", Vector3(90, 0, 0)))
	power("A_MINEHEAD", Vector3(20.0, 3.25, 9.3), 11.0, 1.8)
	# the maintenance stairs' foot: one caged lamp for the whole bottom landing left its west half red after the power
	bulkhead("E_LIFT", Vector3(-15.83, DY + 2.6, 57.0), -90.0, "sodium")
	power("E_LIFT", Vector3(-15.2, DY + 2.4, 57.0), 10.0, 1.8, SODIUM, false, {}, 0.4)
	# Salt Chapel, west aisle: the confessional was a black box at the end of an unlit wall
	Props.wall_lamp(dress, Vector3(-15.83, DY + 2.4, 86.6), -90.0)
	lamp(Vector3(-15.1, DY + 2.3, 86.6), Color(1.0, 0.68, 0.38), 0.9, 8.0, 0.1)
	# the maintenance stairs' head (n0_M_top, n1_M_top): the stair house runs to z 60 and the landscape's shelf ends at
	# z 58 (KaltenTerrain.SHELF_MAX), so the snow hillside's first cell (z 56..62, rising to 3.6 m at z 60) came up
	# through the room's south end as a pale blank slab. A concrete block fills that end from the ground line to the
	# roof (drawn only, no collider: nothing stands there, the flights and landings are all below it)
	_noshadow(B(Vector3(-15.98, -0.12, 55.9), Vector3(-4.02, 3.99, 59.98), "concrete", false))
	# Salt Chapel, the pews (n1_F_from_lift): every face a player sees coming in from the lift or the stairs looks
	# north, away from the chandeliers, so the pews were black slabs after the power. Two of the north wall's sconces
	# (they had a glow and no light) light them now
	for sx: float in [-1.0, 21.0]:
		power("F_CHAPEL", Vector3(sx, DY + 3.3, 61.3), 14.0, 1.5, CHAPEL_LAMP, false, {}, 0.4)
	# Rail Yard, the east lane after the power (n1_B_east_lane): the locomotive's east side was a black wall beside
	# the lane; a third gooseneck on the east wall opposite its cab
	goose("B_RAILYARD", Vector3(59.85, 3.5, 32.0), 90.0)
	# the Administration's upper floor: its ceiling was the underside of the eaves slab (stucco, 6.9 m), flat and blotchy
	# over both rooms (n1_C_upper_s, n1_C_radio_room). Boarded like the lobby's ceiling below it (drawn only, under the
	# slab; the beams stand 8 cm proud of it)
	_noshadow(B(Vector3(-15.84, 6.865, 8.16), Vector3(-0.16, 6.895, 31.84), "floorboards", false))
	# the lab's drift, its first timber sets (n1_R_h_corridor): the faces a player sees walking in from the vault look
	# west, and every lamp of the drift hangs east of them, so they had only the heart's violet (the Core's ambient
	# and the vault's flood through the door) and read purple beside the warm rock. A caged lamp over the vault door,
	# on the drift's side, puts them in lamp light
	bulkhead("I_CORE", Vector3(49.17, CY + 2.95, 115.0), -90.0, "sodium")
	power("I_CORE", Vector3(49.75, CY + 2.8, 115.0), 10.0, 1.9)
	_chapel_salt()


## T-393: the Salt Chapel's walls read as smeared wood (n1_F_east, n1_F_north_w): the shared "halite" lays its strata
## 28 m long and 3 m high (0.035 tiles a metre along, 0.3 up), which on a 30 m wall is one streak. The chapel's own
## copy lays them 10 m long: still strata, no longer a smear. Same textures and the same name (MapAmbience finds the
## salt by "mats_halite"), in the chapel only; the shared material and every other salt face are untouched.
var _chapel_halite: StandardMaterial3D = null
func _chapel_salt() -> void:
	var src: Material = Mats.get_mat("halite")
	if not (src is StandardMaterial3D):
		return
	if _chapel_halite == null:
		_chapel_halite = src.duplicate() as StandardMaterial3D
		_chapel_halite.uv1_scale = Vector3(0.1, 0.3, 0.1)
	var box: AABB = AABB(Vector3(-17.0, DY - 1.0, 59.0), Vector3(58.0, 16.5, 32.0))
	for root: Node3D in [geo, dress]:
		for n: Node in root.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.material_override == src and box.has_point(_xform_to_root(mi).origin):
				mi.material_override = _chapel_halite


## Readability before power (D-063). The depths stay dark and red, but a player can find the way and see a
## zombie at ~15 m: more battery emergency lamps and a few hurricane lanterns, a dim red fill in the Generator
## Hall, and luminous-paint guide strips (period air-raid Leuchtfarbe) along the ramps, the depths stair flights and
## the depths doorways. All decorative and non-colliding.
func _dress_readability() -> void:
	var y: float = DY
	# Generator Hall: emergency lamps all round the walls (they already burn at the NW and E walls)
	for e: Array in [[Vector3(64.0, y + 2.8, 60.33), 180.0], [Vector3(52.0, y + 2.8, 81.67), 0.0], [Vector3(76.5, y + 2.8, 81.67), 0.0],
			[Vector3(40.17, y + 2.8, 66.0), -90.0], [Vector3(40.17, y + 2.8, 78.5), -90.0], [Vector3(83.83, y + 2.8, 66.0), 90.0]]:
		emergency(e[0], float(e[1]), 0.9, 10.0)
	# a broad, shadowless red fill between the turbines (the emergency lamps' bounce)
	lamp(Vector3(56.0, y + 6.0, 75.5), Color(1.0, 0.42, 0.3), 1.1, 18.0, 0.0)
	lamp(Vector3(72.0, y + 6.0, 64.5), Color(1.0, 0.42, 0.3), 1.1, 18.0, 0.0)
	lamp(Vector3(46.0, y + 5.0, 66.0), Color(1.0, 0.42, 0.3), 0.8, 14.0, 0.0)
	# hurricane lanterns left on the turbine plinths and the crates by the shift crews
	for lp: Vector3 in [Vector3(53.5, y + 0.7, 67.35), Vector3(66.5, y + 0.7, 72.65), Vector3(71.5, y + 0.7, 67.35), Vector3(40.68, y + 0.9, 81.33),
			Vector3(40.6, y + 1.0, 60.6), Vector3(47.6, y + 0.7, 72.7), Vector3(60.4, y + 0.7, 72.7)]:
		_hurricane(lp, 1.1)
	# the shift's lantern left on the floor by the Hauptschalter's dais (the switch reads in the dark)
	_hurricane(Vector3(44.1, y, 62.9), 1.4)
	# Chapel: emergency lamps on the long walls and the south wall
	for e2: Array in [[Vector3(-15.83, y + 2.9, 75.0), -90.0], [Vector3(39.83, y + 2.9, 66.0), 90.0], [Vector3(39.83, y + 2.9, 84.0), 90.0],
			[Vector3(2.0, y + 3.0, 89.64), 0.0]]:
		emergency(e2[0], float(e2[1]), 0.8, 9.0)
	# a dim bounce over the pews (the nave is 56 m wide and its chandeliers need the power): the votive racks'
	# and the altar candles' amber off the salt, with only a little of the emergency red in it (T-062)
	for fx: float in [0.0, 24.0]:
		lamp(Vector3(fx, y + 5.5, 72.0), Color(1.0, 0.56, 0.34), 1.05, 15.0, 0.0)
	# Core ramps and the H corridor: luminous strips on both floor edges and a stripe along both walls at hip height
	var ramps: Array = [[17.5, 22.5, 90.0, 101.0], [41.5, 47.5, 82.0, 101.0], [71.5, 76.5, 98.0, 112.0]]
	for r: Array in ramps:
		var x0: float = float(r[0])
		var x1: float = float(r[1])
		var z0: float = float(r[2])
		var z1: float = float(r[3])
		var za: float = z0 + 0.25
		var zb: float = z1 - 0.15
		var ya: float = lerpf(DY, CY, (za - z0) / (z1 - z0))
		var yb: float = lerpf(DY, CY, (zb - z0) / (z1 - z0))
		for sx: float in [x0 + 0.62, x1 - 0.62]:
			_lumi_line(Vector3(sx, ya + 0.035, za), Vector3(sx, yb + 0.035, zb), 0.07)
		for wx: float in [x0 + 0.17, x1 - 0.17]:
			_lumi_line(Vector3(wx, ya + 1.0, za), Vector3(wx, yb + 1.0, zb), 0.05, true)
	for sz: float in [112.6, 117.4]:
		_lumi_line(Vector3(49.5, CY + 0.035, sz), Vector3(76.0, CY + 0.035, sz), 0.07)
	# stair flights below ground: luminous dashes at both ends of every second tread's nosing
	for s: Array in _stairs:
		if float(s[4]) > -1.0 or str(s[6]) != "concrete":
			continue
		var steps: int = int(ceil((float(s[5]) - float(s[4])) / 0.22))
		for k: int in steps:
			if k % 2 == 1:
				continue
			var t0: float = float(k) / float(steps)
			var t1: float = float(k + 1) / float(steps)
			var za: float = lerpf(float(s[2]), float(s[3]), t0)
			var zb: float = lerpf(float(s[2]), float(s[3]), t1)
			var yb: float = lerpf(float(s[4]), float(s[5]), t1)
			var nz: float = za + (zb - za) * 0.06
			for e: Array in [[float(s[0]) + 0.08, float(s[0]) + 0.42], [float(s[1]) - 0.42, float(s[1]) - 0.08]]:
				_noshadow(B(Vector3(float(e[0]), yb + 0.004, nz - 0.025), Vector3(float(e[1]), yb + 0.012, nz + 0.025), "lumi_paint", false))
	# depths doorways: luminous jamb strips on both faces (door, width, yaw)
	for d: Array in [[Vector3(40, y, 72), 2.6, 90.0, true], [Vector3(60, y, 82), 2.6, 0.0, true], [Vector3(44.5, y, 82), 5.0, 0.0, true],
			[Vector3(25, y, 60), 4.0, 0.0, false], [Vector3(-12, y, 60), 3.0, 0.0, false], [Vector3(20, y, 90), 4.0, 0.0, false],
			[Vector3(74, y, 98), 4.0, 0.0, true], [Vector3(20, CY, 101), 4.0, 0.0, true], [Vector3(44.5, CY, 101), 5.0, 0.0, true],
			[Vector3(49, CY, 115), 4.0, 90.0, true]]:
		var g: Node3D = Props.group(dress, "LumiJambs", d[0], float(d[2]))
		var hw: float = float(d[1]) * 0.5
		var trimmed: bool = bool(d[3])
		var face: float = T * 0.5 + (0.075 if trimmed else 0.004)
		for f: float in [-1.0, 1.0]:
			for side: float in [-1.0, 1.0]:
				var x: float = side * (hw + (0.07 if trimmed else 0.06))
				_noshadow(Props.block(g, Vector3(x - 0.025, 0.15, f * face), Vector3(x + 0.025, DOOR_H - 0.1, f * (face + 0.015)), "lumi_paint", false))


## A straight luminous-paint strip from a to b (on a floor, or a wall stripe if `wall`).
func _lumi_line(a: Vector3, b: Vector3, w: float, wall: bool = false) -> void:
	var d: Vector3 = b - a
	var mid: Vector3 = (a + b) * 0.5
	var pitch: float = rad_to_deg(atan2(-d.y, absf(d.z))) * (1.0 if d.z > 0.0 else -1.0)
	var yaw: float = 90.0 if absf(d.x) > absf(d.z) else 0.0
	var size: Vector3 = Vector3(w if not wall else 0.012, 0.012 if not wall else w, d.length())
	if yaw != 0.0:
		size = Vector3(d.length(), size.y, w)
		_noshadow(Props.obox(dress, mid, size, "lumi_paint"))
		return
	_noshadow(Props.obox(dress, mid, size, "lumi_paint", Vector3(pitch, 0, 0)))


## A hurricane lantern standing at p (base), with its own small warm light.
func _hurricane(p: Vector3, energy: float = 0.8) -> void:
	Props.cyl(dress, p + Vector3(0, 0.03, 0), 0.07, 0.06, "rust")
	_noshadow(Props.ball(dress, p + Vector3(0, 0.15, 0), Vector3(0.11, 0.16, 0.11), "lantern_glass"))
	for a: float in [0.0, 120.0, 240.0]:
		var o: Vector3 = Vector3(cos(deg_to_rad(a)), 0, sin(deg_to_rad(a))) * 0.065
		Props.strut(dress, p + o + Vector3(0, 0.05, 0), p + o + Vector3(0, 0.26, 0), 0.01, "rust")
	Props.cyl(dress, p + Vector3(0, 0.27, 0), 0.05, 0.03, "rust")
	Props.cable(dress, p + Vector3(-0.07, 0.28, 0), p + Vector3(0.07, 0.28, 0), -0.08, 0.006, 4, "iron")
	lamp(p + Vector3(0, 0.3, 0), Color(1.0, 0.62, 0.3), energy, 6.5, 0.15, 0.0, false, 6.0)


## Window frames per zone style (local +Z = inside, as the window table's inward yaw).
func _dress_windows() -> void:
	for w: Array in WINDOWS:
		var p: Vector3 = w[2]
		var yaw: float = float(w[3])
		var zone: String = str(w[1])
		var g: Node3D = Props.group(dress, "WindowDress", p, yaw)
		var hw: float = 0.8
		match zone:
			"C_ADMIN":
				var outer: Node3D = Props.group(g, "Outer", Vector3(0, 0, -T * 0.5), 180.0)
				_admin_surround(outer, true)
				Props.block(g, Vector3(-hw - 0.1, SILL - 0.05, T * 0.5), Vector3(hw + 0.1, SILL, T * 0.5 + 0.15), "beam")
			"D_BARRACKS":
				for s: float in [1.0, -1.0]:
					var f: float = s * T * 0.5
					Props.block(g, Vector3(-hw - 0.12, SILL - 0.04, f), Vector3(-hw, WTOP + 0.12, f + s * 0.06), "beam")
					Props.block(g, Vector3(hw, SILL - 0.04, f), Vector3(hw + 0.12, WTOP + 0.12, f + s * 0.06), "beam")
					Props.block(g, Vector3(-hw - 0.12, WTOP, f), Vector3(hw + 0.12, WTOP + 0.14, f + s * 0.07), "beam")
				Props.block(g, Vector3(-hw - 0.15, SILL - 0.06, -T * 0.5 - 0.2), Vector3(hw + 0.15, SILL, T * 0.5 + 0.12), "beam")
				_noshadow(Props.block(g, Vector3(-hw - 0.1, SILL, -T * 0.5 - 0.18), Vector3(hw + 0.1, SILL + 0.06, -T * 0.5 - 0.02), "snow", false))
				for s2: float in [-1.0, 1.0]:
					var sh: Node3D = Props.group(g, "Shutter", Vector3(s2 * (hw + 0.14), SILL, -T * 0.5 - 0.04), s2 * 105.0)
					Props.block(sh, Vector3(-0.03, 0, 0), Vector3(0.03, WTOP - SILL + 0.1, s2 * -0.78), "planks")
			"F_CHAPEL":
				Props.pit_prop(g, Vector3(0, 0, T * 0.5 + 0.2), 0.0, 2.2, WTOP + 0.1)
				Props.crystal_cluster(g, Vector3(-0.5, SILL, 0.0), int(p.x * 7.0 + p.z), 0.4, "salt_crystal")
			"G_GENERATOR", "H_LAB":
				var key: String = "machine_grey" if zone == "G_GENERATOR" else "enamel_white"
				var f2: float = T * 0.5
				Props.block(g, Vector3(-hw - 0.1, SILL - 0.06, f2), Vector3(hw + 0.1, SILL, f2 + 0.1), key)
				Props.block(g, Vector3(-hw - 0.1, WTOP, f2), Vector3(hw + 0.1, WTOP + 0.12, f2 + 0.06), key)
				for s3: float in [-1.0, 1.0]:
					Props.block(g, Vector3(s3 * hw - 0.06, SILL, f2), Vector3(s3 * hw + 0.06, WTOP, f2 + 0.06), key)
			_:   # brick: concrete lintel and sill, snow outside
				Props.block(g, Vector3(-hw - 0.2, WTOP, -T * 0.5 - 0.04), Vector3(hw + 0.2, WTOP + 0.24, T * 0.5 + 0.04), "concrete")
				Props.block(g, Vector3(-hw - 0.12, SILL - 0.08, -T * 0.5 - 0.14), Vector3(hw + 0.12, SILL, T * 0.5 + 0.04), "concrete")
				_noshadow(Props.block(g, Vector3(-hw - 0.08, SILL, -T * 0.5 - 0.13), Vector3(hw + 0.08, SILL + 0.07, -T * 0.5 + 0.02), "snow", false))


## Door trims (both faces) for the buyable doors and the open doorways.
func _dress_doors() -> void:
	var trims: Array = [
		# (T-239: every trim is its doorway's width, DW. The 2.6 m doorways carried 2.0 m trims: on a shut door they read as a
		# frame laid on the leaf, and once the door was bought both jamb strips hung in the open doorway 0.16 m off the wall,
		# as they always did in the lab's six open doorways. The Administration's upstairs trim stood a metre east of its
		# doorway (x -8 for the opening at x -9), one jamb in the middle of the opening.)
		[Vector3(40, 0, 25), 90.0, DW, DOOR_H, "concrete"], [Vector3(0, 0, 25), 90.0, DW, DOOR_H, "stucco_trim"],
		[Vector3(-8, 0, 32), 0.0, DW, DOOR_H, "beam"], [Vector3(40, 0, 40), 90.0, DW, DOOR_H, "concrete"],
		[Vector3(25, 0, 46), 0.0, DW, DOOR_H, "machine_grey"], [Vector3(-10, 0, 46), 0.0, DW, DOOR_H, "machine_grey"],
		[Vector3(-9, 3.8, 16), 0.0, 1.6, DOOR_H, "beam"],
		[Vector3(40, DY, 72), 90.0, DW, DOOR_H, "machine_grey"], [Vector3(60, DY, 82), 0.0, DW, DOOR_H, "machine_grey"],
		[Vector3(44.5, DY, 82), 0.0, 5.0, DOOR_H, "machine_grey"],
		[Vector3(60, DY, 88), 0.0, DW, DOOR_H, "enamel_white"], [Vector3(76, DY, 88), 0.0, DW, DOOR_H, "enamel_white"],
		[Vector3(93, DY, 88), 0.0, DW, DOOR_H, "enamel_white"], [Vector3(60, DY, 92), 0.0, DW, DOOR_H, "enamel_white"],
		[Vector3(76, DY, 92), 0.0, DW, DOOR_H, "enamel_white"], [Vector3(93, DY, 92), 0.0, DW, DOOR_H, "enamel_white"],
		[Vector3(74, DY, 98), 0.0, 4.0, DOOR_H, "machine_grey"],
		[Vector3(20, CY, 101), 0.0, 4.0, DOOR_H, "iron"], [Vector3(44.5, CY, 101), 0.0, 5.0, DOOR_H, "iron"],
		[Vector3(49, CY, 115), 90.0, 4.0, DOOR_H, "iron"], [Vector3(34, CY, 131), 0.0, 4.0, DOOR_H, "iron"],
	]
	for d: Array in trims:
		var g: Node3D = Props.group(dress, "DoorTrim", d[0], float(d[1]))
		var w: float = float(d[2])
		var h: float = float(d[3])
		var key: String = str(d[4])
		for s: float in [1.0, -1.0]:
			var f: float = s * T * 0.5
			Props.block(g, Vector3(-w * 0.5 - 0.14, 0, f), Vector3(-w * 0.5, h + 0.14, f + s * 0.07), key)
			Props.block(g, Vector3(w * 0.5, 0, f), Vector3(w * 0.5 + 0.14, h + 0.14, f + s * 0.07), key)
			Props.block(g, Vector3(-w * 0.5 - 0.14, h, f), Vector3(w * 0.5 + 0.14, h + 0.18, f + s * 0.08), key)
		if key == "machine_grey" or key == "iron":
			for s2: float in [1.0, -1.0]:
				for k: int in 5:
					Props.block(g, Vector3(-w * 0.5 + k * w * 0.25 - 0.12, h + 0.02, s2 * (T * 0.5 + 0.075)),
						Vector3(-w * 0.5 + k * w * 0.25 + 0.12, h + 0.14, s2 * (T * 0.5 + 0.085)), "yellow_paint" if k % 2 == 0 else "black_paint")


func _dress_treads() -> void:
	for s: Array in _stairs:
		var x0: float = float(s[0])
		var x1: float = float(s[1])
		var z_low: float = float(s[2])
		var z_high: float = float(s[3])
		var y_low: float = float(s[4])
		var y_high: float = float(s[5])
		var rise: float = y_high - y_low
		var steps: int = int(ceil(rise / 0.22))
		for k: int in steps:
			var t0: float = float(k) / float(steps)
			var t1: float = float(k + 1) / float(steps)
			var za: float = lerpf(z_low, z_high, t0)
			var zb: float = lerpf(z_low, z_high, t1)
			var yb: float = lerpf(y_low, y_high, t1)
			B(Vector3(x0, maxf(y_low, yb - 0.6), minf(za, zb)), Vector3(x1, yb - 0.04, maxf(za, zb)), str(s[7]))
			B(Vector3(x0, yb - 0.04, minf(za, zb) - 0.02), Vector3(x1, yb, maxf(za, zb) + 0.02), str(s[6]))
			if str(s[6]) == "concrete":
				var nz: float = za + (zb - za) * 0.06
				B(Vector3(x0, yb - 0.005, nz - 0.04), Vector3(x1, yb + 0.004, nz + 0.04), "yellow_paint")
		# a pipe handrail on the +X side
		var rail_x: float = x1 - 0.06
		var mid: Vector3 = Vector3(rail_x, (y_low + y_high) * 0.5 + 0.95, (z_low + z_high) * 0.5)
		var rail_len: float = Vector2(z_high - z_low, rise).length()
		var ang: float = rad_to_deg(atan2(rise, absf(z_high - z_low))) * (1.0 if z_high < z_low else -1.0)
		Props.obox(dress, mid, Vector3(0.05, 0.05, rail_len), "iron" if str(s[6]) == "concrete" else "furniture", Vector3(ang, 0, 0))
		var posts: int = int(rail_len / 1.2)
		for k2: int in posts + 1:
			var t: float = float(k2) / float(maxi(1, posts))
			B(Vector3(rail_x - 0.02, lerpf(y_low, y_high, t), lerpf(z_low, z_high, t) - 0.02),
				Vector3(rail_x + 0.02, lerpf(y_low, y_high, t) + 0.95, lerpf(z_low, z_high, t) + 0.02), "iron")


## UPDATE 10 section 5 (T-161): the living world beyond the yard. The .tscn only carries the Landscape node (MapRoot adds the MapAmbience from map01_ambience.json):
## KaltenLandscape builds the valley, ridges, forest, rail line, cable car and siren at load time (the old prism
## mountains and cone firs of _dress_mountains are gone); MapAmbience runs the sky, the war and the reactive details
## from data/gravelight/map01_ambience.json. Neither collides.
func build_landscape() -> void:
	var land: Node3D = Node3D.new()
	land.set_script(load("res://gravelight/world/landscape/kalten_landscape.gd"))
	land.name = "Landscape"
	map_root.add_child(land)


func _dress_weather() -> void:
	var snow: Node3D = Node3D.new()
	snow.set_script(load("res://gravelight/world/snowfall.gd"))
	snow.name = "Snowfall"
	snow.set("areas", [AABB(Vector3(0.5, 0, 0.5), Vector3(39, 14, 31)), AABB(Vector3(40.5, 0, 14.5), Vector3(19, 14, 33)),
		AABB(Vector3(-22, 0, -16), Vector3(90, 16, 15)), AABB(Vector3(-36, 0, 0), Vector3(19, 16, 46)),
		AABB(Vector3(61, 0, 0), Vector3(16, 16, 50))] as Array[AABB])
	snow.set("density", 1.2)
	dress.add_child(snow)
	snow.set_meta("keep", true)
	var motes: Node3D = Node3D.new()
	motes.set_script(load("res://gravelight/world/snowfall.gd"))
	motes.name = "DustMotes"
	motes.set("areas", [AABB(Vector3(-15, DY + 0.5, 61), Vector3(54, 9, 28)), AABB(Vector3(41, DY + 0.5, 61), Vector3(42, 8, 20)),
		AABB(Vector3(53, DY + 0.3, 83), Vector3(48, 3, 14)), AABB(Vector3(20, CY + 0.5, 102), Vector3(28, 10, 28)),
		AABB(Vector3(-15, 0.3, 33), Vector3(54, 3.4, 12))] as Array[AABB])
	motes.set("motes", true)
	dress.add_child(motes)
	motes.set_meta("keep", true)


# ================================================================== the wall-buy audit (T-227)

## T-227: a bracket lamp over every chalk outline (its light is the BuyLight build_gameplay makes).
func _dress_buy_lamps() -> void:
	for b: Array in BUYS:
		var out: Vector3 = Basis(Vector3.UP, deg_to_rad(float(b[2]))) * Vector3(0, 0, -1)
		Props.wall_lamp(dress, (b[1] as Vector3) + Vector3(0, 0.95, 0) - out * 0.03, float(b[2]))


## T-227 (the owner: "make sure all wall weapon buys look good on both maps"): before the batching, every wall-buy's front
## is checked against everything drawn: nothing may stand in the 1.8 x 1.2 m window in front of the chalk out to 1 m (the
## board, the gun and its label are WallBuy's own, built at load), and the chalk must hang on a collider (a world box
## within 0.1 m behind its plane), never float. The lamps are by construction (one BuyLight per entry). One line per buy;
## returns the number of blocked or floating ones. (The same check is gen_map00's.)
func _audit_wall_buys() -> int:
	var bad: int = 0
	var meshes: Array = []
	for root: Node3D in [dress, geo]:
		meshes.append_array(root.find_children("*", "MeshInstance3D", true, false))
	var bodies: Array = geo.find_children("*", "StaticBody3D", true, false)
	for b: Array in BUYS:
		var pos: Vector3 = b[1]
		var basis: Basis = Basis(Vector3.UP, deg_to_rad(float(b[2])))
		var out: Vector3 = basis * Vector3(0, 0, -1)
		var side: Vector3 = basis * Vector3(1, 0, 0)
		var c1: Vector3 = pos + out * 0.03 - side * 0.9 + Vector3(0, -0.6, 0)
		var c2: Vector3 = pos + out * 1.0 + side * 0.9 + Vector3(0, 0.6, 0)
		var win: AABB = AABB(c1.min(c2), (c2 - c1).abs())
		var hits: PackedStringArray = []
		for n: Node in meshes:
			var mi: MeshInstance3D = n as MeshInstance3D
			if mi.mesh == null or not mi.visible:
				continue
			var ab: AABB = _xform_to_root(mi) * mi.get_aabb()
			if ab.intersects(win) and ab.intersection(win).get_volume() > 0.0005:
				hits.append("%s(%s @ %s)" % [mi.name, mi.get_parent().name, str(ab.get_center().snapped(Vector3(0.01, 0.01, 0.01)))])
		var behind: Vector3 = pos - out * 0.08
		var on_wall: bool = false
		for n2: Node in bodies:
			var body: StaticBody3D = n2 as StaticBody3D
			for c: Node in body.get_children():
				var cs: CollisionShape3D = c as CollisionShape3D
				if cs == null or not (cs.shape is BoxShape3D):
					continue
				var lp: Vector3 = (_xform_to_root(body) * cs.transform).affine_inverse() * behind
				var half: Vector3 = (cs.shape as BoxShape3D).size * 0.5
				if absf(lp.x) <= half.x and absf(lp.y) <= half.y and absf(lp.z) <= half.z:
					on_wall = true
					break
			if on_wall:
				break
		var ok: bool = hits.is_empty() and on_wall
		print("WALLBUY_AUDIT %-12s %s%s%s" % [str(b[0]), "clear" if ok else "BLOCKED", "" if on_wall else " (nothing behind the chalk)", "" if hits.is_empty() else ": " + ", ".join(hits)])
		if not ok:
			bad += 1
	return bad


# ================================================================== batching

## Merges every static primitive mesh (collision visuals + dressing) into one ArrayMesh per
## (material, shadow mode, 12 m cell). Materials are world-triplanar, so baking transforms into vertices
## keeps the texturing identical. Subtrees tagged "keep" (power glow, spinners, the heart) are left alone.
func merge_static_meshes() -> int:
	var groups: Dictionary = {}
	var victims: Array[MeshInstance3D] = []
	for holder: Node in [geo, dress]:
		for n: Node in holder.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n as MeshInstance3D
			if not (mi.mesh is PrimitiveMesh) or mi.material_override == null or _kept(mi):
				continue
			var xf: Transform3D = _xform_to_root(mi)
			var c: Vector3 = xf.origin
			var cell: Vector3i = Vector3i(floori(c.x / 22.0), floori((c.y + 3.0) / 9.0), floori(c.z / 22.0))
			if absf(c.x - 30.0) > 120.0 or absf(c.z - 40.0) > 120.0:
				cell = Vector3i(9999, 0, 0)   # the far mountains and forest: one batch per material
			var key: String = "%d|%d|%s" % [mi.material_override.get_instance_id(), mi.cast_shadow, cell]
			if not groups.has(key):
				var st: SurfaceTool = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[key] = {"mat": mi.material_override, "shadow": mi.cast_shadow, "st": st}
			(groups[key]["st"] as SurfaceTool).append_from(mi.mesh, 0, xf)
			victims.append(mi)
	var batch_root: Node3D = Node3D.new()
	batch_root.name = "StaticBatches"
	map_root.add_child(batch_root)
	var i: int = 0
	for key: String in groups.keys():
		var g: Dictionary = groups[key]
		var out: MeshInstance3D = MeshInstance3D.new()
		out.name = "Batch_%d" % i
		out.mesh = _commit(g["st"])
		out.material_override = g["mat"]
		out.cast_shadow = g["shadow"]
		batch_root.add_child(out)
		i += 1
	for mi: MeshInstance3D in victims:
		mi.get_parent().remove_child(mi)
		mi.free()
	print("  %d batches" % i)
	return victims.size()


## Commits a batch without UVs (every merged material is triplanar or untextured) and with compressed
## vertex attributes, which keeps the saved scene a fraction of the size.
func _commit(st: SurfaceTool) -> ArrayMesh:
	var arrays: Array = st.commit_to_arrays()
	arrays[Mesh.ARRAY_TEX_UV] = null
	var m: ArrayMesh = ArrayMesh.new()
	var flags: int = Mesh.ARRAY_FLAG_COMPRESS_ATTRIBUTES if arrays[Mesh.ARRAY_TANGENT] != null else 0
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return m


func _kept(n: Node) -> bool:
	var p: Node = n
	while p != null and p != map_root:
		if p.has_meta("keep"):
			return true
		p = p.get_parent()
	return false


func _xform_to_root(n: Node3D) -> Transform3D:
	var xf: Transform3D = n.transform
	var p: Node = n.get_parent()
	while p != null and p != map_root:
		if p is Node3D:
			xf = (p as Node3D).transform * xf
		p = p.get_parent()
	return xf


## Merges the primitive meshes under `root` into per-material meshes in root's local space.
func _bake_local(root: Node3D, direct_only: bool) -> void:
	var groups: Dictionary = {}
	var victims: Array[MeshInstance3D] = []
	var root_inv: Transform3D = _xform_to_root(root).affine_inverse()
	for n: Node in root.find_children("*", "MeshInstance3D", true, false):
		var mi: MeshInstance3D = n as MeshInstance3D
		if not (mi.mesh is PrimitiveMesh) or mi.material_override == null:
			continue
		if direct_only and _owner_spinner(mi, root) != root:
			continue
		var xf: Transform3D = root_inv * _xform_to_root(mi)
		var key: String = "%d" % mi.material_override.get_instance_id()
		if not groups.has(key):
			var st: SurfaceTool = SurfaceTool.new()
			st.begin(Mesh.PRIMITIVE_TRIANGLES)
			groups[key] = {"mat": mi.material_override, "st": st}
		(groups[key]["st"] as SurfaceTool).append_from(mi.mesh, 0, xf)
		victims.append(mi)
	for key: String in groups.keys():
		var out: MeshInstance3D = MeshInstance3D.new()
		out.name = "Baked"
		out.mesh = _commit(groups[key]["st"])
		out.material_override = groups[key]["mat"]
		var m: Material = groups[key]["mat"]
		if m is StandardMaterial3D and (m as StandardMaterial3D).emission_enabled:
			out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		root.add_child(out)
	for mi: MeshInstance3D in victims:
		mi.get_parent().remove_child(mi)
		mi.free()


## The nearest ancestor of n (up to and including root) that has the "keep" meta.
func _owner_spinner(n: Node, root: Node) -> Node:
	var p: Node = n.get_parent()
	while p != null and p != root:
		if p.has_meta("keep"):
			return p
		p = p.get_parent()
	return root


## Frees plain, empty Node3D groups left behind by the batching (smaller scene, faster load).
func _prune(n: Node) -> void:
	for c: Node in n.get_children():
		_prune(c)
		if c.get_class() == "Node3D" and c.get_script() == null and c.get_child_count() == 0 and not c.has_meta("keep"):
			n.remove_child(c)
			c.free()


# ================================================================== lighting

func build_lights() -> void:
	var we: WorldEnvironment = WorldEnvironment.new()
	we.name = "WorldEnvironment"
	we.set_script(load(GRADE))   # ambient / far fog / exposure follow the camera's depth (surface, depths, core)
	var env: Environment = Environment.new()
	var sky: Sky = Sky.new()
	var psm: ProceduralSkyMaterial = ProceduralSkyMaterial.new()
	psm.sky_top_color = Color(0.008, 0.011, 0.024)
	psm.sky_horizon_color = Color(0.05, 0.06, 0.09)
	psm.ground_bottom_color = Color(0.01, 0.012, 0.018)
	psm.ground_horizon_color = Color(0.05, 0.06, 0.09)
	psm.sun_angle_max = 4.0
	psm.sun_curve = 0.05
	sky.sky_material = psm
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	# Flat fill is the surface value here; depth_grade.gd swaps it per level and cuts it while SDFGI runs.
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.22, 0.27, 0.40)
	env.ambient_light_energy = 0.45
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_AGX
	env.tonemap_exposure = 1.4
	# Bounce light (T-062): SDFGI on High (sodium pools warm the salt, Nachtglas tints the vault), SSIL on Medium+.
	env.sdfgi_enabled = true
	env.sdfgi_use_occlusion = true
	env.sdfgi_read_sky_light = true
	env.sdfgi_cascades = 4
	env.sdfgi_min_cell_size = 0.2
	env.sdfgi_bounce_feedback = 0.5
	env.sdfgi_energy = 1.0
	env.ssil_enabled = true
	env.ssil_radius = 4.0
	env.ssil_intensity = 1.0
	env.ssao_enabled = true
	env.ssao_radius = 1.4
	env.ssao_intensity = 2.0
	env.ssao_power = 1.5
	env.glow_enabled = true
	env.glow_intensity = 0.8
	env.glow_bloom = 0.06
	env.glow_hdr_threshold = 1.1
	env.fog_enabled = true
	env.fog_light_color = Color(0.085, 0.095, 0.13)
	env.fog_density = 0.009
	env.fog_sky_affect = 0.4
	env.volumetric_fog_enabled = true
	env.volumetric_fog_density = 0.016
	env.volumetric_fog_albedo = Color(0.75, 0.78, 0.88)
	env.volumetric_fog_emission = Color(0.008, 0.009, 0.014)
	env.volumetric_fog_length = 48.0
	env.volumetric_fog_anisotropy = 0.45
	env.adjustment_enabled = true
	env.adjustment_saturation = 0.82
	env.adjustment_contrast = 1.1
	we.environment = env
	map_root.add_child(we)
	var moon: DirectionalLight3D = DirectionalLight3D.new()
	moon.set_script(load("res://gravelight/maps/map01_kaltenbrunn/moon_switch.gd"))
	moon.name = "Moon"
	moon.light_color = Color(0.55, 0.65, 0.95)
	moon.light_energy = 0.8   # T-062: a firmer moon (shadows on the snow) over less flat fill
	moon.light_volumetric_fog_energy = 0.5
	moon.shadow_enabled = true
	moon.directional_shadow_max_distance = 70.0
	moon.rotation = Vector3(deg_to_rad(-50), deg_to_rad(30), 0)
	map_root.add_child(moon)
	# Power lights (dark until the Hauptschalter's sweep reaches their zone): omni + optional spot child.
	var first: Dictionary = {}
	var i: int = 0
	for e: Dictionary in _power:
		var l: OmniLight3D = OmniLight3D.new()
		var zone: String = str(e["zone"])
		l.name = "PowerLight_%s_%d" % [zone, i]
		l.position = e["pos"]
		l.omni_range = float(e["range"])
		l.omni_attenuation = 1.0
		l.light_color = e["color"]
		l.light_energy = 0.0
		var fog_e: float = float(e.get("fog", -1.0))
		l.light_volumetric_fog_energy = fog_e if fog_e >= 0.0 else (1.0 if zone == "I_CORE" else 0.25)
		l.shadow_enabled = bool(e["shadow"])
		l.set_meta("zone", StringName(zone))
		l.set_meta("energy", float(e["energy"]) * POWER_GAIN)
		l.add_to_group(&"power_lights", true)
		map_root.add_child(l)
		var sp: Dictionary = e["spot"]
		if not sp.is_empty():
			var s: SpotLight3D = SpotLight3D.new()
			s.name = "Beam"
			var dir: Vector3 = sp["dir"]
			var up: Vector3 = Vector3.UP if absf(dir.y) < 0.95 else Vector3.FORWARD
			s.transform = Transform3D(Basis.looking_at(dir, up), Vector3.ZERO)
			s.light_color = FLOOD
			s.light_energy = float(sp["energy"]) * 1.5
			s.spot_range = float(sp["range"])
			s.spot_angle = float(sp["angle"])
			s.spot_attenuation = 0.6
			s.light_volumetric_fog_energy = 0.3
			s.shadow_enabled = zone == "A_MINEHEAD" and i % 2 == 0
			l.add_child(s)
		if not first.has(zone):
			first[zone] = l
		i += 1
	# glowing (powered) parts ride under the zone's first power light, so they show with it
	for zone2: String in _glow.keys():
		var holder: Node3D = _glow[zone2]
		var host: OmniLight3D = first.get(zone2) as OmniLight3D
		if host == null:
			push_warning("gen_map01: no power light for glow zone %s" % zone2)
			continue
		var groups: Dictionary = {}
		var victims: Array[MeshInstance3D] = []
		for n: Node in holder.find_children("*", "MeshInstance3D", true, false):
			var mi: MeshInstance3D = n as MeshInstance3D
			var k: String = "%d" % mi.material_override.get_instance_id()
			if not groups.has(k):
				var st: SurfaceTool = SurfaceTool.new()
				st.begin(Mesh.PRIMITIVE_TRIANGLES)
				groups[k] = {"mat": mi.material_override, "st": st}
			(groups[k]["st"] as SurfaceTool).append_from(mi.mesh, 0, _xform_to_root(mi))
			victims.append(mi)
		var j: int = 0
		for k2: String in groups.keys():
			var out: MeshInstance3D = MeshInstance3D.new()
			out.name = "Glow_%d" % j
			out.mesh = _commit(groups[k2]["st"])
			out.material_override = groups[k2]["mat"]
			out.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			out.transform = host.transform.affine_inverse()
			host.add_child(out)
			j += 1
		holder.get_parent().remove_child(holder)
		holder.free()
	# Always-on lights: emergency lamps, fires, candles, the tanks' Nachtglas
	var si: int = 0
	for e2: Dictionary in _static_lights:
		var l2: OmniLight3D = OmniLight3D.new()
		var en: float = float(e2["energy"]) * LAMP_GAIN
		if float(e2["flicker"]) > 0.0:
			l2.set_script(load("res://gravelight/world/flicker_light.gd"))
			l2.set("base_energy", en)
			l2.set("amount", float(e2["flicker"]))
			l2.set("speed", float(e2["speed"]))
		l2.name = "Lamp_%d" % si
		l2.position = e2["pos"]
		l2.light_color = e2["color"]
		l2.light_energy = en
		l2.omni_range = float(e2["range"]) * 1.25
		l2.omni_attenuation = 1.1
		l2.light_volumetric_fog_energy = float(e2["fog"])
		l2.shadow_enabled = bool(e2["shadow"])
		map_root.add_child(l2)
		si += 1
	# the heart: a slow violet pulse that casts the cage's shadow over the vault
	var hl: OmniLight3D = OmniLight3D.new()
	hl.set_script(load("res://gravelight/world/flicker_light.gd"))
	hl.set("base_energy", 3.4)
	hl.set("amount", 0.3)
	hl.set("speed", 1.6)
	hl.name = "HeartGlow"
	hl.position = Vector3(34, CY + 7.0, 116)
	hl.light_color = Color(0.62, 0.24, 1.0)
	hl.light_energy = 3.4
	hl.omni_range = 26.0
	hl.light_volumetric_fog_energy = 2.4   # the heart's halo in the vault haze (T-062 second pass)
	hl.shadow_enabled = true
	map_root.add_child(hl)
	# the pit: amber light leaking up out of the cracks under the heart (warms the cage's underside and the rim)
	var pl: OmniLight3D = OmniLight3D.new()
	pl.set_script(load("res://gravelight/world/flicker_light.gd"))
	pl.set("base_energy", 4.5)
	pl.set("amount", 0.2)
	pl.set("speed", 1.1)
	pl.name = "PitGlow"
	pl.position = Vector3(34, CY + 1.4, 116)
	pl.light_color = AMBER
	pl.light_energy = 4.5
	pl.omni_range = 11.0
	pl.omni_attenuation = 1.0
	pl.light_volumetric_fog_energy = 0.8
	map_root.add_child(pl)
	# local fog: violet haze in the vault, a dark throat down the lift shaft, a little salt dust in the chapel
	_fog("VaultFog", Vector3(34, CY + 5, 116), Vector3(30, 10, 30), 0.022, Color(0.72, 0.55, 1.0), Color(0.03, 0.0, 0.06))
	_fog("ShaftFog", Vector3(25, DY + 5.5, 51), Vector3(4.4, 11, 4.4), 0.5, Color(0.1, 0.1, 0.12), Color(0, 0, 0))
	_fog("ChapelHaze", Vector3(12, DY + 5, 75), Vector3(56, 10, 30), 0.012, Color(1.0, 0.92, 0.9), Color(0, 0, 0))
	_fog("StairHaze", Vector3(-10, -6, 53), Vector3(12, 12, 14), 0.02, Color(0.9, 0.9, 0.95), Color(0, 0, 0))
	var post: CanvasLayer = CanvasLayer.new()
	post.set_script(load("res://gravelight/ui/postfx.gd"))
	post.name = "PostFx"
	map_root.add_child(post)


func _fog(n: String, c: Vector3, size: Vector3, density: float, albedo: Color, emission: Color) -> void:
	var fv: FogVolume = FogVolume.new()
	fv.name = n
	fv.position = c
	fv.size = size
	fv.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	var fm: FogMaterial = FogMaterial.new()
	fm.density = density
	fm.albedo = albedo
	fm.emission = emission
	fm.edge_fade = 0.3
	fv.material = fm
	map_root.add_child(fv)


# ================================================================== gameplay

func _node(script: String, n: String, props: Dictionary, pos: Vector3, yaw: float = 0.0, marker: bool = false) -> Node3D:
	var node: Node3D = Marker3D.new() if marker else Node3D.new()
	if not ResourceLoader.exists(script):
		push_warning("gen_map01: %s not found yet; placing a plain marker for %s" % [script, n])
		node.name = n
		node.position = pos
		node.rotation.y = deg_to_rad(yaw)
		gameplay.add_child(node)
		return node
	node.set_script(load(script))
	node.name = n
	for k: String in props.keys():
		node.set(k, props[k])
	node.position = pos
	node.rotation.y = deg_to_rad(yaw)
	gameplay.add_child(node)
	return node


func build_gameplay() -> void:
	map_root.set_script(load("res://gravelight/maps/map_root.gd"))
	map_root.set("map_id", &"map01_kaltenbrunn")
	map_root.set("display_name", "Kaltenbrunn")
	map_root.set("start_zone", &"A_MINEHEAD")
	map_root.set("intro_text", "KALTENBRUNN SALT MINE\nUpper Silesia, December 1944")
	map_root.set("quest_files", PackedStringArray(["res://data/gravelight/quests/map01_requiem.json",
		"res://data/gravelight/quests/map01_song.json", "res://data/gravelight/quests/map01_wren_tag.json"]))
	var bits: Dictionary = {}
	for k: String in ZONE_BITS.keys():
		bits[StringName(k)] = ZONE_BITS[k]
	map_root.set("nav_zone_bits", bits)
	var adj: Dictionary = {}
	for k: String in ADJ.keys():
		adj[StringName(k)] = ADJ[k]
	map_root.set("zone_adjacency", adj)
	gameplay = Node3D.new()
	gameplay.name = "Gameplay"
	map_root.add_child(gameplay)

	var i: int = 1
	# T-225: the squad starts in the Waschkaue, facing north out of its two doorways at the headframe
	for p: Vector3 in [Vector3(7, 0, 28.3), Vector3(13, 0, 28.3), Vector3(7, 0, 29.7), Vector3(13, 0, 29.7)]:
		_node("res://gravelight/maps/player_spawn.gd", "PlayerSpawn%d" % i, {}, p, 0.0, true)
		i += 1
	# zone volumes
	var zi: int = 0
	for zb: Array in ZONE_BOXES:
		var lo: Vector3 = zb[1]
		var hi: Vector3 = zb[2]
		_node("res://gravelight/world/zone_volume.gd", "Zone_%s_%d" % [zb[0], zi], {"zone_id": StringName(zb[0]), "size": hi - lo},
			Vector3((lo.x + hi.x) * 0.5, lo.y, (lo.z + hi.z) * 0.5))
		zi += 1

	# windows: [id, zone, floor pos on the wall line, inward yaw]
	for w: Array in WINDOWS:
		var wp: Vector3 = w[2]
		var bar: Node3D = _node("res://gravelight/world/barricade.gd", str(w[0]), {"window_id": StringName(str(w[0])), "zone_id": StringName(str(w[1])),
			"width": 1.6, "sill_height": SILL, "top_height": WTOP}, wp, float(w[3]))
		var inward: Vector3 = Basis(Vector3.UP, deg_to_rad(float(w[3]))) * Vector3(0, 0, 1)
		var dist: float = 1.7
		var spawn_pos: Vector3 = wp - inward * dist
		_node("res://gravelight/enemies/zombie_spawn.gd", "Spawn_" + str(w[0]), {"zone_id": StringName(str(w[1])),
			"window_path": NodePath("../" + str(w[0])), "kind": &"window"}, spawn_pos, 0.0, true)
		bar.name = str(w[0])
	# ground spawns: [zone, pos, min_round]
	var grounds: Array = [
		["A_MINEHEAD", Vector3(37, 0, 3), 4], ["A_MINEHEAD", Vector3(3, 0, 29), 4],
		["B_RAILYARD", Vector3(57.7, 0, 31), 6], ["D_BARRACKS", Vector3(36, 0, 36), 8],
		["F_CHAPEL", Vector3(0, DY, 88), 5], ["F_CHAPEL", Vector3(24, DY, 88), 5],
		["G_GENERATOR", Vector3(50, DY, 64), 4], ["G_GENERATOR", Vector3(78, DY, 79), 4],
		["H_LAB", Vector3(96, DY, 95.5), 6], ["H_LAB", Vector3(55, DY, 94), 6],
		["I_CORE", Vector3(21, CY, 110), 1], ["I_CORE", Vector3(47, CY, 108), 1], ["I_CORE", Vector3(21, CY, 122), 1],
	]
	var gi: int = 0
	for g: Array in grounds:
		_node("res://gravelight/enemies/zombie_spawn.gd", "Ground_%s_%d" % [g[0], gi], {"zone_id": StringName(g[0]), "kind": &"ground",
			"min_round": int(g[2])}, g[1], 0.0, true)
		gi += 1

	# doors: [name, door_id, zone, also, link, cost, label, pos, yaw, width, needs_power]
	var doors: Array = [
		["Door_RailYard", "door_a_b", "B_RAILYARD", [], "", 750, "Rail Yard", Vector3(40, 0, 25), 90.0, 2.6, false],
		["Door_Admin", "door_a_c", "C_ADMIN", [], "", 1000, "Administration", Vector3(0, 0, 25), 90.0, 2.6, false],
		["Door_Barracks_C", "door_barracks", "D_BARRACKS", [], "barracks", 1250, "Barracks", Vector3(-8, 0, 32), 0.0, 2.6, false],
		["Door_Barracks_B", "door_barracks", "D_BARRACKS", [], "barracks", 1250, "Barracks", Vector3(40, 0, 40), 90.0, 2.6, false],
		["Door_Lift", "door_lift", "E_LIFT", ["F_CHAPEL"], "", 1250, "Lift", Vector3(25, 0, 46), 0.0, 2.6, false],
		["Door_Stairs", "door_stairs", "M_STAIRS", ["F_CHAPEL"], "", 1500, "Maintenance Stairs", Vector3(-10, 0, 46), 0.0, 2.6, false],
		["Door_Generator", "door_gen", "G_GENERATOR", [], "", 1500, "Generator Hall", Vector3(40, DY, 72), 90.0, 2.6, false],
		["Door_Lab", "door_lab", "H_LAB", [], "", 2000, "Laboratory Wing", Vector3(60, DY, 82), 0.0, 2.6, true],
	]
	for d: Array in doors:
		_node("res://gravelight/world/door.gd", str(d[0]), {"door_id": StringName(d[1]), "opens_zone": StringName(d[2]),
			"also_opens": PackedStringArray(d[3]), "link_group": StringName(d[4]), "cost": int(d[5]), "label": d[6],
			"size": Vector3(float(d[9]), DOOR_H, 0.25), "requires_power": d[10]}, d[7], float(d[8]))

	# wall-buys, each with a small warm lamp over its chalk so the buys read at a glance before the power (T-227, as Map 0's;
	# the lamp's bracket is drawn by _dress_buy_lamps)
	for b: Array in BUYS:
		_node("res://gravelight/world/wall_buy.gd", "WallBuy_" + str(b[0]), {"weapon_id": StringName(b[0])}, b[1], float(b[2]))
		var bl: OmniLight3D = OmniLight3D.new()
		bl.name = "BuyLight_" + str(b[0])
		bl.light_color = Color(1.0, 0.8, 0.55)
		bl.light_energy = 0.6
		bl.omni_range = 1.8
		bl.position = (b[1] as Vector3) + Basis(Vector3.UP, deg_to_rad(float(b[2]))) * Vector3(0, 0.75, -0.5)
		gameplay.add_child(bl)

	# perk machines (PERKS; their footprints are baked, build_perk_blocks). T-272: the dealt ones stand on their spot of
	# the seed-0 deal (PerkLayout deals them again at every match's start); the three that belong where they are stay
	build_perk_spots()
	var deal: Dictionary = _seed0_deal()
	var pdata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/perks.json"))["perks"]
	for p: Array in PERKS:
		var at: Vector3 = p[1]
		var yaw: float = float(p[2])
		if deal.has(str(p[0])):
			for sp: Array in PERK_SPOTS:
				if str(sp[0]) == str(deal[str(p[0])]):
					var depth: float = (MACHINE_FOOTPRINTS.get(str((pdata[str(p[0])] as Dictionary).get("shape", "cabinet")), Vector3(1.0, 2.0, 0.7)) as Vector3).z
					yaw = float(sp[3])
					at = (sp[2] as Vector3) + Basis(Vector3.UP, deg_to_rad(yaw)) * Vector3(0, 0, maxf(0.0, (PERK_SPOT_D - depth) * 0.5))
		_node("res://gravelight/world/perk_machine.gd", "Perk_" + str(p[0]), {"perk_id": StringName(p[0])}, at, yaw)

	# crate spots: [name, pos, yaw, can_start]
	var crates: Array = [
		["Boxcar", Vector3(54.6, 0, 24), 90.0, true, [Vector3(53.5, 0, 24), Vector3(48, 0, 24), Vector3(48, 0, 44)]],
		["Mess", Vector3(34, 0, 41), 0.0, true, [Vector3(34, 0, 40), Vector3(34, 0, 35.5), Vector3(12, 0, 35.5)]],
		["SideAltar", Vector3(38.2, DY, 82), 90.0, false, [Vector3(37, DY, 82), Vector3(30, DY, 84.5), Vector3(22, DY, 84.5)]],
		["GenCatwalk", Vector3(82.6, DY, 78), 90.0, false, [Vector3(81.5, DY, 78), Vector3(82, DY, 63), Vector3(70, DY, 62.5)]],
		["Fasbender", Vector3(76, DY, 83.4), 180.0, false, [Vector3(76, DY, 85), Vector3(76, DY, 90), Vector3(64, DY, 90)]],
	]
	var ci: int = 0
	for c: Array in crates:
		_node("res://gravelight/world/mystery_crate.gd", "Crate_" + str(c[0]), {"spot_index": ci, "can_start": c[3], "spot_name": c[0],
			"drummer_route": PackedVector3Array(c[4])}, c[1], float(c[2]))
		ci += 1

	# world machinery (M3 nodes; see world/*.gd)
	_node("res://gravelight/world/power_switch.gd", "Hauptschalter", {}, Vector3(46.5, DY + 0.3, 61.2), 180.0)
	_node("res://gravelight/world/pylon.gd", "Pylon_A", {"pylon_id": &"a", "zone_id": &"A_MINEHEAD", "radius": 8.0}, Vector3(20, 0, 21.5), 180.0)
	_node("res://gravelight/world/pylon.gd", "Pylon_F", {"pylon_id": &"f", "zone_id": &"F_CHAPEL", "radius": 8.0}, Vector3(-2, DY, 84), 90.0)
	_node("res://gravelight/world/pylon.gd", "Pylon_H", {"pylon_id": &"h", "zone_id": &"H_LAB", "radius": 8.0}, Vector3(60, DY, 95), 0.0)
	for bd: Array in [["BlastDoor_F", Vector3(4.0, 3.0, 0.4), Vector3(20, DY, 90.0)], ["BlastDoor_G", Vector3(5.0, 3.0, 0.4), Vector3(44.5, DY, 82.0)],
			["BlastDoor_H", Vector3(4.0, 3.0, 0.4), Vector3(74, DY, 98.0)]]:
		var bdn: Node3D = _node("res://gravelight/world/blast_door.gd", str(bd[0]), {"size": bd[1]}, bd[2], 0.0)
		_blast_door_visual(bdn, bd[1])
	_node("res://gravelight/world/lift.gd", "Lift", {"top_y": 0.0, "bottom_y": DY, "zone_id": &"E_LIFT", "cage_size": Vector3(4, 3, 4)}, Vector3(25, 0, 51), 0.0)
	var cart: Node3D = _node("res://gravelight/world/trap_ore_cart.gd", "Trap_OreCart", {"track_start": Vector3(0, 0, 0), "track_end": Vector3(0, 0, 31)}, Vector3(44, 0, 15.5), 0.0)
	_node("res://gravelight/world/trap_lever.gd", "Lever_OreCart", {"trap_path": NodePath("../" + cart.name), "trap_id": &"ore_cart"}, Vector3(41.0, 0, 46.6), 0.0)
	var wire: Node3D = _node("res://gravelight/world/trap_live_wire.gd", "Trap_LiveWire", {"size": Vector3(4.0, 3.0, 6.0)}, Vector3(69, DY, 70), 0.0)
	_node("res://gravelight/world/trap_lever.gd", "Lever_LiveWire", {"trap_path": NodePath("../" + wire.name), "trap_id": &"live_wire"}, Vector3(73.5, DY, 76.5), 0.0)
	var chand: Node3D = _node("res://gravelight/world/trap_chandelier.gd", "Trap_Chandelier", {"drop_points": PackedVector3Array([Vector3(0, 0, -5), Vector3(0, 0, 0), Vector3(0, 0, 5)])}, Vector3(12, DY, 71), 0.0)
	_node("res://gravelight/world/trap_lever.gd", "Lever_Chandelier", {"trap_path": NodePath("../" + chand.name), "trap_id": &"chandelier"}, Vector3(14.5, DY, 61.8), 180.0)
	_node("res://gravelight/world/crucible.gd", "Crucible", {}, Vector3(46.2, CY, 124), 90.0)
	for ab2: Array in AMMO_BOXES:
		_node("res://gravelight/world/ammo_box.gd", "AmmoBox_" + str(ab2[0]), {"box_name": str(ab2[0]).to_snake_case()}, ab2[1], float(ab2[2]))
	_node("res://gravelight/world/armorers_bench.gd", "ArmorersBench", {}, ARMORERS_BENCH[0], float(ARMORERS_BENCH[1]))
	_build_yard_gate()
	# T-272: round 1's opening, the night shift runs (InnOpening reads data/gravelight/map01_opening.json for this map)
	_node("res://gravelight/world/inn_opening/inn_opening.gd", "InnOpening", {}, Vector3.ZERO)
	# T-272: the survivors upstairs in the Administration (InnSurvivors reads data/gravelight/map01_survivors.json)
	_node("res://gravelight/world/inn_opening/inn_survivors.gd", "InnSurvivors", {}, Vector3.ZERO)
	build_quest_objects()
	# power-on burst points (G and F ground)
	for bp: Vector3 in [Vector3(50, DY, 64), Vector3(78, DY, 79), Vector3(0, DY, 88), Vector3(24, DY, 88)]:
		var m: Marker3D = Marker3D.new()
		m.name = "BurstPoint"
		m.position = bp
		m.add_to_group(&"power_burst_points", true)
		gameplay.add_child(m)


## T-272: the north gate's two leaves (YardGate, yard_gate.gd swings them for the Sherman). Each leaf hangs on a pivot at
## its pillar's inner face: an iron frame (stiles, three rails, two diagonal braces), vertical boards, a snow line on the
## top rail, a hasp and chain where they meet. Not in Dressing (the batches would freeze it); no collider (Gate is the
## gateway's); each leaf baked to one mesh per material.
func _build_yard_gate() -> void:
	var g: Node3D = _node("res://gravelight/maps/map01_kaltenbrunn/yard_gate.gd", "YardGate", {}, Vector3((GATE_X0 + GATE_X1) * 0.5, 0, GATE_Z), 0.0)
	var half: float = (GATE_X1 - GATE_X0) * 0.5
	for side: float in [-1.0, 1.0]:
		var pv: Node3D = Node3D.new()
		pv.name = "LeafW" if side < 0.0 else "LeafE"
		pv.position = Vector3(side * half, 0, 0)
		g.add_child(pv)
		var s: float = -side   # the leaf runs from its hinge toward the middle
		var w: float = half - 0.02
		var lo: float = 0.08
		var hi: float = GATE_H
		for sx: Array in [[0.03, 0.13], [w - 0.1, w]]:   # the stiles
			Props.block(pv, Vector3(s * float(sx[0]), lo, -0.05), Vector3(s * float(sx[1]), hi, 0.05), "iron")
		for ry: float in [lo + 0.07, 1.85, hi - 0.06]:   # the rails
			Props.block(pv, Vector3(s * 0.03, ry - 0.06, -0.045), Vector3(s * w, ry + 0.06, 0.045), "iron")
		Props.block(pv, Vector3(s * 0.13, lo + 0.13, -0.03), Vector3(s * (w - 0.1), hi - 0.12, 0.03), "planks")   # the boards
		for br: Array in [[lo + 0.13, 1.79], [1.91, hi - 0.12]]:   # the diagonal braces, from the hinge's foot up to the free stile
			for fz2: float in [-0.04, 0.04]:
				Props.strut(pv, Vector3(s * 0.13, float(br[0]) + 0.05, fz2), Vector3(s * (w - 0.1), float(br[1]) - 0.05, fz2), 0.06, "iron")
		for hy: float in [0.6, hi - 0.6]:   # the hinge straps
			Props.block(pv, Vector3(s * 0.0, hy - 0.05, -0.065), Vector3(s * 0.7, hy + 0.05, 0.065), "iron")
		Props.block(pv, Vector3(s * 0.03, hi, -0.06), Vector3(s * w, hi + 0.05, 0.06), "snow", false)
	# the hasp and a hanging chain on the yard side of the east leaf's free stile (it swings with that leaf)
	var le: Node3D = g.get_node("LeafE") as Node3D
	Props._noshadow(Props.block(le, Vector3(-half + 0.02, 1.15, 0.05), Vector3(-half + 0.3, 1.25, 0.08), "iron"))
	for c: int in 4:
		Props._noshadow(Props.obox(le, Vector3(-half + 0.24, 1.08 - c * 0.075, 0.09), Vector3(0.05, 0.07, 0.015), "iron", Vector3(0, 0, 90.0 * float(c % 2))))
	for leaf: String in ["LeafW", "LeafE"]:   # one mesh per material a leaf (it swings as one piece): 3 draw calls, not 20
		_bake_local(g.get_node(leaf) as Node3D, false)


## T-272: the parts that react (T-053's kit, gravelight/world/reactive/), as runtime nodes under "Reactive" (they build their
## art at load, so the scene holds only their settings): glassware that breaks when shot (the mess tables and the serving
## line, Fasbender's bench, Reinholt's desk), curtains that move in the draught of their window (the Administration's
## three, sacking in the barracks' three), the door in the Administration's upstairs partition left ajar (it swings for
## anyone who comes through), footprints in the open snow of the two yards, water dripping from the Salt Chapel's dome,
## the vault ramps and the Core, the wind through the windows, the barracks' timbers creaking, a paper (the
## December calendar in the pay office). Nothing here collides or touches
## the navmesh.
func build_reactive() -> void:
	var r: Node3D = Node3D.new()
	r.name = "Reactive"
	map_root.add_child(r)
	# ---- glass: [base (world), kind, height scale]
	var mess: Array = []
	var old_cups: Array[Vector3] = []   # the crockery _dress_barracks drew (its own rng, seed 33): the glass keeps off it
	var r33: RandomNumberGenerator = RandomNumberGenerator.new()
	r33.seed = 33
	for i0: int in 3:
		for k0: int in 6:
			old_cups.append(Vector3(12.0 + i0 * 8.0 + 0.5 + r33.randf() * 4.0, 0.8, 37.2 + r33.randf() * 1.1))
	var rng: RandomNumberGenerator = RandomNumberGenerator.new()
	rng.seed = 272
	for i: int in 3:
		var x0: float = 12.0 + i * 8.0
		var placed: int = 0
		var tries: int = 0
		while placed < 5 and tries < 60:
			tries += 1
			var gp: Vector3 = Vector3(x0 + 0.35 + rng.randf() * 4.3, 0.8, 37.25 + rng.randf() * 1.0)
			var clear: bool = true
			for oc: Vector3 in old_cups:
				clear = clear and Vector2(oc.x - gp.x, oc.z - gp.z).length() > 0.16
			for it: Array in mess:
				clear = clear and Vector2((it[0] as Vector3).x - gp.x, (it[0] as Vector3).z - gp.z).length() > 0.16
			if clear:
				mess.append([gp, "stein" if placed % 2 == 0 else "glass", 1.0])
				placed += 1
	for bx: float in [35.9, 36.25, 36.6, 37.3, 37.65]:
		mess.append([Vector3(bx, 1.0, 45.15), "bottle_green" if bx < 37.0 else "bottle_amber", 1.0])
	var lab: Array = []
	for jx: float in [70.5, 70.85, 71.2, 72.3, 72.65, 73.0, 73.4]:
		lab.append([Vector3(jx, DY + 1.02, 83.35), "jar" if jx < 72.0 else "glass", 1.15 if jx < 72.0 else 1.3])
	var office: Array = [[Vector3(-5.2, 4.58, 25.8), "bottle_amber", 1.0], [Vector3(-5.25, 4.58, 26.15), "glass", 1.0], [Vector3(-5.1, 4.58, 26.3), "glass", 1.0]]
	for gs: Array in [["Mess", mess], ["Lab", lab], ["Office", office]]:
		r.add_child(_reactive("res://gravelight/world/reactive/shatter_set.gd", "Glass_" + str(gs[0]), {"items": gs[1]}, Vector3.ZERO))
	# ---- curtains: [window id, floor point on the wall line, inward yaw, material]
	for cw: Array in [["W_C_N", Vector3(-8, 0, 8), 0.0, "cloth_green"], ["W_C_UN", Vector3(-8, 3.8, 8), 0.0, "cloth_green"],
			["W_C_BAL", Vector3(0, 3.8, 14), -90.0, "cloth_green"], ["W_D_W", Vector3(-16, 0, 39), 90.0, "tarp"],
			["W_D_S1", Vector3(-2, 0, 46), 180.0, "tarp"], ["W_D_S2", Vector3(14, 0, 46), 180.0, "tarp"]]:
		var wb: Basis = Basis(Vector3.UP, deg_to_rad(float(cw[2])))
		var wp: Vector3 = cw[1]
		for cx: float in [-1.05, 1.05]:
			var dc: Node3D = _reactive("res://gravelight/world/reactive/draft_curtain.gd", "DraftCurtain_%s_%s" % [cw[0], "L" if cx < 0.0 else "R"], {
				"height": WTOP - SILL + 0.4, "mat_key": cw[3], "window": NodePath("../../Gameplay/" + str(cw[0]))},
				wp + wb * Vector3(cx, WTOP + 0.05, T * 0.5 + 0.1), float(cw[2]) + 180.0)
			r.add_child(dc)
		var rod: Node3D = Props.group(r, "CurtainRod_" + str(cw[0]), wp, float(cw[2]))
		Props._noshadow(Props.block(rod, Vector3(-1.35, WTOP + 0.15, T * 0.5 + 0.07), Vector3(1.35, WTOP + 0.18, T * 0.5 + 0.11), "iron"))
	# ---- the upstairs partition's door, ajar into the radio room (the doorway x -9.8..-8.2 in the wall at z 16)
	r.add_child(_reactive("res://gravelight/world/reactive/swing_door.gd", "PartitionDoor", {"width": 1.55, "height": 2.15,
		"rest_deg": 65.0, "open_deg": 100.0, "flip": false}, Vector3(-9.8, 3.8, 16.0 - T * 0.5), 0.0))
	# ---- footprints in the open snow: the Minehead yard and the Rail Yard (not under the Kaue's roof, not in the sheds)
	r.add_child(_reactive("res://gravelight/world/reactive/snow_footprints.gd", "SnowFootprints", {
		"areas": [AABB(Vector3(0.15, -1, 0.15), Vector3(39.7, 3, 31.7)), AABB(Vector3(40.15, -1, 14.15), Vector3(19.7, 3, 33.7))] as Array[AABB],
		"holes": [AABB(Vector3(KAUE_X0, -2, KAUE_Z0), Vector3(KAUE_X1 - KAUE_X0, 4, KAUE_ZW - KAUE_Z0)), AABB(Vector3(4, -2, 4), Vector3(8, 4, 6)),
			AABB(Vector3(28, -2, 4), Vector3(10, 4, 6)), AABB(Vector3(15, -2, 10), Vector3(10, 4, 10))] as Array[AABB]}, Vector3.ZERO))
	# ---- drips: the salt dome over the Chapel's nave, the vault ramps' rock, the Core
	# [point under the ceiling, the floor's height below it]: the Chapel's east aisle (the dome at y 2), the F and G vault
	# ramps (their rock roofs at y -9, the ramp's floor where the drop lands), the Core's west side (its roof at y -6),
	# the H corridor (its roof at y -14.5)
	for dp: Array in [[Vector3(37.4, 1.95, 74.0), DY], [Vector3(20.0, -9.05, 96.0), DY - 6.0 * (96.0 - 90.0) / 11.0],
			[Vector3(44.5, -9.05, 92.0), DY - 6.0 * (92.0 - 82.0) / 19.0], [Vector3(25.0, CY + 11.95, 124.0), CY],
			[Vector3(60.0, CY + 3.45, 115.0), CY]]:
		var dpos: Vector3 = dp[0]
		var drip: Node3D = _reactive("res://gravelight/world/drip_point.gd", "Drip_%d" % r.get_child_count(), {"height": dpos.y - float(dp[1]), "volume_db": -6.0}, dpos)
		r.add_child(drip)
	# ---- the wind through the windows that have a room behind them (louder in gusts and as the boards go)
	for ww: Array in [["W_C_N", Vector3(-8, 1.5, 8.4)], ["W_C_UN", Vector3(-8, 5.3, 8.4)], ["W_D_W", Vector3(-15.6, 1.5, 39)],
			["W_D_S1", Vector3(-2, 1.5, 45.6)], ["W_D_S2", Vector3(14, 1.5, 45.6)], ["W_E", Vector3(29.6, 1.5, 51)]]:
		r.add_child(_reactive("res://gravelight/world/reactive/audio_zone.gd", "WindHowl_" + str(ww[0]), {
			"sound": "wind_howl", "mode": "loop", "volume_db": -15.0, "wind_db": 7.0, "broken_db": 8.0,
			"window": NodePath("../../Gameplay/" + str(ww[0])), "max_distance": 11.0}, ww[1]))
	r.add_child(_reactive("res://gravelight/world/reactive/audio_zone.gd", "BarracksCreaks", {
		"sound": "stable_creak", "mode": "random", "volume_db": -4.0, "interval": Vector2(14.0, 34.0), "spread": Vector3(20.0, 1.0, 5.0)},
		Vector3(12.0, 3.6, 39.0)))
	# ---- paper: the pay office's December calendar on its north wall
	r.add_child(_reactive("res://gravelight/world/paper_decor.gd", "Paper_calendar", {"kind": "calendar", "flat": false, "tilt_deg": -2.0},
		Vector3(-10.0, 1.75, 8.15 + 0.03), 180.0))   # (between the Gewehr 43's chalk and the window: the first render had it on the chalk's corner)


func _reactive(script_path: String, n: String, props: Dictionary, pos: Vector3, yaw: float = 0.0) -> Node3D:
	var node: Node3D = Area3D.new() if script_path.ends_with("hay_puff_zone.gd") else Node3D.new()
	node.set_script(load(script_path))
	node.name = n
	for k: String in props.keys():
		node.set(k, props[k])
	node.position = pos
	node.rotation.y = deg_to_rad(yaw)
	return node


## T-272: the perk spots (PerkSpot nodes, group perk_spots: MapRoot attaches a PerkLayout when a map has them).
func build_perk_spots() -> void:
	for sp: Array in PERK_SPOTS:
		var fl: Dictionary = sp[4]
		_node("res://gravelight/world/perk_spot.gd", "PerkSpot_" + str(sp[0]), {"spot_id": StringName(sp[0]), "zone_id": StringName(sp[1]),
			"outdoor": bool(fl.get("outdoor", false)), "start": bool(fl.get("start", false)), "near": bool(fl.get("near", false)),
			"flush": int(fl.get("flush", 0))}, sp[2], float(sp[3]))


## The seed-0 deal of the map's row onto PERK_SPOTS under perk_layout.json's rules: the call PerkLayout makes each match.
func _seed0_deal() -> Dictionary:
	var rules: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/perk_layout.json"))
	var pdata: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://data/gravelight/perks.json"))["perks"]
	var spots: Array = []
	for sp: Array in PERK_SPOTS:
		var fl: Dictionary = sp[4]
		spots.append({"id": str(sp[0]), "zone": str(sp[1]), "outdoor": bool(fl.get("outdoor", false)), "start": bool(fl.get("start", false)), "near": bool(fl.get("near", false))})
	var perks: Array = []
	for id: String in ((rules.get("maps", {}) as Dictionary).get("map01", {}) as Dictionary).get("perks", []):
		var d: Dictionary = pdata.get(id, {})
		perks.append({"id": id, "cost": int(d.get("cost", 0)), "shape": str(d.get("shape", "cabinet"))})
	return PerkShuffleScript.call("assign", 0, spots, perks, rules)


## Art for a BlastDoor (it uses a child named "Visual" instead of its greybox, and slides it up to open).
func _blast_door_visual(bd: Node3D, size: Vector3) -> void:
	var v: Node3D = Node3D.new()
	v.name = "Visual"
	bd.add_child(v)
	var w: float = size.x
	var h: float = size.y
	var t: float = size.z
	Props.block(v, Vector3(-w * 0.5, 0, -t * 0.5), Vector3(w * 0.5, h, t * 0.5), "machine_grey")
	for s: float in [-1.0, 1.0]:
		var f: float = s * t * 0.5
		for k: int in int(w / 0.5):
			var x0: float = -w * 0.5 + k * 0.5
			Props.block(v, Vector3(x0, 0.0, f), Vector3(x0 + 0.5, 0.35, f + s * 0.02), "yellow_paint" if k % 2 == 0 else "black_paint")
		for ry: float in [0.9, 1.9, 2.8]:
			Props.block(v, Vector3(-w * 0.5, ry, f), Vector3(w * 0.5, ry + 0.12, f + s * 0.04), "iron")
		Props.cyl(v, Vector3(0, h * 0.55, f + s * 0.05), 0.42, 0.06, "nachtglas_dim", Vector3(90, 0, 0))
		Props.cyl(v, Vector3(0, h * 0.55, f + s * 0.07), 0.5, 0.04, "iron", Vector3(90, 0, 0))
		for k2: int in 6:
			var a: float = TAU * float(k2) / 6.0
			Props.ball(v, Vector3(cos(a) * 0.62, h * 0.55 + sin(a) * 0.62, f + s * 0.05), Vector3(0.08, 0.08, 0.08), "steel")
	_bake_local(v, false)


# ================================================================== Requiem for Kaltenbrunn + side eggs (M4)

func build_quest_objects() -> void:
	# Totenglocke parts: 3 candidate spots per part; only the seeded one shows in a match.
	var parts: Array = [
		["tg_part_bell", "boxcar", Vector3(55.0, 0, 21)], ["tg_part_bell", "signal_box", Vector3(56.8, 0, 46)],
		["tg_part_bell", "locomotive_cab", Vector3(52.5, 0, 41.2)],
		["tg_part_frame", "top_bunk", Vector3(-10.5, 1.8, 42)], ["tg_part_frame", "quartermaster_cage", Vector3(-14.6, 0, 33.6)],
		["tg_part_frame", "mess_stage", Vector3(38.6, 0, 33.6)],
		["tg_part_crank", "bell_tower_base", Vector3(4.5, DY, 88.6)], ["tg_part_crank", "sacristy", Vector3(36.5, DY, 88.6)],
		["tg_part_crank", "confessional", Vector3(-14.0, DY, 82.7)],
	]
	for pt: Array in parts:
		_node("res://gravelight/world/buildable_part.gd", "Part_%s_%s" % [pt[0], pt[1]], {"part_id": StringName(pt[0]), "spot_id": StringName(pt[1])}, pt[2], 0.0)
	_node("res://gravelight/world/workbench.gd", "Workbench", {}, Vector3(41.65, DY, 62.0), 180.0)
	# Fasbender's radios (7 candidates, 3 live): [id, pos, yaw]
	var radios: Array = [
		["radio_admin_switch", Vector3(-1.6, 2.2, 30.2), 0.0], ["radio_admin_fasbender", Vector3(-14.2, 4.6, 10.5), -90.0],
		["radio_rail_signalbox", Vector3(58.6, 1.0, 46.0), 90.0], ["radio_mess_kitchen", Vector3(37.0, 1.0, 45.1), 0.0],
		["radio_chapel_confessional", Vector3(-14.3, DY, 85.2), -90.0], ["radio_gen_foreman_desk", Vector3(82.0, DY + 0.9, 61.2), 180.0],
		["radio_lab_intake", Vector3(71.2, DY + 0.9, 93.7), 0.0],
	]
	for r: Array in radios:
		_node("res://gravelight/world/quest_radio.gd", "Radio_" + str(r[0]), {"radio_id": StringName(r[0])}, r[1], float(r[2]))
	_node("res://gravelight/world/switchboard.gd", "Switchboard", {}, Vector3(-3.5, 0, 29.5), 0.0)
	# Die Totenglocke over the altar, and the Four Bells' candidate spots (one per note group). T-181: the gatehouse's
	# bell hangs from the front lip of its roof over the WACHE sign (it sat in the middle of the flat roof, out of
	# sight from the ground and behind the slab for every round: the bots fired 30-70 times and never rang it).
	_node("res://gravelight/world/quest_bell.gd", "ChapelBell", {"kind": &"chapel", "bell_id": &"chapel_bell", "size": 2.0}, Vector3(12, DY + 10.7, 85), 0.0)
	var bells: Array = [
		["n1", "bell_tower_girder", Vector3(20, 6.5, 19.5)], ["n1", "bell_gatehouse_roof", Vector3(8, 3.15, 10.55)],
		["n1", "bell_boxcar_roof", Vector3(57, 3.75, 24)],
		["n2", "bell_balcony_rafters", Vector3(-1.5, 6.4, 14)], ["n2", "bell_mess_chandelier", Vector3(24, 3.4, 39)],
		["n2", "bell_bunk_beam", Vector3(-4, 3.4, 42)],
		["n3", "bell_chapel_chute", Vector3(8, DY + 2.7, 60.6)], ["n3", "bell_turbine_catwalk", Vector3(75, DY + 6.2, 74.7)],
		["n3", "bell_lift_crossbeam", Vector3(25, DY + 2.9, 60.6)],
		["n4", "bell_specimen_tank", Vector3(66.5, DY + 2.9, 84)], ["n4", "bell_nursery_window", Vector3(93, DY + 2.6, 82.5)],
		["n4", "bell_coldstore_pipe", Vector3(90, DY + 3.1, 96.5)],
	]
	for b: Array in bells:
		_node("res://gravelight/world/quest_bell.gd", "Bell_" + str(b[1]), {"kind": &"small", "bell_id": StringName(b[1]), "note": StringName(b[0]), "size": 0.4}, b[2], 0.0)
	_node("res://gravelight/world/altar_reliquary.gd", "Altar", {}, Vector3(12, DY, 81.8), 0.0)
	# Hidden song: three cylinders (fixed spots) and the phonograph in Reinholt's office.
	var cyls: Array = [["Cylinder1", Vector3(12.25, 1.0, 7.0), "REI_CYL1_01"], ["Cylinder2", Vector3(-15.3, DY + 2.5, 82.7), "REI_CYL2_01"],
		["Cylinder3", Vector3(100.2, DY + 1.0, 86.8), "REI_CYL3_01"]]
	for c: Array in cyls:
		_node("res://gravelight/world/quest_pickup.gd", str(c[0]), {"collect_tag": &"cylinder", "label": "the phonograph cylinder",
			"vo_line": StringName(c[2]), "color": Color(0.85, 0.7, 0.35)}, c[1], 0.0)
	_node("res://gravelight/world/phonograph.gd", "Phonograph", {}, Vector3(-14.0, 3.8, 30.0), -90.0)
	# Wren's brother's tag on the Intake board.
	_node("res://gravelight/world/quest_pickup.gd", "Tag_KB4471", {"interact_target": &"kb4471", "label": "tag KB-4471",
		"exchange_line": &"TAG_KB4471_01", "glint_for": &"wren", "color": Color(0.75, 0.75, 0.7)}, Vector3(80, DY + 1.4, 97.4), 0.0)
