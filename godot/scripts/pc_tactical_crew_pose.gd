extends RefCounted
## Optional source-bounded firing setup. Registry and normalized head stay intact.
const Modern=preload("res://scripts/pc_modern_assets.gd")

static func validate(value:Variant,source:Dictionary,head:Variant) -> bool:
	var raw_shape:Variant=source.get("shape_index")
	if not Modern._nonneg_int_ok(raw_shape) or int(raw_shape) not in [161,162] or not head is Dictionary or not value is Dictionary:return false
	if value.size()!=4 or value.get("schema")!=1 or value.get("kind")!="ground-atgm-v1":return false
	var bounds:Variant=source.get("source_bounds")
	if not bounds is Dictionary:return false
	var columns:Variant=value.get("head_basis")
	if not columns is Array or columns.size()!=3 or not Modern.vector_ok(value.get("head_origin")):return false
	for column in columns:
		if not Modern.vector_ok(column):return false
	var basis:=Basis(Modern.vec(columns[0]),Modern.vec(columns[1]),Modern.vec(columns[2]))
	var lengths:=Vector3(basis.x.length(),basis.y.length(),basis.z.length())
	if lengths[lengths.min_axis_index()]<0.00001 or lengths[lengths.max_axis_index()]>4.0:return false
	if lengths[lengths.max_axis_index()]/lengths[lengths.min_axis_index()]>1.00001 or basis.determinant()<=0:return false
	if absf(basis.x.dot(basis.y))>lengths.x*lengths.y*0.00001 or absf(basis.x.dot(basis.z))>lengths.x*lengths.z*0.00001 or absf(basis.y.dot(basis.z))>lengths.y*lengths.z*0.00001:return false
	var triangles:Variant=head.get("triangles")
	if not triangles is Array or triangles.is_empty():return false
	var origin:=Modern.vec(value.head_origin)
	var scale:=Vector3(18,18,15)
	var source_bounds:Dictionary=bounds
	for raw_triangle in triangles:
		if not raw_triangle is Dictionary:return false
		var triangle:Dictionary=raw_triangle
		var vertices:Variant=triangle.get("vertices")
		if not vertices is Array or vertices.size()!=3:return false
		for point in vertices:
			if not Modern.vector_ok(point):return false
			if not bounded(basis*(Modern.vec(point)*scale)+origin,source_bounds):return false
	return true

static func bounded(point:Vector3,bounds:Dictionary) -> bool:
	if not point.is_finite():return false
	var lo:Variant=bounds.get("min")
	var hi:Variant=bounds.get("max")
	if not Modern.vector_ok(lo) or not Modern.vector_ok(hi):return false
	for axis in 3:
		if point[axis]<float(lo[axis])-0.00001 or point[axis]>float(hi[axis])+0.00001:return false
	return true

static func head_point(pose:Dictionary,normalized:Array) -> Vector3:
	return Basis(Modern.vec(pose.head_basis[0]),Modern.vec(pose.head_basis[1]),Modern.vec(pose.head_basis[2]))*(Modern.vec(normalized)*Vector3(18,18,15))+Modern.vec(pose.head_origin)

# Fit the two kneeling firing poses at mesh creation, before the renderer and
# ownership pass share their vertex stream. Leave the original flat fallback alone.
const REPLACE = ["crew_jacket_sculpt", "crew_sleeve_sculpt", "crew_tunic_collar", "crew_harness_strap"]
const CLOTH = "crew_cloth"
const FOLD = "crew_cloth_shadow"
const STRAP = "crew_webbing_edge"
const HAIR = "crew_boot"
var panels: Dictionary = {}
var samples: Dictionary = {}

static func fit_head(p: Vector3, component: String) -> Vector3:
	var weight := clampf((-p.x-7.8)/4, 0, 1) * exp(-pow((p.z+52)/3.3, 2))
	p.x -= 1.15*weight
	p.y += (p.y-6)*weight*.32
	# Keep the crown underneath the lowered rear of the steel helmet.
	if component == "crew_head_skin_surface" and p.z > -46:
		p.z -= .32 * (p.z + 46)
	if component.begins_with("crew_head_helmet"):
		p.z -= .12 + 1.25*clampf((-p.x-6)/7, 0, 1)
		p.x = -8.2 + (p.x+8.2)*1.09
	return p

func _strip(rows: Array, material: String, closed := true) -> void:
	var points := PackedVector3Array()
	for i in range(1, rows.size()):
		var a: PackedVector3Array = rows[i-1]
		var b: PackedVector3Array = rows[i]
		for j in range(0 if closed else 1, a.size()):
			points.append_array(PackedVector3Array([a[j-1],a[j],b[j],a[j-1],b[j],b[j-1]]))
	panels[material].append_array(points)

# Ring centres, radii and forward drop in the source model's raw Z-up frame.
func _loft(rings: Array, material: String, count := 12) -> void:
	var rows := []
	for r: Array in rings:
		var row := PackedVector3Array()
		for i in count:
			var t := TAU*i/count
			row.append(Vector3(r[0]+r[3]*cos(t), r[1]+r[4]*sin(t), r[2]-r[5]*cos(t)))
		rows.append(row)
	_strip(rows, material)

func _sleeve(side: int, sagger: bool) -> void:
	var near_arm := side < 0
	var y := 2.9 if near_arm else 14.7
	# Sagger controls sit down by the knee. Spigot grips flank the raised housing.
	var elbow := Vector3(-9.6, 2.3 if near_arm else 15.8, -66.3)
	var wrist := Vector3(1.15, 3.95 if near_arm else 17.75, -58.65)
	if sagger:
		elbow = Vector3(-8,1.9,-67.6) if near_arm else Vector3(-7.8,15.6,-67.4)
		wrist = Vector3(7.8,2.75,-73) if near_arm else Vector3(4.4,9.45,-74)
	var shoulder := Vector3(-13.4,y,-56)
	var centres := PackedVector3Array([
		shoulder+Vector3(-.5,0,3.6), shoulder+Vector3(-.4,0,2.7), shoulder,
		shoulder.lerp(elbow,.48), shoulder.lerp(elbow,.78), elbow,
		elbow.lerp(wrist,.18), elbow.lerp(wrist,.4), elbow.lerp(wrist,.77),
		elbow.lerp(wrist,.85), wrist])
	var radii := [0.2,2.65,3.8,3.35,3.0,2.85,3.05,3.15,2.5,2.6,1.85]
	var rows := []
	for i in centres.size():
		var axis := (centres[mini(i+1,centres.size()-1)]-centres[maxi(0,i-1)]).normalized()
		var u := axis.cross(Vector3.UP).normalized()
		var v := axis.cross(u)
		var row := PackedVector3Array()
		for j in 10:
			var t := TAU*j/10
			var offset: Vector3 = (u*cos(t)+v*sin(t))*radii[i]
			# Cloth is compressed laterally between torso and gear.
			offset.y *= .86
			row.append(centres[i]+offset)
		rows.append(row)
	_strip(rows, CLOTH)
	var strap := []
	for p: Vector2 in [Vector2(-24,-61),Vector2(-21.5,-57.4),Vector2(-19,-54),
			Vector2(-17,-52),Vector2(-14,-51.35),Vector2(-11.5,-51.85),
			Vector2(-9.4,-53.25),Vector2(-8.1,-56),Vector2(-9.6,-59.5),Vector2(-13.5,-64)]:
		strap.append(PackedVector3Array([Vector3(p.x,7.6+side*4.45,p.y+.26),Vector3(p.x,7.6+side*6.45,p.y-.26)]))
	_strip(strap, STRAP, false)

# Centres of exposed fabric on the scene atlas, in texels. The largest UV
# islands include hidden faces with baked zero ambient light. Match the source
# triangle before reusing its map so an atlas repack falls back cleanly.
const SWATCHES = {
	161: {CLOTH: Vector2(2534,3380), FOLD: Vector2(2724,3419), STRAP: Vector2(2481,3275), HAIR: Vector2(2132,3819)},
	162: {CLOTH: Vector2(3277,3714), FOLD: Vector2(3750,3845), STRAP: Vector2(3647,3410), HAIR: Vector2(3616,3767)}
}

func tailor(model: Dictionary) -> bool:
	samples.clear()
	panels.clear()
	if int(model.shape_index) not in [161,162] or not model.get("source_bounds") is Dictionary: return false
	# These garments are cut for the published kneeling pose only.
	var pose: Dictionary = model.presentation_pose
	if not Modern.vec(pose.head_origin).is_equal_approx(Vector3(-3.427887,6,-48.042329)): return false
	var basis := Basis(Modern.vec(pose.head_basis[0]),Modern.vec(pose.head_basis[1]),Modern.vec(pose.head_basis[2]))
	if not basis.is_equal_approx(Basis(Vector3(0,.6,0),Vector3(-.579555496,0,.155291427),Vector3(.155291427,0,.579555496))): return false
	for tri: Dictionary in model.command_head.triangles:
		for vertex: Array in tri.vertices:
			if not bounded(fit_head(head_point(pose,vertex),str(tri.get("component",""))),model.source_bounds): return false
	var swatches: Dictionary = SWATCHES[int(model.shape_index)]
	var removed := 0
	for material: String in swatches:
		panels[material] = PackedVector3Array()
	for tri: Dictionary in model.triangles:
		if tri.get("component") in REPLACE: removed += 1
		var mat := str(tri.get("material",""))
		if not swatches.has(mat): continue
		var uv := PackedVector2Array()
		for pair: Array in tri.uvs: uv.append(Vector2(pair[0],pair[1]))
		var centre := (uv[0]+uv[1]+uv[2])/3
		if (centre*4096).floor() != swatches[mat]: continue
		for i in 3: uv[i] = centre.lerp(uv[i],.3)
		samples[mat] = uv
	if samples.size()!=panels.size() or removed==0: return false
	_loft([[-22,8.4,-72,5.7,8,0],[-21.7,8.5,-70.9,6,8.2,0],[-21,8.5,-70,5.9,8,0],
		[-20.5,8.5,-69.6,6.3,8.4,.15],[-19.8,8.5,-68.4,5.9,8,.3],[-18,8.4,-64,6.7,8.1,1],
		[-16.6,8.2,-61,7.3,8.7,1.5],[-15.4,8,-58,7.5,9,1.8],[-14.4,7.7,-55.8,7.35,8.65,1.9],
		[-13.8,7.4,-54.4,6.9,8.3,1.6],[-13.1,7,-53.4,5.95,7.5,1.55],
		[-12.7,6.6,-52.5,4.8,5.8,1.4],[-12,6.3,-52.4,2,2,.6]], CLOTH, 16)
	_loft([[-12.8,6.6,-53.6,5.25,5.1,1.65],[-12.45,6.4,-52.5,5.1,4.9,1.55],
		[-12,6.3,-51.6,4.5,4.35,1.48],[-11.9,6.3,-51.3,4.3,4.1,1.5],
		[-11.9,6.3,-51.3,3.6,3.4,1.5],[-11.8,6.3,-53,3.25,3.35,.8]], FOLD)
	for side in [-1,1]: _sleeve(side, int(model.shape_index)==161)
	var hair := []
	for r: Array in [[-45.6,3.7,3.7,1.24],[-46.7,4.75,4.6,1.36],[-47.7,4.85,4.65,1.28],
			[-49,4.95,4.45,1.69],[-50,4.55,3.9,2.04]]:
		var row := PackedVector3Array()
		for i in 13:
			var t := lerpf(r[3],TAU-r[3],i/12.0)
			row.append(Vector3(-8.42+r[1]*cos(t),6+r[2]*sin(t),r[0]-.18*cos(t)))
		hair.append(row)
	_strip(hair, HAIR, false)
	var remaining: int = 3 * (8192 - model.triangles.size() - model.command_head.triangles.size() + removed)
	for panel: PackedVector3Array in panels.values():
		remaining -= panel.size()
		for p in panel:
			if not bounded(p,model.source_bounds): return false
	return remaining >= 0
