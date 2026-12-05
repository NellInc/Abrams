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
# Light classes carried in the ownership mesh's UV2.y.
const STATIC_CASTER := 0.0
const TERRAIN := 1.0
const NO_LIGHT := 2.0
const ACTOR := 3.0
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

func clear() -> void:
	active = false
	shade.visible = false
	depth_mesh.mesh = null
	depth_view.render_target_update_mode = SubViewport.UPDATE_DISABLED
	light_view.render_target_update_mode = SubViewport.UPDATE_DISABLED

static func _exact_int(value: Variant) -> bool:
	return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value))

static func _truthy(value: Variant, fallback: bool) -> bool:
	if value is bool: return value
	if value is int or value is float: return is_finite(float(value)) and float(value)!=0.0
	return fallback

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
			result[index+1] = TERRAIN if assets.is_terrain(object) else STATIC_CASTER
	return result

## Daylight is the observed blue-sky/green-ground horizon; thermal and other
## palettes keep their preceding Tactical rendering.
static func daylight(data: Dictionary) -> bool:
	var background: Variant = data.get("background")
	if not background is Dictionary or background.get("kind","")!="horizon": return false
	var colours: Variant = background.get("colors")
	return colours is Array and colours.size()==2 and _exact_int(colours[0]) and _exact_int(colours[1]) and int(colours[0])==5 and int(colours[1])==8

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
	shade_material.set_shader_parameter("source_depth",depth_tex)
	shade_material.set_shader_parameter("light_buffer",light_view.get_texture())
	shade_material.set_shader_parameter("source_origin",origin_vec)
	shade_material.set_shader_parameter("source_dimensions",dims_vec)
	shade_material.set_shader_parameter("source_center",center_vec)
	shade_material.set_shader_parameter("source_focal_pixels",focal)
	shade_material.set_shader_parameter("camera_to_local",inverse_basis)
	shade_material.set_shader_parameter("eye_height",eye_h)
	# Immutable until the next paired prepare, exactly like the ownership mask.
	depth_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	light_view.render_target_update_mode = SubViewport.UPDATE_ONCE
	shade.visible = true
	active = true
	return true
