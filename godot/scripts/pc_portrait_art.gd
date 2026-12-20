extends Control
## Genesis faces inside fully matched original PC portrait pixels.
## SIM draws the face at (37,59) before drawing its caption. Match the current
## portrait itself so a later text observation cannot delay the replacement.
## Every opaque source pixel and UI bit must still independently match.
const SOURCE_AT = Vector2i(37,59) # SIM.EXE:3ee1..3f03, gunner-view crew popup.
const CATALOG_SHA = "ed932398c3897f2727159457290e76e70c28d424ecb58f57998982b2dd626e5b"
const SOURCE_SHA = "e769b71bee8a40023e6ffdb3ac0fd5db0a7485148c1d2eb3fd4fe3b1da6ffa42"
const PortraitArtShader = preload("res://scripts/pc_portrait_art.gdshader")
const VanceEngine = preload("res://scripts/pc_vance_engine.gd")
const ART = [
	["commander","commander-v1.png","60ccf539216a4cdc1d5ba139e08efb404498b187b02b1b5e39036534086f0284"],
	["gunner","gunner-v2.png","1cdb961c6547efe6f9dae91652bb562f00622826655a8690d92045aca1b41ce6"],
	["driver","driver-v2.png","af63c57a15b0c26a55f3a133cb3b8447379492d09f05f86fbe6f3365077b670e"],
	["loader","loader-v1.png","998192a509c1ef335dc30dbf7eb49b631d74c14c7d3033e91471dfa03fe87ce9"],
]
var templates: Array[Dictionary] = []
var active: Dictionary = {}
const PORTRAIT_BOX := Rect2i(37,59,49,48)
var _last_box_rgb := PackedByteArray()
var _last_box_ui := PackedByteArray()
var _last_template_textures: Array = []
var _last_active: Dictionary = {}
var _last_mask: Texture2D
var vance = VanceEngine.new()
var motion_enabled := false
var vance_state: Dictionary = {}
var _caption_actor := ""
var _caption_text := ""
var _caption_clock := 0.0
var _caption_duration := 0.0
var _caption_seq := 0
var _held_actor := ""
var _held_emotion := ""
var _held_expr_slot := ""
var _held_timer := 0.0
var _popup_fresh := true
var _voiced_this_popup := false

func _init() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# The 1254px faces fill a 49x48 source cell, several times minified at
	# usual window sizes; mipmaps give a filtered downscale instead of aliasing.
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	var shader_material := ShaderMaterial.new()
	shader_material.shader = PortraitArtShader
	material = shader_material

func clear() -> void:
	if not active.is_empty():
		var prev_key := "crew:" + str(active.get("name", ""))
		vance.reset_state(prev_key)
	active.clear()
	vance_state.clear()
	_held_actor = ""
	_held_emotion = ""
	_held_expr_slot = ""
	_held_timer = 0.0
	_popup_fresh = true
	_voiced_this_popup = false
	if material is ShaderMaterial:
		material.set_shader_parameter("vance_enabled", false)
		material.set_shader_parameter("u_v_expr_mix", 0.0)
	queue_redraw()

func reset_motion() -> void:
	vance.reset_state()
	vance_state.clear()
	_caption_actor = ""
	_caption_text = ""
	_caption_clock = 0.0
	_caption_duration = 0.0
	_held_actor = ""
	_held_emotion = ""
	_held_expr_slot = ""
	_held_timer = 0.0
	_voiced_this_popup = false
	if material is ShaderMaterial:
		material.set_shader_parameter("vance_enabled", false)
		material.set_shader_parameter("u_v_expr_mix", 0.0)
	queue_redraw()

func load_sources(root_path: String) -> bool:
	clear()
	templates.clear()
	_last_box_rgb.clear();_last_box_ui.clear();_last_template_textures.clear();_last_active.clear();_last_mask=null
	var source := root_path.path_join("GAME/FACES.BMP")
	var catalogue := root_path.path_join("local-art/pc-portraits-v1/faces.json")
	if not FileAccess.file_exists(source) or FileAccess.get_sha256(source)!=SOURCE_SHA: return false
	if not FileAccess.file_exists(catalogue) or FileAccess.get_sha256(catalogue)!=CATALOG_SHA: return false
	var data: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(catalogue))
	var pending: Array[Dictionary] = []
	for id in 4:
		var definition: Array = ART[id]
		var path := root_path.path_join("local-art/genesis/remastered/crew-v1/"+definition[1])
		if not FileAccess.file_exists(path) or FileAccess.get_sha256(path)!=definition[2]: return false
		var art := Image.load_from_file(path)
		if art==null or art.get_size()!=Vector2i(1254,1254): return false
		art.generate_mipmaps()
		var original: Dictionary = data.images[id]
		var pixels: Array = original.pixels
		var points: Array[Dictionary] = []
		var right := 0
		for i in pixels.size():
			if int(pixels[i])==0: continue # Proven original preservation mask.
			var p := Vector2i(i%int(original.width),i/int(original.width))
			var rgb: Array = data.palette_rgb[int(pixels[i])]
			points.append({"at":p,"rgb":Color8(rgb[0],rgb[1],rgb[2]).to_rgba32()})
			right = maxi(right,p.x+1)
		var coverage := Image.create_empty(right,int(original.height),false,Image.FORMAT_L8)
		coverage.fill(Color.BLACK)
		for p in points: coverage.set_pixelv(p.at,Color.WHITE)
		pending.append({"id":id,"name":definition[0],"size":coverage.get_size(),"points":points,
			"mask":ImageTexture.create_from_image(coverage),"texture":ImageTexture.create_from_image(art)})
	templates = pending
	vance.load_sources(root_path, ["crew:commander", "crew:gunner", "crew:driver", "crew:loader"], true)
	return true

func matches(source: Image, ui: Image, item: Dictionary, at: Vector2i) -> bool:
	var box := Rect2i(at,item.size)
	if not Rect2i(0,0,320,200).encloses(box): return false
	var l8_ui := ui.get_format() == Image.FORMAT_L8 and ui.get_size() == Vector2i(320,200)
	var ui_bytes := ui.get_data() if l8_ui else PackedByteArray()
	for point in item.points:
		var p: Vector2i = at+point.at
		if (ui_bytes[p.y*320+p.x] != 255 if l8_ui else ui.get_pixelv(p).r!=1.0) or source.get_pixelv(p).to_rgba32()!=point.rgb: return false
	return true

func set_frame(source: Image, ui: Image, _presentation: Dictionary) -> void:
	var prev_id := int(active.get("id", -1))
	var keep_vance: bool = motion_enabled and vance.loaded and material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled"))
	active.clear()
	if templates.size()!=4 or source==null or ui==null:
		clear(); return
	if source.get_size()!=Vector2i(320,200) or ui.get_size()!=Vector2i(320,200) or ui.get_format()!=Image.FORMAT_L8:
		clear(); return
	var ui_crop := ui.get_region(PORTRAIT_BOX).get_data()
	# Fast path: when no UI pixels exist in the portrait slot at all, no portrait can match.
	if ui_crop.count(255)==0:
		_last_box_ui = ui_crop
		_last_box_rgb.clear()
		_last_active.clear()
		_last_mask = null
		clear()
		return
	var template_textures := [templates[0].get("texture"),templates[1].get("texture"),templates[2].get("texture"),templates[3].get("texture")]
	var rgb_crop := source.get_region(PORTRAIT_BOX).get_data() if source.get_format()==Image.FORMAT_RGB8 else PackedByteArray()
	if not rgb_crop.is_empty() and rgb_crop==_last_box_rgb and ui_crop==_last_box_ui and template_textures==_last_template_textures:
		if not _last_active.is_empty():
			active = _last_active.duplicate()
			material.set_shader_parameter("portrait_tex", active.texture)
			material.set_shader_parameter("original_coverage",_last_mask)
			if not keep_vance or int(active.id) != prev_id:
				material.set_shader_parameter("vance_enabled", false)
			queue_redraw()
		else:
			clear()
		return
	var found_mask: Texture2D = null
	for item in templates:
		# All four identities are tested at the sole source-defined anchor. No
		# queued speaker, text hint, previous frame or timeout can grant visibility.
		if not matches(source,ui,item,SOURCE_AT): continue
		if not active.is_empty():
			_last_box_rgb.clear();_last_active.clear();_last_mask=null
			clear() # Ambiguous source identities retain original art.
			return
		active = {"id":item.id,"name":item.name,"at":SOURCE_AT,"size":item.size,
			"opaque_pixels":item.points.size(),"texture":item.texture}
		found_mask = item.mask
		material.set_shader_parameter("portrait_tex",item.texture)
		material.set_shader_parameter("original_coverage",item.mask)
	if active.is_empty() or not keep_vance or int(active.id) != prev_id:
		if int(active.get("id", -1)) != prev_id:
			_popup_fresh = true
			if not active.is_empty():
				vance.reset_state("crew:" + str(active.get("name", "")))
		if material is ShaderMaterial:
			material.set_shader_parameter("vance_enabled", false)
		if active.is_empty():
			vance_state.clear()
	if not rgb_crop.is_empty():
		_last_box_rgb = rgb_crop
		_last_box_ui = ui_crop
		_last_template_textures = template_textures
		_last_active = active.duplicate()
		_last_mask = found_mask
	queue_redraw()

func _voice_matches_actor(voice_state: Dictionary, actor_id: int, cue_info: Dictionary) -> bool:
	if not bool(voice_state.get("playing", false)): return false
	var speaker_val = voice_state.get("speaker", -1)
	if speaker_val is int or speaker_val is float:
		var sp := int(speaker_val)
		if sp == -2: return false # HQ radio transmission, not a tank crew member
		if sp >= 0: return sp == actor_id
	var info_speaker = cue_info.get("speaker", null)
	if info_speaker is int or info_speaker is float:
		return int(info_speaker) == actor_id
	var cue := str(voice_state.get("cue", ""))
	if cue == "loaded": return actor_id == 3
	if cue == "on_the_way": return actor_id == 1
	if cue == "smoke": return actor_id == 0
	return false

func advance(delta: float, voice_state: Dictionary = {}, caption_text: String = "", tank_motion: Dictionary = {}) -> bool:
	if active.is_empty() or not motion_enabled or not vance.loaded:
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			vance_state.clear()
			queue_redraw()
			return true
		return false
	var actor_name := str(active.get("name", ""))
	var actor_id := int(active.get("id", -1))
	var key := "crew:" + actor_name
	if not vance.has_portrait(key):
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			vance_state.clear()
			queue_redraw()
			return true
		return false

	var base_emotion := str(vance.catalog[key].get("base_emotion", "firm"))
	var cue := str(voice_state.get("cue", ""))
	var info := vance.cue_info(cue)
	var speech: Dictionary = {}
	var step_dt := clampf(delta, 0.0, 0.05)
	if _held_actor != key:
		_held_actor = key
		_held_emotion = ""
		_held_expr_slot = ""
		_held_timer = 0.0
		_popup_fresh = true
		_voiced_this_popup = false
	elif _held_timer > 0.0:
		_held_timer = maxf(0.0, _held_timer - step_dt)

	if _voice_matches_actor(voice_state, actor_id, info):
		_voiced_this_popup = true
		var spoken_text := str(info.get("text", voice_state.get("text", caption_text)))
		var emo := str(info.get("emotion", ""))
		if emo.is_empty():
			emo = VanceEngine.classify_text_emotion(spoken_text, base_emotion)
		var slot := str(info.get("expr_slot", ""))
		if slot.is_empty():
			slot = VanceEngine.emotion_to_expr_slot(emo, actor_name)
		_held_emotion = emo
		_held_expr_slot = slot
		_held_timer = 2.6
		var dur := maxf(float(info.get("duration", 0.0)), float(voice_state.get("duration", 0.0)))
		if dur <= 0.05 and not spoken_text.is_empty():
			dur = VanceEngine.estimate_text_duration(spoken_text)
		speech = {
			"active": true,
			"line_id": "cue:" + cue,
			"text": spoken_text,
			"duration": dur,
			"position": float(voice_state.get("position", 0.0)),
			"cues": info.get("cues", []),
			"words": info.get("words", []),
			"energy": info.get("energy", []),
			"sib": info.get("sib", []),
			"tilt": info.get("tilt", []),
			"pitch": info.get("pitch", []),
			"combat_impulse": voice_state.get("combat_impulse", {}),
			"tank_motion": tank_motion,
			"emotion": emo,
			"expr_slot": slot,
			"edge_lock": true,
			"snap_emotion": _popup_fresh,
		}
		_popup_fresh = false
	else:
		var clean_cap := caption_text.strip_edges()
		var other_voice_playing := bool(voice_state.get("playing", false))
		if clean_cap != _caption_text or key != _caption_actor:
			_caption_text = clean_cap
			_caption_actor = key
			_caption_clock = 0.0
			_caption_duration = VanceEngine.estimate_text_duration(clean_cap)
			_caption_seq += 1
			if not clean_cap.is_empty():
				_voiced_this_popup = false
		elif not clean_cap.is_empty():
			_caption_clock += step_dt
		if not clean_cap.is_empty():
			var emo := VanceEngine.classify_text_emotion(clean_cap, base_emotion)
			var slot := VanceEngine.emotion_to_expr_slot(emo, actor_name)
			_held_emotion = emo
			_held_expr_slot = slot
			_held_timer = 2.2
			if (not _voiced_this_popup) and (not other_voice_playing) and _caption_clock < _caption_duration:
				speech = {
					"active": true,
					"line_id": "cap:%s:%d" % [key, _caption_seq],
					"text": clean_cap,
					"duration": _caption_duration,
					"position": _caption_clock,
					"cues": [],
					"combat_impulse": voice_state.get("combat_impulse", {}),
					"tank_motion": tank_motion,
					"emotion": emo,
					"expr_slot": slot,
					"edge_lock": true,
					"snap_emotion": _popup_fresh,
				}
			else:
				speech = {"active": false, "combat_impulse": voice_state.get("combat_impulse", {}), "tank_motion": tank_motion, "emotion": emo, "expr_slot": slot, "edge_lock": true, "snap_emotion": _popup_fresh}
			_popup_fresh = false
		elif not _held_emotion.is_empty():
			# Keep the speaker's last spoken emotion latched until this popup closes (prevents mid-popup reversion snaps!)
			speech = {"active": false, "combat_impulse": voice_state.get("combat_impulse", {}), "tank_motion": tank_motion, "emotion": _held_emotion, "expr_slot": _held_expr_slot, "edge_lock": true, "snap_emotion": false}
		else:
			# Even when waiting 1 frame for a crew popup's caption/voice, NEVER show Gunner smiling!
			var idle_slot := VanceEngine.emotion_to_expr_slot(base_emotion, actor_name)
			speech = {"active": false, "combat_impulse": voice_state.get("combat_impulse", {}), "tank_motion": tank_motion, "emotion": base_emotion, "expr_slot": idle_slot, "edge_lock": true, "snap_emotion": _popup_fresh}
			_popup_fresh = false

	vance_state = vance.apply_to_material(material as ShaderMaterial, key, delta, speech, true)
	queue_redraw()
	return true

func _draw() -> void:
	if active.is_empty(): return
	draw_set_transform(Vector2.ZERO,0,size/Vector2(320,200))
	draw_texture_rect(active.texture,Rect2(Vector2(active.at),Vector2(active.size)),false)
