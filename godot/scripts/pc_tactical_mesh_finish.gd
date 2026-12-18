extends RefCounted
## Mesh-space finishing profiles for the audited revision 97 atlas. Applied
## once, before face welding, so UV splits, groups and poses use one shape.
const CATALOGUE := "cc8abcae5a61373674ab612ba3d1b8bc8b9ee0ab04fdad433e5fa8065beb04d5"

# Outer tyre bead, crown station, bead setback. The adjoining dish uses
# the very same bead ring. The inset dish on 123 turns the other way.
const RINGS := {
	115: Vector3(47.9,46.46,0.42), 117: Vector3(56.1,49.323,0.48),
	119: Vector3(56.1,49.323,0.48), 121: Vector3(36.1,31.843,0.37),
	123: Vector3(24.6,21.792,-0.22), 125: Vector3(29.4,27.96,0.28),
	127: Vector3(43.1,37.961,0.53), 129: Vector3(26.5,24.0142,0.31),
	131: Vector3(26.5,24.0142,0.31), 133: Vector3(43.9,39.535,0.42),
	135: Vector3(26.1,23.6574,0.30), 139: Vector3(28.9,26.155,0.34),
}
# Shoulder stations (inner, outer), amount to round back towards centre.
const SHOULDERS := {
	137: Vector3(18.614,22.96,0.43), 141: Vector3(26.0,34.4,0.62),
	143: Vector3(26.0,34.4,0.62), 159: Vector3(27.375,32.7,0.45),
}
const COURSE_LIFT := {
	145:0.32, 146:0.32, 147:0.43, 149:0.43, 151:0.34, 153:1.6,
	154:1.3, 156:1.6, 157:0.78, 158:0.74,
}

# The catalogue cuts longitudinal courses at fixed stations. Remap one
# coordinate across the entire course, including intermediate points on
# clipped triangles. Treating only welded corners leaves T-junctions behind.
# Each row is (first station, pitch, fraction of seal width reclaimed).
const COURSES := {
	0: Vector3(-100,782.0/5,0.38), 1: Vector3(-100,782.0/5,0.38),
	45: Vector3(-682,1364.0/9,0.36), 46: Vector3(-682,1364.0/9,0.36),
	47: Vector3(-1280,2560.0/18,0.44),
	108: Vector3(-2048,4096.0/24,0.32),
}
const BROKEN_WEST := Vector3(-2048,1648.0/10,0.32)
const BROKEN_EAST := Vector3(250,1798.0/11,0.32)

# Park the wipers below the eye line. Rotate in the pane plane so the
# blade keeps its length and clearance, and pivots on the moved arm tip.
static func _park_wiper(vertices: Array, id: int, blade: bool) -> void:
	var truck := id == 159
	var btr := id == 137
	var slope := 0.10588 if truck else (1.845 if btr else 2.0295)
	var rise := 1.0/sqrt(1.0+slope*slope)
	var pivot := Vector3(3.3,63.07,19.8) if truck else (Vector3(3,46.252,12.405) if btr else Vector3(3,34.511,11.193))
	var turn := -0.35 if truck else -0.46
	var angle := 0.37 if blade else turn
	var dx := 6.889 if btr else 12.544
	var dy := (2.304 if btr else 3.84)/rise
	for p: Array in vertices:
		# Parallel truck arms, mirrored on the split screens.
		var side := 1.0 if truck else signf(p[0])
		var base := -24.0 if truck and p[0]<0.0 else pivot.x
		var x: float = side*p[0]-base
		var y: float = ((p[2]-pivot.z)-slope*(p[1]-pivot.y))*rise
		var across := x*cos(angle)-y*sin(angle)
		var along := x*sin(angle)+y*cos(angle)
		if blade:
			across += dx*(cos(turn)-cos(angle))-dy*(sin(turn)-sin(angle))
			along += dx*(sin(turn)-sin(angle))+dy*(cos(turn)-cos(angle))
		p[0] = side*(base+across)
		p[1] -= slope*(along-y)*rise
		p[2] += (along-y)*rise

# Drawn stations in catalogue units. The painted wheel shells are independent
# of the return strip. Fit their silhouettes about the lower tangent, not the
# axle, so resizing a rim never lifts it off the ground. Last value is the
# count of pressed pockets, not a count of mechanical parts.
const PROFILES := {
	115:[-30.0,15.0,14.83,[-53,-19,15,45.5,76],10],
	117:[-30.0,9.4,11.55,[-67,-37,-7,23,53,83],8],
	119:[-30.0,13.7,14.18,[-67,-36,-5,26,57,88],8],
	121:[-19.0,8.3,8.74,[-46,-28,-8,12,34,56],6],
	123:[-15.6,5.65,5.83,[-33.5,-20.75,-8,4.75,17.5,30.25,43],8],
	125:[-25.1,8.0,7.35,[-45,-30,-15,0,15,30,45],8],
	127:[-39.0,9.6,10.7,[-53,-29,-5,19,43,67],10],
	129:[-19.0,6.15,7.04,[-32.45,-15.475,1.5,18.475,35.45],6],
	131:[-19.0,5.65,5.92,[-32.1,-17.26,-2.42,12.42,27.26,42.1],8],
	133:[-26.0,9.8,11.62,[-75.72,-47.312,-18.904,9.504,37.912,66.32],6],
	135:[-17.0,5.8,6.48,[-42.55,-26.502,-10.454,5.594,21.642,37.69],6],
	137:[-11.8,8.856,10.66,[-50.02,-29.52,14.76,35.26],8],
	139:[-19.0,7.565,7.75,[-43.3,-27.2,-11.1,5,21.1,37.2,53.3],6],
	141:[-34.8,11.84,15.7,[-35.2,44],8],
	143:[-34.8,11.84,15.7,[-35.2,44],8],
	159:[-34.8,14.8,15.42,[-59,-22,70],6],
}

static func wheel_index(id: int, part: String) -> int:
	if id in RINGS:
		if part.begins_with("roadwheel_"): return int(part[10])
	elif id == 159 or id == 137:
		if "_axle_" in part and part != "truck_rear_axle_tube": return int(part.split("_axle_")[1][0])
	elif id == 141 or id == 143:
		if "_wheel_" in part and not part.ends_with("_panel"): return int(part.split("_wheel_")[1][0])
	return -1

# Body-study centres, back to front. The printed side view of 137 has
# two close pairs with a narrow centre aisle, not a wheel-sized void.
# Both four-wheel variants share a single drawing in the manual.
const BODY_STATIONS := {
	137:[-42.5,-19.0,8.8,32.3],
	141:[-45.2,34.4],
	143:[-45.2,34.4],
}

static func wheel_station(id: int, index: int) -> float:
	if id in BODY_STATIONS: return BODY_STATIONS[id][index]
	return PROFILES[id][3][index]

# Shell study in catalogue space. Keep a short foredeck and a deep
# return under the nose. Each station is shared by every adjoining face.
# The two source meshes are identical; vary only cosmetic trim between them.
static func _scout_shell(id: int, part: String, vertices: Array) -> void:
	if part == "brdm_compound_boat_hull":
		for p: Array in vertices:
			var side := signf(p[0])
			if p[1]>90.0:
				p[0] = side*(24.5 if p[2]>0.0 else 21.8)
				p[1] = 70.0 if p[2]>0.0 else 66.0
				p[2] = 5.0 if p[2]>0.0 else -2.0
			elif p[1]>75.0:
				p[0] = side*(30.7 if p[2]>0.0 else 24.0)
				p[1] = 58.0 if p[2]>0.0 else 54.0
				p[2] = 7.2 if p[2]>0.0 else -14.0
			elif p[1]>45.0:
				p[1] = 44.0
				if p[2]<0.0: p[2] = -22.8
			elif p[1]<-80.0:
				if p[2]<0.0:
					p[2] = -17.0
					p[0] = side*23.0
			elif p[2]<0.0:
				p[2] = -22.8
	elif part == "brdm_raised_crew_enclosure":
		for p: Array in vertices:
			if p[1]>0.0: p[1] += 10.0
	elif part in ["brdm_crew_side_glass","brdm_side_window_sill","brdm_side_grab_handle",
			"brdm_side_periscope","refine_brdm_access_grip"]:
		# Project each fitting through the two triangles under it. Their
		# diagonals run opposite ways on the two sides of the UV bake.
		for p: Array in vertices:
			var v := minf(1.0,maxf(0.0,(p[2]-7.0)/13.0))
			var rear: float = p[1]+67.76-9.68*v
			var fore: float = 42.24-26.4*v-p[1]
			if p[0]>0.0:
				p[1] += 10.0*maxf(rear/110.0,1.0-fore/73.92)
			else:
				p[1] += 10.0*minf(rear/73.92,1.0-fore/110.0)
	elif part in ["brdm_broad_crew_windscreen","brdm_armoured_window_shutter","brdm_window_sill",
			"brdm_shutter_prop","brdm_shutter_hinge",
			"brdm_crew_hatch","brdm_crew_hatch_handle","brdm_crew_hatch_hinge",
			"refine_brdm_windscreen_wiper","refine_brdm_windscreen_wiper_blade"]:
		# Translate the complete glazed bay after parking the wipers.
		for p: Array in vertices: p[1] += 10.0
	elif part == "brdm_folded_wave_deflector" or part.begins_with("brdm_wave_vane_"):
		for p: Array in vertices:
			p[1] = 60.0+(p[1]-77.0)*0.76
			p[2] -= 0.26
	elif part in ["headlight_mount_foot","headlight_housing","headlight_lens","lamp_guard"]:
		for p: Array in vertices:
			p[1] -= 21.6
			p[2] += 1.6
	elif part in ["refine_tow_mount","refine_forged_tow_eye"]:
		for p: Array in vertices:
			if p[1]>0.0:
				p[1] -= 25.4
				p[2] += 2.7
	elif part == "brdm_stowed_auxiliary_wheel_panel":
		# The unpainted inboard surface must sit inside the lower shell.
		for p: Array in vertices:
			p[0] *= 0.88
			p[1] -= 8.0
	elif part.begins_with("brdm_boarding_step_"):
		for p: Array in vertices:
			p[1] -= (p[1]+66.88)*5.28/116.16
			p[2] -= (7.5-p[2])*3.8/26.5
			p[0] += signf(p[0])*0.38
	elif part == "brdm_fender":
		for p: Array in vertices:
			p[1] = (-67.0 if id==141 else -69.0) if p[1]<0.0 else (55.0 if id==141 else 58.0)
			var outer := smoothstep(25.6,35.2,absf(p[0]))
			p[2] = -0.65+(p[2]+3.6)*(1.7 if id==141 else 2.4)-outer*0.55

static func _bodywork(id: int, part: String, vertices: Array) -> void:
	var index := wheel_index(id,part)
	if index >= 0:
		var profile: Array = PROFILES[id]
		var centre: float = profile[3][index]
		var scale: float = profile[2]/profile[1]
		for p: Array in vertices:
			p[1] = wheel_station(id,index)+(p[1]-centre)*scale
			p[2] = profile[0]+(p[2]-profile[0])*scale
	elif part == "lower_hull_boat":
		# Tuck the lower corners in behind the wheels. Preserve the top seam.
		var drop: float = PROFILES[id][0]
		for p: Array in vertices:
			var taper := 1.0-smoothstep(drop,drop*0.62,p[2])
			p[0] *= 1.0-taper*(0.19 if id in [129,131,133,135,139] else 0.12)
			p[1] *= 1.0-0.073*taper
	elif part in ["side_skirt_panel","molot_segmented_side_skirt","gill_armour_panel"] or part.begins_with("skirt_panel_"):
		var lip := 4.0 if id in [117,119] else (3.0 if id==121 else (-4.05 if id==123 else -1.7))
		for p: Array in vertices:
			var hem := maxf(0.0,lip-p[2])
			var drape := 0.52 if id==117 else (0.32 if id==125 else (1.57 if id==121 else 0.91))
			p[2] -= hem*(drape+0.043*sin(p[1]*0.081))
			p[0] *= 1.0-0.0015*hem
	elif part == "btr_boat_armour" or part == "btr_compound_bow":
		# Keep the glass and sill fixed. Cut the underside back to the
		# chin, and carry the high belt out to the tip of the bow.
		for p: Array in vertices:
			var keel := 1.0-smoothstep(-6.0,7.0,p[2])
			var bow := smoothstep(31.0,61.0,p[1])
			p[0] *= 1.0-0.15*keel-0.08*bow
			p[1] -= keel*(10.5*bow+1.9*smoothstep(0.0,32.0,p[1]))
			p[2] += 3.4*keel+bow*2.4
	elif part == "btr_folded_trim_vane" or part.begins_with("btr_trim_vane_"):
		# The painted strip and its edge details share the upper bow plane.
		# Follow the interval between stations rather than the lower keel.
		for p: Array in vertices:
			var u: float = (p[1]-49.2)/11.48
			p[1] -= 1.67*u
			p[2] += 1.59+1.27*u
			p[0] *= 0.94
	elif id==137 and part in ["headlight_mount_foot","headlight_housing","headlight_lens","lamp_guard"]:
		for p: Array in vertices:
			p[0] *= 0.94
			p[2] += 1.73
	elif part == "acrv_rear_pintle":
		# Seat the rear detail on the receding lower panel.
		for p: Array in vertices:
			p[1] += (3.1-p[2])*0.435
	elif id==137 and part in ["refine_tow_mount","refine_forged_tow_eye"]:
		# Keep the front loops seated on the new chin. The rear is unchanged.
		for p: Array in vertices:
			if p[1]>0.0:
				p[1] -= 2.7
				p[2] += 5.0
	elif part == "btr_fender":
		for p: Array in vertices:
			p[2] += 4.85
			p[1] += 5.0 if p[1]<0.0 else 1.0
	elif part in ["bradley_lower_track_skirt","bmp_side_track_skirt","acrv_side_track_skirt"]:
		# Recess the return behind a deep, straight lower valance.
		var shoulder := -5.39 if id==131 else (4.21 if id==133 else (-1.31 if id==135 else 3.55))
		for p: Array in vertices:
			p[2] -= maxf(0.0,shoulder-p[2])*(1.18 if id==131 else 0.82)
	elif part == "armoured_upper_hull_sloped_glacis":
		# Preserve rear doors and the roof seam. Broaden the sloping
		# front face of the high-roof transport, taper the low noses.
		for p: Array in vertices:
			var fore := smoothstep(0.34,0.88,p[1]/absf(PROFILES[id][3][-1]))
			var low := 1.0-smoothstep(0.0,19.0 if id==129 else 10.0,p[2])
			p[0] *= 1.0-fore*(0.04 if id==129 else 0.092)*low
	elif part == "truck_sloping_bonnet" or part.begins_with("truck_bonnet_"):
		# Crown the top and centre rib, keeping the wing joint fixed.
		for p: Array in vertices:
			var run := smoothstep(63.0,108.0,p[1])
			p[2] += 0.68*sin(run*PI)*smoothstep(6.0,13.0,p[2])*(1.0-smoothstep(4.0,24.0,absf(p[0])))
	elif part.begins_with("truck_canvas_"):
		for p: Array in vertices:
			var gather := smoothstep(17.0,42.0,p[2])
			p[0] *= 1.0-0.105*gather*gather
			p[2] -= 1.8*gather*smoothstep(15.0,31.0,absf(p[0]))

# The pinned atlas emits two mirrored strips of twelve-triangle tiles.
# Meet at the inner corners only: the outside retains a shallow visible
# seam, but the background can no longer shine through at grazing angles.
static func _close_strip_seams(tiles: Array) -> void:
	var count := tiles.size()
	if count not in [1104,1152]: return
	var half := count >> 1
	for i in range(0,count,12):
		var following := i+12
		if following == half or following == count: following -= half
		var left := i<half
		var a: Array = tiles[i+1].vertices[1 if left else 0]
		var b: Array = tiles[following].vertices[0 if left else 1]
		var ay: float = a[1]
		var az: float = a[2]
		var by: float = b[1]
		var bz: float = b[2]
		for j in [i,following]:
			for k in range(j,j+12):
				for p: Array in tiles[k].vertices:
					if (p[1]==ay and p[2]==az) or (p[1]==by and p[2]==bz):
						p[1] = (ay+by)*0.5
						p[2] = (az+bz)*0.5

static func finish(model: Dictionary) -> void:
	var id := int(model.shape_index)
	if id in COURSES or id == 114:
		_panel_joints(model, id)
		return
	if id in RINGS:
		var tiles := []
		for face: Dictionary in model.triangles:
			if face.component == "track_shoe": tiles.append(face)
		_close_strip_seams(tiles)
	var floor_z: float = model.bounds.min[2]
	var height: float = model.bounds.max[2]-floor_z
	var half_width: float = (model.bounds.max[0]-model.bounds.min[0])*0.5
	for triangle: Dictionary in model.triangles:
		var part: String = triangle.component
		if id in PROFILES: _bodywork(id,part,triangle.vertices)
		# The loaded sidewall flattens progressively into the contact patch.
		# A single monotonic curve also keeps split tyre faces welded.
		if id in SHOULDERS and part.ends_with("_tyre"):
			for p: Array in triangle.vertices:
				var above: float = p[2]-floor_z
				var contact := 1.0-smoothstep(0.0,half_width*0.15,above)
				# Flatten at the floor, then flare slightly above the footprint.
				p[2] -= 0.51*above*contact
		if id in RINGS:
			if part == "track_shoe":
				for p: Array in triangle.vertices:
					var span := smoothstep(0.0,2.5,p[2]-floor_z)
					var return_run := smoothstep(0.19,0.29,(p[2]-floor_z)/height)
					# Return sag fades at the rear curve. Scale its
					# depth and spacing with the individual body width.
					var dip := sin(p[1]*6.5/half_width+0.6)
					var wrap := smoothstep(0.0,0.24,(p[1]-model.bounds.min[1])/half_width)
					var shoulder := smoothstep(0.70,0.98,absf(p[0])/half_width)
					p[2] -= span*return_run*wrap*(0.13+0.007*half_width*dip*dip+0.1*shoulder)
				continue
			if not part.begins_with("roadwheel_"): continue
			var ring: Vector3 = RINGS[id]
			for p: Array in triangle.vertices:
				var x := absf(p[0])
				if absf(x-ring.x)<0.001:
					p[0] -= signf(p[0])*ring.z
				elif absf(x-ring.y)<0.001:
					p[0] += signf(p[0])*minf(0.56,(ring.x-ring.y)*0.16)
		elif id in SHOULDERS:
			if part in ["truck_wiper","refine_btr_windscreen_wiper","refine_btr_windscreen_wiper_blade",
					"refine_brdm_windscreen_wiper","refine_brdm_windscreen_wiper_blade"]:
				_park_wiper(triangle.vertices,id,part.ends_with("_blade"))
			if id in [141,143]: _scout_shell(id,part,triangle.vertices)
			if part in ["truck_canvas_cover","truck_canvas_entry_surround"]:
				for p: Array in triangle.vertices:
					# Each bay has a raised bow and a lower, unsupported span.
					var sag := sin((p[1]+78.0)*PI/24.0)
					var curtain := smoothstep(16.0,26.0,p[2])*(1.0-smoothstep(30.0,36.0,p[2]))
					var crease := sin((p[1]+76.3)*PI/24.0+(p[2]-29.0)*0.058)
					var pull := sin((p[1]+78.0)*PI/12.0+0.09*(p[2]-16.0))
					var tension := smoothstep(-78.0,-63.0,p[1])*(1.0-smoothstep(9.0,24.0,p[1]))
					p[0] *= 1.0-curtain*(0.041*crease*crease+0.014*pull*pull)*(0.52+0.65*tension)
					p[2] -= 1.48*sag*sag*smoothstep(30.0,44.0,p[2])*(1.0-smoothstep(21.0,32.25,absf(p[0])))
			elif part.ends_with("_tyre"):
				var ring: Vector3 = SHOULDERS[id]
				if part.ends_with("_inner_tyre"): ring = Vector3(20.55,25.875,0.41)
				for p: Array in triangle.vertices:
					var flare := 1.0-0.38*(1.0-smoothstep(0.0,half_width*0.2,p[2]-floor_z))
					if absf(absf(p[0])-ring.x)<0.002: p[0] += signf(p[0])*ring.z*flare
					elif absf(absf(p[0])-ring.y)<0.002: p[0] -= signf(p[0])*ring.z*flare
		elif id < 145 or id == 160:
			if part in ["crushed_open_chassis","buckled_front_deck","buckled_front_deck_torn_edge",
					"torn_sidewall","torn_sidewall_torn_edge","open_bay_floor","truck_twisted_chassis_rail",
					"truck_peeled_bonnet","truck_peeled_bonnet_torn_edge","truck_collapsed_canvas_bow",
					"truck_burned_canvas_shred","truck_burned_canvas_shred_torn_edge"]:
				# A common fold across the cut edges, biased to a different corner per shell.
				for p: Array in triangle.vertices:
					var lift := smoothstep(0.0,height*0.55,p[2]-floor_z)
					var fold := lift*(0.55+0.42*sin(id*1.37+p[1]*0.032+p[0]*0.021))
					p[0] *= 1.0-0.13*fold
					p[1] *= 1.0-0.052*fold
					p[2] -= 0.12*(p[2]-floor_z)*fold
				continue
			if part == "collapsed_tyre":
				for p: Array in triangle.vertices:
					var above: float = p[2]-floor_z
					var load := 0.44+0.065*sin(p[1]*0.09)
					p[2] -= above*load*(1.0-smoothstep(0.0,minf(7.0,height*0.24),above))
				continue
			if part == "buckled_upper_track_shoe":
				for p: Array in triangle.vertices:
					var clearance := minf(p[2]-floor_z,model.bounds.max[2]-p[2])
					p[2] -= smoothstep(0.0,1.3,clearance)*(0.56+0.44*cos(p[1]*0.18+p[0]*0.04))
				continue
			if part != "exposed_wheel_dish": continue
			# Buckle the exposed return, keeping the inboard seat and axle.
			for p: Array in triangle.vertices:
				var lip := smoothstep(39.9,40.8,absf(p[0]))
				var lower := 1.0-smoothstep(0.0,0.42*height,p[2]-floor_z)
				var buckle := sin(0.51*p[1]+0.68*p[2])
				p[0] -= signf(p[0])*lip*(0.26+0.21*buckle+lower*(0.39+0.12*buckle))
		elif part in ["architecture_foundation","architecture_remaining_foundation","cabin_foundation_stone"]:
			# Keep the corners and bottom course seated, break up the mortar bed.
			for p: Array in triangle.vertices:
				var course := minf(height*0.0028,0.48)
				var clearance := minf(p[2]-floor_z,model.bounds.max[2]-p[2])
				var bed := sin((p[0]+p[1])*5.2/height)*cos(p[1]*13.0/height)
				var settlement := cos(PI*p[0]/half_width)*sin(PI*p[1]/height)
				var corner := smoothstep(0.82,1.0,absf(p[0])/half_width)
				p[2] -= course*(0.68+0.38*bed+0.19*settlement)*(1.0-0.32*corner)*smoothstep(0.0,course*3.0,clearance)
		elif id in [148,150,152]:
			if not part.begins_with("architecture_fallen_") and part not in ["architecture_slab_exposed_core","architecture_lintel_fracture"]: continue
			for p: Array in triangle.vertices:
				var bed := sin(p[0]*0.19+0.087*p[1])*cos(p[1]*0.16)
				p[2] -= (0.46+0.44*bed)*smoothstep(-30.0,-27.5,p[2])
		elif id == 155:
			if part in ["architecture_sill","architecture_base_window_lintel"]:
				for p: Array in triangle.vertices:
					var edge := maxf(absf(p[0]),absf(p[1]))
					p[2] -= smoothstep(124.3,126.36,edge)*0.84
				continue
			if not part.begins_with("architecture_roof_coping"): continue
			# Drainage fall from the outside arris towards the flat roof.
			for p: Array in triangle.vertices:
				if maxf(absf(p[0]),absf(p[1]))<127.9 and p[2]==128.0: p[2] -= 1.35
		elif id in COURSE_LIFT:
			if part == "architecture_splintered_stud":
				for p: Array in triangle.vertices:
					var lift := smoothstep(12.0,model.bounds.max[2],p[2])
					var lean := sin(0.061*p[0]+0.048*p[1])*lift*2.4
					p[0] += lean*smoothstep(0.0,6.0,minf(p[0]-model.bounds.min[0],model.bounds.max[0]-p[0]))
			elif part in ["architecture_slate_course","architecture_tile_lip","architecture_clay_tile","cabin_tile_lip","cabin_tile_edge","cabin_clay_tile"]:
				for p: Array in triangle.vertices:
					var scale: float = COURSE_LIFT[id]
					var roll := sin((p[0]+p[1])*0.16/scale)*cos((p[0]-p[1])*0.075/scale)
					var clearance := minf(model.bounds.max[2]-p[2],p[2]-model.bounds.min[2])
					var camber := 1.0-minf(1.0,absf(p[0])/half_width)
					p[2] += scale*(0.12+0.74*roll+0.46*camber*camber)*smoothstep(0.0,scale*2.0,clearance)
		elif id in [161,162]:
			# The gathered trouser cuff and boot share a seam. Apply the same
			# height-limited displacement on either side of every material split.
			for p: Array in triangle.vertices:
				var waist := smoothstep(-78.0,-73.0,p[2])*(1.0-smoothstep(-67.0,-56.0,p[2]))
				var fold := sin(p[2]*1.28+p[0]*0.36+0.21*p[1])
				var knee := smoothstep(-88.0,-84.0,p[2])*(1.0-smoothstep(-82.0,-78.0,p[2]))
				var back := smoothstep(-66.0,-62.0,p[2])*(1.0-smoothstep(-59.0,-53.0,p[2]))
				var drape := 0.28*back*sin(0.68*p[0]+0.31*p[2])+0.08*waist*cos(p[0]*1.3)
				var envelope := sin(PI*(p[1]-model.bounds.min[1])/(model.bounds.max[1]-model.bounds.min[1]))
				p[1] += (0.32*fold*waist+0.23*knee*sin(p[2]*1.7+p[0]*0.48)+drape)*envelope
		elif id in [163,164]:
			_hind_profile(part,triangle.vertices)

# Both animation states use identical cabin tooling. Work in authored mesh
# coordinates so a paint boundary or UV island cannot split the profile.
static func _hind_profile(part: String, vertices: Array) -> void:
	if part == "sculpted_fuselage":
		for p: Array in vertices:
			var belly := smoothstep(-39.0,-22.0,p[2])*(1.0-smoothstep(-16.0,9.0,p[2]))
			var cabin := smoothstep(-240.0,-95.0,p[1])*(1.0-smoothstep(110.0,245.0,p[1]))
			var cheek := smoothstep(85.0,166.0,p[1])*(1.0-smoothstep(216.0,280.0,p[1]))
			p[0] *= 1.0-0.105*belly*cabin-0.085*cheek*smoothstep(-8.0,46.0,p[2])
			# Short taper behind the slab-sided cabin into the tail fairing.
			var waist := smoothstep(-295.0,-212.0,p[1])*(1.0-smoothstep(-205.0,-95.0,p[1]))
			p[0] *= 1.0-0.155*waist
			p[2] += 6.2*waist*(1.0-smoothstep(-6.0,32.0,p[2]))
	elif part in ["cabin_window","cabin_window_frame"]:
		# Lift the pane clear of the painted surround and chamfered cabin.
		for p: Array in vertices:
			p[0] += signf(p[0])*(1.35 if part=="cabin_window" else 1.06)
	elif part in ["pilot_canopy","gunner_canopy","pilot_arch_frame","gunner_arch_frame",
			"pilot_longitudinal_frame","gunner_longitudinal_frame","hind_canopy_bridge"]:
		for p: Array in vertices:
			# Two distinct crowns. Keep each sill at its existing deck station.
			var rear := smoothstep(77.0,102.0,p[1])*(1.0-smoothstep(118.0,166.0,p[1]))
			var fore := smoothstep(174.0,196.0,p[1])*(1.0-smoothstep(209.0,264.0,p[1]))
			var blown := rear*smoothstep(68.0,96.0,p[2])+fore*smoothstep(61.0,81.0,p[2])
			p[0] *= 1.0+0.072*blown
			p[2] += blown*(3.6-0.0018*p[0]*p[0])
			# A fuller front quarter turns down more steeply into the nose.
			# Warp the rails together with the glass, fixing both endpoints.
			var brow := smoothstep(218.0,254.0,p[1])*(1.0-smoothstep(264.0,281.0,p[1]))
			brow *= smoothstep(55.0,69.0,p[2])
			p[0] *= 1.0+0.105*brow
			p[2] += 2.35*brow
			# Stand proud of the curved panes, especially where the front
			# bows cross the sloping windscreen at a shallow angle.
			if part.ends_with("_frame"):
				# Ease the narrow end of the rail back onto the sill.
				var foot := smoothstep(37.0,54.0,p[2])
				p[0] *= 1.0+0.029*foot
				p[2] += 0.46+0.51*foot
				var slope := smoothstep(141.0,156.0,p[1])*(1.0-smoothstep(166.0,174.0,p[1]))
				p[1] += 1.15*(slope+smoothstep(239.0,264.0,p[1])*foot)

static func _panel_joints(model: Dictionary, id: int) -> void:
	var axis := 1 if id in [0,46,47] else 0
	var direction := -1.0 if id == 1 else 1.0
	var profile: Vector3 = COURSES.get(id,Vector3.ZERO)
	for triangle: Dictionary in model.triangles:
		for point: Array in triangle.vertices:
			var along: float = direction*point[axis]
			if id == 114:
				# Both ends of the break have their own irregular outline.
				if absf(along) <= 750.0: continue
				profile = BROKEN_WEST if along < 0.0 else BROKEN_EAST
			if id == 47 and absf(along) > 1200.0: continue
			if id in [0,1] and along <= 0.0: continue
			var station := roundf((along-profile.x)/profile.y)
			var error := along-(profile.x+station*profile.y)
			# The lips are 1.4 units either side of the centre. Leave the
			# centre fixed and ease out before the broad face of the slab.
			if absf(error) < 0.001 or absf(error) > 4.0: continue
			var joint := profile.z+0.055*cos(station*2.35)+0.043*cos(station*0.53)
			var shift := -error*joint*(1.0-smoothstep(1.4,4.0,absf(error)))
			if id in [0,1]:
				# Follow the raked side of the narrow approach exactly.
				var across: float = point[1-axis]
				if absf(across+100.0+70.0*along/682.0) < 0.001:
					point[1-axis] -= shift*70.0/682.0
			point[axis] += direction*shift
