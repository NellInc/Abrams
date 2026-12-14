extends Control
## Resolution-independent instrument panel; actual buttons retain keyboard focus.
const HeadingFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")
var main: Node3D
var heading_font: Font = HeadingFont
var mono: Font = MonoFont
var cream := Color("e3e4cd")
var muted := Color("9aa592")
var amber := Color("e7b566")
var green := Color("c5e1ac")
var panel := Color(0.055,0.076,0.062,0.94)
var buttons: Array[Dictionary] = []
var _button_styles: Dictionary = {}
var gradient_texture: GradientTexture2D
var top_veil: GradientTexture2D
var bottom_veil: GradientTexture2D
var vignette: GradientTexture2D
var reload_seen := 0
var reload_span := 0
var selected_mission := 0
var _mission_entries: Array = []
var _missions_loaded := false
const STATIONS := ["GUNNER", "COMMANDER", "CUPOLA", "DRIVER"]
const WEAPONS := ["HEAT", "SABOT", "AX", "M240"]
const MISSIONS := [
	{"name":"The Mossel Defense","description":"Soviet forces have broken Allied defenses and approach the Mossel River in successive waves.","primary_objective":"Survive and destroy every attacking Soviet vehicle."},
	{"name":"Siegen Infiltration","description":"Supply convoys from Essen have disappeared near hilly Siegen. Intelligence suggests one or possibly two Soviet bases; Hind sightings remain unconfirmed in the briefing.","primary_objective":"Find and destroy the Soviet base or bases.","hazards":["Hilly terrain permits ground and air ambushes.","Possible Hind helicopters."]},
	{"name":"Nuremberg Highway","description":"An Allied base has lost resupply; two convoys failed to arrive. Intelligence reports heavy ATGW activity in roadside hills.","primary_objective":"Clear all Soviet forces along the highway and reopen the supply route."},
	{"name":"Mass Destruction","description":"Soviet troops approach from north and west, threatening the M1 base near the Emes River.","primary_objective":"Destroy all three nearby enemy bases."},
	{"name":"The Road to Bonn","description":"After Frankfurt falls, Soviet armor moves toward Bonn. The Mainz bridge offers passage across the Rhine around Allied forces at Koblenz.","primary_objective":"Destroy the Mainz bridge.","secondary_objective":"Destroy as much of the Soviet reconnaissance team as possible."},
	{"name":"Hannover Push","description":"Soviet forces have overrun Hannover and amassed weapons and vehicles for an attack toward Cologne. A communications fort lies east of their base.","primary_objective":"Destroy the Soviet base.","secondary_objective":"Find and eliminate the communications fort."},
	{"name":"Convoy","description":"Soviet attacks threaten civilian relief supplies moving through Siegen toward Weller.","primary_objective":"Escort and protect the five-truck convoy until it reaches Allied Base Weller across the Rhine.","restriction":"Protect all five trucks throughout the journey."},
	{"name":"The Mossel Intercept","description":"Damaged Allied vehicles lie west of the player, across the Mossel, after defeating a Soviet reconnaissance group. A powerful Soviet patrol approaches southward along the river.","primary_objective":"Reach the damaged Allied vehicles before the Soviet patrol, then escort them to your base."},
]

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shade := Color(0.014,0.024,0.017)
	gradient_texture = veil([Color(shade,0.92),Color(shade,0.84),Color(shade,0)],[0.0,0.75,1.0],Vector2(0,0),Vector2(1,0))
	top_veil = veil([Color(shade,0.3),Color(shade,0)],[0.0,1.0],Vector2(0,0),Vector2(0,1))
	bottom_veil = veil([Color(shade,0),Color(shade,0.35)],[0.0,1.0],Vector2(0,0),Vector2(0,1))
	vignette = veil([Color(shade,0),Color(shade,0),Color(shade,0.3)],[0.0,0.6,1.0],Vector2(0.5,0.5),Vector2(1.08,1.08))
	vignette.fill = GradientTexture2D.FILL_RADIAL
	resized.connect(_layout_buttons)

func veil(colors: Array, offsets: Array, from: Vector2, to: Vector2) -> GradientTexture2D:
	var texture := GradientTexture2D.new()
	texture.gradient = Gradient.new()
	texture.gradient.colors = PackedColorArray(colors)
	texture.gradient.offsets = PackedFloat32Array(offsets)
	texture.fill_from = from
	texture.fill_to = to
	texture.width = 256
	texture.height = 256
	return texture

func text(at: Vector2, value: String, font_size := 18, color := Color("e3e4cd"), condensed := false) -> void:
	draw_string(heading_font if condensed else mono,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,color)

func line(a: Vector2, b: Vector2, color := Color("505c49"), width := 1.0) -> void:
	draw_line(a,b,color,width,true)

func rect(r: Rect2, color: Color, outline := false) -> void:
	if outline:
		draw_rect(r,color,false,1.0)
	else:
		draw_rect(r,color)

func rebuild_buttons(focus_index: int = 0) -> void:
	for entry in buttons:
		remove_child(entry.node)
		entry.node.queue_free()
	buttons.clear()
	if main.screen == "menu" and main.embedded:
		# The original game's three destinations, in its own menu order. Extras
		# never advances the original game, so M1-Info belongs here.
		button("SCENARIO",Rect2(90,515,420,50),func(): main.game_selected.emit("scenario"))
		button("CAMPAIGN",Rect2(90,573,420,50),func(): main.game_selected.emit("campaign"))
		button("M1-INFO",Rect2(90,631,420,50),func(): main.game_selected.emit("info"))
		button("SETTINGS",Rect2(90,689,420,50),func(): main.settings_selected.emit())
		button("EXTRAS",Rect2(90,747,420,50),func(): main.set_screen("extras"))
		button("QUIT",Rect2(90,805,420,50),main.request_quit)
	elif main.screen == "extras" and main.embedded:
		button("COMPARE ARTWORK",Rect2(90,573,420,54),main.open_artwork)
		button("MISSION GUIDE",Rect2(90,635,420,54),main.open_mission_guide)
		button("MAIN MENU",Rect2(90,697,420,54),func(): main.set_screen("menu"))
	elif main.screen in ["menu","extras"]:
		button("PRACTICE RANGE",Rect2(90,515,420,54),main.start_range)
		button("COMPARE ARTWORK",Rect2(90,577,420,54),main.open_artwork)
		button("PRACTICE CONTROLS",Rect2(90,639,420,54),func(): main.set_screen("manual"))
		button("MISSION GUIDE",Rect2(90,701,420,54),main.open_mission_guide)
		if main.embedded: button("MAIN MENU",Rect2(90,763,420,54),func(): main.set_screen("menu"))
	elif main.screen == "manual":
		button("EXTRAS  [ESC]",Rect2(90,780,420,54),func(): main.set_screen("extras" if main.embedded else "menu"))
	elif main.screen == "record":
		var missions := _missions()
		selected_mission = clampi(selected_mission,0,maxi(missions.size()-1,0))
		for i in range(missions.size()):
			var idx := i
			var title := "%02d  %s" % [i+1, str(missions[i].get("name","")).to_upper()]
			button(title,Rect2(90,260+i*58,420,48),func(): selected_mission = idx; queue_redraw(),true,16)
		button("EXTRAS  [ESC]",Rect2(90,780,420,54),func(): main.set_screen("extras" if main.embedded else "menu"))
	elif main.paused:
		button("RESUME",Rect2(556,236,488,50),func(): main.paused=false; rebuild_buttons())
		button("SAVE RANGE STATE",Rect2(556,296,488,50),main.save_range)
		button("RESTORE RANGE STATE",Rect2(556,356,488,50),main.load_range)
		button("VOICE: " + ("ON" if main.sound.voice_enabled else "OFF"),Rect2(556,416,238,48),func(): main.sound.voice_enabled = not main.sound.voice_enabled; main.sound.voice.stop(); rebuild_buttons(3))
		button("CAPTIONS: " + ("ON" if main.subtitles else "OFF"),Rect2(806,416,238,48),func(): main.subtitles = not main.subtitles; rebuild_buttons(4))
		button("CAMERA MOTION: " + ("OFF" if main.reduced_motion else "ON"),Rect2(556,474,488,48),func(): main.reduced_motion = not main.reduced_motion; rebuild_buttons(5))
		button("SOUND: " + ("OFF" if main.sound.muted else "ON"),Rect2(556,532,488,48),func(): main.sound.muted = not main.sound.muted; main.sound.stop_all(); rebuild_buttons(6))
		if main.embedded:
			button("EXTRAS",Rect2(556,608,238,52),func(): main.set_screen("extras"))
			button("MAIN MENU",Rect2(806,608,238,52),func(): main.set_screen("menu"))
		else:
			button("MAIN MENU",Rect2(556,608,488,52),func(): main.set_screen("menu"))
	elif main.sim.status != "active":
		button("RESTART RANGE",Rect2(556,540,488,56),main.start_range)
		if main.embedded:
			button("EXTRAS",Rect2(556,610,238,56),func(): main.set_screen("extras"))
			button("MAIN MENU",Rect2(806,610,238,56),func(): main.set_screen("menu"))
		else:
			button("MAIN MENU",Rect2(556,610,488,56),func(): main.set_screen("menu"))
	elif main.screen == "range":
		# Non-focusable HUD controls keep Space/Enter free for gunnery while giving
		# an immediate clickable path to the controls overlay and pause/exit menu.
		button("CONTROLS [H]",Rect2(1214,22,162,44),func(): main.show_help = not main.show_help,false,14)
		button("MENU [ESC]",Rect2(1388,22,160,44),func(): main.paused = true; main.commands.clear(); main.sound.stop_all(); rebuild_buttons(),false,14)
	_layout_buttons()
	if focus_index >= 0 and focus_index < buttons.size() and buttons[focus_index].node.focus_mode != Control.FOCUS_NONE:
		buttons[focus_index].node.grab_focus()
	else:
		for entry in buttons:
			if entry.node.focus_mode != Control.FOCUS_NONE:
				entry.node.grab_focus()
				break

func button(label: String, area: Rect2, action: Callable, focusable := true, font_size := 18) -> void:
	var b := Button.new()
	b.text = label
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	if not focusable:
		b.focus_mode = Control.FOCUS_NONE
	b.add_theme_font_override("font",mono)
	b.add_theme_font_size_override("font_size",font_size)
	b.add_theme_color_override("font_color",cream)
	b.add_theme_color_override("font_hover_color",amber)
	b.add_theme_color_override("font_pressed_color",Color("0c160e"))
	b.add_theme_color_override("font_focus_color",amber)
	b.add_theme_color_override("font_hover_pressed_color",Color("0c160e"))
	if _button_styles.is_empty():
		for state in ["normal","hover","pressed","focus"]:
			# Recessed M1A1 armor-glass console row; backlit amber spine marks focus/hover cleanly.
			var style := StyleBoxFlat.new()
			style.bg_color = Color(0.036,0.054,0.042,0.76)
			style.border_color = Color(0.46,0.55,0.42,0.44)
			style.border_width_top = 1
			style.border_width_bottom = 1
			style.border_width_right = 1
			style.border_width_left = 3
			style.content_margin_left = 18
			style.content_margin_right = 16
			style.corner_radius_top_right = 3
			style.corner_radius_bottom_right = 3
			style.shadow_color = Color(0.0,0.0,0.0,0.42)
			style.shadow_size = 3
			style.shadow_offset = Vector2(0,2)
			if state == "hover":
				style.bg_color = Color(0.16,0.125,0.055,0.84)
				style.border_color = amber
				style.border_width_left = 5
				style.shadow_color = Color(amber,0.22)
				style.shadow_size = 5
			elif state == "pressed":
				style.bg_color = amber
				style.border_color = amber
				style.border_width_left = 5
				style.shadow_size = 0
			elif state == "focus":
				# Godot draws focus over the pressed style. Preserve its fill
				# so dark pressed text never lands on a dark amber panel.
				style.draw_center = false
				style.border_color = amber
				style.set_border_width_all(1)
				style.border_width_left = 5
				style.shadow_color = Color(amber,0.24)
				style.shadow_size = 6
			_button_styles[state] = style
		# Held under the pointer keeps the pressed amber, matching its dark text.
		_button_styles["hover_pressed"] = _button_styles["pressed"]
	for state in _button_styles:
		b.add_theme_stylebox_override(state,_button_styles[state])
	b.pressed.connect(action)
	if main.screen in ["menu","extras","manual","record"]:
		b.focus_entered.connect(_accent_row.bind(b))
		b.mouse_entered.connect(_accent_row.bind(b))
	b.mouse_entered.connect(func(): main.sound.play("switch"))
	add_child(b)
	buttons.append({"node":b,"rect":area,"font_size":font_size})

func _accent_row(row: Button) -> void:
	if main.reduced_motion or not row.is_visible_in_tree(): return
	var prior := row.get_meta("accent_tween") as Tween if row.has_meta("accent_tween") else null
	if prior != null and prior.is_valid(): prior.kill()
	var pulse := row.create_tween()
	row.set_meta("accent_tween",pulse)
	pulse.tween_property(row,"self_modulate",Color.WHITE,0.18).from(Color(1.25,1.18,1.06)).set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)

func _layout_buttons() -> void:
	var factor := size / Vector2(1600,900)
	var uniform := minf(factor.x,factor.y)
	for entry in buttons:
		var b: Button = entry.node
		b.position = entry.rect.position*factor
		b.size = entry.rect.size*factor
		var base_size: int = int(entry.get("font_size",18))
		var title_row: bool = main.screen in ["menu","extras"]
		var fs := maxi(12 if title_row else 10,int(round(float(base_size)*uniform)) if title_row else int(floor(float(base_size)*uniform)))
		var pad: float = b.get_theme_stylebox("normal").get_minimum_size().x
		while fs > 10 and mono.get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x + pad > b.size.x:
			fs -= 1
		b.add_theme_font_size_override("font_size",fs)

func _draw() -> void:
	if size.x <= 0.0 or size.y <= 0.0: return
	draw_set_transform(Vector2.ZERO,0,size/Vector2(1600,900))
	match main.screen:
		"menu", "extras": _menu()
		"manual": _manual()
		"record": _record()
		"range": _instruments()
	if main.notice_time > 0:
		var notice_y := 610.0 if (main.screen == "range" and not main.paused and main.sim.status == "active" and main.subtitles and main.subtitle_time > 0) else (668.0 if (main.screen == "range" and not main.paused and main.sim.status == "active") else 740.0)
		rect(Rect2(430,notice_y,740,46),panel)
		text(Vector2(452,notice_y+30.0),main.notice,16,amber)

func _page_header(kicker: String, title: String, description: String) -> void:
	rect(Rect2(0,0,1600,900),Color(0.034,0.051,0.04,0.96))
	text(Vector2(90,67),"ABRAMS  /  " + kicker,16,amber)
	line(Vector2(90,88),Vector2(1510,88))
	text(Vector2(86,173),title,68,cream,true)
	text(Vector2(90,213),description,16,muted)

func _menu() -> void:
	# Graduated legibility veils darken the title column only and leave the tank, smoke and
	# dust to the right as the cover photograph has them; no hard bands.
	draw_texture_rect(vignette,Rect2(0,0,1600,900),false)
	draw_texture_rect(gradient_texture,Rect2(0,0,610,900),false)
	draw_texture_rect(top_veil,Rect2(0,0,1600,120),false)
	draw_texture_rect(bottom_veil,Rect2(0,760,1600,140),false)
	rect(Rect2(90,198,8,8),amber)
	text(Vector2(108,212),"M1A1  /  MAIN BATTLE TANK",18,amber)
	# Warm edge light ties the printed title to the fire behind it.
	text(Vector2(85,355),"ABRAMS",154,Color(0,0,0,0.38),true)
	text(Vector2(82,352),"ABRAMS",154,Color(amber,0.48),true)
	text(Vector2(81,350),"ABRAMS",154,cream,true)
	text(Vector2(92,412),"B A T T L E   T A N K",32,Color(0,0,0,0.35),true)
	text(Vector2(91,410),"B A T T L E   T A N K",32,cream,true)
	text(Vector2(91,452),"F A N   R E M A S T E R",22,Color(0,0,0,0.35),true)
	text(Vector2(90,450),"F A N   R E M A S T E R",22,amber,true)
	line(Vector2(356,443),Vector2(510,443),Color(amber,0.35),1)

	if main.screen == "extras" or not main.embedded:
		text(Vector2(90,488),"EXTRAS",22,amber,true)

func _manual() -> void:
	_page_header("PRACTICE RANGE","CONTROLS","")
	var columns := [90,580,1080]
	var labels := ["01   CREW STATIONS","02   GUNNERY","03   DRIVING & SYSTEMS"]
	for i in range(3):
		text(Vector2(columns[i],280),labels[i],20,amber,true)
		line(Vector2(columns[i],298),Vector2(columns[i]+410,298))
	var station_lines := [["F1","Gunner: sight, target and fire"],["F2","Commander: survey the field"],["F3","Cupola: elevated observation"],["F4","Driver: low hull view"],["F7-F10","Commander scan: 0 / 90 / 180 / 270"],["ESC","Pause and range settings"],["H","Show the controls overlay"]]
	var gun_lines := [["1 / 2 / 3","HEAT / SABOT / AX"],["M","Fire machine gun directly"],["ENTER","Select a target in the sight"],["L","Lock selected target"],["SPACE","Fire selected main round"],["A","Align turret with hull"],["Z / T","1x / 3x / 10x; thermal"]]
	var system_lines := [["ARROWS","Drive or rotate turret"],["C","Hull / turret control"],["R","Radio report"],["S","Deploy smoke"],["D","Damage panel"],["F5","Sound on / off"],["Q","Open pause / return menu"]]
	var groups := [station_lines,gun_lines,system_lines]
	for column in range(3):
		for row in range(groups[column].size()):
			var pair: Array = groups[column][row]
			var y := 344+row*49
			text(Vector2(columns[column],y),pair[0],16,cream)
			text(Vector2(columns[column],y+21),pair[1],13,muted)
	line(Vector2(90,710),Vector2(1510,710))
	text(Vector2(90,745),"RANGE DRILL: Enter, L, Space. Select the next target and choose the appropriate ammunition.",16,green)

func _missions() -> Array:
	if not _missions_loaded:
		_missions_loaded = true
		var base := "/" if OS.has_feature("web") else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
		var path := base.path_join("docs/player-reference/manual-content.json")
		if FileAccess.file_exists(path):
			var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(path))
			if parsed is Dictionary and parsed.get("missions") is Array:
				var filtered: Array = []
				for item in parsed.missions:
					if item is Dictionary: filtered.append(item)
				if not filtered.is_empty():
					_mission_entries = filtered
	return _mission_entries if not _mission_entries.is_empty() else MISSIONS

func _wrapped_text(at: Vector2, value: String, max_width: float, font_size: int, color: Color, line_height: float) -> float:
	var y := at.y
	var words := value.split(" ",false)
	var line_text := ""
	for word in words:
		var candidate := word if line_text.is_empty() else line_text + " " + word
		if mono.get_string_size(candidate,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size).x > max_width and not line_text.is_empty():
			text(Vector2(at.x,y),line_text,font_size,color)
			y += line_height
			line_text = word
		else:
			line_text = candidate
	if not line_text.is_empty():
		text(Vector2(at.x,y),line_text,font_size,color)
		y += line_height
	return y

func _record() -> void:
	_page_header("MISSION GUIDE","ORIGINAL MISSIONS","Select a mission to inspect its original DOS manual briefing, objectives and hazards.")
	var missions := _missions()
	if missions.is_empty(): return
	var idx := clampi(selected_mission,0,missions.size()-1)
	var entry: Dictionary = missions[idx]
	rect(Rect2(556,260,954,574),panel)
	rect(Rect2(556,260,954,574),Color(0.54,0.6,0.47,0.32),true)
	text(Vector2(592,312),"MISSION %02d" % (idx+1),16,amber)
	var pages: PackedStringArray = []
	var page_refs: Variant = entry.get("page_refs",[])
	if page_refs is Array:
		for p in page_refs:
			if p is Dictionary:
				var printed: Variant = p.get("printed_page")
				if printed is int or (printed is float and is_finite(printed)):
					pages.append(str(int(printed)))
	if not pages.is_empty():
		text(Vector2(1290,312),"MANUAL P. " + ", ".join(pages),14,muted)
	text(Vector2(592,366),str(entry.get("name","")).to_upper(),44,cream,true)
	line(Vector2(592,384),Vector2(1474,384),amber)
	var y := 424.0
	text(Vector2(592,y),"SITUATION",15,amber)
	y = _wrapped_text(Vector2(592,y+26),str(entry.get("description","")),880.0,16,cream,25.0) + 18.0
	if entry.has("primary_objective"):
		text(Vector2(592,y),"PRIMARY OBJECTIVE",15,amber)
		y = _wrapped_text(Vector2(592,y+26),str(entry.primary_objective),880.0,16,green,25.0) + 18.0
	if entry.has("secondary_objective") and entry.secondary_objective != null:
		text(Vector2(592,y),"SECONDARY OBJECTIVE",15,amber)
		y = _wrapped_text(Vector2(592,y+26),str(entry.secondary_objective),880.0,16,cream,25.0) + 18.0
	if entry.has("restriction") and entry.restriction != null:
		text(Vector2(592,y),"RESTRICTION",15,amber)
		y = _wrapped_text(Vector2(592,y+26),str(entry.restriction),880.0,16,amber,25.0) + 18.0
	if entry.has("hazards") and entry.hazards is Array and not entry.hazards.is_empty():
		text(Vector2(592,y),"HAZARDS",15,amber)
		var hazards: PackedStringArray = []
		for h in entry.hazards: hazards.append(str(h))
		y = _wrapped_text(Vector2(592,y+26)," ".join(hazards),880.0,16,cream,25.0) + 18.0
	if entry.has("loadout") and entry.loadout != null and y < 760.0:
		text(Vector2(592,y),"LOADOUT",15,amber)
		_wrapped_text(Vector2(592,y+26),str(entry.loadout),880.0,14,muted,22.0)

func _instruments() -> void:
	var sim = main.sim
	var optic: bool = sim.station <= 1
	var tint := Color("1b2a19") if not sim.thermal else Color("ecffe6")
	if sim.thermal and optic:
		rect(Rect2(0,0,1600,900),Color(0.1,0.23,0.08,0.24))
	# Periscope frame keeps the original instrument-centric character at any resolution.
	rect(Rect2(0,0,1600,88),panel)
	rect(Rect2(0,730,1600,170),panel)
	rect(Rect2(0,88,52,642),panel)
	rect(Rect2(1548,88,52,642),panel)
	line(Vector2(52,88),Vector2(1548,88),muted)
	line(Vector2(52,730),Vector2(1548,730),muted)
	text(Vector2(80,39),"M1A1  /  " + STATIONS[sim.station],23,cream,true)
	text(Vector2(80,66),"PRACTICE RANGE",13,amber)
	text(Vector2(1134,52),"%02d:%02d" % [sim.elapsed_ticks/3600,(sim.elapsed_ticks/60)%60],24,cream)
	_compass()
	if optic:
		_reticle(tint)
	elif sim.station == 3:
		# Driver sees through three narrow periscopes.
		rect(Rect2(52,88,1496,190),panel)
		rect(Rect2(52,575,1496,155),panel)
		rect(Rect2(490,278,26,298),panel)
		rect(Rect2(1084,278,26,298),panel)
		text(Vector2(80,689),"DRIVER PERISCOPE   /   HULL BEARING",17,muted)
	else:
		text(Vector2(85,122),"CUPOLA   /   OBSERVATION",15,muted)
		line(Vector2(785,450),Vector2(815,450),tint)
		line(Vector2(800,435),Vector2(800,465),tint)
	if sim.selected_target >= 0 and optic:
		var target: Dictionary = sim.targets[sim.selected_target]
		var at := Vector3(target.pos.x,1.8,target.pos.y)
		if not main.camera.is_position_behind(at):
			var p: Vector2 = main.camera.unproject_position(at)*Vector2(1600,900)/size
			if Rect2(72,100,1456,605).has_point(p):
				draw_rect(Rect2(p-Vector2(26,21),Vector2(52,42)),halo_for(tint),false,3.0)
				rect(Rect2(p-Vector2(26,21),Vector2(52,42)),tint,true)
				optic_text(p+Vector2(34,-15),"LOCK" if sim.locked else "SELECT",13,tint)
				optic_text(p+Vector2(34,8),"%04d M" % int(sim.pos.distance_to(target.pos)),13,tint)
	# Bottom instrument strip.
	for x in [334,642,1000,1288]:
		line(Vector2(x,752),Vector2(x,837))
	text(Vector2(82,766),"SPEED / KM/H",13,muted)
	text(Vector2(78,821),"%02d" % int(absf(sim.speed)*3.6),55,cream,true)
	text(Vector2(178,798),"HULL" if sim.control_hull else "TURRET",22,amber,true)
	text(Vector2(178,822),"C  SWITCH CONTROL",11,muted)
	text(Vector2(363,766),"READY ROUNDS",13,muted)
	for i in range(3):
		var color: Color = amber if sim.weapon == i else muted
		text(Vector2(363+i*86,797),WEAPONS[i],16,color,true)
		text(Vector2(363+i*86,827),"%02d" % int(sim.ammo[i]),26,color,true)
	text(Vector2(674,766),"WEAPON SYSTEM",13,muted)
	text(Vector2(674,808),WEAPONS[sim.weapon],36,cream,true)
	var ready: bool = (sim.mg_cooldown_ticks == 0) if sim.weapon == 3 else (sim.reload_ticks == 0)
	var empty: bool = int(sim.ammo[sim.weapon]) <= 0
	text(Vector2(804,803),"EMPTY" if empty else "READY" if ready else "LOADING",22,amber if empty or not ready else green,true)
	var main_loaded := reload_fraction(sim.reload_ticks)
	var loaded := 1.0 - clampf(float(sim.mg_cooldown_ticks)/float(sim.rules.reload_ticks[3]),0,1) if sim.weapon == 3 else main_loaded
	if empty: loaded = 0.0
	rect(Rect2(805,816,153,3),Color("3b4536"))
	rect(Rect2(805,816,153*loaded,3),green)
	text(Vector2(1028,766),"SYSTEMS",13,muted)
	text(Vector2(1028,799),"FUEL   %03d GAL" % int(sim.fuel),16,cream)
	text(Vector2(1028,823),"HULL   %03d %%" % int(sim.hull),16,cream)
	text(Vector2(1318,766),"M240 / SMOKE",13,muted)
	text(Vector2(1318,814),"%02d / %d" % [sim.ammo[3],sim.smoke_count],36,cream,true)
	line(Vector2(80,846),Vector2(1520,846))
	text(Vector2(80,879),"F1 GUNNER    F2 COMMANDER    F3 CUPOLA    F4 DRIVER",13,muted)
	text(Vector2(929,879),"ENTER SELECT   L LOCK   SPACE FIRE   Z ZOOM",13,amber)
	if sim.station == 1:
		_commander_map()
	if main.subtitles and main.subtitle_time > 0:
		rect(Rect2(280,663,1040,45),Color(0.025,0.04,0.025,0.88))
		text(Vector2(302,693),main.subtitle,17,cream)
	if main.show_damage:
		rect(Rect2(104,130,430,220),panel)
		text(Vector2(128,172),"VEHICLE STATUS",30,amber,true)
		text(Vector2(128,212),"HULL INTEGRITY   %03d %%" % int(sim.hull),16,cream)
		text(Vector2(128,244),"FUEL             %03d GAL" % int(sim.fuel),16,cream)
		text(Vector2(128,277),"Practice targets do not return fire.",13,muted)
		text(Vector2(128,310),"D  CLOSE",13,amber)
	if main.show_help:
		rect(Rect2(980,115,535,302),panel)
		text(Vector2(1004,154),"RANGE CONTROLS",29,amber,true)
		var rows := ["ARROWS drive / turn    C hull / turret","1 HEAT   2 SABOT   3 AX   M machine gun","ENTER select   L lock   SPACE fire","A align   T thermal   Z zoom","S smoke   R radio   D damage","F1-F4 stations   F7-F10 scan   H close"]
		for i in range(rows.size()):
			text(Vector2(1004,195+i*34),rows[i],14,cream)
	if main.paused:
		_pause()
	elif sim.status != "active":
		_debrief()

# Loaded fraction of the main-gun reload in progress. A rise in reload ticks marks a new shot, whose length
# is the span; weapon changes mid-reload therefore cannot mix up divisors (AX reloads 300 ticks, HEAT/SABOT 240).
## A restored reload has no observed start; it is shown against the selected round's full reload.
func resume_reload(ticks: int, span: int) -> void:
	reload_seen = ticks
	reload_span = maxi(span, ticks)

func reload_fraction(ticks: int) -> float:
	if ticks > reload_seen or reload_span < ticks:
		reload_span = ticks
	reload_seen = ticks
	return 1.0 - clampf(float(ticks)/float(maxi(reload_span,1)),0,1)

func _compass() -> void:
	var bearing: float = fposmod(-rad_to_deg(main.view_bearing()),360.0)
	for i in range(-4,5):
		var degrees := int(round(bearing/10.0))*10 + i*10
		var x := 800.0+(degrees-bearing)*7
		line(Vector2(x,48),Vector2(x,57),muted)
		text(Vector2(x-13,35),"%03d" % posmod(degrees,360),13,muted)
	draw_colored_polygon(PackedVector2Array([Vector2(793,66),Vector2(807,66),Vector2(800,56)]),amber)
	text(Vector2(772,81),"%03d" % posmod(int(bearing),360),16,amber)

func _reticle(tint: Color) -> void:
	var center := Vector2(800,450)
	# Horizontal stadia leave the target center unobstructed.
	optic_line(center+Vector2(-230,0),center+Vector2(-28,0),tint)
	optic_line(center+Vector2(28,0),center+Vector2(230,0),tint)
	optic_line(center+Vector2(0,-110),center+Vector2(0,-26),tint)
	optic_line(center+Vector2(0,24),center+Vector2(0,120),tint)
	for i in [-4,-3,-2,-1,1,2,3,4]:
		var x := float(i)*48
		optic_line(center+Vector2(x,-7),center+Vector2(x,7),tint)
		optic_text(center+Vector2(x-5,26),str(absi(i)*5),11,tint)
	for i in range(1,5):
		optic_line(center+Vector2(-7,i*24),center+Vector2(7,i*24),tint)
	draw_circle(center,3,halo_for(tint))
	draw_circle(center,2,tint)
	optic_text(Vector2(87,125),"GPS   /   " + ("THERMAL" if main.sim.thermal else "DAY OPTIC"),15,tint)
	optic_text(Vector2(1390,125),["1X","3X","10X"][main.sim.zoom_level] if main.sim.station == 0 else "WIDE",15,tint)
	optic_text(Vector2(88,637),"TADS  " + ("LOCKED" if main.sim.locked else "SEARCH"),15,tint)
	optic_text(Vector2(1240,637),"%s  %02d" % [WEAPONS[main.sim.weapon], main.sim.ammo[main.sim.weapon]],18,tint)

# A faint contrasting halo keeps optic ink legible over both bright sky and dark meadow.
func halo_for(tint: Color) -> Color:
	return Color(0.94,0.93,0.84,0.42) if tint.get_luminance() < 0.5 else Color(0.02,0.04,0.02,0.5)

func optic_line(a: Vector2, b: Vector2, tint: Color) -> void:
	line(a,b,halo_for(tint),3.0)
	line(a,b,tint)

func optic_text(at: Vector2, value: String, font_size: int, tint: Color) -> void:
	draw_string_outline(mono,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,3,halo_for(tint))
	text(at,value,font_size,tint)

func _commander_map() -> void:
	var area := Rect2(88,138,440,430) if not main.map_overview else Rect2(410,115,780,590)
	rect(area,panel)
	text(area.position+Vector2(24,36),"RANGE MAP  /  Z " + ("CLOSE" if main.map_overview else "OVERVIEW"),18,amber,true)
	var inner := Rect2(area.position+Vector2(24,65),area.size-Vector2(48,88))
	for i in range(9):
		line(inner.position+Vector2(inner.size.x*i/8,0),inner.position+Vector2(inner.size.x*i/8,inner.size.y),Color("35452e"))
		line(inner.position+Vector2(0,inner.size.y*i/8),inner.position+Vector2(inner.size.x,inner.size.y*i/8),Color("35452e"))
	# Overview shows the whole drivable range (padded bounds); close keeps the target-lane window.
	var b: Array = main.sim.range_data.bounds
	var extent := Rect2(b[0]-100,b[2]-100,b[1]-b[0]+200,b[3]-b[2]+200) if main.map_overview else Rect2(-450,-1400,900,1750)
	for target in main.sim.targets:
		var p: Vector2 = map_point(target.pos,inner,extent)
		draw_circle(p,5.0,amber if target.alive else muted)
		if extent.has_point(target.pos):
			text(p+Vector2(10,4),target.name,12,cream)
	var pos: Vector2 = main.sim.pos
	var p: Vector2 = map_point(pos,inner,extent)
	draw_circle(p,6.0,green)
	if extent.has_point(pos):
		line(p,p+Vector2(-sin(main.sim.heading),-cos(main.sim.heading))*22,green,2)
		text(p+Vector2(11,4),"M1",12,green)
	else:
		# Off-map: pin the marker to the edge and point it towards the tank.
		var outward: Vector2 = (pos-extent.get_center()).normalized()
		line(p,p+outward*16,green,2)
		text(p+Vector2(-16,-12) if p.y > inner.get_center().y else p+Vector2(-16,22),"M1",12,green)

# World x/z to map point, clamped onto the map edge when outside the shown extent.
static func map_point(world: Vector2, inner: Rect2, extent: Rect2) -> Vector2:
	var p: Vector2 = inner.position+(world-extent.position)/extent.size*inner.size
	return Vector2(clampf(p.x,inner.position.x,inner.end.x),clampf(p.y,inner.position.y,inner.end.y))

func _pause() -> void:
	rect(Rect2(0,0,1600,900),Color(0.01,0.018,0.012,0.80))
	rect(Rect2(516,128,568,566),panel)
	rect(Rect2(516,128,568,566),Color(0.54,0.6,0.47,0.32),true)
	text(Vector2(556,198),"EXERCISE PAUSED",47,cream,true)
	line(Vector2(556,214),Vector2(1044,214),amber)

func _debrief() -> void:
	rect(Rect2(0,0,1600,900),Color(0.01,0.018,0.012,0.86))
	text(Vector2(580,250),"RANGE DEBRIEF",18,amber)
	text(Vector2(580,326),"EXERCISE COMPLETE" if main.sim.status == "won" else "EXERCISE ENDED",52,cream,true)
	line(Vector2(580,356),Vector2(1020,356))
	text(Vector2(580,399),"ROUNDS FIRED      %03d" % main.shots,19,cream)
	text(Vector2(580,438),"HITS REGISTERED   %03d" % main.hit_count,19,cream)
	text(Vector2(580,484),"Calibration results, not campaign scoring.",14,muted)
