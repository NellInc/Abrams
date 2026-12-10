extends SubViewport
## Same-frame source painter ownership. IDs are pass-local array indices only.
const SourceCommands = preload("res://scripts/pc_modern_source_commands.gd")
const Geometry = preload("res://scripts/pc_surface_geometry.gd")
const Camera = preload("res://scripts/pc_camera.gd")
const Colour = preload("res://scripts/pc_colour.gd")
const ShaderSource = preload("res://scripts/pc_modern_ownership.gdshader")
var mesh_node: MeshInstance3D
var camera: Camera3D
var object_count := 0
var triangle_count := 0
var _flags := PackedVector2Array()
var _vertices := PackedVector3Array()
var _colours := PackedVector2Array()
var _vert_count := 0
var _mesh := ArrayMesh.new()
## Counts published masks. prepare() rewrites the one reused mesh in place, so
## the mesh object no longer identifies a mask; a reader that caches against the
## mask (the cow visibility proof) keys on this instead.
var mesh_revision := 0
var _material := ShaderMaterial.new()
var last_ordered: Array = []
var last_triangles: Dictionary = {}
var last_round_runs: Dictionary = {}
const NO_LIGHT := 2.0
const INV_SCALE := 1.0 / 64.0

func _init() -> void:
	_material.shader = ShaderSource
	own_world_3d = true
	transparent_bg = true
	render_target_update_mode = SubViewport.UPDATE_DISABLED
	msaa_3d = Viewport.MSAA_DISABLED
	screen_space_aa = Viewport.SCREEN_SPACE_AA_DISABLED
	camera = Camera3D.new()
	add_child(camera)
	camera.make_current()
	mesh_node = MeshInstance3D.new()
	mesh_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	camera.add_child(mesh_node)

func clear() -> void:
	mesh_node.mesh = null
	_mesh.clear_surfaces()
	object_count = 0
	triangle_count = 0
	_vert_count = 0
	last_ordered.clear()
	last_triangles.clear()
	last_round_runs.clear()
	render_target_update_mode = SubViewport.UPDATE_DISABLED

# Authored effect alpha never extends ownership past the original sprite's
# opaque pixels, so it cannot conceal an actor the original left visible.
# _effect_art is ignored; it remains only until the draw pass stops passing it.
# light_classes (owner ID -> class) only labels UV2.y for the Tactical light's
# source-depth target; the ID mask ignores it. Absent owners, sprites, round
# commands are class 2: they neither cast nor receive (their depth is a fixed
# unprojection, not the original's). Pose overrides keep their owner's class.
func prepare(data: Dictionary, dimensions: Vector2i, _effect_art: RefCounted = null, protected_lines: Dictionary = {}, guarded_owners: Dictionary = {}, protected_surfaces: Dictionary = {}, pose_overrides: Dictionary = {}, light_classes: Dictionary = {}, cache_geometry: bool = false) -> bool:
	clear()
	if not data.get("camera") is Dictionary or not data.get("objects") is Array: return false
	var objects: Array = data.objects
	var obj_count := objects.size()
	if obj_count>65534 or dimensions.x<1 or dimensions.y<1: return false
	var frame: Dictionary = data.camera.duplicate(false)
	frame.matrix_q14_columns = [16384,0,0,0,16384,0,0,0,16384]
	frame.world_position_raw = [0,0,0]
	if Camera.apply(camera,frame,Vector3.ZERO)==Vector2i.ZERO: return false
	size = dimensions
	_vert_count = 0
	var vertices := _vertices
	var colours := _colours
	var compatible := RenderingServer.get_current_rendering_method()=="gl_compatibility"
	# Optional HQ coverage: byte 8 guards original nonterrain pixels, byte 64
	# preserves standalone lines. Default masks stay exact; rounds stay 255.
	var guarded_flag:float=Colour.input_color([0,0,8],compatible).b
	var line_flag:float=Colour.input_color([0,0,64],compatible).b
	var compat_lut: PackedFloat32Array = Colour.compatibility_inputs
	var inv_255 := 1.0 / 255.0
	if cache_geometry: last_ordered.resize(obj_count)
	for index in obj_count:
		var object: Dictionary = objects[index]
		var id: int = index+1
		var ordinary_flag:float=guarded_flag if id in guarded_owners else 0.0
		var shape_id := int(object.get("shape_index",-1))
		var surfaces:Dictionary=protected_surfaces.get(shape_id,{})
		var protected:Dictionary=protected_lines.get(shape_id,{})
		var light_class:float=float(light_classes.get(id,NO_LIGHT))
		var lo := id & 255
		var hi := (id >> 8) & 255
		var color := Vector2(compat_lut[lo], compat_lut[hi]) if compatible else Vector2(float(lo) * inv_255, float(hi) * inv_255)
		if id in pose_overrides:
			# One admitted replacement at exactly its original owner/painter slot.
			# Old standing polygons and round stamps never enter this mask.
			if cache_geometry: last_ordered[index] = []
			var override_row: Dictionary = pose_overrides[id]
			if override_row.has("packed_triangles"):
				add_packed_points(vertices,colours,override_row.packed_triangles,color,false,guarded_flag,light_class)
			else:
				add_points(vertices,colours,override_row.camera_triangles,color,false,guarded_flag,light_class)
			continue
		if object.get("sprite") is Dictionary:
			# Exactly the original opaque runs at this painter slot. Holes in an
			# authored redraw cannot reveal an actor the original sprite hid.
			for run: Dictionary in Geometry.sprite_runs(object.sprite,frame):
				var points: Array = []
				for point: Vector2 in run.points: points.append(Geometry.unproject(point,1024.0,frame))
				add_points(vertices,colours,Geometry.triangle_vertices(points,frame),color,false,ordinary_flag)
		var ordered := SourceCommands.ordered(object)
		if cache_geometry: last_ordered[index] = ordered
		var base_key := index << 16
		for item_idx in ordered.size():
			var item: Dictionary = ordered[item_idx]
			if item.kind=="round_form":
				var rruns := SourceCommands.round_runs(item.data,frame)
				if cache_geometry: last_round_runs[base_key | item_idx] = rruns
				for run: Dictionary in rruns:
					var points: Array=[]
					for point: Vector2 in run.points: points.append(Geometry.unproject(point,1024.0,frame))
					add_points(vertices,colours,Geometry.triangle_vertices(points,frame),color,true)
				continue
			var polygon: Dictionary=item.data
			var points: Array = polygon.camera_vertices
			if points.size()<2: continue
			var fill := int(polygon.get("fill_mode",0))!=0 and points.size()>=3
			var pid := int(polygon.get("primitive",-1))
			var surface_flag:float=line_flag if pid in surfaces else ordinary_flag
			if fill:
				var tris := Geometry.triangle_vertices(points,frame)
				if cache_geometry: last_triangles[base_key | item_idx] = tris
				add_points(vertices,colours,tris,color,false,surface_flag,light_class)
			if not fill or polygon.colors[0]!=polygon.colors[1]:
				var edges: int = points.size() if points.size()>2 else 1
				var flag:float=line_flag if not fill and pid in protected else surface_flag
				for edge in edges:
					add_points(vertices,colours,Geometry.line_vertices(points[edge],points[(edge+1)%points.size()],frame),color,false,flag,light_class)
	object_count = obj_count
	if _vert_count > 0:
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = _vertices if _vertices.size() == _vert_count else _vertices.slice(0, _vert_count)
		arrays[Mesh.ARRAY_TEX_UV] = _colours if _colours.size() == _vert_count else _colours.slice(0, _vert_count)
		arrays[Mesh.ARRAY_TEX_UV2] = _flags if _flags.size() == _vert_count else _flags.slice(0, _vert_count)
		_mesh.clear_surfaces()
		_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		_mesh.surface_set_material(0, _material)
		mesh_node.mesh = _mesh
	# The mask is immutable until the next paired prepare (including resize).
	# A dependent scene samples it after this one draw; cache hits retain it.
	mesh_revision += 1
	render_target_update_mode = SubViewport.UPDATE_ONCE
	return true

func _reserve(needed: int) -> void:
	if needed <= _vertices.size(): return
	var cap := maxi(needed, maxi(256, _vertices.size() * 2))
	_vertices.resize(cap)
	_colours.resize(cap)
	_flags.resize(cap)

func add_packed_points(_v: PackedVector3Array, _c: PackedVector2Array, points: PackedVector3Array, color: Vector2, command: bool = false, line_flag:float=0.0, light_class:float=NO_LIGHT) -> void:
	var n := points.size()
	if n == 0: return
	var base := _vert_count
	_vert_count = base + n
	_reserve(_vert_count)
	var flag_vec := Vector2(1.0 if command else line_flag, light_class)
	for i in n:
		var point: Vector3 = points[i]
		_vertices[base + i] = Vector3(point.x * INV_SCALE, point.z * INV_SCALE, -point.y * INV_SCALE)
		_colours[base + i] = color
		_flags[base + i] = flag_vec
	triangle_count += n / 3

func add_points(_v: PackedVector3Array, _c: PackedVector2Array, points: Array, color: Vector2, command: bool = false, line_flag:float=0.0, light_class:float=NO_LIGHT) -> void:
	var n := points.size()
	if n == 0: return
	var base := _vert_count
	_vert_count = base + n
	_reserve(_vert_count)
	var flag_vec := Vector2(1.0 if command else line_flag, light_class)
	for i in n:
		var point: Array = points[i]
		_vertices[base + i] = Vector3(float(point[0]) * INV_SCALE, float(point[2]) * INV_SCALE, -float(point[1]) * INV_SCALE)
		_colours[base + i] = color
		_flags[base + i] = flag_vec
	triangle_count += n / 3
