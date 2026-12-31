extends TextureRect
## Whole-region source matches protect original dialogue and unknown transitions.
const CATALOG_SHA := "87cf126af7520262c54a2fd2e4d8b6ede201e9046e0554657beeec41c46cef5d"
const ART := [
	["office-background-v1.png","1f804c91d6f0cfa0e07e99d6a972d921a64bdcc0ed28ce0f07ba59780e1679bf",Vector2i(1586,992)],
	["wilson-v1.png","860fb14285666feef9e01423a8363e80eb5b9a4d616584ed910e57968480c5d2",Vector2i(1293,1217)],
	["wilson-gesture-v2.png","9c3390390ffcc5e8e221207f4eb6a141cb5d179f6e5eddcd63198478478c9df6",Vector2i(1294,1216)],
	["wilson-facepalm-v1.png","008fbf45300cdd8d58471b02f42dcf5067e91329e8434f53ff7f09eea0a7918f",Vector2i(1293,1217)]
]
const BLACK_WILSON_OFFICE := ["wilson-black-v1/office-background-v1.png","24968f482dc883a6581ffb2db21b1b1f1b48fdea7ef9bb8d1d9eb738f937ccf5",Vector2i(1586,992)]
# Chair- and torso-locked 320x200 rectangles for VANCE living mode so Wilson's
# chair, shoulders, collar, and desk contact stay sub-pixel locked across all 6 poses.
# Static / Reduced Motion mode retains each template's original office.json portrait_rect.
const WILSON_LOCKED_RECTS := {
	0: Vector4(85.66, 27.81, 134.57, 129.75),
	1: Vector4(86.00, 36.00, 134.00, 129.00),
	2: Vector4(86.00, 35.20, 134.00, 129.00),
	3: Vector4(86.34, 33.81, 132.76, 130.17),
	4: Vector4(81.50, 36.00, 142.16, 131.40),
	5: Vector4(79.40, 35.87, 147.05, 130.72),
}
const BLACK_WILSON_POSES := [
	["wilson-black-v1/wilson-v1.png","07cd71bc2550bb9e40f34ee3773a2ea9161098f1aca96be0e7399c7ee2f47aa8",Vector2i(1293,1217)],
	["wilson-black-v1/wilson-gesture-v2.png","861a90a0949488a6b2324c17c564e546da6daf915376f7405ada56587dd89452",Vector2i(1294,1216)],
	["wilson-black-v1/wilson-facepalm-v1.png","d93c79ff14ba37af84edccb3772e78024765d7f7eaad2328f6ddd4e215012287",Vector2i(1293,1217)],
	["wilson-black-v1/wilson-arm-lowered-v1.png","664fe9ec2b08cb67b3617c77946690f1cf801153ccc7c696a1c921d945d09617",Vector2i(1282,1227)],
	["wilson-black-v1/wilson-pistol-raised-v1.png","b66632cb096e0b31d5dd5102756b598c2c2266cbf1ffe1b85f077b286dfae860",Vector2i(1320,1191)],
	["wilson-black-v1/wilson-thumbs-up-v1.png","07f63304ce7e2407c8c8ca84689b59567679b012ce0ce370e33fae1a657eac70",Vector2i(1346,1168)],
]
var catalog: Dictionary = {}
const MOTOR_CATALOG_SHA := "a34ebc4d9a81d48c58c34024845b03c2362555f2d818040578cceeed3e3f5c7e"
const MOTOR_ART_SHA := "d32baa65a71d8b3d2f2a0de2f0d93e6e7298a7de8247c696873bfabeff3b84fb"
const MOTOR_PALETTE = [[0,0,0],[255,255,255],[170,170,170],[85,85,85],[85,85,255],[85,255,255],
	[170,0,0],[170,85,0],[0,170,0],[85,255,85],[255,255,85],[0,0,0],[255,85,85],[0,0,170],[85,255,255],[255,255,255]]
static var _motor_json_palette: Array = JSON.parse_string(JSON.stringify(MOTOR_PALETTE))
const SplashAftermathArt = preload("res://scripts/pc_splash_aftermath_art.gd")
const FrontendPanels = preload("res://scripts/pc_frontend_panels.gd")
const FrontendContours = preload("res://scripts/pc_frontend_contours.gd")
const MapArt = preload("res://scripts/pc_map_art.gd")
const NewspaperArt = preload("res://scripts/pc_newspaper_art.gd")
const IntroArt = preload("res://scripts/pc_intro_art.gd")
const InformationArt = preload("res://scripts/pc_information_art.gd")
const ArmingPanelArt = preload("res://scripts/pc_arming_panel_art.gd")
const Typography = preload("res://scripts/pc_typography.gd")
const OriginalCursor = preload("res://scripts/pc_original_cursor.gd")
const FrontendArtShader = preload("res://scripts/pc_frontend_art.gdshader")
const VanceEngine = preload("res://scripts/pc_vance_engine.gd")
var motor_catalog: Dictionary = {}
var motor_indices := PackedByteArray()
# Plate-8 RGB implied by MOTOR_PALETTE, which the live palette must equal.
var motor_expected_rgb := PackedByteArray()
# Facts derived only from an exact (plate mask, UI mask) string pair: whether
# every tag is a known plate on an owned pixel, and the plate-8 pixel runs.
# Source pixels are still compared against those runs on every frame.
var _motor_masks := {"plate":"","ui":"","valid":false,"runs":PackedInt32Array(),"count":0}
# Last decoded L8 masks by role, keyed on their exact base64 PNG text.
var _decoded := {}
var mask_decode_count := 0
var _motor_mask_texture: ImageTexture
var _motor_mask_key := ""
var default_motor_texture: Texture2D
var modern_motor_texture: Texture2D
var modern_art_enabled := false
var _scene_mask_texture: ImageTexture
var _scene_mask_key := ""
var _last_office_bytes := PackedByteArray()
var _last_office_height := -1
var _last_office_hash := ""
var portraits: Array[Texture2D] = []
var default_office: Texture2D
var default_portraits: Array[Texture2D] = []
var black_office: Texture2D
var black_portraits: Array[Texture2D] = []
var modern_classic_office: Texture2D
var modern_classic_portraits: Array[Texture2D] = []
var modern_black_office: Texture2D
var modern_black_portraits: Array[Texture2D] = []
var wilson_style := "classic"
var black_wilson_available := false
var active: Dictionary = {}
var text_enabled := true
var splash_aftermath_art = SplashAftermathArt.new()
var panels = FrontendPanels.new()
var contours = FrontendContours.new()
var map_art = MapArt.new()
var newspaper_art = NewspaperArt.new()
var intro_art = IntroArt.new()
var information_art = InformationArt.new()
var arming_panel = ArmingPanelArt.new()
var typography = Typography.new()
var flow_typography = Typography.new()
var _print_type: Typography
var original_cursor = OriginalCursor.new()
var default_vance = VanceEngine.new()
var modern_vance = VanceEngine.new()
var vance = default_vance
var motion_enabled := false
var vance_state: Dictionary = {}
var _wilson_dialogue := ""
var _wilson_pose := -1
var _wilson_prev_pose := -1
var _wilson_style_seen := ""
var _wilson_clock := 0.0
var _wilson_duration := 0.0
var page_seq := 0
var _wilson_typing_age := 99.0
var _wilson_fp_frames: Array = []
var _wilson_fp_idx := -1
var _wilson_fp_dir := 0
var _wilson_fp_step_t := 0.0
var _wilson_fp_active := false
var _wilson_voiced_this_line := false
var _wilson_held := ""   # the feeling the recording closed on

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	var effect := ShaderMaterial.new()
	effect.shader = FrontendArtShader
	material = effect
	add_child(splash_aftermath_art)
	splash_aftermath_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(map_art)
	map_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panels)
	panels.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(contours)
	resized.connect(func(): contours.fit_to(size))
	add_child(newspaper_art)
	newspaper_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(intro_art)
	intro_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(information_art)
	information_art.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(arming_panel)
	arming_panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(typography)
	typography.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(flow_typography)
	flow_typography.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(original_cursor)
	original_cursor.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	clear()

func clear() -> void:
	active.clear()
	intro_art.clear()
	newspaper_art.clear()
	map_art.clear()
	panels.clear()
	contours.clear()
	splash_aftermath_art.clear()
	information_art.clear()
	arming_panel.clear()
	typography.clear_runs()
	flow_typography.clear_runs()
	original_cursor.clear()
	visible = false
	material.set_shader_parameter("restored_height",0.0)
	material.set_shader_parameter("motor_enabled",false)
	material.set_shader_parameter("scene_enabled",false)
	material.set_shader_parameter("vance_enabled",false)
	material.set_shader_parameter("u_v_arm_meta",Vector4.ZERO)
	vance_state = {}

func reset_motion() -> void:
	vance.reset_state()
	vance_state = {}
	_wilson_dialogue = ""
	_wilson_pose = -1
	_wilson_prev_pose = -1
	_wilson_style_seen = ""
	_wilson_clock = 0.0
	_wilson_duration = 0.0
	_wilson_typing_age = 99.0
	_wilson_fp_frames = []
	_wilson_fp_idx = -1
	_wilson_fp_dir = 0
	_wilson_fp_step_t = 0.0
	_wilson_fp_active = false
	_wilson_voiced_this_line = false
	if material is ShaderMaterial:
		material.set_shader_parameter("vance_enabled", false)
		material.set_shader_parameter("u_v_expr_mix", 0.0)
		material.set_shader_parameter("u_v_arm_meta", Vector4.ZERO)
	queue_redraw()

func set_hud_style(style: String) -> void:
	typography.set_hud_style(style)
	flow_typography.set_hud_style(style)

func load_sources(root_path: String) -> bool:
	return load_with_crew(root_path, {})

func load_with_crew(root_path: String, crew: Dictionary) -> bool:
	clear()
	catalog.clear()
	portraits.clear()
	default_office = null
	default_portraits.clear()
	black_office = null
	black_portraits.clear()
	modern_classic_office = null
	modern_classic_portraits.clear()
	modern_black_office = null
	modern_black_portraits.clear()
	black_wilson_available = false
	material.set_shader_parameter("office", null)
	_decoded.clear()
	_motor_masks={"plate":"","ui":"","valid":false,"runs":PackedInt32Array(),"count":0}
	_motor_mask_key="";_scene_mask_key=""
	_last_office_bytes.clear();_last_office_height=-1;_last_office_hash=""
	flow_typography.load_sources(root_path.path_join("GAME"))
	# Text restoration needs only its own pinned GAME fonts, never the office art.
	typography.load_sources(root_path.path_join("GAME"))
	original_cursor.load_sources(root_path)
	_load_motor_pool(root_path)
	intro_art.load_sources(root_path)
	newspaper_art.load_sources(root_path)
	map_art.load_sources(root_path)
	splash_aftermath_art.load_sources(root_path)
	information_art.load_sources(root_path, crew)
	arming_panel.load_sources(root_path)
	var path := root_path.path_join("local-art/pc-frontend-v1/office.json")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=CATALOG_SHA: return false
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	for source in data.sources:
		var original := root_path.path_join("GAME/"+source)
		if not FileAccess.file_exists(original) or FileAccess.get_sha256(original)!=data.sources[source]: return false
	var textures: Array[Texture2D] = []
	for entry in ART:
		path = root_path.path_join("local-art/genesis/remastered/"+entry[0])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=entry[1]: return false
		var image := Image.load_from_file(path)
		if image==null or image.get_size()!=entry[2]: return false
		if not textures.is_empty(): prepare_portrait(image)
		textures.append(ImageTexture.create_from_image(image))
	portraits.assign(textures.slice(1))
	if not _load_wilson_completion(root_path,data):
		portraits.clear()
		material.set_shader_parameter("office", null)
		return false
	default_office = textures[0]
	default_portraits = portraits.duplicate()
	black_wilson_available = _load_black_wilson(root_path)
	_load_modern_wilson(root_path)
	var wilson_keys := [
		"wilson:classic:0", "wilson:classic:1", "wilson:classic:2", "wilson:classic:3", "wilson:classic:4", "wilson:classic:5",
		"wilson:ega:0", "wilson:ega:1", "wilson:ega:2", "wilson:ega:3", "wilson:ega:4", "wilson:ega:5",
	]
	default_vance.load_sources(root_path, wilson_keys, true, "local-art/pc-vance-v1")
	modern_vance.load_sources(root_path, wilson_keys, true, "local-art/pc-vance-modern-v1")
	if not modern_classic_portraits.is_empty(): modern_vance.neutral_faces["wilson:classic:0"] = modern_classic_portraits[0]
	if not modern_black_portraits.is_empty(): modern_vance.neutral_faces["wilson:ega:0"] = modern_black_portraits[0]
	vance = modern_vance if (modern_art_enabled and modern_vance.loaded) else default_vance
	_apply_wilson_style()
	catalog = data
	return true

func _load_modern_wilson(root_path: String) -> void:
	var tac_dir := root_path.path_join("local-art/pc-tactical-art-v1")
	var mpath := tac_dir.path_join("manifest.json")
	if not FileAccess.file_exists(mpath): return
	var mdata = JSON.parse_string(FileAccess.get_file_as_string(mpath))
	if not mdata is Dictionary or not mdata.get("assets") is Dictionary: return
	var assets: Dictionary = mdata.assets
	for style in ["classic", "ega"]:
		var off_spec = assets.get("wilson_" + style + "_office")
		if not off_spec is Dictionary: continue
		var off_path := tac_dir.path_join(str(off_spec.get("file", "")))
		if not FileAccess.file_exists(off_path) or FileAccess.get_sha256(off_path) != str(off_spec.get("sha256", "")): continue
		var off_img := Image.load_from_file(off_path)
		if off_img == null or off_img.get_size() != Vector2i(1586, 992): continue
		var loaded: Array[Texture2D] = []
		var ok := true
		for p in 6:
			var pspec = assets.get("wilson_" + style + "_" + str(p))
			if not pspec is Dictionary: ok = false; break
			var ppath := tac_dir.path_join(str(pspec.get("file", "")))
			if not FileAccess.file_exists(ppath): ok = false; break
			if FileAccess.get_sha256(ppath) != str(pspec.get("sha256", "")):
				push_warning("Painted Wilson isn't used: %s no longer matches its manifest" % ppath.get_file())
				ok = false
				break
			var pimg := Image.load_from_file(ppath)
			if pimg == null or pimg.get_size() != Vector2i(int(pspec.size[0]), int(pspec.size[1])): ok = false; break
			prepare_portrait(pimg)
			loaded.append(ImageTexture.create_from_image(pimg))
		if ok and loaded.size() == 6:
			if style == "classic":
				modern_classic_office = ImageTexture.create_from_image(off_img)
				modern_classic_portraits = loaded
			else:
				modern_black_office = ImageTexture.create_from_image(off_img)
				modern_black_portraits = loaded

func _load_black_wilson(root_path: String) -> bool:
	var office_path := root_path.path_join("local-art/genesis/remastered/" + BLACK_WILSON_OFFICE[0])
	if not FileAccess.file_exists(office_path) or FileAccess.get_sha256(office_path) != BLACK_WILSON_OFFICE[1]:
		return false
	var office_img := Image.load_from_file(office_path)
	if office_img == null or office_img.get_size() != BLACK_WILSON_OFFICE[2]:
		return false
	var loaded: Array[Texture2D] = []
	for entry in BLACK_WILSON_POSES:
		var path := root_path.path_join("local-art/genesis/remastered/" + entry[0])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path) != entry[1]:
			return false
		var image := Image.load_from_file(path)
		if image == null or image.get_size() != entry[2]:
			return false
		prepare_portrait(image)
		loaded.append(ImageTexture.create_from_image(image))
	black_office = ImageTexture.create_from_image(office_img)
	black_portraits = loaded
	return true

func set_wilson_style(style: String) -> bool:
	if style not in ["classic", "ega"]:
		return false
	if style == "ega" and not black_wilson_available:
		wilson_style = "classic"
		_apply_wilson_style()
		return false
	wilson_style = style
	_apply_wilson_style()
	return true

func _apply_wilson_style() -> void:
	var use_black := wilson_style == "ega" and black_wilson_available and black_office != null and black_portraits.size() == default_portraits.size()
	var use_mod_black := use_black and modern_art_enabled and modern_black_office != null and modern_black_portraits.size() == default_portraits.size()
	var use_mod_classic := (not use_black) and modern_art_enabled and modern_classic_office != null and modern_classic_portraits.size() == default_portraits.size()
	if use_mod_black:
		portraits = modern_black_portraits.duplicate()
		material.set_shader_parameter("office", modern_black_office)
	elif use_mod_classic:
		portraits = modern_classic_portraits.duplicate()
		material.set_shader_parameter("office", modern_classic_office)
	else:
		portraits = black_portraits.duplicate() if use_black else default_portraits.duplicate()
		material.set_shader_parameter("office", black_office if use_black else default_office)
	if active.get("scene") == "office":
		var pose := int(active.get("pose", -1))
		if pose >= 0 and pose < portraits.size():
			material.set_shader_parameter("portrait", portraits[pose])
			queue_redraw()

func _load_wilson_completion(root_path:String,data:Dictionary) -> bool:
	var path:=root_path.path_join("local-art/pc-wilson-completion-v1/office.json")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!="c88c54cf95a50465db199220dda3daef36d7a7f70fbcbb53b31a9c8e151dafdf":return false
	var supplement:Dictionary=JSON.parse_string(FileAccess.get_file_as_string(path))
	for source in supplement.sources:
		path=root_path.path_join("GAME/"+source)
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=supplement.sources[source]:return false
	var extra:Array[Texture2D]=[]
	for entry in supplement.templates:
		if int(entry.pose)!=3+extra.size():return false
		path=root_path.path_join("local-art/genesis/remastered/"+entry.art.file)
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=entry.art.sha256:return false
		var image:=Image.load_from_file(path)
		if image==null or image.get_size()!=Vector2i(entry.art.size[0],entry.art.size[1]):return false
		prepare_portrait(image)
		extra.append(ImageTexture.create_from_image(image))
	portraits.append_array(extra)
	data.templates.append_array(supplement.templates)
	return true

# Wilson (~1300px) fills a ~131px source cell. Premultiplied alpha lets the
# mip chain average his silhouette without darkening it toward the black
# transparent texels; the shader composites premultiplied colour.
static func prepare_portrait(image: Image) -> void:
	image.convert(Image.FORMAT_RGBA8)
	image.premultiply_alpha()
	image.generate_mipmaps()

func panel_border(source: Image, y: int) -> bool:
	if y==200: return true
	# Complete white top border plus blue interior corners, as drawn by the
	# original dialogue box. The art shader preserves this row and all rows
	# below it; separately verified typography may redraw complete glyph lines.
	if source.get_format()==Image.FORMAT_RGB8 and source.get_width()==320:
		var row_start := y*960
		if source.get_data().slice(row_start,row_start+960).count(255)!=960: return false
	else:
		for x in 320:
			if source.get_pixel(x,y).to_rgba32()!=0xffffffff: return false
	return source.get_pixel(1,y+1).to_rgba32()==0x5555ffff and source.get_pixel(318,y+1).to_rgba32()==0x5555ffff

func _load_motor_pool(root_path: String) -> void:
	motor_catalog.clear()
	motor_indices.clear()
	motor_expected_rgb.clear()
	default_motor_texture = null
	modern_motor_texture = null
	material.set_shader_parameter("motor_pool", null)
	var path := root_path.path_join("local-art/pc-motor-pool-v1/motor-pool.json")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=MOTOR_CATALOG_SHA: return
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(path))
	path=root_path.path_join("GAME/ATBASE.BIN")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=data.source_sha256: return
	path=root_path.path_join("local-art/genesis/remastered/motor-pool-v2.png")
	if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=MOTOR_ART_SHA: return
	var image := Image.load_from_file(path)
	if image==null or image.get_size()!=Vector2i(1586,992): return
	var packed := Marshalls.base64_to_raw(data.packed_indices_base64)
	if packed.size()!=32000: return
	default_motor_texture = ImageTexture.create_from_image(image)
	var tac_dir := root_path.path_join("local-art/pc-tactical-art-v1")
	var tac_manifest_path := tac_dir.path_join("manifest.json")
	if FileAccess.file_exists(tac_manifest_path):
		var tm = JSON.parse_string(FileAccess.get_file_as_string(tac_manifest_path))
		if tm is Dictionary and tm.get("assets") is Dictionary and tm.assets.has("motor_pool"):
			var mp: Dictionary = tm.assets["motor_pool"]
			var mp_path := tac_dir.path_join(str(mp.get("file", "")))
			if FileAccess.file_exists(mp_path) and FileAccess.get_sha256(mp_path) == str(mp.get("sha256", "")):
				var mp_img := Image.load_from_file(mp_path)
				if mp_img != null and mp_img.get_size() == Vector2i(1586, 992):
					modern_motor_texture = ImageTexture.create_from_image(mp_img)
	material.set_shader_parameter("motor_pool", modern_motor_texture if (modern_art_enabled and modern_motor_texture != null) else default_motor_texture)
	for byte in packed:
		motor_indices.append(byte>>4)
		motor_indices.append(byte&15)
	motor_expected_rgb.resize(64000*3)
	for at in 64000:
		var colour: Array=MOTOR_PALETTE[motor_indices[at]]
		for c in 3: motor_expected_rgb[at*3+c]=colour[c]
	motor_catalog=data

func set_modern_art(enabled: bool) -> void:
	var changed := modern_art_enabled != enabled
	modern_art_enabled = enabled
	if material is ShaderMaterial and default_motor_texture != null:
		material.set_shader_parameter("motor_pool", modern_motor_texture if (enabled and modern_motor_texture != null) else default_motor_texture)
	if changed:
		vance = modern_vance if (enabled and modern_vance.loaded) else default_vance
		_wilson_fp_frames = []
		_wilson_fp_active = false
		if material is ShaderMaterial:
			material.set_shader_parameter("vance_enabled", false)
			material.set_shader_parameter("u_v_arm_meta", Vector4.ZERO)
		_apply_wilson_style()
	information_art.set_modern_art(enabled)
	intro_art.set_modern_art(enabled)
	splash_aftermath_art.set_modern_art(enabled)
	queue_redraw()

func _set_motor_pool(source: Image, presentation: Dictionary) -> bool:
	if motor_catalog.is_empty(): return false
	var overlay = presentation.get("plate_overlay")
	var ui = presentation.get("ui_overlay")
	var palette = presentation.get("palette_rgb")
	if not overlay is Dictionary or not ui is Dictionary or not palette is Array or palette.size()!=16: return false
	if palette != MOTOR_PALETTE and palette != _motor_json_palette:
		for i in 16:
			if not palette[i] is Array or palette[i].size()!=3: return false
			for c in 3:
				if palette[i][c]!=MOTOR_PALETTE[i][c]: return false
	if overlay.get("width")!=320 or overlay.get("height")!=200: return false
	if ui.get("width")!=320 or ui.get("height")!=200: return false
	var plates = overlay.get("plates")
	if not plates is Dictionary: return false
	var donor = plates.get("8")
	if not donor is Dictionary or donor.get("source")!="ATBASE.BIN" or donor.get("source_sha256")!=motor_catalog.source_sha256: return false
	# Most SIM frames are combat, not this frontend. Avoid decoding two full
	# PNG masks and scanning 64,000 pixels when the background is absent.
	var claimed = donor.get("pixels")
	if not (claimed is int or claimed is float) or claimed<=0 or claimed>64000: return false
	if not overlay.get("mask_png") is String or not ui.get("mask_png") is String: return false
	var mask := _decode_l8("plate",overlay.mask_png)
	var original_ui := _decode_l8("ui",ui.mask_png)
	if mask==null or original_ui==null: return false
	if overlay.mask_png!=_motor_masks.plate or ui.mask_png!=_motor_masks.ui: _analyse_motor_masks(overlay.mask_png,ui.mask_png,mask,original_ui)
	if not _motor_masks.valid: return false
	# Every plate-8 pixel must carry its exact ATBASE colour in this frame.
	var rgb := source.get_data()
	var runs: PackedInt32Array=_motor_masks.runs
	for i in range(0,runs.size(),2):
		if rgb.slice(runs[i]*3,runs[i+1]*3)!=motor_expected_rgb.slice(runs[i]*3,runs[i+1]*3): return false
	var count: int=_motor_masks.count
	if count==0 or donor.get("pixels")!=count: return false
	_show(source)
	if _motor_mask_texture==null or overlay.mask_png!=_motor_mask_key:
		_motor_mask_texture=_upload(_motor_mask_texture,mask)
		_motor_mask_key=overlay.mask_png
	material.set_shader_parameter("aux_mask",_motor_mask_texture)
	material.set_shader_parameter("motor_enabled",true)
	active={"scene":"motor_pool","name":"Genesis motor pool","pixels":count}
	if text_enabled: typography.set_motor_pool_menu(source,original_ui,mask)
	if arming_panel.set_frame(source,original_ui,mask,typography.runs,palette,material.get_shader_parameter("motor_pool")):
		typography.use_clipboard_style()
		active.arming_panel="PC clipboard"
	visible=true
	return true

# Exact base64 text is the cache key; callers only read the returned image.
func _decode_l8(role: String, png: String) -> Image:
	var cached: Array=_decoded.get(role,[])
	if not cached.is_empty() and cached[0]==png: return cached[1]
	mask_decode_count+=1
	var image := Image.new()
	if image.load_png_from_buffer(Marshalls.base64_to_raw(png))!=OK or image.get_size()!=Vector2i(320,200) or image.get_format()!=Image.FORMAT_L8: image=null
	_decoded[role]=[png,image]
	return image

func _analyse_motor_masks(plate_png: String, ui_png: String, mask: Image, original_ui: Image) -> void:
	# Same predicate as the former per-pixel scan, row by row: every tag is a
	# known plate (0..8) and any plate pixel is UI-owned. Records plate-8 runs.
	_motor_masks={"plate":plate_png,"ui":ui_png,"valid":false,"runs":PackedInt32Array(),"count":0}
	var tags := mask.get_data()
	var bits := original_ui.get_data()
	var known := 0
	for id in 9: known+=tags.count(id)
	if known!=tags.size(): return
	var runs := PackedInt32Array()
	for y in 200:
		var lo := y*320
		var row := tags.slice(lo,lo+320)
		if row.count(0)==320: continue
		if bits.slice(lo,lo+320).count(255)!=320:
			for x in 320:
				if row[x]!=0 and bits[lo+x]!=255: return
		var plate := row.count(8)
		if plate==0: continue
		if plate==320:
			_append_run(runs,lo,lo+320)
			continue
		var start := -1
		for x in 321:
			var inside := x<320 and row[x]==8
			if inside and start<0: start=x
			elif not inside and start>=0:
				_append_run(runs,lo+start,lo+x)
				start=-1
	_motor_masks.runs=runs
	_motor_masks.count=tags.count(8)
	_motor_masks.valid=true

static func _append_run(runs: PackedInt32Array, start: int, end: int) -> void:
	# Contiguous pixel indices (including across rows) share one [start,end) run.
	if not runs.is_empty() and runs[runs.size()-1]==start: runs[runs.size()-1]=end
	else: runs.append_array(PackedInt32Array([start,end]))

static func _upload(current: ImageTexture, image: Image) -> ImageTexture:
	# Same-size/format images refresh the existing texture resource in place.
	if current!=null and DisplayServer.get_name()!="headless" and Vector2i(current.get_size())==image.get_size() and current.get_format()==image.get_format() and not current.has_mipmaps():
		current.update(image)
		return current
	return ImageTexture.create_from_image(image)

func _show(source: Image) -> void:
	texture=_upload(texture as ImageTexture,source)

# Native Genesis menus and journal snapshots have no scalable type layer.
# Reuse the same proof and original glyph shapes on their private copies.
func print_place_names(target: Image, source: Image, presentation: Dictionary, program: Dictionary) -> void:
	if target==source or program.get("name") not in ["START","BRIEF","END"] or presentation.get("frontend_program")!=program: return
	var candidates=presentation.get("text_runs")
	if not candidates is Array or candidates.is_empty() or flow_typography.fonts.is_empty(): return
	if not candidates.any(func(r): return r is Dictionary and r.get("text") is String and (r.text.containsn("mossel") or r.text.containsn("nuremburg") or (program.name=="BRIEF" and r.text.length()==1))): return
	var overlay=presentation.get("ui_overlay")
	if not overlay is Dictionary or not overlay.get("mask_png") is String: return
	var mask:=_decode_l8("ui",overlay.mask_png)
	if mask==null: return
	if _print_type==null:
		_print_type=Typography.new()
		_print_type.hide()
		add_child(_print_type)
	_print_type.fonts=flow_typography.fonts
	_print_type.font_geometry=flow_typography.font_geometry
	_print_type.set_frame(source,mask,presentation)
	_print_type.merge_frontend_runs(source,mask)
	for run in _print_type.runs:
		var words: String=run.text
		if words==run.text: continue
		var box:=Rect2i(run.rect)
		var at:=box.position
		if run.get("heading",false): at.x+=(box.size.x-words.length()*run.cell_size.x)/2
		target.fill_rect(box,run.background)
		for i in words.length():
			for span: Rect2 in run.glyphs[words.unicode_at(i)]:
				target.fill_rect(Rect2i(at+Vector2i(span.position),Vector2i(span.size)),run.foreground)
			at.x+=run.cell_size.x

func set_frame(source: Image, program: Dictionary, presentation: Dictionary={}, paired_world: bool=false) -> bool:
	# SIM can show the motor pool, but never Wilson's office. Even prepare([])
	# can upload a finished texture. Resume that work on the next frontend frame.
	if motion_enabled and program.get("name") != "SIM":
		var wilson := "wilson:"+wilson_style
		# The painted Wilson speaks with his first pose's face in all of them, so the other poses have no drawings of their own there.
		vance.prepare([wilson+":0",wilson+":0|","arm:"+wilson_style,wilson+":0|stern",wilson+":1",wilson+":1|",wilson+":0|proud",wilson+":3",wilson+":3|",
			wilson+":4",wilson+":4|stern",wilson+":5",wilson+":5|proud",wilson+":2","facepalm:"+wilson_style])
	var restored := _set_art_frame(source,program,presentation)
	if source==null or source.get_size()!=Vector2i(320,200) or source.get_format()!=Image.FORMAT_RGB8: return restored
	if active.get("scene")=="intro": return restored # Its fitted credit lettering already owns these cells.
	var name: String=program.get("name","")
	if name in ["START","BRIEF","END"]:
		if presentation.get("frontend_program")!=program: return restored
	elif name=="SIM":
		if not restored and presentation.get("draw_pass") is Dictionary: return restored
	else: return restored
	var overlay= presentation.get("ui_overlay")
	if not overlay is Dictionary or overlay.get("width")!=320 or overlay.get("height")!=200 or not overlay.get("mask_png") is String: return restored
	var mask:=_decode_l8("ui",overlay.mask_png)
	if mask==null: return restored
	var bits:=mask.get_data()
	if bits.count(0)+bits.count(255)!=bits.size(): return restored
	var replay:=false
	if paired_world and program.get("name")=="START" and presentation.get("draw_pass") is Dictionary and presentation.draw_pass.get("frontend_scene")=="START/ANIM":
		if _scene_mask_texture==null or overlay.mask_png!=_scene_mask_key:
			_scene_mask_texture=_upload(_scene_mask_texture,mask)
			_scene_mask_key=overlay.mask_png
		material.set_shader_parameter("aux_mask",_scene_mask_texture)
		material.set_shader_parameter("scene_enabled",true)
		replay=true
		active.preview="Original START/ANIM draw, high-resolution replay"
	original_cursor.set_frame(source,presentation)
	flow_typography.set_frame(source,mask,presentation,original_cursor.mask)
	# Keep previously restored information/office/arming colours and layouts.
	flow_typography.runs.assign(flow_typography.runs.filter(func(run):
		return not typography.runs.any(func(old):return old.rect.intersects(run.rect))))
	for label in flow_typography.labels: label.hide()
	if text_enabled:
		flow_typography.merge_frontend_runs(source,panels.title_mask(source,mask,flow_typography.runs))
		flow_typography._layout()
	if not map_art.active.is_empty() and not replay:
		contours.fit_to(size)
		var protected: Array=[]
		for run in typography.runs+flow_typography.runs: protected.append(run.rect)
		contours.set_frame(source,protected,original_cursor.mask)
	if not text_enabled:
		flow_typography.clear_runs()
		original_cursor.clear()
		return restored
	if flow_typography.runs.is_empty(): return restored
	if not restored:
		_show(source)
		active={"scene":"text","name":"Original "+name+" typography"}
		if replay: active.preview="Original START/ANIM draw, high-resolution replay"
	visible=true
	return true

func _set_art_frame(source: Image, program: Dictionary, presentation: Dictionary={}) -> bool:
	var prev_office: bool = active.get("scene") == "office"
	var prev_pose := int(active.get("pose", -1))
	var keep_vance: bool = prev_office and motion_enabled and vance.loaded and material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled"))
	var prev_vance_state := vance_state if keep_vance else {}
	var prev_arm: Variant = material.get_shader_parameter("u_v_arm_meta") if keep_vance else null
	clear()
	if source==null or source.get_size()!=Vector2i(320,200):
		intro_art.reset_shot()
		return false
	if source.get_format()!=Image.FORMAT_RGB8:
		intro_art.reset_shot()
		return false
	if splash_aftermath_art.set_frame(source,program):
		intro_art.reset_shot()
		_show(source)
		active={"scene":"splash_aftermath","name":splash_aftermath_art.active.name}
		visible=true
		return true
	if newspaper_art.set_frame(source,program):
		intro_art.reset_shot()
		_show(source)
		active={"scene":"newspaper","name":newspaper_art.active.name,"height":newspaper_art.active.height}
		visible=true
		return true
	if program.get("name")=="START":
		intro_art.outline_text_enabled=text_enabled
		if intro_art.set_frame(source,program):
			_show(source)
			active = {"scene":"intro","name":intro_art.active.name}
			if intro_art.active.dedication: active.dedication="David \"Ming\" Kenny"
			visible = true
			return true
		information_art.caption_text_enabled=text_enabled
		# Information pages share FRAME's border. Their full-frame binding must
		# precede the generic border-only restoration.
		if information_art.set_frame(source,program):
			_show(source)
			active = {"scene":"information","name":information_art.active.name}
			if text_enabled: typography.set_information_page(source,information_art.active.text_runs)
			visible = true
			return true
	else:
		intro_art.reset_shot()
	if map_art.set_frame(source,program,presentation):
		_show(source)
		active={"scene":"map_frame","name":"Mission summary frame"}
		visible=true
		return true
	if panels.set_frame(source,program):
		_show(source)
		active={"scene":"mission_title","name":"Original mission title"}
		visible=true
		return true
	if program.get("name")=="SIM": return _set_motor_pool(source,presentation)
	if catalog.is_empty() or program.get("name") not in ["BRIEF","END"]: return false
	var bytes := source.get_data()
	for height in catalog.heights:
		var h := int(height)
		if not panel_border(source,h): continue
		var hash := ""
		if bytes == _last_office_bytes and h == _last_office_height:
			hash = _last_office_hash
		else:
			var hasher := HashingContext.new()
			hasher.start(HashingContext.HASH_SHA256)
			hasher.update(bytes.slice(0,320*h*3))
			hash = hasher.finish().hex_encode()
			_last_office_bytes = bytes
			_last_office_height = h
			_last_office_hash = hash
		var matches: Array = catalog.templates.filter(func(t):return t.hashes[str(h)]==hash)
		if matches.size()!=1: continue
		var item: Dictionary = matches[0]
		active = {"scene":"office","pose":int(item.pose),"name":item.name,"height":h}
		_show(source)
		material.set_shader_parameter("portrait",portraits[int(item.pose)])
		var r: Array = item.portrait_rect
		var base_rect := Vector4(r[0],r[1],r[2],r[3])
		var pose_id := int(item.pose)
		material.set_shader_parameter("portrait_rect", WILSON_LOCKED_RECTS.get(pose_id, base_rect) if (keep_vance and pose_id == prev_pose) else base_rect)
		material.set_shader_parameter("restored_height",float(h))
		if keep_vance and pose_id == prev_pose:
			# The original draws his page sixty times a second and his drawings change twenty-four times, so they stay on show.
			material.set_shader_parameter("vance_enabled",true)
			material.set_shader_parameter("u_v_arm_meta",prev_arm)
			vance_state = prev_vance_state
		if text_enabled: typography.set_office_dialogue(source,h)
		visible = true
		return true
	return false

func _wilson_visible_dialogue() -> String:
	# The runs come in the order in which overlaps are settled, newest first. He reads from the top line down.
	var written: Array = typography.runs.duplicate()
	written.sort_custom(func(a, b): return a.rect.position.y < b.rect.position.y)
	var lines: PackedStringArray = []
	for run in written:
		var t := str(run.get("text", "")).strip_edges()
		if not t.is_empty():
			lines.append(t)
	return " ".join(lines)

func _restore_static_wilson_rect() -> void:
	if material is ShaderMaterial and active.get("scene") == "office":
		var p_idx := int(active.get("pose", -1))
		if p_idx >= 0 and catalog.has("templates"):
			for t in catalog.templates:
				if int(t.get("pose", -1)) == p_idx and t.get("portrait_rect") is Array:
					var r: Array = t.portrait_rect
					material.set_shader_parameter("portrait_rect", Vector4(r[0], r[1], r[2], r[3]))
					break

func advance(delta: float, voice_state: Dictionary = {}, dialogue_override: String = "") -> bool:
	if not visible or active.get("scene") != "office" or not motion_enabled or not vance.loaded:
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			material.set_shader_parameter("u_v_arm_meta", Vector4.ZERO)
			_restore_static_wilson_rect()
			vance_state = {}
			queue_redraw()
			return true
		return false
	var pose := int(active.get("pose", 0))
	var key := "wilson:%s:%d" % [wilson_style, pose]
	if not vance.has_portrait(key):
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			_restore_static_wilson_rect()
			vance_state = {}
			queue_redraw()
			return true
		return false
	if material is ShaderMaterial and WILSON_LOCKED_RECTS.has(pose):
		material.set_shader_parameter("portrait_rect", WILSON_LOCKED_RECTS[pose])

	var step_dt := clampf(delta, 0.0, 0.05)
	var dialogue := dialogue_override.strip_edges() if not dialogue_override.strip_edges().is_empty() else _wilson_visible_dialogue()
	var pose_changed := false
	var fp_sigh_now := false
	if pose != _wilson_pose or wilson_style != _wilson_style_seen:
		pose_changed = (_wilson_pose >= 0 and pose != _wilson_pose)
		_wilson_prev_pose = _wilson_pose if pose_changed else -1
		var style_changed := wilson_style != _wilson_style_seen
		_wilson_dialogue = dialogue
		_wilson_pose = pose
		_wilson_style_seen = wilson_style
		_wilson_clock = 0.0
		_wilson_duration = VanceEngine.estimate_text_duration(dialogue)
		page_seq += 1
		_wilson_typing_age = 0.0 if not dialogue.is_empty() else 99.0
		_wilson_voiced_this_line = false
		if style_changed:
			_wilson_fp_frames = []
			_wilson_fp_idx = -1
			_wilson_fp_dir = 0
			_wilson_fp_step_t = 0.0
			_wilson_fp_active = false
		elif pose_changed and (pose == 2 or _wilson_prev_pose == 2 or _wilson_fp_active):
			var fp_texs: Array = vance.get_wilson_facepalm_frames(wilson_style)
			if fp_texs.size() >= 3:
				_wilson_fp_frames = fp_texs
				if pose == 2:
					# Raise hands toward face; if already mid-transition, reverse smoothly from current cel!
					if not _wilson_fp_active or _wilson_fp_idx < 0:
						_wilson_fp_idx = 0
						_wilson_fp_step_t = 0.0
					_wilson_fp_dir = 1
					_wilson_fp_active = true
				else:
					# Lower hands cleanly from face (or reverse from current cel if interrupted mid-raise!)
					if not _wilson_fp_active or _wilson_fp_idx < 0:
						_wilson_fp_idx = fp_texs.size() - 1
						_wilson_fp_step_t = 0.0
					_wilson_fp_dir = -1
					_wilson_fp_active = true
			else:
				_wilson_fp_active = false
				_wilson_fp_idx = -1
				_wilson_fp_dir = 0
				_wilson_fp_step_t = 0.0
	elif dialogue != _wilson_dialogue:
		# Typewriter-aware speech tracking: BRIEF.EXE & END.EXE print dialogue progressively.
		# When new characters extend the current text prefix, NEVER reset the speech clock!
		if _wilson_dialogue.length() >= 3 and dialogue.begins_with(_wilson_dialogue):
			var added := dialogue.substr(_wilson_dialogue.length())
			_wilson_dialogue = dialogue
			_wilson_clock += step_dt
			_wilson_typing_age = 0.0
			_wilson_duration = maxf(_wilson_duration, maxf(VanceEngine.estimate_text_duration(dialogue), _wilson_clock + maxf(0.45, VanceEngine.estimate_text_duration(added))))
		else:
			_wilson_dialogue = dialogue
			_wilson_clock = 0.0
			_wilson_duration = VanceEngine.estimate_text_duration(dialogue)
			page_seq += 1
			_wilson_typing_age = 0.0 if not dialogue.is_empty() else 99.0
			_wilson_voiced_this_line = false
	elif not dialogue.is_empty():
		_wilson_clock += step_dt
		_wilson_typing_age += step_dt

	# Seven drawings take his hands to his face on twos (0.58 s at any refresh rate) and away again on ones:
	# on some pages he speaks at once, and his mouth must be free by then.
	var fp_transition_now := false
	if _wilson_fp_active and not _wilson_fp_frames.is_empty() and material is ShaderMaterial:
		var fp_dur := VanceEngine.ANIM_DT * (2.0 if _wilson_fp_dir > 0 else 1.0)
		if not pose_changed:
			_wilson_fp_step_t += step_dt
			while _wilson_fp_step_t >= fp_dur - 0.0005 and _wilson_fp_active:
				_wilson_fp_step_t -= fp_dur
				var nxt_fp := _wilson_fp_idx + _wilson_fp_dir
				if nxt_fp < 0 or nxt_fp >= _wilson_fp_frames.size():
					_wilson_fp_active = false
					_wilson_fp_idx = -1
					_wilson_fp_dir = 0
					_wilson_fp_step_t = 0.0
					if pose == 2:
						fp_sigh_now = true
					elif pose != 0:
						# Hands just lowered smoothly back onto the desk (fp_0);
						# hand off into a smooth 0 -> pose right-arm arc instead of snapping!
						pose_changed = true
						_wilson_prev_pose = 0
					if pose >= 0 and pose < portraits.size():
						material.set_shader_parameter("portrait", portraits[pose])
						if WILSON_LOCKED_RECTS.has(pose):
							material.set_shader_parameter("portrait_rect", WILSON_LOCKED_RECTS[pose])
				else:
					_wilson_fp_idx = nxt_fp
		if _wilson_fp_active and _wilson_fp_idx >= 0 and _wilson_fp_idx < _wilson_fp_frames.size():
			material.set_shader_parameter("portrait", _wilson_fp_frames[_wilson_fp_idx])
			material.set_shader_parameter("portrait_rect", WILSON_LOCKED_RECTS[2])
			fp_transition_now = true

	var base_emotion := str(vance.catalog[key].get("base_emotion", "firm"))
	var emo := VanceEngine.classify_text_emotion(dialogue, base_emotion, pose)
	var expr_slot := VanceEngine.emotion_to_expr_slot(emo, "wilson")
	var speech: Dictionary = {}
	if bool(voice_state.get("playing", false)) and str(voice_state.get("cue", "")).begins_with("wilson"):   # from behind his hands as well
		_wilson_voiced_this_line = true
		var cue := str(voice_state.get("cue", ""))
		var info := vance.cue_info(cue)
		var spoken := str(info.get("text", voice_state.get("text", dialogue)))
		var v_emo := str(info.get("emotion", emo))
		_wilson_held = str(info.get("closing_emotion", v_emo))
		speech = {
			"active": true,
			"line_id": "cue:" + cue,
			"text": spoken,
			"duration": maxf(float(info.get("duration", 0.0)), float(voice_state.get("duration", 0.0))),
			"position": float(voice_state.get("position", 0.0)),
			"energy": info.get("energy", []),
			"emotion": v_emo,
			"expr_slot": VanceEngine.emotion_to_expr_slot(v_emo, "wilson"),
			"edge_lock": false,
			"pose_changed": pose_changed,
			"prev_pose": _wilson_prev_pose,
		}
	elif pose == 2 or fp_transition_now:
		speech = {"active": false, "emotion": "frustrated", "edge_lock": false, "pose_changed": pose_changed, "prev_pose": _wilson_prev_pose}
	elif (not _wilson_voiced_this_line) and not bool(voice_state.get("due", false)) and not dialogue.is_empty() and (_wilson_clock < _wilson_duration or _wilson_typing_age < 0.35):
		speech = {
			"active": true,
			"line_id": "wilson:%s:%d:%d" % [wilson_style, pose, page_seq],
			"text": dialogue,
			"duration": maxf(_wilson_duration, _wilson_clock + 0.45),
			"position": _wilson_clock,
			"emotion": emo,
			"expr_slot": expr_slot,
			"edge_lock": false,
			"pose_changed": pose_changed,
			"prev_pose": _wilson_prev_pose,
		}
	else:
		if _wilson_voiced_this_line:
			emo = _wilson_held
			expr_slot = VanceEngine.emotion_to_expr_slot(emo, "wilson")
		speech = {"active": false, "emotion": emo, "expr_slot": expr_slot, "edge_lock": false, "pose_changed": pose_changed, "prev_pose": _wilson_prev_pose}

	speech["fp_transition"] = fp_transition_now   # his hands are over his face, or on their way
	speech["fp_sigh"] = fp_sigh_now
	vance_state = vance.apply_to_material(material as ShaderMaterial, key, delta, speech, true)
	queue_redraw()
	return true
