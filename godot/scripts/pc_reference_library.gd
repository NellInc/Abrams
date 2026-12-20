extends Window
## Offline native reader. No guest keys, clocks, audio, network, or eager textures.
signal reader_changed(open: bool)
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
const SPEC_LABELS := {"introduced_year":"Introduced","combat_weight_tons":"Weight (t)","length_m":"Length (m)","width_m":"Width (m)","height_m":"Height (m)","maximum_speed_kmh":"Maximum speed (km/h)","primary_armament":"Primary weapon","secondary_armament":"Secondary weapon","reload_seconds":"Reload (s)","range_m":"Range (m)","armor":"Armour","overall_threat":"Threat"}
const FIELD_LABELS := {"primary_objective":"Objective","secondary_objective":"Secondary objective","restriction":"Restriction","hazards":"Hazards","range_m":"Range (m)","scenario_score":"Scenario score","campaign_rating":"Campaign rating","rank_range":"Rank","motor_pool":"Motor Pool"}
var heading_font: Font
var mono_font: Font
const SECTIONS := ["Controls","Scenarios","Vehicles","Weapons","Credits"]
var directory := ""
var content: Dictionary = {}
var visuals: Dictionary = {}
var credits: Dictionary = {}
var _textures := {} # Decoded illustrations for the current section, keyed by path.
var _failed_visuals := {} # Verified paths that failed image decode in this session.
var _pending_visuals: Array[Dictionary] = []
var _visuals_indexed := false
var _visual_paths: Dictionary = {}
var _visuals_by_name: Dictionary = {}
var _render_sync_budget := 0
var section := "Controls"
var search: LineEdit
var body: VBoxContainer
var tabs: Container
var tactical := false
var column: VBoxContainer
var byline: Label
var scroll: ScrollContainer
var _restore_on_resize := false
var result_count: Label
var other_matches: Label
var other_matches_bar: HFlowContainer
var heading: BoxContainer
var _narrow := false
var _mission := ""
var _records: Array = []
const BYLINE := "Original game by Dynamix · Published by Electronic Arts"
const MOTOR_POOL := "Use Up/Down to select a row and Left/Right to change ammunition or toggle the governor. Select BEGIN and press Enter. The governor limits road speed to about 72 km/h. With it off, you can reach about 100 km/h, but sustained overheating can stall the engine for good."
const QUIT := "Q pauses the Practice Range. In a mission, Q opens the quit sequence. Confirming abandonment can spend a campaign mission. For a break, save a checkpoint and wait for confirmation. Loading also rewinds campaign files."
const REVIEW := "After review, Take R+R saves the campaign and returns to the menu. Continue moves on to the next mission."
const LAMPS := {
	"target":["Red brackets and dot: active target lock.","ff7465"],
	"cross":["Red cross: system fault.","ff7465"],
	"dash":["Amber dash: warning.","e7b566"],
	"filled":["Green fill: normal system indication.","8ccd84"],
	"outline":["Empty outline: lamp unlit.","a7b09a"]
}

func _ready() -> void:
	name="PlayerReference"
	title="Abrams · Player reference"
	transient=true
	exclusive=false
	min_size=Vector2i(640,480)
	size=Vector2i(960,720)
	theme=InterfaceTheme.build()
	var font_path := "res://assets/fonts/BarlowCondensed-SemiBold.ttf"
	if ResourceLoader.exists(font_path):heading_font=load(font_path)
	var mono_path := "res://assets/fonts/IBMPlexMono-Regular.ttf"
	if ResourceLoader.exists(mono_path):mono_font=load(mono_path)
	close_requested.connect(close_reader)
	var panel := PanelContainer.new()
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	column=VBoxContainer.new()
	column.add_theme_constant_override("separation",16)
	panel.add_child(column)
	heading=HBoxContainer.new()
	column.add_child(heading)
	var title_label := _label(heading,"Player reference",28)
	title_label.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	var back := Button.new()
	back.text="Back to Abrams"
	back.pressed.connect(close_reader)
	heading.add_child(back)
	byline=_label(column,BYLINE,16)
	tabs=HBoxContainer.new()
	column.add_child(tabs)
	for tab in SECTIONS:
		var button := Button.new()
		button.text=tab
		button.toggle_mode=true
		button.pressed.connect(func(): show_section(tab))
		tabs.add_child(button)
	search=LineEdit.new()
	search.placeholder_text="Search this section"
	search.text_changed.connect(func(_text):
		_mission=""
		_render()
		if tactical:scroll.scroll_vertical=0)
	column.add_child(search)
	result_count=_label(column,"",15)
	result_count.hide()
	other_matches_bar=HFlowContainer.new()
	other_matches_bar.add_theme_constant_override("h_separation",6)
	other_matches_bar.add_theme_constant_override("v_separation",6)
	other_matches_bar.hide()
	column.add_child(other_matches_bar)
	other_matches=_label(other_matches_bar,"Also in other sections:",14)
	other_matches.add_theme_color_override("font_color",Color("a7b09a"))
	scroll=ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	column.add_child(scroll)
	body=VBoxContainer.new()
	body.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	body.add_theme_constant_override("separation",16)
	scroll.add_child(body)
	var host := get_parent() as Window
	if host!=null:host.size_changed.connect(_fit_to_host)
	visibility_changed.connect(func():
		if visible and not _pending_visuals.is_empty(): set_process(true))
	size_changed.connect(func():
		if visible and _update_narrow_layout():
			var prev := scroll.scroll_vertical
			_render()
			scroll.set_deferred("scroll_vertical", prev))

func set_hud_style(style: String) -> void:
	var next := style=="tactical"
	if next==tactical:return
	tactical=next
	_restore_on_resize=not tactical and visible
	theme=InterfaceTheme.reference_theme(tactical)
	min_size=Vector2i(0,0) if tactical else Vector2i(640,480)
	column.add_theme_constant_override("separation",12 if tactical else 16)
	_replace_tabs()
	result_count.visible=tactical
	if not tactical and other_matches_bar: other_matches_bar.hide()
	search.clear_button_enabled=tactical
	if tactical:
		byline.add_theme_color_override("font_color",Color("a7b09a"))
		result_count.add_theme_color_override("font_color",Color("e7b566"))
		if mono_font!=null:result_count.add_theme_font_override("font",mono_font)
		body.add_theme_constant_override("separation",12)
	else:
		byline.remove_theme_color_override("font_color")
		result_count.remove_theme_color_override("font_color")
		result_count.remove_theme_font_override("font")
		body.add_theme_constant_override("separation",16)
	_update_narrow_layout()
	if visible:
		var previous_scroll := scroll.scroll_vertical
		_render()
		scroll.set_deferred("scroll_vertical",previous_scroll)
		if tactical:_fit_tactical()
		else:
			_fit_restored()
			var host := get_parent() as Window
			if host!=null:position=(_extent(host)-size)/2

func _replace_tabs() -> void:
	var replacement: Container = HFlowContainer.new() if tactical else HBoxContainer.new()
	if tactical:
		replacement.add_theme_constant_override("h_separation",6)
		replacement.add_theme_constant_override("v_separation",6)
	var index := tabs.get_index()
	for button in tabs.get_children():
		tabs.remove_child(button)
		replacement.add_child(button)
	column.remove_child(tabs)
	tabs.queue_free()
	tabs=replacement
	column.add_child(tabs)
	column.move_child(tabs,index)

func _update_narrow_layout() -> bool:
	var next := tactical and size.x<480
	if next==_narrow:return false
	_narrow=next
	# HBox/VBox orientations are fixed. Replace the container at the width
	# bucket boundary, keeping its actual children and original row on return.
	var replacement: BoxContainer = VBoxContainer.new() if _narrow else HBoxContainer.new()
	var index := heading.get_index()
	for child in heading.get_children():
		heading.remove_child(child)
		replacement.add_child(child)
	column.remove_child(heading)
	heading.queue_free()
	heading=replacement
	column.add_child(heading)
	column.move_child(heading,index)
	return true

func _input(event: InputEvent) -> void:
	if not visible or not event is InputEventKey or not event.pressed:
		return
	if event.keycode==KEY_ESCAPE:
		# Consume dismissal before the original-input bridge observes the key.
		get_viewport().set_input_as_handled()
		close_reader()
		return
	if scroll==null:
		return
	var step := maxi(120, int(scroll.size.y * 0.85))
	match event.keycode:
		KEY_PAGEDOWN:
			scroll.scroll_vertical += step
			get_viewport().set_input_as_handled()
		KEY_PAGEUP:
			scroll.scroll_vertical = maxi(0, scroll.scroll_vertical - step)
			get_viewport().set_input_as_handled()
		KEY_DOWN:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is BaseButton: return
			scroll.scroll_vertical += 64
			get_viewport().set_input_as_handled()
		KEY_UP:
			var focus := get_viewport().gui_get_focus_owner()
			if focus is BaseButton: return
			scroll.scroll_vertical = maxi(0, scroll.scroll_vertical - 64)
			get_viewport().set_input_as_handled()
		KEY_HOME:
			if not search.has_focus() or event.ctrl_pressed or event.meta_pressed:
				scroll.scroll_vertical = 0
				get_viewport().set_input_as_handled()
		KEY_END:
			if not search.has_focus() or event.ctrl_pressed or event.meta_pressed:
				scroll.scroll_vertical = maxi(0, int(body.size.y))
				get_viewport().set_input_as_handled()
		KEY_SPACE:
			# A focused button keeps Space as its activation key.
			if get_viewport().gui_get_focus_owner() is BaseButton: return
			if not search.has_focus() or search.text.is_empty():
				if event.shift_pressed:
					scroll.scroll_vertical = maxi(0, scroll.scroll_vertical - step)
				else:
					scroll.scroll_vertical += step
				get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if not visible or _pending_visuals.is_empty():
		set_process(false)
		return
	var decoded := 0
	while not _pending_visuals.is_empty() and decoded < 1:
		var item: Dictionary = _pending_visuals.pop_front()
		var picture = item.get("rect")
		if not is_instance_valid(picture):
			continue
		var path: String = item.path
		var texture: Texture2D = _textures.get(path)
		if texture == null and not _failed_visuals.has(path):
			var image := Image.load_from_file(path)
			if image != null and not image.is_empty():
				texture = ImageTexture.create_from_image(image)
				_textures[path] = texture
			else:
				_failed_visuals[path] = true
			decoded += 1
		if texture != null:
			picture.texture = texture
		else:
			picture.queue_free()
			var cap = item.get("caption")
			if is_instance_valid(cap):
				cap.queue_free()
	if _pending_visuals.is_empty():
		set_process(false)

func _fit_to_host() -> void:
	if tactical:_fit_tactical()
	elif visible and get_parent() is Window:
		# Web changes its canvas aspect after the HUD selection is delivered:
		# follow that transition until this reader is closed or reopened.
		# Otherwise keep where the player put it, unless the smaller window
		# would leave part of the reader (and its close controls) outside.
		var extent := _extent(get_parent() as Window)
		if _restore_on_resize or position.x<0 or position.y<0 or position.x+size.x>extent.x or position.y+size.y>extent.y:
			_fit_restored()
			position=(extent-size)/2

# The scaled setup window (no stretch, content scale above 1) lays embedded
# windows out in logical units; the game window keeps its pixel extent.
static func _extent(host: Window) -> Vector2i:
	if host.content_scale_mode==Window.CONTENT_SCALE_MODE_DISABLED and host.content_scale_factor>0.0 and not is_equal_approx(host.content_scale_factor,1.0):
		return Vector2i(Vector2(host.size)/host.content_scale_factor)
	return host.size

func _fit_tactical() -> void:
	if not tactical or not visible:return
	var host := get_parent() as Window
	if host==null:return
	# Reserve the embedded title bar as well as a clear margin on short canvases.
	var available := _extent(host)-Vector2i(32,64)
	size=Vector2i(mini(960,maxi(320,available.x)),mini(720,maxi(240,available.y)))
	column.add_theme_constant_override("separation",8 if size.y<360 else 12)
	position=(_extent(host)-size)/2
	if _update_narrow_layout():
		var previous_scroll := scroll.scroll_vertical
		_render()
		scroll.set_deferred("scroll_vertical",previous_scroll)

func _fit_restored() -> void:
	var host := get_parent() as Window
	var available := _extent(host)-Vector2i(48,48) if host!=null else Vector2i(960,720)
	size=Vector2i(mini(960,maxi(640,available.x)),mini(720,maxi(480,available.y)))

func _read_json(name: String) -> Dictionary:
	if name not in ["manual-content.json","visuals.json","credits.json"]: return {}
	var path := directory.path_join(name)
	if not FileAccess.file_exists(path): return {}
	var value = JSON.parse_string(FileAccess.get_file_as_string(path))
	return value if value is Dictionary else {}

func open_reader(tab: String="Controls") -> void:
	_restore_on_resize=false
	var kit_dir := "" if OS.has_feature("web") else OS.get_environment("ABRAMS_KIT_DIR")
	var base_dir := "/" if OS.has_feature("web") else (kit_dir if not kit_dir.is_empty() else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir())
	directory=base_dir.path_join("docs/player-reference")
	content=_read_json("manual-content.json")
	_add_field_notes()
	visuals=_read_json("visuals.json")
	credits=_read_json("credits.json")
	_index_visuals()
	show_section(tab)
	if not tactical:_fit_restored()
	popup_centered()
	if tactical:_fit_tactical()
	reader_changed.emit(true)
	search.grab_focus()

# Enrich this reader's freshly decoded copy only. Visible text feeds both
# search modes, including the Tactical cross-section counts.
func _add_field_notes() -> void:
	for mission in _array(content,"missions"):
		if not mission is Dictionary: continue
		mission["motor_pool"]=MOTOR_POOL
		if mission.get("name")=="Nuremberg Highway":
			mission.description="Selector spelling: NUREMBURG HIGHWAY. "+str(mission.get("description",""))
	var joystick = content.get("joystick")
	if joystick is Dictionary:
		joystick.name="Joystick (original PC manual)"
	var campaign = content.get("campaign")
	if campaign is Dictionary:
		campaign.description=str(campaign.get("description",""))+"\n"+QUIT+" "+REVIEW+"\n\nExample: You destroy the Mainz bridge and press Q. If the only choices are Continue the Battle and Abandon the M1, choose Continue the Battle. Look for Return To Base before assuming the win is safe."
	var controls := _array(content,"keyboard_controls")
	if controls.is_empty(): return
	for command in controls:
		if not command is Dictionary: continue
		match command.get("name"):
			"Keypad 5":
				command.description="Brake with numpad 5 (KP5). Releasing an arrow can leave you moving. Use C to select hull control, then press KP5 and check for zero speed. In turret mode KP5 stops the turret and the hull may keep turning. Practice stops instantly. Mission braking takes time."
			"Q": command.description="Quit mission. "+QUIT+" Choose Continue the Battle to cancel quitting. "+REVIEW
			"Esc": command.description=str(command.get("description",""))+" Pause before opening Help. Help alone leaves the clock running. Esc in Help closes the guide."
	for shape in LAMPS:
		controls.append({"name":"Tactical lamps","lamp":shape,"description":LAMPS[shape][0]})
	controls.push_front({"name":"Motor Pool","description":MOTOR_POOL})

func _lamp_icon(row: BoxContainer, shape: String) -> void:
	var icon := Control.new()
	icon.custom_minimum_size=Vector2(36,24)
	icon.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	icon.draw.connect(func():
		var ink := Color(str(LAMPS[shape][1]))
		var box := Rect2(4,4,28,16)
		icon.draw_rect(Rect2(0,0,36,24),Color("060d0a"))
		if shape=="target":
			icon.draw_circle(box.get_center(),3,ink)
			for corner in [box.position,box.end,Vector2(4,20),Vector2(32,4)]:
				icon.draw_line(corner,corner+Vector2(6 if corner.x==4 else -6,0),ink,2)
				icon.draw_line(corner,corner+Vector2(0,5 if corner.y==4 else -5),ink,2)
		else:
			icon.draw_rect(box,ink,shape=="filled",-1 if shape=="filled" else 2)
			if shape=="cross":
				icon.draw_line(Vector2(7,6),Vector2(29,18),ink,2)
				icon.draw_line(Vector2(7,18),Vector2(29,6),ink,2)
			elif shape=="dash": icon.draw_line(Vector2(8,12),Vector2(28,12),ink,2))
	row.add_child(icon)

func set_clock_status(text: String) -> void:
	byline.text=BYLINE if text.is_empty() else text

func show_mission(mission_name: String) -> void:
	var wanted := mission_name.strip_edges().to_lower().replace("nuremburg","nuremberg").trim_prefix("the ")
	for mission in _array(content,"missions"):
		if mission is Dictionary and str(mission.get("name","")).to_lower().trim_prefix("the ")==wanted:
			search.text=str(mission.name)
			_mission=search.text
			show_section("Scenarios",true)
			scroll.scroll_vertical=0
			return
	show_section("Scenarios")

func show_service_record(entries: Array) -> void:
	_records=entries
	show_section("Service record")
	scroll.scroll_vertical=0

func _render_record() -> int:
	_heading("Service record · This session")
	if _records.is_empty():
		_label(body,"Reviews, scores and newspapers appear here as you earn them.")
		return 0
	var count := 0
	for entry in _records:
		if not entry is Dictionary: continue
		var row := {"name":str(entry.get("title","")),"description":str(entry.get("text",""))}
		if not _matches(row): continue
		count+=1
		var stack := _entry_container()
		_label(stack,row.name,22)
		if not row.description.is_empty(): _label(stack,row.description)
		var image = entry.get("image")
		if image is Image and not image.is_empty():
			var page := TextureRect.new()
			page.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			page.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			page.custom_minimum_size.y=480
			page.texture=ImageTexture.create_from_image(image)
			stack.add_child(page)
	return count

func close_reader() -> void:
	_records=[]
	_mission=""
	set_clock_status("")
	_restore_on_resize=false
	_pending_visuals.clear()
	set_process(false)
	hide()
	# Remove textures when the reader closes. The game keeps its own budget.
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	content.clear(); visuals.clear(); credits.clear(); _textures.clear(); _failed_visuals.clear()
	_visuals_indexed=false; _visual_paths.clear(); _visuals_by_name.clear()
	reader_changed.emit(false)

func show_section(tab: String, keep_search: bool=false) -> void:
	if tab!=section:
		_textures.clear() # Hold one section's illustrations at a time.
		_failed_visuals.clear()
		_pending_visuals.clear()
		set_process(false)
	if not keep_search or tab!="Scenarios": _mission=""
	section=tab if tab in SECTIONS or tab=="Service record" else "Controls"
	if search==null:return
	if not keep_search: search.text=""
	for button in tabs.get_children(): button.button_pressed=button.text==section
	_render()
	if tactical:
		scroll.scroll_vertical=0
		search.grab_focus()

func _label(parent: Node, text: String, font_size: int=17) -> Label:
	var label := Label.new()
	label.text=text
	label.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size",font_size)
	if font_size>=21 and heading_font!=null:label.add_theme_font_override("font",heading_font)
	parent.add_child(label)
	return label

func _heading(text: String) -> void:
	if not tactical:
		var heading := _label(body,text,23)
		heading.add_theme_color_override("font_color",InterfaceTheme.ACCENT)
		return
	var wrap := VBoxContainer.new()
	wrap.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	wrap.add_theme_constant_override("separation",5)
	body.add_child(wrap)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation",8)
	wrap.add_child(row)
	var pip := ColorRect.new()
	pip.custom_minimum_size=Vector2(5,18)
	pip.size_flags_vertical=Control.SIZE_SHRINK_CENTER
	pip.color=Color("e7b566")
	row.add_child(pip)
	var heading := _label(row,text.to_upper(),24)
	heading.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	heading.add_theme_color_override("font_color",Color("e7b566"))
	var rule := ColorRect.new()
	rule.custom_minimum_size=Vector2(0,1)
	rule.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	rule.color=Color(0.90,0.71,0.40,0.42)
	wrap.add_child(rule)

func _entry_container() -> VBoxContainer:
	var stack := VBoxContainer.new()
	stack.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	stack.add_theme_constant_override("separation",8)
	if tactical:
		var card := PanelContainer.new()
		card.size_flags_horizontal=Control.SIZE_EXPAND_FILL
		card.add_theme_stylebox_override("panel",InterfaceTheme.reference_card_style(_narrow))
		body.add_child(card)
		card.add_child(stack)
	else:
		body.add_child(stack)
	return stack

const SPAN_FIELDS := ["range_m","scenario_score","campaign_rating"]

## Two-number ranges read as spans ("0 to 2500"), matching the printed guide.
func _field_text(field: String, value) -> String:
	if field in SPAN_FIELDS and value is Array and value.size()==2:
		return _plain(value[0])+" to "+_plain(value[1])
	return _plain(value)

func _plain(value: Variant) -> String:
	if value==null:return "Not specified in the manual"
	if value is float:
		var num: float = float(value)
		if is_finite(num) and num==floor(num) and num>=-9007199254740992.0 and num<=9007199254740992.0:
			return str(int(num))
	if value is Array:
		var parts: PackedStringArray=[]
		for item in value: parts.append(_plain(item))
		return "; ".join(parts)
	if value is Dictionary:
		var parts: PackedStringArray=[]
		for key in value:parts.append(_plain(value[key]))
		return " ".join(parts)
	return str(value)

static func _visual_file(entry: Dictionary) -> String:
	var native_file: Variant = entry.get("native_file")
	if native_file is String and not (native_file as String).is_empty():
		return native_file as String
	var file: Variant = entry.get("file")
	if file is String:
		return file as String
	return ""

func _displayed_text(entry: Dictionary, heading_text: String, keys: bool) -> String:
	# Mirror only the fields, labels and captions rendered by _entries.
	var words: PackedStringArray=[heading_text]
	words.append(str(entry.get("name","" if keys else heading_text)))
	if entry.has("description"):words.append(str(entry.description))
	if keys:
		if entry.has("stations") and heading_text!="Remaster shortcuts":words.append("Stations: "+_plain(entry.stations))
	else:
		for field in ["allegiance","role"]:
			if entry.has(field):words.append(str(entry[field]).capitalize())
		for field in FIELD_LABELS:
			if entry.has(field) and entry[field]!=null:words.append(FIELD_LABELS[field]+" "+_field_text(field,entry[field]))
		if entry.has("key") and entry.key!=null:words.append("Station key "+_plain(entry.key))
		var specs = entry.get("specs",{})
		if specs is Dictionary:
			for field in SPEC_LABELS:
				if specs.has(field):words.append(SPEC_LABELS[field]+" "+_field_text(field,specs[field]))
	var entry_name := str(entry.get("name",""))
	if _visuals_indexed:
		for item: Dictionary in _visuals_by_name.get(entry_name,[]):
			var path: String = item.path
			if not path.is_empty() and not _failed_visuals.has(path):words.append(str(item.entry.get("caption","")))
	else:
		for group in ["manual_maps","maps","wireframes","models"]:
			for visual in _array(visuals,group):
				if visual is Dictionary and str(visual.get("name",""))==entry_name:
					var path := visual_path(_visual_file(visual))
					# Initial unfiltered render decodes above-the-fold illustrations at once
					# and schedules remaining verified files progressively. A caption is
					# searchable whenever its verified illustration has not failed decode.
					if not path.is_empty() and not _failed_visuals.has(path):words.append(str(visual.get("caption","")))
	var pages: PackedStringArray=[]
	for page in _array(entry,"page_refs"):
		if page is Dictionary:pages.append(_plain(page.get("printed_page","")))
	if not pages.is_empty():words.append("Manual pages: "+", ".join(pages))
	return " ".join(words)

static func _array(dict: Dictionary, key: String) -> Array:
	var value: Variant = dict.get(key)
	return value if value is Array else []

func _matches_text(words: String) -> bool:
	var haystack := words.to_lower()
	var query := search.text.strip_edges().to_lower().replace("\t"," ").replace("\n"," ").replace("\r"," ")
	for token in query.split(" ",false):
		if not haystack.contains(token):return false
	return true

func _matches(entry: Dictionary, heading_text: String="", keys: bool=false) -> bool:
	if tactical:
		if search.text.strip_edges().is_empty():return true
		return _matches_text(_displayed_text(entry,heading_text,keys))
	var query := search.text.strip_edges().to_lower()
	if query.is_empty():return true
	for field in ["name","names","description","allegiance","role","stations","key"]+FIELD_LABELS.keys():
		if entry.has(field) and _field_text(field,entry[field]).to_lower().contains(query):return true
	var specs = entry.get("specs",{})
	if specs is Dictionary:
		for field in specs:
			if _field_text(str(field),specs[field]).to_lower().contains(query):return true
	elif entry.has("specs") and _plain(entry["specs"]).to_lower().contains(query):
		return true
	return false

func _entries(section_key: String, heading: String, keys: bool=false) -> int:
	var found := 0
	var entries = content.get(section_key,[])
	if entries is Dictionary:entries=[entries]
	if not entries is Array:return 0
	for entry in entries:
		if not _mission.is_empty() and entry is Dictionary and entry.get("name")!=_mission: continue
		if not entry is Dictionary or not _matches(entry,heading,keys):continue
		if found==0:_heading(heading)
		found+=1
		var stack := _entry_container()
		if keys:
			var row: BoxContainer = VBoxContainer.new() if _narrow else HBoxContainer.new()
			row.add_theme_constant_override("separation",16 if tactical else 24)
			stack.add_child(row)
			var key := RichTextLabel.new()
			key.bbcode_enabled=true
			key.fit_content=true
			key.custom_minimum_size=Vector2(190,0)
			key.add_theme_font_size_override("normal_font_size",24)
			key.add_theme_font_size_override("bold_font_size",24)
			if heading_font!=null:key.add_theme_font_override("bold_font",heading_font)
			if tactical:
				key.add_theme_color_override("default_color",Color("e7b566"))
				key.add_theme_font_size_override("normal_font_size",18)
				key.add_theme_font_size_override("bold_font_size",18)
				if mono_font!=null:key.add_theme_font_override("bold_font",mono_font)
				key.custom_minimum_size.x=0 if _narrow else 170
			key.text="[b]"+str(entry.get("name","")).replace("[","[lb]")+"[/b]"
			row.add_child(key)
			if entry.has("lamp"): _lamp_icon(row,entry.lamp)
			var description := _label(row,str(entry.get("description","")))
			description.size_flags_horizontal=Control.SIZE_EXPAND_FILL
			if entry.has("stations") and section_key!="remaster_controls":
				var stations_lbl := _label(stack,"Stations: "+_plain(entry.stations),14 if tactical else 15)
				if tactical:
					stations_lbl.add_theme_color_override("font_color",Color("9aa592"))
					if mono_font!=null:stations_lbl.add_theme_font_override("font",mono_font)
		else:
			var name_lbl := _label(stack,str(entry.get("name",heading)),22 if tactical else 21)
			if tactical:name_lbl.add_theme_color_override("font_color",Color("f1f3e3"))
			if entry.has("description"):_label(stack,str(entry.description))
			var identity: PackedStringArray=[]
			for field in ["allegiance","role"]:
				if entry.has(field):identity.append(str(entry[field]).capitalize())
			if not identity.is_empty():
				var id_lbl := _label(stack," · ".join(identity),14 if tactical else 15)
				if tactical:
					id_lbl.add_theme_color_override("font_color",Color("c9b17b"))
					if mono_font!=null:id_lbl.add_theme_font_override("font",mono_font)
			if section=="Vehicles":_visuals(stack,str(entry.get("name","")))
			for field in FIELD_LABELS:
				if entry.has(field) and entry[field]!=null:_spec_row(stack,FIELD_LABELS[field],entry[field],field)
			if entry.has("key") and entry.key!=null:_spec_row(stack,"Station key",entry.key,"key")
			var specs = entry.get("specs",{})
			if specs is Dictionary:
				for field in SPEC_LABELS:
					if specs.has(field):_spec_row(stack,SPEC_LABELS[field],specs[field],field)
		if section!="Vehicles":_visuals(stack,str(entry.get("name","")))
		var pages: PackedStringArray=[]
		for page in _array(entry,"page_refs"):
			if page is Dictionary: pages.append(_plain(page.get("printed_page","")))
		if not pages.is_empty():
			var page_lbl := _label(stack,"Manual pages: "+", ".join(pages),13 if tactical else 14)
			if tactical:
				page_lbl.add_theme_color_override("font_color",Color("9aa592"))
				if mono_font!=null:page_lbl.add_theme_font_override("font",mono_font)
		if not tactical:
			stack.add_child(HSeparator.new())
	return found

func _spec_row(parent: Node, caption: String, value, field: String = "") -> void:
	var row: BoxContainer = VBoxContainer.new() if _narrow else HBoxContainer.new()
	row.add_theme_constant_override("separation",6 if _narrow else 20)
	parent.add_child(row)
	var label := _label(row,caption,15 if tactical else 17)
	label.custom_minimum_size=Vector2(0 if _narrow else 170,0)
	label.add_theme_color_override("font_color",Color("a7b09a") if tactical else InterfaceTheme.MUTED)
	if tactical and mono_font!=null:label.add_theme_font_override("font",mono_font)
	var words := _label(row,_field_text(field,value),16 if tactical else 17)
	words.size_flags_horizontal=Control.SIZE_EXPAND_FILL

func _index_visuals() -> void:
	_visual_paths.clear()
	_visuals_by_name.clear()
	_visuals_indexed=false
	var folder := DirAccess.open(directory)
	if folder==null:
		_visuals_indexed=true
		return
	for group in ["manual_maps","maps","wireframes","models"]:
		for entry in _array(visuals,group):
			if not entry is Dictionary: continue
			for field in ["file","native_file"]:
				var raw = entry.get(field)
				if raw==null: continue
				var fname := str(raw)
				if fname in _visual_paths: continue
				if fname.is_empty() or fname!=fname.get_file() or fname.contains("..") or fname.contains(":") or fname.contains("\\"): continue
				if fname.get_extension().to_lower() not in ["png","svg"]: continue
				if folder.is_link(fname): continue
				var full := directory.path_join(fname)
				if FileAccess.file_exists(full): _visual_paths[fname]=full
			var selected: String = _visual_file(entry)
			var resolved: String = str(_visual_paths.get(selected,"")) if not selected.is_empty() else ""
			var ename := str(entry.get("name",""))
			if not ename.is_empty():
				if not _visuals_by_name.has(ename): _visuals_by_name[ename]=[]
				_visuals_by_name[ename].append({"group":group,"entry":entry,"path":resolved})
	_visuals_indexed=true

func visual_path(file: String) -> String:
	# Only manifest-listed local basenames can reach the image decoder.
	if file.is_empty() or file!=file.get_file() or file.contains("..") or file.contains(":") or file.contains("\\"):return ""
	if file.get_extension().to_lower() not in ["png","svg"]:return ""
	if _visuals_indexed:
		return str(_visual_paths.get(file,""))
	var folder := DirAccess.open(directory)
	if folder==null or folder.is_link(file):return ""
	for group in ["manual_maps","maps","wireframes","models"]:
		for entry in _array(visuals,group):
			if entry is Dictionary and file in [entry.get("file"),entry.get("native_file")]:
				var path := directory.path_join(file)
				return path if FileAccess.file_exists(path) else ""
	return ""

func _visuals(parent: Node, entry_name: String) -> void:
	var items: Array = []
	if _visuals_indexed:
		items = _visuals_by_name.get(entry_name,[])
	else:
		for group in ["manual_maps","maps","wireframes","models"]:
			for entry in _array(visuals,group):
				if not entry is Dictionary or str(entry.get("name",""))!=entry_name:continue
				var file: String = _visual_file(entry)
				var path := visual_path(file) if not file.is_empty() else ""
				items.append({"group":group,"entry":entry,"path":path})
	for item: Dictionary in items:
		var group: String = item.group
		var entry: Dictionary = item.entry
		var path: String = item.path
		if not path.is_empty() and not _failed_visuals.has(path):
			var texture: Texture2D = _textures.get(path)
			if texture==null and _render_sync_budget>0:
				_render_sync_budget-=1
				var image := Image.load_from_file(path)
				if image!=null and not image.is_empty():
					texture=ImageTexture.create_from_image(image)
					_textures[path]=texture
				else:
					_failed_visuals[path]=true
					continue
			var picture := TextureRect.new()
			picture.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
			picture.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
			picture.custom_minimum_size=Vector2(0,420 if group in ["manual_maps","maps"] else 240)
			if texture!=null:
				picture.texture=texture
			parent.add_child(picture)
			var caption := str(entry.get("caption",""))
			var caption_label: Label = _label(parent,caption,15) if not caption.is_empty() else null
			if texture==null:
				_pending_visuals.append({"rect":picture,"caption":caption_label,"path":path})
				set_process(true)

func _section_has_entries() -> bool:
	var section_keys := {
		"Controls":["remaster_controls","keyboard_controls","stations","joystick"],
		"Scenarios":["missions","campaign","training"],
		"Vehicles":["vehicles","other_units_and_objectives"],
		"Weapons":["ammunition_and_armament","anti_tank_guided_weapons"]}
	for key in section_keys.get(section,[]):
		var entries = content.get(key,[])
		if entries is Dictionary:return true
		if entries is Array:
			for entry in entries:
				if entry is Dictionary:return true
	return false

func _count_section_matches(tab: String) -> int:
	if tab == "Credits":
		if credits.is_empty(): return 0
		var found := 0
		var provenance := "Original game by "+str(credits.get("studio","Dynamix"))+"\nPublished by "+str(credits.get("publisher","Electronic Arts"))
		var copyright_text := str(credits.get("copyright","Original game copyright 1988, 1989 Dynamix, Inc."))
		if not tactical or _matches_text(provenance+" "+copyright_text): found += 1
		for row in _array(credits,"rows"):
			if row is Dictionary and (_matches_text(str(row.get("role",""))+" "+_plain(row.get("names",[]))) if tactical else _matches(row)): found += 1
		if (_matches_text("Fan remaster Fan Remastered by Nell Watson Dedicated to David “Ming” Kenny") if tactical else _matches({"name":"Fan Remastered by Nell Watson Dedicated to David Ming Kenny"})): found += 1
		return found
	if content.is_empty(): return 0
	var groups := {
		"Controls":[["remaster_controls","Remaster shortcuts",true],["keyboard_controls","Keyboard controls",true],["stations","Crew stations",false],["joystick","Joystick",false]],
		"Scenarios":[["missions","Scenarios",false],["campaign","Campaign",false],["training","Training",false]],
		"Vehicles":[["vehicles","Vehicles",false],["other_units_and_objectives","Other units and objectives",false]],
		"Weapons":[["ammunition_and_armament","Ammunition and armament",false],["anti_tank_guided_weapons","Guided weapons",false]]}
	var total := 0
	for spec in groups.get(tab, []):
		var entries = content.get(spec[0], [])
		if entries is Dictionary: entries = [entries]
		if not entries is Array: continue
		for entry in entries:
			if entry is Dictionary and _matches(entry, spec[1], spec[2]):
				total += 1
	return total

func _update_other_matches() -> void:
	if other_matches_bar == null: return
	for child in other_matches_bar.get_children():
		if child != other_matches:
			other_matches_bar.remove_child(child)
			child.queue_free()
	var query := search.text.strip_edges() if search else ""
	if not tactical or query.is_empty():
		other_matches_bar.hide()
		return
	var found_any := false
	for tab in SECTIONS:
		if tab == section: continue
		var hits := _count_section_matches(tab)
		if hits > 0:
			found_any = true
			var jump := Button.new()
			jump.text = "%s (%d)" % [tab, hits]
			jump.pressed.connect(func(): show_section(tab, true))
			other_matches_bar.add_child(jump)
	other_matches_bar.visible = found_any

func _render() -> void:
	_pending_visuals.clear()
	set_process(false)
	_render_sync_budget = 2
	for child in body.get_children():
		body.remove_child(child)
		child.queue_free()
	if section=="Service record":
		var hits := _render_record()
		result_count.text="%d matching %s"%[hits,"entry" if hits==1 else "entries"]
		other_matches_bar.hide()
		if hits==0 and not _records.is_empty(): _label(body,"No matching entries. Clear the search to see the full record.")
		return
	if (section!="Credits" and (content.is_empty() or (tactical and not _section_has_entries()))) or (tactical and section=="Credits" and credits.is_empty()):
		result_count.text="Guide data unavailable"
		if other_matches_bar: other_matches_bar.hide()
		_label(body,"The offline guide is missing or unreadable. Reinstall the complete application.")
		return
	var count := 0
	match section:
		"Controls":
			count+=_entries("remaster_controls","Remaster shortcuts",true)
			count+=_entries("keyboard_controls","Keyboard controls",true)
			count+=_entries("stations","Crew stations")
			count+=_entries("joystick","Joystick")
		"Scenarios":
			count+=_entries("missions","Scenarios")
			count+=_entries("campaign","Campaign")
			count+=_entries("training","Training")
		"Vehicles":
			count+=_entries("vehicles","Vehicles")
			count+=_entries("other_units_and_objectives","Other units and objectives")
		"Weapons":
			count+=_entries("ammunition_and_armament","Ammunition and armament")
			count+=_entries("anti_tank_guided_weapons","Guided weapons")
		"Credits":
			var provenance := "Original game by "+str(credits.get("studio","Dynamix"))+"\nPublished by "+str(credits.get("publisher","Electronic Arts"))
			var copyright_text := str(credits.get("copyright","Original game copyright 1988, 1989 Dynamix, Inc."))
			if not tactical or _matches_text(provenance+" "+copyright_text):
				_heading(provenance.get_slice("\n",0))
				var prov_parent: Node = _entry_container() if tactical else body
				_label(prov_parent,provenance.get_slice("\n",1))
				if tactical:
					var copy_lbl := _label(prov_parent,copyright_text,14)
					copy_lbl.add_theme_color_override("font_color",Color("9aa592"))
					if mono_font!=null:copy_lbl.add_theme_font_override("font",mono_font)
					count+=1
			for row in _array(credits,"rows"):
				if row is Dictionary and (_matches_text(str(row.get("role",""))+" "+_plain(row.get("names",[]))) if tactical else _matches(row)):
					count+=1
					var row_parent: Node = _entry_container() if tactical else body
					var role_lbl := _label(row_parent,str(row.get("role","")),21)
					if tactical:role_lbl.add_theme_color_override("font_color",Color("e7b566"))
					_label(row_parent,_plain(row.get("names",[])))
			if not tactical:_label(body,copyright_text,15)
			if (_matches_text("Fan remaster Fan Remastered by Nell Watson Dedicated to David “Ming” Kenny") if tactical else _matches({"name":"Fan Remastered by Nell Watson Dedicated to David Ming Kenny"})):
				_heading("Fan remaster")
				var fan_parent: Node = _entry_container() if tactical else body
				_label(fan_parent,"Fan Remastered by Nell Watson\nDedicated to David “Ming” Kenny")
				count+=1
	if tactical:result_count.text="%d matching %s"%[count,"entry" if count==1 else "entries"]
	_update_other_matches()
	if count==0:_label(body,"No matching entries. Clear the search or choose another section.")
