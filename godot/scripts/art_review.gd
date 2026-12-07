extends Control
signal return_requested
var embedded := false
## Local-only visual review. Extracted and derivative art remains outside res://.
const ART := [
	{"name":"TITLE", "source":"title-original.png", "remaster":"title-v1.png"},
	{"name":"WILSON'S BRIEFING", "source":"office-background-original.png", "remaster":"office-background-v1.png",
		"portrait_source":"wilson-original.png","portrait_remaster":"wilson-v1.png"},
	{"name":"MOTOR POOL", "source":"motor-pool-original.png", "remaster":"motor-pool-v2.png"},
	{"name":"GUNNER COCKPIT", "source":"gunner-original.png", "remaster":"gunner-genesis-v1.png","collection":"cockpit-v2"},
	{"name":"COMMANDER COCKPIT", "source":"commander-original.png", "remaster":"commander-genesis-v1.png","collection":"cockpit-v2"},
	{"name":"CUPOLA", "source":"cupola-original.png", "remaster":"cupola-genesis-v1.png","collection":"cockpit-v2"},
	{"name":"DRIVER", "source":"driver-original.png", "remaster":"driver-genesis-v1.png","collection":"cockpit-v2"},
	{"name":"SYSTEMS STATUS", "source":"systems-status-original.png", "remaster":"systems-status-genesis-v1.png","collection":"cockpit-v2"},
	{"name":"WILSON'S BRIEFING: GESTURE", "source":"office-background-original.png", "remaster":"office-background-v1.png",
		"portrait_source":"wilson-animation-v1/pose-01.png","portrait_remaster":"wilson-gesture-v2.png"},
	{"name":"CREW: GUNNER", "source":"crew-gunner-original.png", "remaster":"gunner-v2.png","collection":"remastered/crew-v1","square":true},
	{"name":"CREW: COMMANDER", "source":"crew-commander-original.png", "remaster":"commander-v1.png","collection":"remastered/crew-v1","square":true},
	{"name":"CREW: DRIVER", "source":"crew-driver-original.png", "remaster":"driver-v2.png","collection":"remastered/crew-v1","square":true},
	{"name":"CREW: LOADER", "source":"crew-loader-original.png", "remaster":"loader-v1.png","collection":"remastered/crew-v1","square":true},
	{"name":"AX ILLUSTRATION", "source":"info-v1/ammo-ax-illustration.png", "remaster":"ammo-ax-v2.png","collection":"remastered/info-v1","wide":true},
	{"name":"HEAT ILLUSTRATION", "source":"info-v1/ammo-heat-illustration.png", "remaster":"ammo-heat-v2.png","collection":"remastered/info-v1","wide":true},
	{"name":"SABOT ILLUSTRATION", "source":"info-v1/ammo-sabot-illustration.png", "remaster":"ammo-sabot-v2.png","collection":"remastered/info-v1","wide":true},
	{"name":"COAX ILLUSTRATION", "source":"info-v1/weapon-coax-illustration.png", "remaster":"weapon-coax-v2.png","collection":"remastered/armament-v1","wide":true,"source_aspect":4.25},
	{"name":"CANNON ILLUSTRATION", "source":"info-v1/weapon-cannon-illustration.png", "remaster":"weapon-cannon-v2.png","collection":"remastered/armament-v1","wide":true,"source_aspect":5.25},
	{"name":"SMOKE DISCHARGERS", "source":"info-v1/weapon-smoke-illustration.png", "remaster":"weapon-smoke-v2.png","collection":"remastered/armament-v1","wide":true,"source_aspect":3.2},
	{"name":"CREW STATIONS DIAGRAM", "source":"crew-diagram-v1/crew-diagram-original.png", "remaster":"crew-diagram-v2.png","collection":"remastered/crew-diagram-v1","wide":true,"source_aspect":3.2786885},
]
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")
const HeadingFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const MainScript = preload("res://scripts/main.gd")
var page := 0
var original := false
var side_by_side := false
var textures: Dictionary = {}
var _art_paths: Dictionary = {}
var _capture_active := false
var font: Font = MonoFont
var heading: Font = HeadingFont
var errors: Dictionary = {}
var controls: Array[Dictionary] = []
var _split_button: Button
## Defaults to the checkout's local-art/genesis; tests may point elsewhere before _ready.
var art_root := ""
## The Web edition publishes no original Genesis captures, so its Extras viewer
## shows the remasters alone instead of a missing-file page for every original.
var can_compare := true
var _original_layer: Control
var _original_panel_rect := Rect2()
var _original_panel_active := false
var _button_styles: Dictionary = {}

func _ready() -> void:
	texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	_original_layer = Control.new()
	_original_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_original_layer.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
	_original_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_original_layer.draw.connect(_draw_original_layer)
	add_child(_original_layer)
	# main.tscn turns auto_accept_quit off for its audio drain; the flag outlives the scene change, so accept close here.
	if not embedded: get_tree().auto_accept_quit = true
	if art_root.is_empty():
		# The Web edition installs published art at the filesystem root.
		var base := "/" if OS.has_feature("web") else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
		art_root = base.path_join("local-art/genesis")
	var root := art_root
	for entry in ART:
		_index_art(root.path_join("source/"+entry.source),entry.source)
		_index_art(root.path_join(entry.get("collection","remastered")+"/"+entry.remaster),entry.remaster)
		if entry.has("portrait_source"):
			_index_art(root.path_join("source/"+entry.portrait_source),entry.portrait_source)
			_index_art(root.path_join("remastered/"+entry.portrait_remaster),entry.portrait_remaster)
	_add_button("PREVIOUS",Rect2(32,842,170,40),func(): _change(-1))
	_add_button("NEXT",Rect2(214,842,150,40),func(): _change(1))
	var compare := _add_button("ORIGINAL / REMASTER  [TAB]",Rect2(382,842,355,40),_toggle)
	_add_button("EXTRAS  [ESC]",Rect2(1260,842,308,40),_back)
	_split_button = _add_button("SIDE BY SIDE  [S]",Rect2(750,842,248,40),_toggle_split)
	can_compare = not embedded or ART.any(func(entry): return _art_paths.has(entry.source))
	compare.visible = can_compare
	_split_button.visible = can_compare
	_ensure_page_loaded(page)
	resized.connect(_layout)
	_layout()
	if "--capture-art" in OS.get_cmdline_user_args():
		_capture_active = true
		_capture.call_deferred()

func _index_art(filename: String, key: String) -> void:
	if not FileAccess.file_exists(filename):
		# Players never see a developer path; the standalone review tool does.
		errors[key] = "This artwork is not included in this edition." if embedded else "Local artwork missing: " + filename.get_file() + ". See docs/genesis-art-workflow.md."
		return
	_art_paths[key] = filename

func _load_art(filename: String, key: String) -> void:
	if textures.has(key) or errors.has(key):
		return
	if not FileAccess.file_exists(filename):
		errors[key] = "This artwork is not included in this edition." if embedded else "Local artwork missing: " + filename.get_file() + ". See docs/genesis-art-workflow.md."
		return
	var image := Image.load_from_file(filename)
	if image == null or image.is_empty():
		errors[key] = "Cannot read artwork: " + filename.get_file()
		return
	textures[key] = ImageTexture.create_from_image(image)

func _page_keys(index: int) -> Array[String]:
	var entry: Dictionary = ART[posmod(index, ART.size())]
	var keys: Array[String] = [entry.remaster]
	if can_compare:
		keys.append(entry.source)
	if entry.has("portrait_source"):
		keys.append(entry.portrait_remaster)
		if can_compare:
			keys.append(entry.portrait_source)
	return keys

func _ensure_page_loaded(index: int) -> void:
	for key in _page_keys(index):
		if _art_paths.has(key):
			_load_art(_art_paths[key], key)
	if not _capture_active and textures.size() > 16:
		var keep := {}
		for offset in [-1, 0, 1]:
			for key in _page_keys(index + offset):
				keep[key] = true
		for key in textures.keys():
			if not keep.has(key):
				textures.erase(key)

func _ensure_button_styles() -> void:
	if not _button_styles.is_empty(): return
	var amber := Color("e7b566")
	for state in ["normal","hover","pressed","hover_pressed"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.052,0.080,0.062,0.94)
		st.border_color = Color(0.45,0.55,0.42,0.50)
		st.set_border_width_all(1)
		st.border_width_left = 3
		st.set_corner_radius_all(3)
		st.content_margin_left = 14; st.content_margin_right = 14
		st.content_margin_top = 6; st.content_margin_bottom = 6
		st.shadow_color = Color(0,0,0,0.38); st.shadow_size = 3; st.shadow_offset = Vector2(0,2)
		if state == "hover":
			st.bg_color = Color(0.16,0.13,0.06,0.95)
			st.border_color = amber
			st.border_width_left = 4
		elif state in ["pressed","hover_pressed"]:
			st.bg_color = amber
			st.border_color = amber
			st.border_width_left = 4
			st.shadow_size = 0
		_button_styles[state] = st

func _add_button(label: String, area: Rect2, action: Callable) -> Button:
	_ensure_button_styles()
	var button := Button.new()
	button.text = label
	# Every button has a key; without focus, Left/Right page instead of moving button focus after a click.
	button.focus_mode = Control.FOCUS_NONE
	button.add_theme_font_override("font",font)
	button.add_theme_color_override("font_color",Color("e8ead7"))
	button.add_theme_color_override("font_hover_color",Color("e7b566"))
	button.add_theme_color_override("font_pressed_color",Color("0c160e"))
	button.add_theme_color_override("font_hover_pressed_color",Color("0c160e"))
	for state in _button_styles:
		button.add_theme_stylebox_override(state,_button_styles[state])
	button.pressed.connect(action)
	add_child(button)
	controls.append({"node":button,"area":area})
	return button

func _sync_original_layer() -> void:
	_original_panel_active = false
	if size.x > 0.0 and size.y > 0.0:
		var sx := size.x / 1600.0
		var sy := size.y / 900.0
		var entry: Dictionary = ART[page]
		if side_by_side and can_compare:
			var base_aspect := 1.0 if entry.get("square", false) else (3.0 if entry.get("wide", false) else 1.6)
			var orig_aspect := float(entry.get("source_aspect", base_aspect))
			var margin_x := 40.0 * sx
			var gap := 40.0 * sx
			var panel_w := maxf(16.0, (size.x - margin_x * 2.0 - gap) * 0.5)
			var panel_top := 82.0 * sy
			var panel_h := maxf(16.0, 700.0 * sy)
			_original_panel_rect = _fit_in_box(Rect2(margin_x, panel_top, panel_w, panel_h), orig_aspect)
			_original_panel_active = true
		elif original:
			var aspect := 1.0 if entry.get("square", false) else (3.0 if entry.get("wide", false) else 1.6)
			if entry.has("source_aspect"):
				aspect = float(entry.source_aspect)
			var margin_x := 40.0 * sx
			var content_box := Rect2(margin_x, 63.0 * sy, maxf(16.0, size.x - margin_x * 2.0), maxf(16.0, 765.0 * sy))
			_original_panel_rect = _fit_in_box(content_box, aspect)
			_original_panel_active = true
	if is_instance_valid(_original_layer):
		_original_layer.queue_redraw()
	queue_redraw()

func _layout() -> void:
	var scale_factor := size/Vector2(1600,900)
	var uniform := minf(scale_factor.x,scale_factor.y)
	var base_font := maxi(11,int(roundf(16.0*uniform)))
	for item in controls:
		var btn: Button = item.node
		btn.position = item.area.position*scale_factor
		btn.size = item.area.size*scale_factor
		var fs := base_font
		var pad: float = btn.get_theme_stylebox("normal").get_minimum_size().x + 8.0
		while fs > 7 and font.get_string_size(btn.text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x + pad > btn.size.x:
			fs -= 1
		btn.add_theme_font_size_override("font_size",fs)
	_sync_original_layer()

func _change(direction: int) -> void:
	page = posmod(page+direction,ART.size())
	_ensure_page_loaded(page)
	_sync_original_layer()

func _toggle() -> void:
	if not can_compare: return
	side_by_side = false
	original = not original
	_ensure_page_loaded(page)
	_sync_original_layer()

func _toggle_split() -> void:
	if not can_compare: return
	side_by_side = not side_by_side
	_ensure_page_loaded(page)
	_sync_original_layer()

func _back() -> void:
	if embedded: return_requested.emit()
	else: get_tree().change_scene_to_file("res://scenes/main.tscn")

func _unhandled_key_input(event: InputEvent) -> void:
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	match event.keycode:
		KEY_ESCAPE: _back()
		KEY_LEFT, KEY_UP, KEY_PAGEUP: _change(-1)
		KEY_RIGHT, KEY_DOWN, KEY_PAGEDOWN: _change(1)
		KEY_HOME:
			page = 0
			_ensure_page_loaded(page)
			_sync_original_layer()
		KEY_END:
			page = ART.size() - 1
			_ensure_page_loaded(page)
			_sync_original_layer()
		KEY_S: _toggle_split()
		_: return
	if get_viewport(): get_viewport().set_input_as_handled()

func _input(event: InputEvent) -> void:
	# Intercept Tab before Control uses it for focus traversal.
	if event is InputEventKey and event.pressed and not event.echo and event.keycode == KEY_TAB:
		_toggle()
		get_viewport().set_input_as_handled()
	elif event is InputEventMouseButton and event.pressed:
		if event.button_index == MOUSE_BUTTON_WHEEL_UP:
			_change(-1)
			get_viewport().set_input_as_handled()
		elif event.button_index == MOUSE_BUTTON_WHEEL_DOWN:
			_change(1)
			get_viewport().set_input_as_handled()

func _draw_original_layer() -> void:
	if not _original_panel_active or size.x <= 0.0 or size.y <= 0.0: return
	var u := minf(size.x / 1600.0, size.y / 900.0)
	var status_size := maxi(11, int(roundf(18.0 * u)))
	_draw_art_panel_on(_original_layer, ART[page], _original_panel_rect, true, status_size)

func _draw_art_panel(entry: Dictionary, rect: Rect2, show_original: bool, msg_font_size: int = 18) -> void:
	_draw_art_panel_on(self, entry, rect, show_original, msg_font_size)

func _draw_art_panel_on(canvas: CanvasItem, entry: Dictionary, rect: Rect2, show_original: bool, msg_font_size: int = 18) -> void:
	var key: String = entry.source if show_original else entry.remaster
	if textures.has(key):
		canvas.draw_texture_rect(textures[key], rect, false)
		if entry.has("portrait_source"):
			var portrait: String = entry.portrait_source if show_original else entry.portrait_remaster
			if textures.has(portrait):
				var p_rect := Rect2(rect.position + Vector2(80, 32) * (rect.size / Vector2(320, 200)), Vector2(136, 128) * (rect.size / Vector2(320, 200)))
				canvas.draw_texture_rect(textures[portrait], p_rect, false)
			else:
				canvas.draw_multiline_string(font, rect.position + Vector2(20, rect.size.y * 0.5), errors.get(portrait, ""), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 40.0, msg_font_size, -1, Color("e7b566"))
	else:
		canvas.draw_multiline_string(font, rect.position + Vector2(20, rect.size.y * 0.5), errors.get(key, "Local artwork missing. See docs/genesis-art-workflow.md."), HORIZONTAL_ALIGNMENT_LEFT, rect.size.x - 40.0, msg_font_size, -1, Color("e7b566"))

func _fit_in_box(box: Rect2, aspect: float) -> Rect2:
	var w: float = box.size.x
	var h: float = w / maxf(aspect, 0.1)
	if h > box.size.y:
		h = box.size.y
		w = h * aspect
	return Rect2(box.position + (box.size - Vector2(w, h)) * 0.5, Vector2(w, h))

func _draw_collector_frame(rect: Rect2, u: float, active_accent: bool) -> void:
	if rect.size.x <= 4.0 or rect.size.y <= 4.0: return
	var amber := Color(0.90,0.71,0.40,0.84 if active_accent else 0.44)
	var outer := rect.grow(7.0 * u)
	var inner := rect.grow(2.5 * u)
	draw_rect(outer, Color(0.044,0.068,0.052,0.95))
	draw_rect(outer, Color(0.42,0.52,0.40,0.46), false, maxf(1.0, 1.0 * u))
	draw_rect(inner, Color("060a08"))
	draw_rect(inner, Color(0.88,0.68,0.38,0.52) if active_accent else Color(0.48,0.58,0.46,0.42), false, maxf(1.0, 1.2 * u))
	# Machined four-corner amber optical brackets around the artwork aperture.
	var arm := clampf(minf(rect.size.x, rect.size.y) * 0.055, 10.0 * u, 22.0 * u)
	var br := rect.grow(10.0 * u)
	var stroke := maxf(1.4, 2.0 * u)
	for cx in [br.position.x, br.end.x]:
		for cy in [br.position.y, br.end.y]:
			var sx := 1.0 if cx == br.position.x else -1.0
			var sy := 1.0 if cy == br.position.y else -1.0
			draw_line(Vector2(cx, cy), Vector2(cx + sx * arm, cy), amber, stroke, true)
			draw_line(Vector2(cx, cy), Vector2(cx, cy + sy * arm), amber, stroke, true)

func _draw() -> void:
	draw_rect(Rect2(Vector2.ZERO,size),Color("0b120e"))
	var sx := size.x / 1600.0
	var sy := size.y / 900.0
	var u := minf(sx, sy)
	var amber := Color("e7b566")
	var cream := Color("e8ead7")
	var muted := Color("9aa592")
	# Subtle top header bar and bottom control dock framing the exhibition stage.
	draw_rect(Rect2(0.0, 0.0, size.x, 54.0 * sy), Color(0.055, 0.088, 0.068, 0.96))
	draw_line(Vector2(0.0, 54.0 * sy), Vector2(size.x, 54.0 * sy), Color(amber, 0.36), maxf(1.0, 1.2 * u))
	draw_rect(Rect2(0.0, 826.0 * sy, size.x, size.y - 826.0 * sy), Color(0.050, 0.080, 0.062, 0.96))
	draw_line(Vector2(0.0, 826.0 * sy), Vector2(size.x, 826.0 * sy), Color(0.42, 0.52, 0.40, 0.38), maxf(1.0, 1.0 * u))
	var entry: Dictionary = ART[page]
	var label: String = entry.name
	var title_size := maxi(14, int(roundf(30.0 * u)))
	var meta_size := maxi(11, int(roundf(15.0 * u)))
	var counter_size := maxi(11, int(roundf(17.0 * u)))
	var status_size := maxi(11, int(roundf(17.0 * u)))
	draw_rect(Rect2(28.0 * sx, 16.0 * sy, maxf(4.0, 6.0 * u), 22.0 * sy), amber)
	var index_text := "%02d / %02d" % [page + 1, ART.size()]
	var title_x := 44.0 * sx
	draw_string(font, Vector2(title_x, 36.0 * sy), index_text, HORIZONTAL_ALIGNMENT_LEFT, -1, counter_size, amber)
	var name_x := title_x + font.get_string_size(index_text, HORIZONTAL_ALIGNMENT_LEFT, -1, counter_size).x + 18.0 * u
	draw_string(heading, Vector2(name_x, 38.0 * sy), label, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size, cream)
	var subtitle := "PC GAMEPLAY  /  GENESIS VISUAL REFERENCE"
	var title_right := name_x + heading.get_string_size(label, HORIZONTAL_ALIGNMENT_LEFT, -1, title_size).x + 24.0 * u
	var sub_w := font.get_string_size(subtitle, HORIZONTAL_ALIGNMENT_LEFT, -1, meta_size).x
	var sub_x := maxf(size.x - 32.0 * sx - sub_w, title_right)
	var sub_max := size.x - 32.0 * sx - sub_x
	if sub_max > 80.0:
		draw_string(font, Vector2(sub_x, 35.0 * sy), subtitle, HORIZONTAL_ALIGNMENT_LEFT, sub_max, meta_size, muted)
	var status_max := maxf(40.0, 1248.0 * sx - 1015.0 * sx)
	if side_by_side and can_compare:
		var base_aspect := 1.0 if entry.get("square", false) else (3.0 if entry.get("wide", false) else 1.6)
		var margin_x := 40.0 * sx
		var gap := 40.0 * sx
		var panel_w := maxf(16.0, (size.x - margin_x * 2.0 - gap) * 0.5)
		var panel_top := 82.0 * sy
		var panel_h := maxf(16.0, 700.0 * sy)
		var right_rect := _fit_in_box(Rect2(margin_x + panel_w + gap, panel_top, panel_w, panel_h), base_aspect)
		if _original_panel_active:
			_draw_collector_frame(_original_panel_rect, u, false)
		_draw_collector_frame(right_rect, u, true)
		_draw_art_panel(entry, right_rect, false, status_size)
		draw_line(Vector2(size.x * 0.5, 72.0 * sy), Vector2(size.x * 0.5, 804.0 * sy), Color(0.55, 0.62, 0.53, 0.32), maxf(1.0, 1.5 * u))
		draw_string(font, Vector2(margin_x, 814.0 * sy), "ORIGINAL GENESIS", HORIZONTAL_ALIGNMENT_CENTER, panel_w, counter_size, muted)
		draw_string(font, Vector2(margin_x + panel_w + gap, 814.0 * sy), "LOCAL REMASTER", HORIZONTAL_ALIGNMENT_CENTER, panel_w, counter_size, amber)
		draw_string(font, Vector2(1015.0 * sx, 868.0 * sy), "SIDE BY SIDE", HORIZONTAL_ALIGNMENT_LEFT, status_max, status_size, amber)
	else:
		if original:
			if _original_panel_active:
				_draw_collector_frame(_original_panel_rect, u, true)
		else:
			var aspect := 1.0 if entry.get("square", false) else (3.0 if entry.get("wide", false) else 1.6)
			var margin_x := 40.0 * sx
			var content_box := Rect2(margin_x, 63.0 * sy, maxf(16.0, size.x - margin_x * 2.0), maxf(16.0, 765.0 * sy))
			var art_rect := _fit_in_box(content_box, aspect)
			_draw_collector_frame(art_rect, u, true)
			_draw_art_panel(entry, art_rect, false, status_size)
		draw_string(font, Vector2(1015.0 * sx, 868.0 * sy), "ORIGINAL GENESIS" if original else "LOCAL REMASTER", HORIZONTAL_ALIGNMENT_LEFT, status_max, status_size, amber)

func _capture() -> void:
	var args := OS.get_cmdline_user_args()
	var at := args.find("--capture-art")
	if at+1 >= args.size() or args[at+1].begins_with("--") or args[at+1].strip_edges().is_empty():
		push_error("--capture-art requires an output directory.")
		get_tree().quit(2)
		return
	# Captures include extracted original Genesis pages, so they must never land inside res:// or the sources.
	var output: String = MainScript.capture_directory(args[at+1])
	if output.is_empty():
		push_error("--capture-art refuses output inside godot/ or the original sources: " + args[at+1])
		get_tree().quit(2)
		return
	for p in range(ART.size()):
		_ensure_page_loaded(p)
	if not errors.is_empty():
		push_error("Artwork capture needs all local source/remaster files.")
		get_tree().quit(1)
		return
	DirAccess.make_dir_recursive_absolute(output)
	for p in range(ART.size()):
		page = p
		for mode in [false,true]:
			original = mode
			side_by_side = false
			_sync_original_layer()
			await get_tree().process_frame
			await RenderingServer.frame_post_draw
			var result := get_viewport().get_texture().get_image().save_png(output.path_join("%02d-%s.png" % [page+1,"original" if original else "remaster"]))
			if result != OK:
				get_tree().quit(1)
				return
	print("ART_REVIEW_PASS: %d scenes, original/remaster, external textures, source framing"%ART.size())
	get_tree().quit()
