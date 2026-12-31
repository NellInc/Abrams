extends Control
## Genesis faces inside fully matched original PC portrait pixels.
## SIM draws the face at (37,59) before drawing its caption. Match the current
## portrait itself so a later text observation cannot delay the replacement.
## Every opaque source pixel and UI bit must still independently match.
const SOURCE_AT = Vector2i(37,59) # SIM.EXE:3ee1..3f03, gunner-view crew popup.
const CATALOG_SHA = "ed932398c3897f2727159457290e76e70c28d424ecb58f57998982b2dd626e5b"
const SOURCE_SHA = "e769b71bee8a40023e6ffdb3ac0fd5db0a7485148c1d2eb3fd4fe3b1da6ffa42"
const PortraitArtShader = preload("res://scripts/pc_portrait_art.gdshader")
const CrownShader = preload("res://scripts/pc_portrait_crown.gdshader")
const VanceEngine = preload("res://scripts/pc_vance_engine.gd")
## What the crew are drawn with, those needed first or most often first. Any other set loads when it is called for.
const READY = ["crew:commander","crew:loader","crew:loader|alarmed","crew:commander|proud","crew:commander|alarmed","crew:commander|stern","crew:commander|",
	"crew:gunner","crew:gunner|stern","crew:driver","crew:driver|","crew:loader|","crew:driver|alarmed","crew:gunner|alarmed"]
const ART = [
	["commander","commander-v1.png","60ccf539216a4cdc1d5ba139e08efb404498b187b02b1b5e39036534086f0284"],
	["gunner","gunner-v2.png","1cdb961c6547efe6f9dae91652bb562f00622826655a8690d92045aca1b41ce6"],
	["driver","driver-v2.png","af63c57a15b0c26a55f3a133cb3b8447379492d09f05f86fbe6f3365077b670e"],
	["loader","loader-v1.png","998192a509c1ef335dc30dbf7eb49b631d74c14c7d3033e91471dfa03fe87ce9"],
]
var templates: Array[Dictionary] = []
var modern_textures: Dictionary = {}
var modern_art_enabled := false
var active: Dictionary = {}
const PORTRAIT_BOX := Rect2i(37,59,49,48)
var _last_box_rgb := PackedByteArray()
var _last_box_ui := PackedByteArray()
var _last_template_textures: Array = []
var _last_active: Dictionary = {}
var _last_mask: Texture2D
var default_vance = VanceEngine.new()
var modern_vance = VanceEngine.new()
var vance = default_vance
var motion_enabled := false
var vance_state: Dictionary = {}
var crown := Control.new()   # the top of his helmet, above the picture's edge
var _caption_actor := ""
var _caption_text := ""
var _caption_clock := 0.0
var _caption_duration := 0.0
var _caption_seq := 0
var _held_actor := ""
var _held_emotion := ""
var _held_expr_slot := ""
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
	crown.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crown.material = ShaderMaterial.new()
	crown.material.shader = CrownShader
	crown.draw.connect(_draw_crown)
	crown.hide()
	add_child(crown)
	resized.connect(crown.queue_redraw)

func clear() -> void:
	if not active.is_empty():
		var prev_key := "crew:" + str(active.get("name", ""))
		vance.reset_state(prev_key)
	active.clear()
	_bare()
	vance_state = {}
	_held_actor = ""
	_held_emotion = ""
	_held_expr_slot = ""
	_popup_fresh = true
	_voiced_this_popup = false
	if material is ShaderMaterial:
		material.set_shader_parameter("vance_enabled", false)
		material.set_shader_parameter("u_v_expr_mix", 0.0)
	queue_redraw()

func reset_motion() -> void:
	vance.reset_state()
	vance_state = {}
	_caption_actor = ""
	_caption_text = ""
	_caption_clock = 0.0
	_caption_duration = 0.0
	_held_actor = ""
	_held_emotion = ""
	_held_expr_slot = ""
	_voiced_this_popup = false
	if material is ShaderMaterial:
		material.set_shader_parameter("vance_enabled", false)
		material.set_shader_parameter("u_v_expr_mix", 0.0)
	queue_redraw()

func _active_texture(item: Dictionary) -> Texture2D:
	if modern_art_enabled and modern_textures.has(item.name):
		return modern_textures[item.name]
	return item.texture

func set_modern_art(enabled: bool) -> void:
	if modern_art_enabled == enabled:
		return
	modern_art_enabled = enabled
	vance = modern_vance if (enabled and modern_vance.loaded) else default_vance
	_last_template_textures.clear()
	if not active.is_empty():
		var item: Dictionary = templates[int(active.id)]
		var tex := _active_texture(item)
		active["texture"] = tex
		if material is ShaderMaterial:
			material.set_shader_parameter("portrait_tex", tex)
			material.set_shader_parameter("vance_enabled", false)
		vance.reset_state("crew:" + str(active.get("name", "")))
	queue_redraw()

func load_sources(root_path: String, crew: Dictionary = {}) -> bool:
	clear()
	templates.clear()
	modern_textures.clear()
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
		pending.append({"id":id,"name":definition[0],"size":coverage.get_size(),"points":points,"crown":crown_of(coverage),
			"mask":ImageTexture.create_from_image(coverage),"texture":ImageTexture.create_from_image(art)})
	templates = pending
	for item in templates:
		var entry: Array = ART[item.id]
		crew[root_path.path_join("local-art/genesis/remastered/crew-v1/"+entry[1])] = [entry[2],item.texture]
	var tac_dir := root_path.path_join("local-art/pc-tactical-art-v1")
	var mpath := tac_dir.path_join("manifest.json")
	if FileAccess.file_exists(mpath):
		var mdata = JSON.parse_string(FileAccess.get_file_as_string(mpath))
		if mdata is Dictionary and mdata.get("assets") is Dictionary:
			for role in ["commander", "gunner", "driver", "loader"]:
				var spec = mdata.assets.get("crew_" + role)
				if not spec is Dictionary: continue
				var fpath := tac_dir.path_join(str(spec.get("file", "")))
				if not FileAccess.file_exists(fpath) or FileAccess.get_sha256(fpath) != str(spec.get("sha256", "")): continue
				var mimg := Image.load_from_file(fpath)
				if mimg == null or mimg.get_size() != Vector2i(1254, 1254): continue
				mimg.generate_mipmaps()
				modern_textures[role] = ImageTexture.create_from_image(mimg)
				crew[fpath] = [str(spec.sha256),modern_textures[role]]
	default_vance.load_sources(root_path, ["crew:commander", "crew:gunner", "crew:driver", "crew:loader"], true, "local-art/pc-vance-v1")
	modern_vance.load_sources(root_path, ["crew:commander", "crew:gunner", "crew:driver", "crew:loader"], true, "local-art/pc-vance-modern-v1")
	vance = modern_vance if (modern_art_enabled and modern_vance.loaded) else default_vance
	return true

## His helmet breaks out of the picture's upper edge in the stairs of the original's outline. This is a smooth arc inside them:
## how many rows lie above the picture, where the arc has its middle, and how fast it falls to the left and to the right.
static func crown_of(coverage: Image) -> Dictionary:
	var stairs: Array[Vector2i] = []
	for y in coverage.get_height():
		var row := range(coverage.get_width()).filter(func(x: int) -> bool: return coverage.get_pixel(x,y).r>0.5)
		if row.is_empty() or row.size()*10>coverage.get_width()*9: break
		stairs.append(Vector2i(row[0],row[-1]+1))
	if stairs.is_empty(): return {}
	var arc := Vector3((stairs[0].x+stairs[0].y)*0.5,0,0)
	for y in stairs.size():
		arc.y = maxf(arc.y,(y+1)/pow(arc.x-stairs[y].x,2.0))
		arc.z = maxf(arc.z,(y+1)/pow(stairs[y].y-arc.x,2.0))
	return {"rows":stairs.size(),"arc":arc}

## The scenery beside him, as the frame around him shows it. Without it his outline keeps the original's stairs.
func set_scenery(frame: ShaderMaterial) -> void:
	var shape: Dictionary = {} if active.is_empty() else templates[int(active.id)].crown
	if shape.is_empty() or not frame.get_shader_parameter("world_texture") is Texture2D: _bare(); return
	for known in ["world_texture","ui_mask","camera_rect","tactical_grade","tactical_blue_hour"]:
		crown.material.set_shader_parameter(known,frame.get_shader_parameter(known))
	crown.material.set_shader_parameter("original_coverage",templates[int(active.id)].mask)
	crown.material.set_shader_parameter("crown_rect",Vector4(active.at.x,active.at.y,active.size.x,shape.rows))
	crown.material.set_shader_parameter("crown_arc",shape.arc)
	crown.show()
	crown.queue_redraw()

func _bare() -> void:
	crown.hide()
	crown.material.set_shader_parameter("world_texture",null)

func _draw_crown() -> void:
	if active.is_empty() or templates[int(active.id)].crown.is_empty(): return
	crown.draw_set_transform(Vector2.ZERO,0,size/Vector2(320,200))
	crown.draw_rect(Rect2(Vector2(active.at),Vector2(active.size.x,templates[int(active.id)].crown.rows)),Color.WHITE)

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
	crown.hide()   # until set_scenery() says what lies beside him in this frame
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
	var template_textures := [_active_texture(templates[0]),_active_texture(templates[1]),_active_texture(templates[2]),_active_texture(templates[3])]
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
		var tex := _active_texture(item)
		active = {"id":item.id,"name":item.name,"at":SOURCE_AT,"size":item.size,
			"opaque_pixels":item.points.size(),"texture":tex}
		found_mask = item.mask
		material.set_shader_parameter("portrait_tex",tex)
		material.set_shader_parameter("original_coverage",item.mask)
	if active.is_empty() or not keep_vance or int(active.id) != prev_id:
		if int(active.get("id", -1)) != prev_id:
			_popup_fresh = true
			if not active.is_empty():
				vance.reset_state("crew:" + str(active.get("name", "")))
		if material is ShaderMaterial:
			material.set_shader_parameter("vance_enabled", false)
		if active.is_empty():
			vance_state = {}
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

## True when this speaker's caption differs from the last one seen.
func _note_caption(key: String, caption: String) -> bool:
	if caption == _caption_text and key == _caption_actor: return false
	_caption_text = caption
	_caption_actor = key
	_caption_clock = 0.0
	_caption_duration = VanceEngine.estimate_text_duration(caption)
	_caption_seq += 1
	return true

func advance(delta: float, voice_state: Dictionary = {}, caption_text: String = "", tank_motion: Dictionary = {}) -> bool:
	if motion_enabled: vance.prepare(READY)
	if active.is_empty() or not motion_enabled or not vance.loaded:
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			vance_state = {}
			queue_redraw()
			return true
		return false
	var actor_name := str(active.get("name", ""))
	var actor_id := int(active.get("id", -1))
	var key := "crew:" + actor_name
	if not vance.has_portrait(key):
		if material is ShaderMaterial and bool(material.get_shader_parameter("vance_enabled")):
			material.set_shader_parameter("vance_enabled", false)
			vance_state = {}
			queue_redraw()
			return true
		return false

	var base_emotion := str(vance.catalog[key].get("base_emotion", "firm"))
	var cue := str(voice_state.get("cue", ""))
	var info := vance.cue_info(cue)
	var delivery: Dictionary = voice_state.get("delivery", {})
	var speech: Dictionary = {}
	var step_dt := clampf(delta, 0.0, 0.05)
	if _held_actor != key:
		_held_actor = key
		_held_emotion = ""
		_held_expr_slot = ""
		_popup_fresh = true
		_voiced_this_popup = false

	if _voice_matches_actor(voice_state, actor_id, info):
		_voiced_this_popup = true
		# A caption first seen while its line plays is that line, not a new one
		# for the lips to mouth once the recording ends.
		_note_caption(key, caption_text.strip_edges())
		var spoken_text := str(delivery.get("text", info.get("text", voice_state.get("text", caption_text))))
		var emo := str(info.get("emotion", ""))
		if emo.is_empty():
			emo = VanceEngine.classify_text_emotion(spoken_text, base_emotion)
		var slot := str(info.get("expr_slot", ""))
		if slot.is_empty():
			slot = VanceEngine.emotion_to_expr_slot(emo, actor_name)
		# When the recording ends he keeps the feeling it closed on.
		_held_emotion = str(info.get("closing_emotion", emo))
		_held_expr_slot = VanceEngine.emotion_to_expr_slot(_held_emotion, actor_name)
		var dur := maxf(float(info.get("duration", 0.0)), float(voice_state.get("duration", 0.0)))
		if dur <= 0.05 and not spoken_text.is_empty():
			dur = VanceEngine.estimate_text_duration(spoken_text)
		speech = {
			"active": true,
			"line_id": "cue:" + str(delivery.get("dry_file", cue)),
			"cue": cue,
			"text": spoken_text,
			"duration": dur,
			"position": float(voice_state.get("position", 0.0)),
			"energy": delivery.get("energy", info.get("energy", [])),
			"combat_impulse": voice_state.get("combat_impulse", {}),
			"tank_motion": tank_motion,
			"emotion": emo,
			"expr_slot": slot,
			"edge_lock": true,
			"snap_emotion": _popup_fresh,
		}
		if not delivery.is_empty(): speech.phones=delivery.phones
		_popup_fresh = false
	else:
		var clean_cap := caption_text.strip_edges()
		var other_voice_playing := bool(voice_state.get("playing", false))
		if _note_caption(key, clean_cap):
			if not clean_cap.is_empty():
				_voiced_this_popup = false
		elif not clean_cap.is_empty():
			_caption_clock += step_dt
		if not clean_cap.is_empty() and not _voiced_this_popup:
			var emo := VanceEngine.classify_text_emotion(clean_cap, base_emotion)
			var slot := VanceEngine.emotion_to_expr_slot(emo, actor_name)
			_held_emotion = emo
			_held_expr_slot = slot
			if (not other_voice_playing) and _caption_clock < _caption_duration:
				speech = {
					"active": true,
					"line_id": "cap:%s:%d" % [key, _caption_seq],
					"text": clean_cap,
					"duration": _caption_duration,
					"position": _caption_clock,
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
