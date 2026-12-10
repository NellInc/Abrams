extends Node3D
## Tactical screen-space light: sun shadow, attached shadow and contact
## occlusion and static cloud shadow on source terrain, cast by the same-frame
## visible original scenery and actors. Presentation only. The source-depth
## target redraws the ownership mesh in its original painter order, so only
## the visible original surface at each pixel can occlude the sun: an actor
## the original hid casts nothing. Actors cast (Nell, 2 November 2026) but
## never receive. No clock is used.
const Camera = preload("res://scripts/pc_camera.gd")
const DepthShader = preload("res://scripts/pc_tactical_depth.gdshader")
const LightShader = preload("res://scripts/pc_tactical_light.gdshader")
const UpsampleShader = preload("res://scripts/pc_tactical_light_upsample.gdshader")
# The same upsample with its tree branch, whose screen-texture read costs a
# copy of the screen each frame: bound only for passes that hold a tree.
static var _upsample_trees: Shader
static func upsample_trees_shader() -> Shader:
	if _upsample_trees==null:
		_upsample_trees = Shader.new()
		_upsample_trees.code = UpsampleShader.code.replace("shader_type spatial;","shader_type spatial;\n#define TACTICAL_LIGHT_TREES")
	return _upsample_trees
# Light classes carried in the ownership mesh's UV2.y.
const STATIC_CASTER := 0.0
const TERRAIN := 1.0
const NO_LIGHT := 2.0
const ACTOR := 3.0
# A Tactical-art tree's source polygon: it casts like static scenery, and its
# pixels (crown art and the terrain seen through its gaps) take the shade of the
# visible terrain beside them, so the gaps match the ground around the tree.
const TREE := 4.0
var depth_view := SubViewport.new()
var depth_camera := Camera3D.new()
var depth_mesh := MeshInstance3D.new()
var depth_material := ShaderMaterial.new()
var light_view := SubViewport.new()
var light_camera := Camera3D.new()
var light_quad := MeshInstance3D.new()
var light_material := ShaderMaterial.new()
var shade := MeshInstance3D.new()
var shade_material := ShaderMaterial.new()
var active := false
const SunShader = preload("res://scripts/pc_tactical_sun.gdshader")
const GapShader = preload("res://scripts/pc_tactical_light_gap.gdshader")
# Ground inside wholly refined vehicles' source silhouettes (prepare_refined).
var gap := MeshInstance3D.new()
var gap_material := ShaderMaterial.new()
var refined_list := PackedInt32Array()
# Sun-view cascades, fitted from the camera frame only (never from the object
# list, so a hidden object cannot move the texel grid). Radii are horizontal
# ground distance from the eye in raw units.
const SUN_MAP_SIZE := 2048
const SUN_CASCADE_RADII := [2200.0, 24000.0]
# Receivers on hills up to this height above the ground plane stay covered.
const SUN_RECEIVER_TOP := 1500.0
# Casters this far sun-ward of a cascade's receivers still render.
const SUN_CASTER_REACH := 4000.0
# Fixed world sun (pc_tactical_light.gdshaderinc TACTICAL_LIGHT_SUN).
const SUN_WORLD := Vector3(-0.58,0.34,0.74)
var sun_views: Array[SubViewport] = []
# A same-frame copy of the ownership ID mask (same mesh, shader, camera and
# size), nested below the sun cascades so it always renders before them: the
# caster pass never depends on sibling viewport order for its validation.
var id_view := SubViewport.new()
var id_camera := Camera3D.new()
var id_mesh := MeshInstance3D.new()
var sun_cameras: Array[Camera3D] = []
var sun_meshes: Array[MeshInstance3D] = []
var sun_materials: Array[ShaderMaterial] = []
# 1: validated sun-view shadow map. 0: the previous screen-space march
# (kept for back-to-back comparison).
var shadow_mode := 1
var last_cascades: Array = []

func _init() -> void:
	depth_view.own_world_3d = true
	depth_view.transparent_bg = true
	depth_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	depth_view.msaa_3d = Viewport.MSAA_DISABLED
	depth_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	depth_view.add_child(depth_camera)
	depth_camera.make_current()
	depth_material.shader = DepthShader
	depth_mesh.material_override = depth_material
	depth_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	depth_camera.add_child(depth_mesh)
	# Half-resolution lighting viewport. Parenting depth_view inside light_view
	# ensures strict same-frame render order: depth_view -> light_view -> world.
	light_view.own_world_3d = true
	light_view.transparent_bg = true
	light_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	light_view.msaa_3d = Viewport.MSAA_DISABLED
	light_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	light_view.add_child(depth_view)
	id_view.own_world_3d = true
	id_view.transparent_bg = true
	id_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	id_view.msaa_3d = Viewport.MSAA_DISABLED
	id_view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	id_view.add_child(id_camera)
	id_camera.make_current()
	id_mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	id_camera.add_child(id_mesh)
	# Sun cascades render with the depth target, before the trace pass.
	for _cascade in SUN_CASCADE_RADII.size():
		var view := SubViewport.new()
		view.own_world_3d = true
		view.transparent_bg = true
		view.render_target_update_mode = SubViewport.UPDATE_DISABLED
		view.msaa_3d = Viewport.MSAA_DISABLED
		view.screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
		view.size = Vector2i(SUN_MAP_SIZE,SUN_MAP_SIZE)
		var camera := Camera3D.new()
		camera.projection = Camera3D.PROJECTION_ORTHOGONAL
		camera.keep_aspect = Camera3D.KEEP_HEIGHT
		view.add_child(camera)
		camera.make_current()
		var material := ShaderMaterial.new()
		material.shader = SunShader
		var mesh := MeshInstance3D.new()
		mesh.material_override = material
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.custom_aabb = AABB(Vector3(-1.0e5,-1.0e5,-1.0e5),Vector3(2.0e5,2.0e5,2.0e5))
		view.add_child(mesh)
		# Render order is children first: id_view, cascade 0, cascade 1, trace.
		if sun_views.is_empty(): view.add_child(id_view)
		else: view.add_child(sun_views[-1])
		sun_views.append(view)
		sun_cameras.append(camera)
		sun_meshes.append(mesh)
		sun_materials.append(material)
	light_view.add_child(sun_views[-1])
	light_view.add_child(light_camera)
	light_camera.make_current()
	var trace_quad := QuadMesh.new()
	trace_quad.size = Vector2(2,2)
	light_quad.mesh = trace_quad
	light_material.shader = LightShader
	light_quad.material_override = light_material
	light_quad.custom_aabb = AABB(Vector3(-1.0e6,-1.0e6,-1.0e6),Vector3(2.0e6,2.0e6,2.0e6))
	light_quad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	light_camera.add_child(light_quad)
	add_child(light_view)
	var quad := QuadMesh.new()
	quad.size = Vector2(2,2)
	shade.mesh = quad
	shade_material.shader = UpsampleShader
	# Alpha-pass order: after foliage (priority 1, nearer) and before the
	# particle batch (priority 2). A large sorting offset makes this quad the
	# last priority-1 item; its vertex shader ignores the transform.
	shade_material.render_priority = 1
	shade.sorting_offset = 1.0e9
	shade.material_override = shade_material
	shade.custom_aabb = AABB(Vector3(-1.0e6,-1.0e6,-1.0e6),Vector3(2.0e6,2.0e6,2.0e6))
	shade.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	shade.visible = false
	add_child(shade)
	var gap_quad := QuadMesh.new()
	gap_quad.size = Vector2(2,2)
	gap.mesh = gap_quad
	gap_material.shader = GapShader
	gap_material.render_priority = 1
	gap.sorting_offset = 1.0e9
	gap.material_override = gap_material
	gap.custom_aabb = shade.custom_aabb
	gap.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	gap.visible = false
	add_child(gap)

func clear() -> void:
	active = false
	shade.visible = false
	gap.visible = false
	refined_list = PackedInt32Array()
	depth_mesh.mesh = null
	depth_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	light_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	id_mesh.mesh = null
	id_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	for index in sun_views.size():
		sun_meshes[index].mesh = null
		sun_views[index].render_target_update_mode = SubViewport.UPDATE_DISABLED
	last_cascades.clear()

## Owners whose every filled source polygon the refined vehicle replaces:
## an admitted pose, or every polygon covered by a fitted group, or a per-face
## shape admitted whole with no protected surface. Any polygon left to the
## surface pass excludes its owner, so no source-drawn vehicle surface is ever
## shaded as ground. Conservative: a group shape completed by per-face
## submissions is left out.
static func refined_owners(objects: Array, view: Object, assets: RefCounted) -> PackedInt32Array:
	var result := PackedInt32Array()
	var poses: Dictionary = view.get("pose_admitted")
	var flat: Dictionary = view.get("flat_admitted")
	for index in objects.size():
		var owner := index+1
		if owner in poses:
			result.append(owner)
			continue
		var entry: Variant = objects[index]
		if not entry is Dictionary: continue
		var object: Dictionary = entry
		var shape := int(object.get("shape_index",-1))
		if shape not in assets.models or object.get("sprite") is Dictionary: continue
		var per_face: bool = shape in assets.PER_FACE_SHAPES
		if per_face and owner not in flat: continue
		var protected: Dictionary = assets.protected_surfaces.get(shape,{})
		var polygons: Variant = object.get("polygons")
		if not polygons is Array or polygons.is_empty(): continue
		var whole := true
		for raw: Variant in polygons:
			if not raw is Dictionary: continue
			var polygon: Dictionary = raw
			var fill := int(polygon.get("fill_mode",0))
			if fill==0 or polygon.get("camera_vertices",[]).size()<3: continue
			var primitive := int(polygon.get("primitive",-1))
			if fill!=1 or (per_face and primitive in protected) or (not per_face and not view.covers(owner,primitive)):
				whole = false
				break
		if whole: result.append(owner)
	return result

## Per-pass inputs read after the surface pass: the sky palette key, whether
## a tree is drawn, and the wholly refined vehicles whose source silhouettes
## show ground.
func prepare_pass(ownership: SubViewport, data: Dictionary, view: Object, assets: RefCounted) -> void:
	gap.visible = false
	refined_list = PackedInt32Array()
	light_material.set_shader_parameter("gap_ready",false)
	var upsample: Shader = upsample_trees_shader() if has_tree(data) else UpsampleShader
	if shade_material.shader!=upsample: shade_material.shader = upsample
	if not active: return
	var background: Variant = data.get("background")
	var colours: Variant = background.get("colors") if background is Dictionary else null
	light_material.set_shader_parameter("tactical_sky_cobalt",1.0 if colours is Array and colours.size()==2 and _exact_int(colours[0]) and int(colours[0])==4 else 0.0)
	if view==null or assets==null or not bool(assets.get("ready")): return
	var objects: Variant = data.get("objects")
	if not objects is Array: return
	var owners := refined_owners(objects,view,assets)
	if owners.is_empty(): return
	var rows: int = (objects.size()+1+255)/256
	var table := Image.create(256,rows,false,Image.FORMAT_R8)
	for owner in owners: table.set_pixel(owner%256,owner/256,Color(1,0,0))
	var camera := get_viewport().get_camera_3d() if is_inside_tree() else null
	if camera==null: return
	gap_material.set_shader_parameter("source_ownership",ownership.get_texture())
	gap_material.set_shader_parameter("light_buffer",light_view.get_texture())
	gap_material.set_shader_parameter("far_view",camera.far*0.999)
	var table_texture := ImageTexture.create_from_image(table)
	gap_material.set_shader_parameter("refined_owners",table_texture)
	light_material.set_shader_parameter("source_ownership",ownership.get_texture())
	light_material.set_shader_parameter("refined_owners",table_texture)
	light_material.set_shader_parameter("gap_ready",true)
	refined_list = owners
	gap.visible = true

static func _exact_int(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value))

static func _truthy(value: Variant, fallback: bool) -> bool:
	if value is bool: return value
	if value is int or value is float: return is_finite(float(value)) and float(value)!=0.0
	return fallback

## Whether the pass draws a Tactical-art tree (the TREE light class).
static func has_tree(data: Dictionary) -> bool:
	var objects: Variant = data.get("objects")
	if not objects is Array: return false
	for entry: Variant in objects:
		if entry is Dictionary and int(entry.get("shape_index",-1))==103 and int(entry.get("root",-1))==10523: return true
	return false

## Per-object light classes for ModernOwnership.prepare, by owner ID.
static func classes(data: Dictionary, assets: RefCounted) -> Dictionary:
	var result: Dictionary = {}
	var raw_objects: Variant = data.get("objects")
	if not raw_objects is Array: return result
	var objects: Array = raw_objects
	for index in objects.size():
		var entry: Variant = objects[index]
		if not entry is Dictionary: continue
		var object: Dictionary = entry
		var is_static: bool = _truthy(object.get("static_path"), false)
		if _truthy(object.get("dynamic_instance"), not is_static):
			# Only its polygon fills carry depth; sprites and round commands of
			# the same object stay NO_LIGHT in the ownership mesh.
			result[index+1] = ACTOR
		else:
			if assets.is_terrain(object): result[index+1] = TERRAIN
			elif int(object.get("shape_index",-1))==103 and int(object.get("root",-1))==10523: result[index+1] = TREE
			else: result[index+1] = STATIC_CASTER
	return result

## Daylight is the scenario's own sky (5, or 4 in MASS DESTRUCTION) over ground
## 8 in the pass's horizon record. Night, thermal, smoke and hit-flash passes
## record other colours and keep the source polygons (ModernAssets.daylight_table).
static func daylight(data: Dictionary) -> bool:
	var background: Variant = data.get("background")
	if not background is Dictionary or background.get("kind","")!="horizon": return false
	var colours: Variant = background.get("colors")
	return colours is Array and colours.size()==2 and _exact_int(colours[0]) and _exact_int(colours[1]) and int(colours[0]) in [5,4] and int(colours[1])==8

static func _flip(v: Vector3) -> Vector3: return Vector3(v.x,-v.y,v.z)
# Source camera frame (x right, y forward, z up) to and from the Godot frame
# of the ownership mesh (x, z, -y), before its 1/64 scale.
static func _godot(v: Vector3) -> Vector3: return Vector3(v.x,v.z,-v.y)
static func _source(v: Vector3) -> Vector3: return Vector3(v.x,-v.z,v.y)

## Sun-view cascade frames from the camera frame alone. Each covers the
## ground sector the view can see out to its radius (any yaw, so the extent is
## constant per station), in a world-fixed sun basis whose centre snaps to whole
## texels: the grid does not crawl while the camera moves or turns.
static func sun_cascades(frame: Dictionary, camera_to_local: Basis, origin: Vector3) -> Array:
	var result: Array = []
	var clip: Variant = frame.get("clip")
	var centre_px: Variant = frame.get("center")
	if not clip is Array or clip.size()!=4 or not centre_px is Array or centre_px.size()!=2 or float(frame.get("focal_pixels",0.0))<=0.0: return result
	var to_camera: Basis = camera_to_local.inverse()
	var sun: Vector3 = SUN_WORLD.normalized()
	var sun_camera: Vector3 = (to_camera*_flip(sun)).normalized()
	var axis_x := Vector3(-sun.y,sun.x,0.0).normalized()
	var axis_y: Vector3 = sun.cross(axis_x)
	var forward: Vector3 = _flip(camera_to_local*Vector3(0,1,0))
	forward.z=0.0
	forward=forward.normalized() if forward.length()>1e-4 else Vector3(0,1,0)
	var right := Vector3(forward.y,-forward.x,0.0)
	var reach: float=maxf(absf(float(clip[0])-float(centre_px[0])),absf(float(clip[2])+1.0-float(centre_px[0])))
	var half: float=minf(atan(reach/float(frame.focal_pixels))+0.12,1.45)
	var inner := 0.0
	for outer: float in SUN_CASCADE_RADII:
		var points: Array[Vector3] = []
		for k in 9:
			var angle: float=lerpf(-half,half,float(k)/8.0)
			var direction: Vector3=forward*cos(angle)+right*sin(angle)
			for top in [0.0,SUN_RECEIVER_TOP]:
				var lift := Vector3(0.0,0.0,top-origin.z)
				points.append(direction*outer+lift)
				points.append(direction*inner+lift)
		var centre := Vector3.ZERO
		for point in points: centre+=point
		centre/=float(points.size())
		var radius := 0.0
		for point in points: radius=maxf(radius,point.distance_to(centre))
		var extent: float=ceilf(radius*2.06)
		var texel: float=extent/float(SUN_MAP_SIZE)
		# World-fixed texel snap (doubles; the world origin is ~1e5 raw units).
		var u: float=float(origin.x+centre.x)*axis_x.x+float(origin.y+centre.y)*axis_x.y
		var v: float=float(origin.x+centre.x)*axis_y.x+float(origin.y+centre.y)*axis_y.y+float(origin.z+centre.z)*axis_y.z
		centre+=axis_x*(roundf(u/texel)*texel-u)+axis_y*(roundf(v/texel)*texel-v)
		var centre_camera: Vector3=to_camera*_flip(centre)
		var across: Vector3=to_camera*_flip(axis_x)
		across=(across-sun_camera*across.dot(sun_camera)).normalized()
		var z_godot: Vector3=_godot(sun_camera)
		var x_godot: Vector3=_godot(across)
		var y_godot: Vector3=z_godot.cross(x_godot)
		var depth_range: float=radius+SUN_CASTER_REACH
		result.append({"centre":centre_camera,"extent":extent,"texel":texel,"range":depth_range,
			"axis":sun_camera,"u":across/extent,"v":-_source(y_godot)/extent,
			"transform":Transform3D(Basis(x_godot,y_godot,z_godot),_godot(centre_camera)/64.0+z_godot*depth_range/64.0)})
		inner=outer
	return result

func _prepare_sun(ownership: SubViewport, frame: Dictionary, camera_to_local: Basis, origin: Vector3) -> void:
	var cascades := sun_cascades(frame,camera_to_local,origin)
	var ready: bool=cascades.size()==sun_views.size()
	light_material.set_shader_parameter("sun_ready",ready)
	light_material.set_shader_parameter("shadow_mode",shadow_mode)
	if not ready: return
	last_cascades=cascades
	id_view.size=ownership.size
	id_mesh.mesh=ownership.mesh_node.mesh
	id_view.render_target_update_mode=SubViewport.UPDATE_ONCE
	var to_camera: Basis=camera_to_local.inverse()
	var up_camera: Vector3=(to_camera*Vector3(0,0,1)).normalized()
	var compatible: bool=RenderingServer.get_current_rendering_method()=="gl_compatibility"
	light_material.set_shader_parameter("sun_axis",cascades[0].axis)
	for index in cascades.size():
		var cascade: Dictionary=cascades[index]
		var camera: Camera3D=sun_cameras[index]
		camera.set_orthogonal(cascade.extent/64.0,0.05,2.0*cascade.range/64.0+0.1)
		camera.transform=cascade.transform
		# Transform notifications are deferred to the next flush; push it to
		# the renderer now, or a draw before that flush would use the previous
		# frame's sun frame (the depth and ID cameras never move, so they need
		# no such step).
		camera.force_update_transform()
		var material: ShaderMaterial=sun_materials[index]
		material.set_shader_parameter("source_ownership",id_view.get_texture())
		material.set_shader_parameter("source_origin",Vector2(frame.clip[0],frame.clip[1]))
		material.set_shader_parameter("source_dimensions",Vector2(frame.clip[2]-frame.clip[0]+1,frame.clip[3]-frame.clip[1]+1))
		material.set_shader_parameter("source_center",Vector2(float(frame.center[0]),float(frame.center[1])))
		material.set_shader_parameter("source_focal_pixels",float(frame.focal_pixels))
		material.set_shader_parameter("source_near",float(frame.get("near_raw",16.0)))
		material.set_shader_parameter("ids_compat",compatible)
		material.set_shader_parameter("up_camera",up_camera)
		material.set_shader_parameter("eye_height",origin.z)
		material.set_shader_parameter("sun_center",cascade.centre)
		material.set_shader_parameter("sun_axis",cascade.axis)
		material.set_shader_parameter("sun_range",cascade.range)
		sun_meshes[index].mesh=ownership.mesh_node.mesh
		light_material.set_shader_parameter("sun_map%d"%index,sun_views[index].get_texture())
		light_material.set_shader_parameter("sun_centre%d"%index,cascade.centre)
		light_material.set_shader_parameter("sun_u%d"%index,cascade.u)
		light_material.set_shader_parameter("sun_v%d"%index,cascade.v)
		light_material.set_shader_parameter("sun_range%d"%index,cascade.range)
		light_material.set_shader_parameter("sun_texel%d"%index,cascade.texel)
		sun_views[index].render_target_update_mode=SubViewport.UPDATE_ONCE

func prepare(ownership: SubViewport, frame: Dictionary, basis: Dictionary) -> bool:
	clear()
	if ownership.mesh_node.mesh==null or basis.is_empty() or ownership.size.x<1 or ownership.size.y<1: return false
	var position_value: Variant = basis.get("origin")
	if not position_value is Vector3: return false
	var position: Vector3 = position_value
	if not position.is_finite() or position.z<=0.0: return false
	var inverse_value: Variant = basis.get("inverse")
	if not inverse_value is Basis: return false
	var inverse_basis: Basis = inverse_value
	if not inverse_basis.is_finite(): return false
	var det: float = inverse_basis.determinant()
	if not is_finite(det) or absf(det)<=1e-6: return false
	var local: Dictionary = frame.duplicate(false)
	local.matrix_q14_columns = [16384,0,0,0,16384,0,0,0,16384]
	local.world_position_raw = [0,0,0]
	if Camera.apply(depth_camera,local,Vector3.ZERO)==Vector2i.ZERO: return false
	Camera.apply(id_camera,local,Vector3.ZERO)
	depth_view.size = ownership.size
	depth_mesh.mesh = ownership.mesh_node.mesh
	light_view.size = Vector2i(maxi(1, (ownership.size.x + 1) / 2), maxi(1, (ownership.size.y + 1) / 2))
	var origin_vec := Vector2(frame.clip[0], frame.clip[1])
	var dims_vec := Vector2(frame.clip[2] - frame.clip[0] + 1, frame.clip[3] - frame.clip[1] + 1)
	var center_vec := Vector2(float(frame.center[0]), float(frame.center[1]))
	var focal := float(frame.focal_pixels)
	var eye_h := float(position.z)
	var depth_tex := depth_view.get_texture()
	light_material.set_shader_parameter("source_depth",depth_tex)
	light_material.set_shader_parameter("source_origin",origin_vec)
	light_material.set_shader_parameter("source_dimensions",dims_vec)
	light_material.set_shader_parameter("source_center",center_vec)
	light_material.set_shader_parameter("source_focal_pixels",focal)
	light_material.set_shader_parameter("camera_to_local",inverse_basis)
	light_material.set_shader_parameter("eye_height",eye_h)
	light_material.set_shader_parameter("world_origin",position)
	light_material.set_shader_parameter("gap_ready",false)
	light_material.set_shader_parameter("tactical_sky_cobalt",0.0)
	shade_material.set_shader_parameter("source_depth",depth_tex)
	shade_material.set_shader_parameter("light_buffer",light_view.get_texture())
	shade_material.set_shader_parameter("source_origin",origin_vec)
	shade_material.set_shader_parameter("source_dimensions",dims_vec)
	shade_material.set_shader_parameter("source_center",center_vec)
	shade_material.set_shader_parameter("source_focal_pixels",focal)
	shade_material.set_shader_parameter("camera_to_local",inverse_basis)
	shade_material.set_shader_parameter("eye_height",eye_h)
	if shadow_mode==1: _prepare_sun(ownership,frame,inverse_basis,position)
	else: light_material.set_shader_parameter("shadow_mode",shadow_mode)
	# Immutable until the next paired prepare, exactly like the ownership mask.
	depth_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	light_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	shade.visible = true
	active = true
	return true
