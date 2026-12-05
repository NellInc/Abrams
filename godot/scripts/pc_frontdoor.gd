extends Control
## Presentation-only cover and Extras. The viewer owns the guest and shutdown.
signal game_selected(destination: String)
signal quit_selected
signal original_selected
signal settings_closed
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
var menu: MenuBar
var main: Node3D
var stage: SubViewport
var stage_container: SubViewportContainer
var artwork: Control
var settings_page: Control
var settings_columns: GridContainer
var settings_error: Label
var _settings_overlay := false
var _audio_drag_dirty := false
var route_panel: Control
var route_message: Label
var route_progress: ProgressBar
var route_cancel: Button
var original_button: Button
var busy := false
signal route_cancel_requested
# Re-reads each open Settings control from the menu, so a change made
# elsewhere (the browser toolbar or a chord) never leaves it stale.
var settings_sync: Array[Callable] = []

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	theme=InterfaceTheme.build()
	stage_container=SubViewportContainer.new()
	stage_container.stretch=true
	add_child(stage_container)
	stage_container.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	stage=SubViewport.new()
	stage.own_world_3d=true
	stage.gui_embed_subwindows=true
	stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	stage_container.add_child(stage)
	main=load("res://scenes/main.tscn").instantiate()
	main.embedded=true
	stage.add_child(main)
	main.game_selected.connect(func(choice):game_selected.emit(choice))
	main.settings_selected.connect(open_settings)
	main.artwork_selected.connect(open_artwork)
	main.mission_guide_selected.connect(open_mission_guide)
	main.quit_selected.connect(func():quit_selected.emit())
	menu.mix_changed.connect(_apply_mix)
	menu.mix_changed.connect(sync_settings)
	menu.focus_mute_state_changed.connect(_apply_focus_mute)
	for changed: Signal in [menu.graphics_selected,menu.hud_style_selected,menu.quality_selected,menu.fullscreen_toggled,menu.reduced_motion_toggled,menu.focus_mute_changed]:
		changed.connect(func(_a=null,_b=null):sync_settings.call_deferred())
	_apply_mix()
	resized.connect(_resize_settings)
	set_active(false)

func _apply_focus_mute(muted: bool) -> void:
	if not is_instance_valid(main) or main.sound == null: return
	if muted:
		main.sound.volume = 0.0
		main.sound.stop_all()
	else:
		_apply_mix()

func _apply_mix() -> void:
	var focus_muted: bool = menu != null and menu.mute_when_unfocused and not menu.window_focused
	main.sound.volume=0.0 if focus_muted else 0.65*float(menu.settings.master)/100.0
	main.sound.effects_volume=float(menu.settings.effects)/100.0
	main.sound.voice_volume=float(menu.settings.voice)/100.0
	main.sound.engine_volume=float(menu.settings.motors)/100.0
	for cue in main.sound.EFFECT_CUES:main.sound.cue_volumes[cue]=float(menu.settings[cue])/100.0
	main.sound.refresh_effect_gains()

func set_active(active: bool) -> void:
	visible=active
	process_mode=Node.PROCESS_MODE_INHERIT if active else Node.PROCESS_MODE_DISABLED
	stage.render_target_update_mode=SubViewport.UPDATE_ALWAYS if active else SubViewport.UPDATE_DISABLED
	if not active:main.sound.stop_all()
	else:
		main.commands.clear()
		main.ui.rebuild_buttons()

func _panel() -> MarginContainer:
	var panel := PanelContainer.new()
	var style := StyleBoxFlat.new()
	style.bg_color=Color("0d1712")
	panel.add_theme_stylebox_override("panel",style)
	add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	for side in ["left","right","top","bottom"]: margin.add_theme_constant_override("margin_"+side,28)
	panel.add_child(margin)
	return margin

func _label(value: String, font_size := 20) -> Label:
	var label := Label.new()
	label.text=value
	label.add_theme_font_size_override("font_size",font_size)
	return label

func _set_stage_paused(paused: bool) -> void:
	if not is_instance_valid(stage) or not is_instance_valid(main): return
	stage.render_target_update_mode=SubViewport.UPDATE_DISABLED if paused or not visible else SubViewport.UPDATE_ALWAYS
	main.process_mode=Node.PROCESS_MODE_DISABLED if paused else Node.PROCESS_MODE_INHERIT
	if paused: main.sound.stop_all()

func _channel_bank_loaded(channel: String) -> bool:
	if menu==null or menu.audio==null or channel not in menu.BROWSER_OMITTED: return true
	if channel in ["foley","interface","fire"]:
		return menu.audio.supplemental!=null and not menu.audio.supplemental.streams.is_empty()
	var world=menu.audio.world_audio
	if world==null: return false
	var target: String=world.CUE_PLAYERS.get(channel,channel)
	if channel == "missileflight": return world.streams.has(target) or world.rocket_stream != null
	return world.streams.has(target)

func _close_artwork() -> void:
	if not is_instance_valid(artwork): return
	artwork.queue_free()
	artwork=null
	main.show()
	main.process_mode=Node.PROCESS_MODE_INHERIT

func open_settings(overlay := false) -> void:
	if is_instance_valid(settings_page): return
	_close_artwork()
	_settings_overlay=overlay
	if overlay:
		visible=true
		process_mode=Node.PROCESS_MODE_INHERIT
	main.ui.hide()
	_set_stage_paused(true)
	var margin := _panel()
	settings_page=margin.get_parent()
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation",18)
	margin.add_child(stack)
	stack.add_child(_label("SETTINGS",36))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical=Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode=ScrollContainer.SCROLL_MODE_DISABLED
	# Keyboard navigation scrolls the focused control into view.
	scroll.follow_focus=true
	stack.add_child(scroll)
	settings_columns=GridContainer.new()
	settings_columns.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	settings_columns.add_theme_constant_override("h_separation",48)
	settings_columns.add_theme_constant_override("v_separation",24)
	scroll.add_child(settings_columns)
	var display := _settings_group("DISPLAY")
	var modes: Array=menu.available_graphics_modes()
	var names: Array=[]
	for mode in modes:names.append({"ega":"EGA","ega_upscaled":"EGA Upscaled","genesis":"Genesis","upscaled":"Genesis Upscaled","modern":"Modern","tactical":"Tactical"}[mode])
	_choice(display,"Graphics",modes,names,func():return menu.graphics_mode,menu.choose_graphics)
	_choice(display,"HUD style",menu.HUD_STYLES,["Restored","Tactical"],func():return menu.hud_style,menu.choose_hud_style)
	_choice(display,"Antialiasing",menu.QUALITY_LEVELS.msaa,["Off","2x","4x","8x"],func():return menu.quality.msaa,func(value):menu.choose_quality("msaa",value))
	_choice(display,"Texture filtering",menu.QUALITY_LEVELS.anisotropy,["Off","2x","4x","8x","16x"],func():return menu.quality.anisotropy,func(value):menu.choose_quality("anisotropy",value))
	if not OS.has_feature("web"):
		_toggle(display,"Fullscreen",func():return menu.fullscreen_enabled,func(enabled):if enabled!=menu.fullscreen_enabled: menu.toggle_fullscreen())
	_toggle(display,"Reduced motion",func():return menu.reduced_motion,menu.choose_reduced_motion)
	_toggle(display,"Mute audio when unfocused",func():return menu.mute_when_unfocused,menu.choose_focus_mute)
	var reset_display := Button.new()
	reset_display.text="RESTORE FULL-QUALITY DEFAULTS"
	reset_display.custom_minimum_size.y=38
	reset_display.pressed.connect(func():menu.reset_quality();_show_settings_error())
	display.add_child(reset_display)
	var audio := _settings_group("AUDIO")
	var reset_audio := Button.new()
	reset_audio.text="RESTORE DEFAULT MIX"
	reset_audio.custom_minimum_size.y=38
	reset_audio.pressed.connect(func():menu.reset_mix();_show_settings_error())
	audio.add_child(reset_audio)
	var core_heading := _label("Core Mix",18)
	core_heading.modulate=Color("c8d2bc")
	audio.add_child(core_heading)
	var individual_toggle := Button.new()
	individual_toggle.toggle_mode=true
	individual_toggle.custom_minimum_size.y=36
	var individual_box := VBoxContainer.new()
	individual_box.add_theme_constant_override("separation",12)
	individual_box.visible=false
	var core_channels := ["master","effects","voice","motors","music"]
	# Vehicle engines and ambience beds; every other individual cue belongs to
	# combat or the cockpit, whatever its position in the saved-settings order.
	var world_channels := ["river","hind","field","cow","t80","t72","brdm","btr","t64","bmp","m60","t55","tank","m113","bradley","woodland","truck","tracks","trackedfallback","wheeledfallback"]
	var channels: Array = menu.audio_channels()
	var ordered: Array = channels.filter(func(c): return c in core_channels)
	ordered.append_array(channels.filter(func(c): return c not in core_channels and c not in world_channels))
	ordered.append_array(channels.filter(func(c): return c in world_channels))
	var group_titles := {"combat":"Combat & Cockpit Cues","world":"Battlefield & World Beds"}
	var loaded_extra := 0
	var section_headings := {}
	var section_loaded := {"combat":0,"world":0}
	var current_group := ""
	for channel in ordered:
		var is_core: bool = channel in core_channels
		var group: String = "" if is_core else ("world" if channel in world_channels else "combat")
		if group!=current_group and not group.is_empty():
			current_group = group
			var heading := _label(group_titles[group],18)
			heading.modulate=Color("c8d2bc")
			individual_box.add_child(heading)
			section_headings[group] = heading
		var row := VBoxContainer.new()
		var parent_box: VBoxContainer = audio if is_core else individual_box
		parent_box.add_child(row)
		var title := _label(menu.TITLES[channel]+": %d%%"%menu.settings[channel])
		var slider := audio_slider(channel,title)
		var bank_loaded := _channel_bank_loaded(channel)
		if not bank_loaded:
			row.visible=false
		elif not is_core:
			loaded_extra += 1
			if section_loaded.has(current_group): section_loaded[current_group] += 1
		row.add_child(title)
		row.add_child(slider)
	for group_key in section_headings:
		section_headings[group_key].visible = section_loaded.get(group_key,0) > 0
	individual_toggle.text="SHOW INDIVIDUAL CHANNELS (%d)"%loaded_extra
	individual_toggle.visible=loaded_extra>0
	individual_toggle.toggled.connect(func(expanded):
		individual_box.visible=expanded
		individual_toggle.text=("HIDE INDIVIDUAL CHANNELS" if expanded else "SHOW INDIVIDUAL CHANNELS (%d)"%loaded_extra))
	audio.add_child(individual_toggle)
	audio.add_child(individual_box)
	settings_error=_label("",16)
	settings_error.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	stack.add_child(settings_error)
	var back := Button.new()
	back.text="RETURN TO GAME" if overlay else "MAIN MENU"
	back.custom_minimum_size.y=44
	stack.add_child(back)
	back.pressed.connect(close_settings)
	_resize_settings()
	_show_settings_error()
	back.grab_focus()

## A drag applies each gain live and saves once on release, instead of writing
## the settings file and rebuilding every Audio submenu on each slider tick.
## Clicks, keys and the wheel have no drag and save at once.
func audio_slider(channel: String, title: Label) -> HSlider:
	var slider := HSlider.new()
	slider.name="mix_"+channel
	slider.min_value=0;slider.max_value=100;slider.step=1
	slider.value=menu.settings[channel]
	slider.custom_minimum_size.y=28
	var dragging := [false]
	slider.drag_started.connect(func(): dragging[0]=true)
	slider.drag_ended.connect(func(changed):
		dragging[0]=false
		if changed:
			_audio_drag_dirty=false
			menu.choose(channel,int(slider.value))
		_show_settings_error())
	slider.value_changed.connect(func(value):
		if dragging[0]: _audio_drag_dirty=true
		menu.choose(channel,int(value),not dragging[0])
		title.text=menu.TITLES[channel]+": %d%%"%menu.settings[channel]
		_show_settings_error())
	settings_sync.append(func():
		if is_instance_valid(slider) and not dragging[0]:
			slider.set_value_no_signal(menu.settings[channel])
			title.text=menu.TITLES[channel]+": %d%%"%menu.settings[channel])
	return slider

func _settings_group(title: String) -> VBoxContainer:
	var group := VBoxContainer.new()
	group.size_flags_horizontal=Control.SIZE_EXPAND_FILL
	group.add_theme_constant_override("separation",16)
	settings_columns.add_child(group)
	group.add_child(_label(title,24))
	return group

func _choice(parent: Control, title: String, values: Array, names: Array, current: Callable, action: Callable) -> void:
	parent.add_child(_label(title))
	var choice := OptionButton.new()
	choice.custom_minimum_size.y=40
	for name in names:choice.add_item(str(name))
	choice.select(values.find(current.call()))
	settings_sync.append(func():if is_instance_valid(choice):choice.select(values.find(current.call())))
	parent.add_child(choice)
	choice.item_selected.connect(func(index):action.call(values[index]);_show_settings_error())

func _toggle(parent: Control, title: String, current: Callable, action: Callable) -> void:
	var box := CheckBox.new()
	box.text=title
	box.button_pressed=bool(current.call())
	box.custom_minimum_size.y=36
	settings_sync.append(func():if is_instance_valid(box):box.set_pressed_no_signal(bool(current.call())))
	parent.add_child(box)
	box.toggled.connect(func(enabled):action.call(enabled);_show_settings_error())

func sync_settings() -> void:
	if not is_instance_valid(settings_page): return
	for sync in settings_sync: sync.call()
	_show_settings_error()

func _show_settings_error() -> void:
	if is_instance_valid(settings_error):settings_error.text="\n".join([menu.quality_error,menu.preference_note,menu.presentation_note,menu.save_error].filter(func(note):return not note.is_empty()))

func _resize_settings() -> void:
	if is_instance_valid(settings_columns):settings_columns.columns=2 if size.x>=900 else 1

func close_settings() -> void:
	if _audio_drag_dirty and menu!=null:
		_audio_drag_dirty=false
		menu._commit(true)
	var was_overlay := _settings_overlay
	_settings_overlay=false
	if is_instance_valid(settings_page):settings_page.queue_free()
	settings_page=null;settings_columns=null;settings_error=null;settings_sync.clear()
	if was_overlay:
		# The overlay paused and hid the cover; restore it so a later return
		# to the cover shows a live menu instead of a frozen, empty stage.
		main.process_mode=Node.PROCESS_MODE_INHERIT
		main.ui.show()
		set_active(false)
		settings_closed.emit()
	else:
		_set_stage_paused(false)
		main.ui.show();main.set_screen("menu")

func settings_overlay_open() -> bool:
	return _settings_overlay and is_instance_valid(settings_page)

func open_artwork() -> void:
	if is_instance_valid(artwork): return
	main.ui.hide();main.hide();main.process_mode=Node.PROCESS_MODE_DISABLED
	main.sound.stop_all()
	artwork=load("res://scenes/art_review.tscn").instantiate()
	artwork.embedded=true
	stage.add_child(artwork)
	artwork.return_requested.connect(func():
		if is_instance_valid(artwork): artwork.queue_free()
		artwork=null
		main.show();main.process_mode=Node.PROCESS_MODE_INHERIT
		main.ui.show();main.set_screen("extras"),CONNECT_ONE_SHOT)

func open_mission_guide() -> void:
	if menu:
		menu.open_reference("field-guide.html")
	elif is_inside_tree():
		InterfaceTheme.show_reference(get_tree().root,"field-guide.html","tactical")

func show_route(message: String, failed := false, progress := -1.0) -> void:
	_close_artwork()
	busy=true;main.ui.hide()
	_set_stage_paused(true)
	var created := not is_instance_valid(route_panel)
	var was_failed := is_instance_valid(original_button) and original_button.visible
	if created:
		var margin := _panel()
		route_panel=margin.get_parent()
		var stack := VBoxContainer.new()
		stack.alignment=BoxContainer.ALIGNMENT_CENTER
		stack.add_theme_constant_override("separation",24)
		margin.add_child(stack)
		route_message=_label("",24)
		route_message.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
		stack.add_child(route_message)
		route_progress=ProgressBar.new()
		route_progress.min_value=0.0;route_progress.max_value=100.0
		route_progress.custom_minimum_size.y=24
		stack.add_child(route_progress)
		route_cancel=Button.new();route_cancel.text="BACK TO MENU"
		route_cancel.custom_minimum_size.y=48
		stack.add_child(route_cancel)
		route_cancel.pressed.connect(func():route_cancel_requested.emit())
		original_button=Button.new();original_button.text="CONTINUE ORIGINAL GAME"
		original_button.custom_minimum_size.y=48
		stack.add_child(original_button)
		original_button.pressed.connect(func():original_selected.emit())
		var quit := Button.new();quit.text="QUIT"
		quit.custom_minimum_size.y=48
		stack.add_child(quit)
		quit.pressed.connect(func():quit_selected.emit())
	route_message.text=message
	if is_instance_valid(route_progress):
		route_progress.visible=not failed and progress>=0.0
		if progress>=0.0: route_progress.value=clampf(progress*100.0,0.0,100.0)
	if is_instance_valid(route_cancel):
		route_cancel.visible=not failed
	original_button.visible=failed
	if failed:original_button.grab_focus()
	elif (created or was_failed) and is_instance_valid(route_cancel):route_cancel.grab_focus()

func clear_route() -> void:
	busy=false
	if is_instance_valid(route_panel):route_panel.queue_free()
	route_panel=null;route_progress=null;route_cancel=null;original_button=null;route_message=null
	_set_stage_paused(false)
	main.ui.show();main.set_screen("menu")

func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo and event.keycode==KEY_ESCAPE:
		var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
		if reader!=null and reader.visible:
			reader.close_reader()
			if menu: menu.release_keys=true
			if get_viewport(): get_viewport().set_input_as_handled()
			return
		if is_instance_valid(settings_page):
			if menu: menu.release_keys=true
			close_settings()
			if get_viewport(): get_viewport().set_input_as_handled()
		elif is_instance_valid(route_panel) and is_instance_valid(route_cancel) and route_cancel.visible:
			route_cancel_requested.emit()
			if get_viewport(): get_viewport().set_input_as_handled()

func drain_for_shutdown() -> bool:
	return await main.sound.drain_for_shutdown()
