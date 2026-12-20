extends "res://scripts/pc_modern_assets.gd"
## Optional complete roster, validated pair fallback, then incumbent rendering.
var albedo_atlas: Texture2D
var normal_atlas: Texture2D
var orm_atlas: Texture2D
var finish_plate: Texture2D
var cow_albedo: Texture2D
const BounceGeometry = preload("res://scripts/surface_bounce.gd")
var gpu_only:=false
var detail_status := "Tactical vehicle pair unavailable"
var gpu_faces:Dictionary={}
var gpu_groups:Dictionary={}
var hind_shell:Array=[]
var fragment_sets:Dictionary={}
var gpu_heads:Dictionary={}
var gpu_poses:Dictionary={}
## Optional diagnostic meshes only: live group meshes/materials are never edited.
var cow_proof_groups:Dictionary={}
var cow_proof_status:="cow proof unavailable"
const Cabin = preload("res://scripts/hind_crew.gd")
const CrewPose=preload("res://scripts/pc_tactical_crew_pose.gd")
const MeshFinish=preload("res://scripts/pc_tactical_mesh_finish.gd")
const TripoPack=preload("res://scripts/pc_tactical_tripo.gd")
var tripo_pack=TripoPack.new()
var model_quality:=0
var grounding_bounds:Dictionary={}
var cpu_geometry_released:=false
## Authored material family per catalogue triangle, keyed shape -> primitive ->
## PackedByteArray in catalogue order. Read only while compiling GPU meshes.
var triangle_families:Dictionary={}
# Shader material families (UV2.x = family*4096 [+ piecewise anchor ids]).
# The shader picks response and weathering from the authored label instead of
# guessing a material from albedo colour. Unknown labels stay GENERIC.
const FAMILY_STRIDE:=4096.0
enum {FAMILY_GENERIC,FAMILY_PAINT,FAMILY_METAL,FAMILY_RUBBER,FAMILY_TRACK,FAMILY_WHEEL,FAMILY_GLASS,FAMILY_CLOTH,
	FAMILY_PLASTER,FAMILY_MASONRY,FAMILY_ROOF,FAMILY_SHEET,FAMILY_CONCRETE,FAMILY_TIMBER,FAMILY_WRECK,FAMILY_ROTOR,
	FAMILY_ORGANIC,FAMILY_GROUND,FAMILY_MARKING,FAMILY_WINDSCREEN}

static func material_family(material:String) -> int:
	if material in ["tyre"]:return FAMILY_RUBBER
	if material=="crew_head_helmet":return FAMILY_PAINT
	if material in ["crew_head_collar","crew_head_strap"]:return FAMILY_CLOTH
	if material.begins_with("crew_head_"):return FAMILY_ORGANIC
	if material in ["track","track_edge"]:return FAMILY_TRACK
	if material in ["wheel","hub"]:return FAMILY_WHEEL
	if material.contains("glass") or material.contains("optic") or material in ["lamp","architecture_water"]:return FAMILY_GLASS
	if material in ["hind_blade_dark","hind_tail_blade"]:return FAMILY_ROTOR
	if material in ["hind_aluminum","hind_exhaust_shroud","hind_exhaust_inner","crew_metal","bridge_steel","bridge_steel_dark","cabin_hardware"]:return FAMILY_METAL
	if material.begins_with("insignia_") or material in ["hind_bort_yellow","hind_tip_white"]:return FAMILY_MARKING
	if material in ["steel","olive","olive_edge","hatch","equipment","vent","red","signal_red"] or material.begins_with("hind_"):return FAMILY_PAINT
	if material in ["burnt","scorch","rust","exposed","architecture_char","ruin_char"]:return FAMILY_WRECK
	if material.begins_with("canvas") or material.begins_with("crew_cloth") or material.begins_with("crew_webbing") or material.begins_with("crew_equipment") or material.ends_with("_flag") or material.begins_with("us_flag") or material.begins_with("bridge_flag"):return FAMILY_CLOTH
	if material.contains("render") or material.contains("plaster") or material=="architecture_ochre":return FAMILY_PLASTER
	if material.contains("stone") or material.contains("brick") or material.contains("mortar"):return FAMILY_MASONRY
	if material.contains("tile") or material.contains("slate") or material=="roof_ridge" or material.begins_with("architecture_ochre_"):return FAMILY_ROOF
	if material.contains("zinc") or material.begins_with("bridge_hangar") or material=="bridge_roof_sheet":return FAMILY_SHEET
	if material.begins_with("bridge_concrete") or material=="bridge_seal":return FAMILY_CONCRETE
	if material.contains("wood") or material.contains("frame") or material.contains("sash") or material.contains("sill") or material.contains("door") or material=="architecture_trough":return FAMILY_TIMBER
	if material=="crew_skin" or material.begins_with("architecture_cow") or material in ["crew_boot","crew_sole"]:return FAMILY_ORGANIC
	if material.contains("void") or material.contains("dust") or material=="yard_grass":return FAMILY_GROUND
	return FAMILY_GENERIC

func family_of(shape:int,primitive:int,index:int) -> float:
	var families:PackedByteArray=triangle_families.get(shape,{}).get(primitive,PackedByteArray())
	return float(families[index]) if index<families.size() else 0.0

const ROSTER_SHAPES = [115,116,117,118,119,120,121,122,123,124,125,126,127,128,129,130,131,132,133,134,135,136,137,138,139,140,141,142,143,144,159,160,163,164]
const SCENE_SHAPES = [0,1,45,46,47,108,114,115,116,117,118,119,120,121,122,123,124,125,126,127,128,129,130,131,132,133,134,135,136,137,138,139,140,141,142,143,144,145,146,147,148,149,150,151,152,153,154,155,156,157,158,159,160,161,162,163,164]
# Bridges retain painter ordering; relief crews use opaque depth per source face.
const FLAT_SHAPES = [0,1,45,46,47,108,114]
const CREW_SHAPES = [161,162]
const PER_FACE_SHAPES = [0,1,45,46,47,108,114,161,162]
const SURFACE_PASSTHROUGH = {153:[27177],156:[28325]}
const BANK_SIZES = {"pair":Vector2i(2048,1024),"intact":Vector2i(4096,4096),"wreck":Vector2i(2048,2048),"scene":Vector2i(4096,4096),"bridge":Vector2i(2048,1024)}
# Byte offsets into the SHA-pinned revision only. Last entry is one byte
# past the models array. Read a single record instead of expanding the
# whole 96 MiB ASCII file to a 384 MiB Godot String.
const MODEL_OFFSETS := [
	1877,40176,78759,176094,273439,1315402,1832595,2379982,
	4685704,6285473,8615277,10368177,12694615,14463026,16792701,18660757,
	20995948,22995696,25274136,27239631,29632094,31399971,33357973,34939215,
	37340930,39077112,41393151,43146050,45531346,47301701,50009038,51161500,
	53372972,55255169,57764267,58655553,61164561,62055847,63800859,65170606,
	67111670,68279105,70220147,71387588,72744047,73908504,76249280,78745985,
	79975513,82423271,84787269,87056525,89435814,90500900,92997734,95509540,
	97875101,100240664,
]
const ROSTER_CATALOG_LIMIT = 96*1024*1024
var texture_banks:Dictionary={}
var shape_banks:Dictionary={}
var protected_lines:Dictionary={}
var protected_surfaces:Dictionary={}
var decoded_texture_bytes:=0

func clear_detail() -> void:
	cpu_geometry_released=false
	tripo_pack.clear_cache()
	hind_shell.clear()
	fragment_sets.clear()
	ready=false;models.clear();gpu_faces.clear();gpu_groups.clear();gpu_heads.clear();gpu_poses.clear();grounding_bounds.clear();triangle_families.clear()
	cow_proof_groups.clear();cow_proof_status="cow proof unavailable"
	clear_position_cache();texture_banks.clear();shape_banks.clear();protected_lines.clear();protected_surfaces.clear()
	colour_texture=null;colour_indices.clear();colour_packed_indices.clear();terrain_shapes.clear()
	albedo_atlas=null;normal_atlas=null;orm_atlas=null;finish_plate=null;cow_albedo=null;decoded_texture_bytes=0
	detail_status="Tactical vehicles unavailable";status="Modern assets unavailable"

static func face_has_geometry(face:Dictionary) -> bool:
	return bool(face.has_authored_triangles) if face.has("has_authored_triangles") else not face.triangles.is_empty()

func release_cpu_geometry() -> void:
	# Explicit GPU-only lifetime boundary, after full load_detail validation.
	# Working if: Web keeps every mesh and source admission anchor, while the
	# duplicate triangle/corner dictionaries no longer occupy its 2 GiB heap.
	# Reload with load_detail before any recompilation or CPU diagnostics.
	if not ready or cpu_geometry_released:return
	for model:Dictionary in models.values():
		for face:Dictionary in model.faces.values():
			face.has_authored_triangles=not face.triangles.is_empty()
			for key:String in ["triangles","positions","corners","position_coefficients"]:face.erase(key)
	clear_position_cache()
	cpu_geometry_released=true

func mapping(object:Dictionary,polygon:Dictionary,frame:Dictionary,palette:Array,primitive_gate:bool=true,motion_anchor:float=NAN,depth_presort:bool=true) -> Array:
	if cpu_geometry_released:return []
	return super.mapping(object,polygon,frame,palette,primitive_gate,motion_anchor,depth_presort)

func load_detail(root: String) -> bool:
	clear_detail();revision+=1;last_reason=""
	detail_status="Tactical vehicles unavailable"
	var base:=load_catalogue(root)
	if base.is_empty():return false
	# This private catalogue supplies only the verified source registry,
	# bounds, status and bridge lines. The roster (or pair fallback) supplies
	# its own triangles. Don't retain a second mesh set throughout upload.
	for source:Dictionary in base.models:
		source.erase("triangles")
	var roster:=root.path_join("local-art/pc-tactical-roster-v1")
	if FileAccess.file_exists(roster.path_join("manifest.json")):
		if load_candidate(roster,base,true):
			tripo_pack.load_manifest(root)
			tripo_pack.set_quality(model_quality)
			detail_status="Blender-authored full Tactical vehicle roster preloaded"
			return true
		var failure:=last_reason
		clear_detail();last_reason=failure
		# A failed candidate cannot leave mixed geometry or stale bank textures.
		# Legacy assets independently pass the same source/geometry gates.
	if load_candidate(root.path_join("local-art/pc-tactical-vehicles-v1"),base,false):
		detail_status="Validated Tactical M1A1/T-62 pair preloaded (full roster unavailable)"
		return true
	clear_detail()
	return false

func load_candidate(directory:String,base:Dictionary,roster:bool) -> bool:
	var raw:=_read_bounded(directory.path_join("manifest.json"))
	var manifest:Variant=JSON.parse_string(raw.get_string_from_utf8()) if not raw.is_empty() else null
	if not manifest is Dictionary or not manifest.get("files") is Dictionary:return reject_detail("manifest schema")
	var version:Variant=manifest.get("schema")
	if not (version is int or version is float) or ((version!=2 and version!=3) if roster else version!=1):return reject_detail("manifest schema")
	var scene:bool=roster and manifest.schema==3
	var expected:Array=(SCENE_SHAPES if scene else ROSTER_SHAPES) if roster else [115,125]
	var required_banks:Array=["pair","intact","wreck","scene","bridge"] if scene else ["pair","intact","wreck"]
	var bank_specs:Dictionary={}
	var filenames:Array=["catalog.json"]
	if roster:
		if not integer_list_matches(manifest.get("shapes"),expected) or not manifest.get("banks") is Dictionary or manifest.banks.size()!=required_banks.size():return reject_detail("exact roster and bank set")
		for bank:String in required_banks:
			var spec:Variant=manifest.banks.get(bank)
			if not spec is Dictionary or not integer_list_matches(spec.get("size"),[BANK_SIZES[bank].x,BANK_SIZES[bank].y]) or not spec.get("maps") is Dictionary or spec.maps.size()!=3:return reject_detail("bank dimensions and maps")
			for kind:String in ["albedo","normal","orm"]:
				var name:=bank+"-"+kind+".png"
				if spec.maps.get(kind)!=name:return reject_detail("bank map filename")
				filenames.append(name)
			bank_specs[bank]=spec.maps
	else:
		bank_specs["pair"]={"albedo":"albedo.png","normal":"normal.png","orm":"orm.png"}
		filenames.append_array(["albedo.png","normal.png","orm.png"])
	if manifest.files.size()!=filenames.size():return reject_detail("manifest file set")
	for name:String in filenames:
		if not manifest.files.get(name) is String or _sha256(directory.path_join(name))!=manifest.files[name]:return reject_detail("file hash")
	var streamed:bool=gpu_only and scene and manifest.files["catalog.json"]==MeshFinish.CATALOGUE
	var file:FileAccess
	if roster:
		file=FileAccess.open(directory.path_join("catalog.json"),FileAccess.READ)
		if file==null or file.get_length()>ROSTER_CATALOG_LIMIT:return reject_detail("catalogue size")
		disk_io_count+=1
		if streamed:
			if MODEL_OFFSETS.size()!=expected.size()+1 or MODEL_OFFSETS[-1]>=file.get_length():return reject_detail("roster boundaries")
			raw=file.get_buffer(MODEL_OFFSETS[0])
			file.seek(MODEL_OFFSETS[-1]-1)
			raw.append_array(file.get_buffer(file.get_length()-file.get_position()))
		else:raw=file.get_buffer(file.get_length())
	else:raw=_read_bounded(directory.path_join("catalog.json"))
	var data:Variant=JSON.parse_string(raw.get_string_from_utf8()) if not raw.is_empty() else null
	raw=PackedByteArray()
	if not data is Dictionary or data.get("schema")!=1 or data.get("sources")!=base.sources or data.get("source_registry")!=base.source_registry:return reject_detail("catalogue source pins")
	if not data.get("models") is Array or (not streamed and data.models.size()!=expected.size()):return reject_detail("model count")
	var accepted:Dictionary={};var selected_banks:Dictionary={};var heads:Dictionary={}
	var retained:Dictionary={}
	var remnants:Dictionary={}
	for index in expected.size():
		var model:Variant
		if streamed:
			file.seek(MODEL_OFFSETS[index])
			var length:int=MODEL_OFFSETS[index+1]-MODEL_OFFSETS[index]-1
			model=JSON.parse_string(file.get_buffer(length).get_string_from_utf8())
		else:
			model=data.models[index]
		if not model is Dictionary or not model.get("triangles") is Array:return reject_detail("model triangles")
		if model.triangles.is_empty() or model.triangles.size()>8192 or model.get("status") not in ["authored_mesh","partial_opaque"]:return reject_detail("authored triangle budget")
		var id:Variant=model.get("shape_index")
		if not (id is int or id is float) or not is_finite(float(id)) or float(id)!=floor(float(id)):return reject_detail("integer shape id")
		var shape:=int(id)
		if shape not in expected or shape in accepted:return reject_detail("unique approved shape")
		var bank:Variant=model.get("texture_bank","pair" if not roster else "")
		if not bank is String or bank not in bank_specs:return reject_detail("model texture bank")
		selected_banks[shape]=bank
		if shape < 0 or shape >= base.models.size() or not base.models[shape] is Dictionary:return reject_detail("missing source model")
		var source:Dictionary=base.models[shape]
		if model.has("command_head"):
			if not validate_command_head(model.command_head,source,model.triangles.size()):return reject_detail("command head schema")
			heads[shape]={"data":model.command_head,"roots":source.roots.filter(func(r):return r.command_pointers.any(func(v):return float(v)==float(model.command_head.command_offset))).map(func(r):return int(r.offset))}
		var source_bounds:Variant=source.get("source_bounds")
		if not source_bounds is Dictionary or not vector_ok(source_bounds.get("min")) or not vector_ok(source_bounds.get("max")):return reject_detail("source bounds schema")
		if model.has("presentation_pose") and not CrewPose.validate(model.presentation_pose,source,model.get("command_head")):return reject_detail("presentation pose schema and bounds")
		var expected_status:String="partial_opaque" if source.get("status")=="partial_opaque" else "authored_mesh"
		if model.get("status")!=expected_status:return reject_detail("partial source status")
		if not integer_list_matches(model.get("source_passthrough",[]),SURFACE_PASSTHROUGH.get(shape,[]) if scene else []):return reject_detail("source passthrough")
		if scene and shape in SURFACE_PASSTHROUGH:
			var primitives:Dictionary={}
			for primitive in source.source_primitives:primitives[int(primitive.id)]=true
			for primitive in SURFACE_PASSTHROUGH[shape]:
				if primitive not in primitives:return reject_detail("pinned passthrough primitive")
		if source.shape_index!=shape or model.get("source_bounds")!=source.source_bounds:return reject_detail("original source bounds")
		for field in REGISTRY_FIELDS:
			if model.has(field):return reject_detail("embedded registry decode")
			model[field]=source[field]
		# Published bridge colour annotations omit their decoded endpoints and
		# prefix. Rejoin only the pinned incumbent records, as Modern does.
		if shape in BRIDGE_SHAPES:
			var bridge_lines:Variant=source.get("source_lines",[])
			if not bridge_lines is Array:return reject_detail("bridge source lines")
			model.source_lines=bridge_lines.duplicate(true)
		for triangle in model.triangles:
			if not triangle is Dictionary or not triangle.get("uvs") is Array:return reject_detail("triangle UVs")
			var vertices:Variant=triangle.get("vertices")
			if not vertices is Array or vertices.size()!=3:return reject_detail("triangle vertices")
			if not _nonneg_int_ok(triangle.get("source_primitive")):return reject_detail("triangle source primitive")
			for point in vertices:
				if not vector_ok(point):return reject_detail("finite vertex")
				for axis in 3:
					var lo_a:float=float(source.source_bounds.min[axis])
					var hi_a:float=float(source.source_bounds.max[axis])
					# True 1:1 Mi-24D/V main rotor sweep (17.30m rotor / 17.51m hull -> R=352u) on
					# paired rotor-spin states (163/164): presentation-only; source_bounds stay exact.
					if (shape==163 or shape==164) and (axis==0 or axis==1):
						lo_a=minf(lo_a,-356.0 if axis==0 else -365.0)
						hi_a=maxf(hi_a,356.0)
					# 90%-scale port tail rotor (R=72u) sweep aft and above; presentation-only.
					if (shape==163 or shape==164) and axis==1:lo_a=minf(lo_a,-450.0)
					if (shape==163 or shape==164) and axis==2:hi_a=maxf(hi_a,205.0)
					if point[axis]<lo_a-0.00001 or point[axis]>hi_a+0.00001:return reject_detail("source bounded vertex")
		# These exact two flag primitives always use incumbent authored facets.
		# Their subpixel/collinear stars have no useful texture UV area. Exclude
		# them before UV compilation, retaining the ordinary body UV gate intact.
		if scene and shape in SURFACE_PASSTHROUGH:
			model.triangles=model.triangles.filter(func(t):return int(t.get("source_primitive",-1)) not in SURFACE_PASSTHROUGH[shape])
		if scene and manifest.files["catalog.json"] == MeshFinish.CATALOGUE:
			MeshFinish.finish(model)
			if shape==163 or shape in WRECK_ART:
				fragment_sets[shape]=preload("res://scripts/wreck_field.gd").compile(model)
			if shape==163:hind_shell=preload("res://scripts/hind_breakup.gd").compile(model)
			if shape in WRECK_ART:remnants[shape+1]=_salvage(model)
			if shape in remnants:_scatter_debris(model,WRECK_ART[shape-1])
			if shape==157 and not _fit_millos(model):return reject_detail("MillOS cow mesh")
		# configure() appends each primitive's triangles in catalogue order.
		var families:Dictionary={}
		for triangle:Dictionary in model.triangles:
			var primitive:int=int(triangle.source_primitive)
			if primitive not in families:families[primitive]=PackedByteArray()
			var family:=material_family(str(triangle.get("material","")))
			if shape in Cabin.ROAD and triangle.get("component","") in Cabin.WINDOWS:
				family=FAMILY_WINDSCREEN
			families[primitive].append(family)
		triangle_families[shape]=families
		accepted[shape]=true
		if streamed:
			if not _compile_batch({"schema":1,"models":[model]},heads,scene,remnants):return false
			# The renderer needs source anchors, ownership and GPU buffers only.
			cpu_geometry_released=false
			release_cpu_geometry()
			retained[shape]=models[shape]
			heads.clear()
	if streamed:
		if retained.size()!=expected.size():return reject_detail("streamed roster count")
		models=retained
		file.close()
	else:
		if not _compile_batch(data,heads,scene,remnants):return false
		if gpu_only:release_cpu_geometry()
	data=null
	var loaded_banks:Dictionary={};var bytes:=0
	for bank:String in bank_specs:
		var textures:Array[Texture2D]=[]
		for kind:String in ["albedo","normal","orm"]:
			var pixels:=Image.load_from_file(directory.path_join(bank_specs[bank][kind]));disk_io_count+=1
			if pixels==null or pixels.is_empty() or pixels.get_size()!=BANK_SIZES[bank]:return reject_detail("decoded map dimensions")
			pixels.generate_mipmaps();bytes+=pixels.get_data_size()
			textures.append(ImageTexture.create_from_image(pixels))
			# Release the mip chain before evaluating the next PNG decode.
			pixels = null
		loaded_banks[bank]=textures
	texture_banks=loaded_banks;shape_banks=selected_banks;decoded_texture_bytes=bytes
	albedo_atlas=texture_banks.pair[0];normal_atlas=texture_banks.pair[1];orm_atlas=texture_banks.pair[2]
	if roster: Cabin.preload_faces()
	finish_plate=preload("res://scripts/cover_scene.gd").surface_plate()
	return true

func _compile_batch(data:Dictionary,heads:Dictionary,scene:bool,remnants:Dictionary) -> bool:
	if not configure(data):clear_detail();return reject_detail("geometry and UV schema")
	if models.size()!=data.models.size():clear_detail();return reject_detail("configured model count")
	for shape in models:
		if scene and shape in SURFACE_PASSTHROUGH:
			protected_surfaces[shape]={}
			for primitive in SURFACE_PASSTHROUGH[shape]:protected_surfaces[shape][primitive]=true
	# Exclude exact passthrough flags: their tall poles are not building footings.
	for shape in models:
		var low:=INF;var high:=-INF
		for face:Dictionary in models[shape].faces.values():
			for triangle:Dictionary in face.triangles:
				for point:Array in triangle.vertices:low=minf(low,point[2]);high=maxf(high,point[2])
		grounding_bounds[shape]=Vector2(low,high) if is_finite(low) and is_finite(high) else Vector2.ZERO
	compile_gpu_faces();compile_gpu_groups(data,remnants)
	for shape in heads:
		var head:Dictionary=heads[shape].data
		var positions:=PackedVector3Array();var uvs:=PackedVector2Array()
		for triangle:Dictionary in head.triangles:
			for i in 3:positions.append(vec(triangle.vertices[i]));uvs.append(Vector2(triangle.uvs[i][0],triangle.uvs[i][1]))
		var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=positions;arrays[Mesh.ARRAY_TEX_UV]=uvs
		var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		gpu_heads[shape]={"mesh":mesh,"triangles":head.triangles.size(),"command_offset":head.command_offset,"roots":heads[shape].roots}
	compile_gpu_poses(data)
	triangle_families.clear()
	for shape in models:
		for primitive in models[shape].faces:
			if primitive not in protected_surfaces.get(shape,{}) and not models[shape].faces[primitive].triangles.is_empty() and primitive not in gpu_faces[shape]:clear_detail();return reject_detail("compiled GPU face")
	for shape in models:
		var lines:Dictionary={}
		for primitive in models[shape].faces:
			if models[shape].faces[primitive].source.size()==2:lines[primitive]=true
		if not lines.is_empty():protected_lines[shape]=lines
	return true

func bind_finish(material: ShaderMaterial, shape: int) -> void:
	# Reset on every pool reuse, including fallback faces and wrecks.
	material.set_shader_parameter("open_wreck",false)
	var paint:=bank_for_shape(shape-1) if shape-1 in WRECK_ART else []
	material.set_shader_parameter("wreck_paint",null if paint.is_empty() else paint[0])
	material.set_shader_parameter("road_seat",Cabin.ROAD.get(shape,Vector4.ZERO))
	material.set_shader_parameter("road_style",float(Cabin.STYLES.find(shape)))
	material.set_shader_parameter("farm_skin",shape==157 and cow_albedo!=null)
	if shape==157:material.set_shader_parameter("cow_albedo",cow_albedo)
	material.set_shader_parameter("varnish",finish_plate)
	material.set_shader_parameter("has_finish",finish_plate!=null)

static func validate_command_head(value:Variant,source:Dictionary,body_count:int) -> bool:
	if int(source.shape_index) not in CREW_SHAPES or not value is Dictionary or value.get("schema")!=1:return false
	var command:Dictionary={}
	for observed:Dictionary in source.get("visual_commands",[]):
		if observed.command_offset==value.get("command_offset") and integer_list_matches(value.get("command"),observed.command_bytes):command=observed;break
	if command.is_empty() or not integer_list_matches(command.command_bytes,[170,15,2,171]) or not vector_ok(command.center_raw) or vec(command.center_raw)!=Vector3.ZERO:return false
	if not source.roots.any(func(r):return r.command_pointers.any(func(v):return float(v)==float(command.command_offset))):return false
	var triangles:Variant=value.get("triangles")
	if not triangles is Array or triangles.size()<100 or triangles.size()>4096 or triangles.size()+body_count>8192:return false
	for triangle in triangles:
		if not triangle is Dictionary or triangle.get("source_primitive")!=command.command_offset:return false
		var vertices:Variant=triangle.get("vertices");var uv:Variant=triangle.get("uvs")
		if not vertices is Array or vertices.size()!=3 or not uv is Array or uv.size()!=3:return false
		for point in vertices:
			if not vector_ok(point) or absf(point[1])>1.0 or point[0]*point[0]+point[2]*point[2]>1.000001:return false
		if (vec(vertices[1])-vec(vertices[0])).cross(vec(vertices[2])-vec(vertices[0])).length_squared()<1e-18:return false
		for point in uv:
			if not point is Array or point.size()!=2:return false
			for number in point:
				if not (number is int or number is float) or not is_finite(float(number)) or number<0 or number>1:return false
		if absf((Vector2(uv[1][0],uv[1][1])-Vector2(uv[0][0],uv[0][1])).cross(Vector2(uv[2][0],uv[2][1])-Vector2(uv[0][0],uv[0][1])))<1e-12:return false
	return true


static func integer_list_matches(value:Variant,expected:Array) -> bool:
	if not value is Array or value.size()!=expected.size():return false
	for i in expected.size():
		if not (value[i] is int or value[i] is float) or float(value[i])!=float(expected[i]):return false
	return true

func reject_detail(reason:String) -> bool:
	last_reason=reason
	return false

func bank_for_shape(shape:int) -> Array:
	return texture_banks.get(shape_banks.get(shape,""),[])

func has_tripo_shape(shape:int) -> bool:
	return ready and model_quality>0 and tripo_pack.has_shape(shape)

func set_model_quality(level:int) -> bool:
	var clamped:int=level if level in tripo_pack.available_tiers else 0
	var changed:bool=(clamped!=model_quality)
	model_quality=clamped
	if tripo_pack.set_quality(clamped): changed=true
	if changed: revision+=1
	return changed

func grounding_height(shape:int,point:Vector3) -> float:
	# Independently observed bridges, flat crews, and aircraft keep neutral grounding;
	# ground-resting Hangar 47 receives base contact AO along its meadow footing.
	if (shape in PER_FACE_SHAPES and shape != 47) or shape in [163,164]:return 1.0
	var extent:Vector2=grounding_bounds.get(shape,Vector2.ZERO)
	return clampf((point.z-extent.x)/(extent.y-extent.x),0.0,1.0) if extent.y-extent.x>0.00001 else 1.0

# MillOS CowBody LOD: keep the original authored farm slots and proof order.
# Indexed rest position, original UV, and welded ear/tail branch per vertex.
const COW_SHA256 := "2d8cef5934489ab5195e700a3739c0602bcf849491275b72da404cbe285ef669"
func _fit_millos(model:Dictionary) -> bool:
	var path:="res://assets/millos_cow_v1.json"
	if FileAccess.get_sha256(path)!=COW_SHA256:return false
	var cow:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	var points:=Marshalls.base64_to_raw(cow.vertices).to_float32_array()
	var indices:=Marshalls.base64_to_raw(cow.indices)
	var skin:=Image.new()
	if skin.load_jpg_from_buffer(Marshalls.base64_to_raw(cow.albedo))!=OK:return false
	skin.generate_mipmaps()
	cow_albedo=ImageTexture.create_from_image(skin)
	var offset:=0
	for t:Dictionary in model.triangles:
		if not t.component.begins_with("architecture_cow_"):continue
		if t.source_primitive!=28751 or offset+6>indices.size():return false
		t.component="architecture_cow_millos"
		t.material="architecture_cow_coat"
		t.pasture=[]
		for k in 3:
			var i:=indices.decode_u16(offset)*9
			offset+=2
			t.vertices[k]=[points[i],points[i+1],points[i+2]]
			t.uvs[k]=[points[i+3],points[i+4]]
			for field in range(5,9):t.pasture.append(points[i+field])
	return offset==indices.size()

# Triangle order here matches configure(). Keep this short-lived lookup local
# to compilation; the streamed roster releases CPU geometry after each batch.
func _body_relief(model:Dictionary) -> Dictionary:
	var shape:=int(model.shape_index)
	var lookup:Dictionary={}
	if shape in preload("res://scripts/wreck_toss.gd").TANK_WRECKS:
		# In the pinned wreck catalogue the upper assembly follows the
		# grille and precedes loose debris. Preserve the rear and side trim.
		var upper:=false
		for t:Dictionary in model.triangles:
			var part:=str(t.get("component",""))
			if "turret" in part:upper=true
			if part=="detached_torn_side_plate":upper=false
			var keep:bool="side_skirt" in part or "fuel_drum" in part or "unditching_log" in part or "exhaust" in part or "rear_bin" in part
			var pid:=int(t.source_primitive)
			if pid not in lookup:lookup[pid]=[]
			lookup[pid].append(Vector4(0,0,0,-80) if upper and not keep else Vector4.ZERO)
		return lookup
	if shape not in MeshFinish.PROFILES:return lookup
	var profile:Array=MeshFinish.PROFILES[shape]
	for t:Dictionary in model.triangles:
		var pid:=int(t.source_primitive)
		var part:=str(t.get("component",""))
		var index:=MeshFinish.wheel_index(shape,part)
		var relief:=Vector4.ZERO
		if index>=0 and index<profile[3].size():
			var count:int=profile[4]
			if shape in MeshFinish.SHOULDERS:count = -count
			relief=Vector4(MeshFinish.wheel_station(shape,index),profile[0]+profile[2],profile[2],count)
		elif part=="track_shoe":
			relief=Vector4(profile[0]+profile[2],0,0,70)
		elif part in ["lower_hull_boat","btr_boat_armour","brdm_compound_boat_hull"]:
			relief=Vector4(profile[0]+profile[2],profile[2],-1.0,0.0)
		if pid not in lookup:lookup[pid]=[]
		lookup[pid].append(relief)
	return lookup

# Intact body stations (rear, nose, sill), remaining height, centre and
# side of the fold, then the pieces of painted bodywork left attached.
# The original crushed chassis, running gear and debris stay underneath.
const WRECK_ART := {
	115:[-86,108,6,0.74,-38,1,"fender_plate fender_stowage rear_fuel_drum t62_unditching_beam t62_unditching_beam_strap t62_unditching_beam_bracket"],
	117:[-97,119,4,0.80,24,-1,"track_fender gill_armour_panel fender_stowage opposed_diesel_rear_exhaust"],
	119:[-97,119,4,0.69,-16,1,"track_fender side_skirt_panel fender_stowage left_diesel_exhaust diesel_exhaust_slot"],
	121:[-65,78,3,0.76,37,-1,"track_fender side_skirt_panel gas_turbine_exhaust_frame turbine_exhaust_vane"],
	123:[-46.5,58.5,-4,0.55,4,-1,"track_fender molot_segmented_side_skirt fst_low_wedge_hull"],
	125:[-64,66,-2,0.71,-28,-1,"fender_plate skirt_panel_0 skirt_panel_1 skirt_panel_3 skirt_panel_4 skirt_panel_6"],
	127:[-78,91,-13,0.63,13,1,"track_fender fender_stowage long_fender_toolbox"],
	129:[-47,50,-2,0.88,32,1,"armoured_upper_hull_sloped_glacis rear_ramp m113_ramp_personnel_door m113_ramp_tread_rib m113_side_stowage_rail track_fender"],
	131:[-48,58,-6,0.81,-31,1,"armoured_upper_hull_sloped_glacis bradley_lower_track_skirt bradley_ramp_rib bradley_ramp_personnel_door rear_ramp track_fender"],
	133:[-106,97,3,0.68,26,-1,"armoured_upper_hull_sloped_glacis bmp_side_track_skirt bmp_front_mudguard bmp_unditching_log rear_door bmp_rear_door_rib track_fender"],
	135:[-60,55,-2,0.91,-20,1,"armoured_upper_hull_sloped_glacis bmp_side_track_skirt rear_door bmp_rear_door_fuel_cap bmp_rear_door_visor track_fender bmp_folded_trim_vane bmp_trim_vane_rib"],
	137:[-67,61,5,0.86,-36,1,"btr_boat_armour btr_window_sill btr_compound_bow btr_fender btr_triangular_door btr_raised_crew_wedge btr_exhaust_heat_shield btr_folded_trim_vane btr_trim_vane_rib"],
	139:[-64,74,3,1.03,7,1,"armoured_upper_hull_sloped_glacis rear_ramp acrv_side_stowage_rail acrv_side_track_skirt acrv_front_mudguard acrv_rear_door_tread_rib track_fender"],
	141:[-82,92,1,0.85,38,1,"brdm_compound_boat_hull brdm_raised_crew_enclosure brdm_side_window_sill brdm_side_grab_handle brdm_fender brdm_window_sill"],
	143:[-82,92,-1,0.84,-23,-1,"brdm_compound_boat_hull brdm_fender brdm_folded_wave_deflector brdm_wave_vane_rib brdm_exhaust_heat_shield"],
	159:[-78,108,6,0.47,-8,1,"truck_front_fender truck_cab_shell truck_front_wing truck_bed_sideboard truck_canvas_cover truck_canvas_bow"],
}

# The original castings all drop a wheel and a plate in the same place.
# Slide each complete piece along the verge, keeping wheel and hub together.
func _scatter_debris(model:Dictionary,spec:Array) -> void:
	for t:Dictionary in model.triangles:
		var shift:float
		match t.component:
			"detached_roadwheel","detached_hub":shift=spec[4]*0.56-44.0+spec[5]*17.0
			"detached_torn_side_plate","detached_torn_side_plate_torn_edge":shift=spec[4]*0.56-21.0-spec[5]*20.0
			_:continue
		for v:Array in t.vertices:v[1]+=shift

func _salvage(model:Dictionary) -> Dictionary:
	var spec:Array=WRECK_ART[int(model.shape_index)]
	var parts:PackedStringArray=spec[6].split(" ")
	var points:=PackedVector3Array()
	var paint:=PackedVector2Array()
	var side:float=spec[5]
	for t:Dictionary in model.triangles:
		if t.component not in parts:continue
		var a:=vec(t.vertices[0])
		var b:=vec(t.vertices[1])
		var c:=vec(t.vertices[2])
		# Tear away roofs and the wall on the crushed side of high cabins.
		if t.component in ["armoured_upper_hull_sloped_glacis","brdm_raised_crew_enclosure","brdm_compound_boat_hull","fst_low_wedge_hull","truck_cab_shell","truck_canvas_cover","btr_boat_armour"]:
			var n:Vector3=(b-a).cross(c-a).normalized()
			if absf(n.z)>0.68 or (absf(n.x)>0.8 and (a.x+b.x+c.x)*side>0):continue
		var tri:=PackedVector3Array()
		for v:Vector3 in [a,b,c]:
			var x:float=v.x*39.0/model.bounds.max[0]
			var y:=lerpf(-57.0,55.0,(v.y-spec[0])/(spec[1]-spec[0]))
			var z:float=-12.5+(v.z-spec[2])*spec[3]
			if t.component=="opposed_diesel_rear_exhaust":z-=6.5
			if t.component in ["left_diesel_exhaust","diesel_exhaust_slot"]:z-=3.8
			# One continuous crease across seams, including handles and ribs.
			var fold:=smoothstep(-28.0,34.0,x*side)*(1.0-smoothstep(0.0,46.0,absf(y-spec[4])))
			# Buckle the lip of the surviving wall inward and down. All
			# sixteen wreck frames have their upper source plane at zero.
			var buckle:=smoothstep(-12.0,0.0,z)*smoothstep(0.0,65.0,absf(y-spec[4]))
			x*=1.0-0.23*buckle
			z-=8.0*fold+0.042*x*side+5.0*buckle
			if z > -4.0:z=-4.0*exp(-(z+4.0)*0.25)
			tri.append(Vector3(x-side*5.5*fold,y+3.0*fold,maxf(-28.5,z)))
		if (tri[1]-tri[0]).cross(tri[2]-tri[0]).length_squared()<0.000001:continue
		points.append_array(tri)
		for uv in t.uvs:paint.append(Vector2(uv[0],uv[1]))
	return {"points":points,"paint":paint}

func compile_gpu_groups(data:Dictionary,remnants:Dictionary={}) -> void:
	# Rigid group meshes contain authored positions, independent of a particular
	# source face. Runtime admission validates every observed group anchor.
	if cow_proof_groups.is_empty():cow_proof_status="Farm157 not present"
	for model:Dictionary in data.models:
		var shape:=int(model.shape_index)
		var proof:Dictionary=cow_proof_plan(model) if shape==157 else {}
		if shape==157:cow_proof_status=proof.reason
		var relief:=_body_relief(model)
		var salvage:Dictionary=remnants.get(shape,{})
		remnants.erase(shape)
		var anchor:=-1
		if not salvage.is_empty():
			for t:Dictionary in model.triangles:
				if t.component in ["crushed_open_chassis","truck_cargo_floor"]:
					anchor=int(t.source_primitive)
					break
		gpu_groups[shape]={}
		for group:Dictionary in model.groups:
			if shape in PER_FACE_SHAPES:continue
			var has_cabin := false
			var custom_data:=PackedFloat32Array()
			var positions:=PackedVector3Array();var uv:=PackedVector2Array();var heights:=PackedVector2Array();var candidates:Array=[]
			var primitives:Array[int]=[]
			for primitive in group.primitive_pointers:
				if int(primitive) in protected_surfaces.get(shape,{}):continue
				primitives.append(int(primitive))
				var face:Dictionary=models[shape].faces[int(primitive)]
				if face.source.size()<3:continue
				var area:=0.0
				for i in range(1,face.source.size()):
					for j in range(i+1,face.source.size()):area=maxf(area,(vec(face.source[i])-vec(face.source[0])).cross(vec(face.source[j])-vec(face.source[0])).length_squared())
				candidates.append({"primitive":int(primitive),"area":area})
				for t in face.triangles.size():
					var triangle:Dictionary=face.triangles[t]
					var family:=family_of(shape,int(primitive),t)*FAMILY_STRIDE
					if shape==157:
						var records:Array=proof.records.get(int(primitive),[])
						var weights:Array=records[t].triangle.get("pasture",[]) if records.size()==face.triangles.size() else []
						for k in 12:custom_data.append(weights[k] if weights.size()==12 else 0.0)
					elif not relief.is_empty():
						var fit:Vector4=relief[int(primitive)][t]
						for k in 3:
							custom_data.append(fit.x)
							custom_data.append(fit.y)
							custom_data.append(fit.z)
							custom_data.append(fit.w)
					if family==FAMILY_WINDSCREEN*FAMILY_STRIDE or (shape in [163,164] and family==FAMILY_GLASS*FAMILY_STRIDE and triangle.vertices[0][1]>70.0):
						has_cabin = true
					for i in 3:
						var pos:=vec(triangle.vertices[i])
						positions.append(pos);uv.append(Vector2(triangle.uvs[i][0],triangle.uvs[i][1]));heights.append(Vector2(family,grounding_height(shape,pos)))
			if positions.is_empty():continue
			if anchor in primitives:
				var spec:Array=WRECK_ART[shape-1]
				custom_data.resize(positions.size()*4)
				for pos:Vector3 in salvage.points:
					heights.append(Vector2(FAMILY_WRECK*FAMILY_STRIDE,grounding_height(shape,pos)))
					custom_data.append(spec[4])
					custom_data.append(spec[5])
					custom_data.append(0.0)
					custom_data.append(-99.0)
				positions.append_array(salvage.points)
				uv.append_array(salvage.paint)
			candidates.sort_custom(func(a,b):return a.area>b.area if a.area!=b.area else a.primitive<b.primitive)
			var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
			arrays[Mesh.ARRAY_VERTEX]=positions;arrays[Mesh.ARRAY_TEX_UV]=uv;arrays[Mesh.ARRAY_TEX_UV2]=heights
			var flags:=0
			if not custom_data.is_empty():
				arrays[Mesh.ARRAY_CUSTOM1]=custom_data
				flags=Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
			var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags)
			# Bake before discarding the upload buffer. Both views borrow the same
			# read-only tree; no GPU readback or tree build on first sight or kill.
			if gpu_only:
				mesh.set_meta(&"bounce_geometry",BounceGeometry.bake(mesh.get_aabb(),positions))
			gpu_groups[shape][int(group.offset)]={"mesh":mesh,"candidates":candidates,"primitives":primitives,"triangles":positions.size()/3}
			if anchor in primitives:gpu_groups[shape][int(group.offset)].salvage_vertices=salvage.points.size()
			if has_cabin: gpu_groups[shape][int(group.offset)].has_cabin=true
			if shape==157 and proof.get("ok",false):
				var tagged:=cow_proof_group(group,mesh,proof)
				if tagged.is_empty():proof.ok=false;cow_proof_status="farm triangle/UV proof alignment failed"
				else:cow_proof_groups[mesh]=tagged
		if shape==157 and not proof.get("ok",false):cow_proof_groups.clear()

static func cow_proof_plan(model:Dictionary) -> Dictionary:
	var result:Dictionary={"ok":false,"reason":"invalid cow component labels","records":{}}
	var raw_shape:Variant=model.get("shape_index")
	if not _nonneg_int_ok(raw_shape) or int(raw_shape)!=157 or not model.get("triangles") is Array:return result
	var cows:=0
	for i in model.triangles.size():
		var raw_triangle:Variant=model.triangles[i]
		if not raw_triangle is Dictionary:return result
		var triangle:Dictionary=raw_triangle
		var raw_pid:Variant=triangle.get("source_primitive")
		if not _nonneg_int_ok(raw_pid):return result
		var pid:int=int(raw_pid)
		var cow:bool=str(triangle.get("component","")).begins_with("architecture_cow_")
		if cow and (pid!=28751 or not str(triangle.get("material","")).begins_with("architecture_cow_")):return result
		if pid not in result.records:result.records[pid]=[]
		result.records[pid].append({"triangle":triangle,"cow":cow})
		if cow:cows+=1
	if cows==0:result.reason="validated cow labels absent";return result
	result.ok=true;result.reason="optional farm group proof ready"
	return result

func cow_proof_group(group:Dictionary,mesh:ArrayMesh,plan:Dictionary) -> Dictionary:
	var colors:=PackedColorArray();var cows:=0
	for pid in group.primitive_pointers:
		if int(pid) in protected_surfaces.get(157,{}):continue
		var face:Dictionary=models[157].faces[int(pid)]
		if face.source.size()<3:continue
		var records:Array=plan.records.get(int(pid),[])
		if records.size()!=face.triangles.size():return {}
		for i in face.triangles.size():
			var raw:Dictionary=records[i].triangle;var compiled:Dictionary=face.triangles[i]
			if raw.vertices!=compiled.vertices or raw.get("uvs",[])!=compiled.uvs:return {}
			var cow:bool=records[i].cow
			if cow:cows+=1
			for _vertex in 3:colors.append(Color(1,1,1,1) if cow else Color(0,0,0,1))
	var arrays:Array=mesh.surface_get_arrays(0)
	if colors.size()!=arrays[Mesh.ARRAY_VERTEX].size():return {}
	# Separate array publication; neither the source mesh nor its arrays are set.
	var tagged_arrays:Array=arrays.duplicate(true);tagged_arrays[Mesh.ARRAY_COLOR]=colors
	var flags:=0
	if tagged_arrays[Mesh.ARRAY_CUSTOM1]!=null:
		flags=Mesh.ARRAY_CUSTOM_RGBA_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM1_SHIFT
	var tagged:=ArrayMesh.new();tagged.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,tagged_arrays,[],{},flags)
	# Ambiguity is resolved pessimistically in the private GPU proof, never here.
	return {"mesh":tagged,"group":int(group.offset),"triangles":colors.size()/3,"cow_triangles":cows,"ambiguous_cow_triangles":0}

func compile_gpu_faces() -> void:
	# Fit-independent vertex coefficients are uploaded once. Each observed face
	# updates only its original anchors; no CPU triangle traversal while playing.
	for shape in models:
		gpu_faces[shape]={}
		# One original, centred deck frame per span, including broken halves,
		# expansion joints and separately selected underside primitives.
		var extent:=Vector2.ZERO
		if shape in BRIDGE_SHAPES:
			for surface:Dictionary in models[shape].faces.values():
				if surface.source.size()<3:continue
				for raw:Array in surface.source:
					extent=extent.max(Vector2(raw[0],raw[1]).abs())
		for primitive in models[shape].faces:
			if primitive in protected_surfaces.get(shape,{}):continue
			var face:Dictionary=models[shape].faces[primitive]
			if face.triangles.is_empty():continue
			var fit:=anchor_frame(face.source,face.source,{"focal_pixels":192.0,"near_raw":16.0,"center":[160,100]})
			if fit.is_empty():continue
			var axis_x:Vector3=fit.u.normalized()
			var axis_y:Vector3=fit.n.cross(axis_x)
			var plane:=PackedVector2Array()
			for raw:Array in face.source:
				var delta:Vector3=vec(raw)-fit.origin
				plane.append(Vector2(delta.dot(axis_x),delta.dot(axis_y)))
			var source_triangles:=Geometry2D.triangulate_polygon(plane)
			if source_triangles.is_empty():continue
			var affine:=PackedVector3Array();var piecewise:=PackedVector3Array()
			var uv:=PackedVector2Array();var ids:=PackedVector2Array();var indices:=PackedInt32Array()
			var deck:=PackedFloat32Array()
			var corner_family:=PackedFloat32Array();corner_family.resize(face.corners.size())
			for t in face.triangles.size():
				for corner_index:int in face.triangles[t].corner_indices:
					if corner_family[corner_index]==0.0:corner_family[corner_index]=family_of(shape,primitive,t)
			var corner_at:=0
			for corner:Dictionary in face.corners:
				var offset:int=corner.position*3
				affine.append(Vector3(face.position_coefficients[offset],face.position_coefficients[offset+1],face.position_coefficients[offset+2]))
				uv.append(Vector2(corner.extras[0],corner.extras[1]))
				var point:=vec(corner.raw)
				# The atlas has separate islands for expansion joints and slabs.
				# Keep one continuous cross-section and chainage in both fits.
				if extent.x>0 and extent.y>0:
					if extent.x<extent.y:
						deck.append(point.x/extent.x);deck.append(point.y)
					else:
						deck.append(point.y/extent.y);deck.append(point.x)
				var delta:Vector3=point-fit.origin
				var projected:=Vector2(delta.dot(axis_x),delta.dot(axis_y))
				var best:float=-INF
				var weights:=Vector3.ZERO;var packed:=0
				for i in range(0,source_triangles.size(),3):
					var ia:int=source_triangles[i];var ib:int=source_triangles[i+1];var ic:int=source_triangles[i+2]
					var a:=plane[ia];var b:=plane[ib];var c:=plane[ic]
					var denominator:float=(b-a).cross(c-a)
					if absf(denominator)<0.00000001:continue
					var wb:float=(projected-a).cross(c-a)/denominator
					var wc:float=(b-a).cross(projected-a)/denominator
					var wa:float=1.0-wb-wc
					var score:float=minf(wa,minf(wb,wc))
					if score>best:
						best=score
						var source:Vector3=vec(face.source[ia])*wa+vec(face.source[ib])*wb+vec(face.source[ic])*wc
						weights=Vector3(wa,wb,(point-source).dot(fit.n));packed=ia+ib*16+ic*256
						if score>=-0.000001:break
				piecewise.append(weights);ids.append(Vector2(packed+corner_family[corner_at]*FAMILY_STRIDE,grounding_height(shape,point)));corner_at+=1
			for triangle:Dictionary in face.triangles:indices.append_array(triangle.corner_indices)
			var meshes:Array[ArrayMesh]=[]
			for positions in [affine,piecewise]:
				var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
				arrays[Mesh.ARRAY_VERTEX]=positions;arrays[Mesh.ARRAY_TEX_UV]=uv;arrays[Mesh.ARRAY_TEX_UV2]=ids;arrays[Mesh.ARRAY_INDEX]=indices
				var flags:=0
				if not deck.is_empty():
					arrays[Mesh.ARRAY_CUSTOM0]=deck
					flags=Mesh.ARRAY_CUSTOM_RG_FLOAT << Mesh.ARRAY_FORMAT_CUSTOM0_SHIFT
				var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays,[],{},flags);meshes.append(mesh)
			gpu_faces[shape][primitive]={"affine":meshes[0],"piecewise":meshes[1],"triangles":face.triangles.size()}

func compile_gpu_poses(data:Dictionary) -> void:
	for model:Dictionary in data.models:
		if not model.has("presentation_pose"):continue
		var positions:=PackedVector3Array();var uvs:=PackedVector2Array();var heights:=PackedVector2Array()
		var uniform := CrewPose.new()
		var fitted := uniform.tailor(model)
		if fitted:
			for mat: String in uniform.panels:
				var panel: PackedVector3Array = uniform.panels[mat]
				var sample_uv: PackedVector2Array = uniform.samples[mat]
				var surface := Vector2(float(material_family(mat))*FAMILY_STRIDE,1)
				positions.append_array(panel)
				for i in panel.size():
					uvs.append(sample_uv[i%3])
					heights.append(surface)
		for triangle:Dictionary in model.triangles:
			if fitted and triangle.get("component") in CrewPose.REPLACE: continue
			var family:=float(material_family(str(triangle.get("material",""))))*FAMILY_STRIDE
			for i in 3:
				positions.append(vec(triangle.vertices[i]));uvs.append(Vector2(triangle.uvs[i][0],triangle.uvs[i][1]));heights.append(Vector2(family,1))
		var pose:Dictionary=model.presentation_pose
		var head_basis:=Basis(vec(pose.head_basis[0]),vec(pose.head_basis[1]),vec(pose.head_basis[2]))
		var head_origin:=vec(pose.head_origin)
		var head_scale:=Vector3(18,18,15)
		for triangle:Dictionary in model.command_head.triangles:
			var head_family:=float(material_family(str(triangle.get("material",""))))*FAMILY_STRIDE
			for i in 3:
				var point := head_basis*(vec(triangle.vertices[i])*head_scale)+head_origin
				if fitted: point = CrewPose.fit_head(point,str(triangle.get("component","")))
				positions.append(point);uvs.append(Vector2(triangle.uvs[i][0],triangle.uvs[i][1]));heights.append(Vector2(head_family,1))
		var arrays:=[];arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX]=positions;arrays[Mesh.ARRAY_TEX_UV]=uvs;arrays[Mesh.ARRAY_TEX_UV2]=heights
		var mesh:=ArrayMesh.new();mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		gpu_poses[int(model.shape_index)]={"mesh":mesh,"positions":positions,"triangles":positions.size()/3}
