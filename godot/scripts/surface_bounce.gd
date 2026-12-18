extends RefCounted
## Diffuse transfer in rigid art space. Each viewer owns its own journal.
## The only rays are against immutable render triangles, never the physics world.
const LIMIT:=16
const CAPACITY:=32
const TINT:=[Vector3(0.69,0.76,0.35),Vector3(0.42,0.42,0.43),Vector3(0.64,0.44,0.28),Vector3(0.84,0.90,1.0)]
var quality:=0:
	set(value):
		if quality==value:return
		reset()
		quality=clampi(value,0,2)
		if not quality:
			cache.clear()
var cache:Dictionary={}
var surfaces:Dictionary={}
var builds:=0
var previous_rays:Dictionary={}
var current_rays:Dictionary={}
var _geometry:Array=[]
var _lights:Dictionary={}
var _forest:Dictionary={}
const CELL := 32.0
const SHADE_RADIUS := 8.0

func reset() -> void:
	clear()
	_geometry.clear()
	_lights.clear()
	previous_rays.clear()
	current_rays.clear()

# The range canopy is immutable after landscape construction. Bin each tree
# into all cells its eight-metre shading radius can reach. Tactical supplies
# a different, already culled tree list on each pass and never indexes it.
func index_forest(trees:Array[Vector3]) -> void:
	_forest.clear()
	for tree in trees:
		for x in range(floori((tree.x-SHADE_RADIUS)/CELL),floori((tree.x+SHADE_RADIUS)/CELL)+1):
			for z in range(floori((tree.z-SHADE_RADIUS)/CELL),floori((tree.z+SHADE_RADIUS)/CELL)+1):
				var key:=Vector2i(x,z)
				if not _forest.has(key):_forest[key]=[]
				_forest[key].append(tree)

func clear() -> void:
	for mat in surfaces:mat.set_shader_parameter("patch_count",0)
	surfaces.clear()

# After sampling we need only a yes/no segment test, never a nearest face,
# index or normal. Walk a flat hierarchy with one bound per small leaf and
# forward jumps for missed branches. Keep the engine's exact vertex grid.
class Occluder:
	const LEAF := 6 # Low three bits hold 1 to 7 triangles; negative jumps skip a subtree.
	var vertices := PackedVector3Array()
	var bounds: Array[AABB] = []
	var jumps := PackedInt32Array()

	func _init(faces:PackedVector3Array) -> void:
		vertices.resize(faces.size())
		for i in faces.size():
			vertices[i] = faces[i].snappedf(0.0001)
		_split(0, vertices.size())

	func _split(first:int, end:int) -> void:
		var box := AABB(vertices[first], Vector3.ZERO)
		for i in range(first + 1, end):
			box = box.expand(vertices[i])
		var node := bounds.size()
		bounds.append(box)
		jumps.append(0)
		if end - first <= LEAF * 3:
			jumps[node] = (first << 3) | ((end - first) / 3)
			return
		var axis := box.get_longest_axis_index()
		var pivot := box.get_center()[axis] * 3.0
		var cut := first
		for i in range(first, end, 3):
			if vertices[i][axis] + vertices[i+1][axis] + vertices[i+2][axis] >= pivot:
				continue
			if cut != i:
				for j in 3:
					var tmp := vertices[i+j]
					vertices[i+j] = vertices[cut+j]
					vertices[cut+j] = tmp
			cut += 3
		# Limit depth even for concentric, coplanar or degenerate faces.
		var margin := maxi(3, (end - first) / 8)
		if cut - first < margin or end - cut < margin:
			cut = first + ((end - first) / 6) * 3
		_split(first, cut)
		_split(cut, end)
		jumps[node] = -bounds.size()

	func blocked(a:Vector3,b:Vector3) -> bool:
		var node := 0
		var count := jumps.size()
		while node < count:
			var stop := jumps[node]
			if bounds[node].intersects_segment(a,b) == null:
				node = -stop if stop < 0 else node + 1
				continue
			if stop > 0:
				var start := stop >> 3
				for i in range(start, start + (stop & 7) * 3, 3):
					if Geometry3D.segment_intersects_triangle(a,b,vertices[i],vertices[i+1],vertices[i+2]) != null:
						return true
			node += 1
		return false

# Fixed directions, independent of viewing angle and frame rate. Start on the
# outside of the model and keep only the first hit. Each local patch stores
# its position, Gaussian support radius, normal and hemisphere accessibility.
static func bake(box:AABB,faces:PackedVector3Array) -> Dictionary:
	var tree:=TriangleMesh.new()
	var record:={"tree":null,"points":PackedVector4Array(),"faces":PackedVector4Array()}
	var centre:=box.get_center()
	var span:=box.size.length()
	if span<0.01 or not tree.create_from_faces(faces):return record
	for i in LIMIT:
		var a:=TAU*float(i%8)/8.0
		var axis:=Vector3(cos(a),sin(a),0.0)
		var target:=centre+Vector3.BACK*box.size.z*(-0.16 if i<8 else 0.12)
		if i>=8:
			target+=axis*box.size*0.24
			axis=Vector3.BACK if i%2 else Vector3.FORWARD
		var hit:=tree.intersect_segment(target+axis*span,target-axis*span)
		if hit.is_empty():continue
		var n:Vector3=hit.normal
		if n.dot(axis)<0:n=-n
		var p:Vector3=hit.position+n*span*0.001
		var side:=n.cross(Vector3.BACK if absf(n.z)<0.88 else Vector3.RIGHT).normalized()
		var open:=0.0
		for j in 6:
			var ray:Vector3=(n*0.58+side.rotated(n,j*TAU/6.0)).normalized()
			if tree.intersect_segment(p,p+ray*span*0.42).is_empty():open+=1.0/6.0
		record.points.append(Vector4(p.x,p.y,p.z,span*0.34))
		record.faces.append(Vector4(n.x,n.y,n.z,open))
	record.tree=Occluder.new(faces)
	record.count=record.points.size()
	record.points.resize(LIMIT)
	record.faces.resize(LIMIT)
	return record

# Production groups carry their immutable acceleration data through every
# pool reuse and quality switch. Only ad hoc meshes need the per-view fallback.
func _sample(mesh:Mesh) -> Dictionary:
	if mesh.has_meta(&"bounce_geometry"):
		return mesh.get_meta(&"bounce_geometry")
	builds+=1
	return bake(mesh.get_aabb(),mesh.get_faces())

func register(part:MeshInstance3D,pose:Transform3D,eye:Vector3) -> void:
	if not quality or not part.mesh or not part.material_override is ShaderMaterial:return
	var mat:ShaderMaterial=part.material_override
	if mat in surfaces:return # all range groups of an assembly use its primary fit
	var box:AABB=pose*part.mesh.get_aabb()
	if box.get_center().distance_squared_to(eye)>10000 or surfaces.size()>=CAPACITY:return
	var mesh:=part.mesh
	if not cache.has(mesh):
		if cache.size()>=CAPACITY:cache.erase(cache.keys()[0])
		cache[mesh]=_sample(mesh)
	var record:Dictionary=cache[mesh]
	if not record.get("count",0):return
	surfaces[mat]={"pose":pose,"inv":pose.affine_inverse(),"box":box,"data":record}
	mat.set_shader_parameter("patch_centres",record.points)
	mat.set_shader_parameter("patch_normals",record.faces)
	mat.set_shader_parameter("patch_count",mini(8 if quality==1 else LIMIT,record.count))
	mat.set_shader_parameter("patch_quality",quality)
	# Renderer uses x, depth, up for lights; both callers supply Y-up metres.
	var basis:=pose.basis.orthonormalized()
	mat.set_shader_parameter("patch_basis",Basis(Vector3.RIGHT,Vector3.BACK,Vector3.UP)*basis)

# Keep one lighting step, local to this viewer. A camera move or flame
# pulse alone does not change a segment. Moving blockers still run their
# own tests, and both endpoints must match exactly to reuse any result.
func _occluded(tree:Occluder,a:Vector3,b:Vector3) -> bool:
	if not current_rays.has(tree):current_rays[tree]={}
	var rays:Dictionary=current_rays[tree]
	if previous_rays.has(tree):
		var last:Dictionary=previous_rays[tree]
		if last.has(a):
			var hit:Vector4=last[a]
			if hit.x==b.x and hit.y==b.y and hit.z==b.z:
				rays[a]=hit
				return hit.w>0
	var blocked:=tree.blocked(a,b)
	rays[a]=Vector4(b.x,b.y,b.z,1.0 if blocked else 0.0)
	return blocked

func _blocked(receiver:Dictionary,p:Vector3,source:Vector3) -> bool:
	if _occluded(receiver.data.tree,p,receiver.inv*source):return true
	if quality==2:
		var world:Vector3=receiver.pose*p
		for mat in surfaces:
			var other:Dictionary=surfaces[mat]
			if is_same(other,receiver):continue
			if other.box.has_point(source):continue # emitter itself
			if other.box.intersects_segment(world,source)==null:continue
			if _occluded(other.data.tree,other.inv*world,other.inv*source):return true
	return false

# Interpolate on a stationary ground grid so the whole hull cannot change
# colour on one frame when the vehicle's centre crosses a road edge.
func _ground(field:Node3D,p:Vector3) -> Vector3:
	const STEP:=2.5
	var base:Vector3=((p/STEP-Vector3.ONE*0.5).floor()+Vector3.ONE*0.5)*STEP
	var f:Vector3=(p-base)/STEP
	var x:=Vector3.RIGHT*STEP
	var z:=Vector3.BACK*STEP
	var near_colour:Vector3=TINT[field.surface(base)]
	var far_colour:Vector3=TINT[field.surface(base+z)]
	return near_colour.lerp(TINT[field.surface(base+x)],f.x).lerp(
		far_colour.lerp(TINT[field.surface(base+x+z)],f.x),f.z)

func illuminate(field:Node3D) -> void:
	if not quality:return
	previous_rays=current_rays
	current_rays={}
	# Occlusion depends on every blocker, but not on camera position or
	# flame intensity. Keep just the previous ordered set, never a history.
	var geometry:=[quality]
	if not field.events.is_empty():
		for mat in surfaces:
			var item:Dictionary=surfaces[mat]
			geometry.append(item.data.tree)
			geometry.append(item.pose)
			geometry.append(item.box)
	if geometry!=_geometry:
		_lights.clear()
		_geometry=geometry
	var slot:=-1
	var t:float=field.time
	var phase:=fposmod(t,1500.0)
	var late:=smoothstep(540,810,phase)*(1-smoothstep(990,1290,phase))
	for mat in surfaces:
		slot+=1
		var row:Dictionary=surfaces[mat]
		var centre:Vector3=row.box.get_center()
		var dist:=centre.distance_to(field.eye)
		var weight:=1.0-smoothstep(45,95,dist)
		var canopy:=0.0
		var trees:Array=field.trees
		if not field.tactical and not _forest.is_empty():
			trees=_forest.get(Vector2i(floori(centre.x/CELL),floori(centre.z/CELL)),[])
		for tree:Vector3 in trees:
			var sq:=tree.distance_squared_to(centre)
			if sq<SHADE_RADIUS*SHADE_RADIUS:canopy=maxf(canopy,1-smoothstep(5,SHADE_RADIUS*SHADE_RADIUS,sq))
		var earth:=_ground(field,centre)
		earth=earth.lerp(Vector3(0.92,0.44,0.21),late*0.55)
		earth*=weight*(1.0-0.42*canopy)/(1+maxf(row.box.position.y,0)*0.085)
		mat.set_shader_parameter("return_tint",Vector4(earth.x,earth.y,earth.z,canopy*weight))
		var fire:=Vector3.ZERO
		var best:=0.0
		for event:Dictionary in field.events:
			var age:float=t-event.born
			var source:Vector3=event.p+Vector3.UP*1.9
			var strength:float=(1-smoothstep(185,300,age))*(1-smoothstep(3,20,source.distance_to(centre)))
			if strength<=best:continue
			best=strength
			fire=source
		var local:Vector3=row.inv*fire
		var pulse:=best*weight*(0.92+0.09*sin(t*9.7)+0.045*sin(t*19.8))
		mat.set_shader_parameter("return_fire",Vector4(local.x,local.y,local.z,pulse))
		if best<=0:continue
		if _lights.has(slot) and _lights[slot][0]==fire:
			mat.set_shader_parameter("patch_light",_lights[slot][1])
			continue
		var visible:=PackedFloat32Array()
		visible.resize(LIMIT)
		for i in mini(8 if quality==1 else LIMIT,row.data.count):
			var c:Vector4=row.data.points[i]
			var p:=Vector3(c.x,c.y,c.z)
			visible[i]=0.0 if _blocked(row,p,fire) else 1.0
		_lights[slot]=[fire,visible]
		mat.set_shader_parameter("patch_light",visible)
