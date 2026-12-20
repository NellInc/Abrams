extends "res://scripts/pc_audio_menu.gd"
## Remaster controls live outside the source framebuffer; Tab toggles acceleration.
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
const CondensedFont = preload("res://assets/fonts/BarlowCondensed-SemiBold.ttf")
signal graphics_selected(mode: String)
signal hud_style_selected(style: String)
signal wilson_style_selected(style: String)
signal quality_selected(msaa_samples: int, anisotropic_samples: int)
signal model_quality_selected(level: int)
signal speed_selected(multiplier: int)
signal state_requested(operation: String, slot: int)
signal control_notice(message: String)
signal fullscreen_toggled(enabled: bool)
signal reduced_motion_toggled(enabled: bool)
signal settings_requested
var reduced_motion := false
var reduced_motion_override := -1
var fullscreen_enabled := false
var shortcut_is_macos := _uses_macos_shortcuts()
# Only hosts that report AltGr as Ctrl+Alt screen out layout characters.
var layout_filter := _altgr_is_ctrl_alt()
var shortcut_keys: Array = []
var _last_held: Array = []
var web_focus_keeps_speed := OS.has_feature("web")
const MODES := ["ega","ega_upscaled","genesis","upscaled","modern","tactical"]
var graphics_mode := "upscaled"
# Saved intent stays independent of temporary startup overrides and fallback.
var preferred_graphics_mode := ""
const HUD_STYLES := ["restored","tactical"]
# Tactical graphics with the Tactical HUD is the out-of-the-box view (Nell, 15 October
# 2026); Genesis Upscaled stands in wherever the Modern catalogue is unavailable.
const DEFAULT_HUD_STYLE := "tactical"
var hud_style := DEFAULT_HUD_STYLE
const WILSON_STYLES := ["classic","ega"]
const DEFAULT_WILSON_STYLE := "classic"
var wilson_style := DEFAULT_WILSON_STYLE
var black_wilson_available := false
const QUALITY_DEFAULTS := {"msaa":4,"anisotropy":16}
const QUALITY_LEVELS := {"msaa":[0,2,4,8],"anisotropy":[0,2,4,8,16]}
var quality: Dictionary = QUALITY_DEFAULTS.duplicate()
var quality_config_path := "user://pc_graphics.cfg"
var quality_menus: Dictionary = {}
const BOUNCE_NAMES:=["Off","Standard","High"]
const DEFAULT_BOUNCE := 2
var surface_bounce := DEFAULT_BOUNCE
var bounce_popup:PopupMenu
const MODEL_QUALITY_NAMES := ["Standard (8k)","High (45k · 2K)","Ultra (100k · 4K)","Maximum (300k · 8K)"]
const MODEL_QUALITY_TOOLTIPS := [
	"Classic 8k-tri tactical models and shared 4K texture banks (lowest VRAM, Web-safe).",
	"Tripo H3.5 45k-tri models with 2K PBR maps (~250 MB active VRAM).",
	"Tripo H3.5 100k-tri models with 4K albedo and 2K PBR (~700 MB active VRAM).",
	"Full 300k-tri Tripo H3.5 masters with 8K albedo and 4K PBR (lazy-loaded; for serious systems)."
]
const DEFAULT_MODEL_QUALITY := 2
var model_quality_tiers: Array[int] = [0]
var model_quality := 0
var model_quality_popup: PopupMenu
var quality_error := ""
var genesis_available := true
# The ROM was imported, even if this edition cannot load the native pack.
var genesis_imported := false
# A presentation asset problem the player should see (for example a damaged import).
var presentation_note := ""
# Why the saved graphics preference is not the mode shown. Unlike quality_error,
# later saves keep it; choosing a mode explicitly replaces the preference.
var preference_note := ""
var modern_available := false
var speed := 1
var busy := false
var frontdoor_active := false
var graphics_popup: PopupMenu
var hud_popup: PopupMenu
var wilson_popup: PopupMenu
var session_popup: PopupMenu
var speed_popup: PopupMenu
var save_popup: PopupMenu
var load_popup: PopupMenu
var state_slots: Array = []
var state_message := "Save states include the campaign disk. Loading rewinds both."
var checkpoints_unavailable := ""
var help_popup: PopupMenu
# A quick save onto an occupied slot needs a second press inside this window.
const OVERWRITE_CONFIRM_MSEC := 4000
var overwrite_armed_until := 0
# Load menu ids above this restore slot N's overwritten archive (id-PREVIOUS_ID).
const PREVIOUS_ID := 10
var _styled_hud := ""
var _tactical_bar := ColorRect.new()
var settings_available := true

func _init() -> void:
	# Off-tree menu instances own this child too, including settings readers.
	add_child(_tactical_bar)

func _apply_hud_theme() -> void:
	if _styled_hud==hud_style: return
	_styled_hud=hud_style
	var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
	if reader!=null:reader.call("set_hud_style",hud_style)
	theme=InterfaceTheme.build()
	_tactical_bar.visible=hud_style=="tactical"
	if hud_style!="tactical": return
	for type in ["MenuBar","PopupMenu"]:
		theme.set_font("font",type,CondensedFont)
		theme.set_font_size("font_size",type,18)
		for name in ["font_color","font_hover_color","font_focus_color","font_pressed_color","font_hover_pressed_color"]:
			theme.set_color(name,type,InterfaceTheme.TEXT)
	for state in ["normal","hover","pressed","hover_pressed","disabled"]:
		var style:=StyleBoxFlat.new()
		style.bg_color=Color("253827") if state in ["hover","pressed","hover_pressed"] else InterfaceTheme.INK
		style.content_margin_left=12;style.content_margin_right=12
		style.content_margin_top=5;style.content_margin_bottom=5
		style.border_width_bottom=1
		style.border_color=Color("e7b566") if state in ["hover","pressed","hover_pressed"] else Color("554b36")
		theme.set_stylebox(state,"MenuBar",style)
	var panel:=InterfaceTheme.surface()
	panel.bg_color=InterfaceTheme.SURFACE;panel.border_color=InterfaceTheme.BRASS
	panel.border_width_top=2
	panel.content_margin_left=14;panel.content_margin_right=14
	panel.content_margin_top=12;panel.content_margin_bottom=12
	theme.set_stylebox("panel","PopupMenu",panel)
	# One popup theme is inherited by every audio/session/graphics/help submenu.
	# Preserve the bar's 32px allocation and all original menu IDs/input routing.
	theme.set_color("font_hover_color","PopupMenu",InterfaceTheme.ACCENT)
	for name in ["font_disabled_color","font_accelerator_color","font_separator_color"]:
		theme.set_color(name,"PopupMenu",Color("a7b09a"))
	theme.set_constant("v_separation","PopupMenu",10)
	theme.set_constant("h_separation","PopupMenu",10)
	theme.set_constant("item_start_padding","PopupMenu",4)
	theme.set_constant("item_end_padding","PopupMenu",6)
	var hover:=StyleBoxFlat.new()
	hover.bg_color=Color("253827");hover.border_color=Color("65764e")
	hover.set_border_width_all(1);hover.set_corner_radius_all(2)
	theme.set_stylebox("hover","PopupMenu",hover)
	var separator:=StyleBoxLine.new()
	separator.color=Color("665b43");separator.thickness=1
	separator.content_margin_top=5;separator.content_margin_bottom=5
	for name in ["separator","labeled_separator_left","labeled_separator_right"]:
		theme.set_stylebox(name,"PopupMenu",separator)
	var tooltip_panel:=panel.duplicate() as StyleBoxFlat
	tooltip_panel.content_margin_left=10;tooltip_panel.content_margin_right=10
	tooltip_panel.content_margin_top=8;tooltip_panel.content_margin_bottom=8
	theme.set_stylebox("panel","TooltipPanel",tooltip_panel)
	theme.set_font("font","TooltipLabel",CondensedFont)
	theme.set_font_size("font_size","TooltipLabel",18)
	theme.set_color("font_color","TooltipLabel",InterfaceTheme.TEXT)
	for name in ["checked","radio_checked","unchecked","radio_unchecked","checked_disabled","radio_checked_disabled","unchecked_disabled","radio_unchecked_disabled","submenu","submenu_mirrored"]:
		var tint:=Color("e7b566") if name in ["checked","radio_checked"] else Color("a7b09a")
		_tint_menu_icon(name,tint)

func _tint_menu_icon(name: String, tint: Color) -> void:
	# Recolour the engine's existing glyphs once per theme change, retaining their
	# tonal detail, antialiased alpha and dimensions. No per-frame work.
	var source:=get_theme_icon(name,"PopupMenu").get_image()
	if source==null or source.is_empty(): return
	# Some backends return the engine icon Image itself. Never tint shared
	# default-theme data; Restored must retain the original icon colours.
	source=source.duplicate() as Image
	source.convert(Image.FORMAT_RGBA8)
	for y in source.get_height():
		for x in source.get_width():
			var pixel:=source.get_pixel(x,y)
			var luminance:=pixel.r*0.2126+pixel.g*0.7152+pixel.b*0.0722
			source.set_pixel(x,y,Color(tint.r*luminance,tint.g*luminance,tint.b*luminance,pixel.a))
	theme.set_icon(name,"PopupMenu",ImageTexture.create_from_image(source))

func _watch(menu: PopupMenu) -> void:
	super._watch(menu)
	menu.about_to_popup.connect(func():
		# AppKit may populate native menus reentrantly for accessibility.
		# Native separators already cannot focus; never mutate them here.
		if menu.is_native_menu(): return
		# An empty Load menu otherwise focuses its only enabled item: a divider.
		# Restored receives the incumbent separator flags when reopened.
		for index in menu.item_count:
			if menu.is_item_separator(index):menu.set_item_disabled(index,hud_style=="tactical"))

func _place_tactical_bar() -> void:
	_tactical_bar.size=Vector2(get_viewport_rect().size.x,size.y)

static func _uses_macos_shortcuts() -> bool:
	# Browser Cmd chords are intercepted or stripped before Godot receives them,
	# even on macOS. Keep the browser's in-game shortcuts on Ctrl+Alt.
	if OS.has_feature("web"): return false
	return OS.get_name()=="macOS"

static func _altgr_is_ctrl_alt() -> bool:
	# Windows, natively and in its browsers, reports AltGr as Ctrl+Alt. A Mac
	# browser's Ctrl+Option composes text (Option+S is ß) on a real chord, and
	# X11 reports AltGr as its own level shift, so neither is filtered.
	if OS.has_feature("web"):
		var browser = JavaScriptBridge.get_interface("navigator")
		if browser == null: return false
		var data = browser.userAgentData
		var platform = data.platform if data != null else null
		if not platform: platform = browser.platform
		return str(platform).to_lower().begins_with("win")
	return OS.get_name()=="Windows"

func _ready() -> void:
	_tactical_bar.mouse_filter=Control.MOUSE_FILTER_IGNORE
	_tactical_bar.show_behind_parent=true
	_tactical_bar.color=InterfaceTheme.INK
	resized.connect(_place_tactical_bar)
	get_viewport().size_changed.connect(_place_tactical_bar)
	_apply_hud_theme()
	super._ready()
	session_popup=PopupMenu.new()
	session_popup.name="Session"
	add_child(session_popup)
	_watch(session_popup)
	save_popup=_submenu(session_popup,"Save state")
	load_popup=_submenu(session_popup,"Load state")
	for slot in range(1,6):
		save_popup.add_item("Slot %d"%slot,slot)
		load_popup.add_item("Slot %d (empty)"%slot,slot)
	load_popup.add_separator()
	load_popup.add_item("Undo last load",0)
	save_popup.id_pressed.connect(func(slot):request_state("save_state",slot))
	load_popup.id_pressed.connect(func(id):
		if id>PREVIOUS_ID: request_state("load_previous",id-PREVIOUS_ID)
		else: request_state("load_state",id))
	session_popup.add_separator()
	speed_popup=_submenu(session_popup,"Fast forward")
	for multiplier in [1,8]:
		speed_popup.add_radio_check_item("Normal speed" if multiplier==1 else "8x (Tab, sound muted)",multiplier)
	speed_popup.id_pressed.connect(choose_speed)
	session_popup.add_separator()
	session_popup.add_item("Settings...",101)
	session_popup.id_pressed.connect(func(id):
		if id==101: settings_requested.emit())
	session_popup.add_separator()
	session_popup.add_item(state_message,100)
	session_popup.set_item_disabled(session_popup.get_item_index(100),true)
	graphics_popup=PopupMenu.new()
	graphics_popup.name="Graphics"
	add_child(graphics_popup)
	_watch(graphics_popup)
	for index in MODES.size():
		graphics_popup.add_radio_check_item(["EGA (original PC)","EGA Upscaled (original colours)","Genesis (original artwork)","Genesis Upscaled (remastered)","Modern (not available yet)","Tactical (not available yet)"][index],index)
	graphics_popup.set_item_disabled(MODES.find("modern"),true)
	graphics_popup.set_item_disabled(MODES.find("tactical"),true)
	graphics_popup.id_pressed.connect(func(index):
		if index>=0 and index<MODES.size():choose_graphics(MODES[index])
		elif index==102:reset_quality()
		elif index==103:toggle_fullscreen()
		elif index==104:choose_reduced_motion(not reduced_motion))
	graphics_popup.add_separator()
	hud_popup=_submenu(graphics_popup,"HUD Style")
	for index in HUD_STYLES.size():
		hud_popup.add_radio_check_item("Restored (original layout)" if index==0 else "Tactical (modern olive)",index)
	hud_popup.id_pressed.connect(func(index):choose_hud_style(HUD_STYLES[index]))
	wilson_popup=_submenu(graphics_popup,"Colonel Wilson")
	for index in WILSON_STYLES.size():
		wilson_popup.add_radio_check_item("Classic (Genesis)" if index==0 else "EGA Palette (Black)",index)
	wilson_popup.id_pressed.connect(func(index):choose_wilson_style(WILSON_STYLES[index]))
	graphics_popup.add_separator()
	graphics_popup.add_item("Cycle graphics: "+shortcut_prefix()+"G",100)
	graphics_popup.set_item_disabled(graphics_popup.get_item_index(100),true)
	graphics_popup.add_separator()
	for key in QUALITY_LEVELS:
		var menu := _submenu(graphics_popup,"Antialiasing" if key=="msaa" else "Anisotropic filtering")
		for samples in QUALITY_LEVELS[key]:
			menu.add_radio_check_item("Off" if samples==0 else "%d× MSAA"%samples if key=="msaa" else "%d×"%samples,samples)
		menu.id_pressed.connect(func(samples):choose_quality(key,samples))
		quality_menus[key]=menu
	bounce_popup=_submenu(graphics_popup,"Surface bounce")
	for level in BOUNCE_NAMES.size():bounce_popup.add_radio_check_item(BOUNCE_NAMES[level],level)
	bounce_popup.id_pressed.connect(choose_bounce)
	model_quality_popup=_submenu(graphics_popup,"Model quality")
	for level in MODEL_QUALITY_NAMES.size():model_quality_popup.add_radio_check_item(MODEL_QUALITY_NAMES[level],level)
	model_quality_popup.id_pressed.connect(choose_model_quality)
	graphics_popup.add_item("Restore full-quality defaults (4× / 16×)",102)
	graphics_popup.add_separator()
	if not OS.has_feature("web"):
		graphics_popup.add_check_item("Fullscreen",103)
	graphics_popup.add_check_item("Reduced motion",104)
	graphics_popup.add_item("",101)
	graphics_popup.set_item_disabled(graphics_popup.get_item_index(101),true)
	help_popup=PopupMenu.new()
	help_popup.name="Help"
	add_child(help_popup)
	_watch(help_popup)
	help_popup.add_item("Keyboard controls",0)
	help_popup.add_item("Scenarios & vehicles",1)
	help_popup.add_item("Original game credits",2)
	help_popup.id_pressed.connect(func(index):
		open_reference("keyboard-controls.html" if index==0 else "credits" if index==2 else "field-guide.html"))
	# Present menus in standard order: Session | Graphics | Audio | Help.
	move_child(session_popup,0)
	move_child(graphics_popup,1)
	move_child(popup,2)
	move_child(help_popup,3)
	var existing_reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window
	if existing_reader!=null:
		existing_reader.connect("reader_changed",_reader_changed)
		if existing_reader.visible:_reader_changed(true)
	refresh_controls()

func open_reference(name: String) -> void:
	var reader := InterfaceTheme.show_reference(get_tree().root,name,hud_style)
	if not reader.is_connected("reader_changed",_reader_changed):reader.connect("reader_changed",_reader_changed)
	_reader_changed(true)

func _reader_changed(open: bool) -> void:
	release_keys=true
	if open:open_menus["reference"]=true
	else:open_menus.erase("reference")

func default_model_quality() -> int:
	if DEFAULT_MODEL_QUALITY in model_quality_tiers: return DEFAULT_MODEL_QUALITY
	for lvl in [1, 3, 0]:
		if lvl in model_quality_tiers: return lvl
	return 0

func load_quality_settings() -> bool:
	surface_bounce=DEFAULT_BOUNCE
	model_quality=default_model_quality()
	quality=QUALITY_DEFAULTS.duplicate()
	hud_style=DEFAULT_HUD_STYLE
	wilson_style=DEFAULT_WILSON_STYLE
	preferred_graphics_mode=""
	reduced_motion_override=-1
	reduced_motion=false
	quality_error=""
	if quality_config_path.is_empty(): return true
	var file := ConfigFile.new()
	var error := file.load(quality_config_path)
	if error==ERR_FILE_NOT_FOUND: return true
	if error!=OK:
		quality_error="Could not read saved graphics settings; using defaults"
		return false
	var valid := true
	var loaded := {}
	for key in QUALITY_LEVELS:
		var value=file.get_value("graphics",key,QUALITY_DEFAULTS[key])
		if not value is int or value not in QUALITY_LEVELS[key]:
			valid=false
			break
		loaded[key]=value
	# A bad quality value resets quality alone; the saved HUD style and mode are
	# independent and must survive the next save.
	if valid: quality=loaded
	else: quality_error="Invalid saved graphics settings; using defaults"
	var bounce:Variant=file.get_value("graphics","surface_bounce",DEFAULT_BOUNCE)
	if bounce is int and bounce>=0 and bounce<BOUNCE_NAMES.size():
		surface_bounce=bounce
	else:
		valid=false
		quality_error="Invalid surface bounce setting; using High"
	if file.has_section_key("graphics","model_quality"):
		var mq:Variant=file.get_value("graphics","model_quality",default_model_quality())
		if mq is int and mq>=0 and mq<MODEL_QUALITY_NAMES.size():
			model_quality=mq if mq in model_quality_tiers else default_model_quality()
		else:
			valid=false
			if quality_error.is_empty():
				quality_error="Invalid model quality setting; using default"
	if file.has_section_key("graphics","hud_style"):
		var saved_style: Variant = file.get_value("graphics","hud_style")
		if saved_style is String and String(saved_style) in HUD_STYLES:
			hud_style=String(saved_style)
		else:
			if quality_error.is_empty():
				quality_error="Invalid saved HUD style; using default"
			valid=false
	if file.has_section_key("graphics","wilson_style"):
		var saved_wilson: Variant = file.get_value("graphics","wilson_style")
		if saved_wilson is String and String(saved_wilson) in WILSON_STYLES:
			wilson_style=String(saved_wilson)
		else:
			if quality_error.is_empty():
				quality_error="Invalid saved Colonel Wilson setting; using default"
			valid=false
	if file.has_section_key("graphics","graphics_mode"):
		var saved_mode=file.get_value("graphics","graphics_mode")
		if not saved_mode is String or saved_mode not in MODES:
			quality_error="Invalid saved graphics mode; using the launch default"
			valid=false
		else:
			preferred_graphics_mode=saved_mode
	if file.has_section_key("preferences","reduced_motion"):
		var saved_rm: Variant = file.get_value("preferences","reduced_motion")
		if saved_rm is bool:
			var rm_enabled: bool = saved_rm
			reduced_motion_override=1 if rm_enabled else 0
			reduced_motion=rm_enabled
		else:
			if quality_error.is_empty():
				quality_error="Invalid saved reduced motion setting; using default"
			valid=false
	return valid

func _save_graphics_settings(failure_message: String) -> void:
	quality_error=""
	if quality_config_path.is_empty(): return
	var file := ConfigFile.new()
	for setting in quality: file.set_value("graphics",setting,quality[setting])
	file.set_value("graphics","surface_bounce",surface_bounce)
	file.set_value("graphics","model_quality",model_quality)
	file.set_value("graphics","hud_style",hud_style)
	file.set_value("graphics","wilson_style",wilson_style)
	if not preferred_graphics_mode.is_empty():
		file.set_value("graphics","graphics_mode",preferred_graphics_mode)
	if reduced_motion_override>=0:
		file.set_value("preferences","reduced_motion",reduced_motion_override==1)
	if file.save(quality_config_path)!=OK: quality_error=failure_message

func toggle_fullscreen() -> bool:
	if OS.has_feature("web"): return false
	fullscreen_enabled=not fullscreen_enabled
	fullscreen_toggled.emit(fullscreen_enabled)
	refresh_controls()
	return true

func choose_reduced_motion(enabled: bool) -> bool:
	reduced_motion=enabled
	reduced_motion_override=1 if enabled else 0
	_save_graphics_settings("Reduced motion changed, but could not save settings")
	reduced_motion_toggled.emit(enabled)
	refresh_controls()
	control_notice.emit("Reduced motion: " + ("On" if enabled else "Off"))
	return true

func choose_quality(key: String, samples: int) -> bool:
	if not QUALITY_LEVELS.has(key) or samples not in QUALITY_LEVELS[key]: return false
	quality[key]=samples
	_save_graphics_settings("Graphics changed, but could not save settings")
	quality_selected.emit(quality.msaa,quality.anisotropy)
	refresh_controls()
	return true

func choose_hud_style(style: String) -> bool:
	if style not in HUD_STYLES: return false
	hud_style=style
	_save_graphics_settings("HUD changed, but could not save settings")
	hud_style_selected.emit(style)
	refresh_controls()
	control_notice.emit("HUD: " + ("Tactical" if style=="tactical" else "Restored"))
	return true

func choose_wilson_style(style: String) -> bool:
	if style not in WILSON_STYLES: return false
	if style=="ega" and not black_wilson_available: return false
	wilson_style=style
	_save_graphics_settings("Colonel Wilson changed, but could not save settings")
	wilson_style_selected.emit(style)
	refresh_controls()
	control_notice.emit("Colonel Wilson: " + ("EGA Palette" if style=="ega" else "Classic"))
	return true

func choose_bounce(level:int) -> bool:
	if level<0 or level>=BOUNCE_NAMES.size():return false
	surface_bounce=level
	_save_graphics_settings("Surface bounce changed, but could not save settings")
	quality_selected.emit(quality.msaa,quality.anisotropy)
	refresh_controls()
	return true

func choose_model_quality(level:int) -> bool:
	if level<0 or level>=MODEL_QUALITY_NAMES.size() or level not in model_quality_tiers:return false
	model_quality=level
	_save_graphics_settings("Model quality changed, but could not save settings")
	model_quality_selected.emit(model_quality)
	refresh_controls()
	control_notice.emit("Model quality: "+MODEL_QUALITY_NAMES[model_quality])
	return true

func reset_quality() -> bool:
	surface_bounce=DEFAULT_BOUNCE
	model_quality=default_model_quality()
	quality=QUALITY_DEFAULTS.duplicate()
	_save_graphics_settings("Quality restored, but could not save settings")
	quality_selected.emit(quality.msaa,quality.anisotropy)
	model_quality_selected.emit(model_quality)
	refresh_controls()
	control_notice.emit("Full-quality defaults: 4× MSAA / 16× anisotropic / "+MODEL_QUALITY_NAMES[model_quality])
	return true

func shortcut_prefix() -> String:
	return "Cmd+" if shortcut_is_macos else "Ctrl+Alt+"

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
		if reader!=null and reader.visible:
			reader.close_reader()
			release_keys=true
			get_viewport().set_input_as_handled()
			return
	if handle_shortcut(event):get_viewport().set_input_as_handled()

func handle_shortcut(event: InputEvent) -> bool:
	if frontdoor_active: return false
	if not event is InputEventKey:return false
	var code: int=event.keycode if event.keycode!=0 else event.physical_keycode
	var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
	var reader_open: bool = reader != null and reader.visible
	if code==KEY_TAB:
		# Reference and native-menu Tab navigation belongs to their own controls.
		if not window_focused or not open_menus.is_empty() or reader_open:return false
		if event.meta_pressed or event.ctrl_pressed or event.alt_pressed or event.shift_pressed:return false
		if "tab" not in shortcut_keys:shortcut_keys.append("tab")
		if event.pressed and not event.echo and not release_keys:choose_speed(8 if speed==1 else 1)
		return true
	var modifier: bool=event.meta_pressed and not event.ctrl_pressed and not event.alt_pressed if shortcut_is_macos else event.ctrl_pressed and event.alt_pressed and not event.meta_pressed
	if not modifier:return false
	if code not in [KEY_S,KEY_L,KEY_G] or (event.shift_pressed and code!=KEY_L):return false
	# Windows reports AltGr as Ctrl+Alt. AltGr+S/L on some layouts types a
	# letter (Polish ś, ł): that is text, never a save, load or graphics chord.
	if layout_filter and not shortcut_is_macos and _layout_character(event,code):return false
	# Claim the entire chord, including repeats and its release. The bridge polls
	# Input directly, so marking the event handled alone cannot protect the guest.
	for name in Keyboard.encode([code]):
		if name not in shortcut_keys: shortcut_keys.append(name)
	if not shortcut_is_macos:
		for name in ["ctrl","alt"]:
			if name not in shortcut_keys: shortcut_keys.append(name)
	if event.shift_pressed and "shift" not in shortcut_keys: shortcut_keys.append("shift")
	if not event.pressed or event.echo or not window_focused or not open_menus.is_empty() or reader_open:return true
	match code:
		KEY_S:quick_save()
		KEY_L:quick_load(0 if event.shift_pressed else 1)
		KEY_G:cycle_graphics()
	return true

## The quick-save chord, natively or from the browser shell: an occupied slot 1
## is replaced only by a second press within OVERWRITE_CONFIRM_MSEC.
func quick_save() -> void:
	if frontdoor_active or busy: return
	if not checkpoints_unavailable.is_empty():
		control_notice.emit(checkpoints_unavailable)
		return
	var saved := _slot_entry(1)
	if saved.is_empty() or Time.get_ticks_msec()<overwrite_armed_until:
		overwrite_armed_until=0
		request_state("save_state",1)
	else:
		overwrite_armed_until=Time.get_ticks_msec()+OVERWRITE_CONFIRM_MSEC
		control_notice.emit("Slot 1 holds a save from %s. Press %sS again to overwrite it."%[str(saved.get("saved_at","earlier")),shortcut_prefix()])

## Quick load from slot 1, or Undo last load (recovery slot 0), with feedback.
func quick_load(slot: int) -> void:
	if frontdoor_active or busy or slot not in [0,1]: return
	if not checkpoints_unavailable.is_empty():
		control_notice.emit(checkpoints_unavailable)
		return
	if not request_state("load_state",slot):
		control_notice.emit("No recovery state available" if slot==0 else "Slot 1 is empty or unavailable")

static func _layout_character(event: InputEventKey, code: int) -> bool:
	# A genuine chord carries no printable text, a control character, or at
	# most its own letter. Anything else came from the keyboard layout.
	if event.unicode<32: return false
	return String.chr(event.unicode).to_lower()!=OS.get_keycode_string(code).to_lower()

func game_keys(held: Array) -> Array:
	var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
	if reader!=null and reader.visible:
		release_keys=true
		return []
	var modifier := Input.is_key_pressed(KEY_META) if shortcut_is_macos else Input.is_key_pressed(KEY_CTRL) and Input.is_key_pressed(KEY_ALT)
	# Quarantine only the shortcut chord. A held trigger or steering key must
	# survive save/load, including failures; menu/focus quarantine is separate.
	if modifier:
		for name in held:
			# On macOS Cmd is never a game key: a letter or digit pressed while
			# it is down belongs to a system chord (Cmd+M, Cmd+H, Cmd+Q...). One
			# already held before Cmd went down stays a game control.
			var system_chord: bool=shortcut_is_macos and name.length()==1 and name not in _last_held
			if name in ["s","l","g","ctrl","alt"] or (name=="shift" and "l" in held) or system_chord:
				if name not in shortcut_keys: shortcut_keys.append(name)
	if not shortcut_keys.is_empty():
		shortcut_keys=shortcut_keys.filter(func(name):return name in held)
	_last_held=held.duplicate()
	var active := super.game_keys(held)
	if active.is_empty(): return active
	return active.filter(func(name):return name!="tab" and name not in shortcut_keys)

func key_passes(name: String) -> bool:
	var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
	if reader!=null and reader.visible: return false
	return name!="tab" and name not in shortcut_keys and super.key_passes(name)

func _submenu(parent: PopupMenu, title: String) -> PopupMenu:
	var menu := PopupMenu.new()
	menu.name=title
	parent.add_child(menu)
	parent.add_submenu_node_item(title,menu)
	_watch(menu)
	return menu

## Web owners who imported the ROM are told where Genesis mode runs, not asked to import it again.
static func genesis_label(available: bool, imported: bool, web: bool) -> String:
	if available: return "Genesis (original artwork)"
	return "Genesis (desktop edition only)" if web and imported else "Genesis (requires optional import)"

func available_graphics_modes() -> Array:
	var modes: Array = ["ega","ega_upscaled","genesis","upscaled"] if genesis_available else ["ega","ega_upscaled","upscaled"]
	if modern_available: modes.append_array(["modern","tactical"])
	return modes

func default_graphics_mode() -> String:
	return "tactical" if "tactical" in available_graphics_modes() else "upscaled"

func cycle_graphics() -> bool:
	var modes := available_graphics_modes()
	return choose_graphics(modes[(modes.find(graphics_mode)+1)%modes.size()])

func choose_graphics(mode: String, persist: bool=true) -> bool:
	if mode not in available_graphics_modes(): return false
	graphics_mode=mode
	graphics_selected.emit(mode)
	# Signal handlers synchronously resolve the actual mode or revert on failure.
	if graphics_mode==mode and persist:
		preferred_graphics_mode=mode
		preference_note=""
		_save_graphics_settings("Graphics changed, but could not save settings")
	refresh_controls()
	# The viewer may reject a mode whose assets failed to load; report what is shown.
	# A transient startup choice (persist=false) is not the player's action and
	# would otherwise flash a confirmation over the startup cover at every launch.
	var names := {"ega":"EGA","ega_upscaled":"EGA Upscaled","genesis":"Genesis","upscaled":"Genesis Upscaled","modern":"Modern","tactical":"Tactical"}
	if persist: control_notice.emit("Graphics: "+names[graphics_mode] if graphics_mode==mode else names[mode]+" graphics are unavailable")
	return graphics_mode==mode

## The original keeps running through focus loss, but never accelerated
## unattended: leaving the window returns fast forward to normal speed. Not on
## the Web: its toolbar's speed toggle blurs the canvas before its click, and a
## hidden browser tab already stops the game loop.
func _focus_exited() -> void:
	super._focus_exited()
	if speed==8 and not web_focus_keeps_speed: choose_speed(1)

func choose_speed(multiplier: int) -> bool:
	if frontdoor_active or busy or multiplier not in [1,8]: return false
	speed=multiplier
	speed_selected.emit(multiplier)
	refresh_controls()
	control_notice.emit("8x fast forward (sound muted)" if multiplier==8 else "Normal speed")
	return true

## The browser could not read its checkpoint storage at startup: every save and
## load is refused for the session, here as in the page toolbar and the worker.
func set_checkpoints_unavailable(reason: String) -> void:
	checkpoints_unavailable="Checkpoints are unavailable in this session: "+reason
	state_message=checkpoints_unavailable
	refresh_controls()

func request_state(operation: String, slot: int) -> bool:
	if frontdoor_active or busy or not checkpoints_unavailable.is_empty() or operation not in ["save_state","load_state","load_previous"]: return false
	if operation=="save_state" and (slot<1 or slot>5): return false
	if operation=="load_state" and not _has_slot(slot): return false
	# Only a host that lists the archive accepts the operation.
	if operation=="load_previous" and _previous_save(slot).is_empty(): return false
	busy=true
	state_message="Saving state..." if operation=="save_state" else "Loading state..."
	refresh_controls()
	control_notice.emit(state_message)
	state_requested.emit(operation,slot)
	return true

static func _entry_slot(entry: Variant) -> int:
	if not entry is Dictionary: return -1
	var raw: Variant = entry.get("slot")
	if raw is int: return raw
	if raw is float and is_finite(raw) and floor(raw)==raw and raw>=-2147483648.0 and raw<=2147483647.0: return int(raw)
	return -1

func _slot_entry(slot: int) -> Dictionary:
	# Any existing file is occupied, including one this build cannot load.
	for entry in state_slots:
		if entry is Dictionary and _entry_slot(entry)==slot and entry.get("exists",true)==true: return entry
	return {}

func _previous_save(slot: int) -> String:
	# The host lists a verified slot-N.previous.zip as previous_saved_at.
	if slot<1 or slot>5: return ""
	for entry in state_slots:
		if entry is Dictionary and _entry_slot(entry)==slot:
			var prev: Variant = entry.get("previous_saved_at")
			if prev is String and not prev.is_empty(): return prev
	return ""

func _has_slot(slot: int) -> bool:
	return state_slots.any(func(entry):return entry is Dictionary and _entry_slot(entry)==slot and entry.get("exists",true)==true and entry.get("valid",true)==true)

func set_state_status(slots: Array, message: String="") -> void:
	state_slots=slots.duplicate(true)
	busy=false
	overwrite_armed_until=0
	if not message.is_empty(): state_message=message
	refresh_controls()
	if not message.is_empty():control_notice.emit(message)
	if not window_focused and speed==8 and not web_focus_keeps_speed:
		choose_speed(1)

func _refresh_tactical_tooltips() -> void:
	# Presentation copy is reversible with the HUD. IDs, modes, accelerators,
	# original keys and all underlying artwork/colour settings remain unchanged.
	var descriptions:= [
		"Exact original PC pixels at 320 x 200.",
		"High-resolution EGA art with the original PC colours.",
		"Original Genesis artwork in the PC layout. Requires the ROM.",
		"Generated high-resolution remaster artwork and rebuilt lettering.",
		"Refined low-poly scenery. Original view and visibility.",
		"Range-inspired scenery. Choose HUD Style separately."]
	for index in MODES.size():
		graphics_popup.set_item_tooltip(index,descriptions[index] if hud_style=="tactical" else "")
	for index in HUD_STYLES.size():
		hud_popup.set_item_tooltip(index,("Original cockpit layout and lettering." if index==0 else "Olive instruments and menus. Original readings and gameplay.") if hud_style=="tactical" else "")
	for key in quality_menus:
		var menu: PopupMenu=quality_menus[key]
		for index in menu.item_count:
			menu.set_item_tooltip(index,("Smooths 3D scenery edges. Original HUD pixels unchanged." if key=="msaa" else "Keeps angled ground textures clear. Geometry unchanged.") if hud_style=="tactical" else "")

func refresh_controls() -> void:
	if graphics_popup==null: return
	_apply_hud_theme()
	_refresh_tactical_tooltips()
	graphics_popup.set_item_disabled(MODES.find("genesis"),not genesis_available)
	graphics_popup.set_item_text(MODES.find("genesis"),genesis_label(genesis_available,genesis_imported,OS.has_feature("web")))
	graphics_popup.set_item_disabled(MODES.find("modern"),not modern_available)
	graphics_popup.set_item_text(MODES.find("modern"),"Modern (refined low-poly)" if modern_available else "Modern (assets unavailable)")
	graphics_popup.set_item_disabled(MODES.find("tactical"),not modern_available)
	graphics_popup.set_item_text(MODES.find("tactical"),"Tactical (Range-inspired 3D)" if modern_available else "Tactical (assets unavailable)")
	for index in MODES.size():graphics_popup.set_item_checked(index,MODES[index]==graphics_mode)
	for level in BOUNCE_NAMES.size():bounce_popup.set_item_checked(level,level==surface_bounce)
	if model_quality_popup!=null:
		for level in MODEL_QUALITY_NAMES.size():
			var ok_lvl:bool=level in model_quality_tiers
			model_quality_popup.set_item_checked(level,level==model_quality)
			model_quality_popup.set_item_disabled(level,not ok_lvl)
			model_quality_popup.set_item_tooltip(level,(MODEL_QUALITY_TOOLTIPS[level] if ok_lvl else "Install local-art/pc-tactical-tripo-v1 to enable.") if hud_style=="tactical" else "")
	for index in HUD_STYLES.size():hud_popup.set_item_checked(index,HUD_STYLES[index]==hud_style)
	if wilson_popup!=null:
		for index in WILSON_STYLES.size():
			wilson_popup.set_item_checked(index,WILSON_STYLES[index]==wilson_style)
			wilson_popup.set_item_disabled(index,WILSON_STYLES[index]=="ega" and not black_wilson_available)
	for key in quality_menus:
		var menu: PopupMenu=quality_menus[key]
		for index in menu.item_count: menu.set_item_checked(index,menu.get_item_id(index)==quality[key])
	var fs_index := graphics_popup.get_item_index(103)
	if fs_index>=0: graphics_popup.set_item_checked(fs_index,fullscreen_enabled)
	var rm_index := graphics_popup.get_item_index(104)
	if rm_index>=0: graphics_popup.set_item_checked(rm_index,reduced_motion)
	graphics_popup.set_item_text(graphics_popup.get_item_index(101),quality_error if not quality_error.is_empty() else preference_note if not preference_note.is_empty() else presentation_note if not presentation_note.is_empty() else "Antialiasing applies to Genesis Upscaled, Modern and Tactical scenery")
	for index in speed_popup.item_count:
		speed_popup.set_item_checked(index,speed_popup.get_item_id(index)==speed)
		speed_popup.set_item_disabled(index,busy)
	var refused: bool=busy or not checkpoints_unavailable.is_empty()
	for slot in range(1,6):
		save_popup.set_item_disabled(save_popup.get_item_index(slot),refused)
		var available := _has_slot(slot)
		var saved := _slot_entry(slot)
		var stored := "empty" if saved.is_empty() else str(saved.get("saved_at","saved")) if available else "invalid or incompatible"
		# Saving names what it replaces, as Load does.
		save_popup.set_item_text(save_popup.get_item_index(slot),("Slot %d (empty)"%slot if saved.is_empty() else "Slot %d (overwrite %s)"%[slot,stored])+(" ("+shortcut_prefix()+"S)" if slot==1 else ""))
		load_popup.set_item_disabled(load_popup.get_item_index(slot),refused or not available)
		load_popup.set_item_text(load_popup.get_item_index(slot),"Slot %d (%s)"%[slot,stored]+(" ("+shortcut_prefix()+"L)" if slot==1 else ""))
	load_popup.set_item_disabled(load_popup.get_item_index(0),refused or not _has_slot(0))
	load_popup.set_item_text(load_popup.get_item_index(0),"Undo last load ("+shortcut_prefix()+"Shift+L)")
	# Overwritten archives are listed only while the host advertises them, so
	# the menu never offers an operation the host would reject.
	for index in range(load_popup.item_count-1,-1,-1):
		if load_popup.get_item_id(index)>=PREVIOUS_ID: load_popup.remove_item(index)
	for slot in range(1,6):
		var previous := _previous_save(slot)
		if previous.is_empty(): continue
		if load_popup.get_item_index(PREVIOUS_ID)<0: load_popup.add_separator("",PREVIOUS_ID)
		load_popup.add_item("Overwritten slot %d (%s)"%[slot,previous],PREVIOUS_ID+slot)
		load_popup.set_item_disabled(load_popup.get_item_index(PREVIOUS_ID+slot),refused)
	session_popup.set_item_disabled(session_popup.get_item_index(101),not settings_available)
	session_popup.set_item_text(session_popup.get_item_index(100),state_message)
