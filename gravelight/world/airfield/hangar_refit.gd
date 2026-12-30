extends Node3D
## Assembly and evacuation bays. Everything sits against the baked walls,
## outside the aircraft sweep and clear of the paid doors and rear window.
var indicator: StandardMaterial3D
var legend: Label3D
var guides: Node3D
var glow: OmniLight3D
var _entrances: Array[BuyDoor] = []


func _ready() -> void:
	for door in get_parent().get_node("Gameplay").get_children():
		if door is BuyDoor and door.opens_zone == &"HALLE_ZWEI":
			_entrances.append(door)
	for evac in [false,true]:
		var bay := Props.group(self,"Rescue" if evac else "Assembly",Vector3(-110 if evac else -72,0,0))
		_roof(bay,evac)
		_front(bay,evac)
		_inside(bay,evac)
		Props.bake(bay)
	EvacFront.build(get_parent())   # T-612: the great leaves, hung where the boarded wall was
	_boarding()
	GLBus.flag_changed.connect(_refresh)
	_refresh()


func _roof(g: Node3D, evac: bool) -> void:
	# Raised daylight monitor over the ridge. Two shorter exhaust houses
	# over the assembly bay, one long glazed lantern over the night shift.
	for x: float in ([0.0] if evac else [-5.5,5.5]):
		var w := 17.0 if evac else 7.0
		Props.obox(g,Vector3(x,9.32,20),Vector3(w,1.48,3.06),"machine_grey")
		for side: float in [-1,1]:
			Props.obox(g,Vector3(x,9.69,20+side*1.54),Vector3(w-.18,.78,.08),"window_dark")
			for i in int(w)+1:
				Props.obox(g,Vector3(x-w*.5+i,9.64,20+side*1.6),Vector3(.09,1.12,.095),"iron")
			var c := Vector3(x,10.29,20+side*.93)
			var angle := Vector3(side*12,0,0)
			Props.obox(g,c,Vector3(w+.6,.14,1.93),"iron",angle)
			Props.obox(g,c+Vector3.UP*.114,Vector3(w+.53,.105,1.88),"snow",angle)
	if not evac:
		for x: float in [-.78,.78]:
			Props.cyl(g,Vector3(x,10,20),.34,2.33,"iron")
			Props.cyl(g,Vector3(x,10.94,20),.39,.135,"rust")
			Props.cyl(g,Vector3(x,11.35,20),.52,.09,"steel")
	for side: float in [-1,1]:
		# Tall bay numbers on both gables are visible from the service road.
		Props.obox(g,Vector3(12.15*side,4.47,20),Vector3(.09,4.75,4.6),"red_paint" if evac else "enamel_green")
		Props.stencil(g,Vector3(12.21*side,4.64,20),-90*side,"02" if evac else "01",112,Color("efe6be"),.021)
		for y: float in [2.34,6.58]:
			Props.obox(g,Vector3(12.21*side,y,20),Vector3(.04,.104,4.51),"paint_cream")
		for z: float in [12.3,27.76]:
			Props.pipe(g,Vector3(12.16*side,.16,z),Vector3(12.16*side,7,z),.092,"iron")


func _front(g: Node3D, evac: bool) -> void:
	var enamel := "red_paint" if evac else "enamel_green"
	var span := 12 if evac else 17
	for i in range(-span,span):
		if i >= -3 and i < 3:
			continue
		Props.strut(g,Vector3(i,5.8 if i%2 else 6.53,29.54),Vector3(i+1,6.53 if i%2 else 5.8,29.54),.104,"iron")
	for y: float in [5.77,6.58]:
		Props.obox(g,Vector3(0,y,29.5),Vector3(span*2+.18,.116,.24),"iron")
	Props.obox(g,Vector3(0,6.74,29.64),Vector3(span*2+.54,.18,1.49),enamel)
	Props.obox(g,Vector3(0,6.87,29.66),Vector3(span*2+.49,.09,1.46),"snow")
	if evac:   # T-612: under the canopy the front is EvacFront's; the office keeps its window
		_panel(g,-8.75,29.32,5.5,enamel)
		for x: float in [-11.3,-3.1,8.9,11.3]:
			Props.obox(g,Vector3(x,6.5,30.05),Vector3(.3,.1,.42),"iron",Vector3(-14,0,0))
			Props.obox(g,Vector3(x,6.44,30.07),Vector3(.22,.05,.3),"bulb_warm",Vector3(-14,0,0))
		return
	for s: float in [-1,1]:
		# Paired hanging carriages and guide lamps.
		for x: float in [5.9,10.84]:
			Props.obox(g,Vector3(x*s,5.94,29.72),Vector3(.53,.52,.24),"iron")
			Props.cyl(g,Vector3(x*s,5.98,29.87),.158,.1,"steel",Vector3(90,0,0))
			Props.obox(g,Vector3(x*s,5.74,29.86),Vector3(.41,.07,.18),"bulb_warm")
		var edge := 10.34
		Props.obox(g,Vector3(edge*s,2.8,29.33),Vector3(.45,5.56,.22),enamel)
		for i in 6:
			Props.obox(g,Vector3(edge*s,.24+i*.34,29.47),Vector3(.47,.13,.035),"yellow_paint",Vector3(0,0,-22*s))
	for s: float in [-1,1]:
		_panel(g,14.56*s,29.72,4.95,enamel)
		Props.obox(g,Vector3(14.56*s,2.04,29.8),Vector3(4.81,1.4,.13),enamel)
		Props.stencil(g,Vector3(14.56*s,2.04,29.89),180,"WERFT  01",64,Color("f2eccd"),.009)


func _panel(g: Node3D,x: float,z: float,w: float,enamel: String) -> void:
	Props.obox(g,Vector3(x,4.52,z),Vector3(w,1.82,.13),enamel)
	Props.obox(g,Vector3(x,4.51,z+.08),Vector3(w-.23,1.39,.052),"window_dark")
	for i in 5:
		Props.obox(g,Vector3(x+(i-2)*(w-.22)*.25,4.51,z+.14),Vector3(.069,1.51,.092),"steel")
	Props.obox(g,Vector3(x,4.51,z+.14),Vector3(w,.07,.092),"steel")
	Props.obox(g,Vector3(x,3.57,z+.14),Vector3(w,.125,.37),"iron")


func _inside(g: Node3D,evac: bool) -> void:
	# Overhead service galleries with kick plates and suspended conduits.
	for s: float in [-1,1]:
		var x := 10.62*s
		Props.obox(g,Vector3(x,4.18,20),Vector3(1.82,.132,15.72),"steel_grate")
		Props.obox(g,Vector3(x-.91*s,4.13,20),Vector3(.093,.32,15.8),"red_paint" if evac else "crane_yellow")
		Props.railing(g,Vector3(x-.89*s,4.26,12.2),Vector3(x-.89*s,4.26,27.8),.91)
		for z: float in [12.4,16.2,20,23.8,27.6]:
			Props.strut(g,Vector3(x-.87*s,4.2,z),Vector3(x-.87*s,6.7,z),.09,"iron")
			Props.strut(g,Vector3(x-.89*s,4.04,z),Vector3(11.51*s,3.1,z),.118,"iron")
			if z < 27.6:
				Props.cable(g,Vector3(x-.89*s,4.03,z),Vector3(x-.89*s,4.03,z+3.8),.49,.032,9,"rubber")
			Props.obox(g,Vector3(x,4.03,z),Vector3(.41,.14,.28),"iron")
			Props.obox(g,Vector3(x,3.94,z),Vector3(.31,.076,.19),"bulb_warm")
		for i in 12:
			if evac:
				for door in _entrances:
					var dx := door.position.x - g.position.x
					Props.obox(g,Vector3(dx+1.14*s,.025,24.3+i*.56),Vector3(.114,.013,.4),"paint_cream")
			else:
				Props.obox(g,Vector3(8.58*s,.025,13+i*1.35),Vector3(.114,.013,.95),"paint_cream")
	if evac:
		_waiting(g)
		_battery(Vector3(-99.3,2.7,22.7),2.3,8.5,"ffc27a")
		_battery(Vector3(-107.5,4.6,14.2),1.5,12.0,"9fb9dc")
	# A travelling bridge over the aircraft, clear of both tails.
	var rail := 25.92 if evac else 15.15
	for z: float in [rail-.46,rail+.46]:
		Props.obox(g,Vector3(0,5.99,z),Vector3(20,.49,.164),"crane_yellow")
		for y: float in [5.72,6.26]:
			Props.obox(g,Vector3(0,y,z),Vector3(20,.073,.33),"iron")
		for i in range(-9,10):
			Props.obox(g,Vector3(i,5.99,z),Vector3(.051,.48,.26),"iron")
	var hook := Vector3(7 if evac else -5.42,5.97,rail)
	Props.obox(g,hook,Vector3(1.31,.85,1.32),"machine_grey")
	for s: float in [-1,1]:
		Props.strut(g,hook+Vector3(s*.24,0,0),hook+Vector3(s*.15,-1.71,0),.043,"rubber",true)
	Props.obox(g,hook-Vector3.UP*1.73,Vector3(.55,.35,.26),"crane_yellow")


## T-612: battery lamps, on before the field has power: the waiting corner and the bay behind the tail were black.
func _battery(at: Vector3,energy: float,reach: float,tint: String) -> void:
	var l := OmniLight3D.new()
	l.position = at
	l.light_color = Color(tint)
	l.light_energy = energy
	l.omni_range = reach
	l.omni_attenuation = 1.1
	l.distance_fade_enabled = true
	l.distance_fade_begin = 34.0
	l.distance_fade_length = 10.0
	add_child(l)


## T-612: where the squad waits for its aircraft: the bay's east side (local to the hangar's middle, x -110).
func _waiting(g: Node3D) -> void:
	for z: float in [20.6,22.7,24.8]:
		Props.bench(g,Vector3(11.1,0,z),90,1.8)
	for row: Array in [[10.35,20.2,.62,.3,"leather"],[10.3,23.8,.7,.36,"walnut"],[10.42,25.6,.5,.27,"leather"]]:
		Props.trunk(g,Vector3(float(row[0])-.19,0,float(row[1])-float(row[2])*.5),Vector3(float(row[0])+.19,float(row[3]),float(row[1])+float(row[2])*.5))
	Props.crate(g,Vector3(10.7,0,18.6),.8,12)
	Props.crate(g,Vector3(10.75,.8,18.55),.55,-20)
	# the departures board on the east wall, and the wall's own lamp over it
	Props.obox(g,Vector3(11.56,2.15,22.7),Vector3(.06,1.25,2.5),"walnut")
	Props.obox(g,Vector3(11.52,2.15,22.7),Vector3(.04,1.1,2.34),"black_paint")
	Props.stencil(g,Vector3(11.49,2.5,22.7),90,"DEPARTURES",44,Color("efe6be"),.0065)
	Props.stencil(g,Vector3(11.49,2.18,22.7),90,"02    COURIER    CREW + SQUAD",26,Color("d9d3bd"),.0052)
	Props.stencil(g,Vector3(11.49,1.92,22.7),90,"WHEN THE INN IS GONE",26,Color("ffb257"),.0052)
	Props.obox(g,Vector3(11.3,2.95,22.7),Vector3(.5,.05,1.5),"enamel_green",Vector3(0,0,-14))
	Props.obox(g,Vector3(11.3,2.91,22.7),Vector3(.3,.03,1.2),"bulb_warm",Vector3(0,0,-14))
	# a yellow way from the leaves to the foot of the stair, with posts and rope beside it
	for i in 9:
		Props.obox(g,Vector3(3.76,.026,29.0-i*.62),Vector3(.62,.012,.34),"yellow_paint",Vector3(0,0,0))
	for z: float in [24.6,26.4,28.2]:
		Props.cyl(g,Vector3(5.1,.5,z),.028,1.0,"brass")
		Props.cyl(g,Vector3(5.1,.03,z),.15,.06,"iron")
	for z: float in [24.6,26.4]:
		Props.cable(g,Vector3(5.1,.94,z),Vector3(5.1,.94,z+1.8),.18,.022,8,"rope")


func _boarding() -> void:
	# T-612: one lit board over the opening says what the courier is doing, with a lamp at each end and one on each
	# jamb. Its letters read from the runway.
	var board := Props.group(self,"EvacBoard",Vector3(-107.1,7.62,29.86))
	Props.obox(board,Vector3.ZERO,Vector3(7.4,1.12,.2),"olive_steel")
	Props.obox(board,Vector3(0,0,.09),Vector3(7.1,.88,.06),"black_paint")
	Props.obox(board,Vector3(0,.6,.12),Vector3(7.6,.07,.55),"zinc")
	Props.obox(board,Vector3(0,.66,.12),Vector3(7.55,.07,.5),"snow")
	for x: float in [-3.3,-1.1,1.1,3.3]:
		Props.strut(board,Vector3(x,-.5,-.08),Vector3(x,-.85,-.5),.07,"iron")
		Props.strut(board,Vector3(x,.45,-.08),Vector3(x,-.4,-1.0),.06,"iron")
	Props.bake(board)
	legend = Props.stencil(self,Vector3(-107.1,7.62,30.0),180,"",96,Color.WHITE,.0085)
	legend.shaded = false
	indicator = StandardMaterial3D.new()
	indicator.albedo_color = Color("121516")
	indicator.emission_enabled = true
	indicator.emission_energy_multiplier = 1.48
	for at: Vector3 in [Vector3(-110.4,7.62,30.0),Vector3(-103.8,7.62,30.0),Vector3(EvacFront.X0-.13,3.5,29.1),Vector3(EvacFront.X1+.13,3.5,29.1)]:
		var lens := Props.cyl(self,at,.17,.12,"iron",Vector3(90,0,0))
		lens.material_override = indicator
	glow = OmniLight3D.new()
	glow.position = Vector3(-107.1,6.9,31.2)
	glow.omni_range = 9.0
	glow.light_energy = 1.7
	glow.omni_attenuation = 1.3
	glow.distance_fade_enabled = true
	glow.distance_fade_begin = 60.0
	glow.distance_fade_length = 20.0
	add_child(glow)
	guides = Props.group(self,"BoardingLights",Vector3(-106,0,0))
	for z: float in [24.94,26.38,27.82,30.33,31.77,33.21]:
		for s: float in [-1,1]:
			var stripe := Props.obox(guides,Vector3(s*.27,.048,z),Vector3(.7,.013,.112),"paint_cream",Vector3(0,-s*35,0))
			stripe.material_override = indicator
	Props.bake(guides)


func _refresh(flag: StringName = &"",_value: Variant = null) -> void:
	if flag not in [&"",&"inn_destroyed",&"airfield_power"]:
		return
	var ready_now := GameState.has_flag(&"inn_destroyed")
	var powered := GameState.has_flag(&"airfield_power")
	guides.visible = ready_now
	legend.text = "BOARD   /   02" if ready_now else ("STANDBY" if powered else "NO POWER")
	indicator.emission = Color("24e07e") if ready_now else (Color("ff941a") if powered else Color("e32115"))
	legend.modulate = indicator.emission
	glow.light_color = indicator.emission
