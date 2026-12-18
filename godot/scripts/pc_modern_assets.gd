extends RefCounted
## Preloaded presentation geometry, immutable between catalogue loads, plus a
## bounded exact-keyed cache of transformed face positions. No actor or timeline state.
const Colour = preload("res://scripts/pc_colour.gd")
const Geometry = preload("res://scripts/pc_surface_geometry.gd")
const PC_PALETTE = preload("res://scripts/pc_tandem_frame.gd").ART_PALETTE
const SHAPE_HASH := "81cf10917d8647e8ac187e49887494992828277333f17d6c1926e59581f0a193"
const DAY_PALETTE = [[0,0,0],[236,236,220],[155,163,152],[68,76,66],[97,126,158],[158,180,190],
	[146,50,34],[114,102,70],[107,124,72],[151,164,100],[208,199,143],[0,0,0],[205,111,70],[65,86,118],[158,180,190],[236,236,220]]
const SOURCE_HASHES = {"SHAPE.TBL":SHAPE_HASH,
	"SHAPE.GI":"107fc411632ad9754ccc6d82678d7f9de501dad397c3e47a16cdece3dae73faf",
	"SIM.EXE":"9ee5a5898ddcb8192d30b4083981419515eb3ca220e6cbcd214df628bb164099"}
# Player-derived SHAPE.TBL structure beside catalog.json; see load_catalogue().
const SOURCE_REGISTRY := "source-shapes.json"
const REGISTRY_FIELDS := ["selectors","roots","groups","source_primitives","opaque_commands","visual_commands"]
const TREE_HASH := "4570dea75ccd1f72c7675fc94773aed0495056d2798753dfdbaa4d9f3d131ed7"
const TACTICAL_TREE_DIR := "local-art/pc-tactical-trees-v1"
const TACTICAL_TREE_HASH := "22564ebf6ca18abdab11a02fde87601e57b61fb9afb570c08fd15b8c8c6557fb"
const TACTICAL_TREE_SIZE := Vector2i(4096,1536)
# Between the crew painter-depth tag and running gear. Paint only, no new mesh.
const HIND_PAINT := 20.09375
const ARMOUR_PAINT := 20.5
const GLAZING := 20.0078125
const GLAZING_SHAPES := [145,147,149,151,153,155,157,159,163,164]
const EQUIPMENT_VENT := 19.625
const EQUIPMENT_CANVAS := 19.75
const EQUIPMENT_RUBBER := 19.875
const EQUIPMENT_SHAPES := [115,117,119,121,125,127,129,131,133,135,137,139,141,143,159,163,164]
const ARCHITECTURE_SHAPES := [145,147,149,151,153,155,157]
# Material tags decode back to their incumbent kind in the surface vertex
# shader, preserving Modernized and detail-off. No geometric attribute changes.
const ARCH_DOOR := 20.3125
const ARCH_TIMBER := 20.34375
const ARCH_BASE_WALL := 20.359375
const ARCH_STONE_WALL := 20.390625
const ARCH_STONE_TOP := 20.4140625
const ARCH_BASE_TOP := 20.421875
const TEXTURE_PAINT := 20.01171875
const TEXTURE_PLASTER := 20.3828125
const MATERIAL_TEXTURES := {
	"steel":"1d0be87936fd82a22537c98c2fc9ffa961acc457f04b6394a349fd213309126f",
	"plaster":"237445c13740992e8791db55b64b7b65b6c8828c536eeeddec85926f25a48fa0",
	"stone":"3ae3b16291a6f8b0a65402cc3c07676cce8da63378f7a5d4bf78b282be17523a"}
const REALISM_TEXTURES := {
 "wood": "48a539de3cc5b0e1784c69c4026fed47ed4e7b88cff32261e1228a0cdcfb35bf",
 "canvas": "899ab39514689be078d2c34b460f0b6c1fb18aa615f297003a5d125f240125e8",
 "rubber": "2850adb79bfa937d62f450a9a1d274f68506559a4c0469a12d828172e51320ac",
 "roofing": "b9eb44580ac5559cd70833d657c7c65091b8125aff3bf7b878543cd2f71f1a94",
 "foliage": "f8147c2ce15d68c5b0170317490bcd4f1d29138dedf1f63d0e7ecabddef0d587",
 "grass": "3dd26ad3cea051ea47e7957f8d7546550f538cbac647d5fa92cc7a9a418be243",
 "soil": "e4fe781ab1f58d03c09aca76cad82f8682a7e8346e15ca3d24ca8a1b11549ad1",
 "asphalt": "30a2ef37ce02a5a2b232325e97077534a8bc8cea09760ae8fb91cfaf9bc79dee",
 "water": "1ca80a2bea454a18a86f8e31900b0d1555b79f1ff68dd50531fe37a0d1259d47",
 "glass": "b6ce024187e0ddf91ceb4a6d4b65c1b27a149adb892ebef5c86e87102696fafa"
}
const REALISM_ORDER := ["steel","plaster","stone","wood","canvas","rubber","roofing","grass","foliage","soil","asphalt","water","glass"]
const TWO_TONE_SHAPES := [129,131,133,135,137,139,141,143,159]
const BRIDGE_SHAPES := [0,1,45,46,108,114]
# Pinned original river polygons. Buildings/vehicles sharing blue materials
# cannot inherit water detail merely because their colour happens to match.
const WATER = {
	34: [3567, [3581]],
	35: [3643, [3657]],
	36: [3719, [3733]],
	37: [3795, [3809]],
	38: [3871, [3885]],
	39: [3947, [3961]],
	40: [4023, [4037]],
	41: [4099, [4113]],
	42: [4168, [4182]],
	43: [4237, [4251]],
	44: [4306, [4320]],
	113: [12367, [12411, 12419, 12427, 12435, 12443, 12451, 12459, 12467, 12475, 12483, 12491, 12499, 12507, 12515, 12523, 12531]]}
const ANCHOR_TOLERANCE := 0.25
# Entries per cache generation. Comfortably above one pass's mapped faces, so
# every face of the previous pass survives one generation turnover.
const POSITION_CACHE_LIMIT := 8192
var revision := 0
# Only the live CPU mapper opts in. Mesh compilers and catalogue diagnostics
# still need the authored vertices, material descriptors and index lists.
var mapping_only := false

# A face owns one set of dense columns instead of a dictionary per corner
# and triangle. Retain doubles for shader tags and the original colour/UV
# arrays. Only moving corners need their raw coordinates after compilation.
class FaceMap:
	var positions := PackedInt32Array()
	var extras: Array[Array] = []
	var motion: Dictionary = {}
	var indices: Array[Vector3i] = []
	var colours: Array[Array] = []
	var still := PackedFloat64Array()
	var moving := PackedFloat64Array()

	func _init(face: Dictionary) -> void:
		const EMPTY := []
		for corner: Dictionary in face.corners:
			if corner.motion_mark != 0:
				motion[positions.size()] = corner
			positions.append(corner.position)
			extras.append(EMPTY if corner.extras.is_empty() else corner.extras)
		for triangle: Dictionary in face.triangles:
			var ids: PackedInt32Array = triangle.corner_indices
			indices.append(Vector3i(ids[0],ids[1],ids[2]))
			colours.append(triangle.color)
			still.append(triangle.structure_kind)
			moving.append(triangle.moving_kind)


var models: Dictionary = {}
var terrain_shapes: Dictionary = {}
var material_textures: Dictionary = {}
var material_atlas: Texture2D
var tree_texture: Texture2D
# Optional Tactical conifer atlas (tools/build_tactical_trees.py). Modern never
# reads it; Tactical falls back to tree_texture whenever it is null.
var tactical_tree_texture: Texture2D
var _tactical_tree_root := ""
var _tactical_tree_tried := false
var colour_texture: Texture2D
var colour_indices: Dictionary = {}
var colour_packed_indices: Dictionary = {}
var tree_metadata: Dictionary = {}
var status := "Modern assets unavailable"
var ready := false
var disk_io_count := 0
var max_anchor_error := 0.0
var last_reason := ""
var position_cache_hits := 0
var position_cache_misses := 0
# Exact-keyed transformed positions, two bounded generations. Same-shape
# instances hold separate entries; nothing is shared with the face catalogue.
var _positions: Dictionary = {}
var _retired_positions: Dictionary = {}
# 256x256 R8 copies of the v1 material images, taken before mipmapping, so
# the realism atlas never reads the uploaded textures back from the GPU.
var _material_tiles: Dictionary = {}
# Independent canonical copies match JSON float arrays in native code. No
# observed palette or acceptance result is retained; mixed types use the old gate.
static var _pc_json_palette: Array = JSON.parse_string(JSON.stringify(PC_PALETTE))
static var _frontend_json_palette: Array = JSON.parse_string(JSON.stringify(Colour.FRONTEND_PALETTE))

func load_assets(root: String) -> bool:
	material_textures.clear()
	_material_tiles.clear()
	material_atlas=null
	revision += 1
	models.clear()
	clear_position_cache()
	colour_texture=null
	colour_indices.clear()
	colour_packed_indices.clear()
	terrain_shapes.clear()
	tree_texture = null
	tactical_tree_texture = null
	_tactical_tree_root = ""
	_tactical_tree_tried = false
	tree_metadata.clear()
	ready = false
	max_anchor_error = 0.0
	status = "Modern assets unavailable"
	if RenderingServer.get_current_rendering_method()!="gl_compatibility":
		status="Modern requires the verified Compatibility renderer"
		return false
	var data := load_catalogue(root)
	if data.is_empty(): return false
	for name in ["SIM.EXE","SHAPE.GI","SHAPE.TBL"]:
		if data.sources.get(name,"")!=SOURCE_HASHES[name]: return false
		var source := root.path_join("GAME/"+str(name))
		if not _file_exists(source) or _sha256(source)!=str(data.sources[name]): return false
	if not configure(data): return false
	load_tree(root)
	if tree_texture==null:
		models.clear()
		terrain_shapes.clear()
		colour_texture=null
		colour_indices.clear()
		colour_packed_indices.clear()
		clear_position_cache()
		ready=false
		status="Modern illustrated tree unavailable or invalid"
		return false
	load_material_textures(root) # Optional detail never makes Modernized unavailable.
	load_realism_atlas(root)
	_tactical_tree_root = root # Loaded on first Tactical use; Tactical keeps the pinned tree without it.
	_material_tiles.clear()
	return true

## The authored catalogue joined to the source shape registry, which is decoded
## from the player's own SHAPE.TBL (web: derived_art.mjs; desktop: the asset
## builder) and never published. A missing or unpinned registry returns {}.
func load_catalogue(root: String) -> Dictionary:
	var directory := root.path_join("local-art/pc-modern")
	var raw := _read_bounded(directory.path_join("catalog.json"))
	var data = JSON.parse_string(raw.get_string_from_utf8()) if not raw.is_empty() else null
	if not data is Dictionary or not data.get("sources") is Dictionary: return {}
	if data.sources.get("SHAPE.TBL","") != SHAPE_HASH: return {}
	var pin = data.get("source_registry")
	if not pin is Dictionary or pin.get("file","")!=SOURCE_REGISTRY: return {}
	raw = _read_bounded(directory.path_join(SOURCE_REGISTRY))
	if raw.is_empty(): return {}
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(raw)
	if hashing.finish().hex_encode()!=str(pin.get("sha256","")): return {}
	var registry = JSON.parse_string(raw.get_string_from_utf8())
	if not registry is Dictionary: return {}
	return merge_registry(data,registry)

static func _nonneg_int_ok(value: Variant) -> bool:
	if value is int: return value >= 0
	if value is float: return is_finite(value) and value >= 0.0 and floor(value) == value
	return false

## Reattaches registry fields by shape_index, in place. Source lines take their
## vertices and prefix bytes from the registry primitive they name.
static func merge_registry(data: Dictionary, registry: Dictionary) -> Dictionary:
	var raw_schema: Variant = registry.get("schema")
	if not _nonneg_int_ok(raw_schema) or int(raw_schema)!=1 or registry.get("source","")!="SHAPE.TBL" or registry.get("source_sha256","")!=SHAPE_HASH: return {}
	if not registry.get("shapes") is Array or not data.get("models") is Array or registry.shapes.size()!=data.models.size(): return {}
	var shapes: Dictionary = {}
	for entry in registry.shapes:
		if not entry is Dictionary or not entry.has("shape_index"): return {}
		var raw_shape: Variant = entry.get("shape_index")
		if not _nonneg_int_ok(raw_shape): return {}
		var entry_shape: int = int(raw_shape)
		if entry_shape in shapes: return {}
		shapes[entry_shape] = entry
	var seen_models: Dictionary = {}
	for model in data.models:
		if not model is Dictionary or not model.has("shape_index"): return {}
		var raw_model_shape: Variant = model.get("shape_index")
		if not _nonneg_int_ok(raw_model_shape): return {}
		var model_shape: int = int(raw_model_shape)
		if model_shape not in shapes or model_shape in seen_models: return {}
		seen_models[model_shape] = true
		var entry: Dictionary = shapes[model_shape]
		for field in REGISTRY_FIELDS:
			# A published catalogue never carries source structure itself.
			if model.has(field) or not entry.has(field): return {}
			model[field] = entry[field]
		var source_lines: Variant = model.get("source_lines",[])
		if not model.source_primitives is Array or not source_lines is Array: return {}
		var primitives: Dictionary = {}
		for primitive in model.source_primitives:
			if not primitive is Dictionary or not primitive.has("id") or not primitive.get("vertices") is Array or not primitive.get("prefix_bytes") is Array: return {}
			var raw_id: Variant = primitive.get("id")
			if not _nonneg_int_ok(raw_id): return {}
			primitives[int(raw_id)] = primitive
		for line in source_lines:
			if not line is Dictionary or not line.has("source_primitive"): return {}
			var raw_sp: Variant = line.get("source_primitive")
			if not _nonneg_int_ok(raw_sp): return {}
			var sp_id: int = int(raw_sp)
			if sp_id not in primitives: return {}
			var primitive: Dictionary = primitives[sp_id]
			line.vertices = clean_polygon(primitive.vertices)
			line.prefix_bytes = primitive.prefix_bytes.duplicate()
	return data

# tools/build_pc_modern_assets.clean_polygon: drop repeats and a closing copy.
static func clean_polygon(points: Array) -> Array:
	var result: Array = []
	for point in points:
		if result.is_empty() or point!=result.back(): result.append(point)
	if result.size()>1 and result.front()==result.back(): result.pop_back()
	return result

func load_material_textures(root: String) -> bool:
	material_textures.clear()
	_material_tiles.clear()
	material_atlas=null
	var loaded: Dictionary = {}
	var tiles: Dictionary = {}
	for name in MATERIAL_TEXTURES:
		var path:=root.path_join("local-art/pc-tactical-materials-v1/"+str(name)+".png")
		if not _file_exists(path) or _sha256(path)!=MATERIAL_TEXTURES[name]:return false
		disk_io_count+=1
		var image:=Image.load_from_file(path)
		if image==null or image.is_empty() or image.get_size()!=Vector2i(1254,1254):return false
		# Bounded GPU footprint, no work or disk reads while rendering/toggling.
		image.resize(512,512,Image.INTERPOLATE_LANCZOS)
		image.convert(Image.FORMAT_R8)
		# Mip level 0 is unchanged by generate_mipmaps; this copy equals the
		# uploaded level the atlas formerly fetched back with get_image().
		var tile:=image.duplicate() as Image
		tile.resize(256,256,Image.INTERPOLATE_LANCZOS)
		tiles[name]=tile
		image.generate_mipmaps()
		loaded[name]=ImageTexture.create_from_image(image)
	material_textures=loaded
	_material_tiles=tiles
	return true

# One mipmapped, padded R8 atlas uses one extra browser sampler. Optional,
# all-or-nothing admission leaves the preceding Tactical materials available.
func load_realism_atlas(root: String) -> bool:
	material_atlas=null
	if material_textures.size()!=3 or _material_tiles.size()!=3:return false
	var tiles: Dictionary={}
	for name in REALISM_TEXTURES:
		var path:=root.path_join("local-art/pc-tactical-materials-v2/"+str(name)+".png")
		if not _file_exists(path) or _sha256(path)!=REALISM_TEXTURES[name]:return false
		disk_io_count+=1
		var image:=Image.load_from_file(path)
		if image==null or image.is_empty() or image.get_size()!=Vector2i(1254,1254):return false
		image.resize(256,256,Image.INTERPOLATE_LANCZOS)
		image.convert(Image.FORMAT_R8)
		tiles[name]=image
	for name in MATERIAL_TEXTURES: tiles[name]=_material_tiles[name]
	var atlas:=Image.create(1152,1152,false,Image.FORMAT_R8)
	atlas.fill(Color(0.5,0,0))
	for i in REALISM_ORDER.size():
		pad_realism_tile(atlas,tiles[REALISM_ORDER[i]],Vector2i((i%4)*288+16,(i/4)*288+16))
	atlas.generate_mipmaps()
	material_atlas=ImageTexture.create_from_image(atlas)
	return true

# Place one 256x256 R8 tile and duplicate its borders, rather than transparent
# gutters, 16 pixels outward: each band repeats the nearest edge row/column and
# each corner block its corner pixel. Native strip blits, no per-pixel loop.
static func pad_realism_tile(atlas: Image, image: Image, origin: Vector2i) -> void:
	atlas.blit_rect(image,Rect2i(0,0,256,256),origin)
	for edge in [[Rect2i(0,0,256,1),Vector2i(256,16),Vector2i(0,-16)],[Rect2i(0,255,256,1),Vector2i(256,16),Vector2i(0,256)],
			[Rect2i(0,0,1,256),Vector2i(16,256),Vector2i(-16,0)],[Rect2i(255,0,1,256),Vector2i(16,256),Vector2i(256,0)]]:
		var band:=image.get_region(edge[0])
		band.resize(edge[1].x,edge[1].y,Image.INTERPOLATE_NEAREST)
		atlas.blit_rect(band,Rect2i(Vector2i.ZERO,edge[1]),origin+edge[2])
	for corner in [Vector2i(0,0),Vector2i(255,0),Vector2i(0,255),Vector2i(255,255)]:
		atlas.fill_rect(Rect2i(origin+Vector2i(-16 if corner.x==0 else 256,-16 if corner.y==0 else 256),Vector2i(16,16)),image.get_pixelv(corner))

# Extra tags carry a family and the exact pre-existing structural kind. The
# shader decodes them before incumbent geometry/depth/palette branches.
static func realism_kind(material: String, legacy: float) -> float:
	if legacy not in [20.0,20.375,20.4375,20.46875]:return legacy
	var family:int=0
	if material in ["olive","olive_edge","hatch","steel","equipment","equipment_edge","wheel","hub","track","track_edge","wreck","wreck_edge","vent","lamp","optic","insignia_gold","insignia_red","insignia_white","signal_red"]:family=1
	elif material in ["plaster","ruin_plaster","ruin_mortar"]:family=2
	elif material in ["stone_edge","ruin_brick","ruin_stone","ruin_char"]:family=3
	elif material in ["door","timber","tree_trunk"]:family=4
	elif material in ["canvas","canvas_edge","cloth","cloth_light","cloth_shadow","webbing","army_flag","us_flag_blue","us_flag_red","us_flag_white"]:family=5
	elif material in ["tyre","leather"]:family=6
	elif material in ["roof","roof_clay","roof_slate","roof_ridge"]:family=7
	elif material in ["grass","yard_grass"]:family=8
	elif material=="tree_crown":family=9
	elif material=="earth":family=10
	elif material=="road":family=11
	elif material=="water":family=12
	elif material in ["glass","cockpit"]:family=13
	elif material=="skin":family=14
	if family==0:return legacy # Unknown/void surfaces receive no invented material.
	var basis:int=[20.0,20.375,20.4375,20.46875].find(legacy)
	return 24.0+float(basis)+float(family)/64.0

static func vector_ok(value) -> bool:
	if not value is Array or value.size()!=3: return false
	for v in value:
		if not (v is int or v is float) or not is_finite(float(v)) or absf(float(v))>65536: return false
	return true

static func vec(value: Array) -> Vector3:
	return Vector3(value[0],value[1],value[2])

# Authored components only. A barrel bore uses the same dark vent palette,
# but is deliberately excluded; colour alone never identifies a material.
static func equipment_kind(shape: int, material: String, component: String) -> float:
	if shape not in EQUIPMENT_SHAPES: return 20.0
	if material=="vent" and component in ["engine_louvre_0","engine_louvre_1","engine_louvre_2","engine_louvre_3","truck_grille_0","truck_grille_1","truck_grille_2","engine_side_vent","engine_intake_0","engine_intake_1"]: return EQUIPMENT_VENT
	if shape==159 and material in ["canvas","canvas_edge"]: return EQUIPMENT_CANVAS
	if shape in [137,141,143,159] and material=="tyre": return EQUIPMENT_RUBBER
	return 20.0

static func architecture_kind(shape: int, material: String, component: String, legacy: float) -> float:
	if shape not in ARCHITECTURE_SHAPES:return legacy
	if material=="door" and component=="door" and legacy==20.0:return ARCH_DOOR
	if shape==157 and material=="timber" and component=="panel" and legacy==20.375:return ARCH_TIMBER
	if material!="stone_edge" or legacy not in [20.375,20.4375]:return legacy
	if component in ["plinth","plinth_left","plinth_right"]:
		return ARCH_BASE_TOP if legacy==20.4375 else ARCH_BASE_WALL
	if component in ["door","window_0","window_1","window_2","window_3"]:
		return ARCH_STONE_TOP if legacy==20.4375 else ARCH_STONE_WALL
	return legacy

static func architecture_base_kind(kind: float) -> float:
	if kind>=24.0 and kind<28.0:return [20.0,20.375,20.4375,20.46875][int(kind-24.0)]
	if kind==20.25390625:return 20.25
	if kind in [ARCH_DOOR,TEXTURE_PAINT]:return 20.0
	if kind in [ARCH_TIMBER,ARCH_STONE_WALL,ARCH_BASE_WALL,TEXTURE_PLASTER]:return 20.375
	if kind in [ARCH_STONE_TOP,ARCH_BASE_TOP]:return 20.4375
	return kind

# Exact authored material admission. No texture by colour resemblance alone.
static func material_detail_kind(shape: int, material: String, component: String, legacy: float) -> float:
	if legacy==20.0 and shape in EQUIPMENT_SHAPES and material in ["olive","olive_edge","hatch"]:return TEXTURE_PAINT
	if legacy==20.375 and shape in ARCHITECTURE_SHAPES and material=="plaster" and component=="panel":return TEXTURE_PLASTER
	return legacy

# Also used by synthetic tests. Production entrypoint verifies source files first.
func configure(data: Dictionary) -> bool:
	revision += 1
	material_textures.clear()
	_material_tiles.clear()
	material_atlas=null
	clear_position_cache()
	position_cache_hits = 0
	position_cache_misses = 0
	models.clear()
	colour_texture=null
	colour_indices.clear()
	colour_packed_indices.clear()
	terrain_shapes.clear()
	tree_texture = null
	tactical_tree_texture = null
	_tactical_tree_tried = false
	tree_metadata.clear()
	ready = false
	status = "Malformed Modern catalogue"
	var raw_schema: Variant = data.get("schema")
	if not _nonneg_int_ok(raw_schema) or int(raw_schema)!=1 or not data.get("models") is Array: return false
	var accepted: Dictionary = {}
	var accepted_terrain: Dictionary = {}
	for model in data.models:
		if not model is Dictionary or not model.get("triangles") is Array: return false
		var classification := str(model.get("status","authored_mesh"))
		if classification=="source_surface": accepted_terrain[int(model.get("shape_index",-1))]=true
		if classification in ["source_surface","source_command","unresolved_placeholder","source_line","tree_sprite_template"]: continue
		if model.triangles.is_empty(): continue # Explicit unresolved source family.
		var shape := int(model.get("shape_index",-1))
		if shape<0 or shape>255 or shape in accepted or model.triangles.size()>8192: return false
		var original = model.get("source_primitives",{})
		if original is Array:
			var indexed: Dictionary = {}
			for primitive in original:
				if not primitive is Dictionary or not primitive.has("id"): return false
				indexed[str(int(primitive.id))] = primitive.get("vertices",[])
			original = indexed
		if not original is Dictionary or original.is_empty(): return false
		if not model.get("roots") is Array or not model.get("groups") is Array: return false
		var roots: Dictionary = {}
		var groups: Dictionary = {}
		for group in model.groups:
			if not group is Dictionary or not group.get("primitive_pointers") is Array: return false
			groups[int(group.get("offset",-1))] = group.primitive_pointers
		for source_root in model.roots:
			if not source_root is Dictionary or not source_root.get("group_pointers") is Array: return false
			var ids: Array = []
			for group in source_root.group_pointers:
				if int(group) not in groups: return false
				for id in groups[int(group)]: ids.append(int(id))
			roots[int(source_root.get("offset",-1))] = ids
		var faces: Dictionary = {}
		for key in original:
			var raw = original[key]
			if raw is Dictionary: raw = raw.get("vertices",[])
			if not raw is Array or raw.size()>16: return false
			for point in raw:
				if not vector_ok(point): return false
			faces[int(key)] = {"source":raw,"triangles":[]}
		# Source lines remain the original lines. Only verified bridge records
		# may supply a colour; their endpoints, widths and painter path stay put.
		var source_lines: Variant = model.get("source_lines",[])
		if not source_lines is Array: return false
		if shape in BRIDGE_SHAPES:
			for line in source_lines:
				if not line is Dictionary or not line.has("color"):continue
				var pid:=int(line.get("source_primitive",-1))
				if pid not in faces or faces[pid].source.size()!=2 or line.get("vertices",[])!=faces[pid].source:return false
				if not vector_ok(line.color) or not line.get("prefix_bytes") is Array or line.prefix_bytes.size()!=3:return false
				for value in line.prefix_bytes:
					if not (value is int or value is float) or not is_finite(float(value)) or value!=floorf(float(value)) or value<0 or value>255:return false
				for channel in line.color:
					if float(channel)<0 or float(channel)>255:return false
				faces[pid].line_colour=line.color
				faces[pid].line_source_colours=line.prefix_bytes.slice(1,3)
		var has_bounds: bool = model.has("bounds")
		var bounds_min_z: float = 0.0
		var bounds_max_z: float = 0.0
		if has_bounds:
			var bounds: Variant = model.get("bounds")
			if not bounds is Dictionary or not vector_ok(bounds.get("min")) or not vector_ok(bounds.get("max")): return false
			bounds_min_z = float(bounds["min"][2])
			bounds_max_z = float(bounds["max"][2])
		for triangle in model.triangles:
			if not triangle is Dictionary: return false
			var primitive := int(triangle.get("source_primitive",-1))
			if primitive not in faces: return false
			var vertices = triangle.get("vertices",[])
			var rgb = triangle.get("color",[])
			if not vertices is Array or vertices.size()!=3 or not vector_ok(rgb): return false
			for channel in rgb:
				if float(channel)<0 or float(channel)>255: return false
			for point in vertices:
				if not vector_ok(point): return false
			var raw_uv = triangle.get("uvs",[])
			if triangle.has("uvs") and not raw_uv is Array: return false
			var authored_uv: Array = raw_uv if raw_uv is Array else []
			if triangle.has("uvs"):
				if authored_uv.size()!=3:return false
				for uv in authored_uv:
					if not uv is Array or uv.size()!=2:return false
					for value in uv:
						if not (value is int or value is float) or not is_finite(float(value)) or value<0.0 or value>1.0:return false
				if absf((Vector2(authored_uv[1][0],authored_uv[1][1])-Vector2(authored_uv[0][0],authored_uv[0][1])).cross(Vector2(authored_uv[2][0],authored_uv[2][1])-Vector2(authored_uv[0][0],authored_uv[0][1])))<0.000000000001:return false
			var motion: Dictionary = triangle.get("motion",{}) if triangle.get("motion",{}) is Dictionary else {}
			if motion.get("kind","")=="wheel":
				var radius: Variant = motion.get("radius")
				if not vector_ok(motion.get("center",[])) or not (radius is int or radius is float) or not is_finite(float(radius)) or float(radius)<=0.0: return false
			if str(triangle.get("component",""))=="track_band" and motion.is_empty(): motion={"kind":"track","period":12.0}
			var structure: bool = shape in [0,1,45,46,47,108,114,145,147,149,151,153,155,157] and triangle.get("material","") in ["plaster","stone_edge","roof","roof_clay","roof_slate","roof_ridge","timber"]
			var normal := (vec(vertices[1])-vec(vertices[0])).cross(vec(vertices[2])-vec(vertices[0]))
			var roof := absf(normal.z)>maxf(absf(normal.x),absf(normal.y))
			var pitched_roof := false
			if structure and roof and shape in [147,149,151,155,157] and has_bounds:
				var height: float=(float(vertices[0][2])+float(vertices[1][2])+float(vertices[2][2]))/3.0
				# Classify slope from the original face. A bevel on a flat roof
				# is not a pitched roof and must not become a clay-coloured rim.
				var source_face: Array=faces[primitive].source
				var source_normal:=Vector3.ZERO
				for corner in range(1,source_face.size()-1):
					source_normal+=(vec(source_face[corner])-vec(source_face[0])).cross(vec(source_face[corner+1])-vec(source_face[0]))
				var horizontal:=maxf(absf(source_normal.x),absf(source_normal.y))
				pitched_roof=horizontal>absf(source_normal.z)*0.08 and absf(source_normal.z)>horizontal and height>lerpf(bounds_min_z,bounds_max_z,0.65)
			var equipment:=equipment_kind(shape,str(triangle.get("material","")),str(triangle.get("component","")))
			var legacy_kind: float=equipment if equipment!=20.0 else GLAZING if shape in GLAZING_SHAPES and triangle.get("material","") in ["glass","cockpit"] else HIND_PAINT if shape in [163,164] and triangle.get("material","") in ["olive","olive_edge"] else ARMOUR_PAINT if shape in TWO_TONE_SHAPES and model.get("paint_style","")=="two_tone_olive" and triangle.get("material","") in ["olive","olive_edge"] else 20.03125 if shape==157 and primitive==28751 else 20.46875 if pitched_roof else 20.4375 if structure and roof else 20.375 if structure else 20.0
			var structure_kind:=realism_kind(str(triangle.get("material","")),material_detail_kind(shape,str(triangle.get("material","")),str(triangle.get("component","")),architecture_kind(shape,str(triangle.get("material","")),str(triangle.get("component","")),legacy_kind)))
			faces[primitive].triangles.append({"vertices":vertices,"color":rgb,"motion":{} if not authored_uv.is_empty() else motion,"uvs":authored_uv,
				"structure_kind":28.0 if not authored_uv.is_empty() else structure_kind,"moving_kind":28.0 if not authored_uv.is_empty() else moving_kind(structure_kind,motion),
				"structure_axis":2 if roof else 0 if absf(normal.x)>absf(normal.y) else 1})
		# Catalogue-bounded, face-local positions only. A camera fit is computed
		# unless mapping's exact-keyed position cache already holds its inputs;
		# no actor state is retained here.
		for face: Dictionary in faces.values():
			if face.has("line_colour"):
				# Measure from the actual shoe: [0,1] end portal, [4,5] inner
				# support. Elevated or broken members [2,3] have no deck paint.
				face.line_span=Vector2(2,3)
				if has_bounds and bounds_min_z==bounds_max_z:
					for end_index in 2:
						var foot:=vec(face.source[end_index])
						if foot.z!=bounds_min_z:continue
						var extent:=vec(model.bounds["min"]).abs().max(vec(model.bounds["max"]).abs())
						var portal:=maxf(absf(foot.x),absf(foot.y))==maxf(extent.x,extent.y)
						face.line_span=Vector2(end_index,1-end_index)+(Vector2.ZERO if portal else Vector2(4,4))
						break
			var unique: Dictionary = {}
			var unique_corners: Dictionary = {}
			var corners: Array = []
			var positions := PackedVector3Array()
			var vent_center: Variant = null
			for slot in face.triangles.size():
				var triangle: Dictionary = face.triangles[slot]
				if vent_center == null and float(triangle.structure_kind) == EQUIPMENT_VENT:
					var pt := Vector3.ZERO
					for raw_v: Array in triangle.vertices: pt += vec(raw_v) / 3.0
					vent_center = pt
				var indices := PackedInt32Array()
				var corner_indices := PackedInt32Array()
				for vertex_index in triangle.vertices.size():
					var raw: Array=triangle.vertices[vertex_index]
					var point := vec(raw)
					if point not in unique:
						unique[point] = positions.size()
						positions.append(point)
					if not mapping_only: indices.append(unique[point])
					# Include every attribute input. Shared positions with distinct
					# paint axes or wheel/track metadata remain distinct corners.
					var authored_uv: Array=triangle.uvs[vertex_index] if not triangle.uvs.is_empty() else []
					var key := var_to_bytes([raw,triangle.structure_kind,triangle.structure_axis,triangle.motion,authored_uv])
					if key not in unique_corners:
						unique_corners[key] = corners.size()
						# Static surface coordinates are catalogue invariants. Only
						# wheel/track marks depend on the paired motion anchor.
						var motion_kind := str(triangle.motion.get("kind",""))
						var corner := {"position":unique[point],
							"extras":authored_uv if not authored_uv.is_empty() else surface_extras(triangle.structure_kind,raw,triangle.structure_axis,triangle.motion,NAN),
							"motion_mark":1 if motion_kind=="wheel" else 2 if motion_kind=="track" else 0}
						if not mapping_only or corner.motion_mark != 0:
							corner.raw = raw
						if not mapping_only or motion_kind == "wheel":
							corner.wheel_center = vec(triangle.motion.center) if motion_kind=="wheel" else Vector3.ZERO
							corner.wheel_radius = float(triangle.motion.radius) if motion_kind=="wheel" else 1.0
						if not mapping_only:
							corner.kind = triangle.structure_kind
							corner.axis = triangle.structure_axis
							corner.motion = triangle.motion
						corners.append(corner)
					corner_indices.append(unique_corners[key])
				if mapping_only:
					# The vent anchor and every attributed corner are now complete.
					face.triangles[slot] = {"corner_indices":corner_indices,"color":triangle.color,
						"structure_kind":triangle.structure_kind,"moving_kind":triangle.moving_kind}
				else:
					triangle.position_indices = indices
					triangle.corner_indices = corner_indices
			face.positions = positions
			face.corners = corners
			face.position_coefficients = compile_position_coefficients(face.source,positions)
			face.vent_center = vent_center
		accepted[shape] = {"roots":roots,"faces":faces}
	if accepted.is_empty(): return false
	models = accepted
	terrain_shapes = accepted_terrain
	colour_indices.clear()
	colour_packed_indices.clear()
	var rgbs: Array = []
	for model: Dictionary in models.values():
		for face: Dictionary in model.faces.values():
			if face.has("line_colour"):
				var key:=colour_key(face.line_colour)
				if key not in colour_indices:
					colour_indices[key]=rgbs.size();rgbs.append(face.line_colour)
				colour_packed_indices[(int(face.line_colour[0])<<16)|(int(face.line_colour[1])<<8)|int(face.line_colour[2])]=colour_indices[key]
			for triangle: Dictionary in face.triangles:
				var key := colour_key(triangle.color)
				if key not in colour_indices:
					colour_indices[key]=rgbs.size()
					rgbs.append(triangle.color)
				colour_packed_indices[(int(triangle.color[0])<<16)|(int(triangle.color[1])<<8)|int(triangle.color[2])]=colour_indices[key]
			if mapping_only:
				face.compiled = FaceMap.new(face)
				face.erase("corners")
				face.erase("triangles")
	var compatible := RenderingServer.get_current_rendering_method()=="gl_compatibility"
	var image := Image.create(rgbs.size(),1,false,Image.FORMAT_RGBAF if compatible else Image.FORMAT_RGBA8)
	for i in rgbs.size(): image.set_pixel(i,0,Colour.input_color(rgbs[i],compatible))
	colour_texture = ImageTexture.create_from_image(image)
	ready = true
	status = "Modern geometry preloaded: %d source shapes" % models.size()
	return true

static func supported_palette(palette: Array) -> bool:
	if palette == _pc_json_palette or palette == PC_PALETTE or palette == _frontend_json_palette or palette == Colour.FRONTEND_PALETTE: return true
	if Colour.is_frontend_palette(palette): return true
	if palette.size()!=16: return false
	for i in 16:
		if not palette[i] is Array or palette[i].size()!=3: return false
		for channel in 3:
			if palette[i][channel]!=PC_PALETTE[i][channel]: return false
	return true

## True when the original drew this pass through its daylight colour table.
## Night, the thermal sight, smoke and a hit or cannon flash each pass every
## colour through their own table (SIM.EXE DS:0EB2 to 0F52), and the pass
## records the sky and ground it painted after that remap, with the RGB palette
## unchanged. Refined colours are authored for the daylight table alone: the
## scenario's own sky (5, or 4 in MASS DESTRUCTION) over ground 8. Any other
## horizon pair keeps the source polygons and their own colours.
## Three kinds of pass stay as they were. A frontend pass is never recoloured.
## A pass without a background record is never presented (the frame falls back
## on its warning). A single-colour record has been recorded only for the
## commander's lower-left view, which no sampled presentation carries.
static func daylight_table(pass_data: Dictionary) -> bool:
	var background: Variant = pass_data.get("background")
	if not background is Dictionary or background.get("kind","")!="horizon" or Colour.is_frontend_palette(pass_data.get("palette_rgb",[])): return true
	var seen: Variant = background.get("colors")
	if not seen is Array or seen.size()!=2: return false
	# Browser JSON decodes numbers as floats: accept exact integers of either type.
	for value: Variant in seen:
		if not (value is int or value is float) or float(value)!=floorf(float(value)): return false
	return int(seen[1])==8 and int(seen[0]) in [5,4]

static func compile_position_coefficients(source: Array, positions: PackedVector3Array) -> PackedFloat64Array:
	# The source-face basis and point coordinates are catalogue invariants.
	# Preserve transform_point's expression order and double scalar precision.
	# Camera-dependent vectors and independently rounded anchors stay live.
	var output := PackedFloat64Array()
	if source.size()<3: return output
	var origin := vec(source[0])
	var best := 0.0
	var a := -1
	var b := -1
	for i in range(1,source.size()):
		for j in range(i+1,source.size()):
			var area := (vec(source[i])-origin).cross(vec(source[j])-origin).length_squared()
			if area>best: best=area; a=i; b=j
	if best<0.000001: return output
	var u := vec(source[a])-origin
	var v := vec(source[b])-origin
	var n := u.cross(v).normalized()
	var uu := u.length_squared()
	var vv := v.length_squared()
	var uv := u.dot(v)
	var determinant := u.length_squared()*v.length_squared()-pow(u.dot(v),2)
	if determinant==0.0: return output
	for point: Vector3 in positions:
		var d := point-origin
		output.append((d.dot(u)*vv-d.dot(v)*uv)/determinant)
		output.append((d.dot(v)*uu-d.dot(u)*uv)/determinant)
		output.append(d.dot(n))
	return output

# Derive a source-face-local affine frame from the paired original vertices.
# Every source anchor is checked, including vertices not used to fit the basis.
# No ordinary Euler rotation substitutes for SIM's packed/rounded arithmetic.
static func anchor_frame(source: Array, camera: Array, frame: Dictionary) -> Dictionary:
	if source.size()!=camera.size() or source.size()<3: return {}
	for p in camera:
		if not vector_ok(p): return {}
	var origin := vec(source[0])
	var ci := vec(camera[0])
	var best := 0.0
	var a := -1
	var b := -1
	for i in range(1,source.size()):
		for j in range(i+1,source.size()):
			var area := (vec(source[i])-origin).cross(vec(source[j])-origin).length_squared()
			if area>best: best=area; a=i; b=j
	if best<0.000001: return {}
	var u := vec(source[a])-origin
	var v := vec(source[b])-origin
	var cu := vec(camera[a])-ci
	var cv := vec(camera[b])-ci
	var cross := cu.cross(cv)
	if cross.length_squared()<0.000001: return {}
	var scale := sqrt(cross.length()/u.cross(v).length())
	var mapping := {"origin":origin,"camera":ci,"u":u,"v":v,"cu":cu,"cv":cv,
		"n":u.cross(v).normalized(),"cn":cross.normalized()*scale,"error":0.0}
	# Face-invariant scalars retain the original expression order. Per-vertex
	# arithmetic and the piecewise fallback remain unchanged.
	mapping.uu=u.length_squared()
	mapping.vv=v.length_squared()
	mapping.uv=u.dot(v)
	mapping.determinant=u.length_squared()*v.length_squared()-pow(u.dot(v),2)
	var near_val: Variant = frame.get("near_raw",0.0)
	var focal_val: Variant = frame.get("focal_pixels",0.0)
	if not (near_val is int or near_val is float) or not (focal_val is int or focal_val is float): return {}
	var near_raw: float = float(near_val)
	var focal: float = float(focal_val)
	if not is_finite(mapping.determinant) or mapping.determinant==0.0 or not is_finite(near_raw) or near_raw<=0.0 or not is_finite(focal) or focal<=0.0: return {}
	var raw_error := 0.0
	for i in source.size():
		var predicted := transform_point(vec(source[i]),mapping)
		var observed := vec(camera[i])
		# Behind-near anchors cannot be projected safely. Check their raw fit;
		# later near clipping always uses the actual observed source boundary.
		var error := predicted.distance_to(observed)*focal/near_raw
		if predicted.y>=near_raw and observed.y>=near_raw:
			error = Geometry.project([predicted.x,predicted.y,predicted.z],frame).distance_to(Geometry.project(camera[i],frame))
		if not is_finite(error): return {}
		mapping.error = maxf(mapping.error,error)
		var raw_dist := predicted.distance_to(observed)
		if not is_finite(raw_dist): return {}
		raw_error = maxf(raw_error,raw_dist)
	if mapping.error>ANCHOR_TOLERANCE:
		# A rigid float fit cannot reproduce every independently rounded SIM
		# anchor. Interpolate the source triangulation only for <=2 raw units
		# of rounding disagreement; larger disagreements retain source fallback.
		if raw_error>2.0001: return {}
		var plane := PackedVector2Array()
		var axis_x := u.normalized()
		var axis_y: Vector3 = mapping.n.cross(axis_x)
		for p: Array in source:
			var d := vec(p)-origin
			plane.append(Vector2(d.dot(axis_x),d.dot(axis_y)))
		var indices := Geometry2D.triangulate_polygon(plane)
		if indices.is_empty(): return {}
		mapping.merge({"piecewise":true,"plane":plane,"indices":indices,"source":source,
			"observed":camera,"axis_x":axis_x,"axis_y":axis_y})
		mapping.error=0.0
		for i in source.size():
			var predicted := transform_point(vec(source[i]),mapping)
			var observed := vec(camera[i])
			var error := predicted.distance_to(observed)*focal/maxf(near_raw,observed.y)
			if not is_finite(error) or error>ANCHOR_TOLERANCE: return {}
			mapping.error=maxf(mapping.error,error)
	return mapping

static func transform_point(point: Vector3, mapping: Dictionary) -> Vector3:
	var d: Vector3 = point-mapping.origin
	if mapping.get("piecewise",false):
		var p := Vector2(d.dot(mapping.axis_x),d.dot(mapping.axis_y))
		var best := -INF
		var result := Vector3.ZERO
		for i in range(0,mapping.indices.size(),3):
			var ia: int=mapping.indices[i]; var ib: int=mapping.indices[i+1]; var ic: int=mapping.indices[i+2]
			var a: Vector2=mapping.plane[ia]; var b: Vector2=mapping.plane[ib]; var c: Vector2=mapping.plane[ic]
			var denominator := (b-a).cross(c-a)
			if absf(denominator)<0.00000001: continue
			var wb := (p-a).cross(c-a)/denominator
			var wc := (b-a).cross(p-a)/denominator
			var wa := 1.0-wb-wc
			var score := minf(wa,minf(wb,wc))
			if score>best:
				best=score
				var source := vec(mapping.source[ia])*wa+vec(mapping.source[ib])*wb+vec(mapping.source[ic])*wc
				result=vec(mapping.observed[ia])*wa+vec(mapping.observed[ib])*wb+vec(mapping.observed[ic])*wc+mapping.cn*(point-source).dot(mapping.n)
				if score>=-0.000001: break
		return result
	var u: Vector3 = mapping.u
	var v: Vector3 = mapping.v
	var determinant: float = mapping.determinant
	var a: float = (d.dot(u)*mapping.vv-d.dot(v)*mapping.uv)/determinant
	var b: float = (d.dot(v)*mapping.uu-d.dot(u)*mapping.uv)/determinant
	return mapping.camera+mapping.cu*a+mapping.cv*b+mapping.cn*d.dot(mapping.n)

# Explicit coverage gate, independent of draw queue selection. Every emitted
# point lies in the intersection of the source face and the refined triangle.
# The caller inserts results immediately at that source primitive's painter slot.
static func clip_to_source(triangle: Array, source: Array, frame: Dictionary) -> Array:
	var clip := Geometry.near_clip(source,float(frame.near_raw))
	var modern := Geometry.near_clip(triangle,float(frame.near_raw))
	if clip.size()<3 or modern.size()<3: return []
	var boundary := PackedVector2Array()
	var subject := PackedVector2Array()
	for point: Array in clip: boundary.append(Geometry.project(point,frame))
	for point: Array in modern: subject.append(Geometry.project(point,frame))
	var output: Array = []
	for intersection in Geometry2D.intersect_polygons(subject,boundary):
		var indices := Geometry2D.triangulate_polygon(intersection)
		for index in indices:
			# Painter-only screen-space vertices cannot cause depth/shadow leakage.
			output.append(Geometry.unproject(intersection[index],1024.0,frame))
	return output

# Running-gear marks replace the static tag while a paired motion anchor
# exists. Rubber tyres keep realism family 6 (shader-decoded back to 20.25).
static func wheel_kind(kind: float) -> float:
	if kind==EQUIPMENT_RUBBER or (kind>=24.0 and kind<28.0 and int(round(fmod(kind,1.0)*64.0))==6): return 20.25390625
	return 20.25

static func moving_kind(kind: float, motion: Dictionary) -> float:
	if motion.get("kind","")=="wheel": return wheel_kind(kind)
	if motion.get("kind","")=="track": return 20.125
	return kind

# Per-corner surface coordinates appended after the camera position. Every
# static branch reads catalogue values only; the caller evaluates it once.
static func surface_extras(kind: float, raw: Array, axis: int, motion: Dictionary, motion_anchor: float) -> Array:
	var base_kind: float = architecture_base_kind(kind)
	if (kind>=24.0 and kind<28.0 and base_kind==20.0) or kind==TEXTURE_PAINT:
		return [float(raw[1]) if axis==0 else float(raw[0]),float(raw[1]) if axis==2 else float(raw[2])]
	elif kind==ARCH_DOOR:
		return [float(raw[1]) if axis==0 else float(raw[0]),float(raw[2])]
	elif kind in [EQUIPMENT_VENT,EQUIPMENT_CANVAS,EQUIPMENT_RUBBER,GLAZING]:
		# Dominant face plane in authored object coordinates, including x/y
		# canvas roofs. No world translation, clock or moving texture phase.
		return [float(raw[1]) if axis==0 else float(raw[0]),float(raw[1]) if axis==2 else float(raw[2])]
	elif kind==HIND_PAINT:
		# Original object-local longitudinal/height coordinates. Both rotor
		# states share the livery; camera movement and rebases cannot slide it.
		return [float(raw[1]),float(raw[2])]
	elif kind==ARMOUR_PAINT:
		# Oblique local projection joins roof and side patches without
		# screen/world-space sliding or seams between owning source faces.
		return [float(raw[1])+float(raw[0])*.45,float(raw[2])+float(raw[0])*.25]
	elif base_kind>20.3:
		# Walls use (horizontal, height); roofs (>=20.4) use both horizontal
		# object-local axes whatever their facet axis, so grain stays 2-D.
		return [float(raw[0]) if axis==1 or base_kind>=20.4 else float(raw[1]),float(raw[2]) if base_kind<20.4 else float(raw[1])]
	elif kind>20.2:
		return wheel_mark(raw,vec(motion.center),float(motion.radius),motion_anchor)
	elif kind>20.1:
		return [(float(raw[1])+motion_anchor)/12.0,0.0]
	return []

static func wheel_mark(raw: Array, center: Vector3, radius: float, motion_anchor: float) -> Array:
	var mark:=Vector2((float(raw[1])-center.y)/radius,(float(raw[2])-center.z)/radius).rotated(-fposmod(motion_anchor/radius,TAU))
	return [mark.x,mark.y]

func clear_position_cache() -> void:
	_positions.clear()
	_retired_positions.clear()

func _remember_positions(key: PackedByteArray, entry: Array) -> void:
	if _positions.size()>=POSITION_CACHE_LIMIT:
		_retired_positions=_positions
		_positions={}
	_positions[key]=entry

# By default facets keep the shipped per-face far-to-near order, because the
# draw pass's object-level sort_custom is unstable and resolves equal depths by
# input order. A caller whose object sort breaks ties explicitly passes
# depth_presort=false and receives catalogue triangle order instead.
func mapping(object: Dictionary, polygon: Dictionary, frame: Dictionary, palette: Array, primitive_gate: bool = true, motion_anchor: float = NAN, depth_presort: bool = true) -> Array:
	last_reason = "unsupported source face"
	if not ready or not supported_palette(palette): return []
	var shape := int(object.get("shape_index",-1))
	if shape not in models or int(polygon.get("fill_mode",0))!=1: return []
	var model: Dictionary = models[shape]
	var source_root := int(object.get("root",-1))
	var primitive := int(polygon.get("primitive",-1))
	if source_root not in model.roots or primitive not in model.roots[source_root] or primitive not in model.faces: return []
	var face: Dictionary = model.faces[primitive]
	var points = polygon.get("camera_vertices",[])
	if not points is Array: return []
	var positions: PackedVector3Array
	# Exact serialized face identity, camera anchors and every frame scalar that
	# anchor_frame reads (projection centre, focal length, near plane) permit
	# reuse only of transformed positions, never clipping, UVs, motion, palette
	# acceptance, ownership or a previous frame result. Packed arrays have
	# value/copy-on-write semantics; callers cannot poison an entry.
	var position_key := var_to_bytes([shape,primitive,points,frame.get("center"),frame.get("focal_pixels"),frame.get("near_raw")])
	var cached = _positions.get(position_key)
	if cached==null:
		cached = _retired_positions.get(position_key)
		if cached!=null: _remember_positions(position_key,cached)
	if cached!=null:
		positions = cached[0]
		max_anchor_error = maxf(max_anchor_error,float(cached[1]))
		position_cache_hits += 1
	else:
		position_cache_misses += 1
		var fit := anchor_frame(face.source,points,frame)
		if fit.is_empty(): last_reason="source anchor fit unavailable"; return []
		max_anchor_error = maxf(max_anchor_error,float(fit.error))
		positions.resize(face.positions.size())
		if not fit.get("piecewise",false) and face.position_coefficients.size()==face.positions.size()*3:
			var coefficients: PackedFloat64Array = face.position_coefficients
			var camera_origin: Vector3 = fit.camera
			var cu: Vector3 = fit.cu
			var cv: Vector3 = fit.cv
			var cn: Vector3 = fit.cn
			for i in face.positions.size():
				positions[i] = camera_origin+cu*coefficients[i*3]+cv*coefficients[i*3+1]+cn*coefficients[i*3+2]
		else:
			# Source-rounding interpolation keeps the complete original path.
			for i in face.positions.size():
				positions[i] = transform_point(face.positions[i],fit)
		_remember_positions(position_key,[positions,float(fit.error)])
	# Complete attributed corners are face-local too. Clipping only reads them;
	# all returned arrays are newly allocated for this mapping invocation.
	var moving := is_finite(motion_anchor)
	var mapped_corners: Array = []
	var projected_corners := PackedVector2Array()
	var near_y := float(frame.near_raw)
	var cx := float(frame.center[0]) if not primitive_gate else 0.0
	var cy := float(frame.center[1]) if not primitive_gate else 0.0
	var focal := float(frame.focal_pixels)
	var compiled: FaceMap = face.get("compiled")
	var source_corners: Array = [] if compiled else face.corners
	var count: int = compiled.positions.size() if compiled else source_corners.size()
	for i in count:
		var corner: Variant = null
		var point: Vector3
		if compiled:
			point = positions[compiled.positions[i]]
			if moving and compiled.motion.has(i): corner = compiled.motion[i]
		else:
			corner = source_corners[i]
			point = positions[corner.position]
		var vertex: Array=[point.x,point.y,point.z]
		var mark: int = corner.motion_mark if moving and corner != null else 0
		if mark==1: vertex.append_array(wheel_mark(corner.raw,corner.wheel_center,corner.wheel_radius,motion_anchor))
		elif mark==2: vertex.append_array([(float(corner.raw[1])+motion_anchor)/12.0,0.0])
		else: vertex.append_array(compiled.extras[i] if compiled else corner.extras)
		mapped_corners.append(vertex)
		if not primitive_gate:
			projected_corners.append(Geometry.project(vertex,frame) if point.y>=near_y else Vector2.ZERO)
	var triangles: Array = compiled.indices if compiled else face.triangles
	var depths := PackedFloat64Array()
	depths.resize(triangles.size())
	for i in triangles.size():
		var corners: Variant = triangles[i] if compiled else triangles[i].corner_indices
		var depth := 0.0
		depth += float(mapped_corners[corners[0]][1]); depth += float(mapped_corners[corners[1]][1]); depth += float(mapped_corners[corners[2]][1])
		depths[i] = depth
	var order: Array = range(triangles.size())
	# Same comparator over the same catalogue-order sequence as the shipped
	# sort of triangle records, so the permutation (ties included) is identical.
	if depth_presort: order.sort_custom(func(x,y): return depths[x]>depths[y])
	var result: Array = []
	var screen := PackedVector2Array([Vector2.ZERO,Vector2.ZERO,Vector2.ZERO])
	for slot in order:
		var corners: Variant = triangles[slot] if compiled else triangles[slot].corner_indices
		var a: Array = mapped_corners[corners[0]]
		var b: Array = mapped_corners[corners[1]]
		var c: Array = mapped_corners[corners[2]]
		var depth: float = depths[slot]
		var clipped: Array
		if primitive_gate:
			clipped = clip_to_source([a,b,c],points,frame)
		elif float(a[1])>=near_y and float(b[1])>=near_y and float(c[1])>=near_y:
			# Geometry.triangle_vertices minus its redundant near clip: the same
			# double-precision 3-vertex winding fast path and vertex order, then
			# the same native triangulator for near-degenerate screen triangles.
			var da := float(a[1]); var db := float(b[1]); var dc := float(c[1])
			var x0 := cx+float(a[0])*focal/da; var y0 := cy-float(a[2])*focal/da
			var x1 := cx+float(b[0])*focal/db; var y1 := cy-float(b[2])*focal/db
			var x2 := cx+float(c[0])*focal/dc; var y2 := cy-float(c[2])*focal/dc
			var area2 := (x1-x0)*(y2-y0)-(y1-y0)*(x2-x0)
			if area2>0.01: clipped = [a,b,c]
			elif area2<-0.01: clipped = [c,b,a]
			else:
				screen[0]=projected_corners[corners[0]]
				screen[1]=projected_corners[corners[1]]
				screen[2]=projected_corners[corners[2]]
				clipped = []
				for index in Geometry2D.triangulate_polygon(screen): clipped.append(mapped_corners[corners[index]])
		else:
			clipped = Geometry.triangle_vertices([a,b,c],frame)
		if clipped.is_empty(): continue
		if compiled:
			result.append({"points":clipped,"color":compiled.colours[slot],"depth":depth,"kind":compiled.moving[slot] if moving else compiled.still[slot]})
		else:
			var triangle: Dictionary = triangles[slot]
			result.append({"points":clipped,"color":triangle.color,"depth":depth,"kind":triangle.moving_kind if moving else triangle.structure_kind})
	last_reason = "" if not result.is_empty() else "fully clipped source face"
	return result

static func _flag(dict: Dictionary, key: String, fallback: bool) -> bool:
	var value: Variant = dict.get(key)
	if value is bool: return value
	if value is int or value is float: return is_finite(float(value)) and float(value)!=0.0
	return fallback

static func water_surface(object: Dictionary, polygon: Dictionary) -> bool:
	var raw_shape: Variant = object.get("shape_index")
	if not _nonneg_int_ok(raw_shape): return false
	var shape: int = int(raw_shape)
	if _flag(object,"dynamic_instance",true) or not _flag(object,"static_path",false) or shape not in WATER: return false
	var raw_root: Variant = object.get("root")
	var raw_primitive: Variant = polygon.get("primitive")
	var raw_fill: Variant = polygon.get("fill_mode")
	if not _nonneg_int_ok(raw_root) or not _nonneg_int_ok(raw_primitive) or not _nonneg_int_ok(raw_fill): return false
	if int(raw_root)!=WATER[shape][0] or int(raw_primitive) not in WATER[shape][1] or int(raw_fill)!=1: return false
	var colors: Variant = polygon.get("colors")
	if not colors is Array or colors.size()!=2: return false
	return _nonneg_int_ok(colors[0]) and _nonneg_int_ok(colors[1]) and int(colors[0])==4 and int(colors[1])==4

func bridge_line_colour_index(object: Dictionary, polygon: Dictionary, palette: Array) -> int:
	var shape:=int(object.get("shape_index",-1))
	if not ready or shape not in BRIDGE_SHAPES or shape not in models or not supported_palette(palette):return -1
	if not _flag(object,"static_path",false) or _flag(object,"dynamic_instance",false):return -1
	var model:Dictionary=models[shape]
	var root_id:=int(object.get("root",-1));var pid:=int(polygon.get("primitive",-1))
	if root_id not in model.roots or pid not in model.roots[root_id] or pid not in model.faces:return -1
	var face:Dictionary=model.faces[pid]
	if not face.has("line_colour") or polygon.get("camera_vertices",[]).size()!=2:return -1
	var colours=polygon.get("colors",[])
	if not colours is Array or colours.size()!=2:return -1
	# JSON numbers load as floats; trace adapters may supply integers. Array
	# equality is type-sensitive in Godot, while scalar numeric equality is not.
	if colours[0]!=face.line_source_colours[0] or colours[1]!=face.line_source_colours[1]:return -1
	return int(colour_indices.get(colour_key(face.line_colour),-1))

func is_terrain(object: Dictionary) -> bool:
	var raw_shape: Variant = object.get("shape_index")
	return not _flag(object,"dynamic_instance",false) and _nonneg_int_ok(raw_shape) and int(raw_shape) in terrain_shapes

func load_tree(root: String) -> void:
	revision += 1
	tree_texture = null
	tree_metadata.clear()
	var path := root.path_join("local-art/pc-modern/tree.json")
	if not _file_exists(path): return
	var metadata = JSON.parse_string(_read_text(path))
	if not metadata is Dictionary: return
	if int(metadata.get("schema",-1))!=1 or int(metadata.get("shape_index",-1))!=103: return
	if metadata.get("file","")!="tree.png" or metadata.get("sha256","")!=TREE_HASH or float(metadata.get("alpha_cutoff",0))!=0.85: return
	var texture_path := root.path_join("local-art/pc-modern/tree.png")
	if not _file_exists(texture_path): return
	# This author-approved generated asset is immutable, including alpha.
	if _sha256(texture_path)!=TREE_HASH: return
	var image := _read_image(texture_path)
	if image==null or image.get_size()!=Vector2i(1024,1536): return
	image.generate_mipmaps()
	tree_texture = ImageTexture.create_from_image(image)
	tree_metadata = metadata

## Tactical conifer atlas: 4 trees x 2 views, albedo row over a companion row,
## each cell with its own coverage-preserving mips, shipped as the exact RGBA8
## mip chain in one zstd frame (decodes several times faster than PNG). Pinned
## like every authored texture; any mismatch leaves Tactical on the pinned
## illustration.
func load_tactical_trees(root: String) -> bool:
	tactical_tree_texture = null
	var directory := root.path_join(TACTICAL_TREE_DIR)
	var manifest_path := directory.path_join("manifest.json")
	var raw := _read_bounded(manifest_path)
	if raw.is_empty(): return false
	var manifest = JSON.parse_string(raw.get_string_from_utf8())
	if not valid_tree_manifest(manifest): return false
	var packed := _read_bounded(directory.path_join("atlas.rgba.zst"))
	if packed.is_empty(): return false
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	hashing.update(packed)
	if hashing.finish().hex_encode()!=TACTICAL_TREE_HASH: return false
	var image := tactical_tree_image(packed.decompress(tactical_tree_chain_bytes(),FileAccess.COMPRESSION_ZSTD))
	if image==null: return false
	tactical_tree_texture = ImageTexture.create_from_image(image)
	return true

static func valid_tree_manifest(manifest: Variant) -> bool:
	# Check exact numbers before conversion: int(2.5) used to accept a
	# different schema, and null fields could abort the fallback path.
	if not manifest is Dictionary: return false
	for key in ["schema","shape_index","alpha_cutoff","bytes"]:
		if typeof(manifest.get(key)) not in [TYPE_INT,TYPE_FLOAT]: return false
	if not manifest.get("file") is String or not manifest.get("sha256") is String or not manifest.get("atlas_size") is Array: return false
	return (manifest.get("schema")==2
		and manifest.get("shape_index")==103 and manifest.get("file")=="atlas.rgba.zst"
		and manifest.get("sha256")==TACTICAL_TREE_HASH
		and manifest.get("atlas_size")==[float(TACTICAL_TREE_SIZE.x),float(TACTICAL_TREE_SIZE.y)]
		and manifest.get("alpha_cutoff")==0.5 and manifest.get("bytes")==tactical_tree_chain_bytes())

## First use by the Tactical daylight program loads the atlas (once per
## load_assets); Modern and every other program never read or decode it.
func ensure_tactical_trees() -> Texture2D:
	if not _tactical_tree_tried and _tactical_tree_root!="":
		_tactical_tree_tried = true
		load_tactical_trees(_tactical_tree_root)
	return tactical_tree_texture

## Bytes of the full RGBA8 mip chain Godot expects for the atlas size.
static func tactical_tree_chain_bytes() -> int:
	var size := TACTICAL_TREE_SIZE
	var total := size.x*size.y*4
	while size!=Vector2i.ONE:
		size = Vector2i(maxi(size.x>>1,1),maxi(size.y>>1,1))
		total += size.x*size.y*4
	return total

static func tactical_tree_image(chain: PackedByteArray) -> Image:
	if chain.size()!=tactical_tree_chain_bytes(): return null
	var image := Image.create_from_data(TACTICAL_TREE_SIZE.x,TACTICAL_TREE_SIZE.y,true,Image.FORMAT_RGBA8,chain)
	return image if image!=null and not image.is_empty() and image.has_mipmaps() else null

static func tree_colour_variant(object: Dictionary, frame: Dictionary) -> float:
	# Stable source placement, not painter-slot identity, camera angle or time.
	var delta=object.get("world_delta",[])
	var origin=frame.get("world_position_raw",[])
	if not vector_ok(delta) or not vector_ok(origin): return 0.5
	var x:=roundi(float(delta[0])+float(origin[0]))
	var y:=roundi(float(origin[1])-float(delta[1]))
	return float(posmod(x*31+y*17,257))/256.0

const TREE_SOURCES := {
	10549: [[-160,0,128],[160,0,128],[0,0,480]],
	10564: [[0,160,128],[0,-160,128],[0,0,480]],
	10541: [[-32,0,0],[32,0,0],[32,0,128],[-32,0,128]],
	10571: [[0,32,128],[0,32,0],[0,-32,0],[0,-32,128]]
}
const TREE_UVS := {
	10549: [Vector2(0.0,0.805),Vector2(1.0,0.805),Vector2(0.5,0.005)],
	10564: [Vector2(1.0,0.805),Vector2(0.0,0.805),Vector2(0.5,0.005)],
	10541: [Vector2(0.4,0.995),Vector2(0.6,0.995),Vector2(0.6,0.805),Vector2(0.4,0.805)],
	10571: [Vector2(0.6,0.805),Vector2(0.6,0.995),Vector2(0.4,0.995),Vector2(0.4,0.805)]
}

func tree_mapping(object: Dictionary, polygon: Dictionary, frame: Dictionary, palette: Array) -> Array:
	if tree_texture==null or int(object.get("shape_index",-1))!=103 or int(object.get("root",-1))!=10523: return []
	var primitive := int(polygon.get("primitive",-1))
	if not TREE_SOURCES.has(primitive) or not supported_palette(palette): return []
	var source: Array = TREE_SOURCES[primitive]
	var points: Array = polygon.get("camera_vertices",[])
	if source.size()!=points.size() or anchor_frame(source,points,frame).is_empty(): return []
	return Geometry.textured_triangles(points,TREE_UVS[primitive],frame)

static func colour_key(rgb: Array) -> String:
	return "%d,%d,%d"%[int(rgb[0]),int(rgb[1]),int(rgb[2])]

# Instrumented logical asset I/O operations. Frame mapping calls none of these.
func _file_exists(path: String) -> bool:
	disk_io_count += 1
	return FileAccess.file_exists(path)
func _sha256(path: String) -> String:
	disk_io_count += 1
	return FileAccess.get_sha256(path)
func _read_text(path: String) -> String:
	disk_io_count += 1
	return FileAccess.get_file_as_string(path)
func _read_image(path: String) -> Image:
	disk_io_count += 1
	return Image.load_from_file(path)
func _read_bounded(path: String) -> PackedByteArray:
	if not _file_exists(path): return PackedByteArray()
	disk_io_count += 1
	var file := FileAccess.open(path,FileAccess.READ)
	if file == null or file.get_length()>32*1024*1024: return PackedByteArray()
	return file.get_buffer(file.get_length())

# One pass-wide {[pointer, shape]: [first actor, match count]} index over the
# paired world snapshot. Build it once per pass and hand it to every lookup.
static func dynamic_index(pass_data: Dictionary) -> Dictionary:
	var index: Dictionary = {}
	var world = pass_data.get("world")
	if not world is Dictionary or not world.get("dynamic") is Array: return index
	for actor in world.dynamic:
		if not actor is Dictionary: continue
		var key := [int(actor.get("pointer",-2)),int(actor.get("shape_index",-2))]
		if key in index: index[key][1]+=1
		else: index[key]=[actor,1]
	return index

# Without a caller index, an allocation-free early-exit scan; building an
# index per call would cost more than the scan it replaces.
static func running_gear_anchor(object: Dictionary, pass_data: Dictionary, actors = null) -> float:
	if not _flag(object,"dynamic_instance",false): return NAN
	var pointer := int(object.get("pointer",-1))
	var shape := int(object.get("shape_index",-1))
	# The first matching actor decides in both paths.
	var actor = null
	if actors is Dictionary:
		var entry = actors.get([pointer,shape])
		if entry!=null: actor=entry[0]
	else:
		var world = pass_data.get("world")
		if not world is Dictionary or not world.get("dynamic") is Array: return NAN
		for candidate in world.dynamic:
			if candidate is Dictionary and int(candidate.get("pointer",-2))==pointer and int(candidate.get("shape_index",-2))==shape:
				actor=candidate
				break
	if actor==null: return NAN
	var position=actor.get("world_position_raw",[])
	if not position is Array or position.size()!=3: return NAN
	for value in position:
		if not (value is int or value is float) or not is_finite(float(value)): return NAN
	# A deterministic world-position marking phase, not an odometer or
	# physical tangential-travel reconstruction. No camera/yaw/time input.
	return float(position[0])+sqrt(2.0)*float(position[1])
