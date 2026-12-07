extends Control
## Restored box cover during local startup. No input, clock or guest-frame logic.
signal reference_selected(name: String)
var references := HBoxContainer.new()
var attribution := Label.new()
const COVER_PATH := "branding/abrams-cover-remastered.png"
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
const HeadingFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
const MonoFont = preload("res://assets/fonts/IBMPlexMono-Regular.ttf")
var cover := TextureRect.new()
var message := Label.new()
var fallback := Label.new()
var artwork_rect := Rect2()
var finished := false
var failed := false
var frame := StyleBoxFlat.new()
var backdrop := GradientTexture2D.new()
var _btn_styles: Dictionary = {}

func _init() -> void:
	mouse_filter=Control.MOUSE_FILTER_IGNORE
	focus_mode=Control.FOCUS_NONE
	backdrop.width=256;backdrop.height=256
	backdrop.fill=GradientTexture2D.FILL_RADIAL
	backdrop.fill_from=Vector2(0.5,0.38);backdrop.fill_to=Vector2(1.0,1.0)
	backdrop.gradient=Gradient.new()
	backdrop.gradient.colors=PackedColorArray([Color("4c1a11"),Color("150b09"),Color("080a09")])
	backdrop.gradient.offsets=PackedFloat32Array([0.0,0.48,1.0])
	frame.bg_color=Color("10130f")
	frame.border_color=Color(0.86,0.66,0.36,0.68)
	frame.set_border_width_all(2)
	frame.shadow_color=Color(0,0,0,0.78)
	frame.shadow_size=26
	cover.expand_mode=TextureRect.EXPAND_IGNORE_SIZE
	cover.stretch_mode=TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	cover.texture_filter=CanvasItem.TEXTURE_FILTER_LINEAR
	cover.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(cover)
	fallback.text="M1 ABRAMS\nBATTLE TANK\n\nFAN REMASTER\n\nOriginal game by Dynamix"
	fallback.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	fallback.vertical_alignment=VERTICAL_ALIGNMENT_CENTER
	fallback.add_theme_font_override("font",HeadingFont)
	fallback.add_theme_color_override("font_color",Color("ffeed6"))
	fallback.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(fallback)
	message.text="Starting the original PC game…"
	message.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	message.add_theme_font_override("font",MonoFont)
	message.add_theme_color_override("font_color",Color("e8d9bd"))
	message.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(message)
	attribution.text="Original game by Dynamix · Published by Electronic Arts · Version "+str(ProjectSettings.get_setting("application/config/version","development"))
	attribution.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	attribution.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	attribution.add_theme_font_override("font",MonoFont)
	attribution.add_theme_font_size_override("font_size",13)
	attribution.add_theme_color_override("font_color",Color("9aa592"))
	attribution.mouse_filter=Control.MOUSE_FILTER_IGNORE
	add_child(attribution)
	references.theme=InterfaceTheme.build()
	references.alignment=BoxContainer.ALIGNMENT_CENTER
	references.add_theme_constant_override("separation",10)
	var amber := Color("e7b566")
	for state in ["normal","hover","pressed","focus"]:
		var st := StyleBoxFlat.new()
		st.bg_color = Color(0.055,0.078,0.062,0.88)
		st.border_color = Color(0.48,0.56,0.44,0.48)
		st.set_border_width_all(1)
		st.border_width_left = 3
		st.set_corner_radius_all(3)
		st.content_margin_left = 14; st.content_margin_right = 14
		st.content_margin_top = 6; st.content_margin_bottom = 6
		st.shadow_color = Color(0,0,0,0.45); st.shadow_size = 4; st.shadow_offset = Vector2(0,2)
		if state in ["hover","focus"]:
			st.bg_color = Color(0.16,0.13,0.06,0.92)
			st.border_color = amber
			st.border_width_left = 4
		elif state == "pressed":
			st.bg_color = amber
			st.border_color = amber
		_btn_styles[state] = st
	for title in ["Keyboard controls","Field guide","Original credits"]:
		var button := Button.new()
		button.text=title
		button.add_theme_font_override("font",MonoFont)
		button.add_theme_font_size_override("font_size",13)
		button.add_theme_color_override("font_color",Color("e3e4cd"))
		button.add_theme_color_override("font_hover_color",amber)
		button.add_theme_color_override("font_focus_color",amber)
		button.add_theme_color_override("font_pressed_color",Color("0c160e"))
		for state in _btn_styles:
			button.add_theme_stylebox_override(state,_btn_styles[state])
		button.pressed.connect(func():reference_selected.emit("keyboard-controls.html" if title=="Keyboard controls" else "credits" if title=="Original credits" else "field-guide.html"))
		references.add_child(button)
	add_child(references)
	resized.connect(_layout)

func load_cover(directory: String) -> bool:
	var path := directory.path_join(COVER_PATH)
	if not FileAccess.file_exists(path): return false
	var image := Image.load_from_file(path)
	if image==null or image.is_empty(): return false
	cover.texture=ImageTexture.create_from_image(image)
	fallback.hide()
	_layout()
	return true

func _ready() -> void: _layout()

func _layout() -> void:
	if size.x<1 or size.y<1: return
	var margin := clampf(minf(size.x,size.y)*0.032,14.0,42.0)
	var font_size := clampi(roundi(size.y/44.0),14,22)
	message.add_theme_font_size_override("font_size",font_size)
	message.size=Vector2(maxf(1,size.x-margin*2),0)
	# Calculate wrapped height after assigning the actual window width. Errors
	# retain their complete message and Close instruction at the minimum size.
	var message_height := maxf(message.get_minimum_size().y,font_size*1.5)
	references.position=Vector2(margin,size.y-margin-44)
	references.size=Vector2(size.x-margin*2,40)
	attribution.position=Vector2(margin,references.position.y-42)
	attribution.size=Vector2(size.x-margin*2,38)
	message.position=Vector2(margin,attribution.position.y-14-message_height)
	message.size.y=message_height
	var available := Vector2(maxf(1,size.x-margin*2),maxf(1,message.position.y-margin*2-14))
	var extent := available
	if cover.texture:
		var source := cover.texture.get_size()
		extent=source*minf(available.x/source.x,available.y/source.y)
	artwork_rect=Rect2(Vector2((size.x-extent.x)*0.5,margin),extent)
	cover.position=artwork_rect.position;cover.size=artwork_rect.size
	fallback.position=Vector2(margin,margin);fallback.size=available
	fallback.add_theme_font_size_override("font_size",clampi(roundi(size.y/22.0),20,42))
	queue_redraw()

func _draw() -> void:
	draw_texture_rect(backdrop,Rect2(Vector2.ZERO,size),false)
	var amber := Color(0.88,0.68,0.38,0.82)
	var amber_dim := Color(0.74,0.54,0.28,0.34)
	if cover.texture:
		var outer := artwork_rect.grow(5)
		draw_rect(outer,Color(0.055,0.072,0.058,0.88))
		draw_rect(outer,amber_dim,false,1.0)
		draw_style_box(frame,artwork_rect.grow(2))
		# Machined four-corner optical mounting brackets framing the remastered box cover.
		var b := clampf(minf(artwork_rect.size.x,artwork_rect.size.y)*0.055,10.0,22.0)
		var br := artwork_rect.grow(9)
		for cx in [br.position.x,br.end.x]:
			for cy in [br.position.y,br.end.y]:
				var sx := 1.0 if cx==br.position.x else -1.0
				var sy := 1.0 if cy==br.position.y else -1.0
				draw_line(Vector2(cx,cy),Vector2(cx+sx*b,cy),amber,2.0,true)
				draw_line(Vector2(cx,cy),Vector2(cx,cy+sy*b),amber,2.0,true)
	var y := message.position.y-12
	var half := minf(120.0,size.x*0.16)
	var mid := size.x*0.5
	draw_line(Vector2(mid-half,y),Vector2(mid-10.0,y),amber_dim,1.2,true)
	draw_line(Vector2(mid+10.0,y),Vector2(mid+half,y),amber_dim,1.2,true)
	var pip := PackedVector2Array([Vector2(mid,y-3.5),Vector2(mid+4.5,y),Vector2(mid,y+3.5),Vector2(mid-4.5,y)])
	draw_colored_polygon(pip,amber)

func finish() -> void:
	if finished or failed: return
	finished=true
	hide()

func show_error(text: String) -> void:
	failed=true
	message.text=text
	message.show()
	show()
	_layout()
