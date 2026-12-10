extends RefCounted
## Private component proof. Never changes a production mesh, material or pixel.
## The caller owns pre/postdraw ordering and all transport/visibility gates.
const Colour = preload("res://scripts/pc_colour.gd")
const VehicleShader = preload("res://scripts/pc_tactical_vehicles.gdshader")
const VehicleView = preload("res://scripts/pc_tactical_vehicle_view.gd")
const QUALIFIED_ENGINE: String = "ed1daf0bf"
const MAX_OWNERS: int = 4
const MAX_GROUPS: int = 32
const MAX_TRIANGLES: int = 32768
const MAX_PIXELS: int = 8388608
const CAMERA_PROPERTIES: Array[String] = ["projection", "fov", "size", "frustum_offset", "near", "far", "keep_aspect", "h_offset", "v_offset", "cull_mask"]
const RASTER_PROPERTIES: Array[String] = ["size", "msaa_3d", "screen_space_aa", "scaling_3d_scale", "use_taa", "use_debanding", "mesh_lod_threshold", "texture_mipmap_bias", "anisotropic_filtering_level", "use_occlusion_culling"]
var host: Node
var target: SubViewport
var camera: Camera3D
var pending: Dictionary = {}
var armed: Dictionary = {}
var admitted: Array[int] = []
var reads: int = 0
var renders: int = 0
var cache_hits: int = 0
var classify_count: int = 0
var last_read_usec: int = 0
var last_prepare_usec: int = 0
var last_before_usec: int = 0
var last_after_usec: int = 0
var last_classify_usec: int = 0
var failure: String = ""
var _nodes: Array[MeshInstance3D] = []
var _shader: Shader
var _shader_source: String = ""
var startup_warmup: Dictionary = {}
var _proof_key: Array = []
var _proof_mask: Image
var _proof_version: int = 0
var _classification_key: Array = []
var _classification_owners: Array[int] = []
var _serial: int = 0
var _clone_uniform_names: Array[Array] = []

func setup(parent: Node) -> void:
	host = parent

func stop() -> void:
	_serial += 1
	pending.clear(); armed.clear(); admitted.clear()
	_proof_key.clear(); _proof_mask = null
	_classification_key.clear(); _classification_owners.clear()
	_proof_version += 1
	if is_instance_valid(target): target.render_target_update_mode = SubViewport.UPDATE_DISABLED

func begin_packet() -> void:
	# No successful preparation of this packet means no postdraw admission.
	pending = {"clear": true}
	armed.clear()
	admitted.clear()
	if is_instance_valid(target): target.render_target_update_mode = SubViewport.UPDATE_DISABLED

func release() -> void:
	stop()
	if is_instance_valid(target): target.queue_free()
	target = null; camera = null; _nodes.clear(); _clone_uniform_names.clear(); _shader = null

func prewarm(assets: RefCounted, world: SubViewport) -> Dictionary:
	# Startup only, outside render callbacks and before the source bridge starts.
	# Working if: real tagged fragments execute in this isolated target while
	# live proof caches, source clocks, ownership and audio remain untouched.
	if DisplayServer.get_name() == "headless" or RenderingServer.get_current_rendering_method() != "gl_compatibility" or not str(Engine.get_version_info().get("hash", "")).begins_with(QUALIFIED_ENGINE):
		return {"ok":false,"skipped":true,"reason":"unqualified renderer"}
	if not is_instance_valid(world) or not is_instance_valid(assets) or not pending.is_empty() or not armed.is_empty() or _proof_mask != null:
		return {"ok":false,"skipped":true,"reason":"startup only"}
	var proof: RefCounted = self
	var started: int = Time.get_ticks_usec()
	var code: String = shader_variant(VehicleShader.code)
	if code.is_empty() or not assets.ready:return {"ok":false,"reason":"source shader/assets unavailable"}
	var selected: ArrayMesh
	for row: Dictionary in assets.cow_proof_groups.values():
		if int(row.cow_triangles)>0:selected=row.mesh;break
	if selected==null:return {"ok":false,"reason":"tagged vertex format unavailable"}
	var warm: RID = RenderingServer.viewport_create()
	var scenario: RID = RenderingServer.scenario_create()
	var camera: RID = RenderingServer.camera_create()
	RenderingServer.viewport_set_size(warm,64,64)
	RenderingServer.viewport_set_transparent_background(warm,true)
	RenderingServer.viewport_set_msaa_3d(warm,world.msaa_3d as RenderingServer.ViewportMSAA)
	RenderingServer.viewport_set_anisotropic_filtering_level(warm,world.anisotropic_filtering_level as RenderingServer.ViewportAnisotropicFiltering)
	RenderingServer.viewport_set_scenario(warm,scenario);RenderingServer.viewport_attach_camera(warm,camera)
	RenderingServer.camera_set_perspective(camera,75.0,0.25,2048.0)
	RenderingServer.viewport_set_update_mode(warm,RenderingServer.VIEWPORT_UPDATE_ALWAYS)
	RenderingServer.viewport_set_active(warm,true)
	var mask: Image = Image.create(1,1,false,Image.FORMAT_RGBA8);mask.fill(Color8(1,0,8,255))
	var ownership: Texture2D = ImageTexture.create_from_image(mask)
	proof._shader=Shader.new();proof._shader.code=code
	proof._shader_source=VehicleShader.code
	var material: ShaderMaterial = ShaderMaterial.new()
	var binder: Node3D = VehicleView.new()
	binder.bind_material(material,assets,157,1,ownership,{"inverse":Basis.IDENTITY,"origin":Vector3.ZERO})
	material.shader=proof._shader
	material.set_shader_parameter("source_group",true)
	material.set_shader_parameter("source_group_basis",Basis.IDENTITY)
	material.set_shader_parameter("source_group_origin",Vector3(350,1024,0))
	var input: Color = Colour.input_color([1,0,0],true)
	material.set_shader_parameter("cow_proof_owner",Vector2(input.r,input.g))
	var instance: RID = RenderingServer.instance_create()
	RenderingServer.instance_set_base(instance,selected.get_rid());RenderingServer.instance_set_scenario(instance,scenario)
	RenderingServer.instance_geometry_set_material_override(instance,material.get_rid())
	RenderingServer.instance_set_transform(instance,Transform3D.IDENTITY)
	RenderingServer.instance_set_custom_aabb(instance,AABB(Vector3(-100000,-100000,-100000),Vector3(200000,200000,200000)))
	RenderingServer.force_draw(false);RenderingServer.force_sync()
	var image: Image = RenderingServer.texture_2d_get(RenderingServer.viewport_get_texture(warm))
	var opaque: int = 0;var cow: int = 0;var clear_background: bool = false
	if image != null and not image.is_empty():
		clear_background=image.get_pixel(0,0)==Color(0,0,0,0)
		if image.get_format()!=Image.FORMAT_RGBA8:image.convert(Image.FORMAT_RGBA8)
		var bytes: PackedByteArray = image.get_data()
		for pixel: int in image.get_width()*image.get_height():
			if bytes[pixel*4+3]==255:
				opaque+=1
			# Resolved MSAA edge coverage still proves this opaque shader ran;
			# it is never a live ownership/witness rule or published mask.
			if bytes[pixel*4+3]>0 and bytes[pixel*4+2]>0:cow+=1
	RenderingServer.viewport_set_active(warm,false)
	RenderingServer.free_rid(instance);RenderingServer.free_rid(camera);RenderingServer.free_rid(warm);RenderingServer.free_rid(scenario)
	binder.free()
	startup_warmup = {"ok":clear_background and cow>0,"startup_usec":Time.get_ticks_usec()-started,"opaque_pixels":opaque,"cow_fragment_pixels":cow,"clear_background":clear_background,"dummy_mask_published":false,"live_proof_cache_empty":proof._proof_mask==null and proof.admitted.is_empty()}
	return startup_warmup

static func shader_variant(source: String) -> String:
	# Append after the entire production fragment, preserving every discard.
	# A changed semantic contract stays silent until deliberately reviewed.
	if source.count("void fragment() {") != 1 or source.count("void vertex() {") != 1 or source.contains("COLOR") or source.contains("ALPHA") or source.contains("DEPTH") or source.contains("TIME"):
		return ""
	if source.count("render_mode unshaded,cull_disabled,depth_draw_opaque,fog_disabled;") != 1:
		return ""
	var start: int = source.find("void fragment() {")
	var end: int = -1
	var depth: int = 0
	var in_comment: bool = false
	for index: int in range(source.find("{", start), source.length()):
		var character: String = source.substr(index, 1)
		if character == "\n": in_comment = false
		if source.substr(index, 2) == "//": in_comment = true
		if in_comment: continue
		# The reviewed shader has no block comments or string literals. A new
		# grammar shape needs review rather than guessed insertion placement.
		if source.substr(index, 2) == "/*" or character == '\"': return ""
		if character == "{": depth += 1
		elif character == "}":
			depth -= 1
			if depth == 0: end = index; break
	if end < 0 or not source.substr(end + 1).strip_edges().is_empty(): return ""
	var proof_fragment: String = source.substr(start, end - start)
	proof_fragment = proof_fragment.replace("void fragment() {", "void fragment() {\n    float cow_proof_z=FRAGCOORD.z;\n    float cow_proof_margin=2.0/65535.0+abs(dFdx(cow_proof_z))+abs(dFdy(cow_proof_z));")
	# Pinned Compatibility uses reversed GL_DEPTH24_STENCIL8 / GL_GEQUAL.
	# Move every cow sample away and every opaque noncow sample nearer. The
	# derivative allowance covers a full pixel, including all MSAA positions.
	proof_fragment += "    if(COLOR.r>0.5) {\n        if(cow_proof_z-cow_proof_margin<=0.0)discard;\n        DEPTH=cow_proof_z-cow_proof_margin;\n    } else DEPTH=min(cow_proof_z+cow_proof_margin,1.0);\n    ALBEDO=vec3(cow_proof_owner,COLOR.r);\n}"
	return (source.substr(0, start) + proof_fragment).replace("void vertex() {", "uniform vec2 cow_proof_owner;\n\nvoid vertex() {")

static func camera_key(live: Camera3D) -> Array:
	if not is_instance_valid(live) or not live.is_inside_tree(): return []
	var result: Array = [live, live.global_transform, live.get_camera_transform(), live.get_camera_projection(), live.current, live.attributes, live.compositor]
	for property: String in CAMERA_PROPERTIES: result.append(live.get(property))
	return result

static func raster_key(world: SubViewport) -> Array:
	if not is_instance_valid(world): return []
	var result: Array = [world]
	for property: String in RASTER_PROPERTIES: result.append(world.get(property))
	return result

static func mesh_key(mesh: ArrayMesh) -> Array:
	if not is_instance_valid(mesh): return []
	var result: Array = [mesh, mesh.get_surface_count(), mesh.get_aabb()]
	for index: int in mesh.get_surface_count():
		result.append([mesh.surface_get_primitive_type(index), mesh.surface_get_array_len(index),
			mesh.surface_get_array_index_len(index), mesh.surface_get_format(index), mesh.surface_get_material(index)])
	return result

static func _proof_size(world_size: Vector2i) -> Vector2i:
	if world_size.x <= 640 and world_size.y <= 400:
		return world_size
	var scale := minf(640.0 / float(world_size.x), 400.0 / float(world_size.y))
	return Vector2i(maxi(1, roundi(float(world_size.x) * scale)), maxi(1, roundi(float(world_size.y) * scale)))

static func ownership_key(ownership: SubViewport) -> Array:
	if not is_instance_valid(ownership): return []
	var node: MeshInstance3D = ownership.get("mesh_node") as MeshInstance3D
	var source_camera: Camera3D = ownership.get("camera") as Camera3D
	if not is_instance_valid(node) or node.mesh == null or not node.is_visible_in_tree(): return []
	# prepare() rewrites one reused owner mesh in place and counts each published
	# mask. The count makes every prepare a new identity, so a repainted mask of
	# the same shape cannot turn a cached proof into authority.
	return [ownership, ownership.size, ownership.get("object_count"), ownership.get("mesh_revision"), mesh_key(node.mesh as ArrayMesh), node.global_transform, node.layers,
		node.visible, node.material_override, camera_key(source_camera)]

static func snapshot_key(snapshot: Dictionary) -> Array:
	var result: Array = [snapshot.get("assets"), snapshot.get("revision"), snapshot.get("owners", []).duplicate(), snapshot.get("triangles")]
	for row: Dictionary in snapshot.get("groups", []):
		result.append([row.owner, row.group, mesh_key(row.mesh), mesh_key(row.proof_mesh), row.shader_code,
			row.uniforms.duplicate(true), row.global_transform, row.custom_aabb, row.layers, row.priority])
	return result

static func snapshot_supported(snapshot: Dictionary) -> bool:
	var raw_ok: Variant = snapshot.get("ok")
	if not (raw_ok is bool and bool(raw_ok)): return false
	var raw_owners: Variant = snapshot.get("owners")
	var raw_groups: Variant = snapshot.get("groups")
	var raw_total: Variant = snapshot.get("triangles")
	if not raw_owners is Array or not raw_groups is Array or not raw_total is int: return false
	var owners: Array = raw_owners
	var groups: Array = raw_groups
	var total_triangles: int = raw_total
	if owners.is_empty() or owners.size() > MAX_OWNERS or groups.is_empty() or groups.size() > MAX_GROUPS: return false
	if total_triangles < 1 or total_triangles > MAX_TRIANGLES: return false
	var allowed_owners: Dictionary = {}
	for raw_id: Variant in owners:
		if not raw_id is int: return false
		var candidate_id: int = raw_id
		if candidate_id < 1 or candidate_id > 65534: return false
		allowed_owners[candidate_id] = true
	var seen_cow: Dictionary = {}
	var triangles: int = 0
	for raw_row: Variant in groups:
		if not raw_row is Dictionary: return false
		var row: Dictionary = raw_row
		var raw_owner: Variant = row.get("owner")
		if not raw_owner is int: return false
		var owner_id: int = raw_owner
		if not allowed_owners.has(owner_id): return false
		var raw_uniforms: Variant = row.get("uniforms")
		if not raw_uniforms is Dictionary or not row.get("proof_mesh") is ArrayMesh or not row.get("mesh") is ArrayMesh: return false
		var uniforms: Dictionary = raw_uniforms
		var raw_source_group: Variant = uniforms.get("source_group")
		var raw_piecewise: Variant = uniforms.get("source_piecewise", false)
		var raw_round: Variant = uniforms.get("source_round", false)
		var raw_strict: Variant = uniforms.get("strict_source_coverage")
		var raw_instance_owner: Variant = uniforms.get("instance_owner")
		if not (raw_source_group is bool and bool(raw_source_group)): return false
		if not (raw_piecewise is bool and not bool(raw_piecewise)): return false
		if not (raw_round is bool and not bool(raw_round)): return false
		if not (raw_strict is bool and bool(raw_strict)): return false
		if not (raw_instance_owner is float or raw_instance_owner is int) or float(raw_instance_owner) != float(owner_id): return false
		if not uniforms.get("source_group_basis") is Basis or not uniforms.get("source_group_origin") is Vector3 or not row.get("global_transform") is Transform3D: return false
		var raw_priority: Variant = row.get("priority")
		var raw_tris: Variant = row.get("triangles")
		if not raw_priority is int or int(raw_priority) != 0 or not raw_tris is int or int(raw_tris) <= 0: return false
		triangles += int(raw_tris)
		var raw_group: Variant = row.get("group")
		var raw_cow: Variant = row.get("cow_triangles", 0)
		if not raw_group is int or not raw_cow is int: return false
		if int(raw_group) == 28745 and int(raw_cow) > 0: seen_cow[owner_id] = true
	if triangles != total_triangles: return false
	for raw_id: Variant in owners:
		if not raw_id is int or not seen_cow.has(int(raw_id)): return false
	return true

func prepare(snapshot: Dictionary, world: SubViewport, live_camera: Camera3D, ownership: SubViewport, ui: Image, clip: Array, frame: int, epoch: int, current: Callable, guard: Callable = Callable()) -> bool:
	var started: int = Time.get_ticks_usec()
	pending.clear(); armed.clear(); admitted.clear()
	if is_instance_valid(target): target.render_target_update_mode = SubViewport.UPDATE_DISABLED
	if not is_instance_valid(host) or not current.is_valid() or (guard.is_valid() and not guard.call()) or current.call() != [frame, epoch]: return _deny("closed source/transport gate")
	if (RenderingServer.get_current_rendering_method() != "gl_compatibility" or not str(Engine.get_version_info().get("hash", "")).begins_with(QUALIFIED_ENGINE)) or not snapshot_supported(snapshot): return _deny("unsupported component submission")
	var view: Node = snapshot.get("view") as Node
	if not is_instance_valid(view) or not view.has_method("cow_proof_snapshot_valid") or not view.cow_proof_snapshot_valid(snapshot): return _deny("stale actual submission")
	if not is_instance_valid(world) or not is_instance_valid(live_camera) or live_camera.get_viewport() != world or world.get_camera_3d() != live_camera: return _deny("unmatched world camera")
	if world.size.x < 1 or world.size.y < 1 or world.size.x * world.size.y > MAX_PIXELS or world.scaling_3d_scale != 1.0 or world.use_taa or world.use_debanding or world.use_occlusion_culling or live_camera.attributes != null or live_camera.compositor != null: return _deny("unsupported raster/camera")
	if not valid_ui(ui) or not valid_clip(clip): return _deny("missing original UI/clip")
	var owner_inputs: Array = ownership_key(ownership)
	if owner_inputs.is_empty() or ownership.size != world.size: return _deny("unmatched original ownership")
	var proof_size: Vector2i = _proof_size(world.size)
	var token: Dictionary = {"snapshot": snapshot.duplicate(true), "world": world, "camera": live_camera, "ownership": ownership, "ui": ui.get_data(), "ui_image": ui,
		"clip": clip.duplicate(), "size": proof_size, "selected": snapshot.owners.duplicate(), "frame": frame, "epoch": epoch,
		"current": current, "guard": guard, "serial": _serial, "camera_key": camera_key(live_camera), "raster_key": raster_key(world),
		"owner_key": owner_inputs, "submission_key": snapshot_key(snapshot)}
	# Source time remains an observation validity gate, never a render input.
	# Working if: advancing identical packets reuse proof only after fresh
	# pre/postdraw frame checks; changed clip, epoch or consumed inputs rerender.
	token.proof_key = [epoch, token.clip, token.camera_key, token.raster_key, token.owner_key, token.submission_key]
	if _proof_mask != null and token.proof_key == _proof_key:
		token.reuse_mask = _proof_mask
	else:
		if not _build(token): return _deny("unrecognized production shader/material")
		target.render_target_update_mode = SubViewport.UPDATE_ONCE
	token.private_key = _private_key()
	pending = token
	failure = ""
	last_prepare_usec = Time.get_ticks_usec() - started
	return true

func _deny(reason: String) -> bool:
	stop(); failure = reason
	return false

func valid_token(token: Dictionary) -> bool:
	if token.is_empty() or token.has("clear") or int(token.get("serial", -1)) != _serial: return false
	var current: Callable = token.current
	var guard: Callable = token.guard
	if not current.is_valid() or current.call() != [token.frame, token.epoch] or (guard.is_valid() and not guard.call()): return false
	var view: Node = token.snapshot.get("view") as Node
	if not is_instance_valid(view) or not view.cow_proof_snapshot_valid(token.snapshot) or not _canonical_nodes(token.snapshot): return false
	if not valid_ui(token.ui_image) or token.ui_image.get_data() != token.ui or _private_key() != token.private_key: return false
	return camera_key(token.camera) == token.camera_key and raster_key(token.world) == token.raster_key and ownership_key(token.ownership) == token.owner_key and snapshot_key(token.snapshot) == token.submission_key

func before_draw() -> void:
	if pending.is_empty(): return
	var started: int = Time.get_ticks_usec()
	if not valid_token(pending): stop(); return
	if not pending.has("reuse_mask") and (not is_instance_valid(target) or target.render_target_update_mode != SubViewport.UPDATE_ONCE): stop(); return
	armed = pending; pending = {}
	if not armed.has("reuse_mask"): renders += 1
	last_before_usec = Time.get_ticks_usec() - started

func after_draw() -> void:
	if armed.is_empty(): return
	var began: int = Time.get_ticks_usec()
	var token: Dictionary = armed
	armed = {}
	if not valid_token(token): stop(); return
	var mask: Image
	if token.has("reuse_mask"):
		if token.reuse_mask != _proof_mask or token.proof_key != _proof_key: stop(); return
		mask = _proof_mask; cache_hits += 1; last_read_usec = 0
	else:
		var started: int = Time.get_ticks_usec()
		mask = target.get_texture().get_image()
		_proof_version += 1
		reads += 1; last_read_usec = Time.get_ticks_usec() - started
	if mask == null or mask.get_size() != token.size: stop(); return
	var classification_key: Array = [mask, _proof_version, token.ui, token.selected, token.clip]
	if classification_key == _classification_key:
		admitted.assign(_classification_owners)
		last_classify_usec = 0
	else:
		var classification: int = Time.get_ticks_usec()
		admitted = visible_owners(mask, token)
		last_classify_usec = Time.get_ticks_usec() - classification
		classify_count += 1
		_classification_key = classification_key.duplicate(true)
		_classification_owners.assign(admitted)
	_proof_key = token.proof_key.duplicate(true)
	_proof_mask = mask
	last_after_usec = Time.get_ticks_usec() - began

static func _canonical_nodes(snapshot: Dictionary) -> bool:
	var raw_groups: Variant = snapshot.get("groups")
	if not raw_groups is Array: return false
	for raw_row: Variant in raw_groups:
		if not raw_row is Dictionary: return false
		var row: Dictionary = raw_row
		var raw_node: Variant = row.get("node")
		var raw_material: Variant = row.get("material")
		if not raw_node is MeshInstance3D or not raw_material is ShaderMaterial: return false
		var live: MeshInstance3D = raw_node
		var material: ShaderMaterial = raw_material
		var raw_shader: Variant = row.get("shader")
		var raw_shader_code: Variant = row.get("shader_code")
		if not is_instance_valid(live) or not is_instance_valid(material) or not raw_shader is Shader or raw_shader != VehicleShader or not raw_shader_code is String or String(raw_shader_code) != VehicleShader.code: return false
		if material.next_pass != null or live.material_overlay != null or live.transparency != 0.0 or live.visibility_range_begin != 0.0 or live.visibility_range_end != 0.0 or live.sorting_offset != 0.0: return false
		for surface: int in live.get_surface_override_material_count():
			if live.get_surface_override_material(surface) != null: return false
	return true

func _private_key() -> Array:
	if not is_instance_valid(target) or not is_instance_valid(camera): return []
	var result: Array = [raster_key(target), camera_key(camera), target.own_world_3d, target.transparent_bg, target.render_target_clear_mode, _shader.code]
	for index: int in _nodes.size():
		var node: MeshInstance3D = _nodes[index]
		var material: ShaderMaterial = node.material_override as ShaderMaterial
		if not is_instance_valid(material): return []
		var uniforms: Dictionary = {}
		for uniform: String in _clone_uniform_names[index]: uniforms[uniform] = material.get_shader_parameter(uniform)
		result.append([node, node.mesh, node.global_transform, node.custom_aabb, node.layers, node.visible, material, material.shader, material.render_priority, material.next_pass, uniforms.duplicate(true)])
	return result

func _build(token: Dictionary) -> bool:
	var code: String = VehicleShader.code
	var variant: String = shader_variant(code)
	if variant.is_empty() or not _canonical_nodes(token.snapshot): return false
	if _shader == null or _shader_source != code:
		_shader = Shader.new(); _shader.code = variant; _shader_source = code
	if not is_instance_valid(target):
		target = SubViewport.new(); target.name = "PrivateCowComponentProof"
		target.own_world_3d = true; target.transparent_bg = true
		target.render_target_update_mode = SubViewport.UPDATE_DISABLED
		target.render_target_clear_mode = SubViewport.CLEAR_MODE_ALWAYS
		host.add_child(target)
		camera = Camera3D.new(); target.add_child(camera); camera.make_current()
		var neutral: Environment = Environment.new()
		neutral.background_mode = Environment.BG_COLOR
		neutral.background_color = Color(0, 0, 0, 0)
		camera.environment = neutral
	for property: String in RASTER_PROPERTIES: target.set(property, token.world.get(property))
	target.size = token.size
	target.msaa_3d = Viewport.MSAA_DISABLED
	for property: String in CAMERA_PROPERTIES: camera.set(property, token.camera.get(property))
	camera.global_transform = token.camera.global_transform
	var index: int = 0
	for row: Dictionary in token.snapshot.groups:
		if index == _nodes.size():
			var node: MeshInstance3D = MeshInstance3D.new()
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			target.add_child(node); _nodes.append(node); _clone_uniform_names.append([])
		var node: MeshInstance3D = _nodes[index]
		node.mesh = row.proof_mesh; node.global_transform = row.global_transform
		node.custom_aabb = row.custom_aabb; node.layers = row.layers; node.visible = true
		var clone: ShaderMaterial = node.material_override as ShaderMaterial
		if clone == null:
			clone = ShaderMaterial.new()
			node.material_override = clone
		else:
			for old_uniform: String in _clone_uniform_names[index]:
				if old_uniform != "cow_proof_owner" and not row.uniforms.has(old_uniform):
					clone.set_shader_parameter(old_uniform, null)
		if clone.shader != _shader:
			clone.shader = _shader
		clone.render_priority = row.priority
		for uniform: String in row.uniforms: clone.set_shader_parameter(uniform, row.uniforms[uniform])
		var owner_colour: Color = Colour.input_color([row.owner & 255, (row.owner >> 8) & 255, 0], true)
		clone.set_shader_parameter("cow_proof_owner", Vector2(owner_colour.r, owner_colour.g))
		_clone_uniform_names[index] = row.uniforms.keys()
		_clone_uniform_names[index].append("cow_proof_owner")
		index += 1
	for unused: int in range(index, _nodes.size()): _nodes[unused].visible = false
	return true

static func valid_ui(ui: Image) -> bool:
	if ui == null or ui.get_size() != Vector2i(320, 200) or ui.get_format() != Image.FORMAT_L8: return false
	var bits: PackedByteArray = ui.get_data()
	return bits.size() == 64000 and bits.count(0) + bits.count(255) == 64000

static func valid_clip(clip: Array) -> bool:
	if clip.size() != 4: return false
	for value: Variant in clip:
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)): return false
	return clip[0] >= 0 and clip[1] >= 0 and clip[2] < 320 and clip[3] < 200 and clip[2] >= clip[0] and clip[3] >= clip[1]

static func visible_owners(mask: Image, token: Dictionary) -> Array[int]:
	var found: Array[int] = []
	if mask == null or mask.is_empty() or mask.get_format() != Image.FORMAT_RGBA8: return found
	var raw_size: Variant = token.get("size")
	var raw_clip: Variant = token.get("clip")
	var raw_ui: Variant = token.get("ui")
	if not raw_size is Vector2i or not raw_clip is Array or not raw_ui is PackedByteArray: return found
	var clip: Array = raw_clip
	if mask.get_size() != raw_size or not valid_clip(clip): return found
	var ui: PackedByteArray = raw_ui
	if ui.size() != 64000 or ui.count(0) + ui.count(255) != 64000 or not token.get("selected") is Array: return found
	var extent: Vector2 = Vector2(clip[2] - clip[0] + 1, clip[3] - clip[1] + 1)
	var bytes: PackedByteArray = mask.get_data()
	var witnesses: Dictionary = {}
	# A native RGB conversion/search skips all noncow pixels without dropping
	# any eligible WORLD sample. Search only a private copy: owner byte255 is
	# merely a search hit and never a component witness. Original RGBA bytes
	# still decide exact owner, alpha and every 3x3 interior test.
	var dimensions: Vector2i = mask.get_size()
	var searchable: Image = mask.duplicate() as Image
	searchable.premultiply_alpha() # erase irrelevant transparent RGB before search
	searchable.convert(Image.FORMAT_RGB8)
	var rgb: PackedByteArray = searchable.get_data()
	var cursor: int = 0
	var search_hits: int = 0
	var base_bytes: int = dimensions.x * dimensions.y * 3
	while cursor < base_bytes:
		var hit: int = rgb.find(255, cursor)
		if hit < 0 or hit >= base_bytes: break
		search_hits += 1
		# Bounded fail-closed work even when owner bytes collide with tag255.
		if search_hits > 8192: return found
		cursor = hit + 1
		if hit % 3 != 2: continue
		var pixel: int = hit / 3
		var x: int = pixel % dimensions.x
		var y: int = pixel / dimensions.x
		var at: int = (y * dimensions.x + x) * 4
		if bytes[at + 2] != 255 or bytes[at + 3] != 255: continue
		var id: int = bytes[at] + (bytes[at + 1] << 8)
		if id == 0 or id not in token.selected or id in found or _interior_owner(bytes, dimensions, Vector2i(x, y)) != id: continue
		var source: Vector2i = Vector2i(int(clip[0]) + floori((x + 0.5) * extent.x / dimensions.x), int(clip[1]) + floori((y + 0.5) * extent.y / dimensions.y))
		# Never clamp an out-of-bounds source/UI neighbourhood into authority.
		if source.x < 1 or source.y < 1 or source.x > 318 or source.y > 198: continue
		var clear_ui: bool = true
		for dy: int in range(-1, 2):
			for dx: int in range(-1, 2):
				if ui[(source.y + dy) * 320 + source.x + dx] != 0: clear_ui = false; break
			if not clear_ui: break
		if not clear_ui: continue
		if id not in witnesses: witnesses[id] = []
		for previous: Vector2i in witnesses[id]:
			if Vector2(previous).distance_squared_to(Vector2(x, y)) >= 16.0:
				found.append(id)
				if found.size() == token.selected.size(): return found
				break
		# Before success all witnesses lie within <4 pixels of one another,
		# bounding this retained set independently of target dimensions.
		if id not in found: witnesses[id].append(Vector2i(x, y))
	return found

static func _interior_owner(bytes: PackedByteArray, dimensions: Vector2i, pixel: Vector2i) -> int:
	if pixel.x < 1 or pixel.y < 1 or pixel.x >= dimensions.x - 1 or pixel.y >= dimensions.y - 1: return 0
	var at: int = (pixel.y * dimensions.x + pixel.x) * 4
	var id: int = bytes[at] + (bytes[at + 1] << 8)
	if id == 0: return 0
	for dy: int in range(-1, 2):
		for dx: int in range(-1, 2):
			var offset: int = ((pixel.y + dy) * dimensions.x + pixel.x + dx) * 4
			if bytes[offset] + (bytes[offset + 1] << 8) != id or bytes[offset + 2] != 255 or bytes[offset + 3] != 255: return 0
	return id
