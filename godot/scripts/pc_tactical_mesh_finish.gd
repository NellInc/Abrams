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

static func finish(model: Dictionary) -> void:
	var id := int(model.shape_index)
	if id in COURSES or id == 114:
		_panel_joints(model, id)
		return
	for triangle: Dictionary in model.triangles:
		var part: String = triangle.component
		if id in RINGS:
			if not part.begins_with("roadwheel_"): continue
			var ring: Vector3 = RINGS[id]
			for p: Array in triangle.vertices:
				var x := absf(p[0])
				if absf(x-ring.x)<0.001:
					p[0] -= signf(p[0])*ring.z
				elif absf(x-ring.y)<0.001:
					p[0] += signf(p[0])*minf(0.56,(ring.x-ring.y)*0.16)
		elif id in SHOULDERS:
			if part == "truck_canvas_cover":
				for p: Array in triangle.vertices:
					# Each bay has a raised bow and a lower, unsupported span.
					var sag := sin((p[1]+78.0)*PI/24.0)
					p[2] -= 1.05*sag*sag*smoothstep(30.0,44.0,p[2])*(1.0-smoothstep(21.0,32.25,absf(p[0])))
			elif part.ends_with("_tyre"):
				var ring: Vector3 = SHOULDERS[id]
				if part.ends_with("_inner_tyre"): ring = Vector3(20.55,25.875,0.41)
				for p: Array in triangle.vertices:
					if absf(absf(p[0])-ring.x)<0.002: p[0] += signf(p[0])*ring.z
					elif absf(absf(p[0])-ring.y)<0.002: p[0] -= signf(p[0])*ring.z
		elif id < 145 or id == 160:
			if part != "exposed_wheel_dish": continue
			# Buckle the exposed return, keeping the inboard seat and axle.
			for p: Array in triangle.vertices:
				var lip := smoothstep(39.9,40.8,absf(p[0]))
				p[0] -= signf(p[0])*lip*(0.26+0.21*sin(0.51*p[1]+0.68*p[2]))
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
					p[2] += scale*(0.24+0.74*roll)*smoothstep(0.0,scale*2.0,clearance)
		elif id in [161,162]:
			if part not in ["crew_jacket_sculpt","crew_sleeve_sculpt","crew_trousers_sculpt","crew_belt"]: continue
			for p: Array in triangle.vertices:
				var waist := smoothstep(-78.0,-73.0,p[2])*(1.0-smoothstep(-67.0,-56.0,p[2]))
				var fold := sin(p[2]*1.28+p[0]*0.36+0.21*p[1])
				p[1] += 0.32*fold*waist*sin(PI*(p[1]-model.bounds.min[1])/(model.bounds.max[1]-model.bounds.min[1]))
		elif id in [163,164] and part == "sculpted_fuselage":
			for p: Array in triangle.vertices:
				var belly := smoothstep(-39.0,-22.0,p[2])*(1.0-smoothstep(-16.0,9.0,p[2]))
				var cabin := smoothstep(-240.0,-95.0,p[1])*(1.0-smoothstep(110.0,245.0,p[1]))
				p[0] *= 1.0-0.065*belly*cabin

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
			var shift := -error*profile.z*(1.0-smoothstep(1.4,4.0,absf(error)))
			if id in [0,1]:
				# Follow the raked side of the narrow approach exactly.
				var across: float = point[1-axis]
				if absf(across+100.0+70.0*along/682.0) < 0.001:
					point[1-axis] -= shift*70.0/682.0
			point[axis] += direction*shift
