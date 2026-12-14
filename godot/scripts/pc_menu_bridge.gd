extends MeshInstance3D
## The non-playable START fly-through only. The source supplies every member
## centre line, foot and corner. Never shown or simulated in the SIM.
const Modern=preload("res://scripts/pc_modern_assets.gd")
const Commands=preload("res://scripts/pc_modern_source_commands.gd")
const Steel=preload("res://scripts/pc_menu_bridge.gdshader")
enum { WEB, FLANGE, PLATE, JOINT, RAIL, DECK, STONE, CAP, SEAT, PIN }
const X=Vector3.RIGHT
const Y=Vector3.UP
const Z=Vector3.BACK

var _finish:=ShaderMaterial.new()
var _shade:=ShaderMaterial.new()
var _source:=PackedVector3Array()
var _sites:=PackedVector3Array()
var _positions:=PackedVector3Array()
var _normals:=PackedVector3Array()
var _materials:=PackedVector2Array()
var _uv:=PackedVector2Array()
var _indices:=PackedInt32Array()

func _init() -> void:
	visible=false
	cast_shadow=SHADOW_CASTING_SETTING_OFF
	_finish.shader=Steel
	# A separate receiver keeps the opaque steel out of transparent sorting.
	_shade.shader=Shader.new()
	_shade.shader.code=Steel.code.replace("shader_type spatial;","shader_type spatial;\n#define MENU_RECEIVER")
	# The vertex shader applies the observed camera-space points.
	custom_aabb=AABB(Vector3.ONE*-2048.0,Vector3.ONE*4096.0)

func present(art:RefCounted,object:Dictionary,id:int,mask:Texture2D,
		road:Texture2D=null,eye:Vector3=Vector3.ZERO) -> bool:
	visible=false
	if object.get("shape_index")!=46 or object.get("source_anim_shape")!=19 or object.get("dynamic_instance")!=false:return false
	if id<=0 or mask==null or 46 not in art.models or object.has("sprite") or object.get("round_forms",[])!=[]:return false
	if object.get("static_path")!=1 or object.get("packed_shift")!=0:return false
	if object.get("matrix_mode")!=1 and object.get("matrix_mode")!=3:return false
	if not Commands._exact_int(object.get("root")):return false
	if not object.get("polygons") is Array or object.polygons.size()!=13:return false
	var model:Dictionary=art.models[46]
	var root_id:=int(object.get("root",-1))
	var commands:=Commands.ordered(object)
	if root_id not in model.roots or commands.size()!=13 or model.roots[root_id].size()!=13:return false
	var seen:={}
	var observed:={}
	var members:=PackedVector3Array()
	for cmd:Dictionary in commands:
		if cmd.kind!="polygon":return false
		var polygon:Dictionary=cmd.data
		if not Commands._exact_int(polygon.get("primitive")):return false
		var pid:=int(polygon.primitive)
		if pid in seen or pid not in model.roots[root_id] or pid not in model.faces:return false
		seen[pid]=true
		var face:Dictionary=model.faces[pid]
		if not polygon.get("camera_vertices") is Array or not polygon.get("colors") is Array or polygon.colors.size()!=2:return false
		var points:Array=polygon.camera_vertices
		if polygon.get("fill_mode")!=1 or points.size()!=face.source.size() or polygon.colors[0]!=0 or polygon.colors[1]!=2:return false
		if points.size()==2:
			if not face.has("line_colour"):return false
			members.append(Modern.vec(face.source[0]))
			members.append(Modern.vec(face.source[1]))
		elif points.size()!=4:return false
		for j in points.size():
			if not Modern.vector_ok(points[j]):return false
			var p:=Modern.vec(face.source[j])
			var q:=Modern.vec(points[j])
			if observed.get(p,q)!=q:return false
			observed[p]=q
	if members.size()!=24 or observed.size()!=12:return false
	# Reject a partial or unrelated pose before suppressing any original command.
	# Quantised source arithmetic can differ by up to a few raw units; the
	# actual positions below, including the shared corner writes, win exactly.
	var matrix:Variant=object.get("matrix")
	if not matrix is Array or matrix.size()!=9 or not Modern.vector_ok(object.get("view_origin")):return false
	for value in matrix:
		if not (value is int or value is float) or not is_finite(float(value)) or absf(float(value))>16384.0:return false
	var basis_in_view:=Basis(Modern.vec(matrix.slice(0,3))/16384.0,Modern.vec(matrix.slice(3,6))/16384.0,Modern.vec(matrix.slice(6))/16384.0)
	if absf(basis_in_view.determinant()-1.0)>0.003:return false
	var origin:=Modern.vec(object.view_origin)
	for p:Vector3 in observed:
		if (origin+basis_in_view*p-observed[p]).length_squared()>12.0:return false
	if members!=_source:
		var sorted:=observed.keys()
		sorted.sort_custom(func(a:Vector3,b:Vector3):return a.x<b.x if a.x!=b.x else (a.z<b.z if a.z!=b.z else a.y<b.y))
		var sites:=PackedVector3Array(sorted)
		var w:float=sites[6].x
		var l:float=sites[3].y
		var inner:float=sites[2].y
		var h:float=sites[5].z
		var roof:float=sites[5].y
		if w<100.0 or h<100.0 or inner<=0.0 or inner>=roof or roof>=l:return false
		for i in 12:
			var y:float=[-l,-inner,inner,l,-roof,roof][i%6]
			if sites[i]!=Vector3(-w if i<6 else w,y,h if i%6>=4 else 0.0):return false
		_sites=sites
		_source=members
		_build(w,l,inner,h,roof)
	var anchors:=PackedVector3Array()
	for point in _sites:
		if point not in observed:return false
		anchors.append(observed[point])
	for material in [_finish,_shade]:
		material.set_shader_parameter("anchors",anchors)
		material.set_shader_parameter("owner_id",float(id))
		material.set_shader_parameter("ownership",mask)
	# Carry the approach's aggregate over the deck in the same world axes.
	# Source deltas are exact even when projected corners round differently.
	var paved:=road!=null and Modern.vector_ok(object.get("world_delta"))
	_finish.set_shader_parameter("paved",paved)
	_finish.set_shader_parameter("road_detail",road if paved else null)
	if paved:
		var d:=Modern.vec(object.world_delta)
		_finish.set_shader_parameter("site",Vector2(eye.x+d.x,eye.y-d.y))
	visible=true
	return true

# Section extrusions. The last two vertex attributes carry face material,
# exposure, the distance across the section and distance along the member.
func _quad(a:Vector3,b:Vector3,c:Vector3,d:Vector3,kind:int,gain:float=1.0) -> void:
	var i:=_positions.size()
	var n:=(b-a).cross(d-a).normalized()
	_positions.append_array(PackedVector3Array([a,b,c,d]))
	for j in 4:
		_normals.append(n)
		_materials.append(Vector2(kind,gain))
	_uv.append_array(PackedVector2Array([Vector2(-1,0),Vector2(1,0),Vector2(1,1),Vector2(-1,1)]))
	_indices.append_array(PackedInt32Array([i,i+2,i+1,i,i+3,i+2]))

func _extrude(ring:PackedVector3Array,half:Vector3,kind:int,gain:float=1.0) -> void:
	for j in ring.size():
		var a:=ring[j]
		var b:=ring[(j+1)%ring.size()]
		_quad(a-half,b-half,b+half,a+half,kind,gain)
	for sign_z:float in [-1.0,1.0]:
		var i:=_positions.size()
		var offset:=half*sign_z
		for j in ring.size():
			_positions.append(ring[j if sign_z>0 else ring.size()-1-j]+offset)
			_normals.append(offset.normalized())
			_materials.append(Vector2(kind,gain))
			_uv.append(Vector2(0.0,0.5))
			if j>=2:_indices.append_array(PackedInt32Array([i,i+j,i+j-1]))

func _box(c:Vector3,x:Vector3,y:Vector3,z:Vector3,kind:int,gain:float=1.0,bevel:float=0.0) -> void:
	if bevel<=0.0:
		_extrude(PackedVector3Array([c-x-y,c+x-y,c+x+y,c-x+y]),z,kind,gain)
	else:
		var dx:=x.normalized()*bevel
		var dy:=y.normalized()*bevel
		_extrude(PackedVector3Array([c-x-y+dx,c+x-y-dx,c+x-y+dy,c+x+y-dy,c+x+y-dx,c-x+y+dx,c-x+y-dy,c-x-y+dy]),z,kind,gain)

func _block(c:Vector3,half:Vector3,kind:int,gain:float=1.0,bevel:float=0.0) -> void:
	_box(c,X*half.x,Y*half.y,Z*half.z,kind,gain,bevel)

func _girder(a:Vector3,b:Vector3,side:Vector3,width:float,depth:float) -> void:
	var middle:=(a+b)*0.5
	var axis:=(b-a)*0.5
	var edge:=axis.normalized().cross(side)
	var flange:=depth*0.135
	_box(middle,side*width*0.16,edge*(depth*0.5-flange*0.87),axis,WEB)
	for s in [-1.0,1.0]:
		var face:Vector3=middle+edge*(s*(depth-flange)*0.5)
		_box(face,side*width*0.5,edge*flange*0.5,axis,FLANGE,1.0,flange*0.21)
		if depth>30.0 and absf(axis.z)>10.0:
			# Long cover straps and a lapped splice on the sloping end posts.
			var strap:Vector3=face+edge*(s*flange*0.58)
			_box(strap,side*width*0.32,edge*1.1,axis*0.98,JOINT,0.86,0.35)
			_box(strap-axis*0.09+edge*s*1.7,side*width*0.49,edge*1.3,axis*0.066,PLATE,1.0)
			for j:float in [-1.0,1.0]:
				for k:float in [-1.0,1.0]:
					_pin(strap+side*j*9.0+edge*s*3.35+axis*(-0.09+k*0.036),edge*s,2.1)

func _pin(center:Vector3,axis:Vector3,size:float) -> void:
	var u:=Y if axis.x!=0 else X
	var v:=axis.cross(u)
	var ring:=PackedVector3Array()
	for i in 6:
		var t:=float(i)*PI/3.0
		ring.append(center+(u*cos(t)+v*sin(t))*size)
	_extrude(ring,axis*(size*0.46),PIN)

func _cheek(center:Vector3,across:Vector3,normal:Vector3,outline:Array,holes:Array) -> void:
	# Clipped-corner gusset, cut to the local intersection, with projecting pins.
	var ring:=PackedVector3Array()
	for p:Vector2 in outline:ring.append(center+p.x*across+p.y*Z)
	if across.cross(Z).dot(normal)<0.0:ring.reverse()
	_extrude(ring,normal*1.65,PLATE)
	for p:Vector2 in holes:_pin(center+p.x*across+p.y*Z+normal*2.25,normal,2.5)

func _build(w:float,l:float,inner:float,h:float,roof:float) -> void:
	var casts:=PackedVector4Array()
	var widths:=PackedFloat32Array()
	for i in range(0,_source.size(),2):
		var a:=_source[i]
		var b:=_source[i+1]
		var top:=a.z==b.z
		if b.z<a.z:
			var tmp:=a;a=b;b=tmp
		var portal:=not top and absf(a.y)==l
		var side:=Y if a.x!=b.x else X
		var depth:=38.0 if top else (34.0 if portal else 19.0)
		var offset:=0.0 if top or portal else signf(a.y)*8.0
		# Seat the cut ends inside the shoes. On the diagonal even half the
		# section depth below a source foot could overlay the road or river.
		var start:=a if top else a.lerp(b,0.10 if portal else 0.028)
		_girder(start+side*offset,b+side*offset,side,31.0 if top or portal else 15.0,depth)
		# Static afternoon shadow in bridge space. No screen-space lookup.
		var p:=Vector2(a.x,a.y)+Vector2(0.58,0.34)*a.z/0.74
		var q:=Vector2(b.x,b.y)+Vector2(0.58,0.34)*b.z/0.74
		casts.append(Vector4(p.x,p.y,q.x,q.y))
		widths.append(depth*0.55)
		if top:
			var web:=(b-a).normalized().cross(side)
			for ratio in [0.28,0.72]:
				_box(a.lerp(b,ratio),side*14.4,web*14.5,(b-a).normalized()*1.9,PLATE,0.91)
	for material in [_finish,_shade]:
		material.set_shader_parameter("casts",casts)
		material.set_shader_parameter("widths",widths)
		material.set_shader_parameter("section",Vector4(w,l,inner,h))
		material.set_shader_parameter("roof",roof)
	# The source road, river and both landings share grade. Terrain is a
	# painter underlay, so a buried box end would draw OVER the approach.
	# Join the four observed deck corners directly; only kerbs rise above it.
	_quad(-X*w-Y*l,X*w-Y*l,X*w+Y*l,-X*w+Y*l,DECK)
	for s:float in [-1.0,1.0]:
		var bank:=X*s*w
		_girder(bank-Y*l+Z*7.5,bank+Y*l+Z*7.5,X,34,15)
		_block(bank-X*s*22+Z*6.5,Vector3(20,l,6.5),CAP,0.91,2.0)
		# Handrail, galvanised rubbing rail and stanchions. Posts return to
		# individual cast shoes rather than terminating in the thin parapet.
		var rail:=bank-X*s*23
		var length:=l-49.0
		for i in 11:
			var post:=rail+Y*lerpf(-length,length,float(i)/10.0)
			_block(post+Z*15,Vector3(7,7,3),SEAT)
			_block(post+Z*39,Vector3(3.3,3.3,23.0),FLANGE,1.0,0.85)
		_box(rail+Z*62,X*4.6,Z*3.1,-Y*length,RAIL,1.0,1.6)
		_box(rail-X*s*4.0+Z*36,X*1.6,Z*6.0,-Y*length,RAIL,0.86)
		for z in [30.0,42.0]:
			_box(rail-X*s*5.0+Z*z,X*2.2,Z*1.25,-Y*length,RAIL,1.1)
		var knot:=bank+Z*(h*inner/(inner+roof))
		_cheek(knot+X*s*16.0,Y,X*s,
			[Vector2(-22,-8),Vector2(-9,-19),Vector2(9,-19),Vector2(22,-8),Vector2(22,8),Vector2(9,19),Vector2(-9,19),Vector2(-22,8)],
			[Vector2(-13,-7),Vector2(-13,7),Vector2(13,7),Vector2(13,-7)])
		for end:float in [-1.0,1.0]:
			var joint:=bank+Y*end*roof+Z*h
			_cheek(joint+X*s*16.7,Y*end,X*s,
				[Vector2(-63,-18),Vector2(-22,-44),Vector2(27,-53),Vector2(51,-29),Vector2(7,19),Vector2(-63,19)],
				[Vector2(-50,10),Vector2(-50,-9),Vector2(-31,10),Vector2(-31,-9),Vector2(0,9),Vector2(31,-24),Vector2(20,-36),Vector2(0,-25),Vector2(-15,-30)])
			_cheek(joint+Y*end*16.7,X*s,Y*end,
				[Vector2(-68,-17),Vector2(-25,-42),Vector2(15,-35),Vector2(15,18),Vector2(-68,18)],
				[Vector2(-55,9),Vector2(-55,-8),Vector2(-34,-8),Vector2(-34,9),Vector2(-9,8),Vector2(-9,-24)])
			var tie:=bank+Y*end*inner
			_block(tie+Z*8,Vector3(21,32,7),SEAT)
			_cheek(tie+X*s*17.0,Y*end,X*s,
				[Vector2(-56,1),Vector2(23,1),Vector2(23,13),Vector2(-29,41),Vector2(-56,26)],
				[Vector2(-44,10),Vector2(10,10),Vector2(-28,28),Vector2(-9,16)])
			_abutment(bank+Y*end*l,end)
	var assembled:=ArrayMesh.new()
	_upload(assembled,_finish)
	# Only the immediate verges and water can receive the span's shadow.
	var x:=X*(w+h+56.0)
	var y:=Y*(l+196.0)
	_quad(-x-y,x-y,x+y,-x+y,DECK)
	_upload(assembled,_shade)
	mesh=assembled

func _upload(assembled:ArrayMesh,material:ShaderMaterial) -> void:
	var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=_positions;arrays[Mesh.ARRAY_NORMAL]=_normals
	arrays[Mesh.ARRAY_TEX_UV]=_materials;arrays[Mesh.ARRAY_TEX_UV2]=_uv
	arrays[Mesh.ARRAY_INDEX]=_indices
	assembled.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	assembled.surface_set_material(assembled.get_surface_count()-1,material)
	_positions.clear();_normals.clear();_materials.clear();_uv.clear();_indices.clear()

func _abutment(foot:Vector3,end:float) -> void:
	# Stagger the masonry joints in the end blocks and return a short wing
	# along the bank. Meet the sloped steel at a recessed bearing plate.
	var along:=Y*end
	_block(foot+along*7+Z*2.0,Vector3(43,70,2),STONE,0.95,4.0)
	_block(foot+along*2+Z*16,Vector3(36,57,12),STONE,0.65,2.0)
	for i in 3:
		var seam:=-14.0 if i%2==0 else 21.0
		var p:=foot+Z*(8.0+8.0*i)
		_block(p+along*((seam-58.0)*0.5),Vector3(38,(seam+57.0)*0.5,4),STONE,1.0-i*0.042,2.0)
		_block(p+along*((seam+62.0)*0.5),Vector3(38,(61.0-seam)*0.5,4),STONE,0.90+i*0.045,2.0)
	_block(foot+along*2+Z*32,Vector3(42,64,4),CAP,1.0,4.0)
	_block(foot-along*34+Z*39,Vector3(24,24,3),SEAT)
	_block(foot-along*40+Z*45,Vector3(19,19,4),JOINT)
	_block(foot+along*94+Z*7.5,Vector3(29,32,7.5),STONE,0.91,3.0)
	_block(foot+along*96+Z*18,Vector3(32,34,3.2),CAP,0.95,3.0)
