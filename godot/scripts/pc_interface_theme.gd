extends RefCounted
## Presentation-only glass surfaces. No blur passes or per-frame processing.
const INK := Color("0c1513")
const TEXT := Color("fff5df")
const MUTED := Color("c9cec3")
const ACCENT := Color("f0c57c")
const BRASS := Color("a58a59")
const SURFACE := Color("15241f")
const HeadingFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")

static var _slider_grabbers: Dictionary = {}
static var _checkbox_icons: Dictionary = {}

# Corner marks from the trailer plate. Decorations never receive focus or input.
static func registration(canvas: CanvasItem, box: Rect2, length: float, tint: Color) -> void:
	for corner in [Vector2.ZERO,Vector2.RIGHT,Vector2.DOWN,Vector2.ONE]:
		var point: Vector2 = box.position + box.size * corner
		var arm: Vector2 = (Vector2.ONE - 2.0 * corner) * length
		canvas.draw_line(point,point+Vector2(arm.x,0),tint,2.0,true)
		canvas.draw_line(point,point+Vector2(0,arm.y),tint,2.0,true)

static func surface(opacity: float = 0.94) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=Color(INK,opacity)
	style.set_corner_radius_all(2)
	style.set_border_width_all(1)
	style.border_color=Color(BRASS,0.76)
	style.content_margin_left=18; style.content_margin_right=18
	style.content_margin_top=14; style.content_margin_bottom=14
	style.shadow_color=Color(0,0,0,0.36)
	style.shadow_size=8; style.shadow_offset=Vector2(0,4)
	return style

static func card_style(opacity: float = 0.94, compact: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=Color(SURFACE,opacity)
	style.border_color=Color(BRASS,0.58)
	style.set_border_width_all(1)
	style.border_width_top=2
	style.set_corner_radius_all(2)
	style.content_margin_left=14 if compact else 20
	style.content_margin_right=14 if compact else 20
	style.content_margin_top=12 if compact else 16
	style.content_margin_bottom=12 if compact else 16
	style.shadow_color=Color(0,0,0,0.28)
	style.shadow_size=5; style.shadow_offset=Vector2(0,3)
	return style

static func reference_card_style(narrow: bool = false) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=Color(SURFACE,0.95)
	style.border_color=Color(BRASS,0.58)
	style.set_border_width_all(1)
	style.border_width_left=3
	style.set_corner_radius_all(2)
	style.content_margin_left=10 if narrow else 14
	style.content_margin_right=10 if narrow else 14
	style.content_margin_top=9 if narrow else 11
	style.content_margin_bottom=9 if narrow else 11
	return style

static func _armor_button(state: String) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color=Color(INK,0.94)
	style.border_color=Color(BRASS,0.58)
	style.set_border_width_all(1)
	style.border_width_left=3
	style.set_corner_radius_all(2)
	style.content_margin_left=16; style.content_margin_right=16
	style.content_margin_top=9; style.content_margin_bottom=9
	style.shadow_color=Color(0,0,0,0.32)
	style.shadow_size=3; style.shadow_offset=Vector2(0,2)
	if state=="hover":
		style.bg_color=Color(0.16,0.13,0.06,0.94)
		style.border_color=ACCENT
		style.border_width_left=4
		style.shadow_color=Color(ACCENT,0.18)
		style.shadow_size=4
	elif state=="pressed":
		style.bg_color=Color(0.21,0.165,0.07,0.96)
		style.border_color=ACCENT
		style.border_width_left=4
		style.shadow_size=0
	elif state=="hover_pressed":
		style.bg_color=Color(0.25,0.195,0.08,0.98)
		style.border_color=ACCENT
		style.border_width_left=4
		style.shadow_size=0
	elif state=="disabled":
		style.bg_color=Color(0.045,0.068,0.052,0.68)
		style.border_color=Color(0.32,0.40,0.31,0.30)
		style.border_width_left=2
		style.shadow_size=0
	elif state=="focus":
		style.bg_color=Color.TRANSPARENT
		style.draw_center=false
		style.border_color=ACCENT
		style.set_border_width_all(2)
		style.border_width_left=5
		style.shadow_color=Color(ACCENT,0.16)
		style.shadow_offset=Vector2.ZERO
		style.shadow_size=4
	return style

static func _make_slider_grabber(fill: Color, rim: Color, notch: Color) -> ImageTexture:
	var img := Image.create_empty(14,18,false,Image.FORMAT_RGBA8)
	img.fill(Color(0,0,0,0))
	for y in range(1,17):
		for x in range(1,13):
			var edge := (x==1 or x==12 or y==1 or y==16)
			if (x==1 or x==12) and (y==1 or y==16):
				continue
			img.set_pixel(x,y,rim if edge else fill)
	for y in range(5,13):
		img.set_pixel(6,y,notch)
		img.set_pixel(7,y,notch)
	return ImageTexture.create_from_image(img)

static func _grabber_icon(kind: String) -> ImageTexture:
	if _slider_grabbers.is_empty():
		_slider_grabbers["grabber"]=_make_slider_grabber(Color("2b3d2d"),Color("c7a05a"),ACCENT)
		_slider_grabbers["grabber_highlight"]=_make_slider_grabber(ACCENT,Color("f7dfb0"),Color("141d15"))
		_slider_grabbers["grabber_disabled"]=_make_slider_grabber(Color("1b251d"),Color("455346"),Color("566355"))
	return _slider_grabbers[kind]

static func style_scrollbar(target: Theme) -> void:
	for state in ["scroll","grabber","grabber_highlight","grabber_pressed"]:
		var bar := StyleBoxFlat.new()
		if state=="grabber_pressed":
			bar.bg_color=ACCENT
		elif state=="grabber_highlight":
			bar.bg_color=Color("b89452")
		elif state=="grabber":
			bar.bg_color=Color("596c53")
		else:
			bar.bg_color=Color("09130d")
		bar.set_corner_radius_all(3)
		bar.content_margin_left=6; bar.content_margin_right=6
		bar.content_margin_top=8; bar.content_margin_bottom=8
		target.set_stylebox(state,"VScrollBar",bar)

static func _make_checkbox_icon(checked: bool, disabled: bool) -> ImageTexture:
	var img := Image.create_empty(18,18,false,Image.FORMAT_RGBA8)
	img.fill(Color(0,0,0,0))
	var fill := Color("19241c") if disabled else (ACCENT if checked else Color("0a110d"))
	var rim := Color("435144") if disabled else (Color("f7dfb0") if checked else Color("7d9174"))
	var inner_rim := Color("243026") if disabled else (Color("c89342") if checked else Color("2a3a2c"))
	for y in range(1,17):
		for x in range(1,17):
			if (x==1 or x==16) and (y==1 or y==16): continue
			var outer := (x==1 or x==16 or y==1 or y==16)
			var inner := (x==2 or x==15 or y==2 or y==15)
			img.set_pixel(x,y,rim if outer else (inner_rim if inner else fill))
	if checked:
		var mark := Color("59675a") if disabled else Color("0c160e")
		var pts := [
			Vector2i(4,9),Vector2i(5,10),Vector2i(6,11),Vector2i(7,12),
			Vector2i(8,11),Vector2i(9,10),Vector2i(10,9),Vector2i(11,8),Vector2i(12,7),Vector2i(13,6),
			Vector2i(4,10),Vector2i(5,11),Vector2i(6,12),Vector2i(7,13),
			Vector2i(8,12),Vector2i(9,11),Vector2i(10,10),Vector2i(11,9),Vector2i(12,8),Vector2i(13,7)
		]
		for pt: Vector2i in pts:
			img.set_pixel(pt.x,pt.y,mark)
	return ImageTexture.create_from_image(img)

static func _checkbox_icon(kind: String) -> ImageTexture:
	if _checkbox_icons.is_empty():
		_checkbox_icons["unchecked"]=_make_checkbox_icon(false,false)
		_checkbox_icons["checked"]=_make_checkbox_icon(true,false)
		_checkbox_icons["unchecked_disabled"]=_make_checkbox_icon(false,true)
		_checkbox_icons["checked_disabled"]=_make_checkbox_icon(true,true)
	return _checkbox_icons[kind]

## Gives the game's window the approved icon where the stock engine would show
## its own logo (Windows, Linux). macOS keeps the bundle icon (the app, or the
## checkout wrapper from tools/dev_app_icon.sh), which is conformed to the system
## outline; kits without branding art and headless runs do nothing.
static func apply_window_icon(directory: String) -> bool:
	if OS.get_name()=="macOS" or OS.has_feature("web") or not DisplayServer.has_feature(DisplayServer.FEATURE_ICON):
		return false
	var path := directory.path_join("branding/abrams-icon.png")
	if not FileAccess.file_exists(path):
		return false
	var image := Image.load_from_file(path)
	if image==null or image.is_empty():
		return false
	image.resize(256,256,Image.INTERPOLATE_LANCZOS)
	DisplayServer.set_icon(image)
	return true

static func frontdoor_theme() -> Theme:
	var theme := build()
	style_scrollbar(theme)
	for type in ["Button","OptionButton","PopupMenu","CheckBox","CheckButton","ProgressBar"]:
		theme.set_font("font",type,MonoFont)
	for kind in ["unchecked","checked","unchecked_disabled","checked_disabled"]:
		theme.set_icon(kind,"CheckBox",_checkbox_icon(kind))
	return theme

static func build() -> Theme:
	var theme := Theme.new()
	theme.default_font_size=16
	for type in ["Label","Button","LinkButton","PopupMenu","LineEdit","OptionButton","CheckBox","CheckButton"]:
		theme.set_color("font_color",type,TEXT)
		theme.set_color("font_hover_color",type,ACCENT if type in ["Button","OptionButton","CheckBox","CheckButton"] else TEXT)
		theme.set_color("font_focus_color",type,ACCENT if type in ["Button","OptionButton","CheckBox","CheckButton"] else TEXT)
	for type in ["Button","OptionButton","CheckBox","CheckButton"]:
		theme.set_color("font_disabled_color",type,Color("707b6b"))
		theme.set_color("font_pressed_color",type,ACCENT if type in ["Button","OptionButton"] else TEXT)
		theme.set_color("font_hover_pressed_color",type,ACCENT)
	theme.set_color("font_disabled_color","PopupMenu",Color("7e8a78"))
	theme.set_font("font","PopupMenu",MonoFont)
	theme.set_font("title_font","Window",HeadingFont)
	theme.set_color("font_color","LinkButton",ACCENT)
	theme.set_color("font_hover_color","LinkButton",Color("f4d08c"))
	theme.set_stylebox("panel","PopupMenu",surface())
	theme.set_stylebox("panel","AcceptDialog",surface())
	theme.set_stylebox("panel","PanelContainer",surface(0.90))
	for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
		var style := _armor_button(state)
		theme.set_stylebox(state,"Button",style)
		theme.set_stylebox(state,"OptionButton",style.duplicate())
	theme.set_constant("arrow_margin","OptionButton",10)
	for type in ["CheckBox","CheckButton"]:
		theme.set_constant("h_separation",type,10)
		for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
			var box := StyleBoxFlat.new()
			box.bg_color=Color(0.14,0.12,0.06,0.42) if state in ["hover","hover_pressed"] else Color.TRANSPARENT
			box.border_color=ACCENT if state=="focus" else Color(0.45,0.55,0.42,0.34) if state in ["hover","hover_pressed"] else Color.TRANSPARENT
			box.set_border_width_all(1 if state in ["hover","hover_pressed","focus"] else 0)
			box.set_corner_radius_all(2)
			box.content_margin_left=8; box.content_margin_right=8
			box.content_margin_top=6; box.content_margin_bottom=6
			theme.set_stylebox(state,type,box)
	# Tactical recessed olive rail with warm amber active fill for HSlider.
	var trough := StyleBoxFlat.new()
	trough.bg_color=Color("08110c")
	trough.border_color=Color("3d523e")
	trough.set_border_width_all(1)
	trough.set_corner_radius_all(3)
	trough.content_margin_top=4; trough.content_margin_bottom=4
	var fill := StyleBoxFlat.new()
	fill.bg_color=Color("d9ad6b")
	fill.border_color=ACCENT
	fill.set_border_width_all(1)
	fill.set_corner_radius_all(3)
	fill.content_margin_top=4; fill.content_margin_bottom=4
	var fill_hi := fill.duplicate() as StyleBoxFlat
	fill_hi.bg_color=ACCENT
	fill_hi.border_color=Color("f6d89c")
	theme.set_stylebox("slider","HSlider",trough)
	theme.set_stylebox("grabber_area","HSlider",fill)
	theme.set_stylebox("grabber_area_highlight","HSlider",fill_hi)
	for kind in ["grabber","grabber_highlight","grabber_disabled"]:
		theme.set_icon(kind,"HSlider",_grabber_icon(kind))
	# Recessed ProgressBar with amber progress fill.
	var prog_bg := StyleBoxFlat.new()
	prog_bg.bg_color=Color("08110c")
	prog_bg.border_color=Color("415542")
	prog_bg.set_border_width_all(1)
	prog_bg.set_corner_radius_all(3)
	var prog_fill := StyleBoxFlat.new()
	prog_fill.bg_color=ACCENT
	prog_fill.border_color=Color("f6d89c")
	prog_fill.border_width_top=1
	prog_fill.set_corner_radius_all(2)
	theme.set_stylebox("background","ProgressBar",prog_bg)
	theme.set_stylebox("fill","ProgressBar",prog_fill)
	theme.set_color("font_color","ProgressBar",TEXT)
	var rule := StyleBoxLine.new()
	rule.color=Color(BRASS,0.46); rule.thickness=1
	rule.content_margin_top=4; rule.content_margin_bottom=4
	theme.set_stylebox("separator","HSeparator",rule)
	return theme

static func reference_theme(tactical: bool) -> Theme:
	var result := build()
	if not tactical:return result
	var cream := TEXT
	var amber := Color("e7b566")
	var muted := Color("a7b09a")
	var heading := HeadingFont
	for type in ["Label","Button","LineEdit"]:
		result.set_color("font_color",type,cream)
	result.set_color("default_color","RichTextLabel",cream)
	for type in ["Button","LineEdit"]:
		result.set_font_size("font_size",type,18)
		result.set_color("font_selected_color",type,cream)
	result.set_font("font","Button",heading)
	result.set_font("font","LineEdit",MonoFont)
	result.set_font_size("font_size","Button",20)
	for state in ["normal","hover","pressed","hover_pressed","disabled","focus"]:
		var box := StyleBoxFlat.new()
		box.bg_color=Color("292313") if state in ["pressed","hover_pressed"] else Color("233424") if state=="hover" else SURFACE
		box.border_color=amber if state in ["hover","pressed","hover_pressed","focus"] else Color("4f6653")
		box.set_border_width_all(1)
		box.border_width_left=3 if state in ["pressed","hover_pressed","hover","focus"] else 2
		box.set_corner_radius_all(2)
		box.content_margin_left=14;box.content_margin_right=14
		box.content_margin_top=8;box.content_margin_bottom=8
		if state=="focus":
			box.bg_color=Color.TRANSPARENT
			box.set_border_width_all(2)
			box.border_width_left=3
		result.set_stylebox(state,"Button",box)
	for state in ["normal","focus"]:
		var field := StyleBoxFlat.new()
		field.bg_color=Color("0a140f")
		field.border_color=amber if state=="focus" else Color("4e6451")
		field.set_border_width_all(1)
		field.border_width_left=3 if state=="focus" else 2
		field.set_corner_radius_all(2)
		field.content_margin_left=14;field.content_margin_right=14
		field.content_margin_top=8;field.content_margin_bottom=8
		result.set_stylebox(state,"LineEdit",field)
	for state in ["hover","pressed","hover_pressed","focus"]:
		result.set_color("font_"+state+"_color","Button",amber)
	result.set_color("font_disabled_color","Button",muted)
	result.set_color("font_placeholder_color","LineEdit",muted)
	result.set_color("caret_color","LineEdit",amber)
	result.set_color("selection_color","LineEdit",Color("3c5237"))
	result.set_color("clear_button_color","LineEdit",muted)
	result.set_color("clear_button_color_pressed","LineEdit",amber)
	var panel := surface(1.0)
	panel.bg_color=INK;panel.border_color=BRASS
	panel.shadow_size=0;panel.set_corner_radius_all(2)
	result.set_stylebox("panel","PanelContainer",panel)
	var border := ThemeDB.get_default_theme().get_stylebox("embedded_border","Window").duplicate() as StyleBoxFlat
	if border!=null:
		border.bg_color=INK;border.border_color=Color("283b2a")
		result.set_stylebox("embedded_border","Window",border)
	result.set_color("title_color","Window",cream)
	result.set_font("title_font","Window",heading)
	var rule := StyleBoxLine.new()
	rule.color=Color("364a35");rule.thickness=1
	rule.content_margin_top=6;rule.content_margin_bottom=6
	result.set_stylebox("separator","HSeparator",rule)
	style_scrollbar(result)
	return result

static func show_reference(host: Window, name: String, hud_style: String="restored") -> Window:
	var reader := host.get_node_or_null("PlayerReference") as Window
	if reader==null:
		reader=load("res://scripts/pc_reference_library.gd").new()
		reader.name="PlayerReference"
		host.add_child(reader)
	reader.call("set_hud_style",hud_style)
	reader.call("open_reader","Controls" if name=="keyboard-controls.html" else "Credits" if name=="credits" else "Scenarios")
	return reader
