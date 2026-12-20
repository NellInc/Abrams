extends Control
## Resolution-independent instrument panel; actual buttons retain keyboard focus.
const Keyboard = preload("res://scripts/pc_keyboard.gd")
const FieldTheme = preload("res://scripts/pc_interface_theme.gd")
const FieldPanel = preload("res://scripts/pc_tactical_panel.gd")
const Chrome = preload("res://scripts/pc_tactical_chrome.gd")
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
var menu_well: GradientTexture2D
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
	var shade := FieldTheme.INK
	gradient_texture = veil([Color(shade,0.95),Color(shade,0.74),Color(shade,0)],[0.0,0.57,1.0],Vector2(0,0),Vector2(1,0))
	menu_well = veil([Color(shade,0.91),Color(shade,0.85),Color(shade,0.0)],[0.0,0.49,1.0],Vector2(0.14,0.87),Vector2(0.99,0.87))
	menu_well.fill = GradientTexture2D.FILL_RADIAL
	top_veil = veil([Color(shade,0.3),Color(shade,0)],[0.0,1.0],Vector2(0,0),Vector2(0,1))
	bottom_veil = veil([Color(shade,0),Color(shade,0.35)],[0.0,1.0],Vector2(0,0),Vector2(0,1))
	vignette = veil([Color(shade,0),Color(shade,0),Color(shade,0.3)],[0.0,0.6,1.0],Vector2(0.5,0.5),Vector2(1.08,1.08))
	vignette.fill = GradientTexture2D.FILL_RADIAL
	if _jacket == null: _jacket = _print_jacket()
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
	var tactical: bool = main.screen == "range" and not main.reference_range
	var field_menu: bool = main.screen != "range"
	cream = FieldTheme.TEXT if field_menu else Color("e3e4cd")
	amber = FieldTheme.ACCENT if field_menu else Color("e7b566")
	muted = Chrome.MUTED if tactical else (FieldTheme.MUTED if field_menu else Color("9aa592"))
	green = Chrome.TacticalInstruments.GREEN if tactical else Color("c5e1ac")
	texture_filter = TEXTURE_FILTER_LINEAR_WITH_MIPMAPS if tactical or main.screen in ["menu","extras"] else TEXTURE_FILTER_PARENT_NODE
	for entry in buttons:
		remove_child(entry.node)
		entry.node.queue_free()
	buttons.clear()
	if main.screen == "menu" and main.embedded:
		button("SCENARIO",Rect2(90,515,420,44),func(): main.game_selected.emit("scenario"))
		button("CAMPAIGN",Rect2(90,565,420,44),func(): main.game_selected.emit("campaign"))
		button("PRACTICE RANGE",Rect2(90,615,420,44),main.start_range)
		button("M1-INFO",Rect2(90,665,420,44),func(): main.game_selected.emit("info"))
		button("SETTINGS",Rect2(90,715,420,44),func(): main.settings_selected.emit())
		button("EXTRAS",Rect2(90,765,420,44),func(): main.set_screen("extras"))
		button("QUIT",Rect2(90,815,420,44),main.request_quit)
	elif main.screen == "extras" and main.embedded:
		button("COMPARE ARTWORK",Rect2(90,573,420,54),main.open_artwork)
		button("MISSION GUIDE",Rect2(90,635,420,54),main.open_mission_guide)
		if main.service_record_available:
			button("SERVICE RECORD",Rect2(90,697,420,54),func(): main.service_record_selected.emit())
		button("MAIN MENU",Rect2(90,759 if main.service_record_available else 697,420,54),func(): main.set_screen("menu"))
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
		button("CAMERA MOTION: " + ("OFF" if main.reduced_motion else "ON"),Rect2(556,474,488,48),_toggle_motion)
		button("SOUND: " + ("OFF" if main.sound.muted else "ON"),Rect2(556,532,488,48),func(): main.sound.muted = not main.sound.muted; main.sound.stop_all(); rebuild_buttons(6))
		if main.embedded:
			button("EXTRAS",Rect2(556,608,238,52),func(): main.set_screen("extras"))
			button("MAIN MENU",Rect2(806,608,238,52),func(): main.set_screen("menu"))
		else:
			button("MAIN MENU",Rect2(556,608,488,52),func(): main.set_screen("menu"))
	elif main.sim.status != "active":
		button("RESTART RANGE",Rect2(556,540,488,56),main.start_range)
		if main.embedded:
			button("SCENARIO",Rect2(556,610,238,56),func(): main.set_screen("menu"); main.game_selected.emit("scenario"))
			button("EXTRAS",Rect2(556,676,488,48),func(): main.set_screen("extras"))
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
	var title_row: bool = main.screen in ["menu","extras"]
	if title_row: font_size = 25
	b.add_theme_font_override("font",heading_font if title_row else mono)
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
			style.bg_color = Color(FieldTheme.INK,0.88)
			style.border_color = Color(FieldTheme.BRASS,0.55)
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
				style.bg_color = Color("263c32")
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
	if title_row:
		# A solid brass selection survives smoke, firelight and reduced motion.
		b.add_theme_stylebox_override("focus",_button_styles.pressed)
		b.add_theme_color_override("font_focus_color",FieldTheme.INK)
		b.focus_entered.connect(_title_focus.bind(b,true))
		b.focus_exited.connect(_title_focus.bind(b,false))
		b.draw.connect(_title_pointer.bind(b))
	b.pressed.connect(action)
	if main.screen in ["menu","extras","manual","record"]:
		b.focus_entered.connect(_accent_row.bind(b))
		b.mouse_entered.connect(_accent_row.bind(b))
	b.mouse_entered.connect(func(): main.sound.play("switch"))
	add_child(b)
	buttons.append({"node":b,"rect":area,"font_size":font_size})

func _title_focus(row: Button, active: bool) -> void:
	row.add_theme_color_override("font_hover_color",FieldTheme.INK if active else FieldTheme.ACCENT)
	row.queue_redraw()

func _title_pointer(row: Button) -> void:
	if not row.has_focus(): return
	var mid := Vector2(row.size.x-16,row.size.y*0.5)
	var r := clampf(row.size.y*0.15,3.0,8.0)
	row.draw_polyline(PackedVector2Array([mid-Vector2(r,r),mid,mid+Vector2(-r,r)]),FieldTheme.INK,2.0,true)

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
		while fs > 10 and b.get_theme_font("font").get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,fs).x + pad > b.size.x:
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
	rect(Rect2(0,0,1600,900),Color(FieldTheme.INK,0.97))
	FieldTheme.registration(self,Rect2(32,28,1536,844),36,FieldTheme.BRASS)
	text(Vector2(90,67),"ABRAMS  /  " + kicker,16,amber)
	line(Vector2(90,88),Vector2(1510,88))
	text(Vector2(86,173),title,68,cream,true)
	text(Vector2(90,213),description,16,muted)

# Letter the menu at the proportions of the restored jacket. The tall, split
# stencil in the middle and the short, solid slab in the two mastheads are
# separate cuts. These are outlines, so the live sky shows through the type.
const _SLAB := {
	"A":"M0 100V82Q5 82 6 76L26 0H70L92 76Q94 82 100 82V100H56V82Q65 82 61 72H34Q30 82 38 82V100Z M36 57H56L46 24Z",
	"B":"M0 0H49Q98 0 98 24Q98 42 77 48Q100 51 100 74Q100 100 50 100H0V82Q6 82 6 76V24Q6 18 0 18Z M37 19V39H45Q63 39 63 29Q63 19 45 19Z M37 57V81H46Q63 81 63 69Q63 57 45 57Z",
	"R":"M0 0H51Q97 0 97 26Q97 45 80 51Q95 54 95 66V76Q95 82 100 82V100H66Q61 99 61 90V71Q61 61 48 61H40V76Q40 82 47 82V100H0V82Q7 82 7 76V24Q7 18 0 18Z M40 19V43H48Q63 43 63 31Q63 19 47 19Z",
	"M":"M0 0H38L50 49L64 0H100V18Q94 18 94 24V76Q94 82 100 82V100H62V82Q70 82 70 76V35L53 100H43L25 35V76Q25 82 31 82V100H0V82Q6 82 6 76V24Q6 18 0 18Z",
	"S":"M93 31H60V26Q60 18 48 18Q36 18 36 27C36 42 100 31 100 69C100 107 37 108 1 90V65H36V72Q36 82 50 82Q64 82 64 73C64 55 0 66 0 29C0 -3 52 -8 93 9Z",
	"F":"M0 0H50V82H58V100H0V82Q7 82 7 76V24Q7 18 0 18Z M55 0H100V32H75Q75 18 55 18Z M55 40H82V57H55Z",
	"E":"M0 0H49V100H0V82Q8 82 8 76V24Q8 18 0 18Z M54 0H100V31H76Q76 18 54 18Z M54 40H80V57H54Z M54 82Q76 82 76 69H100V100H54Z",
	"N":"M0 0H38L94 81V100H65L14 21Q12 17 0 17Z M9 24L34 64V76Q34 82 40 82V100H0V82Q9 82 9 76Z M62 0H100V18Q94 18 94 24V69L69 34V24Q69 18 62 18Z",
	"T":"M31 0H69V77Q69 82 77 82V100H23V82Q31 82 31 77Z M0 0H26V18Q23 18 23 24V37H0Z M74 0H100V37H77V24Q77 18 74 18Z",
}

const _STENCIL := {
	"E":"M0 0H41V100H0V84Q8 84 8 77V23Q8 16 0 16Z M47 0H100V30H70Q70 18 47 18Z M47 40H81V58H47Z M47 82Q70 82 70 70H100V100H47Z",
	"T":"M35 0H65V76Q65 82 72 82V100H28V82Q35 82 35 76Z M0 0H30V20Q24 20 24 27V40H0Z M70 0H100V40H76V27Q76 20 70 20Z",
	"B":"M0 0H38V100H0V84Q7 84 7 77V23Q7 16 0 16Z M44 0H61Q98 0 98 25Q98 45 76 48Q100 51 100 74Q100 100 60 100H44V81H51Q70 81 70 68Q70 56 51 56H44V40H50Q68 40 68 29Q68 18 50 18H44Z",
	"A":"M0 100V84Q5 84 8 77L27 0H71L93 77Q95 84 100 84V100H56V84Q64 84 61 77L60 72H41L44 58H57L46 25L32 76Q30 84 40 84V100Z",
	"L":"M0 0H49V16Q42 16 42 23V100H0V84Q8 84 8 77V23Q8 16 0 16Z M49 82Q71 82 71 72V57H100V100H49Z",
	"K":"M0 0H46V17Q39 17 39 24V76Q39 83 46 83V100H0V83Q7 83 7 76V24Q7 17 0 17Z M61 0H96V18Q93 18 90 22L70 45L93 79Q96 83 100 83V100H59V83Q59 78 55 72L46 59V37L58 24Q61 21 61 17Z",
	"N":"M0 0H32L94 94V100H66L15 20Q12 16 0 16Z M6 20L33 57V77Q33 83 40 83V100H0V83Q6 83 6 77Z M60 0H100V16Q94 16 94 23V83L67 45V23Q67 16 60 16Z",
}

const _SANS := {
	"B":"M0 0H72Q96 0 96 25Q96 41 84 47Q100 50 100 72Q100 100 74 100H0Z M19 18V40H65Q77 40 77 29Q77 18 65 18Z M19 57V82H66Q80 82 80 69Q80 57 66 57Z",
	"Y":"M0 0H24L50 42L76 0H100L59 60V100H41V60Z",
	"D":"M0 0H51C116 0 116 100 51 100H0Z M19 18V82H49C90 82 90 18 49 18Z",
	"N":"M0 100V0H15L82 66V0H100V100H85L18 34V100Z",
	"A":"M0 100L41 0H59L100 100H80L71 78H29L20 100Z M36 60H64L50 23Z",
	"M":"M0 100V0H16L50 57L84 0H100V100H83V36L51 86H49L17 36V100Z",
	"I":"M0 0H100V100H0Z",
	"X":"M0 0H24L50 36L76 0H100L62 49L100 100H76L50 63L24 100H0L38 49Z",
}

static var _jacket: ImageTexture

static func _type_line(letters: String, cuts: Dictionary, spans: Array, y: int, height: int) -> String:
	var paths := ""
	for i in letters.length():
		paths += '<path transform="translate(%d %d) scale(%.3f %.3f)" d="%s"/>' % [
			spans[2*i],y,spans[2*i+1]*0.01,height*0.01,cuts[letters[i]]]
	return paths

# One transparent print, shared across resizes and menu re-entry.
static func _print_jacket() -> ImageTexture:
	var title := _type_line("ABRAMS",_SLAB,[274,54,364,53,457,53,549,53,640,70,751,48],61,74)
	var middle := _type_line("BATTLE",_STENCIL,[274,92,369,94,454,95,522,95,623,84,712,86],193,91)
	middle += _type_line("TANK",_STENCIL,[274,134,397,131,533,132,675,128],294,113)
	var credit := _type_line("BYDYNAMIX",_SANS,[434,16,452,18,481,18,500,18,520,17,539,20,561,19,584,4,590,20],423,16)
	var fan := _type_line("FANREMASTER",_SLAB,[266,44,306,50,359,48,430,46,480,40,524,59,586,48,637,35,675,42,720,40,764,46],473,56)
	var svg := """<svg xmlns="http://www.w3.org/2000/svg" width="640" height="480" viewBox="218 57 640 480">
	<defs><linearGradient id="ivory" x2="0" y2="1"><stop stop-color="#fff0dc"/><stop offset="1" stop-color="#ffe9d2"/></linearGradient></defs>
	<g fill-rule="evenodd">
	<path fill="#ffb800" d="M220 77H855L836 119H239Z M251 145H825L818 158H257Z M261 165H815L808 180H268Z"/>
	<circle cx="536" cy="162.5" r="20.5"/><path fill="#fffefa" d="M536 145L540 157H553L542 165L546 178L536 170L526 178L530 165L519 157H532Z"/>
	<g fill="#140b09" transform="translate(5 0)">%s</g><g fill="#130b09" transform="translate(3 2)">%s</g>
	<g fill="url(#ivory)">%s%s%s</g><g fill="#ffc10a" stroke="#ffc10a" stroke-width="1.8">%s</g></g></svg>""" % [title,fan,title,middle,fan,credit]
	var ink := Image.new()
	if ink.load_svg_from_string(svg,3.0) != OK: return null
	ink.generate_mipmaps()
	return ImageTexture.create_from_image(ink)

func _sight_marks() -> void:
	# Keep the framing fixed in screen space, independent of the animated rig.
	FieldTheme.registration(self,Rect2(21,20,1558,860),36,Color(FieldTheme.ACCENT,0.82))
	for tick in range(-8,9):
		var y := 450.0 + tick * 16.0
		var length := 20 if tick == 0 else (12 if tick % 4 == 0 else 6)
		line(Vector2(1579-length,y),Vector2(1579,y),Color(FieldTheme.ACCENT,0.78),1.6)
	var cy := 543.0 if main.screen == "extras" and main.embedded else 487.0
	if not main.embedded: return # Standalone practice uses this space for its Extras heading.
	for side in [-1,1]:
		line(Vector2(300+side*22,cy),Vector2(300+side*210,cy),FieldTheme.BRASS,1.6)
		line(Vector2(300+side*22,cy+5),Vector2(300+side*80,cy+5),FieldTheme.BRASS)
	var star := PackedVector2Array()
	for i in 10:
		star.append(Vector2(300,cy)+Vector2.UP.rotated(i*PI/5.0)*(13 if i%2==0 else 5.5))
	draw_colored_polygon(star,FieldTheme.ACCENT)

func _menu() -> void:
	# Graduated legibility veils darken the title column only and leave the tank, smoke and
	# dust to the right as the cover photograph has them; no hard bands.
	draw_texture_rect(vignette,Rect2(0,0,1600,900),false)
	var aspect := (size.x/1600.0)/(size.y/900.0)
	# The photograph is anchored right. Lift the imprint off the pack
	# at 4:3, and preserve circular type details on ultrawide displays.
	var narrow := smoothstep(0.0,0.25,1.0-aspect)
	# Once the crew sits under the imprint, keep the ink wash off their faces.
	var wash := smoothstep(0.56,0.75,aspect)
	draw_texture_rect(gradient_texture,Rect2(0,0,680-214*narrow,900),false,Color(1,1,1,wash))
	draw_texture_rect(menu_well,Rect2(0,280,710,650),false)
	draw_texture_rect(top_veil,Rect2(0,0,1600,120),false)
	draw_texture_rect(bottom_veil,Rect2(0,760,1600,140),false)
	_sight_marks()
	# On a taller display the lettering clears the entire moving pack,
	# including the part of the stroke that swings towards the menu.
	var tall := clampf((0.75-aspect)*2.79,0.0,0.303)
	var rise := 18.0*smoothstep(0.0,0.05,1.0-aspect)*(1.0-narrow)
	var centre := Vector2(300,268-rise)-Vector2(56,74)*narrow-Vector2(225,240)*tall
	var dims := Vector2(504.0/maxf(1.0,aspect),378.0*minf(1.0,aspect))*(1.0-0.128*narrow-tall)
	var label := "M1A1  /  MAIN BATTLE TANK"
	var label_size := clampi(ceili(18000.0/size.x),18,24)
	var half_width := mono.get_string_size(label,HORIZONTAL_ALIGNMENT_LEFT,-1,label_size).x*0.5
	centre.x = maxf(centre.x,half_width+26.0)
	var print_box := Rect2(centre-0.5*dims,dims)
	text(Vector2(centre.x-half_width,print_box.position.y-21),label,label_size,FieldTheme.ACCENT)
	if _jacket:
		var scale_px := dims.x*size.x/(1600.0*640.0)
		if 16.0*scale_px >= 10.0:
			draw_texture_rect(_jacket,print_box,false)
		else:
			# Retain the byline in the open strip between the display
			# lines. At VGA scale it would otherwise be four pixels tall.
			var unit := dims/Vector2(640,480)
			var tex := _jacket.get_size()/Vector2(640,480)
			for crop: Rect2 in [Rect2(0,0,640,356),Rect2(0,399,640,81)]:
				draw_texture_rect_region(_jacket,Rect2(print_box.position+crop.position*unit,crop.size*unit),Rect2(crop.position*tex,crop.size*tex))
			var by := Rect2(211,362,187,24)
			var extent := by.size*unit*minf(2.1,10.0/(16.0*scale_px))
			draw_texture_rect_region(_jacket,Rect2(centre+Vector2(-13,137)*unit-0.5*extent,extent),Rect2(by.position*tex,by.size*tex))
	else:
		# Readable on builds without the SVG module.
		text(Vector2(81,350),"ABRAMS",154,cream,true)
		text(Vector2(91,410),"B A T T L E   T A N K",32,cream,true)
		text(Vector2(90,450),"F A N   R E M A S T E R",22,amber,true)

	if main.screen == "menu" and main.embedded:
		var hints := ["Choose mission, time and skill.", "Assigned missions. Results recorded.", "Four stationary targets. Separate save."]
		for i in mini(3,buttons.size()):
			if buttons[i].node.has_focus():
				text(Vector2(90,496),hints[i],17,cream)
	elif main.screen == "extras" and main.embedded:
		text(Vector2(90,506),"EXTRAS",30,amber,true)
	elif not main.embedded:
		text(Vector2(90,492),"EXTRAS",26,amber,true)
		line(Vector2(198,482),Vector2(510,482),FieldTheme.BRASS,1.6)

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
	text(Vector2(90,745),"G   Guided drills     Enter   Select     L   Track     Space   Fire when ON AIM and READY",16,green)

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

func _toggle_motion() -> void:
	if main.embedded: main.motion_requested.emit(not main.reduced_motion)
	else: main.reduced_motion = not main.reduced_motion
	rebuild_buttons(5)

func _range_housing(station: int) -> void:
	# PC chrome IDs start at one. Keep range readings inside their own wells.
	FieldPanel.optic(self,Rect2(52,88,1496,642))
	if station == 2: FieldPanel.region(self,"cupola",Rect2(0,0,1600,68),Rect2(0,34,1672,77))
	if station == 3: FieldPanel.region(self,"driver",Rect2(0,0,1600,68),Rect2(0,35,1672,86))
	FieldPanel.plate(self,Rect2(0,743,1600,108))
	for box in [Rect2(58,749,268,89),Rect2(342,749,292,89),Rect2(650,749,342,89),Rect2(1008,749,272,89),Rect2(1296,749,246,89)]:
		FieldPanel.recess(self,box)
	FieldPanel.footer(self,station+1)
	FieldPanel.side_rail(self,Rect2(0,743,51,108))
	FieldPanel.side_rail(self,Rect2(1549,743,51,108))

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
	if not main.reference_range: _range_housing(sim.station)
	text(Vector2(80,39),"M1A1  /  " + STATIONS[sim.station],23,cream,true)
	text(Vector2(80,66),"PRACTICE RANGE   G  " + ("FREE PRACTICE" if main.coach.guided else "GUIDED DRILLS"),13,amber)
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
		if not main.reference_range:
			FieldPanel.region(self,"driver",Rect2(52,575,1496,155),Rect2(0,760,1672,134))
			for pane in [Rect2(52,278,438,297),Rect2(516,278,568,297),Rect2(1110,278,438,297)]:
				FieldPanel.bezel(self,pane,12)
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
				optic_text(p+Vector2(34,-15),main.coach.sight(sim),13,tint)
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
	if main.reference_range:
		rect(Rect2(805,816,153,3),Color("3b4536"))
		rect(Rect2(805,816,153*loaded,3),green)
	else:
		var stroke := maxf(1.0,1600.0/maxf(size.x,1.0))
		for i in 15:
			var lit := i < floori(loaded*15.0)
			Chrome.TacticalInstruments.paint_segment(self,Rect2(805+i*10,815,7,7),green if lit else Color("13241a"),lit,stroke,stroke)
	text(Vector2(1028,766),"SYSTEMS",13,muted)
	text(Vector2(1028,799),"FUEL   %03d GAL" % int(sim.fuel),16,cream)
	text(Vector2(1028,823),"HULL   %03d %%" % int(sim.hull),16,cream)
	text(Vector2(1318,766),"M240 / SMOKE",13,muted)
	text(Vector2(1318,814),"%02d / %d" % [sim.ammo[3],sim.smoke_count],36,cream,true)
	line(Vector2(80,846),Vector2(1520,846))
	if main.reference_range and not main.large_commands:
		text(Vector2(80,879),"F1 GUNNER    F2 COMMANDER    F3 CUPOLA    F4 DRIVER",13,muted)
		text(Vector2(929,879),"ENTER SELECT   L LOCK   SPACE FIRE   Z ZOOM",13,amber)
	else:
		var scale_factor := maxf(0.01,minf(size.x/1600.0,size.y/900.0))
		var x := 72.0
		for i in STATIONS.size():
			x += Chrome.keycap(self,mono,Vector2(x,881),"F"+str(i+1),STATIONS[i],sim.station==i,22 if main.large_commands else 17,false,scale_factor)
		x = 968.0
		for item in Chrome.COMMANDS[sim.station+1]:
			var key: String = Keyboard.brake_label() if item[0] == "KP5" else item[0]
			x += Chrome.keycap(self,mono,Vector2(x,881),key,item[1],false,22 if main.large_commands else 16,true,scale_factor)
	if sim.station == 1:
		_commander_map()
	if main.subtitles and main.subtitle_time > 0:
		rect(Rect2(280,663,1040,45),Color(0.025,0.04,0.025,0.88))
		text(Vector2(302,693),main.subtitle,24 if main.large_captions else 17,cream)
	if main.coach.guided:
		rect(Rect2(280,90,1040,38),panel)
		text(Vector2(302,116),main.coach.prompt(sim),20 if main.large_commands else 17,cream)
	if main.show_damage:
		rect(Rect2(104,130,430,220),panel)
		text(Vector2(128,172),"VEHICLE STATUS",30,amber,true)
		text(Vector2(128,212),"HULL INTEGRITY   %03d %%" % int(sim.hull),16,cream)
		text(Vector2(128,244),"FUEL             %03d GAL" % int(sim.fuel),16,cream)
		text(Vector2(128,277),"Practice targets do not return fire.",13,muted)
		text(Vector2(128,310),"D  CLOSE",13,amber)
	if main.show_help:
		rect(Rect2(980,132,535,342),panel)
		text(Vector2(1004,168),"RANGE CONTROLS",29,amber,true)
		var rows := ["ARROWS drive / turn    C hull / turret","1 HEAT   2 SABOT   3 AX   M machine gun","ENTER select   L lock   SPACE fire","A align   T thermal   Z zoom","S smoke   R radio   D damage","F1-F4 stations   F7-F10 scan   H close","G drills   KP5 brake   Alternate " + (Keyboard.brake_label() if Keyboard.alternate_brake else "off")]
		for i in range(rows.size()):
			text(Vector2(1004,205+i*34),rows[i],14,cream)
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
	optic_text(Vector2(88,637),"TADS  " + main.coach.sight(main.sim) + ("  " + str(main.sim.targets[main.sim.selected_target].name) if main.sim.selected_target >= 0 else ""),15,tint)
	optic_text(Vector2(1240,637),"%s  %02d" % [WEAPONS[main.sim.weapon], main.sim.ammo[main.sim.weapon]],18,tint)

# A faint contrasting halo keeps optic ink legible over both bright sky and dark meadow.
func halo_for(tint: Color) -> Color:
	return Color(0.94,0.93,0.84,0.42) if tint.get_luminance() < 0.5 else Color(0.02,0.04,0.02,0.5)

func optic_line(a: Vector2, b: Vector2, tint: Color) -> void:
	if main.reference_range:
		line(a,b,halo_for(tint),3.0)
		line(a,b,tint)
		return
	# A one-unit line straddling two pixels nearly vanishes at compact sizes.
	# Size across the stroke only, keeping the endpoints and sight gap fixed.
	var scale_across := size.x/1600.0 if a.x==b.x else size.y/900.0
	var core := maxf(1.35,1.8/scale_across)
	var edge := halo_for(tint)
	edge.a = 0.76
	line(a,b,edge,core+maxf(2.0,2.0/scale_across))
	line(a,b,tint,core)

func optic_text(at: Vector2, value: String, font_size: int, tint: Color) -> void:
	draw_string_outline(mono,at,value,HORIZONTAL_ALIGNMENT_LEFT,-1,font_size,3,halo_for(tint))
	text(at,value,font_size,tint)

func _commander_map() -> void:
	var area := Rect2(88,138,440,430) if not main.map_overview else Rect2(410,132 if main.coach.guided else 115,780,570 if main.coach.guided else 590)
	rect(area,panel)
	text(area.position+Vector2(24,36),"RANGE MAP  /  Z " + ("CLOSE" if main.map_overview else "OVERVIEW"),18,amber,true)
	var inner := Rect2(area.position+Vector2(24,65),area.size-Vector2(48,88))
	for i in range(9):
		line(inner.position+Vector2(inner.size.x*i/8,0),inner.position+Vector2(inner.size.x*i/8,inner.size.y),Color("35452e"))
		line(inner.position+Vector2(0,inner.size.y*i/8),inner.position+Vector2(inner.size.x,inner.size.y*i/8),Color("35452e"))
	# Overview shows the whole drivable range (padded bounds); close keeps the target-lane window.
	var b: Array = main.sim.range_data.bounds
	var extent := Rect2(b[0]-100,b[2]-100,b[1]-b[0]+200,b[3]-b[2]+200) if main.map_overview else Rect2(-450,-1400,900,1750)
	# Ground lane and the four stake pairs from landscape.gd.
	line(map_point(Vector2(0,200),inner,extent),map_point(Vector2(0,-1800),inner,extent),muted,2)
	for z in [-80,-160,-260,-400]:
		for x in [-30,30]:
			draw_circle(map_point(Vector2(x,z),inner,extent),2,cream)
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
	FieldTheme.registration(self,Rect2(516,128,568,566),24,FieldTheme.ACCENT)
	text(Vector2(556,198),"EXERCISE PAUSED",47,cream,true)
	line(Vector2(556,214),Vector2(1044,214),amber)

func _debrief() -> void:
	rect(Rect2(0,0,1600,900),Color(0.01,0.018,0.012,0.86))
	var coach = main.coach
	var result: Array = coach.outcome(main.sim)
	text(Vector2(556,219),"RANGE DEBRIEF",18,amber)
	text(Vector2(556,283),str(result[0]).to_upper(),42,cream,true)
	line(Vector2(556,310),Vector2(1044,310))
	text(Vector2(556,348),"WEAPON            SHOTS      HITS",18,muted)
	text(Vector2(556,385),"MAIN GUN            %03d       %03d" % [main.shots-coach.mg_shots-coach.legacy_shots,main.hit_count-coach.mg_hits-coach.legacy_hits],18,cream)
	text(Vector2(556,419),"M240                %03d       %03d" % [coach.mg_shots,coach.mg_hits],18,cream)
	if coach.legacy_shots:
		text(Vector2(556,453),"OLDER SAVE (MIXED)  %03d       %03d" % [coach.legacy_shots,coach.legacy_hits],18,muted)
	_wrapped_text(Vector2(556,489),result[1],488,16,amber,24)
