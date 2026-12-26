extends RefCounted
## Lazy-loaded multi-tier Tripo H3.5 tactical model pack (`local-art/pc-tactical-tripo-v1/`).
## Tiers: 0 = Standard (incumbent 8k), 1 = High (45k · 2K), 2 = Ultra (100k · 4K), 3 = Maximum (300k · 8K).
const TripoOpaqueShader = preload("res://scripts/pc_tactical_tripo.gdshader")
const PACK_REL := "local-art/pc-tactical-tripo-v1"
const TIER_IDS := ["", "high", "ultra", "max"]
const QUALITY_NAMES := ["Standard (8k)", "High (45k · 2K)", "Ultra (100k · 4K)", "Maximum (300k · 8K)"]
const QUALITY_TOOLTIPS := [
	"Classic 8k-tri models and shared 4K texture banks (lowest VRAM, Web-safe).",
	"Tripo H3.5 45k-tri models with 2K PBR maps (~250 MB active VRAM).",
	"Tripo H3.5 100k-tri models with 4K albedo and 2K PBR (~700 MB active VRAM).",
	"Tripo H3.5 300k-tri models with 8K albedo and 4K PBR (lazy-loaded per mission; for high-VRAM systems)."
]
const CACHE_LIMITS := {1: 28, 2: 18, 3: 10}
const COW_GRASS_Z_DOS := 15.17 # 0.237m Tripo Farm grass height * 64 DOS units

var pack_dir := ""
var available := false
var available_tiers: Array[int] = [0]
var quality := 0
var revision := 0
var shapes_meta: Dictionary = {} # shape_int -> dict
var _cache: Dictionary = {}      # shape_int -> loaded shape record
var _lru: Array[int] = []
var _glass_shader: Shader
var _cow_mesh: ArrayMesh
var _cow_albedo: Texture2D
var _cow_loaded := false

func clear_cache() -> void:
	_cache.clear()
	_lru.clear()

func glass_shader() -> Shader:
	if _glass_shader == null:
		_glass_shader = Shader.new()
		_glass_shader.code = TripoOpaqueShader.code.replace("depth_draw_opaque", "depth_draw_never")
	return _glass_shader

func load_manifest(root: String) -> bool:
	clear_cache()
	shapes_meta.clear()
	available = false
	available_tiers = [0]
	pack_dir = root.path_join(PACK_REL)
	# Web builds keep the 2 GiB WASM heap on Standard unless explicitly bundled.
	if OS.has_feature("web"):
		return false
	var mf_path := pack_dir.path_join("manifest.json")
	if not FileAccess.file_exists(mf_path):
		return false
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(mf_path))
	if not parsed is Dictionary or int(parsed.get("schema", 0)) != 1 or not parsed.get("shapes") is Dictionary:
		return false
	for k in parsed.shapes:
		var sid := int(str(k))
		var row: Variant = parsed.shapes[k]
		if row is Dictionary and row.get("align") is Dictionary and row.get("tiers") is Dictionary:
			shapes_meta[sid] = row
	if shapes_meta.is_empty():
		return false
	# Verify at least one file exists per advertised tier so UI only enables real tiers.
	var sample: Dictionary = shapes_meta.values()[0]
	for lvl in [1, 2, 3]:
		var tid: String = TIER_IDS[lvl]
		if sample.tiers.has(tid) and FileAccess.file_exists(pack_dir.path_join(str(sample.tiers[tid].file))):
			available_tiers.append(lvl)
	available = available_tiers.size() > 1
	if quality not in available_tiers:
		quality = 0
	return available

func set_quality(level: int) -> bool:
	var target := level if level in available_tiers else 0
	if target == quality:
		return false
	quality = target
	clear_cache()
	revision += 1
	return true

func has_shape(shape: int) -> bool:
	return available and quality > 0 and shapes_meta.has(shape)

static func _basis_from_cols(cols: Array) -> Basis:
	return Basis(
		Vector3(float(cols[0][0]), float(cols[0][1]), float(cols[0][2])),
		Vector3(float(cols[1][0]), float(cols[1][1]), float(cols[1][2])),
		Vector3(float(cols[2][0]), float(cols[2][1]), float(cols[2][2]))
	)

static func _ensure_mipmaps(tex: Texture2D) -> Texture2D:
	if tex == null:
		return null
	var img := tex.get_image()
	if img == null or img.is_empty():
		return tex
	if not img.has_mipmaps():
		img.generate_mipmaps()
		return ImageTexture.create_from_image(img)
	return tex

func get_shape(shape: int) -> Dictionary:
	if not has_shape(shape):
		return {}
	if _cache.has(shape):
		_lru.erase(shape)
		_lru.append(shape)
		return _cache[shape]
	var meta: Dictionary = shapes_meta[shape]
	var canonical := int(meta.get("alias_of", shape))
	if canonical != shape and _cache.has(canonical):
		_lru.erase(canonical)
		_lru.append(canonical)
		return _cache[canonical]
	var tid: String = TIER_IDS[quality]
	if not meta.tiers.has(tid):
		return {}
	var glb_path := pack_dir.path_join(str(meta.tiers[tid].file))
	if not FileAccess.file_exists(glb_path):
		return {}

	var doc := GLTFDocument.new()
	var state := GLTFState.new()
	var err := doc.append_from_file(glb_path, state)
	if err != OK:
		return {}
	var root_node: Node = doc.generate_scene(state)
	if root_node == null:
		return {}

	var align: Dictionary = meta.align
	var align_basis := _basis_from_cols(align.dos_basis_cols)
	var align_normal_basis := align_basis.inverse().transposed()
	var align_origin := Vector3(float(align.dos_origin[0]), float(align.dos_origin[1]), float(align.dos_origin[2]))
	var dos_z_range := Vector2(float(align.dos_z_range[0]), float(align.dos_z_range[1]))

	var parts: Array[Dictionary] = []
	var total_tris := 0
	var tex_dedup: Dictionary = {}
	_collect_parts(root_node, Transform3D.IDENTITY, parts, tex_dedup)
	root_node.free()
	for p in parts:
		total_tris += int(p.triangles)
	if parts.is_empty():
		return {}

	# Compute DOS-space AABB across all parts (used by Range/Cover grounding & framing)
	var aabb := AABB()
	var first_aabb := true
	for p in parts:
		var ma: AABB = p.mesh.get_aabb()
		var t_local: Transform3D = p.rest_transform
		for ix in 2:
			for iy in 2:
				for iz in 2:
					var c := Vector3(
						ma.position.x + (ma.size.x if ix == 1 else 0.0),
						ma.position.y + (ma.size.y if iy == 1 else 0.0),
						ma.position.z + (ma.size.z if iz == 1 else 0.0)
					)
					var dp := align_origin + align_basis * (t_local * c)
					if first_aabb:
						aabb = AABB(dp, Vector3.ZERO)
						first_aabb = false
					else:
						aabb = aabb.expand(dp)

	var record := {
		"shape": canonical,
		"tier": tid,
		"parts": parts,
		"triangles": total_tris,
		"align_basis": align_basis,
		"align_normal_basis": align_normal_basis,
		"align_origin": align_origin,
		"dos_z_range": dos_z_range,
		"dos_aabb": aabb,
		"has_cabin": canonical in [137, 141, 143, 163],
	}
	var limit: int = int(CACHE_LIMITS.get(quality, 16))
	while _lru.size() >= limit:
		var evict: int = _lru.pop_front()
		_cache.erase(evict)
	_cache[canonical] = record
	_lru.append(canonical)
	return record

func _collect_parts(node: Node, parent_xf: Transform3D, out: Array[Dictionary], tex_dedup: Dictionary) -> void:
	var xf := parent_xf
	if node is Node3D:
		xf = parent_xf * (node as Node3D).transform
	if node is MeshInstance3D:
		var mi := node as MeshInstance3D
		var mesh := mi.mesh
		if mesh != null and mesh.get_surface_count() > 0:
			var tris := 0
			var surfaces: Array[Dictionary] = []
			for s in mesh.get_surface_count():
				var arrs := mesh.surface_get_arrays(s)
				var idx_arr: PackedInt32Array = arrs[Mesh.ARRAY_INDEX] if arrs.size() > Mesh.ARRAY_INDEX and arrs[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
				var v_arr: PackedVector3Array = arrs[Mesh.ARRAY_VERTEX] if arrs.size() > Mesh.ARRAY_VERTEX and arrs[Mesh.ARRAY_VERTEX] != null else PackedVector3Array()
				tris += (idx_arr.size() / 3) if not idx_arr.is_empty() else (v_arr.size() / 3)
				var smat := mesh.surface_get_material(s)
				var mat_info := {
					"albedo_tex": null,
					"normal_tex": null,
					"orm_tex": null,
					"base_color": Color(1, 1, 1, 1),
					"roughness": 0.85,
					"metallic": 0.0,
					"is_glass": false,
				}
				if smat is BaseMaterial3D:
					var bm := smat as BaseMaterial3D
					mat_info.base_color = bm.albedo_color
					mat_info.roughness = bm.roughness
					mat_info.metallic = bm.metallic
					mat_info.is_glass = bm.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
					for pair in [["albedo_tex", bm.albedo_texture], ["normal_tex", bm.normal_texture], ["orm_tex", bm.roughness_texture if bm.roughness_texture != null else bm.metallic_texture]]:
						var t: Texture2D = pair[1]
						if t != null:
							var tid_k := t.get_instance_id()
							if not tex_dedup.has(tid_k):
								tex_dedup[tid_k] = _ensure_mipmaps(t)
							mat_info[pair[0]] = tex_dedup[tid_k]
					# The mesh's own material takes the same pictures. The import's, which
					# have no smaller versions, then leave graphics memory.
					if mat_info.albedo_tex != null: bm.albedo_texture = mat_info.albedo_tex
					if mat_info.normal_tex != null: bm.normal_texture = mat_info.normal_tex
					if mat_info.orm_tex != null:
						bm.roughness_texture = mat_info.orm_tex
						bm.metallic_texture = mat_info.orm_tex
				surfaces.append(mat_info)
			out.append({
				"name": str(mi.name),
				"mesh": mesh,
				"rest_transform": xf,
				"surfaces": surfaces,
				"triangles": tris,
			})
	for child in node.get_children():
		_collect_parts(child, xf, out, tex_dedup)

func bind_surface_material(mat: ShaderMaterial, sinfo: Dictionary, record: Dictionary, node_xf: Transform3D, range_mode: bool) -> void:
	var wanted := glass_shader() if bool(sinfo.is_glass) else TripoOpaqueShader
	if mat.shader != wanted:
		mat.shader = wanted
	mat.render_priority = 2 if bool(sinfo.is_glass) else 0
	mat.set_shader_parameter("range_mode", range_mode)
	mat.set_shader_parameter("is_glass", bool(sinfo.is_glass))
	mat.set_shader_parameter("has_albedo_tex", sinfo.albedo_tex != null)
	if sinfo.albedo_tex != null:
		mat.set_shader_parameter("albedo_tex", sinfo.albedo_tex)
	mat.set_shader_parameter("has_normal_tex", sinfo.normal_tex != null)
	if sinfo.normal_tex != null:
		mat.set_shader_parameter("normal_tex", sinfo.normal_tex)
	mat.set_shader_parameter("has_orm_tex", sinfo.orm_tex != null)
	if sinfo.orm_tex != null:
		mat.set_shader_parameter("orm_tex", sinfo.orm_tex)
	mat.set_shader_parameter("base_color_factor", sinfo.base_color)
	mat.set_shader_parameter("roughness_factor", float(sinfo.roughness))
	mat.set_shader_parameter("metallic_factor", float(sinfo.metallic))
	mat.set_shader_parameter("node_basis", node_xf.basis)
	mat.set_shader_parameter("node_origin", node_xf.origin)
	mat.set_shader_parameter("align_basis", record.align_basis)
	mat.set_shader_parameter("align_normal_basis", record.align_normal_basis)
	mat.set_shader_parameter("align_origin", record.align_origin)
	mat.set_shader_parameter("dos_z_range", record.dos_z_range)

func get_animated_cow() -> Dictionary:
	## Build standalone MillOS animated cow ArrayMesh in Abrams DOS coordinates seated on Tripo Farm grass.
	if _cow_loaded:
		return {"mesh": _cow_mesh, "albedo": _cow_albedo} if _cow_mesh != null else {}
	_cow_loaded = true
	var path := "res://assets/millos_cow_v1.json"
	if not FileAccess.file_exists(path):
		return {}
	var cow: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
	if not cow is Dictionary:
		return {}
	var points := Marshalls.base64_to_raw(str(cow.vertices)).to_float32_array()
	var indices := Marshalls.base64_to_raw(str(cow.indices))
	var skin := Image.new()
	if skin.load_jpg_from_buffer(Marshalls.base64_to_raw(str(cow.albedo))) != OK:
		return {}
	skin.generate_mipmaps()
	_cow_albedo = ImageTexture.create_from_image(skin)

	var n_tri := indices.size() / 6
	var pos := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var custom1 := PackedFloat32Array()
	pos.resize(n_tri * 3)
	uv.resize(n_tri * 3)
	uv2.resize(n_tri * 3)
	custom1.resize(n_tri * 3 * 4)
	# FAMILY_ORGANIC = 16 -> 16 * 4096.0 = 65536.0
	var fam_x := 16.0 * 4096.0
	for k in n_tri * 3:
		var vi := indices.decode_u16(k * 2) * 9
		var pz := points[vi + 2] + COW_GRASS_Z_DOS
		pos[k] = Vector3(points[vi], points[vi + 1], pz)
		uv[k] = Vector2(points[vi + 3], points[vi + 4])
		uv2[k] = Vector2(fam_x, clampf((pz - COW_GRASS_Z_DOS) / 96.0, 0.0, 1.0))
		custom1[k * 4 + 0] = points[vi + 5]
		custom1[k * 4 + 1] = points[vi + 6]
		custom1[k * 4 + 2] = points[vi + 7]
		custom1[k * 4 + 3] = points[vi + 8]
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = pos
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_CUSTOM1] = custom1
	var flags := Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	_cow_mesh = ArrayMesh.new()
	_cow_mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, flags)
	return {"mesh": _cow_mesh, "albedo": _cow_albedo}
