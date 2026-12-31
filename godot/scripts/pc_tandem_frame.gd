extends TextureRect
## Original UI pixels over scanout-paired Godot scenery. No inferred colour key.
## Missing attribution shows the actual source frame, never stale scenery.
const COMPOSITOR = preload("res://scripts/pc_tandem_frame.gdshader")
const COCKPIT_EDGES = preload("res://scripts/pc_cockpit_edges.gd")
const CupolaMaterial = preload("res://scripts/pc_cupola_material.gd")
const Typography = preload("res://scripts/pc_typography.gd")
const InstrumentDamageArt = preload("res://scripts/pc_instrument_damage_art.gd")
const DynamicMapArt = preload("res://scripts/pc_dynamic_map_art.gd")
const GunnerTrim = preload("res://scripts/pc_gunner_trim.gd")
const CommanderTrim = preload("res://scripts/pc_commander_trim.gd")
const CupolaRail = preload("res://scripts/pc_cupola_rail.gd")
const InstrumentArt = preload("res://scripts/pc_instrument_art.gd")
const ReticleTargetArt = preload("res://scripts/pc_reticle_target_art.gd")
const ReticleArt = preload("res://scripts/pc_reticle_art.gd")
const PortraitArt = preload("res://scripts/pc_portrait_art.gd")
const FrontendArt = preload("res://scripts/pc_frontend_art.gd")
const NativeGraphics = preload("res://scripts/pc_native_graphics.gd")
const EgaUpscaleShader = preload("res://scripts/pc_ega_upscale.gdshader")
var typography = Typography.new()
var damage_art = InstrumentDamageArt.new()
var dynamic_map_art = DynamicMapArt.new()
var gunner_trim = GunnerTrim.new()
var commander_trim = CommanderTrim.new()
var cockpit_edges = COCKPIT_EDGES.new()
var cupola_rail = CupolaRail.new()
var instrument_art = InstrumentArt.new()
var target_box_art = ReticleTargetArt.new()
var reticle_art = ReticleArt.new()
var portrait_art = PortraitArt.new()
var frontend_art = FrontendArt.new()
var genesis_art_enabled := false
# Empty after a verified load; otherwise names the first failing donor or step.
var genesis_art_reason := "Genesis cockpit donors not loaded"
const GENESIS_ART = {
	1:["gunner","59e5c5a76fa3e8a09534ccf1e73d6e4d0e578cc1217e0ba1da527f1261cffb3d"],
	2:["commander","254506f7f715a7791fc9793c62e2501d0b89f2249d6b4ec454e7283df6497810"],
	3:["cupola","eb8fd1be41934a93b5a2486e7736d479077e7f7fa4e9cb873168ff52e193ce54"],
	4:["driver","3ddb34cc51c0cd566afad23ebad783f2db28c0e6f9f8ec871c57e4eeca59d988"],
	5:["systems-status","e52f76863d3a60681af1e8b6bdf9dfb789b62f456676096ce39c2fd6f01d6fa3"]}
# Authored RGB sheets use the established driver/cupola registration, without
# enabling the optional Genesis atlas or its instrument/label substitutions.
const TACTICAL_ART = {
	3:["cupola","824e73f723c92089859a34b8eb4961daf25c0006a9a73a9f838bf81e02046473",Vector2i(1672,941)],
	4:["driver","31c23aef586d4ff32f691297aaf7bd3ffc755948748834660d55952ffa40a3b1",Vector2i(1672,941)]}
var tactical_art_textures: Dictionary = {}
var tactical_art_reason := "Tactical interior donors not loaded"
var modern_cockpit_textures: Dictionary = {}
var modern_gunner_texture: Texture2D
var modern_commander_status_atlas: Texture2D
var graphics_mode := "upscaled"
var modern_available := false
var native_graphics = NativeGraphics.new()
var _cached_source: Image
var _cached_presentation: Dictionary = {}
var _cached_world: Texture2D
var _cached_program: Dictionary = {}
var _upscaled_material: Material
var _ega_material := ShaderMaterial.new()
var world_enabled := false
var fallback_reason := "awaiting original framebuffer"
const ART_PALETTE = [[0,0,0],[255,255,255],[170,170,170],[85,85,85],[85,85,255],[85,255,255],
	[170,0,0],[170,85,0],[0,170,0],[85,255,85],[255,255,85],[0,0,0],[255,85,85],[0,0,170],[85,255,255],[255,255,255]]
static var _art_json_palette: Array = JSON.parse_string(JSON.stringify(ART_PALETTE))
const GUNNER_SOURCE_SHA256 = "359b4c55240fbfda8e1bbb36d71e6b8ebf4c1aa48ea7394c26764cbf69e5795b"
const COCKPIT_SOURCES = {
	1: ["GPS.BIN", GUNNER_SOURCE_SHA256],
	2: ["TC.BIN", "493e8867dca57f6c6588e0288a5e7e3b5d83b2e96a041a85dfedfecd8db94884"],
	3: ["AA.BIN", "d047d71587940c6cf0b7e7072edda8e0b383b179cdf2d238e41a38f4a15d316a"],
	4: ["DRIVER.BIN", "4644f41a098323bf2ea85d2a989725594a0591c6e221a1a91b863cfc216b4b9b"],
	5: ["STATUS.BIN", "7d2abcfd40a79002087bd1534c9ac74ba846dd1cbf03b93f3f66314068b62166"]}
var status_art_texture: Texture2D
var commander_status_atlas: Texture2D
var status_diagram_verified := false
var cockpit_art_textures: Dictionary = {}
var cockpit_art_ids: Array[int] = []
var driver_assembly_enabled := false
var gunner_art_texture: Texture2D
var gunner_art_enabled := false
var gunner_art_reason := "material pilot disabled"
# One successful exact byte-pair cache per predicate. Only provenance is cached;
# current source fingerprints, asset availability and every live cell still run.
var _plate_tags := PackedByteArray()
var _plate_ui := PackedByteArray()
var _plate_ids: Dictionary = {}
var _plate_meta_tags := PackedByteArray()
var _plate_meta_valid := false
var _plate_meta_ids: Dictionary = {}
var _plate_meta_spans := PackedInt32Array()
# This frame's already decoded and validated mask, never carried across frames.
var _current_plate_mask: Image
var _current_driver_mask: Image
var _current_ui_bytes := PackedByteArray()
var _driver_bits := PackedByteArray()
var _driver_ui := PackedByteArray()
var _driver_claims := PackedByteArray()
var _driver_nonempty := false
var _driver_meta_bits := PackedByteArray()
var _driver_meta_status := -1
var _driver_meta_claims := PackedByteArray()
var _driver_meta_spans := PackedInt32Array()
static var _all_owned_ui := PackedByteArray()
# Decoded overlay masks keyed by their exact encoded string, never by a hash.
# The host resends an unchanged mask byte-identically; only a new string decodes.
# Each caller receives a fresh Image over the cached bytes, so no consumer can
# alter the cached copy, and its texture is created once per distinct mask.
var _mask_cache: Dictionary = {}
var _source_bytes := PackedByteArray()
var _source_shape: Array = []
var _source_texture: ImageTexture
var _composed_bytes := PackedByteArray()
var _composed_inputs: Array = []
var _composed_texture: ImageTexture
# 1 when ImageTexture.update() round-trips on this renderer, 0 when not, -1 unknown.
static var _update_round_trips := -1
# The paired world replay (pc_draw_pass.gd), set by the viewer. Its render
# warnings name original primitives the replay dropped; their pixels must stay
# original, so a warned pass never replaces the source frame.
var world_replay: Node

func _init() -> void:
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var shader_material := ShaderMaterial.new()
	shader_material.shader = COMPOSITOR
	material = shader_material
	_upscaled_material = shader_material
	_ega_material.shader = EgaUpscaleShader
	add_child(damage_art)
	damage_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(dynamic_map_art)
	dynamic_map_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(gunner_trim)
	gunner_trim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(commander_trim)
	commander_trim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(cockpit_edges)
	cockpit_edges.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	resized.connect(_layout_gunner)
	add_child(instrument_art)
	instrument_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(reticle_art)
	reticle_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(target_box_art)
	target_box_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(portrait_art)
	portrait_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(typography)
	typography.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(frontend_art)
	frontend_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(native_graphics)
	native_graphics.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)

func _layout_gunner() -> void:
	_upscaled_material.set_shader_parameter("gunner_pixel_aspect",size.y*320.0/maxf(size.x*200.0,1.0))

func _fallback(reason: String) -> bool:
	damage_art.clear()
	dynamic_map_art.clear()
	reticle_art.clear()
	target_box_art.clear()
	frontend_art.clear()
	world_enabled = false
	typography.clear_runs()
	fallback_reason = reason
	material.set_shader_parameter("world_enabled", false)
	material.set_shader_parameter("world_texture", null)
	material.set_shader_parameter("ui_mask", null)
	_disable_art("original frame fallback")
	return false

# Returns null when the PNG fails to decode or is not 320x200. The caller checks
# the format, so a malformed mask keeps its specific fallback reason.
func _decoded_mask(slot: String, encoded: String) -> Image:
	var cached: Dictionary=_mask_cache.get(slot,{})
	if cached.is_empty() or cached.encoded!=encoded:
		_mask_cache.erase(slot)
		var mask := Image.new()
		if mask.load_png_from_buffer(Marshalls.base64_to_raw(encoded)) != OK or mask.get_size() != Vector2i(320,200) or mask.has_mipmaps():
			# Remember the failure: an unchanged bad mask is not decoded (and
			# logged) again every frame.
			_mask_cache[slot]={"encoded":encoded,"bytes":null}
			return null
		var raw_bytes := mask.get_data()
		var fmt := mask.get_format()
		var is_binary := fmt == Image.FORMAT_L8 and raw_bytes.count(0) + raw_bytes.count(255) == raw_bytes.size()
		cached={"encoded":encoded,"bytes":raw_bytes,"format":fmt,"binary":is_binary,"texture":null}
		_mask_cache[slot]=cached
	if cached.bytes==null: return null
	return Image.create_from_data(320,200,false,cached.format,cached.bytes)

func _mask_texture(slot: String) -> ImageTexture:
	var cached: Dictionary=_mask_cache.get(slot,{})
	if cached.get("bytes")==null: return null
	if cached.texture==null: cached.texture=ImageTexture.create_from_image(Image.create_from_data(320,200,false,cached.format,cached.bytes))
	return cached.texture

func _source_frame_texture(source: Image) -> ImageTexture:
	if source==null or source.is_empty():
		_source_texture=null
		_source_bytes=PackedByteArray()
		return null
	var bytes := source.get_data()
	if _source_texture==null or bytes!=_source_bytes or _source_shape!=_image_shape(source):
		_source_texture=_upload(_source_texture,_source_shape,source)
		_source_shape=_image_shape(source)
		_source_bytes=bytes
	return _source_texture

static func _image_shape(image: Image) -> Array:
	return [image.get_size(),image.get_format(),image.has_mipmaps()]

# Changed content of an unchanged shape goes into the same GPU texture. A
# renderer whose update() does not read back (the headless dummy) instead gets
# a fresh texture, so every read-back still shows what was uploaded.
static func _upload(texture: ImageTexture, shape: Array, image: Image) -> ImageTexture:
	if texture!=null and shape==_image_shape(image) and _texture_updates():
		texture.update(image)
		return texture
	return ImageTexture.create_from_image(image)

static func _texture_updates() -> bool:
	if _update_round_trips<0:
		var probe := Image.create_empty(1,1,false,Image.FORMAT_L8)
		var texture := ImageTexture.create_from_image(probe)
		probe.fill(Color.WHITE)
		texture.update(probe)
		var back := texture.get_image()
		_update_round_trips=1 if back!=null and back.get_data()==probe.get_data() else 0
	return _update_round_trips==1

func load_pc_presentation(root: String) -> bool:
	# These authored restorations are selected by the imported PC sources.
	# They require neither the optional ROM nor its original-resolution donors.
	# Share only this load's verified, mipmapped crew images. Both consumers
	# still check their own catalogues and files before using a texture.
	var crew: Dictionary = {}
	portrait_art.load_sources(root, crew)
	if frontend_art is FrontendArt:
		return frontend_art.load_with_crew(root, crew)
	return frontend_art.load_sources(root)

func load_genesis_art(root: String) -> bool:
	# Frontend, damage and portrait restorations pin their own sources. A cockpit
	# donor mismatch must not silently disable them as well.
	damage_art.load_sources(root)
	load_pc_presentation(root)
	genesis_art_reason=_load_cockpit_donors(root)
	if not genesis_art_reason.is_empty():
		_clear_cockpit_donors()
		# Absent donors are an ordinary PC-only install; a present but
		# unverifiable file is a damaged import and is reported by name.
		if genesis_art_reason!="Genesis cockpit donors not imported": push_warning("Genesis cockpit art disabled: "+genesis_art_reason)
		return false
	return true

func _clear_cockpit_donors() -> void:
	genesis_art_enabled = false
	_upscaled_material.set_shader_parameter("genesis_art",false)
	typography.fixed_labels_enabled = false
	gunner_art_texture = null
	cockpit_art_textures.clear()
	status_art_texture = null
	commander_status_atlas = null
	modern_cockpit_textures.clear()
	modern_gunner_texture = null
	modern_commander_status_atlas = null
	instrument_art.clear()
	if tactical_art_textures.is_empty(): cupola_rail.expected = null
	_disable_art("Genesis cockpit donors unavailable")

func _load_cockpit_donors(root: String) -> String:
	# Validate the complete set before replacing any existing textures.
	var images := {}
	var missing := 0
	for id in GENESIS_ART:
		var entry: Array = GENESIS_ART[id]
		if not FileAccess.file_exists(root.path_join("local-art/genesis/cockpit-v2/"+entry[0]+"-genesis-v1.png")): missing+=1
	if missing==GENESIS_ART.size(): return "Genesis cockpit donors not imported"
	for id in GENESIS_ART:
		var entry: Array = GENESIS_ART[id]
		var name: String = entry[0]+"-genesis-v1.png"
		var path := root.path_join("local-art/genesis/cockpit-v2/"+name)
		if not FileAccess.file_exists(path): return "cockpit-v2 "+name+" missing"
		if FileAccess.get_sha256(path)!=entry[1]: return "cockpit-v2 "+name+" hash mismatch"
		var image := Image.load_from_file(path)
		if image==null or image.get_size()!=Vector2i(1586,992): return "cockpit-v2 "+name+" unreadable or wrong size"
		images[id] = image
	if not cupola_rail.load_source(root): return "cupola rail source unavailable"
	images[3]=CupolaMaterial.prepare(images[3])
	images[4]=CupolaMaterial.prepare_driver(images[4])
	if images[3]==null or images[4]==null: return "cupola/driver material preparation failed"
	set_gunner_art(images[1])
	for id in [2,3,4]: set_cockpit_art(id,images[id])
	status_art_texture = ImageTexture.create_from_image(images[5])
	# Keep the compositor within its working Compatibility sampler budget.
	# This lossless two-image atlas also supports mixed commander/STATUS frames.
	var atlas := Image.create_empty(1586,1984,false,Image.FORMAT_RGBA8)
	for id in [2,5]:
		var part: Image = images[id].duplicate()
		part.convert(Image.FORMAT_RGBA8)
		atlas.blit_rect(part,Rect2i(0,0,1586,992),Vector2i(0,0 if id==2 else 992))
	commander_status_atlas = ImageTexture.create_from_image(atlas)
	genesis_art_enabled = true
	_upscaled_material.set_shader_parameter("genesis_art",true)
	typography.fixed_labels_enabled = true
	instrument_art.load_sources(root,images[1],images[2])
	_load_modern_cockpit_pack(root)
	return ""

func set_gunner_art(image: Image) -> bool:
	gunner_art_texture = null
	_disable_art("material image unavailable")
	if image == null or image.is_empty() or image.get_width() < 640 or image.get_height() < 400:
		return false
	if absf(float(image.get_width()) / image.get_height() - 1.6) > 0.02: return false
	gunner_art_texture = ImageTexture.create_from_image(image)
	return true

func set_cockpit_art(plate_id: int, image: Image) -> bool:
	if plate_id not in [2,3,4]: return false
	cockpit_art_textures.erase(plate_id)
	_disable_art("material image unavailable")
	if image == null or image.is_empty() or image.get_width() < 640 or image.get_height() < 400:
		return false
	if absf(float(image.get_width()) / image.get_height() - 1.6) > 0.02: return false
	cockpit_art_textures[plate_id] = ImageTexture.create_from_image(image)
	return true

func load_tactical_art(root: String) -> bool:
	tactical_art_textures.clear()
	_upscaled_material.set_shader_parameter("tactical_interior", false)
	if not genesis_art_enabled: cupola_rail.expected = null
	# A late asset import may finish while EGA is showing its unmodified frame.
	# _disable_art only writes _upscaled_material, so EGA keeps material == null.
	_disable_art("Tactical interior donors reloading")
	var loaded := {}
	for id in TACTICAL_ART:
		var entry: Array = TACTICAL_ART[id]
		var path := root.path_join("local-art/pc-tactical-interior-v1/"+entry[0]+".png")
		if not FileAccess.file_exists(path):
			tactical_art_reason = "Tactical interior donor missing: "+entry[0]
			return false
		if FileAccess.get_sha256(path)!=entry[1]:
			tactical_art_reason = "Tactical interior donor hash mismatch: "+entry[0]
			return false
		var image := Image.load_from_file(path)
		if image==null or image.get_size()!=entry[2]:
			tactical_art_reason = "Tactical interior donor unreadable or wrong size: "+entry[0]
			return false
		image.convert(Image.FORMAT_RGB8)
		loaded[id] = ImageTexture.create_from_image(image)
	tactical_art_textures = loaded
	tactical_art_reason = ""
	cupola_rail.load_source(root)
	return true

func _load_modern_cockpit_pack(root: String) -> void:
	modern_cockpit_textures.clear()
	modern_gunner_texture = null
	modern_commander_status_atlas = null
	var dir := root.path_join("local-art/pc-tactical-art-v1")
	var manifest_path := dir.path_join("manifest.json")
	if not FileAccess.file_exists(manifest_path): return
	var manifest = JSON.parse_string(FileAccess.get_file_as_string(manifest_path))
	if not manifest is Dictionary or not manifest.get("assets") is Dictionary: return
	var specs := {1: "gunner_genesis", 2: "commander_genesis", 3: "cupola_genesis", 4: "driver_genesis", 5: "systems_status_genesis"}
	var imgs := {}
	for id in specs:
		var entry = manifest.assets.get(specs[id])
		if not entry is Dictionary: continue
		var path := dir.path_join(str(entry.get("file", "")))
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != str(entry.get("sha256", "")): continue
		var img := Image.load_from_file(path)
		if img == null or img.get_size() != Vector2i(1586, 992): continue
		imgs[id] = img
	if imgs.has(1):
		modern_gunner_texture = ImageTexture.create_from_image(imgs[1])
	if imgs.has(2):
		modern_cockpit_textures[2] = ImageTexture.create_from_image(imgs[2])
	if imgs.has(3):
		var cup := CupolaMaterial.prepare(imgs[3])
		if cup != null: modern_cockpit_textures[3] = ImageTexture.create_from_image(cup)
	if imgs.has(4):
		var drv := CupolaMaterial.prepare_driver(imgs[4])
		if drv != null: modern_cockpit_textures[4] = ImageTexture.create_from_image(drv)
	if imgs.has(2) and imgs.has(5):
		var atlas := Image.create_empty(1586, 1984, false, Image.FORMAT_RGBA8)
		for id in [2, 5]:
			var part: Image = imgs[id].duplicate()
			part.convert(Image.FORMAT_RGBA8)
			atlas.blit_rect(part, Rect2i(0, 0, 1586, 992), Vector2i(0, 0 if id == 2 else 992))
		modern_commander_status_atlas = ImageTexture.create_from_image(atlas)

func _cockpit_donor(station: int) -> Texture2D:
	if graphics_mode=="tactical" and tactical_art_textures.has(station):
		return tactical_art_textures[station]
	if graphics_mode in ["modern", "tactical"] and modern_cockpit_textures.has(station):
		return modern_cockpit_textures[station]
	return cockpit_art_textures.get(station)

func _disable_art(reason: String, keep_instruments: bool = false) -> void:
	_current_plate_mask = null
	_current_driver_mask = null
	cockpit_edges.clear()
	commander_trim.clear()
	gunner_trim.clear()
	# These are set again, or cleared, later in the same frame. Clearing the
	# portrait here as well would restart its animation on every composed frame.
	if not keep_instruments:
		instrument_art.clear()
		portrait_art.clear()
	status_diagram_verified = false
	_upscaled_material.set_shader_parameter("status_art_enabled",false)
	_upscaled_material.set_shader_parameter("status_diagram_verified",false)
	_upscaled_material.set_shader_parameter("cupola_rail_verified",false)
	gunner_art_enabled = false
	driver_assembly_enabled = false
	_upscaled_material.set_shader_parameter("driver_assembly_enabled", false)
	_upscaled_material.set_shader_parameter("driver_assembly_mask", null)
	cockpit_art_ids.clear()
	_upscaled_material.set_shader_parameter("station_art_enabled", Vector3.ZERO)
	gunner_art_reason = reason
	_upscaled_material.set_shader_parameter("gunner_art_enabled", false)
	_upscaled_material.set_shader_parameter("gunner_art", null)
	_upscaled_material.set_shader_parameter("commander_art", null)
	_upscaled_material.set_shader_parameter("cupola_art", null)
	_upscaled_material.set_shader_parameter("driver_art", null)
	_upscaled_material.set_shader_parameter("plate_mask", null)

func _art_palette_matches(palette: Variant) -> bool:
	# Godot JSON numbers are floats. Nested Array equality distinguishes 0.0
	# from 0, although scalar numeric equality does not. Compare components.
	if not palette is Array or palette.size() != 16: return false
	if palette == ART_PALETTE or palette == _art_json_palette: return true
	for i in 16:
		if not palette[i] is Array or palette[i].size() != 3: return false
		for channel in 3:
			var value = palette[i][channel]
			if not (value is int or value is float) or value != ART_PALETTE[i][channel]: return false
	return true

func _set_art(presentation: Dictionary, ui: Image) -> void:
	_disable_art("material pilot disabled", true)
	if gunner_art_texture == null and cockpit_art_textures.is_empty() and status_art_texture==null and (graphics_mode!="tactical" or tactical_art_textures.is_empty()): return
	gunner_art_reason = "no supported plate provenance"
	if not _art_palette_matches(presentation.get("palette_rgb")):
		gunner_art_reason = "palette differs from material study"
		return
	var overlay = presentation.get("plate_overlay")
	if not overlay is Dictionary or overlay.get("width") != 320 or overlay.get("height") != 200: return
	var plates = overlay.get("plates")
	if not plates is Dictionary: return
	var encoded = overlay.get("mask_png")
	if not encoded is String: return
	var mask := _decoded_mask("plate",encoded)
	if mask==null or mask.get_format() != Image.FORMAT_L8: return
	var tags: PackedByteArray = _mask_cache["plate"].bytes
	var ui_bits := _current_ui_bytes if _current_ui_bytes.size() == 64000 else ui.get_data()
	var present: Dictionary
	if tags==_plate_tags and ui_bits==_plate_ui:
		present=_plate_ids
	else:
		if tags!=_plate_meta_tags:
			var valid := tags.count(0)
			var ids_dict := {}
			for id in range(1,9):
				var count := tags.count(id)
				valid += count
				if count > 0: ids_dict[id] = true
			_plate_meta_tags = tags
			_plate_meta_valid = (valid == 64000)
			_plate_meta_ids = ids_dict if _plate_meta_valid else {}
			_plate_meta_spans = CommanderTrim.extract_plate_spans(tags) if (_plate_meta_valid and not ids_dict.is_empty()) else PackedInt32Array()
		if not _plate_meta_valid or not CommanderTrim.spans_owned_by_ui(_plate_meta_spans, ui_bits): return
		present = _plate_meta_ids
		_plate_tags=tags
		_plate_ui=ui_bits
		_plate_ids=present
	var use_modern_art := graphics_mode in ["modern", "tactical"]
	var available := cockpit_art_textures.duplicate()
	if use_modern_art: available.merge(modern_cockpit_textures, true)
	if graphics_mode=="tactical": available.merge(tactical_art_textures,true)
	var active_gunner := modern_gunner_texture if (use_modern_art and modern_gunner_texture != null) else gunner_art_texture
	if active_gunner != null: available[1] = active_gunner
	if status_art_texture != null: available[5] = status_art_texture
	for id in available:
		if not present.has(id): continue
		var source = plates.get(str(id))
		if not source is Dictionary or source.get("source") != COCKPIT_SOURCES[id][0] or source.get("source_sha256") != COCKPIT_SOURCES[id][1]:
			_disable_art("unsupported cockpit source fingerprint")
			return
		cockpit_art_ids.append(id)
	if cockpit_art_ids.is_empty():
		gunner_art_reason = "no surviving supported cockpit plate pixels"
		return
	var active_cmd_atlas := modern_commander_status_atlas if (use_modern_art and modern_commander_status_atlas != null) else commander_status_atlas
	for id in [2,3,4]:
		var donor = active_cmd_atlas if id==2 and genesis_art_enabled else available.get(id)
		material.set_shader_parameter(["commander_art","cupola_art","driver_art"][id-2], donor)
	material.set_shader_parameter("station_art_enabled", Vector3(1 if 2 in cockpit_art_ids else 0, 1 if 3 in cockpit_art_ids else 0, 1 if 4 in cockpit_art_ids else 0))
	material.set_shader_parameter("gunner_art", active_gunner)
	material.set_shader_parameter("plate_mask", _mask_texture("plate"))
	_current_plate_mask = mask
	gunner_art_enabled = 1 in cockpit_art_ids
	material.set_shader_parameter("gunner_art_enabled", gunner_art_enabled)
	material.set_shader_parameter("status_art_enabled",5 in cockpit_art_ids)
	if 5 in cockpit_art_ids:
		status_diagram_verified = mask.get_region(Rect2i(123,37,182,63)).get_data().count(5)==182*63
	material.set_shader_parameter("status_diagram_verified",status_diagram_verified)
	gunner_art_reason = "" if gunner_art_enabled else "no surviving gunner plate pixels"

func _set_driver_assembly(presentation: Dictionary, ui: Image) -> void:
	var donor := _cockpit_donor(4)
	if donor==null or not _art_palette_matches(presentation.get("palette_rgb")): return
	var overlay = presentation.get("driver_overlay")
	if not overlay is Dictionary or overlay.get("width") != 320 or overlay.get("height") != 200: return
	if overlay.get("source") != "SIM.EXE:5ba1..5da3" or overlay.get("source_sha256") != "9ee5a5898ddcb8192d30b4083981419515eb3ca220e6cbcd214df628bb164099": return
	if not overlay.get("mask_png") is String: return
	var mask := _decoded_mask("driver",overlay.mask_png)
	if mask==null or mask.get_format() != Image.FORMAT_RGB8: return
	var values: PackedByteArray = _mask_cache["driver"].bytes
	var ui_bits := _current_ui_bytes if _current_ui_bytes.size() == 64000 else ui.get_data()
	var any := _driver_nonempty
	if values!=_driver_bits or ui_bits!=_driver_ui:
		if values!=_driver_meta_bits:
			if _all_owned_ui.is_empty():
				_all_owned_ui.resize(64000)
				_all_owned_ui.fill(255)
			var claim_buf := PackedByteArray()
			claim_buf.resize(64000)
			var status := _driver_mask_claims(values,_all_owned_ui,claim_buf)
			_driver_meta_bits = values
			_driver_meta_status = status
			_driver_meta_claims = claim_buf if status==1 else PackedByteArray()
			_driver_meta_spans = CommanderTrim.extract_plate_spans(claim_buf) if status==1 else PackedInt32Array()
		if _driver_meta_status < 0: return
		if _driver_meta_status == 1 and not CommanderTrim.spans_owned_by_ui(_driver_meta_spans, ui_bits): return
		any = _driver_meta_status == 1
		_driver_bits = values
		_driver_ui = ui_bits
		_driver_claims = _driver_meta_claims if any else PackedByteArray()
		_driver_nonempty = any
	if not any: return
	material.set_shader_parameter("driver_art", donor)
	material.set_shader_parameter("driver_assembly_mask", _mask_texture("driver"))
	material.set_shader_parameter("driver_assembly_enabled", true)
	_current_driver_mask=mask
	driver_assembly_enabled = true

# Every pixel is either unclaimed (0,0,0) or a claim (R, G<=127, 255) that the
# UI mask owns. Returns 1 when any pixel is claimed, 0 when none, -1 if invalid.
# Skips all-zero rows and 80-pixel quarters in native C++ count(0), filling
# out_claims (when sized to 64000) with the extracted B ownership plane.
static func _driver_mask_claims(values: PackedByteArray, ui_bits: PackedByteArray, out_claims: PackedByteArray = PackedByteArray()) -> int:
	if values.size()!=192000 or ui_bits.size()!=64000: return -1
	var want_claims := out_claims.size()==64000
	if want_claims: out_claims.fill(0)
	if values.count(0)==192000: return 0
	var ui_all_owned := ui_bits.count(255)==64000
	var claimed := 0
	for y in 200:
		var rbase := y * 960
		var row := values.slice(rbase, rbase + 960)
		if row.count(0) == 960:
			continue
		var ubase := y * 320
		var row_ui_owned := ui_all_owned or ui_bits.slice(ubase, ubase + 320).count(255) == 320
		for q in 4:
			var qoff := q * 240
			if row.slice(qoff, qoff + 240).count(0) == 240:
				continue
			var px_base := ubase + q * 80
			var off := qoff
			for k in 80:
				var b: int = row[off+2]
				if b==0:
					if row[off]!=0 or row[off+1]!=0: return -1
				elif b==255:
					if row[off+1]>127: return -1
					if not row_ui_owned and ui_bits[px_base+k]!=255: return -1
					claimed+=1
					if want_claims: out_claims[px_base+k]=255
				else:
					return -1
				off+=3
	return 1 if claimed>0 else 0

func load_graphics_sources(root: String) -> bool:
	return native_graphics.load_sources(root)

func set_tactical_dynamics(displacement: Vector2) -> void:
	var safe:=displacement if graphics_mode=="tactical" and world_enabled and displacement.is_finite() else Vector2.ZERO
	var changed:bool=_upscaled_material.get_shader_parameter("tactical_armour_shift")!=safe
	_upscaled_material.set_shader_parameter("tactical_armour_shift",safe)
	cockpit_edges.material.set_shader_parameter("tactical_armour_shift",safe)
	if changed and is_inside_tree() and get_viewport() is SubViewport and get_viewport().render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		get_viewport().render_target_update_mode=SubViewport.UPDATE_ONCE

func set_graphics_mode(mode: String) -> bool:
	if mode not in ["ega","ega_upscaled","genesis","upscaled","modern","tactical"]: return false
	if mode=="genesis" and not native_graphics.loaded: return false
	if mode in ["modern","tactical"] and not modern_available: return false
	graphics_mode=mode
	frontend_art.set_modern_art(graphics_mode in ["modern", "tactical"])
	portrait_art.set_modern_art(graphics_mode in ["modern", "tactical"])
	set_tactical_dynamics(Vector2.ZERO)
	if _cached_source!=null:
		set_frame(_cached_source,_cached_presentation,_cached_world,_cached_program)
		present_frontend(_cached_program)
	return true

# Callers run set_frame first; it already routes Genesis native graphics.
func present_frontend(program: Dictionary) -> bool:
	_cached_program=program
	if graphics_mode not in ["upscaled","modern","tactical"]:
		frontend_art.set_modern_art(false)
		frontend_art.clear()
		return false
	frontend_art.set_modern_art(graphics_mode in ["modern", "tactical"])
	return frontend_art.set_frame(_cached_source,program,_cached_presentation,world_enabled)

func remember_frame(source: Image, presentation: Dictionary, world: Texture2D, program: Dictionary) -> void:
	_cached_source=source
	_cached_presentation=presentation
	_cached_world=world
	_cached_program=program

func set_frame(source: Image, presentation: Dictionary, world: Texture2D, program: Dictionary={}) -> bool:
	remember_frame(source,presentation,world,program)
	if graphics_mode!="tactical":set_tactical_dynamics(Vector2.ZERO)
	material=_upscaled_material
	material.set_shader_parameter("ega_upscaled",false)
	instrument_art.pc_rounds_enabled=typography.hud_style!="tactical"
	material.set_shader_parameter("modern_armour_palette",graphics_mode in ["modern","tactical"])
	portrait_art.set_modern_art(graphics_mode in ["modern", "tactical"])
	material.set_shader_parameter("tactical_armour",graphics_mode=="tactical")
	var tactical_interior := graphics_mode=="tactical" and not tactical_art_textures.is_empty()
	material.set_shader_parameter("tactical_interior",tactical_interior)
	cockpit_edges.material.set_shader_parameter("tactical",graphics_mode=="tactical")
	reticle_art.material.set_shader_parameter("tactical",graphics_mode=="tactical")
	for child in [damage_art,dynamic_map_art,gunner_trim,commander_trim,cockpit_edges,instrument_art,reticle_art,target_box_art,portrait_art,typography]:child.visible=graphics_mode in ["upscaled","modern","tactical"]
	native_graphics.visible=graphics_mode=="genesis"
	if graphics_mode not in ["upscaled","modern","tactical"]:
		_fallback("Untouched original EGA" if graphics_mode=="ega" else "Native Genesis donors with original PC fallback")
		material=null
		texture=_source_frame_texture(source)
		if graphics_mode=="genesis":native_graphics.set_frame(source,presentation,program)
		if graphics_mode=="ega_upscaled" and texture!=null and source.get_size()==Vector2i(320,200):
			material=_ega_material
			material.set_shader_parameter("ega_source",texture)
			material.set_shader_parameter("ega_upscaled",true)
			fallback_reason="Original PC colours with edge-aware EGA upscaling"
		return texture!=null
	frontend_art.clear()
	damage_art.clear()
	texture = _source_frame_texture(source)
	if texture == null or source.get_size() != Vector2i(320, 200):
		return _fallback("unsupported original framebuffer")
	var drawing = presentation.get("draw_pass")
	if not drawing is Dictionary or not drawing.get("camera") is Dictionary:
		return _fallback("no scanout-paired camera")
	var clip = drawing.camera.get("clip")
	if not clip is Array or clip.size() != 4:
		return _fallback("invalid camera bounds")
	for value in clip:
		if not (value is int or value is float) or not is_finite(float(value)) or float(value) != floorf(float(value)):
			return _fallback("invalid camera bounds")
	if clip[0] < 0 or clip[1] < 0 or clip[2] >= 320 or clip[3] >= 200 or clip[0] > clip[2] or clip[1] > clip[3]:
		return _fallback("invalid camera bounds")
	# Any original command the observer could not attribute (bitmap, polygon,
	# opaque or round command, plane mask, incomplete sprite/round form) has no
	# replay geometry, yet its pixels are world-phase writes. Show the source.
	var unsupported = drawing.get("unsupported",[])
	if not unsupported is Array or not unsupported.is_empty():
		return _fallback("unsupported original draw commands")
	if world_replay!=null and not world_replay.render_warnings.is_empty():
		return _fallback("world replay incomplete: "+str(world_replay.render_warnings[0]))
	var overlay = presentation.get("ui_overlay")
	if not overlay is Dictionary or overlay.get("width") != 320 or overlay.get("height") != 200:
		return _fallback("no scanout-paired UI mask")
	var encoded = overlay.get("mask_png")
	if not encoded is String:
		return _fallback("missing UI mask")
	var mask := _decoded_mask("ui",encoded)
	if mask == null:
		return _fallback("invalid UI mask image")
	# The host emits an L8 mask. Refuse colour/alpha conversions which could hide
	# malformed provenance, and keep explicitly opaque black UI intact.
	if mask.get_format() != Image.FORMAT_L8:
		return _fallback("unsupported UI mask format")
	if not _mask_cache.get("ui", {}).get("binary", false): return _fallback("nonbinary UI mask")
	if world == null: return _fallback("world texture unavailable")
	material.set_shader_parameter("camera_rect", Vector4(clip[0], clip[1], clip[2]-clip[0]+1, clip[3]-clip[1]+1))
	material.set_shader_parameter("world_texture", world)
	material.set_shader_parameter("ui_mask", _mask_texture("ui"))
	material.set_shader_parameter("world_enabled", true)
	var light = world_replay.get("tactical_light") if world_replay!=null else null
	material.set_shader_parameter("tactical_grade",graphics_mode=="tactical" and light!=null and light.active)
	world_enabled = true
	fallback_reason = ""
	var ui_bytes: PackedByteArray = _mask_cache["ui"].bytes
	var source_rgb: PackedByteArray = _source_bytes if source.get_format() == Image.FORMAT_RGB8 and _source_bytes.size() == 192000 else PackedByteArray()
	_current_ui_bytes = ui_bytes
	_set_art(presentation,mask)
	_set_driver_assembly(presentation,mask)
	_current_ui_bytes = PackedByteArray()
	typography.status_numbers_enabled = genesis_art_enabled and 5 in cockpit_art_ids
	var instruments_updated := false
	if (genesis_art_enabled or tactical_interior) and not cockpit_art_ids.is_empty():
		var tags := _current_plate_mask
		if tags!=null:
			var plate_bytes: PackedByteArray = _mask_cache.get("plate",{}).get("bytes",PackedByteArray())
			material.set_shader_parameter("cupola_rail_verified",cupola_rail.verify(source,mask,tags,Rect2i(clip[0],clip[1],clip[2]-clip[0]+1,clip[3]-clip[1]+1),3 in cockpit_art_ids))
			for station in [3,4]:
				if station in cockpit_art_ids:
					cockpit_edges.set_frame(mask,tags,Rect2i(clip[0],clip[1],clip[2]-clip[0]+1,clip[3]-clip[1]+1),_cockpit_donor(station),_current_driver_mask,station,graphics_mode in ["modern","tactical"],bool(material.get_shader_parameter("cupola_rail_verified")),world,
							_mask_texture("ui"),_mask_texture("plate"),_mask_texture("driver") if _current_driver_mask!=null else null,tactical_interior,plate_bytes,_driver_bits if _current_driver_mask!=null else PackedByteArray(),_driver_claims if _current_driver_mask!=null else PackedByteArray())
					cockpit_edges.material.set_shader_parameter("tactical_grade",bool(material.get_shader_parameter("tactical_grade")))
			if genesis_art_enabled and 1 in cockpit_art_ids:
				gunner_trim.set_frame(source,mask,tags,Rect2i(clip[0],clip[1],clip[2]-clip[0]+1,clip[3]-clip[1]+1),world,ui_bytes,plate_bytes,source_rgb)
				gunner_trim.material.set_shader_parameter("tactical_grade",bool(material.get_shader_parameter("tactical_grade")))
			if genesis_art_enabled and 2 in cockpit_art_ids:
				commander_trim.set_frame_with_bytes(source,mask,tags,Rect2i(clip[0],clip[1],clip[2]-clip[0]+1,clip[3]-clip[1]+1),world,ui_bytes,plate_bytes)
			if genesis_art_enabled:
				var raw_orientation: Variant = presentation.get("orientation",{})
				instrument_art.set_frame(source,mask,tags,raw_orientation if raw_orientation is Dictionary else {},ui_bytes,plate_bytes,source_rgb)
				instruments_updated = true
				damage_art.set_frame(source,mask,tags)
	if not instruments_updated:
		instrument_art.clear()
	# Portraits pin their own sources and gate on their own loaded templates
	# (none on a PC-only install), independent of the cockpit donor set.
	portrait_art.set_frame(source,mask,presentation)
	portrait_art.set_scenery(material)
	dynamic_map_art.set_frame(source,presentation)
	typography.set_frame(source,mask,presentation,null,Rect2i(clip[0],clip[1],clip[2]-clip[0]+1,clip[3]-clip[1]+1),ui_bytes,source_rgb)
	reticle_art.clear()
	target_box_art.clear()
	if _art_palette_matches(presentation.get("palette_rgb")):
		reticle_art.set_frame(source,mask,presentation,ui_bytes,source_rgb)
		target_box_art.set_frame(source,mask,presentation,ui_bytes,source_rgb)
	if not typography.world_ink.is_empty() or not reticle_art.ink.is_empty() or not target_box_art.ink.is_empty():
		# Retain the unmodified provenance mask for all art checks above. Only
		# proven bearing and sight ink yield to this same frame's underlying world.
		var current_inputs := [ui_bytes, typography.world_ink, reticle_art.rectangles, target_box_art.rectangles]
		if _composed_texture==null or current_inputs!=_composed_inputs:
			var composed_mask: Image = mask.duplicate()
			for pixel in typography.world_ink: composed_mask.set_pixelv(pixel,Color.BLACK)
			for rect in reticle_art.rectangles: composed_mask.fill_rect(rect,Color.BLACK)
			for rect in target_box_art.rectangles: composed_mask.fill_rect(rect,Color.BLACK)
			var composed_bytes := composed_mask.get_data()
			if _composed_texture==null or composed_bytes!=_composed_bytes:
				_composed_texture=_upload(_composed_texture,_image_shape(mask),composed_mask)
				_composed_bytes=composed_bytes
			_composed_inputs = [current_inputs[0], typography.world_ink.duplicate(), reticle_art.rectangles.duplicate(), target_box_art.rectangles.duplicate()]
		material.set_shader_parameter("ui_mask",_composed_texture)
	return true
