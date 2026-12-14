extends "res://scripts/pc_bridge_viewer.gd"
## Production key events, same-frame GFX, state restore and FF parity.
var exercising := false
var errors: Array[String] = []
var checks := 0
var last_packet: Dictionary = {}
var state_results: Array[Dictionary] = []
var mode_images := {}

func require_shortcut_focus() -> bool:
	if "--request-profile-focus" not in OS.get_cmdline_user_args():return true
	# Cold boot may finish before macOS activates the window. Ask once on
	# the frozen frame and wait for the real menu and keyboard quarantine.
	if not root.has_focus():root.grab_focus()
	var deadline:=Time.get_ticks_msec()+60000
	var stable_since:=0
	while not closing and bridge.failure.is_empty() and Time.get_ticks_msec()<deadline:
		if not root.has_focus() or not audio_menu.window_focused or not audio_menu.open_menus.is_empty() or not Keyboard.held().is_empty():
			stable_since=0
		elif stable_since==0:stable_since=Time.get_ticks_msec()
		elif Time.get_ticks_msec()-stable_since>=250:
			print("PC_SHORTCUT_FOCUS: ready at sample ",samples)
			root.focus_exited.connect(func():print("PC_SHORTCUT_FOCUS: lost at sample ",samples))
			return true
		await process_frame
	if bridge.failure.is_empty():bridge.failure="Live shortcuts require real keyboard focus"
	exercising=false
	_close()
	return false

func rendered_frame() -> Image:
	# Bridge replies arrive during _process; let queued CanvasItem redraws finish.
	await process_frame
	# An occluded macOS window can stop emitting frame_post_draw indefinitely.
	# Flush this owned test viewport explicitly; no guest frame is advanced.
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	return tandem_viewport.get_texture().get_image()

func shortcut(code: int, shift: bool=false) -> void:
	if "--request-profile-focus" in OS.get_cmdline_user_args():
		print("PC_SHORTCUT_INPUT: ",JSON.stringify({"code":code,"shift":shift,"sample":samples,
			"focus":root.has_focus(),"menu_focus":audio_menu.window_focused,
			"open_menus":audio_menu.open_menus.size(),"release_keys":audio_menu.release_keys}))
		check(root.has_focus() and audio_menu.window_focused,"lost real keyboard focus before shortcut at sample "+str(samples))
	for pressed in [true,false]:
		var event:=InputEventKey.new()
		event.keycode=code;event.pressed=pressed;event.shift_pressed=shift
		event.meta_pressed=audio_menu.shortcut_is_macos
		event.ctrl_pressed=not audio_menu.shortcut_is_macos
		event.alt_pressed=not audio_menu.shortcut_is_macos
		root.push_input(event)
		check(audio_menu.game_keys([String.chr(code).to_lower()]).is_empty(),"shortcut letter is withheld from original")
		await process_frame
	audio_menu.game_keys([])

func check(ok: bool, label: String) -> void:
	checks+=1
	if not ok and errors.size()<30:errors.append(label)

func _capture_deadline_msec() -> int:return 600000

func _process(delta: float) -> bool:
	if not exercising:return super._process(delta)
	for message in bridge.poll():
		if message.type=="state_result":_state_result(message)
		else:_apply_sample(message)
	return false

func _apply_sample(message: Dictionary) -> void:
	last_packet=message.duplicate(true)
	super._apply_sample(message)

func _state_result(message: Dictionary) -> void:
	state_results.append(message.duplicate(true))
	super._state_result(message)

func wait_reply() -> bool:
	var deadline:=Time.get_ticks_msec()+60000
	while bridge.pending and bridge.failure.is_empty() and Time.get_ticks_msec()<deadline:await process_frame
	check(not bridge.pending and bridge.failure.is_empty(),"bounded production reply: "+bridge.failure)
	return not bridge.pending and bridge.failure.is_empty()

func state_action(operation: String, slot: int) -> void:
	var before:=state_results.size()
	await shortcut(KEY_S if operation=="save_state" else KEY_L,slot==0)
	check(not pending_state_command.is_empty(),"keyboard dispatches "+operation)
	_send_state_command()
	if not await wait_reply():return
	check(state_results.size()==before+1 and state_results[-1].get("success",false),"state operation succeeds: "+operation)
	check(not state_control_pending and not audio_menu.busy,"state control releases transport")
	check(pc_audio.failure.is_empty(),"audio timeline healthy after "+operation)

func advance(multiplier: int) -> void:
	audio_menu.speed_popup.id_pressed.emit(multiplier)
	capture=false
	elapsed=1.0/fps
	check(_advance_live_frame(),"production speed request dispatched: "+str(multiplier))
	capture=true # test driver prevents the next automatic request, not this one.
	await wait_reply()
	check(pc_audio.transport_muted==(multiplier>1),"accelerated original frames are muted")
	check(pc_audio.failure.is_empty(),"accelerated audio consumed without failure")

func _capture() -> void:
	exercising=true
	check(previous_program.get("name")=="SIM" and not previous.is_empty(),"ordinary cold boot reaches SIM")
	if audio_menu==null:
		printerr("FAIL: production menus missing; run with --trace --play --frame-audit --capture --output DIR")
		quit(1)
		return
	if not await require_shortcut_focus():return
	check(audio_menu.get_menu_count()==4,"production controls loaded")
	check(tandem_frame.native_graphics.loaded==not pc_only,"donor loading follows install mode")
	check(audio_menu.genesis_available==tandem_frame.native_graphics.loaded,"Genesis menu follows the loaded native pack")
	check(tandem_frame.modern_available and draw_view.modern_assets.ready,"Modern assets preloaded")
	check(draw_view.modern_prewarmed,"Modern shaders warmed before switching")
	var source:=picture.texture.get_image().get_data()
	var state_json:=JSON.stringify(previous)
	var original_samples:=samples
	var loads:int=tandem_frame.native_graphics.load_count
	var modern_reads:int=draw_view.modern_assets.disk_io_count
	var starting_mode: String=tandem_frame.graphics_mode
	var available: Array=audio_menu.available_graphics_modes()
	var start_index: int=available.find(starting_mode)
	for step in available.size()*2:
		var mode: String=available[(start_index+step+1)%available.size()]
		await shortcut(KEY_G)
		check(tandem_frame.graphics_mode==mode,"same-frame graphics mode: "+mode)
		check(source==picture.texture.get_image().get_data() and state_json==JSON.stringify(previous) and samples==original_samples,"mode switch does not execute or modify the original")
		await process_frame
		RenderingServer.force_draw(false);RenderingServer.force_sync()
		var rendered:=tandem_viewport.get_texture().get_image()
		if mode_images.has(mode):check(mode_images[mode]==rendered.get_data(),"returning to same mode is byte-identical: "+mode)
		mode_images[mode]=rendered.get_data()
		check(rendered.save_png(output.path_join("graphics-"+mode+".png"))==OK,"graphics screenshot")
	check(mode_images.ega!=mode_images.upscaled,"original and Upscaled presentations differ")
	check(mode_images.modern!=mode_images.upscaled,"Modern battlefield genuinely differs from Upscaled")
	if not pc_only:check(mode_images.genesis!=mode_images.upscaled,"Genesis and Upscaled presentations differ")
	check(tandem_frame.native_graphics.load_count==loads,"no image loading on graphics switches")
	check(draw_view.modern_assets.disk_io_count==modern_reads,"no Modern asset I/O on graphics switches")
	check(tandem_frame.graphics_mode==starting_mode,"two cycles return to initial mode")
	await state_action("save_state",1)
	check((await rendered_frame()).get_data()==mode_images[starting_mode],"saving leaves complete rendered frame unchanged")
	var normal:Dictionary={}
	for i in 15:await advance(1)
	var normal_image:=await rendered_frame()
	normal=last_packet.get("frame_audit",{}).duplicate(true)
	var normal_state:=JSON.stringify(previous)
	check(not normal.is_empty(),"normal replay has source RAM/video audit")
	await state_action("load_state",1)
	check((await rendered_frame()).get_data()==mode_images[starting_mode],"loading restores complete rendered cockpit")
	# The Session menu offers only normal and 8x; 7x1 + 1x8 replays the same fifteen frames.
	for multiplier in [1,1,1,1,1,1,1,8]:await advance(multiplier)
	check((await rendered_frame()).get_data()==normal_image.get_data(),"fast forward preserves complete rendered cockpit")
	check(last_packet.get("frame_audit",{})==normal,"1x and fast-forward execute the same fifteen original frames")
	var accelerated:Dictionary=last_packet.get("frame_audit",{}).duplicate(true)
	check(JSON.stringify(previous)==normal_state,"same complete game state after accelerated replay")
	audio_menu.speed_popup.id_pressed.emit(1)
	check(not pc_audio.transport_muted,"normal-speed audio resumes without stale queued speech")
	check(root.title==str(ProjectSettings.get_setting("application/config/name")),"fast forward restores the project window title")
	check(audio_menu.state_slots.any(func(row):return int(row.slot)==0 and row.get("exists",false)),"pre-load recovery available")
	# Move off the recovery point first, so a no-op undo cannot pass.
	for i in 3:await advance(1)
	var diverged:Dictionary=last_packet.get("frame_audit",{}).duplicate(true)
	check(not diverged.is_empty() and diverged!=normal,"pre-undo state differs from recovery slot")
	var undo_before:=state_results.size()
	await state_action("load_state",0)
	check(state_results.size()==undo_before+1 and state_results[-1].get("restored") is Dictionary,"undo carries a restored sample")
	check(last_packet.get("frame_audit",{})==normal,"Undo load shortcut restores pre-load original RAM/video")
	check((await rendered_frame()).get_data()==normal_image.get_data(),"undo restores the pre-load rendered cockpit")
	check(JSON.stringify(previous)==normal_state,"undo restores pre-load game state")
	# The restored audit is the stored packet; only fresh frames reach the restored core.
	for i in 3:await advance(1)
	check(last_packet.get("frame_audit",{})==diverged,"fresh frames after undo match original continuation")
	FileAccess.open(output.path_join("conveniences-report.json"),FileAccess.WRITE).store_string(JSON.stringify({"checks":checks,"errors":errors,"normal_audit":normal,"diverged_audit":diverged,"accelerated_audit":accelerated,"state_results":state_results.map(func(r):return {"success":r.get("success"),"message":r.get("message")}),"scope":"Production native viewer; keyboard events through the live shortcut handler; graphics switches on frozen source frame; persisted quick save/load and recovery; 1x vs 7x1+8 original-frame replay. No mission victory claim."},"  "))
	for error in errors:printerr("FAIL: "+error)
	print("PC_CONVENIENCES: %d checks, %d errors"%[checks,errors.size()])
	if not errors.is_empty():bridge.failure=errors[0]
	exercising=false
	await super._capture()
