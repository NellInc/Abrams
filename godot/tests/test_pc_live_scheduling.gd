extends "res://scripts/pc_bridge_viewer.gd"
## Exercise the production loop with a deterministic transport and input events.
var errors: Array[String] = []
var checks := 0
var events: Array = []
var held_codes: Array = []
var valid_sample: Dictionary
var callback_age := -1.0
var speed_reset_on_poll := false

class TestBridge extends RefCounted:
	var pending := true
	var failure := ""
	var incoming: Array[Dictionary] = []
	var requests: Array = []
	var events: Array
	var stopped := false
	var reject_next := false
	func poll() -> Array[Dictionary]:
		events.append("poll")
		var result := incoming.duplicate()
		incoming.clear()
		if not result.is_empty(): pending=false
		return result
	func step(frames: int, keys: Array) -> bool:
		if pending or stopped or not failure.is_empty(): return false
		if reject_next:
			reject_next=false
			return false
		events.append("step")
		requests.append({"frames":frames,"keys":keys.duplicate()})
		pending=true
		return true
	func close() -> void: stopped=true
	func has_exited() -> bool: return false
	func state_command(op: String, slot: int) -> bool:
		if pending or stopped or not failure.is_empty(): return false
		requests.append({"op":op,"slot":slot})
		pending=true
		return true

class TestDraw extends Node3D:
	var events: Array
	var extents: Array = []
	var dynamic_polygon_count := 0
	var sprite_count := 0
	var render_warnings: Array = []
	var presentation_palette: Array = []
	var tactical_effects := TestEffects.new()
	func reset_water_animation() -> void: pass
	func apply_pass(_drawing: Dictionary,_preview:bool=false) -> void:
		events.append("draw")
		# What DrawPass hands Modern ownership.prepare as its extent.
		extents.append(Vector2i(get_viewport().get_visible_rect().size))

class TestFrame extends TextureRect:
	var events: Array
	var frontend_art = null
	var world_enabled := true
	var supplied_world := false
	var graphics_mode := "ega"
	func set_tactical_dynamics(_shift: Vector2) -> void: pass
	func set_frame(_source: Image, _presentation: Dictionary, _world: Texture2D, _program: Dictionary={}) -> bool:
		supplied_world=_world!=null
		events.append("frame")
		return false

class TestEffects extends RefCounted:
	func reset_dynamics() -> void: pass

# Graphics-switch order only: records when the frame is presented and the world rebuilt.
class ModeFrame extends TextureRect:
	var order: Array = []
	var graphics_mode := "ega"
	var modern_available := true
	func set_tactical_dynamics(_shift: Vector2) -> void: pass
	func set_graphics_mode(mode: String) -> bool:
		graphics_mode=mode;order.append("present");return true

class ModeDraw extends Node3D:
	var order: Array
	var modern_enabled := false
	var tactical_landscape := false
	var tactical_effects := TestEffects.new()
	var preview:=false
	func apply_pass(_drawing: Dictionary,is_preview:bool=false) -> void:
		preview=is_preview;order.append("world")

class TestAudio extends Node:
	var failure := "synthetic invalid audio packet"
	func apply_audio(_packet: Dictionary) -> bool: return false

class TestWorldAudio extends RefCounted:
	func stop() -> void: pass

class TestMusicBank extends RefCounted:
	var independent := true

class TestCoverAudio extends Node:
	var world_audio := TestWorldAudio.new()
	var music_bank := TestMusicBank.new()
	var transport_muted := false
	var music_context := ""
	func set_transport_muted(value: bool) -> void: transport_muted=value
	func apply_music_context(context: String, _enabled: bool, _paused: bool=false) -> void: music_context=context

class TestCover extends Control:
	var active := false
	func set_active(value: bool) -> void: active=value

class TestPortrait extends Control:
	var steps := 0
	func advance(_delta: float, _voice: Dictionary, _caption: String, _motion: Dictionary) -> bool:
		steps+=1
		return false

class PortraitFrame extends TextureRect:
	var portrait_art := TestPortrait.new()
	var frontend_art = null
	var typography = null

class TestColonel extends Node:
	var voice := {}
	func active_wilson_voice_state() -> Dictionary: return voice

class TestNotes extends RefCounted:
	func note_for(cue: String) -> Dictionary: return {"page":1} if cue=="wilson_classic_001" else {}

class TestOffice extends RefCounted:
	var vance := TestNotes.new()
	var active := {"scene":"office"}
	var page_seq := 1

class SoakProbe extends "res://tests/test_pc_soak.gd":
	# The actual presentation path is exercised separately in this suite.
	func _apply_sample(message: Dictionary) -> void: latest_sequence=int(message.sequence)

func check(ok: bool, why: String) -> void:
	checks+=1
	if not ok: errors.append(why)

func _initialize() -> void:
	# Do not launch a real child or load artwork in this scheduler-only fixture.
	root.window_input.connect(_intro_input)
	bridge=TestBridge.new()
	bridge.events=events
	draw_view=TestDraw.new()
	draw_view.events=events
	tandem_frame=TestFrame.new()
	tandem_frame.events=events
	picture=TextureRect.new()
	status=Label.new()
	caption=Label.new()
	for node in [draw_view,tandem_frame,picture,status,caption]: root.add_child(node)
	trace_mode=true
	# This fixture deliberately bypasses _complete_startup, which opens the gate.
	startup_ready=true
	started=Time.get_ticks_msec()
	var source := Image.create_empty(320,200,false,Image.FORMAT_RGB8)
	source.fill(Color.BLACK)
	valid_sample={"type":"sample","sequence":1,"state":null,"fps":59.9227256774902,
		"png":Marshalls.raw_to_base64(source.save_png_to_buffer()),"program":{"name":"START"},"presentation":{}}
	run.call_deferred()

func _process(_delta: float) -> bool: return false

func _live_callback_elapsed_seconds() -> float:
	return callback_age if callback_age>=0.0 else super._live_callback_elapsed_seconds()

func _poll_web_controls() -> void:
	if speed_reset_on_poll:
		speed_reset_on_poll=false
		_choose_speed(1)
	else: super._poll_web_controls()

func set_keys(codes: Array) -> void:
	for code in held_codes:
		var release := InputEventKey.new()
		release.keycode=code
		release.pressed=false
		Input.parse_input_event(release)
	held_codes=codes.duplicate()
	for code in codes:
		var press := InputEventKey.new()
		press.keycode=code
		press.pressed=true
		Input.parse_input_event(press)
	Input.flush_buffered_events()

func reply() -> void:
	bridge.incoming.append(valid_sample.duplicate(true))
	events.clear()

func run() -> void:
	var soak := SoakProbe.new()
	soak._state_result({"success":false,"message":"frame unavailable"})
	soak._finish_checkpoint("load_state",3888,1)
	check(soak.reset_count==0 and soak.errors==["checkpoint load_state at sequence 3888: frame unavailable"],"refused loads retain the reason and never count as resets")
	soak._state_result({"success":true,"message":"loaded"})
	soak._finish_checkpoint("load_state",3890,1)
	check(soak.reset_count==0 and soak.errors.back().ends_with("missing restored timeline"),"a status alone cannot prove a load")
	soak._state_result({"success":true,"restored":{"sequence":3360,"timeline_reset":true}})
	for replies in [0,2]:soak._finish_checkpoint("load_state",3891,replies)
	soak._finish_checkpoint("save_state",3892,1)
	soak._finish_checkpoint("load_state",3893,1)
	check(soak.reset_count==1 and soak.errors.size()==4,"only a single confirmed load increments the reset count")
	soak.free()
	check(audio_requested(true,[]),"original-event audio enabled by default")
	check(audio_requested(true,["--audio"]),"legacy explicit audio remains supported")
	check(not audio_requested(true,["--no-audio"]),"explicit diagnostic audio disable")
	check(not audio_requested(false,[]),"reference-only protocol cannot enable trace audio")
	# One reduced-motion preference governs the ending animation and armour motion.
	check(ending_motion_allowed([],false) and not ending_motion_allowed([],true) and not ending_motion_allowed(["--no-ending-motion"],false),"ending motion follows the preference and its opt-out")
	check(typeof(system_reduced_motion())==TYPE_BOOL,"system reduced-motion preference reads as a boolean")
	check(not reduced_motion_preferred and not tactical_dynamics.reduced_motion,"diagnostics never read the system preference")
	var chunked := capture_chunks([[413,["up"]],[3,["kp5"]],[120,[]]])
	var expanded: Array = []
	for step: Array in chunked:
		check(int(step[0])>0 and int(step[0])<=60,"bounded diagnostic requests")
		for i in int(step[0]): expanded.append(step[1])
	check(expanded.size()==536,"capture chunking retains total frames")
	check(expanded.slice(0,413).all(func(keys):return keys==["up"]),"drive hold has no added key releases")
	check(expanded.slice(413,416).all(func(keys):return keys==["kp5"]),"stop command retains original duration")
	check(expanded.slice(416).all(func(keys):return keys==[]),"neutral tail retains original duration")
	check(_capture_deadline_msec()==60000,"ordinary snapshot capture deadline unchanged")
	boot_mode=true
	check(_capture_deadline_msec()==180000,"ordinary cold-boot capture deadline unchanged")
	boot_mode=false
	var period := 1.0/fps
	for codes in [[],[KEY_SPACE,KEY_KP_6],[KEY_5,KEY_KP_5],[KEY_F2],
		[KEY_UP,KEY_KP_8],[KEY_ENTER,KEY_KP_ENTER],[KEY_Q],[KEY_SHIFT,KEY_3],[]]:
		set_keys(codes)
		var wanted := Keyboard.encode(codes)
		wanted.sort()
		var before: int=bridge.requests.size()
		reply()
		super._process(period)
		if events.is_empty() or bridge.requests.is_empty():
			check(false,"super._process polled and dispatched (startup gate open)")
			finish()
			return
		check(bridge.requests.size()==before+1,"one request per validated available boundary")
		check(events==["poll","step","draw","frame"],"original frame starts before presentation construction")
		var actual: Array=bridge.requests[-1].keys.duplicate()
		actual.sort()
		check(actual==wanted and bridge.requests[-1].frames==1,"current original held keys and single-frame request")
		var previous: Dictionary=bridge.requests[-1].duplicate(true)
		set_keys([KEY_F4])
		super._process(period*4.25)
		check(bridge.requests.size()==before+1,"no second request while first is outstanding")
		check(bridge.requests[-1]==previous,"later input cannot alter an outstanding request")
	check(elapsed>=period,"busy time retained until next available request")
	set_keys([])
	reply()
	var busy_requests: int=bridge.requests.size()
	super._process(0)
	check(bridge.requests.size()==busy_requests+1,"busy intervals discard whole missed periods without a catch-up burst")
	bridge.pending=false
	check(not _advance_live_frame(),"compensated residual cannot dispatch a second frame")
	# Actual work within this callback can cross the next source deadline.
	callback_age=0.004
	_live_process_credit_enabled=true
	elapsed=period-0.003
	var deadline_requests: int=bridge.requests.size()
	check(_advance_live_frame(),"callback work crossing deadline dispatches immediately")
	check(bridge.requests.size()==deadline_requests+1 and bridge.requests[-1].frames==1,"deadline dispatch is exactly one original frame")
	check(absf(elapsed+callback_age-0.001)<0.000001,"callback credit preserves the true fractional remainder")
	check(not _advance_live_frame(),"pending deadline dispatch cannot queue another frame")
	callback_age=0.0
	_live_process_credit_enabled=false
	elapsed+=0.002
	bridge.pending=false
	check(not _advance_live_frame(),"next callback delta does not double-count credited work")
	callback_age=0.003
	_live_process_credit_enabled=true
	elapsed=period-0.002
	var before_reject := elapsed
	bridge.reject_next=true
	check(not _advance_live_frame() and elapsed==before_reject,"rejected transport keeps its delivery opportunity")
	callback_age=period*2.0
	_reset_live_clock()
	check(not _live_process_credit_enabled and not _advance_live_frame(),"clock reset excludes expensive pre-reset callback work")
	callback_age=0.001
	speed_reset_on_poll=true
	var reset_requests: int=bridge.requests.size()
	super._process(period*2.0)
	check(bridge.requests.size()==reset_requests,"speed reset during control polling discards the prior delta")
	callback_age=0.0
	super._process(period*0.5)
	check(bridge.requests.size()==reset_requests,"post-reset half period cannot advance the original")
	super._process(period)
	check(bridge.requests.size()==reset_requests+1,"post-reset time permits exactly one new original frame")
	callback_age=-1.0
	_live_process_credit_enabled=false
	elapsed=0.0
	audio_menu=preload("res://scripts/pc_audio_menu.gd").new()
	audio_menu.config_path=""
	root.add_child(audio_menu)
	audio_menu.popup.about_to_popup.emit()
	set_keys([KEY_UP,KEY_SPACE])
	reply()
	super._process(period)
	check(bridge.requests[-1].frames==1 and bridge.requests[-1].keys.is_empty(),"audio menu continues source clock with neutral input")
	audio_menu.popup.popup_hide.emit()
	set_keys([KEY_ENTER])
	reply()
	super._process(period)
	check(bridge.requests[-1].keys.is_empty(),"audio menu closing Enter cannot select original menu")
	set_keys([])
	reply()
	super._process(period)
	set_keys([KEY_F2])
	reply()
	super._process(period)
	check(bridge.requests[-1].keys==["f2"],"fresh original command after audio-menu release")
	audio_menu.queue_free()
	audio_menu=null
	set_keys([])
	# Explicit fast-forward is the only live path allowed to batch originals.
	# One request remains outstanding, and source CPU/fps settings stay intact.
	var source_fps := fps
	for multiplier in [2,4,8]:
		_choose_speed(multiplier)
		reply()
		super._process(period)
		check(bridge.requests[-1].frames==multiplier and bridge.requests[-1].keys.is_empty(),"explicit fast-forward original-frame count")
		check(fps==source_fps and inflight_fast,"fast-forward retains source clock and marks pending audio")
	_choose_speed(1)
	check(inflight_fast,"normal-speed selection cannot unmark an in-flight fast batch")
	reply()
	super._process(period)
	check(bridge.requests[-1].frames==1 and not inflight_fast,"normal speed resumes without a catch-up batch")
	pending_state_command={"op":"save_state","slot":1}
	bridge.pending=false
	elapsed=period
	check(not _advance_live_frame(),"queued state operation blocks early frame prefetch")
	pending_state_command.clear()
	state_control_pending=true
	check(not _advance_live_frame(),"running state operation blocks original stepping")
	state_control_pending=false

	# Save/load control replies never resample a historical key set. Releases
	# received while the worker restarts take effect at the next source frame.
	audio_menu=preload("res://scripts/pc_play_menu.gd").new()
	audio_menu.config_path=""
	audio_menu.quality_config_path=""
	root.add_child(audio_menu)
	for operation in ["save_state","load_state","undo_load","failed_load"]:
		for held_after in [[],[KEY_UP,KEY_SPACE],[KEY_KP_4]]:
			set_keys([KEY_UP,KEY_SPACE])
			bridge.pending=false
			elapsed=period
			check(_advance_live_frame(),"held controls dispatch before "+operation)
			var before: int=bridge.requests.size()
			state_control_pending=true
			set_keys(held_after)
			bridge.pending=false
			_state_result({"type":"state_result","success":operation!="failed_load",
				"restored":valid_sample.duplicate(true),"slots":[],"message":operation})
			check(bridge.requests.size()==before,"state result renders saved boundary without advancing "+operation)
			check(not state_control_pending and not audio_menu.busy,"control reply unlocks host "+operation)
			elapsed=period
			check(_advance_live_frame(),"current controls resume after "+operation)
			var wanted:=Keyboard.encode(held_after);wanted.sort()
			var actual: Array=bridge.requests[-1].keys.duplicate();actual.sort()
			check(actual==wanted,"release or changed controls during state operation are current "+operation)
	# Losing focus while a batch is outstanding cannot mutate that batch, and
	# neutralizes the very next frame even when host polling still says held.
	set_keys([KEY_SPACE,KEY_UP])
	_choose_speed(8)
	bridge.pending=false;elapsed=period
	check(_advance_live_frame(),"held fast-forward batch sent")
	var sent_before_focus: Dictionary=bridge.requests[-1].duplicate(true)
	root.focus_exited.emit()
	check(bridge.requests[-1]==sent_before_focus,"focus event cannot change already executing original batch")
	reply();super._process(period)
	check(bridge.requests[-1].frames==8 and bridge.requests[-1].keys.is_empty(),"next fast-forward batch neutral after focus loss")
	root.focus_entered.emit()
	reply();super._process(period)
	check(bridge.requests[-1].keys.is_empty(),"focus regain quarantines stale held keys")
	set_keys([]);reply();super._process(period)
	set_keys([KEY_SPACE]);reply();super._process(period)
	check(bridge.requests[-1].keys==["space"],"new trigger press survives focus recovery")
	audio_menu.queue_free();audio_menu=null
	_choose_speed(1);set_keys([])
	check_intro_controls(period)
	check_page_waits(period)
	check_cover_speed_reset()
	check_timeline_reset_route()
	check_graphics_switch_order()
	check_portraits_behind_a_menu()
	check_original_exit(period)

	# Capture routes retain explicit batches and dispatch only after presentation.
	capture=true
	auto_steps=[[3,["f4"]],[20,[]]]
	auto_index=0
	for step in auto_steps:
		var before: int=bridge.requests.size()
		reply()
		super._process(period)
		check(events==["poll","draw","frame","step"],"capture never uses early live dispatch")
		check(bridge.requests.size()==before+1 and bridge.requests[-1].frames==step[0] and bridge.requests[-1].keys==step[1],"exact capture batch preserved")
	capture_done=true
	var stopped_count: int=bridge.requests.size()
	reply()
	super._process(period)
	check(bridge.requests.size()==stopped_count and events==["poll","draw","frame"],"final capture boundary cannot prefetch an extra frame")
	capture=false
	bridge.pending=false
	elapsed=period*0.5
	check(not _advance_live_frame(),"no original frame before its clock interval")
	elapsed=period*2
	closing=true
	check(not _advance_live_frame(),"no request while closing")
	var closing_samples := samples
	for late in [valid_sample.duplicate(true),{"type":"state_result","restored":valid_sample.duplicate(true),"slots":[],"message":"late restore"}]:
		bridge.incoming.append(late)
		events.clear()
		super._process(period)
		check(events==["poll"] and samples==closing_samples,"closing drains transport without replaying late presentation or audio")
	closing=false
	bridge.failure="synthetic failed transport"
	check(not _advance_live_frame(),"no request after transport failure")
	bridge.failure=""

	# Exact compressed-byte reuse may bypass decoding, never delivery or state.
	capture=true
	capture_done=true
	bridge.failure=""
	_apply_sample(valid_sample)
	var retained_texture := picture.texture
	var delivered_before := samples
	_apply_sample(valid_sample.duplicate(true))
	check(picture.texture==retained_texture and samples==delivered_before+1,"identical PNG retains texture and still consumes reply")
	var changed_sample := valid_sample.duplicate(true)
	var changed_image := Image.create_empty(320,200,false,Image.FORMAT_RGB8)
	changed_image.fill(Color.MAGENTA)
	changed_sample.png=Marshalls.raw_to_base64(changed_image.save_png_to_buffer())
	_apply_sample(changed_sample)
	check(picture.texture!=retained_texture and picture.texture.get_image().get_data()==changed_image.get_data(),"changed PNG replaces source pixels")
	_apply_sample(valid_sample)
	check(picture.texture.get_image().get_data()==_decoded_image.get_data() and _decoded_png==valid_sample.png,"previous source restored after different frame")
	capture=false
	events.clear()

	# Failures known before rendering must not advance the original.
	var prior_rate:=fps
	for bad_rate in [null,false,0,-1,"60",NAN,INF]:
		var invalid:=valid_sample.duplicate()
		invalid.fps=bad_rate
		_apply_sample(invalid)
		check(bridge.failure=="invalid original frame rate" and fps==prior_rate and events.is_empty() and bridge.requests.size()==stopped_count,"bad source clock stops before rendering or dispatch: "+str(bad_rate))
		bridge.failure=""
	trace_mode=false
	events.clear()
	_apply_sample(valid_sample)
	check(bridge.requests.size()==stopped_count and events.is_empty() and not bridge.failure.is_empty(),"invalid required SIM state cannot dispatch")
	trace_mode=true
	bridge.failure=""
	pc_audio=TestAudio.new()
	root.add_child(pc_audio)
	_apply_sample(valid_sample)
	check(bridge.requests.size()==stopped_count and events.is_empty() and bridge.failure==pc_audio.failure,"invalid audio cannot dispatch")
	pc_audio.queue_free()
	pc_audio=null
	bridge.failure=""
	if "--invalid-png" in OS.get_cmdline_user_args():
		# This opt-in case deliberately emits libpng's diagnostic on stderr.
		var bad := valid_sample.duplicate(true)
		bad.png=Marshalls.raw_to_base64("not a PNG".to_utf8_buffer())
		_apply_sample(bad)
		check(bridge.requests.size()==stopped_count and events.is_empty() and bridge.failure=="invalid original framebuffer","invalid original image cannot dispatch")
	# A station switch changes the clip: the SIM pass must be built at the new
	# world extent, as on the menu, or Modern ownership registers at the old aspect.
	bridge.failure="hold transport"
	camera=Camera3D.new()
	world_viewport=SubViewport.new()
	world_viewport.size=Vector2i(1024,388)
	root.add_child(world_viewport)
	world_viewport.add_child(camera)
	draw_view.reparent(camera)
	for clip in [[32,13,287,109],[0,10,319,52],[32,13,287,109]]:
		var sim := valid_sample.duplicate(true)
		sim.program={"name":"SIM"}
		sim.state={"station":"gunner","heading_degrees":0,"bearing_degrees":0,"speed_display":0,"fuel_display":0,
			"ammunition":{"HEAT":0,"SABOT":0,"AX":0,"COAX":0},"world_position_raw":[0,0,0],"camera":{},
			"world":{"window_origin":[0,0],"static":[]}}
		sim.presentation={"draw_pass":{"sequence":1,"objects":[],"unsupported":[],"camera":{"clip":clip,"center":[159,61],
			"near_raw":16,"focal_pixels":128,"matrix_q14_columns":[16384,0,0,0,16384,0,0,0,16384],"world_position_raw":[0,0,0]}}}
		draw_view.extents.clear()
		_apply_sample(sim)
		var wanted := Vector2i(clip[2]-clip[0]+1,clip[3]-clip[1]+1)*4
		check(draw_view.extents==[wanted] and world_viewport.size==wanted,"SIM pass built at the current clip's world extent %s: %s"%[wanted,draw_view.extents])
		sim.presentation.draw_pass.camera.focal_pixels=0
		_apply_sample(sim)
		check(not tandem_frame.supplied_world and world_viewport.size==wanted,"failed projection cannot composite the previous world")
	draw_view.reparent(root)
	world_viewport.queue_free()
	world_viewport=null
	camera=null
	bridge.failure=""
	set_keys([])
	capture=false
	status.hide()
	bridge.failure="synthetic occupied save directory"
	super._process(period)
	check(status.visible and status.text.contains(bridge.failure),"interactive launch errors remain visible")
	check(bridge.stopped and not closing,"error gracefully closes only the child, leaving explanation visible")
	check(anchor_path("/repo","artifacts/x")=="/repo/artifacts/x" and anchor_path("/repo","/abs/x")=="/abs/x","relative --output/--saves resolve against the repo root")
	check(anchor_path("/repo","user://x")==ProjectSettings.globalize_path("user://x"),"Godot virtual paths keep their meaning")
	check_output_guard()
	# The host's own error line outlives its prompt exit; a silent exit stays generic.
	for script in ["printf '{\"type\":\"error\",\"message\":\"Rebuild the local trace core for X\"}\\n'","exit 1"]:
		var real := Bridge.new()
		real.process=OS.execute_with_pipe("/bin/sh",["-c",script],false)
		# As start() does: without it the 30 s response deadline counts from engine
		# start, and a slow run reports a timeout instead of the exit under test.
		real.request_started=Time.get_ticks_msec()
		var deadline := Time.get_ticks_msec()+5000
		while OS.is_process_running(int(real.process.pid)) and Time.get_ticks_msec()<deadline: OS.delay_msec(10)
		real.poll()
		check(real.failure==("The game's PC core stopped unexpectedly. Details are in the host log." if script=="exit 1" else "Rebuild the local trace core for X"),"host failure text survives its exit: "+real.failure)
	var logged := Bridge.new();logged.host_log_path="/profile/logs/host.log"
	check(logged._log_hint()=="Details are in /profile/logs/host.log.","a host failure names its log")
	check(Bridge.start_failure("/opt/abrams/runtime/AbramsRuntime/AbramsRuntime")=="Could not start the game's PC core.","the bundled runtime's start failure carries no path or interpreter advice")
	check(Bridge.start_failure("D:/abrams/runtime/AbramsRuntime/AbramsRuntime.exe")=="Could not start the game's PC core.","the Windows runtime's start failure carries no path")
	check("ABRAMS_PYTHON" in Bridge.start_failure("/opt/test/python3"),"a checkout start failure keeps the interpreter hint")
	# A checkpoint gets a longer response deadline than a frame step.
	var timed := Bridge.new()
	timed.process=OS.execute_with_pipe("/bin/sh",["-c","sleep 5"],false)
	timed.pending=false
	check(timed.state_command("save_state",2) and timed.response_deadline_msec==Bridge.STATE_DEADLINE_MSEC,"a checkpoint waits for its own longer deadline")
	timed.request_started=Time.get_ticks_msec()-Bridge.STEP_DEADLINE_MSEC-1000
	timed.poll()
	check(timed.failure.is_empty(),"a checkpoint past the step deadline is still awaited")
	timed.pending=false
	check(timed.step(1,[]) and timed.response_deadline_msec==Bridge.STEP_DEADLINE_MSEC,"a frame step returns to the step deadline")
	timed.kill()
	# Harness-only kill ends a wedged child (one that never reads quit) and is a no-op without one.
	var wedged := Bridge.new()
	wedged.kill()
	wedged.process=OS.execute_with_pipe("/bin/sh",["-c","sleep 30"],false)
	wedged.close()
	check(not wedged.has_exited(),"wedged child outlives its quit request")
	var wedged_pid := int(wedged.process.pid)
	wedged.kill()
	# Independent of Godot's process table: the pid itself is gone.
	check(wedged.has_exited() and wedged.exit_code()==-1 and OS.execute("/bin/kill",["-0",str(wedged_pid)])!=0,"Bridge.kill ends a wedged child")
	var saved_python := OS.get_environment("ABRAMS_PYTHON")
	OS.unset_environment("ABRAMS_PYTHON")
	check(Bridge.default_python()=="python3","viewer falls back to python3 on PATH, like PC Bridge.command")
	OS.set_environment("ABRAMS_PYTHON","/opt/test/python3")
	check(Bridge.default_python()=="/opt/test/python3","ABRAMS_PYTHON selects the interpreter")
	if saved_python.is_empty(): OS.unset_environment("ABRAMS_PYTHON")
	else: OS.set_environment("ABRAMS_PYTHON",saved_python)
	play_mode=true
	_choose_speed(8)
	var fast_title := root.title
	_choose_speed(1)
	play_mode=false
	var app_name := str(ProjectSettings.get_setting("application/config/name"))
	check(fast_title==app_name+" (8x fast forward)" and root.title==app_name,"fast forward keeps the project window title")
	# A save queued behind an outstanding step is written before the host quits.
	var saved_failure: String=bridge.failure
	bridge.failure="";bridge.pending=true;bridge.stopped=false
	pending_state_command={"op":"save_state","slot":4}
	_close()
	check(closing and close_after_save and not bridge.stopped,"Close waits to send a queued save")
	bridge.pending=false
	_process_frame(0.0)
	check(bridge.requests[-1]=={"op":"save_state","slot":4} and not bridge.stopped,"queued save is sent after the outstanding step")
	bridge.pending=false
	_process_frame(0.0)
	check(bridge.stopped and not close_after_save and pending_state_command.is_empty(),"host quits once the save has replied")
	closing=false;close_deadline=0;bridge.stopped=false;bridge.failure=saved_failure;state_control_pending=false
	# A host that never exits after Close (has_exited stays false) cannot hold the window forever.
	_close()
	check(closing and close_deadline>Time.get_ticks_msec() and close_deadline<=Time.get_ticks_msec()+5000,"failed host gets a short close grace")
	check(not _close_expired(),"Close waits for the host during its grace")
	close_deadline=Time.get_ticks_msec()-1
	check(_close_expired(),"hung host Close is bounded")
	finish()

func check_output_guard() -> void:
	var scratch:=OS.get_cache_dir().path_join("abrams-viewer-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()])
	for name in ["GAME","tests","out"]:
		check(DirAccess.make_dir_recursive_absolute(scratch.path_join(name))==OK,"viewer output probe: "+name)
	var folder:=DirAccess.open(scratch)
	if folder==null: return
	var out:=scratch.path_join("out")
	var target:=out.path_join("capture.json")
	check(not _write_capture_receipt(out.path_join("missing"),"{}"),"failed receipt open cannot signal capture success")
	check(_write_capture_receipt(out,"{\"label\":\"café\"}") and FileAccess.get_file_as_string(target)=="{\"label\":\"café\"}","capture receipt written in full")
	var manifest:=FileAccess.open(scratch.path_join("tests/gate_fixtures.json"),FileAccess.WRITE)
	if manifest!=null:
		manifest.store_string(JSON.stringify({"live":{"out/capture.json":{}}}))
		manifest.close()
		check(output_inside_source(scratch,out,true) and not output_inside_source(scratch,out,false),"pin protects capture leaf while allowing adjacent Play log")
	else: check(false,"viewer pin probe setup")
	if folder.create_link(scratch.path_join("GAME"),scratch.path_join("alias"))==OK:
		check(output_inside_source(scratch,scratch.path_join("alias/new")),"source directory alias refused before mkdir")
		folder.remove("alias")
	if folder.create_link(target,out.path_join("host.log"))==OK:
		check(output_inside_source(scratch,out),"linked log refused before truncation")
		folder.remove("out/host.log")
	for name in ["out/capture.json","tests/gate_fixtures.json","out","tests","GAME"]:
		folder.remove(name)
	check(DirAccess.remove_absolute(scratch)==OK,"viewer output probe cleaned up")

func finish() -> void:
	for error in errors: printerr("FAIL: "+error)
	print("PC_LIVE_SCHEDULING: %d checks, %d errors"%[checks,errors.size()])
	quit(0 if errors.is_empty() else 1)

func check_graphics_switch_order() -> void:
	# The last presentation of a mode switch follows the world rebuilt in that mode.
	var saved_frame=tandem_frame;var saved_draw=draw_view;var saved_audio=pc_audio
	var had_menu: bool=audio_menu!=null
	if not had_menu:
		audio_menu=preload("res://scripts/pc_play_menu.gd").new()
		audio_menu.config_path="";audio_menu.quality_config_path=""
	var frame:=ModeFrame.new();var draw:=ModeDraw.new();draw.order=frame.order
	tandem_frame=frame;draw_view=draw;pc_audio=null
	_choose_graphics("tactical")
	check(frame.order.has("world") and frame.order.rfind("present")>frame.order.rfind("world"),"a graphics switch presents after rebuilding the world: "+str(frame.order))
	var prior:=previous_presentation
	var was_preview:=_start_preview
	previous_presentation={"draw_pass":{"frontend_scene":"START/ANIM","frontend_view":"menu"}}
	_start_preview=true;_choose_graphics("tactical")
	check(draw.preview,"paired START preview stays active through a mode change")
	_start_preview=false;_choose_graphics("tactical")
	check(not draw.preview,"draw fields alone cannot opt a replay into START scenery")
	previous_presentation=prior;_start_preview=was_preview
	tandem_frame=saved_frame;draw_view=saved_draw;pc_audio=saved_audio
	frame.free();draw.free()
	if not had_menu:
		audio_menu.free();audio_menu=null

func check_portraits_behind_a_menu() -> void:
	# The original and its voices go on behind a menu and in an unfocused window, so the speaking men have to as well.
	var saved_frame=tandem_frame;var saved_display=play_display;var saved_menu=audio_menu;var saved_play:=play_mode
	var frame:=PortraitFrame.new()
	audio_menu=preload("res://scripts/pc_play_menu.gd").new()
	audio_menu.config_path="";audio_menu.quality_config_path=""
	tandem_frame=frame;play_display=Control.new();play_mode=true
	for state in [[true,{}],[true,{"open":true}],[false,{}]]:
		audio_menu.window_focused=state[0];audio_menu.open_menus=state[1]
		var before: int=frame.portrait_art.steps
		_animate_portraits(0.02)
		check(frame.portrait_art.steps==before+1,"portraits go on (window in front: %s, open menus: %s)"%state)
	audio_menu.free();play_display.free();frame.portrait_art.free();frame.free()
	tandem_frame=saved_frame;play_display=saved_display;audio_menu=saved_menu;play_mode=saved_play

func check_timeline_reset_route() -> void:
	# A load's restored sample restarts the cover route's root observation, and
	# the idle cover never sends the guest a frame (Extras stays frozen).
	frontdoor_route.selected=1;frontdoor_route.root_since=400;frontdoor_route.return_ready=true
	var saved_audio=pc_audio;var saved_frame=tandem_frame
	pc_audio=null;tandem_frame=null
	_reset_timeline_presentation()
	pc_audio=saved_audio;tandem_frame=saved_frame
	check(frontdoor_route.selected==-1 and frontdoor_route.root_since==-1 and not frontdoor_route.return_ready,"a restored timeline restarts the route's root observation")
	# A save continues the same paused guest; a load replaces it.
	var saved_op: String=state_control_op
	pc_audio=null;tandem_frame=null
	tactical_dynamics.paused=true;state_control_op="save_state";_reset_timeline_presentation()
	check(tactical_dynamics.paused,"a save's timeline reset keeps the original pause")
	state_control_op="load_state";_reset_timeline_presentation()
	check(not tactical_dynamics.paused,"a load's timeline reset releases the held pause")
	pc_audio=saved_audio;tandem_frame=saved_frame;state_control_op=saved_op
	frontdoor_route.rest()
	var sent: int=bridge.requests.size()
	var had_menu: bool=audio_menu!=null
	if not had_menu:
		audio_menu=preload("res://scripts/pc_play_menu.gd").new()
		audio_menu.config_path="";audio_menu.quality_config_path=""
	frontdoor=Control.new();audio_menu.frontdoor_active=true
	var was_pending: bool=bridge.pending;var was_failure: String=bridge.failure;var was_closing: bool=closing
	bridge.pending=false;bridge.failure="";closing=false
	elapsed=1.0
	check(not _advance_live_frame() and bridge.requests.size()==sent,"the idle cover and Extras send the original game no frame")
	bridge.pending=was_pending;bridge.failure=was_failure;closing=was_closing
	audio_menu.frontdoor_active=false;frontdoor.free();frontdoor=null
	if not had_menu:
		audio_menu.free();audio_menu=null

func check_cover_speed_reset() -> void:
	# A gameplay fast forward must not follow the player back to the cover,
	# where Tab is unavailable, nor into the next original game.
	play_mode=true
	audio_menu=preload("res://scripts/pc_play_menu.gd").new()
	audio_menu.config_path="";audio_menu.quality_config_path=""
	root.add_child(audio_menu)
	audio_menu.speed_selected.connect(_choose_speed)
	pc_audio=TestCoverAudio.new();root.add_child(pc_audio)
	frontdoor=TestCover.new();root.add_child(frontdoor)
	play_display=Control.new();root.add_child(play_display)
	check(audio_menu.choose_speed(8) and fast_forward==8 and pc_audio.transport_muted,"gameplay fast forward mutes original-event audio")
	_set_frontdoor(true)
	check(fast_forward==1 and audio_menu.speed==1 and not pc_audio.transport_muted,"returning to the cover restores normal speed and unmutes its music")
	check(pc_audio.music_context=="menu" and frontdoor.active and audio_menu.frontdoor_active,"cover music selected after the speed reset")
	check(audio_menu.speed_popup.is_item_checked(audio_menu.speed_popup.get_item_index(1)) and not audio_menu.speed_popup.is_item_checked(audio_menu.speed_popup.get_item_index(8)),"Session menu shows normal speed for the next game")
	check(root.title==str(ProjectSettings.get_setting("application/config/name")),"window title drops the fast-forward marker")
	check(not audio_menu.choose_speed(8) and fast_forward==1,"cover still refuses fast forward")
	_set_frontdoor(false)
	check(fast_forward==1 and not pc_audio.transport_muted and not frontdoor.active,"next original game starts at normal speed with sound")
	frontdoor_route.phase="playing";frontdoor_route.return_ready=true
	check(_cover_may_return(),"settled root with nothing open may return to the cover")
	audio_menu.open_menus["session"]=true
	check(not _cover_may_return(),"an open Session menu keeps the original on screen")
	audio_menu.open_menus.clear();audio_menu.open_menus["reference"]=true
	check(not _cover_may_return(),"an open reader keeps the original on screen")
	audio_menu.open_menus.clear();frontdoor_route.rest()
	# A startup warning raised under the cover waits for the original game.
	control_notice=Label.new();play_display.add_child(control_notice)
	_set_frontdoor(true)
	deferred_notice="Genesis cockpit art disabled: test"
	_set_frontdoor(false)
	check(control_notice.visible and control_notice.text=="Genesis cockpit art disabled: test","deferred startup warning shows on entering the original game")
	check(deferred_notice.is_empty(),"deferred startup warning shows once")
	control_notice.hide();_set_frontdoor(true);_set_frontdoor(false)
	check(not control_notice.visible,"a later cover exit repeats no warning")
	control_notice.queue_free();control_notice=null
	_set_frontdoor(true)
	check(fast_forward==1 and audio_menu.speed==1,"normal-speed return leaves speed untouched")
	# The browser's graphics chord follows the native one: never on the cover.
	var cover_mode: String=audio_menu.graphics_mode
	_apply_web_control({"op":"cycle_graphics"})
	check(audio_menu.graphics_mode==cover_mode,"browser graphics chord does nothing on the cover")
	_set_frontdoor(false)
	_apply_web_control({"op":"cycle_graphics"})
	check(audio_menu.graphics_mode!=cover_mode,"browser graphics chord cycles in the original game")
	_set_frontdoor(true)
	for node in [audio_menu,pc_audio,frontdoor,play_display]:node.queue_free()
	audio_menu=null;pc_audio=null;frontdoor=null;play_display=null
	play_mode=false

func check_original_exit(period: float) -> void:
	# The original's EXIT leaves DOS running. Play keeps executing without
	# presenting the prompt, then closes after a sustained exit only.
	play_mode=true
	var exited:=valid_sample.duplicate(true);exited.original_exited=true
	var before: int=bridge.requests.size()
	events.clear()
	for sequence in [100,130,159]:
		exited.sequence=sequence;bridge.pending=false;elapsed=period
		_apply_sample(exited)
	check(not closing and bridge.requests.size()==before+3,"DOS frames keep the original executing below the exit window")
	check(not events.has("frame") and not events.has("draw"),"the DOS prompt is never presented")
	check(not _original_exited(valid_sample) and original_exit_since==-1,"a game frame (program handoff) restarts the exit count")
	for sequence in [200,259]:
		exited.sequence=sequence;bridge.pending=false;elapsed=period
		_apply_sample(exited)
	check(not closing,"59 exited frames after a handoff do not close Play")
	exited.sequence=260;bridge.pending=false;elapsed=period
	_apply_sample(exited)
	check(closing and bridge.stopped,"a sustained original exit closes Play through the normal host shutdown")
	closing=false;bridge.stopped=false;close_deadline=0;original_exit_since=-1
	capture=true
	exited.sequence=300;check(not _original_exited(exited),"captures keep showing DOS for diagnosis")
	exited.sequence=900;check(not _original_exited(exited) and not closing,"captures never auto-close on exit")
	capture=false;play_mode=false
	exited.sequence=300;_original_exited(exited)
	exited.sequence=900;check(not _original_exited(exited) and not closing,"comparison view never auto-closes on exit")
	original_exit_since=-1
	events.clear()

func check_page_waits(period: float) -> void:
	# The original may turn this page of Colonel Wilson's after one second; he needs longer.
	var ask:=func() -> bool:
		bridge.pending=false;elapsed=period
		return _advance_live_frame()
	var before=pc_audio
	var colonel:=TestColonel.new()
	pc_audio=colonel
	tandem_frame.frontend_art=TestOffice.new()
	colonel.voice={"cue":"wilson_classic_001","duration":60.0}
	var asked:=0
	while asked<120 and ask.call(): asked+=1
	check(asked>=50 and asked<60,"the original runs on until just before it would turn his page: %d frames"%asked)
	check(not ask.call(),"then his page waits")
	set_keys([KEY_SPACE])
	check(ask.call() and bridge.requests[-1].keys==["space"],"a key turns his page at once")
	set_keys([])
	check(not ask.call(),"and without one it still waits")
	fast_forward=8
	check(ask.call() and bridge.requests[-1].frames==8,"fast forward never waits")
	fast_forward=1
	colonel.voice={"cue":""}
	check(ask.call(),"the original goes on when he has finished")
	# A voice that comes in late still has only what is left of the page.
	tandem_frame.frontend_art.page_seq+=1
	for i in 20: ask.call()
	colonel.voice={"cue":"wilson_classic_001","duration":60.0}
	asked=20
	while asked<120 and ask.call(): asked+=1
	check(asked>=50 and asked<60,"a page is timed from when it comes up, not from his first word: %d frames"%asked)
	for line in [["wilson_classic_001",-0.2,"a recording that is over holds nothing"],["wilson_classic_999",60.0,"a page without a known time never waits"]]:
		tandem_frame.frontend_art.page_seq+=1
		colonel.voice={"cue":""};ask.call()
		colonel.voice={"cue":line[0],"duration":line[1]}
		asked=0
		while asked<120 and ask.call(): asked+=1
		check(asked==120,line[2])
	pc_audio=before
	tandem_frame.frontend_art=null
	colonel.free()
	page_cue="";page_turns=INF
	bridge.pending=false

func check_intro_controls(period: float) -> void:
	var directory:=ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var catalog: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(directory.path_join("local-art/pc-intro-v2/intro.json")))
	var title:=Image.load_from_file(directory.path_join("artifacts/pc-intro-trace-01/"+catalog.entries[0].capture_image))
	play_mode=true
	audio_menu=preload("res://scripts/pc_play_menu.gd").new()
	audio_menu.config_path="";audio_menu.quality_config_path=""
	root.add_child(audio_menu)
	_observe_intro(title,{"name":"START"},{})
	check(intro_active and not intro_shot_active,"title remains skippable at normal speed")
	bridge.pending=false;elapsed=period
	check(_advance_live_frame() and bridge.requests[-1].frames==1,"title advances at the usual speed")
	var flash:=Image.load_from_file(directory.path_join("artifacts/pc-intro-trace-01/"+catalog.entries[1].capture_image))
	_observe_intro(flash,{"name":"START"},{})
	check(intro_active and intro_shot_active,"tank shot recognized without replacement art or music")
	bridge.pending=false;elapsed=period
	check(not _advance_live_frame(),"tank shot waits longer than an ordinary frame")
	elapsed=period/INTRO_SPEED
	check(_advance_live_frame() and bridge.requests[-1].frames==1,"slower intro still executes one unchanged original frame")
	check(is_equal_approx(fps,1.0/period),"intro slowdown leaves original source fps unchanged")
	fast_forward=8;bridge.pending=false;elapsed=period
	check(_advance_live_frame() and bridge.requests[-1].frames==8,"explicit fast-forward overrides intro slowdown")
	fast_forward=1
	var escape:=InputEventKey.new();escape.keycode=KEY_ESCAPE;escape.pressed=true
	audio_menu.popup.about_to_popup.emit()
	root.window_input.emit(escape)
	check(intro_skip_step==-1,"Escape closing a remaster menu cannot skip the intro")
	audio_menu.popup.popup_hide.emit()
	audio_menu.game_keys([])
	root.window_input.emit(escape)
	escape.pressed=false;root.window_input.emit(escape)
	check(bridge.pending and intro_skip_step==0,"brief Escape tap latches while an original frame is outstanding")
	check(_transport_mute(),"intro skip keeps presentation audio muted between its batches")
	intro_skip_step=-1
	check(not _transport_mute(),"normal speed without a skip or load is audible")
	intro_skip_step=0
	bridge.pending=false;elapsed=0.0
	check(_advance_live_frame() and bridge.requests[-1]=={"frames":INTRO_SKIP_BATCH,"keys":[]},"latched skip immediately fast-forwards bounded neutral original frames")
	bridge.pending=false
	check(_advance_live_frame() and bridge.requests[-1]=={"frames":INTRO_SKIP_BATCH,"keys":[]},"skip never sends a key into the original menu")
	var changed:=title.duplicate();changed.set_pixel(0,0,Color.MAGENTA)
	_observe_intro(changed,{"name":"START"},{})
	check(not intro_active and intro_skip_step==-1,"unrecognized source stops skip before any menu or gameplay input")
	set_keys([KEY_ESCAPE]);bridge.pending=false;elapsed=period
	check(_advance_live_frame() and bridge.requests[-1].frames==1 and bridge.requests[-1].keys.is_empty(),"held skip key quarantined after intro; ordinary menu pace restored")
	set_keys([]);audio_menu.game_keys([])
	for entry in catalog.entries:
		if not str(entry.name).begins_with("credit-"): continue
		var credit:=Image.load_from_file(directory.path_join("artifacts/pc-intro-trace-01/"+entry.capture_image))
		_observe_intro(credit,{"name":"START"},{})
		check(intro_active and not intro_shot_active,"credit stays skippable without slowing its names: "+entry.name)
		bridge.pending=false;elapsed=period
		check(_advance_live_frame() and bridge.requests[-1].frames==1,"credit advances at the usual speed: "+entry.name)
	var credit_escape:=InputEventKey.new();credit_escape.keycode=KEY_ESCAPE;credit_escape.pressed=true
	root.window_input.emit(credit_escape)
	check(intro_skip_step==0,"Escape still skips during normal-speed names")
	intro_skip_step=-1
	_observe_intro(title,{"name":"SIM"},{})
	check(not intro_active,"title pixels in another executable cannot slow gameplay")
	capture=true;_observe_intro(title,{"name":"START"},{})
	check(not intro_active,"diagnostic captures retain original timing and input")
	capture=false;_observe_intro(title,{"name":"START"},{})
	intro_skip_step=INTRO_SKIP_STEPS-1;bridge.pending=false
	check(_advance_live_frame() and intro_skip_step==-1,"skip cannot retry beyond six bounded original batches")
	_observe_intro(changed,{"name":"START"},{})
	play_mode=false;inflight_fast=false
	audio_menu.queue_free();audio_menu=null
	bridge.pending=false;elapsed=0.0;set_keys([])
