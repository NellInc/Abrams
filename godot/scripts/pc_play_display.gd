extends Control
## Native-pixel source composition with verified Tactical station reflow.
const TandemFrame = preload("res://scripts/pc_tandem_frame.gd")
const GunnerTrim = preload("res://scripts/pc_gunner_trim.gd")
const TacticalChrome = preload("res://scripts/pc_tactical_chrome.gd")
const TacticalHudShader = preload("res://scripts/pc_tactical_hud.gdshader")
var world_viewport := SubViewport.new()
var tandem_viewport := SubViewport.new()
var tandem_frame := TandemFrame.new()
var display := TextureRect.new()
var background := ColorRect.new()
var tactical_chrome := TacticalChrome.new()
var hud_style := "restored"
var tactical_material := ShaderMaterial.new()
var _hud_mask_bytes := ""
var _hud_mask_texture: Texture2D
var _panel_mask_texture: Texture2D
# Independent CPU snapshot paired with the uploaded mask, never authority.
var _panel_mask_image: Image
var _panel_mask_bytes := PackedByteArray()
var _panel_mask_station := 0
var _hud_mask_data := PackedByteArray()
var _wide_station := 0
var _station := 0
var _wide_panel_mask_bytes := PackedByteArray()
var _wide_mask_safe := false
var _wide_mask_station := 0
var _fallback_pair_verified := false
# Last plate overlay verdict, keyed by the exact encoded mask and plate sources.
var _source_mask_encoded := ""
var _source_mask_ui := ""
var _source_mask_plates: Dictionary = {}
var _source_mask_bytes := PackedByteArray()
var _plate_only_encoded := ""
var _plate_only_plates: Dictionary = {}
var _plate_only_bits := PackedByteArray()
var _plate_only_spans := PackedInt32Array()
var _plate_only_valid := false
var _chrome_redraw_state: Array = []
var source_dimensions := Vector2i(256,97)
var graphics_mode := "upscaled"
var msaa_samples := 4
var anisotropic_samples := 16
# Every destination samples a complete source rectangle. The very same source
# rectangles prove that a reflow discards only verified static cockpit pixels.
const TACTICAL_LAYOUTS := {
	1: {"camera":Vector4(32,13,288,110), "source":[
		Vector4(32,13,288,110),Vector4(11,139,94,174),Vector4(11,176,94,194),
		Vector4(124,136,194,197),Vector4(224,139,265,193),Vector4(269,139,310,193),Vector4(0,197,320,200),
		# The original crew-message line under the sight. Once the first message
		# draws it, it persists for the mission; without it the station stays 4:3.
		Vector4(40,110,280,120)],
		# Sight and message share the optic aperture at one vertical source scale.
		"destination":[Vector4(0.057,0.105,0.943,0.6111),Vector4(0.065,0.760,0.247,0.920),
		Vector4(0.276,0.760,0.461,0.920),Vector4(0.489,0.760,0.647,0.920),
		Vector4(0.674,0.760,0.812,0.920),Vector4(0.839,0.760,0.952,0.920),Vector4(0.055,0.937,0.945,0.945),
		Vector4(0.08469,0.6178,0.91531,0.670)]},
	2: {"camera":Vector4(0,10,320,53), "source":[
		Vector4(0,10,320,53),Vector4(15,62,161,160),Vector4(14,176,94,194),
		Vector4(102,176,163,194),Vector4(207,81,289,143),Vector4(207,143,289,187),Vector4(0,197,320,200)],
		"destination":[Vector4(0.057,0.105,0.943,0.330),Vector4(0.065,0.405,0.425,0.920),
		Vector4(0.465,0.820,0.685,0.920),Vector4(0.715,0.820,0.945,0.920),
		Vector4(0.465,0.405,0.685,0.735),Vector4(0.715,0.405,0.945,0.735),Vector4(0.055,0.937,0.945,0.945)]},
	3: {"camera":Vector4(0,0,320,117), "source":[Vector4(0,0,320,146),Vector4(0,197,320,200)],
		"destination":[Vector4(0.0,0.067,1.0,0.900),Vector4(0.055,0.937,0.945,0.945)]},
	4: {"camera":Vector4(0,0,320,136), "source":[Vector4(0,0,320,136),Vector4(60,187,258,198),Vector4(0,198,320,200)],
		"destination":[Vector4(0.033,0.067,0.967,0.842),Vector4(0.155,0.860,0.850,0.925),Vector4(0.055,0.937,0.945,0.945)]},
	5: {"camera":Vector4.ZERO, "source":[Vector4(18,37,105,100),Vector4(123,37,305,100),
		Vector4(9,107,313,184),Vector4(0,197,320,200)],
		"destination":[Vector4(0.650,0.130,0.850,0.440),Vector4(0.055,0.105,0.550,0.470),
		Vector4(0.055,0.520,0.945,0.920),Vector4(0.055,0.937,0.945,0.945)]}}
const MSAA_LEVELS := {0:Viewport.MSAA_DISABLED,2:Viewport.MSAA_2X,4:Viewport.MSAA_4X,8:Viewport.MSAA_8X}
const ANISOTROPY_LEVELS := {0:Viewport.ANISOTROPY_DISABLED,2:Viewport.ANISOTROPY_2X,4:Viewport.ANISOTROPY_4X,8:Viewport.ANISOTROPY_8X,16:Viewport.ANISOTROPY_16X}

static func fitted_rect(available: Vector2i) -> Rect2i:
	var unit := maxi(0,mini(available.x/4,available.y/3))
	var extent := Vector2i(unit*4,unit*3)
	return Rect2i((available-extent)/2,extent)

static func wide_fitted_rect(available: Vector2i) -> Rect2i:
	var unit := maxi(0,mini(available.x/16,available.y/9))
	var extent := Vector2i(unit*16,unit*9)
	return Rect2i((available-extent)/2,extent)

static func world_scale(extent: Vector2i) -> int:
	# Preserve the source clip's exact aspect. Supersample both axes sufficiently
	# for the final 4:3 display, which stretches the original rectangular pixels.
	return maxi(1,ceili(maxf(extent.x/320.0,extent.y/200.0)))

static func parse_extent(value: String) -> Vector2i:
	var parts := value.split("x")
	if parts.size()!=2 or not parts[0].is_valid_int() or not parts[1].is_valid_int(): return Vector2i.ZERO
	var extent := Vector2i(int(parts[0]),int(parts[1]))
	return extent if extent.x>=640 and extent.y>=480 and extent.x<=16384 and extent.y<=16384 else Vector2i.ZERO

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	tactical_material.shader=TacticalHudShader
	background.color = Color.BLACK
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	display.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	display.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(display)
	tactical_chrome.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(tactical_chrome)
	tandem_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	display.add_child(tandem_viewport)
	# Explicit child-first rendering keeps resized scenery and UI in one frame.
	world_viewport.own_world_3d = true
	world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	# Project MSAA affects the root window, not this separate scenery viewport.
	# UI and the original source-ownership ID viewport must never be multisampled.
	world_viewport.msaa_3d = Viewport.MSAA_4X
	world_viewport.anisotropic_filtering_level = Viewport.ANISOTROPY_16X
	tandem_viewport.add_child(world_viewport)
	tandem_viewport.add_child(tandem_frame)
	display.texture = tandem_viewport.get_texture()
	resized.connect(_resize_targets)

func _ready() -> void:
	_resize_targets()

func set_camera_dimensions(dimensions: Vector2i) -> void:
	assert(dimensions.x>0 and dimensions.y>0)
	if dimensions==source_dimensions: return
	source_dimensions = dimensions
	_resize_targets()

func set_hud_style(style: String) -> bool:
	if style not in ["restored","tactical"]: return false
	hud_style=style
	if style=="restored":
		_hud_mask_bytes=""
		_hud_mask_texture=null
		_hud_mask_data=PackedByteArray()
		_panel_mask_bytes=PackedByteArray()
		_panel_mask_station=0
		_panel_mask_texture=null
		_panel_mask_image=null
		_wide_panel_mask_bytes=PackedByteArray()
		_wide_mask_safe=false
		_wide_mask_station=0
		_source_mask_encoded=""
		_source_mask_ui=""
		_source_mask_plates.clear()
		_source_mask_bytes=PackedByteArray()
		_plate_only_encoded=""
		_plate_only_plates.clear()
		_plate_only_bits=PackedByteArray()
		_plate_only_spans=PackedInt32Array()
		_plate_only_valid=false
		_chrome_redraw_state.clear()
	_set_wide_station(0)
	_update_hud_material()
	return true

func set_hud_frame(presentation: Dictionary, program: Dictionary, verified_panel_mask: Image=null, verified_map: bool=false, _verified_gunner: bool=false) -> void:
	# Program identity, paired binary UI mask and the compositor's verified
	# plate mask gate this treatment. Malformed provenance restores source.
	var is_sim: bool = program.get("name")=="SIM"
	_fallback_pair_verified=is_sim and tandem_frame._cached_program.get("name")=="SIM" and tandem_frame.world_enabled and tandem_frame._cached_presentation==presentation
	var source_panel_bytes: PackedByteArray = _source_cockpit_mask_bytes(presentation) if is_sim else PackedByteArray()
	if not is_sim or source_panel_bytes.is_empty():
		verified_panel_mask=null
	elif verified_panel_mask==null:
		verified_panel_mask=Image.create_from_data(320,200,false,Image.FORMAT_L8,source_panel_bytes)
	elif verified_panel_mask.is_empty() or verified_panel_mask.get_size()!=Vector2i(320,200) or verified_panel_mask.get_format()!=Image.FORMAT_L8 or verified_panel_mask.has_mipmaps() or verified_panel_mask.get_data()!=source_panel_bytes:
		verified_panel_mask=null
	if verified_panel_mask==null:
		_panel_mask_bytes=PackedByteArray()
		_panel_mask_station=0
		_panel_mask_texture=null
		_panel_mask_image=null
	else:
		var panel_bytes: PackedByteArray = source_panel_bytes
		if panel_bytes!=_panel_mask_bytes or _panel_mask_texture==null:
			if _panel_mask_texture is ImageTexture and DisplayServer.get_name()!="headless" and Vector2i(_panel_mask_texture.get_size())==verified_panel_mask.get_size() and (_panel_mask_texture as ImageTexture).get_format()==verified_panel_mask.get_format():
				(_panel_mask_texture as ImageTexture).update(verified_panel_mask)
			else:
				_panel_mask_texture=ImageTexture.create_from_image(verified_panel_mask)
			_panel_mask_image=verified_panel_mask.duplicate()
			_panel_mask_bytes=panel_bytes
			_panel_mask_station=_detect_station(panel_bytes)
	if _fallback_pair_verified:
		_fallback_pair_verified = not source_panel_bytes.is_empty() and source_panel_bytes == _panel_mask_bytes
	_station=_source_station() if is_sim else 0
	tactical_chrome.station=_station
	var bounds:=Vector4.ZERO
	var drawing=presentation.get("draw_pass")
	if drawing is Dictionary and drawing.get("camera") is Dictionary:
		var clip=drawing.camera.get("clip")
		if clip is Array and clip.size()==4 and clip.all(func(value):
			return (value is int or value is float) and is_finite(float(value)) and float(value)==floorf(float(value))):
			if clip[0]>=0 and clip[1]>=0 and clip[2]<320 and clip[3]<200 and clip[0]<=clip[2] and clip[1]<=clip[3]:
				bounds=Vector4(clip[0],clip[1],clip[2]+1,clip[3]+1)
	tactical_material.set_shader_parameter("camera_bounds",bounds)
	tactical_material.set_shader_parameter("camera_verified",bounds!=Vector4.ZERO and _station!=5)
	tactical_material.set_shader_parameter("map_verified",verified_map and program.get("name")=="SIM")
	if program.get("name")!="SIM":
		_hud_mask_bytes=""
		_hud_mask_texture=null
		_hud_mask_data=PackedByteArray()
		_set_wide_station(0)
		_update_hud_material()
		return
	var overlay= presentation.get("ui_overlay")
	if not overlay is Dictionary or overlay.get("width")!=320 or overlay.get("height")!=200 or not overlay.get("mask_png") is String:
		_hud_mask_bytes=""
		_hud_mask_texture=null
		_hud_mask_data=PackedByteArray()
		_set_wide_station(0)
		_update_hud_material()
		return
	var encoded: String=overlay.mask_png
	if encoded==_hud_mask_bytes and _hud_mask_texture!=null:
		_set_wide_station(_safe_wide_station(bounds,verified_panel_mask))
		_update_hud_material()
		return
	_hud_mask_bytes=""
	_hud_mask_texture=null
	_hud_mask_data=PackedByteArray()
	# Reuse tandem_frame's already-decoded UI mask when present for this exact base64 string.
	var cached_ui: Dictionary = tandem_frame._mask_cache.get("ui", {})
	if cached_ui.get("encoded") == encoded and cached_ui.get("bytes") != null and cached_ui.get("format") == Image.FORMAT_L8:
		var bits: PackedByteArray = cached_ui.bytes
		var is_binary: bool = cached_ui.get("binary", bits.count(0) + bits.count(255) == bits.size())
		if is_binary:
			_hud_mask_texture = tandem_frame._mask_texture("ui")
			_hud_mask_bytes = encoded
			_hud_mask_data = bits.duplicate()
	else:
		var mask:=Image.new()
		if mask.load_png_from_buffer(Marshalls.base64_to_raw(encoded))==OK and mask.get_size()==Vector2i(320,200) and mask.get_format()==Image.FORMAT_L8:
			var bits:=mask.get_data()
			if bits.count(0)+bits.count(255)==bits.size():
				_hud_mask_texture=ImageTexture.create_from_image(mask)
				_hud_mask_bytes=encoded
				_hud_mask_data=bits
	_set_wide_station(_safe_wide_station(bounds,verified_panel_mask))
	_update_hud_material()

func _source_cockpit_mask_bytes(presentation: Dictionary) -> PackedByteArray:
	# PC-only imports use the same verified original plate identity as donor
	# imports. No optional ROM is required for any Tactical station layout.
	var overlay=presentation.get("plate_overlay")
	if not overlay is Dictionary or overlay.get("width")!=320 or overlay.get("height")!=200: return PackedByteArray()
	if not overlay.get("plates") is Dictionary or not overlay.get("mask_png") is String: return PackedByteArray()
	# The verdict depends only on the exact encoded mask and its plate sources.
	var encoded: String = overlay.mask_png
	var plates: Dictionary = overlay.plates
	var ui_overlay = presentation.get("ui_overlay")
	var ui_encoded: String = str(ui_overlay.get("mask_png","")) if ui_overlay is Dictionary else ""
	if encoded == _source_mask_encoded and ui_encoded == _source_mask_ui and plates == _source_mask_plates:
		return _source_mask_bytes
	_source_mask_encoded = encoded
	_source_mask_ui = ui_encoded
	_source_mask_plates = plates.duplicate(true)
	_source_mask_bytes = PackedByteArray()
	if encoded != _plate_only_encoded or plates != _plate_only_plates:
		_plate_only_encoded = encoded
		_plate_only_plates = _source_mask_plates
		_plate_only_bits = PackedByteArray()
		_plate_only_spans = PackedInt32Array()
		_plate_only_valid = false
		var cached_plate: Dictionary = tandem_frame._mask_cache.get("plate", {})
		var bits: PackedByteArray
		if cached_plate.get("encoded") == encoded and cached_plate.get("bytes") != null and cached_plate.get("format") == Image.FORMAT_L8:
			bits = cached_plate.bytes
		else:
			var mask:=Image.new()
			if mask.load_png_from_buffer(Marshalls.base64_to_raw(encoded))!=OK or mask.get_size()!=Vector2i(320,200) or mask.get_format()!=Image.FORMAT_L8: return PackedByteArray()
			bits=mask.get_data()
		var zeros := bits.count(0)
		var recognised := zeros
		for id in TandemFrame.COCKPIT_SOURCES:
			var count:=bits.count(id)
			if count==0: continue
			var plate=plates.get(str(id))
			var expected:Array=TandemFrame.COCKPIT_SOURCES[id]
			if not plate is Dictionary or plate.get("source")!=expected[0] or plate.get("source_sha256")!=expected[1]: return PackedByteArray()
			recognised+=count
		if recognised!=64000 or zeros==64000: return PackedByteArray()
		_plate_only_bits = bits.duplicate()
		_plate_only_spans = TandemFrame.CommanderTrim.extract_plate_spans(_plate_only_bits)
		_plate_only_valid = true
	if not _plate_only_valid: return PackedByteArray()
	# As in the compositor, a plate tag counts only on a pixel the paired
	# original UI mask owns; any tag outside it rejects the whole mask.
	var cached_ui: Dictionary = tandem_frame._mask_cache.get("ui", {})
	var ui_bits: PackedByteArray
	if not ui_encoded.is_empty() and cached_ui.get("encoded") == ui_encoded and cached_ui.get("bytes") != null and cached_ui.get("format") == Image.FORMAT_L8:
		ui_bits = cached_ui.bytes
	else:
		var ui_mask := Image.new()
		if ui_encoded.is_empty() or ui_mask.load_png_from_buffer(Marshalls.base64_to_raw(ui_encoded)) != OK or ui_mask.get_size() != Vector2i(320,200) or ui_mask.get_format() != Image.FORMAT_L8: return PackedByteArray()
		ui_bits = ui_mask.get_data()
	if not TandemFrame.CommanderTrim.spans_owned_by_ui(_plate_only_spans, ui_bits): return PackedByteArray()
	_source_mask_bytes = _plate_only_bits
	return _source_mask_bytes

func _source_cockpit_mask(presentation: Dictionary) -> Image:
	var bits := _source_cockpit_mask_bytes(presentation)
	return Image.create_from_data(320,200,false,Image.FORMAT_L8,bits) if not bits.is_empty() else null

static func _detect_station(panel_bytes: PackedByteArray) -> int:
	if panel_bytes.size()!=64000: return 0
	# STATUS can cover a surviving Commander plate during its original dissolve.
	if panel_bytes.count(5)>0: return 5
	for id in range(1,5):
		if panel_bytes.count(id)>0: return id
	return 0

func _source_station() -> int:
	if _panel_mask_bytes.size()!=64000: return 0
	if _panel_mask_station==0:
		_panel_mask_station=_detect_station(_panel_mask_bytes)
	return _panel_mask_station

func _safe_wide_station(bounds: Vector4, panel_mask: Image) -> int:
	if not TACTICAL_LAYOUTS.has(_station) or not _tactical_graphics(): return 0
	var layout:Dictionary=TACTICAL_LAYOUTS[_station]
	if _station!=5 and bounds!=layout.camera: return 0
	if _hud_mask_data.size()!=64000 or _panel_mask_bytes.size()!=64000 or panel_mask==null: return 0
	if _panel_mask_bytes==_wide_panel_mask_bytes and _wide_mask_station==_station:
		return _station if _wide_mask_safe else 0
	_wide_panel_mask_bytes=_panel_mask_bytes.duplicate()
	_wide_mask_station=_station
	var covered:Image=panel_mask.duplicate()
	for region:Vector4 in layout.source:
		covered.fill_rect(Rect2i(int(region.x),int(region.y),int(region.z-region.x),int(region.w-region.y)),Color8(_station,_station,_station))
	var bits:=covered.get_data()
	var count:=bits.count(_station)
	if _station==5: count+=bits.count(2)
	_wide_mask_safe=count==64000
	return _station if _wide_mask_safe else 0

func _set_wide_station(station: int) -> void:
	if _wide_station==station: return
	_wide_station=station
	tactical_material.set_shader_parameter("wide_station",station)
	if station!=0:
		var layout:Dictionary=TACTICAL_LAYOUTS[station]
		var sources:=PackedVector4Array(layout.source)
		var destinations:=PackedVector4Array(layout.destination)
		tactical_material.set_shader_parameter("layout_count",sources.size())
		sources.resize(8);destinations.resize(8)
		tactical_material.set_shader_parameter("source_regions",sources)
		tactical_material.set_shader_parameter("destination_regions",destinations)
	tactical_chrome.wide_station=station
	tactical_chrome.queue_redraw()
	_resize_targets()

static func source_gunner_corners(source: Image, ui: PackedByteArray, tags: PackedByteArray) -> bool:
	# The same finite source shape as the existing optical trim. An unknown
	# write at any corner rejects the entire finish, including that new ink.
	if source==null or source.get_size()!=Vector2i(320,200) or ui.size()!=64000 or tags.size()!=64000: return false
	var grey_rgba := Color8(85,85,85).to_rgba32()
	for p in GunnerTrim.corner_pixels():
		var index: int=p.y*320+p.x
		if ui[index]!=255 or tags[index]!=0 or source.get_pixelv(p).to_rgba32()!=grey_rgba: return false
	return true

func _update_hud_material() -> void:
	tactical_material.set_shader_parameter("source_gunner_corners",_wide_station==1 and _fallback_pair_verified and not tandem_frame.genesis_art_enabled and source_gunner_corners(tandem_frame._cached_source,_hud_mask_data,_panel_mask_bytes))
	var cupola_deck_authored: bool = (tandem_frame._upscaled_material.get_shader_parameter("tactical_interior") == true or tandem_frame.genesis_art_enabled) and 3 in tandem_frame.cockpit_art_ids and tandem_frame._upscaled_material.get_shader_parameter("cupola_art") != null
	tactical_material.set_shader_parameter("cupola_deck_authored",cupola_deck_authored)
	tactical_material.set_shader_parameter("hud_mask",_hud_mask_texture)
	tactical_material.set_shader_parameter("panel_mask",_panel_mask_texture)
	tactical_material.set_shader_parameter("panels_verified",_panel_mask_texture!=null)
	# EGA, upscaled EGA and Genesis are original-pixel modes: no HUD restyle,
	# plate replacement or 16:9 reflow may alter their framebuffer.
	background.color=Color("101a13") if hud_style=="tactical" and _tactical_graphics() else Color.BLACK
	display.material=tactical_material if hud_style=="tactical" and _hud_mask_texture!=null and _tactical_graphics() else null
	if display.material==null: _set_wide_station(0)
	# Wide 16:9 Tactical reflow downscales the 4:3 tandem viewport into destination
	# apertures; linear filtering keeps 4x MSAA edges and thin typography crisp,
	# while 4:3, Restored, EGA and Genesis retain exact nearest-neighbour pixels.
	display.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR if _wide_station!=0 and _tactical_graphics() else CanvasItem.TEXTURE_FILTER_NEAREST
	tactical_chrome.fallback_tactical=hud_style=="tactical" and display.material!=null and _wide_station==0
	var station: int=_wide_station
	var layout: Dictionary=TACTICAL_LAYOUTS.get(station,{})
	if station==0 and tactical_chrome.fallback_tactical and _fallback_pair_verified and TACTICAL_LAYOUTS.has(_station):
		station=_station
		layout=original_tactical_layout(station)
	if station!=0 and display.material!=null and _panel_mask_texture!=null:
		tactical_chrome.instruments.set_frame(tandem_frame,station,layout,(_panel_mask_image if _panel_mask_image!=null else _panel_mask_texture.get_image()),_hud_mask_data)
	else:
		tactical_chrome.instruments.clear()
	var map_covered:=false
	if station==2 and display.material!=null:
		map_covered=tactical_chrome.map_art.set_frame(tandem_frame,layout,_hud_mask_data)
	else:
		tactical_chrome.map_art.clear()
	# The opaque Tactical map picture covers the restored map layer beneath it.
	# Skip that layer's per-cell redraw only while covered; a failed proof, a
	# non-map station or leaving Tactical restores it at once. Hidden before the
	# deferred redraw runs, the covered layer issues no draw calls this frame.
	tandem_frame.dynamic_map_art.visible=not map_covered and _tactical_graphics() and not tandem_frame.dynamic_map_art.packet.is_empty()
	var chrome_state := [tactical_chrome.wide_station, tactical_chrome.station, tactical_chrome.fallback_tactical,
		tactical_chrome.frame_rect, tactical_chrome.instruments.panels, not tactical_chrome.map_art.packet.is_empty(),
		tactical_chrome.map_art.map_box]
	if chrome_state != _chrome_redraw_state:
		_chrome_redraw_state = chrome_state.duplicate(true)
		tactical_chrome.queue_redraw()
	if tandem_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _tactical_graphics() -> bool:
	return tandem_frame.graphics_mode in ["upscaled","modern","tactical"]

static var _original_tactical_layouts: Dictionary = {}

static func original_tactical_layout(station: int) -> Dictionary:
	# Destinations are the same exclusive source endpoints. This never grants
	# permission to reflow, crop or discard any part of the original frame.
	if _original_tactical_layouts.has(station):
		return _original_tactical_layouts[station]
	var layout: Dictionary=TACTICAL_LAYOUTS[station].duplicate(true)
	var destinations: Array=[]
	for region: Vector4 in layout.source: destinations.append(region/Vector4(320,200,320,200))
	layout.destination=destinations
	layout.in_place=true
	_original_tactical_layouts[station]=layout
	return layout

func set_graphics_quality(mode: String, samples: int, anisotropy: int) -> bool:
	if mode not in ["ega","ega_upscaled","genesis","upscaled","modern","tactical"] or not MSAA_LEVELS.has(samples) or not ANISOTROPY_LEVELS.has(anisotropy): return false
	graphics_mode=mode
	msaa_samples=samples
	anisotropic_samples=anisotropy
	var active_msaa: int=MSAA_LEVELS[samples] if mode in ["upscaled","modern","tactical"] else Viewport.MSAA_DISABLED
	if world_viewport.msaa_3d==active_msaa and world_viewport.anisotropic_filtering_level==ANISOTROPY_LEVELS[anisotropy]: return true
	world_viewport.msaa_3d=active_msaa
	world_viewport.anisotropic_filtering_level=ANISOTROPY_LEVELS[anisotropy]
	# Redraw retained GPU targets immediately, including a stationary paired pass.
	# No guest frame, mesh rebuild, camera change or source input is needed.
	if world_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	if tandem_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	return true

func _active_world_scale(rect_size: Vector2i) -> int:
	if _wide_station == 0:
		return world_scale(rect_size)
	# Wide 16:9 Tactical fits inside rect_size; sizing the 3D world from the
	# displayed 16:9 rect (capped at 8x on 4K/Retina) preserves full aperture
	# sharpness while avoiding redundant 13x-15x MSAA fill cost.
	return mini(world_scale(rect_size), 8)

func _resize_targets() -> void:
	var rect := wide_fitted_rect(Vector2i(size)) if _wide_station!=0 else fitted_rect(Vector2i(size))
	if rect.size.x<4 or rect.size.y<3: return
	display.position = rect.position
	display.size = rect.size
	tactical_chrome.position=rect.position if _wide_station!=0 else Vector2.ZERO
	tactical_chrome.size=rect.size if _wide_station!=0 else size
	tactical_chrome.frame_rect=Rect2i(Vector2i.ZERO,rect.size) if _wide_station!=0 else rect
	for content: Control in [tactical_chrome.instruments,tactical_chrome.map_art]:
		content.set_anchors_and_offsets_preset(Control.PRESET_TOP_LEFT)
		content.position=Vector2.ZERO if _wide_station!=0 else Vector2(rect.position)
		content.size=rect.size
	tactical_chrome.queue_redraw()
	# Wide mode only changes presentation. Keep the source composition at its
	# former width and 4:3 pixel aspect; never widen the camera or ownership pass.
	var source_extent:=Vector2i(rect.size.x,rect.size.x*3/4) if _wide_station!=0 else rect.size
	tandem_viewport.size = source_extent
	tandem_frame.size = source_extent
	world_viewport.size = source_dimensions*_active_world_scale(rect.size)
	# A retained source-paired scene must still refresh after a native resize.
	if world_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	if tandem_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
		tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func description() -> Dictionary:
	var rect := wide_fitted_rect(Vector2i(size)) if _wide_station!=0 else fitted_rect(Vector2i(size))
	return {"mode":"play", "window_pixels":[int(size.x),int(size.y)],
		"game_rect":[rect.position.x,rect.position.y,rect.size.x,rect.size.y],
		"tandem_pixels":[tandem_viewport.size.x,tandem_viewport.size.y],
		"world_pixels":[world_viewport.size.x,world_viewport.size.y],
		"source_clip_pixels":[source_dimensions.x,source_dimensions.y],
		"msaa_samples":msaa_samples if graphics_mode in ["upscaled","modern","tactical"] else 0,
		"anisotropic_samples":anisotropic_samples,
		"world_scale":_active_world_scale(rect.size), "display_aspect":"16:9" if _wide_station!=0 else "4:3", "tactical_station":_wide_station}
