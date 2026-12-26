extends Node3D
## Persistent source-group meshes with face fallback, fitted to this paired pass.
const Modern=preload("res://scripts/pc_modern_assets.gd")
const VehicleShader=preload("res://scripts/pc_tactical_vehicles.gdshader")
const Commands=preload("res://scripts/pc_modern_source_commands.gd")
var instances:Array[MeshInstance3D]=[]
var active_count:=0
var tripo_instances:Array[MeshInstance3D]=[]
var tripo_active:=0
var _tripo_anim:Array[Dictionary]=[]
var _tripo_rotor_seconds:=0.0
var visible_tosses:Array[Node3D]=[]
var covered:Dictionary={}
var group_count:=0
var head_count:=0
var _flat_shader:Shader
var _deck_shader:Shader
var flat_admitted:Dictionary={}
var pose_admitted:Dictionary={}
var _cow_submissions:Array[Dictionary]=[]
var _cow_generation:=0
var pasture_seconds:=0.0
const HindCrew = preload("res://scripts/hind_crew.gd")
var cabins: Dictionary = {}

func advance_pasture(delta: float) -> bool:
	if not _cow_submissions.is_empty() and is_finite(delta) and delta>0.0:
		pasture_seconds=fposmod(pasture_seconds+minf(delta,0.1),16.0)
		for row: Dictionary in _cow_submissions:
			row.node.material_override.set_shader_parameter("pasture_seconds",pasture_seconds)
		return true
	return false

func advance_crew(delta: float) -> bool:
	var changed := false
	if is_finite(delta) and delta>0.0 and not _tripo_anim.is_empty():
		_tripo_rotor_seconds=fposmod(_tripo_rotor_seconds+minf(delta,0.1),3600.0)
	if not cabins.is_empty():
		for key in cabins.keys():
			var crew: HindCrew = cabins[key]
			if crew.materials.is_empty() and not _tripo_anim.any(func(a):return a.get("crew")==crew):
				cabins.erase(key)
				continue
			crew.advance(delta)
			changed = true
	for anim:Dictionary in _tripo_anim:
		var part_name:String=str(anim.name)
		var rest:Transform3D=anim.rest
		var rot:=Basis.IDENTITY
		if part_name=="main_rotor":
			rot=Basis(Vector3.UP,_tripo_rotor_seconds*8.5)
		elif part_name=="tail_rotor":
			rot=Basis(Vector3.RIGHT,_tripo_rotor_seconds*26.0)
		elif part_name=="copilot_head" or part_name=="passenger_head":
			var crew:HindCrew=anim.get("crew")
			if crew!=null:
				rot=Basis.from_euler(Vector3(-crew.gaze.y,crew.gaze.x,0.0),EULER_ORDER_YXZ)
		elif part_name=="gunner_head":
			var phase:=fposmod(_tripo_rotor_seconds,24.0)*0.261799388
			var s3:=sin(phase*3.0-0.8)
			var t3:=clampf((s3-0.38)/0.57,0.0,1.0)
			var glance:=t3*t3*(3.0-2.0*t3)
			var s4:=sin(phase*4.0+0.2)
			var t4:=clampf((s4-0.6)/0.4,0.0,1.0)
			var nod:=t4*t4*(3.0-2.0*t4)
			rot=Basis.from_euler(Vector3(0.04+0.11*nod,0.14-0.26*glance+0.025*sin(phase*5.0),0.0),EULER_ORDER_YXZ)
		var xf:=Transform3D(rest.basis*rot,rest.origin)
		for mat:ShaderMaterial in anim.materials:
			mat.set_shader_parameter("node_basis",xf.basis)
			mat.set_shader_parameter("node_origin",xf.origin)
		changed=true
	return changed

func clear() -> void:
	# Rebuilds can swap the rotor mesh and reorder the material pool.
	for crew: HindCrew in cabins.values(): crew.materials.clear()
	_tripo_anim.clear()
	_cow_generation+=1;_cow_submissions.clear()
	for child in visible_tosses:
		if is_instance_valid(child):child.hide()
	visible_tosses.clear()
	for instance in instances:instance.visible=false
	active_count=0
	for ti in tripo_instances:ti.visible=false
	tripo_active=0
	group_count=0
	head_count=0
	covered.clear()
	flat_admitted.clear()
	pose_admitted.clear()

static func rigid_group_fit(model:Dictionary,group:Dictionary,object:Dictionary,frame:Dictionary) -> Dictionary:
	var focal_value:Variant=frame.get("focal_pixels")
	var near_value:Variant=frame.get("near_raw")
	if not (focal_value is int or focal_value is float) or not (near_value is int or near_value is float):return {}
	var focal_pixels:float=float(focal_value)
	var near_y:float=float(near_value)
	if not (is_finite(focal_pixels) and focal_pixels>0.0 and is_finite(near_y) and near_y>0.0):return {}
	var observed:Dictionary={}
	for polygon:Dictionary in object.get("polygons",[]):
		var primitive:=int(polygon.get("primitive",-1))
		if primitive in group.primitives and int(polygon.get("fill_mode",0))==1 and polygon.get("camera_vertices",[]).size()>=3:observed[primitive]=polygon
	# Source-area order is fixed, independent of camera angle or queue ordering.
	for candidate:Dictionary in group.candidates:
		if candidate.primitive not in observed:continue
		var face:Dictionary=model.faces[candidate.primitive]
		var fit:Dictionary=Modern.anchor_frame(face.source,observed[candidate.primitive].camera_vertices,frame)
		if fit.is_empty() or fit.get("piecewise",false):continue
		var transform:=Basis(fit.cu,fit.cv,fit.cn)*Basis(fit.u,fit.v,fit.n).inverse()
		var lengths:=Vector3(transform.x.length(),transform.y.length(),transform.z.length())
		# Three points alone admit shear. A group requires a near-rigid uniform
		# scale as well as agreement with every observed source vertex.
		if not lengths.is_finite() or lengths[lengths.min_axis_index()]<.00001:continue
		if lengths[lengths.max_axis_index()]/lengths[lengths.min_axis_index()]>1.02:continue
		if absf(transform.x.dot(transform.y))/(lengths.x*lengths.y)>.02 or absf(transform.x.dot(transform.z))/(lengths.x*lengths.z)>.02 or absf(transform.y.dot(transform.z))/(lengths.y*lengths.z)>.02:continue
		var valid:=true;var error:=0.0
		for primitive in observed:
			var source:Array=model.faces[primitive].source;var camera:Array=observed[primitive].camera_vertices
			if source.size()!=camera.size():valid=false;break
			for i in source.size():
				if not Modern.vector_ok(camera[i]):valid=false;break
				var actual:=Modern.vec(camera[i]);var predicted:=Modern.transform_point(Modern.vec(source[i]),fit)
				var raw_error:=actual.distance_to(predicted)
				var pixel_error:=raw_error*focal_pixels/near_y
				if actual.y>=near_y and predicted.y>=near_y:pixel_error=Modern.Geometry.project(camera[i],frame).distance_to(Modern.Geometry.project([predicted.x,predicted.y,predicted.z],frame))
				if not is_finite(raw_error) or not is_finite(pixel_error) or raw_error>2.0001 or pixel_error>Modern.ANCHOR_TOLERANCE:valid=false;break
				error=maxf(error,pixel_error)
			if not valid:break
		if valid:
			return {"basis":transform,"origin":fit.camera-transform*fit.origin,"error":error,"primitive":candidate.primitive}
	return {}

static func _exact_int(value:Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value))

# Admission precedes ownership construction, so one failure keeps the complete
# incumbent command stream and silhouette. No partial body/head substitution.
func admit_poses(assets:RefCounted,data:Dictionary) -> Dictionary:
	pose_admitted.clear()
	if not assets.ready or not data.get("camera") is Dictionary or not data.get("objects") is Array:return pose_admitted
	var near_val:Variant=data.camera.get("near_raw")
	if not (near_val is int or near_val is float) or not is_finite(float(near_val)) or float(near_val)<=0.0:return pose_admitted
	var near_y:float=float(near_val)
	for index in data.objects.size():
		var raw_object:Variant=data.objects[index]
		if not raw_object is Dictionary:continue
		var object:Dictionary=raw_object
		var shape_val:Variant=object.get("shape_index")
		if not _exact_int(shape_val):continue
		var shape:int=int(shape_val)
		if shape not in assets.gpu_poses:continue
		var fit:=pose_fit(assets,object,data.camera)
		if fit.is_empty():continue
		var basis: Basis = fit.basis
		var origin: Vector3 = fit.origin
		var positions:PackedVector3Array=assets.gpu_poses[shape].positions
		var packed := PackedVector3Array()
		var n_verts := positions.size()
		for start in range(0,n_verts,3):
			var a: Vector3 = basis * positions[start] + origin
			var b: Vector3 = basis * positions[start + 1] + origin
			var c: Vector3 = basis * positions[start + 2] + origin
			var a_in := a.y >= near_y
			var b_in := b.y >= near_y
			var c_in := c.y >= near_y
			if a_in and b_in and c_in:
				packed.append(a); packed.append(b); packed.append(c)
			elif a_in or b_in or c_in:
				var inside_count := (1 if a_in else 0) + (1 if b_in else 0) + (1 if c_in else 0)
				if inside_count == 1:
					var v0 := a if a_in else (b if b_in else c)
					var v1 := b if a_in else (c if b_in else a)
					var v2 := c if a_in else (a if b_in else b)
					var p1 := v0.lerp(v1, (near_y - v0.y) / (v1.y - v0.y))
					var p2 := v0.lerp(v2, (near_y - v0.y) / (v2.y - v0.y))
					packed.append(v0); packed.append(p1); packed.append(p2)
				else:
					var vout := a if not a_in else (b if not b_in else c)
					var vin1 := b if not a_in else (c if not b_in else a)
					var vin2 := c if not a_in else (a if not b_in else b)
					var c1 := vin1.lerp(vout, (near_y - vin1.y) / (vout.y - vin1.y))
					var c2 := vin2.lerp(vout, (near_y - vin2.y) / (vout.y - vin2.y))
					packed.append(vin1); packed.append(vin2); packed.append(c2)
					packed.append(vin1); packed.append(c2); packed.append(c1)
		if packed.is_empty():continue
		pose_admitted[index+1]={"basis":basis,"origin":origin,"packed_triangles":packed,"shape":shape}
	return pose_admitted

static func pose_fit(assets:RefCounted,object:Dictionary,frame:Dictionary) -> Dictionary:
	var shape_val:Variant=object.get("shape_index");var root_val:Variant=object.get("root")
	if not _exact_int(shape_val) or not _exact_int(root_val):return {}
	var shape:int=int(shape_val);var root:int=int(root_val)
	if shape not in assets.gpu_poses or shape not in assets.models or root not in assets.models[shape].roots:return {}
	if object.has("sprite") or not object.get("polygons") is Array or object.polygons.is_empty():return {}
	if not object.get("round_forms") is Array or object.round_forms.size()!=1 or not object.round_forms[0] is Dictionary:return {}
	var head:Dictionary=assets.gpu_heads[shape]
	if object.round_forms[0].get("command_offset")!=head.command_offset or object.round_forms[0].get("fill_mode")!=1:return {}
	if object.polygons.size()>assets.models[shape].roots[root].size():return {}
	if root not in head.roots or not Commands.crew_head(object,object.round_forms[0]) or Commands.round_runs(object.round_forms[0],frame).is_empty():return {}
	if not object.get("draw_order") is Array or object.draw_order.size()!=object.polygons.size()+1:return {}
	var slots:Dictionary={}
	for entry in object.draw_order:
		if not entry is Dictionary or entry.get("kind") not in ["polygon","round_form"]:return {}
		var at:Variant=entry.get("index")
		if not (at is int or at is float) or not is_finite(float(at)) or float(at)!=floorf(float(at)):return {}
		var key:=str(entry.kind)+":"+str(int(at))
		if key in slots or int(at)<0 or int(at)>=(object.polygons.size() if entry.kind=="polygon" else 1):return {}
		slots[key]=true
	var model:Dictionary=assets.models[shape];var candidates:Array=[];var primitives:Array=[]
	for polygon in object.polygons:
		if not polygon is Dictionary:return {}
		var primitive_val:Variant=polygon.get("primitive")
		if not _exact_int(primitive_val) or polygon.get("fill_mode")!=1:return {}
		var primitive:int=int(primitive_val)
		if primitive in primitives or primitive not in model.roots[root] or primitive not in model.faces or int(polygon.get("fill_mode",0))!=1:return {}
		if not polygon.get("camera_vertices") is Array or polygon.camera_vertices.size()!=model.faces[primitive].source.size() or polygon.camera_vertices.size()<3:return {}
		for point in polygon.camera_vertices:
			if not Modern.vector_ok(point):return {}
		primitives.append(primitive)
		var source:Array=model.faces[primitive].source;var area:=0.0
		for i in range(1,source.size()-1):area=maxf(area,(Modern.vec(source[i])-Modern.vec(source[0])).cross(Modern.vec(source[i+1])-Modern.vec(source[0])).length_squared())
		candidates.append({"primitive":primitive,"area":area})
	candidates.sort_custom(func(a,b):return a.area>b.area if a.area!=b.area else a.primitive<b.primitive)
	var fit:=rigid_group_fit(model,{"primitives":primitives,"candidates":candidates},object,frame)
	return fit if not fit.is_empty() else dynamic_pose_context_fit(model,object,frame)

static func dynamic_pose_context_fit(model:Dictionary,object:Dictionary,frame:Dictionary) -> Dictionary:
	# Small independently rounded source faces can distort a face-seeded fit.
	# The witnessed dynamic Q14 context supplies a candidate only; every source
	# anchor must still pass the same raw/pixel limits before it gains standing.
	var static_value:Variant=object.get("static_path")
	if static_value is bool:
		if static_value:return {}
	elif static_value is int or static_value is float:
		if not is_finite(float(static_value)) or float(static_value)!=0.0:return {}
	else:return {}
	if not object.get("dynamic_instance") is bool or not object.dynamic_instance:return {}
	for field in ["matrix_mode","packed_shift"]:
		var value:Variant=object.get(field)
		if not (value is int or value is float) or not is_finite(float(value)) or value!=floorf(float(value)):return {}
	if int(object.matrix_mode)<0 or int(object.matrix_mode)>3 or int(object.packed_shift)<0 or int(object.packed_shift)>15:return {}
	var values:Variant=object.get("matrix");var origin_value:Variant=object.get("view_origin")
	if not values is Array or values.size()!=9 or not Modern.vector_ok(origin_value):return {}
	for value in values+origin_value:
		if not (value is int or value is float) or not is_finite(float(value)) or value!=floorf(float(value)) or value<-32768 or value>32767:return {}
	var transform:=Basis(Vector3(values[0],values[1],values[2])/16384.0,Vector3(values[3],values[4],values[5])/16384.0,Vector3(values[6],values[7],values[8])/16384.0)
	var lengths:=Vector3(transform.x.length(),transform.y.length(),transform.z.length())
	# Q14 composition introduces small coefficient truncation, not authored
	# scale or shear. Do not orthonormalize an arbitrary affine context.
	if not lengths.is_finite() or absf(lengths.x-1.0)>.002 or absf(lengths.y-1.0)>.002 or absf(lengths.z-1.0)>.002 or transform.determinant()<=0:return {}
	if absf(transform.x.dot(transform.y))/(lengths.x*lengths.y)>.002 or absf(transform.x.dot(transform.z))/(lengths.x*lengths.z)>.002 or absf(transform.y.dot(transform.z))/(lengths.y*lengths.z)>.002:return {}
	transform=transform.orthonormalized()
	var origin:=Modern.vec(origin_value);var error:=0.0
	var focal_value:Variant=frame.get("focal_pixels")
	var near_value:Variant=frame.get("near_raw")
	if not (focal_value is int or focal_value is float) or not (near_value is int or near_value is float):return {}
	var focal_pixels:float=float(focal_value)
	var near_y:float=float(near_value)
	if not (is_finite(focal_pixels) and focal_pixels>0.0 and is_finite(near_y) and near_y>0.0):return {}
	for polygon:Dictionary in object.polygons:
		var source:Array=model.faces[int(polygon.primitive)].source
		for i in source.size():
			var actual:=Modern.vec(polygon.camera_vertices[i]);var predicted:=transform*Modern.vec(source[i])+origin
			var raw_error:=actual.distance_to(predicted)
			var pixel_error:=raw_error*focal_pixels/near_y
			if actual.y>=near_y and predicted.y>=near_y:pixel_error=Modern.Geometry.project(polygon.camera_vertices[i],frame).distance_to(Modern.Geometry.project([predicted.x,predicted.y,predicted.z],frame))
			if not is_finite(raw_error) or not is_finite(pixel_error) or raw_error>2.0001 or pixel_error>Modern.ANCHOR_TOLERANCE:return {}
			error=maxf(error,pixel_error)
	return {"basis":transform,"origin":origin,"error":error,"primitive":-1,"context_fit":true}

func submit_pose(assets:RefCounted,owner:int,ownership:Texture2D,basis:Dictionary) -> int:
	if owner not in pose_admitted:return 0
	var pose:Dictionary=pose_admitted[owner]
	if assets.has_tripo_shape(pose.shape):
		var tripo_rec:Dictionary=assets.tripo_pack.get_shape(pose.shape)
		if not tripo_rec.is_empty():
			var tris:=_submit_tripo_record(assets,tripo_rec,pose.shape,{"basis":pose.basis,"origin":pose.origin},owner,ownership,basis,true,null)
			head_count+=1;group_count+=1
			return tris
	var instance:=acquire()
	var pose_mesh:Mesh=assets.gpu_poses[pose.shape].mesh
	if instance.mesh!=pose_mesh:instance.mesh=pose_mesh
	var material:ShaderMaterial=instance.material_override
	bind_material(material,assets,pose.shape,owner,ownership,basis)
	material.set_shader_parameter("source_group",true)
	material.set_shader_parameter("source_group_basis",pose.basis);material.set_shader_parameter("source_group_origin",pose.origin)
	material.set_shader_parameter("strict_source_coverage",true)
	head_count+=1;group_count+=1
	return int(assets.gpu_poses[pose.shape].triangles)

func _acquire_tripo() -> MeshInstance3D:
	if tripo_active==tripo_instances.size():
		var inst:=MeshInstance3D.new()
		inst.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		inst.custom_aabb=AABB(Vector3(-100000,-100000,-100000),Vector3(200000,200000,200000))
		add_child(inst);tripo_instances.append(inst)
	var inst:MeshInstance3D=tripo_instances[tripo_active];tripo_active+=1
	inst.visible=true
	return inst

func _submit_tripo_record(assets:RefCounted,rec:Dictionary,shape:int,fit:Dictionary,owner:int,ownership:Texture2D,basis:Dictionary,strict_cov:bool,crew:HindCrew) -> int:
	var pack=assets.tripo_pack
	for part:Dictionary in rec.parts:
		var inst:=_acquire_tripo()
		var mesh:Mesh=part.mesh
		if inst.mesh!=mesh:
			inst.mesh=mesh
		var rest:Transform3D=part.rest_transform
		var part_name:String=str(part.name)
		var part_mats:Array[ShaderMaterial]=[]
		for s in part.surfaces.size():
			var mat:ShaderMaterial=inst.get_surface_override_material(s) as ShaderMaterial
			if mat==null:
				mat=ShaderMaterial.new()
				inst.set_surface_override_material(s,mat)
			pack.bind_surface_material(mat,part.surfaces[s],rec,rest,false)
			mat.set_shader_parameter("source_group_basis",fit.basis)
			mat.set_shader_parameter("source_group_origin",fit.origin)
			mat.set_shader_parameter("strict_source_coverage",strict_cov)
			mat.set_shader_parameter("instance_owner",float(owner))
			mat.set_shader_parameter("source_ownership",ownership)
			mat.set_shader_parameter("camera_basis_ready",not basis.is_empty())
			if not basis.is_empty():
				mat.set_shader_parameter("camera_to_local",basis.inverse)
				mat.set_shader_parameter("world_origin",basis.origin)
			mat.set_shader_parameter("fire_glow",Vector4.ZERO)
			part_mats.append(mat)
		if part_name in ["main_rotor","tail_rotor","copilot_head","gunner_head","passenger_head"]:
			_tripo_anim.append({"name":part_name,"rest":rest,"materials":part_mats,"crew":crew})
	return int(rec.triangles)

func prepare_object(assets:RefCounted,object:Dictionary,frame:Dictionary,owner:int,ownership:Texture2D,basis:Dictionary) -> int:
	var shape:=int(object.get("shape_index",-1));var source_root:=int(object.get("root",-1));var count:=0
	if shape in assets.gpu_poses:return 0
	if shape not in assets.gpu_groups or source_root not in assets.models[shape].roots:return 0
	var model:Dictionary=assets.models[shape]
	if shape in assets.PER_FACE_SHAPES and not assets.has_tripo_shape(shape):
		# Keep unsupported commands in the complete common fallback. Bridges
		# retain painter order; crew parts use depth inside original coverage.
		var commands:Array=Commands.ordered(object)
		if shape in assets.FLAT_SHAPES and commands.size()>127:return 0
		for item:Dictionary in commands:
			if item.kind!="polygon":continue
			var polygon:Dictionary=item.data
			if int(polygon.get("fill_mode",0))==0 or polygon.get("camera_vertices",[]).size()<3:continue
			var primitive:=int(polygon.get("primitive",-1))
			if int(polygon.get("fill_mode",0))!=1 or primitive not in model.faces or primitive not in model.roots[source_root]:return 0
			var face:Dictionary=model.faces[primitive]
			if Modern.anchor_frame(face.source,polygon.camera_vertices,frame).is_empty():return 0
			if assets.face_has_geometry(face) and primitive not in assets.gpu_faces[shape]:return 0
		flat_admitted[owner]=true
		return 0
	if assets.has_tripo_shape(shape):
		var tripo_rec:Dictionary=assets.tripo_pack.get_shape(shape)
		if not tripo_rec.is_empty():
			var fit:Dictionary={}
			var all_prims:Array[int]=[]
			for group:Dictionary in assets.gpu_groups[shape].values():
				var allowed:=true
				for primitive in group.primitives:
					if int(primitive) not in model.roots[source_root]:allowed=false;break
				if not allowed:continue
				for primitive in group.primitives:
					if int(primitive) not in all_prims: all_prims.append(int(primitive))
				if fit.is_empty():
					fit=rigid_group_fit(model,group,object,frame)
			if fit.is_empty() and shape==47:
				# Hangar 47 (PER_FACE_SHAPES): compute rigid fit directly from observed model polygons.
				var cands:Array=[];var prims:Array=[]
				for polygon:Dictionary in object.get("polygons",[]):
					var pid:=int(polygon.get("primitive",-1))
					if int(polygon.get("fill_mode",0))==1 and pid in model.faces and pid in model.roots[source_root]:
						prims.append(pid);cands.append({"primitive":pid,"area":1.0})
				if not prims.is_empty():
					fit=rigid_group_fit(model,{"primitives":prims,"candidates":cands},object,frame)
					for pid in prims:
						if pid not in all_prims: all_prims.append(pid)
			if not fit.is_empty():
				var crew:HindCrew=null
				if bool(tripo_rec.get("has_cabin",false)):
					var key := int(object.get("pointer",-owner))
					if not cabins.has(key): cabins[key] = HindCrew.new()
					crew = cabins[key]
					if crew.materials.is_empty():
						var gb: Basis = fit.basis
						var go: Vector3 = fit.origin
						crew.observe(-(gb.inverse()*go)-HindCrew.pivot(shape, true))
				var strict_cov:bool=shape not in assets.ROSTER_SHAPES
				count=_submit_tripo_record(assets,tripo_rec,shape,fit,owner,ownership,basis,strict_cov,crew)
				# Attach live breathing/grazing MillOS cow atop the Tripo Farm grass!
				if shape==157:
					var cow_data:Dictionary=assets.tripo_pack.get_animated_cow()
					if not cow_data.is_empty():
						var c_inst:=acquire()
						if c_inst.mesh!=cow_data.mesh: c_inst.mesh=cow_data.mesh
						var c_mat:ShaderMaterial=c_inst.material_override
						c_mat.set_shader_parameter("source_group",true)
						c_mat.set_shader_parameter("source_group_basis",fit.basis)
						c_mat.set_shader_parameter("source_group_origin",fit.origin)
						bind_material(c_mat,assets,157,owner,ownership,basis)
						c_mat.set_shader_parameter("farm_skin",true)
						c_mat.set_shader_parameter("cow_albedo",cow_data.albedo)
						c_mat.set_shader_parameter("pasture_seconds",pasture_seconds)
						_cow_submissions.append({"owner":owner,"node":c_inst,"mesh":c_inst.mesh})
						count+=1266
				for primitive in all_prims:covered[Vector2i(owner,int(primitive))]=true
				assets.max_anchor_error=maxf(assets.max_anchor_error,float(fit.error))
				group_count+=1
				return count
	for group:Dictionary in assets.gpu_groups[shape].values():
		var allowed:=true
		for primitive in group.primitives:
			if int(primitive) not in model.roots[source_root]:allowed=false;break
		if not allowed:continue
		var fit:=rigid_group_fit(model,group,object,frame)
		if fit.is_empty():continue
		var instance:=acquire()
		if instance.mesh!=group.mesh:instance.mesh=group.mesh
		var material:ShaderMaterial=instance.material_override
		material.set_shader_parameter("source_group",true)
		material.set_shader_parameter("source_group_basis",fit.basis);material.set_shader_parameter("source_group_origin",fit.origin)
		bind_material(material,assets,shape,owner,ownership,basis)
		if group.get("has_cabin",false):
			var key := int(object.get("pointer",-owner))
			if not cabins.has(key): cabins[key] = HindCrew.new()
			var crew: HindCrew = cabins[key]
			if crew.materials.is_empty():
				var group_basis: Basis = fit.basis
				var group_origin: Vector3 = fit.origin
				crew.observe(-(group_basis.inverse()*group_origin)-HindCrew.pivot(shape))
			crew.bind(material)
		if shape==157:
			material.set_shader_parameter("pasture_seconds",pasture_seconds)
			_cow_submissions.append({"owner":owner,"node":instance,"mesh":instance.mesh})
		for primitive in group.primitives:covered[Vector2i(owner,int(primitive))]=true
		assets.max_anchor_error=maxf(assets.max_anchor_error,float(fit.error))
		group_count+=1;count+=int(group.triangles)
	return count

func covers(owner:int,primitive:int) -> bool:
	return Vector2i(owner,primitive) in covered

func cow_proof_snapshot(assets:RefCounted,data:Dictionary) -> Dictionary:
	var result:Dictionary={"ok":false,"reason":"no complete submitted farm","view":self,"generation":_cow_generation,
		"assets":assets,"revision":assets.revision,"active_count":active_count,"submission_count":_cow_submissions.size(),"owners":[],"groups":[],"triangles":0,"covered_keys":[]}
	if not is_inside_tree() or not assets.ready or assets.cow_proof_groups.is_empty():return result
	if not data.get("objects") is Array or not data.get("unsupported") is Array or not data.unsupported.is_empty():return result
	for i in data.objects.size():
		var object:Dictionary=data.objects[i]
		if int(object.get("shape_index",-1))!=157:continue
		var owner:int=i+1
		# Genuine original farms carry static_path=1 AND dynamic_instance=true.
		# The latter is observer draw context, not motion or a separate cow actor.
		var static_path:Variant=object.get("static_path",false)
		if not (static_path is bool or static_path is int or static_path is float) or not is_finite(float(static_path)) or float(static_path)<=0.0 or int(object.get("root",-1))!=28643:
			result.reason="farm source identity";return result
		if object.has("sprite") or not object.get("round_forms",[]).is_empty() or object.get("polygons",[]).is_empty():
			result.reason="farm sprite/round/empty source";return result
		var commands:Array=Commands.ordered(object)
		if commands.size()!=object.polygons.size():result.reason="farm command coverage";return result
		for item:Dictionary in commands:
			if item.kind!="polygon":result.reason="farm nonpolygon command";return result
			var polygon:Dictionary=item.data;var primitive:int=int(polygon.get("primitive",-1))
			if int(polygon.get("fill_mode",0))!=1 or polygon.get("camera_vertices",[]).size()<3 or primitive in assets.protected_surfaces.get(157,{}) or not covers(owner,primitive):
				result.reason="farm uncovered/line/protected/common surface";return result
			result.covered_keys.append(Vector2i(owner,primitive))
		var nodes:Array=[];var cow_count:=0
		for submission:Dictionary in _cow_submissions:
			if submission.owner!=owner:continue
			var node:MeshInstance3D=submission.node
			if not is_instance_valid(node) or node.mesh!=submission.mesh or node.mesh not in assets.cow_proof_groups:
				result.reason="farm proof mesh unavailable";return result
			var proof:Dictionary=assets.cow_proof_groups[node.mesh]
			var material:ShaderMaterial=node.material_override as ShaderMaterial
			if material==null or material.shader!=VehicleShader or material.next_pass!=null or material.render_priority!=0 or not node.is_visible_in_tree() or node.transparency!=0.0:
				result.reason="farm noncanonical material/visibility";return result
			var uniforms:Dictionary=cow_uniform_snapshot(material)
			if uniforms.get("source_group")!=true or uniforms.get("strict_source_coverage")!=true or uniforms.get("source_round")!=false or uniforms.get("source_piecewise")!=false or uniforms.get("instance_owner")!=owner:
				result.reason="farm noncanonical shader coverage";return result
			result.groups.append({"owner":owner,"group":proof.group,"node":node,"mesh":node.mesh,"proof_mesh":proof.mesh,
				"material":material,"shader":material.shader,"shader_code":material.shader.code,"uniforms":uniforms,
				"global_transform":node.global_transform,"custom_aabb":node.custom_aabb,"layers":node.layers,"priority":material.render_priority,
				"triangles":proof.triangles,"cow_triangles":proof.cow_triangles,"ambiguous_cow_triangles":proof.ambiguous_cow_triangles})
			nodes.append(node);cow_count+=int(proof.cow_triangles);result.triangles+=int(proof.triangles)
		# Any same-owner instance not in the captured group set is an emitted face
		# fallback or unknown extra occluder. It cannot be silently left out.
		for node:MeshInstance3D in instances:
			if not node.visible or node.material_override==null:continue
			if node.material_override.get_shader_parameter("instance_owner")==owner and node not in nodes:
				result.reason="farm emitted nongroup fallback";return result
		if cow_count==0:result.reason="submitted cow tags absent or ambiguous";return result
		result.owners.append(owner)
	if result.owners.is_empty():return result
	result.ok=true;result.reason="complete actual farm group snapshot"
	return result

func cow_proof_snapshot_valid(snapshot:Dictionary) -> bool:
	if not snapshot.get("ok",false) or snapshot.get("view")!=self or snapshot.get("generation")!=_cow_generation or not is_inside_tree():return false
	if snapshot.active_count!=active_count or snapshot.submission_count!=_cow_submissions.size():return false
	var assets:RefCounted=snapshot.assets
	if not is_instance_valid(assets) or not assets.ready or assets.revision!=snapshot.revision:return false
	for key:Vector2i in snapshot.covered_keys:
		if key not in covered:return false
	for row:Dictionary in snapshot.groups:
		var node:MeshInstance3D=row.node
		if not is_instance_valid(node) or not node.is_visible_in_tree() or node.transparency!=0.0 or node.mesh!=row.mesh or node.material_override!=row.material:return false
		if node.global_transform!=row.global_transform or node.custom_aabb!=row.custom_aabb or node.layers!=row.layers:return false
		if row.material.shader!=row.shader or row.shader.code!=row.shader_code or row.material.next_pass!=null or row.material.render_priority!=row.priority:return false
		if node.mesh not in assets.cow_proof_groups or assets.cow_proof_groups[node.mesh].mesh!=row.proof_mesh:return false
		if not cow_uniform_snapshot(row.material).recursive_equal(row.uniforms,64):return false
	return true

static func cow_uniform_snapshot(material:ShaderMaterial) -> Dictionary:
	var uniforms:Dictionary={}
	for uniform:Dictionary in material.shader.get_shader_uniform_list():
		var value:Variant=material.get_shader_parameter(uniform.name)
		if value is Array or value is Dictionary:value=value.duplicate(true)
		elif typeof(value) in [TYPE_PACKED_BYTE_ARRAY,TYPE_PACKED_INT32_ARRAY,TYPE_PACKED_INT64_ARRAY,TYPE_PACKED_FLOAT32_ARRAY,TYPE_PACKED_FLOAT64_ARRAY,TYPE_PACKED_STRING_ARRAY,TYPE_PACKED_VECTOR2_ARRAY,TYPE_PACKED_VECTOR3_ARRAY,TYPE_PACKED_COLOR_ARRAY]:value=value.duplicate()
		uniforms[uniform.name]=value
	return uniforms

func submit_head(assets:RefCounted,object:Dictionary,form:Dictionary,frame:Dictionary,owner:int,ownership:Texture2D,basis:Dictionary) -> int:
	var shape:=int(object.get("shape_index",-1))
	if shape in assets.gpu_poses:return 0
	if not assets.ready or shape not in assets.gpu_heads or owner not in flat_admitted or ownership==null:return 0
	var head:Dictionary=assets.gpu_heads[shape]
	if int(object.get("root",-1)) not in head.roots or not Commands.crew_head(object,form):return 0
	# Owner+round coverage cannot disambiguate overlapping round writes from
	# the same object. Keep complete incumbent rendering for such packets.
	if not object.get("round_forms") is Array or object.round_forms.size()!=1 or object.round_forms[0]!=form:return 0
	var focal_val:Variant=frame.get("focal_pixels")
	var near_val:Variant=frame.get("near_raw")
	var center_val:Variant=frame.get("center")
	if not (focal_val is int or focal_val is float) or not (near_val is int or near_val is float):return 0
	if not center_val is Array or center_val.size()!=2:return 0
	if not (center_val[0] is int or center_val[0] is float) or not (center_val[1] is int or center_val[1] is float):return 0
	var focal_pixels:float=float(focal_val)
	var near_y:float=float(near_val)
	var cx:float=float(center_val[0])
	var cy:float=float(center_val[1])
	if not is_finite(focal_pixels) or not is_finite(near_y) or not is_finite(cx) or not is_finite(cy):return 0
	if focal_pixels<=0.0 or near_y<=0.0 or near_y>=512.0:return 0
	if Commands.round_runs(form,frame).is_empty():return 0
	if 1024.0*(1.0-float(form.radius)/focal_pixels)<=near_y:return 0
	var instance:=acquire()
	if instance.mesh!=head.mesh:instance.mesh=head.mesh
	var material:ShaderMaterial=instance.material_override
	bind_material(material,assets,shape,owner,ownership,basis)
	material.set_shader_parameter("source_round",true)
	material.set_shader_parameter("source_round_center",Vector2(form.center[0],form.center[1]))
	material.set_shader_parameter("source_round_radii",Vector2(form.horizontal_radius,form.radius))
	material.set_shader_parameter("source_projection",Vector3(focal_pixels,cx,cy))
	head_count+=1
	return int(head.triangles)

func submit(assets:RefCounted,object:Dictionary,polygon:Dictionary,frame:Dictionary,owner:int,ownership:Texture2D,basis:Dictionary,source_layer:int=0) -> int:
	if int(polygon.get("fill_mode",0))!=1:return 0
	var shape:=int(object.get("shape_index",-1));var primitive:=int(polygon.get("primitive",-1));var source_root:=int(object.get("root",-1))
	if shape in assets.gpu_poses:return 0
	if shape in assets.PER_FACE_SHAPES and owner not in flat_admitted:return 0
	if shape not in assets.models or primitive not in assets.models[shape].faces or primitive in assets.protected_surfaces.get(shape,{}):return 0
	var model:Dictionary=assets.models[shape]
	if source_root not in model.roots or primitive not in model.roots[source_root]:return 0
	var face:Dictionary=model.faces[primitive]
	var fit:Dictionary=Modern.anchor_frame(face.source,polygon.camera_vertices,frame)
	if fit.is_empty():return 0
	assets.max_anchor_error=maxf(assets.max_anchor_error,float(fit.error))
	# An authored empty face is an intentional void, not permission to restore
	# the old outer plane over an inset hull or roof fitting.
	if not assets.face_has_geometry(face):return -1
	var instance:=acquire()
	var meshes:Dictionary=assets.gpu_faces[shape][primitive]
	var piecewise:bool=fit.get("piecewise",false)
	var selected:ArrayMesh=meshes.piecewise if piecewise else meshes.affine
	if instance.mesh!=selected:instance.mesh=selected
	var material:ShaderMaterial=instance.material_override
	material.set_shader_parameter("source_group",false)
	material.set_shader_parameter("source_piecewise",piecewise)
	material.set_shader_parameter("source_camera",fit.camera)
	material.set_shader_parameter("source_cu",fit.cu);material.set_shader_parameter("source_cv",fit.cv);material.set_shader_parameter("source_cn",fit.cn)
	if piecewise:
		var anchors:=PackedVector3Array();anchors.resize(16)
		for i in polygon.camera_vertices.size():anchors[i]=Modern.vec(polygon.camera_vertices[i])
		material.set_shader_parameter("source_anchors",anchors)
	bind_material(material,assets,shape,owner,ownership,basis)
	material.render_priority=clampi(source_layer,-128,127) if shape in assets.FLAT_SHAPES else 0
	return int(meshes.triangles)

func acquire() -> MeshInstance3D:
	if active_count==instances.size():
		var instance:=MeshInstance3D.new()
		instance.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		# The shader replaces coefficient-space positions by original camera
		# coordinates. CPU coefficient bounds cannot be used for frustum culling.
		instance.custom_aabb=AABB(Vector3(-100000,-100000,-100000),Vector3(200000,200000,200000))
		var material:=ShaderMaterial.new();material.shader=VehicleShader;instance.material_override=material
		add_child(instance);instances.append(instance)
	var instance:MeshInstance3D=instances[active_count];active_count+=1
	instance.visible=true
	var material:ShaderMaterial=instance.material_override
	material.set_shader_parameter("fire_glow",Vector4.ZERO)
	material.set_shader_parameter("travel",Vector2.ZERO)
	material.set_shader_parameter("startle",0.0)
	for flag in ["source_round","source_group","source_piecewise"]:material.set_shader_parameter(flag,false)
	return instance

# Project only the near-clipped centre lines actually admitted by the common
# renderer. Light space is relative to the camera (same sun as TV_SUN_RAW).
static func project_member(quad:Array,inverse:Basis) -> Vector4:
	var a:Vector3=inverse*((Modern.vec(quad[0])+Modern.vec(quad[1]))*0.5)
	var b:Vector3=inverse*((Modern.vec(quad[2])+Modern.vec(quad[5]))*0.5)
	var sun:=Vector2(-0.58,0.34)/0.74
	var p:=Vector2(a.x,-a.y)-a.z*sun
	var q:=Vector2(b.x,-b.y)-b.z*sun
	return Vector4(p.x,p.y,q.x,q.y)

func bind_deck_shadows(first:int,members:PackedVector4Array,contacts:int) -> void:
	# The largest verified span has 25 members. Never truncate a larger set.
	const LIMIT:=25
	var count:=members.size() if members.size()<=LIMIT else 0
	if count:members.resize(LIMIT)
	for i in range(first,active_count):
		var material:ShaderMaterial=instances[i].material_override
		material.set_shader_parameter("bridge_count",count)
		material.set_shader_parameter("bridge_feet",mini(count,contacts))
		if count:material.set_shader_parameter("bridge_members",members)

func bind_material(material:ShaderMaterial,assets:RefCounted,shape:int,owner:int,ownership:Texture2D,basis:Dictionary) -> void:
	if shape in assets.FLAT_SHAPES and _flat_shader==null:
		_flat_shader=Shader.new()
		_flat_shader.code=VehicleShader.code.replace("depth_draw_opaque","depth_test_disabled,depth_draw_never").replace("void fragment() {","void fragment() {\n    ALPHA=1.0;")
	var wanted_shader:Shader=_flat_shader if shape in assets.FLAT_SHAPES else VehicleShader
	var deck:bool=shape in Modern.BRIDGE_SHAPES
	if deck:
		if _deck_shader==null:
			_deck_shader=Shader.new()
			_deck_shader.code=_flat_shader.code.replace("shader_type spatial;","shader_type spatial;\n#define TACTICAL_DECK")
		wanted_shader=_deck_shader
	if material.shader!=wanted_shader:material.shader=wanted_shader
	if deck:material.set_shader_parameter("bridge_count",0)
	material.render_priority=0
	material.set_shader_parameter("source_round",false)
	material.set_shader_parameter("hind_skin",shape in [163,164])
	assets.bind_finish(material,shape)
	material.set_shader_parameter("strict_source_coverage",shape not in assets.ROSTER_SHAPES)
	material.set_shader_parameter("instance_owner",float(owner))
	material.set_shader_parameter("source_ownership",ownership)
	var bank:Array=assets.bank_for_shape(shape)
	material.set_shader_parameter("tactical_vehicle_albedo",bank[0])
	material.set_shader_parameter("tactical_vehicle_normal",bank[1])
	material.set_shader_parameter("tactical_vehicle_orm",bank[2])
	material.set_shader_parameter("camera_basis_ready",not basis.is_empty())
	if not basis.is_empty():
		material.set_shader_parameter("camera_to_local",basis.inverse);material.set_shader_parameter("world_origin",basis.origin)
