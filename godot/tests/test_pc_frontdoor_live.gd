extends "res://scripts/pc_bridge_viewer.gd"
## Actual native Play, isolated output/saves; only ordinary original keys.
var checks:=0
var errors:Array[String]=[]
var test_started:=false
var test_done:=false
var reports_done:=false
var deadline:=Time.get_ticks_msec()+240000
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:errors.append(label);printerr("FAIL: "+label)
func wait_until(predicate:Callable,label:String)->bool:
	var end:=Time.get_ticks_msec()+120000
	while not predicate.call() and bridge.failure.is_empty() and Time.get_ticks_msec()<end:
		await process_frame
	var ok:bool=predicate.call()
	check(ok,label)
	return ok
func settle(n:=6)->void:
	for i in n:
		await process_frame
		RenderingServer.force_draw(false)
		RenderingServer.force_sync()
func shot(name:String)->void:
	await settle()
	check(root.get_texture().get_image().save_png(output.path_join(name+".png"))==OK,"capture "+name)
func key(code:int,pressed:bool)->void:
	var event:=InputEventKey.new();event.keycode=code;event.pressed=pressed
	Input.parse_input_event(event)
func click(button:Button)->void:
	var at:=button.get_global_rect().get_center()
	for pressed in [true,false]:
		var event:=InputEventMouseButton.new()
		event.button_index=MOUSE_BUTTON_LEFT;event.position=at;event.pressed=pressed
		Input.parse_input_event(event)
		await process_frame
	await settle(2)
func pulse(code:int)->void:
	audio_menu.window_focused=true
	audio_menu.focus_release_keys=false
	audio_menu.release_keys=false
	key(code,true)
	var before:=samples
	await wait_until(func():return samples>=before+10,"original key press processed")
	key(code,false)
	before=samples
	await wait_until(func():return samples>=before+30 or _frontdoor_blocked(),"original key released")
func button_named(label:String)->Button:
	for entry in frontdoor.main.ui.buttons:
		if entry.node.text==label:return entry.node
	check(false,"button present: "+label)
	return Button.new()
func source_has(text:String)->bool:
	return _decoded_image!=null and text in frontdoor_route.proof.verified_text(_decoded_image,previous_presentation)
func mix_slider(channel:String)->HSlider:
	var found:HSlider=frontdoor.settings_page.find_child("mix_"+channel,true,false)
	check(found!=null,"slider present: "+channel)
	return found if found!=null else HSlider.new()
func check_fit()->void:
	for entry in frontdoor.main.ui.buttons:
		var b:Button=entry.node
		var width:float=b.get_theme_font("font").get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x
		check(width+b.get_theme_stylebox("normal").get_minimum_size().x<=b.size.x,"label fits: "+b.text)
func run_test()->void:
	audio_menu.config_path=output.path_join("audio.cfg")
	audio_menu.quality_config_path=output.path_join("graphics.cfg")
	check(_frontdoor_blocked() and frontdoor.visible,"ordinary Play lands on cover")
	check(frontdoor.stage.msaa_3d==PlayDisplay.MSAA_LEVELS[audio_menu.quality.msaa] and frontdoor.stage.anisotropic_filtering_level==PlayDisplay.ANISOTROPY_LEVELS[audio_menu.quality.anisotropy],"cover stage starts with the saved quality")
	check(frontdoor.main.embedded and not auto_accept_quit,"embedded scene cannot own quit")
	check(frontdoor.main.ui.buttons.map(func(entry):return entry.node.text)==["SCENARIO","CAMPAIGN","M1-INFO","SETTINGS","EXTRAS","QUIT"],"six main actions")
	var id:int=bridge.next_id
	await shot("01-main-1280")
	root.size=Vector2i(1152,648);await shot("02-main-wide");check_fit()
	root.size=Vector2i(640,480);await shot("03-main-compact");check_fit()
	check(bridge.next_id==id,"idle cover freezes original guest")
	await click(button_named("SETTINGS"))
	check(is_instance_valid(frontdoor.settings_page),"pointer reaches embedded Settings button")
	await shot("04-settings-compact")
	check(frontdoor.settings_columns.columns==1,"compact settings scroll in one column")
	var sliders=frontdoor.settings_page.find_children("*","HSlider",true,false)
	check(sliders.size()==audio_menu.audio_channels().size(),"all group, individual and private world mix channels accessible: %d of %d"%[sliders.size(),audio_menu.audio_channels().size()])
	sliders[0].value=31
	check(audio_menu.settings.master==31 and is_equal_approx(frontdoor.main.sound.volume,0.65*0.31),"settings and practice share master volume")
	for channel in ["cannon","engine","turret","radio","switch"]:
		var percent := 0 if channel=="engine" else 40
		mix_slider(channel).value=percent
		check(audio_menu.settings[channel]==percent and is_equal_approx(frontdoor.main.sound.cue_gain(channel),float(percent)/100.0),"settings and practice share individual gain: "+channel)
	for channel in ["river","hind","field","cow","t80","tank"]:
		mix_slider(channel).value=0 if channel=="hind" else 37
		check(audio_menu.settings[channel]==(0 if channel=="hind" else 37) and (pc_audio==null or pc_audio.mix[channel]==audio_menu.settings[channel]),"Settings updates private world gain: "+channel)
	var options=frontdoor.settings_page.find_children("*","OptionButton",true,false)
	var old_mode:String=audio_menu.graphics_mode
	options[0].item_selected.emit(0)
	check(audio_menu.graphics_mode=="ega" and tandem_frame.graphics_mode=="ega","Settings applies actual graphics controller")
	audio_menu.choose_graphics(old_mode)
	await settle(2)
	check(options[0].selected==audio_menu.available_graphics_modes().find(old_mode),"open Settings follows a mode chosen elsewhere")
	audio_menu.choose("master",44)
	check(sliders[0].value==44,"open Settings follows a mix changed elsewhere")
	var old_msaa:int=audio_menu.quality.msaa
	options[2].item_selected.emit(1)
	check(audio_menu.quality.msaa==2 and frontdoor.stage.msaa_3d==Viewport.MSAA_2X,"cover and practice share graphics quality settings")
	audio_menu.choose_quality("msaa",old_msaa)
	root.size=Vector2i(1152,648);await shot("05-settings-wide")
	check(frontdoor.settings_columns.columns==2,"wide settings uses two columns")
	if "--settings-only" in OS.get_cmdline_user_args():
		var scroll: ScrollContainer=frontdoor.settings_columns.get_parent()
		scroll.scroll_vertical=int(scroll.get_v_scroll_bar().max_value)
		await shot("06-settings-individual")
		check(bridge.next_id==id,"individual settings never advance original guest")
		test_done=true
		frontdoor.main.request_quit()
		return
	frontdoor.close_settings()
	await click(button_named("EXTRAS"))
	check(frontdoor.main.screen=="extras","pointer reaches embedded Extras button")
	await shot("06-extras")
	check(frontdoor.main.ui.buttons.map(func(entry):return entry.node.text)==["COMPARE ARTWORK","MISSION GUIDE","MAIN MENU"],"Extras offers Compare Artwork, Mission Guide and Main Menu")
	button_named("COMPARE ARTWORK").pressed.emit()
	await shot("07-artwork")
	check(frontdoor.artwork.embedded and not auto_accept_quit,"artwork retains viewer shutdown authority")
	frontdoor.artwork._back();await settle()
	check(frontdoor.main.screen=="extras","artwork returns to Extras")
	check(not audio_menu.request_state("save_state",1) and pending_state_command.is_empty(),"Extras cannot save the hidden guest")
	check(bridge.next_id==id,"settings and artwork also freeze guest")
	frontdoor.main.set_screen("menu")
	await settle()
	key(KEY_ENTER,true);await process_frame;key(KEY_ENTER,false)
	await settle(2)
	check(frontdoor.busy,"keyboard activates focused Scenario button on release")
	if not frontdoor.busy:_close();return
	key(KEY_ENTER,true)
	if not await wait_until(func():return not _frontdoor_blocked(),"Scenario route completes"):_close();return
	var held_samples:=samples
	await wait_until(func():return samples>=held_samples+60,"held activation key quarantined after handoff")
	check(source_has("MISSION:") and source_has("SKILL:"),"Scenario opens original setup without Begin")
	key(KEY_ENTER,false)
	await shot("08-scenario")
	# In-game Settings during an original route must stay open and frozen.
	var guest_id:int=bridge.next_id
	_open_ingame_settings()
	await settle(12)
	check(frontdoor.settings_overlay_open() and frontdoor.visible and _frontdoor_blocked(),"in-game Settings stays open during an original route")
	check(bridge.next_id==guest_id,"in-game Settings freezes the original guest")
	await shot("08b-ingame-settings")
	frontdoor.close_settings()
	await settle(4)
	check(not _frontdoor_blocked() and play_display.visible and not frontdoor.visible,"closing in-game Settings returns to the original game")
	await pulse(KEY_ESCAPE)
	if not await wait_until(func():return _frontdoor_blocked(),"original scenario cancel returns to cover"):_close();return
	check(frontdoor.main.ui.visible and frontdoor.main.process_mode!=Node.PROCESS_MODE_DISABLED,"cover menu is visible and live after in-game Settings")
	button_named("CAMPAIGN").pressed.emit()
	if not await wait_until(func():return not _frontdoor_blocked(),"Campaign route completes"):_close();return
	check(source_has("BEGIN") and not source_has("NAME:"),"Campaign stops before original name/save choice")
	await shot("09-campaign")
	await pulse(KEY_ENTER)
	check(source_has("NAME:") and not _frontdoor_blocked(),"campaign name entry stays in original game")
	await pulse(KEY_N)
	await pulse(KEY_ESCAPE)
	check(not _frontdoor_blocked(),"name cancellation retains campaign dropdown")
	await pulse(KEY_ESCAPE)
	if not await wait_until(func():return _frontdoor_blocked(),"campaign cancellation returns to cover"):_close();return
	await settle()
	button_named("M1-INFO").pressed.emit()
	if not await wait_until(func():return not _frontdoor_blocked(),"M1-Info route completes"):_close();return
	check(source_has("CREW") and source_has("AMMO") and source_has("ARMAMENT"),"M1-Info opens the original information menu")
	await shot("10-m1-info")
	await pulse(KEY_ENTER)
	check(source_has("GUNNER") and source_has("LOADER") and not _frontdoor_blocked(),"original crew page stays in the original game")
	await pulse(KEY_ESCAPE)
	check(source_has("CREW") and not _frontdoor_blocked(),"page close returns to the original information menu")
	await pulse(KEY_ESCAPE)
	if not await wait_until(func():return _frontdoor_blocked(),"information close returns to cover"):_close();return
	check(frontdoor.main.screen=="menu","M1-Info returns to the main menu")
	test_done=true
	frontdoor.main.request_quit()
func _process(delta:float)->bool:
	if frontdoor_shown and not test_started and bridge.failure.is_empty():
		test_started=true;run_test.call_deferred()
	if Time.get_ticks_msec()>deadline and not closing:
		check(false,"live test deadline");_close()
	var parent_result: bool = super._process(delta)
	if closing and bridge.has_exited() and audio_drained and not reports_done:
		reports_done=true
		check(test_done,"all frontend routes completed")
		check(bridge.failure.is_empty() and bridge.exit_code()==0,"embedded Quit drains audio and closes original host")
		FileAccess.open(output.path_join("report.json"),FileAccess.WRITE).store_string(JSON.stringify({"checks":checks,"errors":errors,"samples":samples,"bridge_failure":bridge.failure},"  "))
		print("PC_FRONTDOOR_LIVE: %d checks, %d errors"%[checks,errors.size()])
		if not errors.is_empty():quit(1);return false
	return parent_result
