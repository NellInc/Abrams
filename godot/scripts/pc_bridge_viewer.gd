extends SceneTree
## Research tandem view. Original PC executables own every game flow.
const PcAudio = preload("res://scripts/pc_audio.gd")
const Bridge = preload("res://scripts/pc_bridge.gd")
const WebBridge = preload("res://scripts/pc_bridge_web.gd")
const Keyboard = preload("res://scripts/pc_keyboard.gd")
const WorldView = preload("res://scripts/pc_world_view.gd")
const DrawPass = preload("res://scripts/pc_draw_pass.gd")
const PcCamera = preload("res://scripts/pc_camera.gd")
const TandemFrame = preload("res://scripts/pc_tandem_frame.gd")
const PlayDisplay = preload("res://scripts/pc_play_display.gd")
const StartupSplash = preload("res://scripts/pc_startup_splash.gd")
const TacticalDynamics = preload("res://scripts/pc_tactical_dynamics.gd")
var tactical_dynamics = TacticalDynamics.new()
var hind_watch = preload("res://scripts/hind_breakup.gd").Watch.new()
var tactical_dynamics_allowed := true
var tactical_light_allowed := true
var reduced_motion_preferred := false
const Frontdoor = preload("res://scripts/pc_frontdoor.gd")
const FrontdoorRoute = preload("res://scripts/pc_frontdoor_route.gd")
const PlayMenu = preload("res://scripts/pc_play_menu.gd")
const InterfaceTheme = preload("res://scripts/pc_interface_theme.gd")
const TerrainStyle = preload("res://scripts/pc_terrain_style.gd")
const EffectArt = preload("res://scripts/pc_effect_art.gd")
const GenesisStyle = preload("res://scripts/pc_genesis_style.gd")
var frontdoor: Control
var frontdoor_route = FrontdoorRoute.new()
var frontdoor_shown := false
var route_started := 0
var startup_splash: Control
var startup_ready := false
var practice_active := false
var web_viewer_ready := false
var play_mode := false
var play_display: Control
var requested_window_size := Vector2i.ZERO
var requested_fullscreen := false
var pc_audio: Node
var audio_menu: MenuBar
var control_notice: Label
var notice_until := 0
var audio_drained := true
var world_view: Node3D
var draw_view: Node3D
var trace_mode := false
var boot_mode := false
var wire_mode := false
var gunner_art_requested := false
const GUNNER_PLATE_SHA256 := "7fdfcc7cb3be8c7e17fa198a203071f72638b2f331eafe8b1af07ec24a482e3f"
var cockpit_art_requested := false
var pc_only := false
var pc_presentation_requested := false
var genesis_style = GenesisStyle.new()
var genesis_colours_requested := false
var previous_presentation: Dictionary = {}
var world_viewport: SubViewport
var world_aspect: AspectRatioContainer
var tandem_frame: TextureRect
var tandem_viewport: SubViewport
var bridge = WebBridge.new() if OS.has_feature("web") else Bridge.new()
var camera: Camera3D
var picture: TextureRect
var status: Label
var caption: Label
var previous: Dictionary = {}
var previous_program: Dictionary = {}
# Replay permission belongs to the accepted sample, never to a field in a
# saved SIM draw. Mode switches and resize reuse it without ticking the guest.
var _start_preview:=false
var elapsed := 0.0
var _live_process_begin_usec := 0
var _live_process_credit_enabled := false
var fps := 59.9227
const INTRO_SPEED := 0.75
const INTRO_SKIP_STEPS := 6
const INTRO_SKIP_BATCH := 600
## The original's own EXIT leaves the emulated PC at a DOS prompt with no way
## back to the cover. Play closes once the host reports it for this many frames.
const ORIGINAL_EXIT_FRAMES := 60
var original_exit_since := -1
var intro_active := false
var intro_shot_active := false
var intro_skip_step := -1
var closing := false
var _failure_latched := false
var close_deadline := 0
var capture := false
var capture_done := false
var capture_effect := -1
var capture_effect_seen := false
var samples := 0
var output: String
var auto_steps := [[3, ["c"]], [30, []], [30, ["kp6"]], [30, []], [3, ["kp5"]], [60, []], [3, ["space"]], [300, []]]
var auto_index := 0
var campaign_capture_phase := ""
var campaign_review_pending := false
var campaign_choice := ""
var started: int
var fast_forward := 1
var pending_state_command: Dictionary = {}
var state_control_pending := false
# The checkpoint operation the host is executing; only loads rewind the guest.
var state_control_op := ""
const STATE_LOAD_OPS := ["load_state","load_previous"]
var inflight_fast := false
# Presentation-only reuse. Host replies, input sampling, audio and world drawing
# still run for every original frame. Assets are loaded before the first reply.
const PRESENTATION_MOTION_SKIP := 4
var presentation_cache_enabled := true
var presentation_builds := 0
var presentation_reuses := 0
var _presentation_key: Dictionary = {}
var _presentation_pixels := PackedByteArray()
var _last_presentation_pixels := PackedByteArray()
var _presentation_motion_misses := 0
var _presentation_frontend := false
var _decoded_png := ""
var _decoded_rgb := PackedByteArray()
var _decoded_image: Image
var web_sync_queued := false
var _web_control_polling := false
var _web_control_notice := ""
# A damaged optional import, shown to the player instead of failing silently.
var genesis_art_note := ""
# Startup warnings raised while the cover hides the game view are shown when
# the player first enters the original game.
var deferred_notice := ""
var graphics_fallback_note := ""
var close_after_save := false

func invalidate_presentation_cache() -> void:
	_presentation_key.clear()
	_presentation_pixels.clear()
	_last_presentation_pixels.clear()
	_presentation_motion_misses = 0

func _present_tandem(image: Image, presentation: Dictionary, world: Texture2D, program: Dictionary) -> bool:
	var key: Dictionary = {}
	var pixels := PackedByteArray()
	# Comparison mode deliberately retains its uncached diagnostic path.
	if presentation_cache_enabled and play_mode and image!=null and world!=null:
		var paired := presentation.duplicate(false)
		# Observer delivery counters are not consumed by any presentation layer.
		# All actual provenance, including draw sequence and unknown future fields,
		# remains in the key. Never infer equivalence from a hash or sequence alone.
		paired.erase("scanout_sequence")
		paired.erase("buffer_slot")
		key={"paired":paired,"program":program,"format":image.get_format(),"extent":image.get_size(),
			"size":tandem_frame.size,"world":world,"mode":tandem_frame.graphics_mode,
			"cockpits":cockpit_art_requested,"gunner":gunner_art_requested,
			"text":tandem_frame.frontend_art.text_enabled,
			"hud":play_display.hud_style if play_display else "",
			"light":draw_view.tactical_light.active if draw_view else false,
			"mesh_builds":draw_view.mesh_build_count if draw_view else 0}
		pixels=image.get_data()
		if not _presentation_key.is_empty() and pixels==_presentation_pixels and key.recursive_equal(_presentation_key,64):
			presentation_reuses+=1
			_presentation_motion_misses=0
			tandem_frame.remember_frame(image,presentation,world,program)
			if play_display and world_viewport and world_viewport.render_target_update_mode==SubViewport.UPDATE_ONCE and play_display.tandem_viewport.render_target_update_mode!=SubViewport.UPDATE_ALWAYS:
				play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
			return _presentation_frontend
	var same_motion_pixels := not pixels.is_empty() and pixels == _last_presentation_pixels
	_presentation_key.clear()
	_presentation_pixels.clear()
	presentation_builds+=1
	tandem_frame.set_frame(image,presentation,world,program)
	if play_display and play_display.hud_style=="tactical":
		play_display.set_hud_frame(presentation,program,tandem_frame._current_plate_mask,
			not tandem_frame.dynamic_map_art.packet.is_empty(),
			tandem_frame.cockpit_art_ids==[1])
	var frontend := false
	if trace_mode and pc_presentation_requested: frontend=tandem_frame.present_frontend(program)
	var cacheable: bool = not key.is_empty() and bool(tandem_frame.world_enabled) and not frontend
	# Cache only successful paired compositions. During sustained pixel motion
	# (4+ consecutive changing frames), skip deep-cloning the presentation dict
	# until pixels settle; the first repeated frame snapshots again.
	if cacheable:
		_presentation_motion_misses = 0 if same_motion_pixels else _presentation_motion_misses + 1
		_last_presentation_pixels = pixels
		if _presentation_motion_misses < PRESENTATION_MOTION_SKIP:
			_presentation_key=key.duplicate(true)
			_presentation_pixels=pixels
			_presentation_frontend=frontend
	else:
		_last_presentation_pixels.clear()
		_presentation_motion_misses = 0
	if play_display:
		# Live cockpit art is entirely source-driven. Frontend animations keep
		# their continuous render loop; only a verified static composition rests.
		var source_owned_world: bool = draw_view.retain_render_target and world==world_viewport.get_texture()
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE if source_owned_world and cacheable else SubViewport.UPDATE_ALWAYS
	return frontend

func _initialize() -> void:
	Keyboard.initialize(root)
	root.window_input.connect(_intro_input)
	root.title = str(ProjectSettings.get_setting("application/config/name")) + ": bridge research"
	root.size = Vector2i(1440, 900)
	root.min_size = Vector2i(1100, 750)
	root.close_requested.connect(_close)
	auto_accept_quit = false
	started = Time.get_ticks_msec()
	capture = "--capture" in OS.get_cmdline_user_args()
	var args := OS.get_cmdline_user_args()
	tactical_dynamics_allowed="--no-tactical-dynamics" not in args
	tactical_light_allowed="--no-tactical-light" not in args
	var graphics_error := graphics_launch_error(args)
	if not graphics_error.is_empty():
		printerr(graphics_error)
		quit(2)
		return
	boot_mode = "--boot" in args or ("--trace" not in args and "--reference" not in args)
	trace_mode = boot_mode or "--trace" in OS.get_cmdline_user_args()
	play_mode = trace_mode and "--play" in args and "--compare" not in args
	# The player's reduced-motion preference stills both Tactical armour motion
	# and the ending animation. Captures stay deterministic.
	if play_mode and not capture:
		reduced_motion_preferred=system_reduced_motion()
		tactical_dynamics.reduced_motion=reduced_motion_preferred
	if play_mode:
		root.title = ProjectSettings.get_setting("application/config/name")
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_DISABLED
		root.content_scale_factor = 1.0
		root.min_size = Vector2i(640,480)
		requested_window_size = Vector2i(1280,960)
	if "--window-size" in args:
		var index := args.find("--window-size")+1
		var requested := PlayDisplay.parse_extent(args[index] if index<args.size() else "")
		if requested==Vector2i.ZERO:
			printerr("--window-size requires WIDTHxHEIGHT, from 640x480 to 16384x16384")
			quit(2)
			return
		requested_window_size = requested
	requested_fullscreen = "--fullscreen" in args
	_configure_window.call_deferred()
	wire_mode = "--wire" in OS.get_cmdline_user_args()
	_configure_art_requests(args)
	var directory := "/" if OS.has_feature("web") else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	InterfaceTheme.apply_window_icon(directory)
	output = directory.path_join("artifacts/pc-boot-viewer" if boot_mode else ("artifacts/pc-trace-viewer" if trace_mode else "artifacts/pc-bridge-viewer"))
	if "--output" in args:
		var index := args.find("--output")+1
		if index>=args.size() or args[index].begins_with("--") or args[index].strip_edges().is_empty():
			printerr("--output requires a directory")
			quit(2)
			return
		output = anchor_path(directory,args[index]).simplify_path()
	if not OS.has_feature("web"):
		if output_inside_source(directory,output,capture):
			printerr("--output must be outside original sources (GAME, GENESIS), the project and pinned evidence; output files cannot be links")
			quit(2)
			return
		if DirAccess.make_dir_recursive_absolute(output)!=OK:
			printerr("Cannot create viewer output directory: "+output)
			quit(2)
			return
	_build_ui()
	# Ordinary Play paints its cover before the synchronous presentation preload.
	# Capture/headless diagnostics keep their established synchronous setup.
	if play_mode and not capture and DisplayServer.get_name()!="headless":
		_complete_startup.call_deferred(directory,args,true)
	else:
		_complete_startup(directory,args,false)
	if boot_mode and capture:
		auto_steps = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_boot_steps.json"))
	if capture and "--capture-menu" in args:
		var index:=args.find("--capture-menu")+1
		var phase:String=args[index] if index<args.size() else ""
		var conflict:=["--capture-intro","--capture-briefing","--capture-motor-pool","--capture-information","--capture-station","--capture-crew"].any(func(flag):return flag in args)
		if not boot_mode or conflict or phase not in ["joystick","main","scenario","name"]:
			bridge.failure="Menu capture requires cold boot, a supported phase, and no other route"
		elif phase=="joystick":auto_steps=[[1,[]]]
		elif phase=="main":auto_steps=auto_steps.slice(0,10)
		elif phase=="scenario":auto_steps=auto_steps.slice(0,12)
		else:
			auto_steps=auto_steps.slice(0,10)
			for key in ["right","return","return","n","e","l","l"]:auto_steps.append_array([[10,[key]],[90,[]]])
	if capture and "--capture-intro" in args:
		var conflict := ["--capture-briefing","--capture-motor-pool","--capture-information","--capture-station","--capture-crew"].any(func(flag):return flag in args)
		if not boot_mode or conflict:
			bridge.failure = "Intro capture requires START mode and no other route"
		else:
			var index:=args.find("--capture-intro")+1
			var phase: String=args[index] if index<args.size() and not args[index].begins_with("--") else "credits"
			if phase not in ["shot","credits","dedication"]: bridge.failure="Unsupported intro capture phase"
			elif phase=="dedication": auto_steps=[[3,["return"]],[600,[]],[600,[]],[600,[]],[600,[]]]
			# Lands in the authored shot's smoke, after flash-4 (frame 411) and before the first credit (514).
			elif phase=="shot": auto_steps=[[3,["return"]],[470,[]]]
			else: auto_steps = [[3,["return"]],[550,[]]]
	if capture and "--capture-briefing" in args:
		var index := args.find("--capture-briefing")+1
		var pose: String = args[index] if index<args.size() else ""
		var count: int = {"facepalm":16,"neutral":18,"speaking":20}.get(pose,0)
		if not boot_mode or count==0 or "--capture-station" in args or "--capture-crew" in args:
			bridge.failure = "Briefing capture requires cold boot, a supported pose, and no station/crew route"
		else: auto_steps = auto_steps.slice(0,count)
	if capture and "--capture-motor-pool" in args:
		if not boot_mode or "--capture-briefing" in args or "--capture-station" in args or "--capture-crew" in args:
			bridge.failure = "Motor-pool capture requires cold boot and no other capture route"
		else: auto_steps = auto_steps.slice(0,23)
	if capture and "--capture-information" in args:
		var index := args.find("--capture-information")+1
		var page: String = args[index] if index<args.size() else ""
		var conflict := ["--capture-briefing","--capture-motor-pool","--capture-station","--capture-crew"].any(func(flag):return flag in args)
		if not boot_mode or conflict or page not in ["crew","ax","heat","sabot","coax","cannon","smoke"]:
			bridge.failure = "Information capture requires cold boot, a supported page, and no other route"
		else:
			auto_steps.clear()
			var route: Array = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_information_steps.json"))
			for step in route:
				var remaining := int(step.frames)
				while remaining>0:
					var chunk := mini(remaining,600)
					auto_steps.append([chunk,step.keys])
					remaining-=chunk
				if step.label==page: break

	if capture and "--capture-station" in args:
		var station_arg := args.find("--capture-station")+1
		var station: String = args[station_arg] if station_arg < args.size() else ""
		var key: String = {"gunner":"f1","commander":"f2","cupola":"f3","driver":"f4"}.get(station,"")
		if key.is_empty():
			bridge.failure = "Unsupported capture station"
		else:
			if not boot_mode: auto_steps = [[3,["f2"]],[300,[]]]
			auto_steps.append_array([[3,[key]],[300,[]]])
	if capture and "--capture-crew" in args:
		if not trace_mode:
			bridge.failure = "Crew capture requires the original trace backend"
		else:
			if not boot_mode and "--capture-station" not in args: auto_steps = [[30,[]]]
			# Same ordinary input pulses as capture_pc_render_trace.py's text
			# profile. No RAM edits or presentation-created crew messages.
			for i in 7: auto_steps.append_array([[3,["s"]],[30,[]]])
	if capture and "--capture-effect" in args:
		var index := args.find("--capture-effect")+1
		var requested: String = args[index] if index<args.size() else ""
		var conflict := ["--capture-crew","--capture-station","--capture-information","--capture-menu","--capture-intro","--capture-briefing","--capture-motor-pool"].any(func(flag):return flag in args)
		if boot_mode or not trace_mode or conflict or requested not in ["51","52","53"]:
			bridge.failure = "Effect capture requires --trace, a supported bitmap (51/52/53), and no other capture route"
		else:
			capture_effect = int(requested)
			auto_steps = JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_effect_steps.json"))
			# Observe each original frame after firing; never synthesize a phase.
			for i in 300: auto_steps.append([1,[]])
	if capture and "--capture-vehicle" in args:
		var conflict := ["--capture-crew","--capture-station","--capture-information","--capture-menu","--capture-intro","--capture-briefing","--capture-motor-pool","--capture-effect"].any(func(flag):return flag in args)
		if boot_mode or not trace_mode or conflict:
			bridge.failure="Vehicle approach capture requires --trace and no other capture route"
		else:
			auto_steps=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_vehicle_approach_steps.json"))

	if capture and "--capture-campaign" in args:
		var index := args.find("--capture-campaign")+1
		var phase: String = args[index] if index<args.size() else ""
		var conflicts := Array(args).filter(func(arg):return str(arg).begins_with("--capture-") and arg!="--capture-campaign")
		if not boot_mode or not conflicts.is_empty() or phase not in ["new","continue"]:
			bridge.failure="Campaign capture requires cold boot, new/continue, and no other route"
		else:
			campaign_capture_phase=phase
			campaign_review_pending=phase=="new"
			auto_steps=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_campaign_steps.json"))[phase]

	# Large diagnostic batches can exceed the transport deadline under load.
	# Split only capture requests, preserving every frame and held-key value.
	if capture: auto_steps = capture_chunks(auto_steps)

func _complete_startup(directory: String, args: Array, paint_first: bool) -> void:
	if paint_first:
		await RenderingServer.frame_post_draw
		if closing: return
		# Asset prewarming can draw its own viewports. Leave the render signal
		# before doing that work, rather than nesting a draw inside its callback.
		_complete_startup.call_deferred(directory,args,false)
		return
	# Close may arrive while the first cover frame is being drawn. Never start a
	# guest or load presentation assets after the user has closed the window.
	if closing: return
	_load_world_presentation(directory,args)
	if audio_requested(trace_mode,args):
		pc_audio = PcAudio.new()
		root.add_child(pc_audio)
		if draw_view is DrawPass:draw_view.tactical_effects.sound=pc_audio
	if play_mode:
		audio_menu=PlayMenu.new()
		# A browser has no application menu bar. Always show the controls in canvas.
		if OS.has_feature("web"): audio_menu.prefer_global_menu=false
		audio_menu.genesis_available=not pc_only
		# The ROM may be imported where the native Genesis pack cannot load.
		audio_menu.genesis_imported=not pc_only
		audio_menu.modern_available=tandem_frame.modern_available
		audio_menu.audio=pc_audio
		if capture:
			audio_menu.config_path=""
			audio_menu.quality_config_path=""
		if draw_view is DrawPass:
			audio_menu.model_quality_tiers=draw_view.tactical_vehicle_assets.tripo_pack.available_tiers.duplicate()
		audio_menu.load_settings()
		audio_menu.load_quality_settings()
		if draw_view is DrawPass:
			draw_view.tactical_effects.air.bounce.quality=audio_menu.surface_bounce
			draw_view.tactical_vehicle_assets.set_model_quality(audio_menu.model_quality)
		if audio_menu.reduced_motion_override>=0:
			reduced_motion_preferred=audio_menu.reduced_motion
		else:
			audio_menu.reduced_motion=reduced_motion_preferred
		audio_menu.fullscreen_enabled=requested_fullscreen or root.mode==Window.MODE_FULLSCREEN or root.mode==Window.MODE_EXCLUSIVE_FULLSCREEN
		tactical_dynamics.reduced_motion=reduced_motion_preferred
		if pc_audio: pc_audio.set_mix(audio_menu.settings)
		root.add_child(audio_menu)
		# Window controls can change fullscreen too; keep the menu checkmark true.
		root.size_changed.connect(func():
			var fullscreen: bool=root.mode==Window.MODE_FULLSCREEN or root.mode==Window.MODE_EXCLUSIVE_FULLSCREEN
			if is_instance_valid(audio_menu) and fullscreen!=audio_menu.fullscreen_enabled:
				audio_menu.fullscreen_enabled=fullscreen
				audio_menu.refresh_controls()
				if frontdoor: frontdoor.sync_settings())
		audio_menu.graphics_selected.connect(_choose_graphics)
		audio_menu.hud_style_selected.connect(_choose_hud_style)
		audio_menu.wilson_style_selected.connect(_choose_wilson_style)
		audio_menu.quality_selected.connect(_choose_graphics_quality)
		audio_menu.model_quality_selected.connect(_choose_model_quality)
		audio_menu.speed_selected.connect(_choose_speed)
		audio_menu.state_requested.connect(_request_state)
		audio_menu.control_notice.connect(_show_control_notice)
		audio_menu.mix_changed.connect(_sync_web_controls)
		audio_menu.fullscreen_toggled.connect(_set_fullscreen)
		audio_menu.reduced_motion_toggled.connect(_set_reduced_motion)
		audio_menu.settings_requested.connect(_open_ingame_settings)
		_connect_web_resync()
		audio_menu.resized.connect(_layout_audio_menu)
		_layout_audio_menu.call_deferred()
	_load_cockpit_presentation(directory)
	if play_mode:
		if trace_mode and play_display:
			play_display.resized.connect(func():
				if not closing and not _frontdoor_blocked(): _reapply_pass_if_resized.call_deferred())
		play_display.set_hud_style(audio_menu.hud_style)
		tandem_frame.typography.set_hud_style(audio_menu.hud_style)
		tandem_frame.frontend_art.set_hud_style(audio_menu.hud_style)
		audio_menu.black_wilson_available=tandem_frame.frontend_art.black_wilson_available
		if not tandem_frame.frontend_art.set_wilson_style(audio_menu.wilson_style):
			audio_menu.wilson_style=tandem_frame.frontend_art.wilson_style
		tandem_frame.frontend_art.splash_aftermath_art.motion_enabled=ending_motion_allowed(OS.get_cmdline_user_args(),reduced_motion_preferred)
		var portrait_motion := portrait_motion_allowed(OS.get_cmdline_user_args(),reduced_motion_preferred)
		tandem_frame.portrait_art.motion_enabled=portrait_motion
		tandem_frame.frontend_art.motion_enabled=portrait_motion
		tandem_frame.gunner_trim.set_hud_style(audio_menu.hud_style)
		# Offer Genesis only when its native pack actually loaded (hash-checked).
		audio_menu.genesis_available=not pc_only and tandem_frame.native_graphics.loaded
		audio_menu.refresh_controls()
		var explicit_mode: bool="--original-art" in args or "--graphics" in args
		var fallback_mode: String=audio_menu.default_graphics_mode()
		var initial_mode: String="ega" if "--original-art" in args else audio_menu.preferred_graphics_mode if not audio_menu.preferred_graphics_mode.is_empty() else fallback_mode
		if "--graphics" in args: initial_mode=args[args.find("--graphics")+1]
		# Saved intent survives missing optional imports. Explicit CLI requests
		# remain strict and transient; neither startup path writes preferences.
		var preferred_unavailable: bool=not explicit_mode and initial_mode not in audio_menu.available_graphics_modes()
		if preferred_unavailable: initial_mode=fallback_mode
		if not audio_menu.choose_graphics(initial_mode,false):
			if explicit_mode or not (audio_menu.choose_graphics(fallback_mode,false) or audio_menu.choose_graphics("upscaled",false)):
				printerr("Requested graphics assets are unavailable: "+initial_mode)
				quit(2)
				return
			preferred_unavailable=true
		if preferred_unavailable:
			var shown: String="Tactical" if audio_menu.graphics_mode=="tactical" else "Genesis Upscaled"
			graphics_fallback_note="Saved graphics are unavailable with this import. Showing "+shown+"; preference retained."
			audio_menu.preference_note=graphics_fallback_note
			audio_menu.refresh_controls()
	if frontdoor_enabled():
		frontdoor=Frontdoor.new()
		frontdoor.menu=audio_menu
		root.add_child(frontdoor)
		if is_instance_valid(frontdoor.main):
			frontdoor.main.reduced_motion=reduced_motion_preferred
			frontdoor.main.may_enter_range=_may_enter_range
			frontdoor.main.range_active_changed.connect(_set_practice_active)
			if not frontdoor.main.reference_range:
				frontdoor.main.range_art.roster=draw_view.tactical_vehicle_assets
				frontdoor.main.range_art.terrain=draw_view.tactical_material_atlas
				frontdoor.main.range_art.effects=draw_view.effect_art
				if pc_audio:
					var recordings: Dictionary=pc_audio.recorded_effect_streams.merged(pc_audio.polish.streams,true)
					frontdoor.main.sound.bind_range_audio(recordings,pc_audio.world_audio.streams.get("field"))
		frontdoor.game_selected.connect(_frontdoor_select)
		frontdoor.quit_selected.connect(_close)
		frontdoor.original_selected.connect(_frontdoor_continue)
		frontdoor.route_cancel_requested.connect(_frontdoor_cancel)
		frontdoor.settings_closed.connect(_close_ingame_settings)
		_choose_graphics_quality(audio_menu.quality.msaa,audio_menu.quality.anisotropy)
		audio_menu.frontdoor_active=true
		audio_menu.hide()
	if audio_menu:
		audio_menu.settings_available=frontdoor!=null
		audio_menu.refresh_controls()
	var python := Bridge.default_python()
	var state_path := "artifacts/pc-source-boot-01/mission-entry/reference.state" if trace_mode else "reference/pc-live/mission-entry/reference.state"
	var startup_state := "" if boot_mode else directory.path_join(state_path)
	# Frame-sensitive intro comparison requires a shared neutral START boundary.
	# This diagnostic alone uses it; ordinary Play continues to cold boot.
	if boot_mode and capture and "--capture-intro" in args:
		startup_state=directory.path_join("artifacts/pc-neutral-boot-01/neutral-boot/reference.state")
	var save_path := output.path_join("saves")
	if "--saves" in args:
		var index := args.find("--saves")+1
		if index>=args.size() or args[index].begins_with("--"):
			printerr("--saves requires a local save directory")
			quit(2)
			return
		save_path=anchor_path(directory,args[index])
	# Play draws only the paired actors; capture and the --trace caption keep the
	# complete world. Substitute bridges without the property are unaffected.
	bridge.set("slim_samples",play_mode and not capture)
	# Private component first-use work stays behind startup, before guest time.
	if play_mode and pc_audio and draw_view is DrawPass and draw_view.tactical_vehicle_assets.ready:
		# Synthesis runs synchronously on first use. Keep the six immutable
		# cues in the existing cache, with no playback or guest clock advance.
		const Field=preload("res://scripts/wreck_field.gd")
		for style in range(Field.CRACKLE+1):Field.score(style)
	if pc_audio and pc_audio.world_audio.streams.has("cow") and draw_view.tactical_vehicle_assets.ready:
		var warmup: Dictionary = pc_audio.world_audio.cow_visibility.prewarm(draw_view.tactical_vehicle_assets,world_viewport)
		print("PC_COW_PREWARM: "+JSON.stringify(warmup))
	bridge.start(python, startup_state, save_path,
		output.path_join("host.log"), "trace" if trace_mode else "reference", "--frame-audit" in args)
	startup_ready=true

func _finish_startup_display() -> void:
	if not play_mode: return
	if not startup_splash.finished:
		var notes: Array=[graphics_fallback_note,genesis_art_note].filter(func(note):return not note.is_empty())
		if not notes.is_empty():
			if frontdoor and not frontdoor_shown: deferred_notice="\n".join(notes)
			else: _show_control_notice("\n".join(notes))
	status.hide()
	startup_splash.finish()
	if frontdoor and not frontdoor_shown:
		frontdoor_shown=true
		_set_frontdoor(true)
	if OS.has_feature("web") and not web_viewer_ready and bridge.host != null:
		bridge.host.presentationReady()
		web_viewer_ready=true

# Capture/trace tools keep their original direct-entry contract. Ordinary Play,
# packaged apps and Web share this frontdoor through the same viewer.
func frontdoor_enabled() -> bool:
	return play_mode and boot_mode and not capture

func _frontdoor_blocked() -> bool:
	return frontdoor!=null and audio_menu.frontdoor_active

func _cover_may_return() -> bool:
	# An open Play menu or reader belongs to the original game's session; the
	# cover would hide its menu bar and leave the popup over the cover.
	return not _frontdoor_blocked() and frontdoor_route.return_ready and Keyboard.held().is_empty() and not state_control_pending and pending_state_command.is_empty() and audio_menu.open_menus.is_empty()

func _set_frontdoor(active: bool) -> void:
	if active and pc_audio: pc_audio.world_audio.stop()
	# Tab cannot change speed on the cover, which is outside the original game.
	# Return there at normal speed: a gameplay fast forward would otherwise mute
	# the cover music and start the next original game at 8x without sound.
	if active and fast_forward!=1:
		audio_menu.speed=1
		_choose_speed(1)
		audio_menu.refresh_controls()
	frontdoor.set_active(active)
	play_display.visible=not active
	audio_menu.visible=not active
	audio_menu.frontdoor_active=active
	audio_menu.release_keys=true
	audio_menu.shortcut_keys.clear()
	_reset_live_clock()
	if active and pc_audio:
		if "music_source_program" in pc_audio: pc_audio.music_source_program=""
		pc_audio.apply_music_context("menu",not pc_only or pc_audio.music_bank.independent)
	elif not active and pc_audio and _decoded_image!=null:
		_apply_frontend_music(_decoded_image,previous_program,previous_presentation,previous if not previous.is_empty() else null)
	if not active:
		_reapply_pass_if_resized()
	if not active and not deferred_notice.is_empty():
		_show_control_notice(deferred_notice)
		deferred_notice=""
	_sync_web_controls()

func _may_enter_range() -> bool:
	return _frontdoor_blocked() and not frontdoor.busy and frontdoor_route.phase=="idle" \
		and not bridge.pending and not state_control_pending and pending_state_command.is_empty() \
		and not closing and audio_menu.open_menus.is_empty() and not frontdoor.settings_overlay_open()

func _set_practice_active(active: bool) -> void:
	practice_active=active
	_reset_live_clock()
	if pc_audio: pc_audio.apply_music_context("menu",not active and (not pc_only or pc_audio.music_bank.independent))

func _frontdoor_select(destination: String) -> void:
	if practice_active: return
	if not _frontdoor_blocked() or frontdoor.busy: return
	if frontdoor_route.begin(destination):
		route_started=Time.get_ticks_msec()
		var title: String={"info":"M1-Info"}.get(destination,destination.capitalize())
		frontdoor.show_route(frontdoor_route.failure if frontdoor_route.phase=="fallback" else "Opening "+title+"...",frontdoor_route.phase=="fallback",frontdoor_route.progress())

func _frontdoor_cancel() -> void:
	if not _frontdoor_blocked() or not frontdoor.busy: return
	frontdoor_route.cancel()
	frontdoor.clear_route()

func _open_ingame_settings() -> void:
	if frontdoor==null or _frontdoor_blocked() or closing or state_control_pending or not pending_state_command.is_empty(): return
	if pc_audio: pc_audio.set_source_paused(true)
	audio_menu.frontdoor_active=true
	audio_menu.hide()
	audio_menu.release_keys=true
	audio_menu.shortcut_keys.clear()
	frontdoor.open_settings(true)
	_sync_web_controls()

func _close_ingame_settings() -> void:
	if frontdoor==null: return
	if pc_audio: pc_audio.set_source_paused(false)
	play_display.visible=true
	audio_menu.visible=true
	audio_menu.frontdoor_active=false
	audio_menu.release_keys=true
	audio_menu.shortcut_keys.clear()
	_reset_live_clock()
	_reapply_pass_if_resized()
	if pc_audio and _decoded_image!=null:
		_apply_frontend_music(_decoded_image,previous_program,previous_presentation,previous if not previous.is_empty() else null)
	_sync_web_controls()

func _set_fullscreen(enabled: bool) -> void:
	if OS.has_feature("web") or DisplayServer.get_name()=="headless": return
	root.mode=Window.MODE_FULLSCREEN if enabled else Window.MODE_WINDOWED
	if audio_menu:
		audio_menu.fullscreen_enabled=enabled
		audio_menu.refresh_controls()

func _set_reduced_motion(enabled: bool) -> void:
	reduced_motion_preferred=enabled
	tactical_dynamics.reduced_motion=enabled
	if enabled:
		tactical_dynamics.clear_motion()
		if tandem_frame:
			tandem_frame.set_tactical_dynamics(Vector2.ZERO)
	if tandem_frame and tandem_frame.frontend_art:
		tandem_frame.frontend_art.splash_aftermath_art.motion_enabled=ending_motion_allowed(OS.get_cmdline_user_args(),enabled)
		var portrait_motion := portrait_motion_allowed(OS.get_cmdline_user_args(),enabled)
		tandem_frame.frontend_art.motion_enabled=portrait_motion
		if tandem_frame.portrait_art:
			tandem_frame.portrait_art.motion_enabled=portrait_motion
	if frontdoor and is_instance_valid(frontdoor.main):
		frontdoor.main.reduced_motion=enabled

func _frontdoor_continue() -> void:
	frontdoor_route.phase="playing"
	frontdoor.clear_route()
	_set_frontdoor(false)

func _advance_frontdoor() -> bool:
	if practice_active: return false
	if frontdoor_route.phase in ["idle","fallback"]:return false
	# In-game Settings also blocks the guest, but it is not a cover route: a
	# route left in "playing" must not hand back and hide the open overlay.
	if frontdoor.settings_overlay_open():return false
	if Time.get_ticks_msec()-route_started>120000:
		frontdoor_route._fail()
	var step: Array=frontdoor_route.next_step()
	if not step.is_empty():
		var title: String={"info":"M1-Info"}.get(frontdoor_route.destination,frontdoor_route.destination.capitalize())
		frontdoor.show_route("Opening "+title+"...",false,frontdoor_route.progress())
		return bridge.step(step[0],step[1])
	if frontdoor_route.phase=="playing":_frontdoor_continue()
	elif frontdoor_route.phase=="fallback":frontdoor.show_route(frontdoor_route.failure,true)
	return false

## Check what the viewer itself writes, including host.log, before the host's
## separate save-directory check. A pinned capture.json may be in an unpinned folder.
static func output_inside_source(root: String, path: String, capturing := false) -> bool:
	var guard = load("res://scripts/main.gd")
	if guard.capture_directory(path,root).is_empty(): return true
	var names := ["host.log"]
	if capturing:
		names.append_array(["paired-view.png","surface-view.png","tandem-frame.png","original-frame.png","capture.json"])
	if DirAccess.dir_exists_absolute(path):
		var folder := DirAccess.open(path)
		if folder==null: return true
		for name: String in names:
			if folder.is_link(name) or folder.dir_exists(name): return true
	var manifest := root.path_join("tests/gate_fixtures.json")
	if not FileAccess.file_exists(manifest): return false
	var pins = JSON.parse_string(FileAccess.get_file_as_string(manifest))
	if not pins is Dictionary: return true
	var target: String = guard._real_path(path).to_lower().trim_suffix("/")+"/"
	for group in ["fixtures","live"]:
		var entries = pins.get(group,{})
		if not entries is Dictionary: return true
		for entry: String in entries:
			var fixture := root.path_join(entry)
			if not FileAccess.file_exists(fixture) and not DirAccess.dir_exists_absolute(fixture): continue
			var blocked: String = guard._real_path(fixture).to_lower()
			if blocked.is_empty() or target.begins_with(blocked+"/") or (blocked.get_base_dir()+"/"==target and blocked.get_file() in names): return true
	return false

## Godot runs from godot/ under --path; relative paths mean the repo root, as in the launchers.
static func anchor_path(directory: String, path: String) -> String:
	var resolved := ProjectSettings.globalize_path(path)
	return directory.path_join(resolved) if resolved.is_relative_path() else resolved

static func audio_requested(tracing: bool, args: Array) -> bool:
	return tracing and "--no-audio" not in args

static func capture_chunks(steps: Array) -> Array:
	var result: Array = []
	for step: Array in steps:
		var remaining := int(step[0])
		while remaining>0:
			var count := mini(remaining,60)
			result.append([count,step[1].duplicate()])
			remaining -= count
	return result

func _label(text: String, size: int) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	return label

func _configure_window() -> void:
	if play_mode: root.title = ProjectSettings.get_setting("application/config/name")
	# Startup project overrides are applied after SceneTree._initialize(). Apply
	# the requested native size once the real window exists, then trust its actual
	# size signals (including OS limits, HiDPI and fullscreen transitions).
	if requested_window_size!=Vector2i.ZERO: root.size = requested_window_size
	if requested_fullscreen: root.mode = Window.MODE_FULLSCREEN

func _layout_audio_menu() -> void:
	# macOS uses its menu bar without touching the image. Other backends reserve
	# a header above the largest complete 4:3 game rectangle, never over the HUD.
	if audio_menu and play_display:
		play_display.offset_top=0 if audio_menu.is_native_menu() else audio_menu.get_combined_minimum_size().y

func _build_play_ui() -> void:
	play_display = PlayDisplay.new()
	root.add_child(play_display)
	play_display.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	world_viewport = play_display.world_viewport
	tandem_viewport = play_display.tandem_viewport
	tandem_frame = play_display.tandem_frame
	# These retain diagnostic state/capture access without exposing extra tactical
	# information or research furniture over the original game screen.
	picture = TextureRect.new()
	caption = _label("",18)
	for node in [picture,caption]: play_display.add_child(node)
	picture.hide()
	caption.hide()
	startup_splash=StartupSplash.new()
	play_display.add_child(startup_splash)
	startup_splash.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	startup_splash.load_cover("/" if OS.has_feature("web") else ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir())
	startup_splash.reference_selected.connect(func(name):
		if audio_menu:audio_menu.open_reference(name)
		else:InterfaceTheme.show_reference(root,name))
	status=startup_splash.message
	control_notice=_label("",18)
	control_notice.mouse_filter=Control.MOUSE_FILTER_IGNORE
	control_notice.autowrap_mode=TextServer.AUTOWRAP_WORD_SMART
	control_notice.horizontal_alignment=HORIZONTAL_ALIGNMENT_CENTER
	control_notice.add_theme_constant_override("outline_size",4)
	control_notice.add_theme_color_override("font_outline_color",Color.BLACK)
	var notice_box := StyleBoxFlat.new()
	notice_box.bg_color=Color(0.05,0.09,0.07,0.86)
	notice_box.border_color=Color("65764e")
	notice_box.set_border_width_all(1)
	notice_box.set_corner_radius_all(6)
	notice_box.content_margin_left=16;notice_box.content_margin_right=16
	notice_box.content_margin_top=8;notice_box.content_margin_bottom=8
	control_notice.add_theme_stylebox_override("normal",notice_box)
	play_display.add_child(control_notice)
	control_notice.set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	control_notice.offset_left=24;control_notice.offset_right=-24;control_notice.offset_top=12
	control_notice.hide()
	_build_stage(world_viewport)

func _show_control_notice(message: String) -> void:
	if _web_control_polling:
		_web_control_notice=message
	if not is_instance_valid(control_notice):return
	control_notice.text=message
	# Keep overwrite warnings visible for the full 4 s confirmation window.
	var duration := 4200 if "again" in message else 2500
	notice_until=Time.get_ticks_msec()+duration
	control_notice.show()

static func graphics_launch_error(args: Array) -> String:
	if "--graphics" not in args: return ""
	var index := args.find("--graphics")+1
	var mode: String = args[index] if index<args.size() else ""
	if mode not in ["ega","ega_upscaled","genesis","upscaled","modern","tactical"]:
		return "--graphics requires ega, ega_upscaled, genesis, upscaled, modern or tactical"
	if "--pc-only" in args and mode=="genesis":
		return "--graphics genesis requires the optional Genesis import; unavailable with --pc-only"
	return ""

func _configure_art_requests(args: Array) -> void:
	pc_only = "--pc-only" in args
	pc_presentation_requested = (play_mode and not wire_mode) or "--cockpit-art" in args or (trace_mode and "--original-art" not in args and "--gunner-art" not in args and not wire_mode)
	cockpit_art_requested = pc_presentation_requested and not pc_only
	gunner_art_requested = not pc_only and ("--gunner-art" in args or cockpit_art_requested)
	genesis_colours_requested = not pc_only and (cockpit_art_requested or "--genesis-colours" in args) and "--pc-colours" not in args

func _load_world_presentation(directory: String, args: Array) -> void:
	invalidate_presentation_cache()
	if genesis_colours_requested: genesis_style.load_palette(directory.path_join("reference/genesis/extracted/gunner/palette.gpl"))
	if trace_mode: tandem_frame.frontend_art.text_enabled = "--original-text" not in args
	if trace_mode and pc_presentation_requested and not wire_mode and "--flat-world" not in args:
		var terrain := TerrainStyle.new()
		if terrain.load_assets(directory.path_join("local-art/pc-terrain-remastered/detail-v1")):
			if not pc_only and "--original-hills" not in args: terrain.load_hills(directory)
			draw_view.terrain_style = terrain
	if trace_mode and cockpit_art_requested and not wire_mode and "--original-effects" not in args:
		var effects := EffectArt.new()
		if effects.load_assets(directory): draw_view.effect_art = effects
	# Modern is optional and preloaded. Toggling performs no file I/O.
	if trace_mode and pc_presentation_requested and not wire_mode:
		draw_view.modern_assets.mapping_only=true
		draw_view.tactical_vehicle_assets.gpu_only=true
		tandem_frame.modern_available=draw_view.load_modern_assets(directory)
	if trace_mode and pc_presentation_requested and "--original-text" not in args:
		tandem_frame.typography.load_sources(directory.path_join("GAME"))

func _load_cockpit_presentation(directory: String) -> void:
	invalidate_presentation_cache()
	if play_display: play_display.tactical_chrome.instruments.load_sources(directory)
	if play_mode: tandem_frame.load_tactical_art(directory)
	if trace_mode and pc_presentation_requested and pc_only: tandem_frame.load_pc_presentation(directory)
	# A PC-only launch must never inspect or load the optional donor pack,
	# even when those files happen to exist in a developer's checkout.
	if pc_only: return
	if trace_mode and cockpit_art_requested:
		# Absent donors are an ordinary PC-only install. A damaged import is named.
		if not tandem_frame.load_genesis_art(directory) and tandem_frame.genesis_art_reason!="Genesis cockpit donors not imported":
			genesis_art_note="Genesis cockpit art disabled: "+tandem_frame.genesis_art_reason
			if audio_menu: audio_menu.presentation_note=genesis_art_note
	elif trace_mode and gunner_art_requested:
		var art_path := directory.path_join("local-art/pc-ui-remastered/gunner-plate-v2.png")
		if FileAccess.file_exists(art_path):
			# Pinned like every other donor; a changed file stays original.
			if FileAccess.get_sha256(art_path)==GUNNER_PLATE_SHA256: tandem_frame.set_gunner_art(Image.load_from_file(art_path))
			else: genesis_art_note="Gunner material art disabled: gunner-plate-v2.png hash mismatch"
	if play_mode: tandem_frame.load_graphics_sources(directory)

func _apply_frontend_music(source: Image, program: Dictionary, presentation: Dictionary, state: Variant=null) -> void:
	var supplemental: Variant = pc_audio.get("supplemental")
	if supplemental != null:
		supplemental.observe_frame(source, program,
			func(): return not _frontdoor_blocked() and (audio_menu==null or (audio_menu.window_focused and audio_menu.open_menus.is_empty())) and root.has_focus())
	# Independent score uses no Genesis import and never drives the guest.
	var allowed: bool=not pc_only or pc_audio.music_bank.independent
	var context: String=pc_audio.music_context_for_frame(source,program,presentation,state) if allowed and pc_audio.has_method("music_context_for_frame") else ""
	pc_audio.apply_music_context(context,allowed)

func _build_ui() -> void:
	if play_mode:
		_build_play_ui()
		return
	var canvas := Control.new()
	root.add_child(canvas)
	canvas.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.color = Color("0c1510")
	canvas.add_child(background)
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var margin := MarginContainer.new()
	canvas.add_child(margin)
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]: margin.add_theme_constant_override("margin_" + side, 24)
	var stack := VBoxContainer.new()
	stack.add_theme_constant_override("separation", 14)
	margin.add_child(stack)
	stack.add_child(_label("ABRAMS  /  ORIGINAL PC TO GODOT", 32))
	stack.add_child(_label("Live bridge research. The original executable owns movement, turning and ammunition.", 20))
	var panels := HBoxContainer.new()
	panels.size_flags_vertical = Control.SIZE_EXPAND_FILL
	panels.add_theme_constant_override("separation", 24)
	stack.add_child(panels)
	for side in 2:
		var column := VBoxContainer.new()
		column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		panels.add_child(column)
		column.add_child(_label("ORIGINAL PC FRAMEBUFFER" if side == 0 else (("GODOT / REMASTERED COCKPIT" if cockpit_art_requested else "GODOT WORLD / ORIGINAL COCKPIT" if not wire_mode else "GODOT WIREFRAME / ORIGINAL COCKPIT") if trace_mode else "GODOT: ORIGINAL CAMERA / STATIC FACES"), 19))
		if side == 0:
			var aspect := AspectRatioContainer.new()
			aspect.ratio = 4.0 / 3.0
			aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
			column.add_child(aspect)
			picture = TextureRect.new()
			picture.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			picture.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST
			aspect.add_child(picture)
		else:
			world_aspect = AspectRatioContainer.new()
			world_aspect.size_flags_vertical = Control.SIZE_EXPAND_FILL
			column.add_child(world_aspect)
			var display := TextureRect.new()
			display.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
			world_aspect.add_child(display)
			world_viewport = SubViewport.new()
			world_viewport.size = Vector2i(1024, 388)
			world_viewport.own_world_3d = true
			world_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
			display.add_child(world_viewport)
			if trace_mode:
				world_aspect.ratio = 4.0 / 3.0
				tandem_viewport = SubViewport.new()
				tandem_viewport.size = Vector2i(1280, 800)
				tandem_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
				display.add_child(tandem_viewport)
				# Explicit child-first viewport ordering: the composition must
				# sample this pass's world, including the first resized frame.
				world_viewport.reparent(tandem_viewport)
				tandem_frame = TandemFrame.new()
				tandem_frame.size = Vector2(1280, 800)
				tandem_viewport.add_child(tandem_frame)
				display.texture = tandem_viewport.get_texture()
			else:
				display.texture = world_viewport.get_texture()
			_build_stage(world_viewport)
	status = _label("Starting the locally supplied PC game...", 22)
	stack.add_child(status)
	caption = _label("", 18)
	stack.add_child(caption)
	stack.add_child(_label("Arrows/keypad: original controls   Enter: select   Q: mission quit   Esc: pause/back   F1 to F4: stations", 18))
	var footer := "Original camera, draw queue, static detail selection and face rejection. Wireframe research view: dynamic vehicles, solid occlusion and materials are still pending."
	if trace_mode:
		footer = "Scanout-paired Godot world with original cockpit, reticle and messages. Source-resolution UI is temporary; high-resolution artwork and exact polygon edges remain open."
		if gunner_art_requested: footer = "Material pilot: verified gunner-surround pixels use high-resolution art. Instruments and other stations remain original. Camera geometry stays authoritative."
		if cockpit_art_requested: footer = "High-resolution cockpit materials follow original pixel provenance. Live instruments, messages, visibility and controls remain authoritative."
		if pc_only: footer = "PC-only presentation: high-resolution world and PC typography, original cockpit and effects. Genesis artwork requires the optional import."
		if wire_mode: footer = "Original wireframe diagnostic. Omit --wire for filled surfaces."
	stack.add_child(_label(footer,17))

func _build_stage(viewport: SubViewport) -> void:
	var world := Node3D.new()
	viewport.add_child(world)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("293338")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("c3ced2")
	environment.environment.ambient_light_energy = 0.65
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-40, -30, 0)
	light.light_energy = 1.4
	world.add_child(light)
	world_view = WorldView.new()
	world.add_child(world_view)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.look_at_from_position(Vector3(10, 8, 12), Vector3(0, 1.5, 0))
	camera.make_current()
	draw_view = DrawPass.new()
	draw_view.record_source_points = false
	# Primitives this pass's replay dropped fail closed to the source frame.
	if tandem_frame: tandem_frame.world_replay = draw_view
	draw_view.solid_enabled = trace_mode and not wire_mode
	draw_view.retain_render_target = play_mode and trace_mode and not wire_mode
	draw_view.screen_light_enabled = tactical_light_allowed and trace_mode and not wire_mode
	camera.add_child(draw_view)
	world_view.visible = not trace_mode

static func frame_remainder(elapsed_seconds: float, source_fps: float) -> float:
	# Keep the fractional phase. Resetting to zero turns 59.92 Hz into 30 Hz
	# under a steady 60 Hz redraw. Whole missed intervals are still discarded:
	# never invent a catch-up batch or backdate a newly sampled key press.
	return fmod(elapsed_seconds,1.0/source_fps)

func _intro_input(event: InputEvent) -> void:
	if not intro_active or _frontdoor_blocked() or capture or closing or state_control_pending or not pending_state_command.is_empty(): return
	if not event is InputEventKey or not event.pressed or event.echo: return
	var code: int=event.keycode if event.keycode!=0 else event.physical_keycode
	if code!=KEY_ESCAPE or event.meta_pressed or event.ctrl_pressed or event.alt_pressed: return
	# Use the same menu, reference-reader and focus quarantine as ordinary keys.
	# A read-only query: probing with Escape alone must not release the gates
	# of other keys still held (game_keys trims gates to the list it is given).
	if audio_menu and not audio_menu.key_passes("escape"): return
	if intro_skip_step<0: intro_skip_step=0

func _observe_intro(image: Image, program: Dictionary, presentation: Dictionary) -> void:
	# Recognition uses pinned original pixels, independent of graphics mode,
	# replacement art and audio. Hidden frontdoor navigation keeps its own pace.
	intro_active=play_mode and not capture and not _frontdoor_blocked() and frontdoor_route.proof.context_for_frame(image,program,presentation)=="intro"
	intro_shot_active=intro_active and frontdoor_route.proof.intro_phase.begins_with("flash-")
	if not intro_active and intro_skip_step>=0:
		intro_skip_step=-1
		if pc_audio and pc_audio.has_method("set_transport_muted"):
			pc_audio.set_transport_muted(_transport_mute())
		# A held skip key must never also cancel/exit the menu we just reached.
		if audio_menu: audio_menu.release_keys=true
		_reset_live_clock()

func _live_callback_elapsed_seconds() -> float:
	return 0.0 if _live_process_begin_usec==0 else maxf(0.0,(Time.get_ticks_usec()-_live_process_begin_usec)/1000000.0)

func _reset_live_clock() -> void:
	# Retain the callback-start reference for the next delta, excluding work
	# before a restore/menu/speed reset. No pre-reset credit in this callback.
	elapsed=-_live_callback_elapsed_seconds()
	_live_process_credit_enabled=false

## The original turns Colonel Wilson's page by itself, on 78 of his 199 speaking pages before his last word. The page now waits
## for him (Nell, 26 December 2026): just before its time is up, no further frame is asked for until he has finished. A key turns
## it at once, as ever, and where his voice is off the original's own time stands.
var page_shown := -1        # his page on show, as the portrait counts them
var page_frames := 0        # original frames asked for since it came up
var page_cue := ""
var page_turns := INF       # the original may turn it after this many
var page_ends_msec := 0     # no recording holds the game longer than it lasts

func _page_waits() -> bool:
	var office=tandem_frame.frontend_art if tandem_frame else null
	if office==null or office.active.get("scene")!="office" or not pc_audio or not pc_audio.has_method("active_wilson_voice_state"): return false
	if office.page_seq!=page_shown:
		page_shown=office.page_seq
		page_frames=0
	var voice: Dictionary=pc_audio.active_wilson_voice_state()
	var cue:=str(voice.get("cue",""))
	if cue!=page_cue:
		page_cue=cue
		page_turns=INF if cue.is_empty() else float(office.vance.note_for(cue).get("page",INF))*fps-6
		page_ends_msec=Time.get_ticks_msec()+int(1000.0*float(voice.get("duration",0.0)))+200
	return page_frames>=page_turns and Time.get_ticks_msec()<page_ends_msec

func _advance_live_frame() -> bool:
	if capture or closing or state_control_pending or not pending_state_command.is_empty() or bridge.pending or not bridge.failure.is_empty():
		return false
	if _frontdoor_blocked():return _advance_frontdoor()
	if intro_active and intro_skip_step>=0:
		# Escape advances individual credits but cannot dismiss the last hold.
		# Fast-forward neutral frames instead: the PC reaches its own menu,
		# without a skip key that could also select or cancel anything there.
		var skipping: bool=bridge.step(INTRO_SKIP_BATCH,[])
		if skipping:
			intro_skip_step+=1
			if intro_skip_step>=INTRO_SKIP_STEPS: intro_skip_step=-1
			_reset_live_clock()
			inflight_fast=true
			if pc_audio: pc_audio.set_transport_muted(true)
		return skipping
	var delivery_fps: float=fps*(INTRO_SPEED if intro_shot_active and fast_forward==1 else 1.0)
	var intra: float=_live_callback_elapsed_seconds() if _live_process_credit_enabled else 0.0
	var available: float=elapsed+intra
	if available<1.0/delivery_fps:return false
	# Sample current original keys once, never queue a second outstanding frame.
	var held := Keyboard.held()
	if audio_menu: held=audio_menu.game_keys(held)
	if _page_waits() and held.is_empty() and fast_forward==1: return false
	# Fast-forward changes wall-clock delivery only: the host still executes
	# every original frame in order at its unchanged emulated CPU settings.
	var sent: bool=bridge.step(fast_forward,held)
	if sent:
		page_frames+=fast_forward
		# Work can cross the deadline after poll/decoding. Dispatch now, then
		# subtract its credit so the next Godot delta cannot count it twice.
		# Working if one exact source frame is sent, with no catch-up burst.
		elapsed=frame_remainder(available,delivery_fps)-intra
		inflight_fast=fast_forward>1
	return sent

func _choose_graphics(mode: String) -> void:
	if pc_audio: pc_audio.world_audio.stop()
	invalidate_presentation_cache()
	if play_display: play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	if mode in ["modern","tactical"] and not tandem_frame.modern_available:
		audio_menu.graphics_mode=tandem_frame.graphics_mode
		audio_menu.refresh_controls()
		return
	var was_modern: bool=draw_view.modern_enabled
	var was_tactical: bool=draw_view.tactical_landscape
	draw_view.modern_enabled=mode in ["modern","tactical"]
	draw_view.tactical_landscape=mode=="tactical"
	if not tandem_frame.set_graphics_mode(mode):
		draw_view.modern_enabled=was_modern
		draw_view.tactical_landscape=was_tactical
		audio_menu.graphics_mode=tandem_frame.graphics_mode
		return
	_reset_tactical_dynamics()
	_choose_graphics_quality(audio_menu.quality.msaa,audio_menu.quality.anisotropy)
	# Replay the already paired drawing only. No guest frame or audio advances.
	var drawing=previous_presentation.get("draw_pass")
	if drawing is Dictionary:
		var displayed: Dictionary=drawing.duplicate(false)
		if previous_presentation.get("palette_rgb") is Array:
			displayed.palette_rgb=previous_presentation.palette_rgb
		draw_view.apply_pass(displayed,_start_preview)
	else:
		draw_view.apply_pass({"objects":[]})
	# Present again now the world is rebuilt in the new mode: whether the world
	# may composite depends on this replay's own warnings, not the old mode's.
	tandem_frame.set_graphics_mode(mode)
	if play_display and play_display.hud_style=="tactical":
		play_display.set_hud_frame(previous_presentation,previous_program,tandem_frame._current_plate_mask,
			not tandem_frame.dynamic_map_art.packet.is_empty(),
			tandem_frame.cockpit_art_ids==[1])
	_reapply_pass_if_resized()
	_restore_tandem_update_mode()
	audio_menu.refresh_controls()

func _restore_tandem_update_mode() -> void:
	if not play_display or not tandem_frame: return
	var frontend_art: Variant = tandem_frame.get("frontend_art")
	var frontend_visible_val: Variant = frontend_art.get("visible") if frontend_art != null else false
	var frontend_visible: bool = frontend_visible_val is bool and frontend_visible_val
	var retain_val: Variant = draw_view.get("retain_render_target") if draw_view != null else false
	var world_val: Variant = tandem_frame.get("world_enabled")
	var static_world: bool = retain_val is bool and retain_val and world_val is bool and world_val and not frontend_visible
	play_display.tandem_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE if static_world else SubViewport.UPDATE_ALWAYS

## A HUD or station change can resize world_viewport after apply_pass has sized
## ownership and the light targets; replay the same paired drawing at the new
## size so this frame's ownership, depth and light match the composited world.
func _reapply_pass_if_resized() -> void:
	if draw_view == null: return
	# Painted, not refined: a night or thermal pass keeps source colours but
	# still sizes ownership for the audio beds.
	var painted: Variant = draw_view.get("ownership_painted")
	var ownership: Variant = draw_view.get("ownership")
	if not (painted is bool and painted) or ownership == null or world_viewport == null or ownership.size == world_viewport.size: return
	var drawing = previous_presentation.get("draw_pass")
	if not drawing is Dictionary: return
	var displayed: Dictionary = drawing.duplicate(false)
	if previous_presentation.get("palette_rgb") is Array:
		displayed.palette_rgb = previous_presentation.palette_rgb
	var light_node: Variant = draw_view.get("tactical_light")
	var was_light_val: Variant = light_node.get("active") if light_node != null else false
	var was_light: bool = was_light_val is bool and was_light_val
	var was_clean: bool = draw_view.render_warnings.is_empty()
	draw_view.apply_pass(displayed,_start_preview)
	var now_light_val: Variant = light_node.get("active") if light_node != null else false
	var now_light: bool = now_light_val is bool and now_light_val
	var cached_source: Variant = tandem_frame.get("_cached_source") if tandem_frame != null else null
	if tandem_frame != null and cached_source != null and (now_light != was_light or draw_view.render_warnings.is_empty() != was_clean):
		tandem_frame.set_frame(tandem_frame._cached_source, tandem_frame._cached_presentation, tandem_frame._cached_world, tandem_frame._cached_program)
	var tv: Variant = play_display.get("tandem_viewport") if play_display != null else null
	if tv != null and tv.render_target_update_mode != SubViewport.UPDATE_ALWAYS:
		tv.render_target_update_mode = SubViewport.UPDATE_ONCE
	invalidate_presentation_cache()

func _choose_hud_style(style: String) -> void:
	if not play_display: return
	if not play_display.set_hud_style(style):
		audio_menu.hud_style=play_display.hud_style
		audio_menu.refresh_controls()
		return
	tandem_frame.typography.set_hud_style(style)
	tandem_frame.frontend_art.set_hud_style(style)
	tandem_frame.gunner_trim.set_hud_style(style)
	# The instrument round counters follow the HUD inside set_frame. A static
	# original frame would otherwise hit the cache and keep the old treatment.
	invalidate_presentation_cache()
	play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	if tandem_frame._cached_source!=null:
		# Replay the frame already shown. No guest frame or audio advances.
		tandem_frame.set_frame(tandem_frame._cached_source,tandem_frame._cached_presentation,tandem_frame._cached_world,tandem_frame._cached_program)
		tandem_frame.present_frontend(tandem_frame._cached_program)
	if style=="tactical":
		play_display.set_hud_frame(previous_presentation,previous_program,tandem_frame._current_plate_mask,
			not tandem_frame.dynamic_map_art.packet.is_empty(),
			tandem_frame.cockpit_art_ids==[1])
	_reapply_pass_if_resized()
	_restore_tandem_update_mode()

func _choose_wilson_style(style: String) -> void:
	if not tandem_frame: return
	if not tandem_frame.frontend_art.set_wilson_style(style):
		audio_menu.wilson_style=tandem_frame.frontend_art.wilson_style
		audio_menu.refresh_controls()
		return
	invalidate_presentation_cache()
	if play_display:
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ALWAYS
	if tandem_frame._cached_source!=null:
		tandem_frame.set_frame(tandem_frame._cached_source,tandem_frame._cached_presentation,tandem_frame._cached_world,tandem_frame._cached_program)
		tandem_frame.present_frontend(tandem_frame._cached_program)
	_restore_tandem_update_mode()

func _choose_graphics_quality(samples: int, anisotropy: int) -> void:
	if audio_menu and draw_view is DrawPass:
		draw_view.tactical_effects.air.bounce.quality=audio_menu.surface_bounce
		if frontdoor and frontdoor.main:frontdoor.main.air.bounce.quality=audio_menu.surface_bounce
	# Headless startup runs before the cover's _ready has built its stage.
	if frontdoor and frontdoor.stage:
		frontdoor.stage.msaa_3d=PlayDisplay.MSAA_LEVELS[samples]
		frontdoor.stage.anisotropic_filtering_level=PlayDisplay.ANISOTROPY_LEVELS[anisotropy]
	if play_display:
		play_display.set_graphics_quality(tandem_frame.graphics_mode,samples,anisotropy)
		invalidate_presentation_cache()

func _choose_model_quality(level: int) -> void:
	if draw_view is DrawPass and draw_view.tactical_vehicle_assets.set_model_quality(level):
		draw_view.clear_mesh_cache()
		if frontdoor and is_instance_valid(frontdoor.main) and frontdoor.main.has_method("refresh_tactical_models"):
			frontdoor.main.refresh_tactical_models()
		invalidate_presentation_cache()

func _choose_speed(multiplier: int) -> void:
	fast_forward=multiplier
	_reset_live_clock()
	if pc_audio: pc_audio.set_transport_muted(_transport_mute() or inflight_fast)
	if play_mode:
		var app_name := str(ProjectSettings.get_setting("application/config/name"))
		root.title=app_name if multiplier==1 else "%s (%dx fast forward)"%[app_name,multiplier]

func _request_state(operation: String, slot: int) -> void:
	if _frontdoor_blocked() or closing or state_control_pending or not pending_state_command.is_empty(): return
	intro_skip_step=-1
	pending_state_command={"op":operation,"slot":slot}
	# A save neither advances nor rewinds the guest: a reply already in flight
	# is real play and keeps its sound. A load discards what follows it.
	if pc_audio and operation in STATE_LOAD_OPS: pc_audio.set_transport_muted(true)

func _reset_audio_timeline() -> void:
	# A save restarts the worker without rewinding the guest, so sounds
	# already started still present played frames. A load stops them.
	if pc_audio == null: return
	if state_control_op=="save_state" and pc_audio.has_method("continue_timeline"): pc_audio.call("continue_timeline")
	else: pc_audio.reset_timeline()

## Presentation audio stays muted through fast forward, a pending load and an
## intro skip. The skip's next batch is sent later in the same sample; without
## the skip here music would start and stop between the two calls.
func _transport_mute() -> bool:
	return fast_forward>1 or _state_load_muted() or intro_skip_step>=0

func _state_load_muted() -> bool:
	return state_control_op in STATE_LOAD_OPS or pending_state_command.get("op","") in STATE_LOAD_OPS

func _connect_web_resync() -> void:
	# Tab and in-canvas menu changes never pass through the browser toolbar.
	# Mirror them after the handlers resolve (or revert) the state shown.
	audio_menu.graphics_selected.connect(_queue_web_sync.unbind(1))
	audio_menu.hud_style_selected.connect(_queue_web_sync.unbind(1))
	audio_menu.quality_selected.connect(_queue_web_sync.unbind(2))
	audio_menu.speed_selected.connect(_queue_web_sync.unbind(1))
	audio_menu.state_requested.connect(_queue_web_sync.unbind(2))

func _queue_web_sync() -> void:
	if web_sync_queued: return
	web_sync_queued=true
	_flush_web_sync.call_deferred()

func _flush_web_sync() -> void:
	if not web_sync_queued: return
	web_sync_queued=false
	_sync_web_controls()

func runtime_presentation_status() -> Dictionary:
	# Read-only delivery diagnostics, also carried by native capture receipts.
	var vehicles = draw_view.tactical_vehicle_assets if draw_view else null
	return {"roster_models":vehicles.models.size() if vehicles else 0,
		"roster_status":vehicles.detail_status if vehicles else "unavailable",
		"roster_cpu_geometry_released":vehicles.cpu_geometry_released if vehicles else false,
		"score_cues":pc_audio.music_bank.manifest.get("tracks",{}).size() if pc_audio else 0,
		"score_independent":pc_audio.music_bank.independent if pc_audio else false,
		"music_playing":pc_audio.music.playing if pc_audio else false,
		"music_context":pc_audio.music_context if pc_audio else "",
		"frontdoor_active":_frontdoor_blocked()}

func _sync_web_controls(message: String = "") -> void:
	web_sync_queued=false
	if not OS.has_feature("web") or audio_menu == null or bridge.host == null: return
	bridge.host.updateControls(JSON.stringify({"modes":audio_menu.available_graphics_modes(),
		"graphics":audio_menu.graphics_mode,"hud_styles":audio_menu.HUD_STYLES,
		"hud_style":audio_menu.hud_style,"slots":audio_menu.state_slots,
		"speed":audio_menu.speed,"busy":audio_menu.busy or _frontdoor_blocked(),"message":message,
		"quality":audio_menu.quality,"quality_levels":audio_menu.QUALITY_LEVELS,
		"audio":audio_menu.settings,"audio_defaults":audio_menu.DEFAULTS,
		"presentation_runtime":runtime_presentation_status(),
		"quality_error":audio_menu.quality_error,"audio_error":audio_menu.save_error}))

static func _web_control_integer(value, maximum: int) -> int:
	# Godot JSON numbers may be floats. Booleans, numeric strings, non-finite
	# and fractional values never become valid presentation-setting requests.
	if typeof(value) not in [TYPE_INT,TYPE_FLOAT] or value<0 or value>maximum or value!=floor(value):return -1
	return int(value)

func _poll_web_controls() -> void:
	if not OS.has_feature("web") or closing or _failure_latched or audio_menu == null or bridge.host == null: return
	var handled := false
	_web_control_polling = true
	_web_control_notice = ""
	for index in 8:
		var raw := str(bridge.host.takeControl())
		if raw.is_empty(): break
		var action = JSON.parse_string(raw)
		if not action is Dictionary: continue
		handled = true
		_apply_web_control(action)
	_web_control_polling = false
	var notice := _web_control_notice
	_web_control_notice = ""
	if handled: _sync_web_controls(notice)

## One browser toolbar or chord action, under the same gates as its native control.
func _apply_web_control(action: Dictionary) -> void:
	match str(action.get("op", "")):
		"save_state", "load_state", "load_previous":
			var slot: int=_web_control_integer(action.get("slot"),5)
			if slot>=0: audio_menu.request_state(str(action.op), slot)
		# The shell's keyboard chords take the native shortcut path: an
		# occupied slot 1 needs a confirming second press, and an open
		# canvas menu or reader withholds the chord, as natively.
		"quick_save":
			if audio_menu.open_menus.is_empty(): audio_menu.quick_save()
		"quick_load":
			var slot: int=_web_control_integer(action.get("slot"),1)
			if slot>=0 and audio_menu.open_menus.is_empty(): audio_menu.quick_load(slot)
		"graphics": audio_menu.choose_graphics(str(action.get("mode", "")))
		"hud_style": audio_menu.choose_hud_style(str(action.get("style", "")))
		# As the native chord: not on the cover, nor under an open menu or reader.
		"cycle_graphics":
			if not audio_menu.frontdoor_active and audio_menu.open_menus.is_empty(): audio_menu.cycle_graphics()
		"speed":
			audio_menu.choose_speed(1 if audio_menu.speed == 8 else 8)
		"quality":
			var samples: int=_web_control_integer(action.get("samples"),16)
			if samples>=0:audio_menu.choose_quality(str(action.get("setting","")),samples)
		"audio":
			var percent: int=_web_control_integer(action.get("percent"),100)
			if percent>=0:audio_menu.choose(str(action.get("channel","")),percent)
		"reset_audio": audio_menu.reset_mix()
		"reset_quality": audio_menu.reset_quality()
		"help": audio_menu.open_reference("keyboard-controls.html")

func _send_state_command() -> void:
	if pending_state_command.is_empty() or bridge.pending or state_control_pending: return
	if bridge.state_command(pending_state_command.op,int(pending_state_command.slot)):
		state_control_pending=true
		state_control_op=str(pending_state_command.op)
		pending_state_command.clear()
	elif bridge.failure.is_empty() and not bridge.closing:
		# A transport that rejects the operation outright must not leave it
		# queued: the queue blocks every original frame until it is sent.
		pending_state_command.clear()
		if audio_menu and audio_menu.has_method("set_state_status"):
			audio_menu.set_state_status(audio_menu.state_slots,"This state operation is unavailable here")
		_sync_web_controls("This state operation is unavailable here")
		if pc_audio: pc_audio.set_transport_muted(fast_forward>1)

func _state_result(message: Dictionary) -> void:
	# Restored samples carry their own original snapshot and a new audio
	# timeline. This control response never advances or injects a game key.
	var restored = message.get("restored")
	if restored is Dictionary:
		_apply_sample(restored)
	state_control_pending=false
	state_control_op=""
	if audio_menu and audio_menu.has_method("set_state_status"):
		audio_menu.set_state_status(message.get("slots",[]),str(message.get("message","State operation finished")))
	_sync_web_controls(str(message.get("message", "")))
	if pc_audio: pc_audio.set_transport_muted(fast_forward>1)
	_reset_live_clock()

func _capture_deadline_msec() -> int:
	return 180000 if boot_mode or "--capture-vehicle" in OS.get_cmdline_user_args() else 60000

func _process(delta: float) -> bool:
	_live_process_begin_usec=Time.get_ticks_usec()
	_live_process_credit_enabled=true
	var finished := _process_frame(delta)
	_live_process_begin_usec=0
	_live_process_credit_enabled=false
	return finished

func _process_frame(delta: float) -> bool:
	# The first rendered cover is the only startup yield, with no guest running.
	if not startup_ready and bridge.failure.is_empty(): return false
	elapsed += delta
	_poll_web_controls()
	# Freeze the farm pose before polling. The visible draw and the
	# accompanying cow exposure proof must consume the same uniforms.
	if not _frontdoor_blocked() and _pasture_can_move() and draw_view.tactical_vehicle_view.advance_pasture(delta):
		play_display.world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	if practice_active and not audio_menu.open_menus.is_empty():
		var practice = frontdoor.main
		if not practice.paused and practice.sim.status=="active":
			practice.paused=true
			practice.sound.stop_all()
			practice.ui.rebuild_buttons()
	if is_instance_valid(control_notice) and Time.get_ticks_msec()>=notice_until:control_notice.hide()
	for message in bridge.poll():
		# A pending step/restore can reply after Close. Consume it so the host can
		# exit, but never restart presentation audio after its shutdown drain.
		if closing: continue
		if message.type=="state_result": _state_result(message)
		else: _apply_sample(message)
	if not bridge.failure.is_empty():
		if not _failure_latched:
			_failure_latched = true
			if frontdoor:
				frontdoor.set_active(false)
				play_display.show()
			if audio_menu:
				audio_menu.visible = false
				audio_menu.set_process_input(false)
			# The browser page offers its own Reload; there is no window to close.
			status.text = "Game stopped: " + bridge.failure + ("" if OS.has_feature("web") else "\nClose this window to exit.")
			status.show()
			if play_mode: startup_splash.show_error(status.text)
			if capture: _close()
			elif not closing:
				# Keep actionable failures visible instead of making Play disappear.
				bridge.close()
				if pc_audio: pc_audio.stop_all()
		if not closing:
			return false
	if closing:
		if close_after_save:
			if not bridge.failure.is_empty(): pending_state_command.clear()
			elif bridge.pending:
				if not _close_expired(): return false
				pending_state_command.clear()
			elif not pending_state_command.is_empty():
				# Sent outside the closing guard, so no presentation restarts.
				state_control_pending=false
				_send_state_command()
				if not pending_state_command.is_empty(): pending_state_command.clear()
				return false
			close_after_save=false
			close_deadline = Time.get_ticks_msec() + (5000 if not bridge.failure.is_empty() else 30000)
			bridge.close()
		if bridge.has_exited() and audio_drained: quit(0 if bridge.failure.is_empty() and bridge.exit_code() == 0 else 1)
		elif _close_expired():
			# Never signal the child: exiting closes its pipes, and a helper that
			# recovers still flushes on EOF. The supervisor reaps a worker that hangs
			# while a reply is outstanding five seconds after EOF, which releases the
			# save lock; one wedged in its own shutdown is not bounded there.
			printerr("PC_VIEW_FAILED: PC core host did not exit after close; see the local host log")
			quit(1)
		return false
	if not bridge.pending:
		if not pending_state_command.is_empty():
			_send_state_command()
			return false
		if capture:
			if auto_index < auto_steps.size():
				var step: Array = auto_steps[auto_index]
				auto_index += 1
				bridge.step(step[0], step[1])
			elif campaign_review_pending:
				# Diagnostic driver only: END may show a different number of review
				# pages. Select R+R only after its exact original prompt is visible.
				if not campaign_choice.is_empty():
					if campaign_choice=="continue": auto_steps.append_array([[10,["left"]],[90,[]]])
					auto_steps.append_array([[10,["return"]],[600,[]]])
					campaign_review_pending=false
				elif previous_program.get("name")=="END":
					auto_steps.append_array([[10,["space"]],[90,[]]])
				else:
					bridge.failure="Campaign capture left END before the original R+R prompt"
				# Rechunk the unconsumed suffix without changing the delivered prefix.
				auto_steps=auto_steps.slice(0,auto_index)+capture_chunks(auto_steps.slice(auto_index))
			elif not capture_done:
				capture_done = true
				if capture_effect>=0 and not capture_effect_seen:
					bridge.failure = "Original effect was not observed before capture route ended"
					_close()
				else: _capture.call_deferred()
		else:
			_advance_live_frame()
	if capture and Time.get_ticks_msec() - started > _capture_deadline_msec():
		bridge.failure = "capture deadline"
		_close()
	_animate_ending(delta)
	_animate_portraits(delta)
	if not _frontdoor_blocked():
		_animate_water(delta)
		_animate_tactical_dynamics(delta)
	return false

static func ending_motion_allowed(args: Array, reduced_motion: bool) -> bool:
	return "--no-ending-motion" not in args and not reduced_motion

static func portrait_motion_allowed(args: Array, reduced_motion: bool) -> bool:
	return "--no-portrait-motion" not in args and not reduced_motion

## The OS or browser reduced-motion preference. Read once at Play start.
static func system_reduced_motion() -> bool:
	if OS.has_feature("web"):
		var browser = JavaScriptBridge.get_interface("window")
		if browser == null: return false
		var media = browser.matchMedia("(prefers-reduced-motion: reduce)")
		return media != null and bool(media.matches)
	var os_name := OS.get_name()
	if os_name=="macOS":
		var preference: Array=[]
		# Read the system preference only; never write a player setting.
		if OS.execute("/usr/bin/defaults",["read","com.apple.universalaccess","reduceMotion"],preference,false)==0 and not preference.is_empty():
			return str(preference[0]).strip_edges() in ["1","true"]
	elif os_name=="Windows":
		var out: Array=[]
		if OS.execute("reg",["query","HKCU\\Control Panel\\Desktop\\WindowMetrics","/v","MinAnimate"],out,false)==0 and not out.is_empty():
			return str(out[0]).strip_edges().ends_with("0")
	elif os_name=="Linux":
		var out: Array=[]
		if OS.execute("gsettings",["get","org.gnome.desktop.interface","enable-animations"],out,false)==0 and not out.is_empty():
			return str(out[0]).strip_edges()=="false"
	return false

func _animate_ending(delta: float) -> void:
	if _frontdoor_blocked() or capture or closing or state_control_pending or not pending_state_command.is_empty() or not play_mode or tandem_frame==null: return
	if audio_menu and (not audio_menu.window_focused or not audio_menu.open_menus.is_empty()): return
	if tandem_frame.frontend_art.visible and tandem_frame.frontend_art.splash_aftermath_art.advance(delta):
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _visible_crew_caption() -> String:
	if tandem_frame == null or tandem_frame.typography == null: return ""
	var primary := ""
	var secondary := ""
	var extra: PackedStringArray = []
	for run in tandem_frame.typography.runs:
		var k := str(run.get("kind", ""))
		if k == "crew_primary": primary = str(run.get("text", ""))
		elif k == "crew_secondary": secondary = str(run.get("text", ""))
		elif k.begins_with("crew"): extra.append(str(run.get("text", "")).strip_edges())
	if not primary.is_empty() or not secondary.is_empty():
		return (primary + secondary).strip_edges()
	return " ".join(extra).strip_edges()

func _animate_portraits(delta: float) -> void:
	# A menu, or another window in front, stops neither the original nor its voices. The men go on too, or a mouth stands open.
	if _frontdoor_blocked() or capture or closing or state_control_pending or not pending_state_command.is_empty() or not play_mode or tandem_frame==null or play_display==null: return
	if fast_forward>1: return
	var voice_state: Dictionary = pc_audio.active_voice_state() if pc_audio and pc_audio.has_method("active_voice_state") else {}
	var changed := false
	if tandem_frame.portrait_art and tandem_frame.portrait_art.visible and not tactical_dynamics.paused:
		var t_motion := {}
		var eng_m = voice_state.get("engine_motion", {})
		if eng_m is Dictionary and not eng_m.is_empty():
			t_motion = eng_m.duplicate()
		if tactical_dynamics.enabled:
			t_motion["hull_shift"] = tactical_dynamics.shift
			t_motion["speed"] = tactical_dynamics._speed
		if tandem_frame.portrait_art.advance(delta, voice_state, _visible_crew_caption(), t_motion):
			changed = true
	if tandem_frame.frontend_art and tandem_frame.frontend_art.visible and tandem_frame.frontend_art.active.get("scene") == "office":
		var w_dialogue: String = tandem_frame.frontend_art._wilson_visible_dialogue()
		var w_pose: int = int(tandem_frame.frontend_art.active.get("pose", 0))
		if pc_audio and pc_audio.has_method("sync_wilson_dialogue"):
			pc_audio.sync_wilson_dialogue(w_dialogue, tandem_frame.frontend_art.wilson_style, w_pose)
		var w_voice: Dictionary = pc_audio.active_wilson_voice_state() if pc_audio and pc_audio.has_method("active_wilson_voice_state") else {}
		if tandem_frame.frontend_art.advance(delta, w_voice):
			changed = true
	elif pc_audio and pc_audio.has_method("clear_wilson_dialogue") and not pc_audio.last_wilson_spoken_key.is_empty():
		pc_audio.clear_wilson_dialogue()
	if changed:
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _animate_water(delta: float) -> void:
	if capture or closing or state_control_pending or not pending_state_command.is_empty() or not play_mode or not trace_mode or play_display==null or tandem_frame==null or not tandem_frame.world_enabled or tandem_frame.graphics_mode!="tactical" or previous_program.get("name")!="SIM":return
	if audio_menu and (not audio_menu.window_focused or not audio_menu.open_menus.is_empty()):return
	# The original pause holds every explicit clock; fast forward and reduced motion rest it too.
	if tactical_dynamics.paused or fast_forward>1 or reduced_motion_preferred or tactical_dynamics.reduced_motion:return
	if draw_view.advance_water(delta):
		# The same world texture changed on the GPU. Refresh the final cockpit
		# without decoding source pixels or rebuilding its source-owned masks.
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

func _reset_tactical_dynamics() -> void:
	hind_watch.reset()
	tactical_dynamics.reset()
	if tandem_frame:tandem_frame.set_tactical_dynamics(Vector2.ZERO)
	if draw_view:draw_view.tactical_effects.reset_dynamics()

func _pasture_can_move() -> bool:
	if capture or closing or state_control_pending or not pending_state_command.is_empty() or not play_mode or not trace_mode or not play_display or not tandem_frame or not draw_view is DrawPass:return false
	if audio_menu and (not audio_menu.window_focused or not audio_menu.open_menus.is_empty()):return false
	return tactical_dynamics_allowed and tandem_frame.graphics_mode=="tactical" and tandem_frame.world_enabled and previous_program.get("name")=="SIM" and fast_forward==1 and not tactical_dynamics.paused and not tactical_dynamics.reduced_motion and not reduced_motion_preferred

func _animate_tactical_dynamics(delta: float) -> void:
	if capture or closing or state_control_pending or not pending_state_command.is_empty() or not play_mode or not trace_mode or play_display==null or tandem_frame==null:return
	# Only frames that reach the clock below may show a kill from its first frame.
	if draw_view: draw_view.tactical_effects.clock_enabled=false
	# The guest runs on without the explicit clock: spend bursts, never freeze them.
	if draw_view and (fast_forward>1 or not tactical_dynamics_allowed or tactical_dynamics.reduced_motion) and draw_view.tactical_effects.rest_dynamics():
		play_display.world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
		play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	if not tactical_dynamics_allowed or tandem_frame.graphics_mode!="tactical" or not tandem_frame.world_enabled or previous_program.get("name")!="SIM" or fast_forward>1:return
	if audio_menu and (not audio_menu.window_focused or not audio_menu.open_menus.is_empty()):return
	var armour_changed:bool=tactical_dynamics.advance(delta)
	if armour_changed:tandem_frame.set_tactical_dynamics(tactical_dynamics.shift)
	var effects_changed:bool=false
	if tactical_dynamics.enabled and not tactical_dynamics.paused and not tactical_dynamics.reduced_motion:
		draw_view.tactical_effects.clock_enabled=true
		effects_changed=draw_view.tactical_effects.advance_dynamics(delta)
		if hind_watch.advance(delta):effects_changed=true
		if draw_view is DrawPass and draw_view.tactical_foliage.advance_field(delta): effects_changed=true
	# Crew and pasture motion share the paused and reduced-motion gates.
	if draw_view is DrawPass and not tactical_dynamics.paused and not tactical_dynamics.reduced_motion and not reduced_motion_preferred:
		if draw_view.tactical_vehicle_view.advance_crew(delta): effects_changed=true
	if effects_changed:play_display.world_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE
	if armour_changed or effects_changed:play_display.tandem_viewport.render_target_update_mode=SubViewport.UPDATE_ONCE

## A load (or a restarted save worker) presents a new timeline.
func _reset_timeline_presentation() -> void:
	if tandem_frame:
		tandem_frame.portrait_art.reset_motion()
		tandem_frame.frontend_art.reset_motion()
		tandem_frame.frontend_art.splash_aftermath_art.reset_motion()
		tandem_frame.frontend_art.intro_art.reset_shot()
	invalidate_presentation_cache()
	draw_view.reset_water_animation()
	if draw_view is DrawPass:
		draw_view.tactical_vehicle_view.cabins.clear()
		draw_view.tactical_vehicle_view.pasture_seconds=0.0
	_reset_tactical_dynamics()
	# A save continues the same guest, so its pause holds. A load replaces it:
	# the loaded game's own gate events decide again.
	if state_control_op!="save_state": tactical_dynamics.paused=false
	_reset_audio_timeline()
	if frontdoor_route: frontdoor_route.reset_observation()

func _apply_sample(message: Dictionary) -> void:
	# A bad divisor can strand Play with no request in flight and no timeout.
	var rate: Variant = message.get("fps")
	if typeof(rate) not in [TYPE_INT,TYPE_FLOAT] or not is_finite(float(rate)) or rate<=0 or not is_finite(1.0/float(rate)):
		bridge.failure="invalid original frame rate"
		return
	if message.get("timeline_reset",false): _reset_timeline_presentation()
	if message.has("slots") and audio_menu and audio_menu.has_method("set_state_status"):
		audio_menu.set_state_status(message.slots)
		_sync_web_controls()
	# The browser worker could not read checkpoint storage at boot.
	if message.get("storage_warning") is String and audio_menu and audio_menu.has_method("set_checkpoints_unavailable"):
		audio_menu.set_checkpoints_unavailable(message.storage_warning)
		_sync_web_controls()
	if pc_audio and pc_audio.has_method("set_transport_muted"):
		pc_audio.set_transport_muted(fast_forward>1 or inflight_fast or _state_load_muted())
	var dynamics_transport:bool=not inflight_fast and fast_forward<=1 and not _state_load_muted()
	inflight_fast=false
	if pc_audio and not pc_audio.apply_audio(message.get("audio", {})):
		bridge.failure = pc_audio.failure
		return
	tactical_dynamics.observe(message,tactical_dynamics_allowed and dynamics_transport and play_mode and trace_mode and not capture and tandem_frame!=null and tandem_frame.graphics_mode=="tactical")
	# Observation can clear an impulse without an animation tick (station/load).
	if tandem_frame:tandem_frame.set_tactical_dynamics(tactical_dynamics.shift if tactical_dynamics.enabled else Vector2.ZERO)
	if pc_audio and pc_audio.has_method("set_transport_muted"):
		pc_audio.set_transport_muted(_transport_mute())
	var state = message.get("state")
	if not state is Dictionary and not trace_mode:
		bridge.failure = "SIM state is unavailable. No substitute simulation was started."
		return
	samples += 1
	if capture: print("PC_VIEW_SAMPLE %d sequence=%d" % [samples, int(message.sequence)])
	fps = float(rate)
	if _original_exited(message):
		# Keep the last original game frame; never present the DOS prompt.
		if not closing: _advance_live_frame()
		return
	var image := _decoded_image
	var web_rgb: bool = message.get("rgb_bytes") is PackedByteArray
	var raw_rgb: PackedByteArray = message.rgb_bytes if web_rgb else PackedByteArray()
	var source_encoding: String = "" if web_rgb else str(message.get("png", ""))
	var changed: bool = image==null or (raw_rgb.size()!=320*200*3 or raw_rgb!=_decoded_rgb if web_rgb else (source_encoding.is_empty() or source_encoding!=_decoded_png))
	if changed:
		if web_rgb:
			if raw_rgb.size() != 320 * 200 * 3:
				bridge.failure = "invalid original RGB framebuffer"
				return
			image = Image.create_from_data(320, 200, false, Image.FORMAT_RGB8, raw_rgb)
		else:
			image=Image.new()
			var png_bytes:=Marshalls.base64_to_raw(source_encoding)
			if png_bytes.is_empty() or image.load_png_from_buffer(png_bytes) != OK:
				bridge.failure = "invalid original framebuffer"
				return
		_decoded_png=source_encoding
		_decoded_rgb=raw_rgb
		_decoded_image=image
	if campaign_review_pending:
		var probe := image.duplicate()
		probe.convert(Image.FORMAT_RGB8)
		var digest := HashingContext.new()
		digest.start(HashingContext.HASH_SHA256)
		digest.update(probe.get_data())
		campaign_choice={
			"179660660519b1e466871e94b9bae9ecae5c35ce22a92a1b19d9f7b2c36ecfba":"continue",
			"dd261b967d88052666983f1d36607c8935192ef56ed2bc2e9f0e406487662433":"rest"
		}.get(digest.finish().hex_encode(),"")
	if frontdoor:
		var program: Dictionary=message.get("program",{}) if message.get("program") is Dictionary else {}
		frontdoor_route.observe(image,program,message.get("presentation",{}),int(message.get("sequence",0)))
		if _cover_may_return():
			frontdoor_route.rest()
			_set_frontdoor(true)
	# The completed packet owns its pixels and metadata. Once validated, the
	# original host may compute the next frame while we build this presentation.
	# All Godot scene work remains on the main thread; capture never prefetches.
	_observe_intro(image,message.get("program",{}) if message.get("program") is Dictionary else {},message.get("presentation",{}))
	_advance_live_frame()
	# Play hides this rect; only captures and the comparison viewer read it.
	if (capture or not play_mode) and (changed or picture.texture==null):
		if picture.texture is ImageTexture and DisplayServer.get_name()!="headless" and Vector2i(picture.texture.get_size())==image.get_size() and (picture.texture as ImageTexture).get_format()==image.get_format():
			(picture.texture as ImageTexture).update(image)
		else:
			picture.texture = ImageTexture.create_from_image(image)
	previous_program = message.get("program", {}) if message.get("program") is Dictionary else {}
	_start_preview=false
	# The intro's authored shot is timed by original frames, never by wall clock.
	var frontend_layer = tandem_frame.get("frontend_art") if tandem_frame else null
	if frontend_layer != null: frontend_layer.intro_art.source_frame = int(message.get("sequence", -1))
	if pc_audio and not _frontdoor_blocked():
		_apply_frontend_music(image,previous_program,message.get("presentation",{}),state)
	if not state is Dictionary:
		previous = {}
		previous_presentation = message.get("presentation", {})
		var preview = previous_presentation.get("draw_pass")
		var preview_world: Texture2D = null
		if previous_program.get("name")=="START" and preview is Dictionary and preview.get("frontend_scene")=="START/ANIM" and preview.get("camera") is Dictionary:
			var displayed: Dictionary=preview.duplicate(false)
			if previous_presentation.get("palette_rgb") is Array:
				displayed.palette_rgb=previous_presentation.palette_rgb
			var preview_palette: Variant=displayed.get("palette_rgb")
			draw_view.presentation_palette=genesis_style.for_original(preview_palette) if genesis_colours_requested and preview_palette is Array else []
			var preview_camera: Dictionary=preview.camera.duplicate(false)
			preview_camera.matrix_q14_columns=[16384,0,0,0,16384,0,0,0,16384]
			preview_camera.world_position_raw=[0,0,0]
			var dimensions:=PcCamera.apply(camera,preview_camera,Vector3.ZERO)
			if dimensions.x>0 and dimensions.y>0:
				if play_mode: play_display.set_camera_dimensions(dimensions)
				else: world_viewport.size=dimensions*4
				# Ownership and colour viewports must use the same extent on the
				# first menu frame, before either mesh is built.
				_start_preview=true
				draw_view.apply_pass(displayed,_start_preview)
				preview_world=world_viewport.get_texture()
			else:
				draw_view.apply_pass({"objects": []})
		else:
			draw_view.apply_pass({"objects": []})
		var frontend := _present_tandem(image, previous_presentation, preview_world, previous_program)
		if play_mode and not frontend: _reapply_pass_if_resized()
		_finish_startup_display()
		if not play_mode:
			status.text = "ORIGINAL PC: " + str(previous_program.get("name","STARTING"))
			caption.text = "Original menu/briefing or SIM initialization. Showing the original framebuffer; no substitute simulation."
			if frontend: caption.text = "GENESIS ART: " + tandem_frame.frontend_art.active.name + " | original PC content, timing and controls"
		return
	if message.has("static_wire_geometry"):
		world_view.set_geometry(message.static_wire_geometry)
	var position: Array = state.world_position_raw
	var frame = state.camera
	var paired_world: Texture2D = null
	if trace_mode:
		previous_presentation = message.get("presentation", {})
		var drawing = previous_presentation.get("draw_pass")
		if drawing is Dictionary and drawing.get("camera") is Dictionary:
			var displayed: Dictionary = drawing.duplicate(false)
			if previous_presentation.get("palette_rgb") is Array:
				displayed.palette_rgb = previous_presentation.palette_rgb
			draw_view.presentation_palette = genesis_style.for_original(displayed.palette_rgb) if genesis_colours_requested else []
			frame = drawing.camera.duplicate(false)
			frame.matrix_q14_columns = [16384,0,0,0,16384,0,0,0,16384]
			frame.world_position_raw = [0,0,0]
			var dimensions: Vector2i = PcCamera.apply(camera, frame, Vector3.ZERO)
			if dimensions.x > 0 and dimensions.y > 0:
				if play_mode: play_display.set_camera_dimensions(dimensions)
				else: world_viewport.size = dimensions * 4
				# As on the menu: ownership and colour viewports share this clip's
				# extent, so a station switch never registers at the old aspect.
				draw_view.apply_pass(displayed)
				if play_mode and not capture and draw_view is DrawPass and tactical_dynamics_allowed and dynamics_transport and not reduced_motion_preferred and not tactical_dynamics.reduced_motion and previous_program.get("name")=="SIM" and draw_view.tactical_landscape:
					hind_watch.observe(draw_view,displayed,message.get("audio",{}))
				else:
					hind_watch.reset()
				paired_world=world_viewport.get_texture()
			else:
				draw_view.apply_pass({"objects": []})
			if capture_effect>=0 and not capture_effect_seen:
				for object: Dictionary in displayed.objects:
					if object.get("sprite_status","")=="observed" and int(object.get("bitmap_index",-1))==capture_effect:
						capture_effect_seen = true
						auto_index = auto_steps.size()
		else:
			draw_view.apply_pass({"objects": []})
	else:
		world_view.apply_state(state)
		if frame is Dictionary:
			var dimensions: Vector2i = PcCamera.apply(camera, frame, world_view.anchor)
			if dimensions.x > 0 and dimensions.y > 0:
				if play_mode: play_display.set_camera_dimensions(dimensions)
				else: world_viewport.size = dimensions * 4
				# Source 320x200 pixels stretch to 4:3 outside the 3D projection.
				world_aspect.ratio = float(dimensions.x) / (float(dimensions.y) * 1.2)
	var frontend := false
	if trace_mode:
		frontend = _present_tandem(image, previous_presentation, paired_world, previous_program)
		if play_mode and not frontend: _reapply_pass_if_resized()
		tandem_frame.set_tactical_dynamics(tactical_dynamics.shift if tactical_dynamics.enabled else Vector2.ZERO)
		if pc_audio and dynamics_transport and tandem_frame.world_enabled and not frontend and draw_view.ownership_painted and draw_view.render_warnings.is_empty():
			var world_drawing: Dictionary = previous_presentation.get("draw_pass", {})
			var world_ui: Dictionary = previous_presentation.get("ui_overlay", {})
			pc_audio.world_audio.observe(world_drawing, draw_view.ownership, tandem_frame._decoded_mask("ui", str(world_ui.get("mask_png", ""))), int(message.audio.frame), int(message.audio.epoch),
				func(): return tandem_frame.world_enabled and draw_view.modern_enabled and not _frontdoor_blocked() and (audio_menu==null or (audio_menu.window_focused and audio_menu.open_menus.is_empty())) and root.has_focus(),
				{"view":draw_view.tactical_vehicle_view,"assets":draw_view.tactical_vehicle_assets,"world":world_viewport,"camera":camera,
				"source":{"pass_sequence":world_drawing.get("sequence"),"start_ram_sha256":world_drawing.get("start_ram_sha256"),
					"video_sha256":previous_presentation.get("video_sha256"),"ui_sha256":world_ui.get("mask_sha256")}})
	previous = state
	_finish_startup_display()
	# Hidden research labels cause text shaping/layout even when not displayed.
	if play_mode: return
	status.text = "%s   HEADING %03d   SIGHT %03d   SPEED %d   FUEL %d" % [str(state.station).to_upper(), state.heading_degrees, state.bearing_degrees, state.speed_display, state.fuel_display]
	caption.text = "HEAT %d   SABOT %d   AX %d   COAX %d     World: %s   Window: %s   Objects: %d" % [state.ammunition.HEAT, state.ammunition.SABOT, state.ammunition.AX, state.ammunition.COAX, str(position), str(state.world.window_origin), state.world.static.size()]
	if trace_mode:
		var drawing = previous_presentation.get("draw_pass")
		if drawing is Dictionary:
			caption.text += "\nDraw pass %d   Vehicle polygons %d   Sprites %d   Unsupported commands %d" % [int(drawing.sequence), draw_view.dynamic_polygon_count, draw_view.sprite_count, drawing.unsupported.size() + draw_view.render_warnings.size()]
		else:
			caption.text += "\nNo paired geometry: " + str(previous_presentation.get("reason", "awaiting scanout"))
		if not tandem_frame.world_enabled:
			caption.text += "\nORIGINAL FRAME FALLBACK: " + tandem_frame.fallback_reason
		if not genesis_art_note.is_empty(): caption.text += "\n" + genesis_art_note.to_upper()
		if cockpit_art_requested:
			caption.text += "\nGENESIS-DERIVED COCKPITS: " + str(tandem_frame.cockpit_art_ids) + " | PC live values"
			caption.text += " | illustrated instrument cells: %d" % tandem_frame.instrument_art.active.size()
			caption.text += " | vector gauges: %d" % tandem_frame.instrument_art.gauges.size()
			caption.text += " | source-verified graticule" if not tandem_frame.reticle_art.packet.is_empty() else ""
			if not tandem_frame.portrait_art.active.is_empty(): caption.text += " | Genesis " + tandem_frame.portrait_art.active.name + " portrait"
			caption.text += " | moving driver assembly" if tandem_frame.driver_assembly_enabled else ""
			caption.text += " | Genesis colour study" if genesis_colours_requested and not genesis_style.palette.is_empty() else ""
			caption.text += " | terrain detail" if draw_view.terrain_active else ""
			caption.text += " | verified high-res text: %d" % tandem_frame.typography.runs.size()
		elif gunner_art_requested:
			caption.text += "\n" + ("HIGH-RES GUNNER SURROUND: original instruments retained" if tandem_frame.gunner_art_enabled else "ORIGINAL MATERIALS: " + tandem_frame.gunner_art_reason)
	if frontend:
		caption.text = "GENESIS MOTOR POOL: original PC arming menu, values and controls"
	previous = state

## Ordinary Play treats the original's EXIT as quitting the game, as on a real
## PC, and closes normally so the host flushes the campaign disk. Captures and
## comparison views keep showing DOS for diagnosis. A sample without the flag
## (a program handoff) restarts the count.
func _original_exited(message: Dictionary) -> bool:
	if not play_mode or capture or not message.get("original_exited",false):
		original_exit_since=-1
		return false
	var sequence:=int(message.get("sequence",0))
	if original_exit_since<0: original_exit_since=sequence
	if sequence-original_exit_since>=ORIGINAL_EXIT_FRAMES and not closing:
		print("PC_ORIGINAL_EXIT: closing Play at original sequence %d"%sequence)
		_close()
	return true

func _capture() -> void:
	if not campaign_capture_phase.is_empty():
		var expected_program := "START" if campaign_capture_phase=="new" else "SIM"
		if previous_program.get("name")!=expected_program or (expected_program=="SIM" and previous.is_empty()):
			bridge.failure="Campaign capture did not reach its original save/resume boundary"
			_close()
			return
	print("PC_VIEW_CAPTURE_WAIT")
	await process_frame
	# Captures must not wait indefinitely for an OS-scheduled window redraw.
	# This deferred method runs on the main thread and advances no PC frames.
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	var views := {"paired-view.png":root.get_texture(),"surface-view.png":world_viewport.get_texture(),"original-frame.png":picture.texture}
	if trace_mode: views["tandem-frame.png"]=tandem_viewport.get_texture()
	for name: String in views:
		var view: Texture2D = views[name]
		var image := view.get_image() if view!=null else null
		if image==null or image.is_empty() or image.save_png(output.path_join(name))!=OK:
			bridge.failure="Could not capture "+name
			_close()
			return
	var receipt := JSON.stringify({"state": previous, "program": previous_program, "samples": samples, "presentation": previous_presentation,
		"graphics_mode":tandem_frame.graphics_mode if trace_mode else "reference",
		"hud_style":play_display.hud_style if play_mode and play_display else "restored","fast_forward":fast_forward,
		"display": play_display.description() if play_mode else {"mode":"comparison"},
		"ui_composited": tandem_frame.world_enabled if trace_mode else false,
		"audio": {"delivered": pc_audio.delivered, "suppressed": pc_audio.suppressed, "receipts": pc_audio.receipts, "loop_transitions": pc_audio.loop_transitions,
			"music_context":pc_audio.music_context,"music_track":pc_audio.music_track,"music_playing":pc_audio.music.playing,
			"independent_score":pc_audio.music_bank.independent,"music_failure":pc_audio.music_bank.failure} if pc_audio else null,
		"gunner_materials": tandem_frame.gunner_art_enabled if trace_mode else false,
		"driver_assembly": tandem_frame.driver_assembly_enabled if trace_mode else false,
		"pc_only": pc_only,
		"genesis_colours": genesis_colours_requested and not genesis_style.palette.is_empty(),
		"world_bearing_text": tandem_frame.typography.runs.filter(func(r):return r.get("transparent_world",false)).map(func(r):return r.text) if trace_mode else [],
		"presentation_runtime":runtime_presentation_status(),
		"high_resolution_text_runs": tandem_frame.typography.runs.size() if trace_mode else 0,
		"terrain_detail": draw_view.terrain_active if trace_mode else false,
		"terrain_polygons": draw_view.terrain_polygon_count if trace_mode else 0,
		"hill_polygons": draw_view.hill_polygon_count if trace_mode else 0,
		"vehicle_polygons": draw_view.vehicle_polygon_count if trace_mode else 0,
		"modern": {"available":tandem_frame.modern_available,"enabled":draw_view.modern_enabled,"status":draw_view.modern_status,"polygons":draw_view.modern_polygon_count,"triangles":draw_view.modern_triangle_count,"tree_patches":draw_view.modern_tree_count,"source_fallback_faces":draw_view.modern_fallback_polygon_count,"round_forms":draw_view.source_round_count,"prewarmed":draw_view.modern_prewarmed,"frame_status":draw_view.modern_frame_status,"asset_io_count":draw_view.modern_assets.disk_io_count,"max_anchor_error":draw_view.modern_assets.max_anchor_error} if trace_mode else {},
		"effect_art": draw_view.effect_art_ids if trace_mode else [],
		"cockpit_materials": tandem_frame.cockpit_art_ids if trace_mode else [],
		"genesis_art": tandem_frame.genesis_art_enabled if trace_mode else false,
		"instrument_art": tandem_frame.instrument_art.active.map(func(item): return item.name) if trace_mode else [],
		"orientation_art": tandem_frame.instrument_art.orientation.packet if trace_mode else {},
		"reticle_art": tandem_frame.reticle_art.packet if trace_mode else {},
		"instrument_gauges": tandem_frame.instrument_art.gauges.map(func(item): return item.name) if trace_mode else [],
		"portrait_art": {"id":tandem_frame.portrait_art.active.id,"name":tandem_frame.portrait_art.active.name} if trace_mode and not tandem_frame.portrait_art.active.is_empty() else null,
		"frontend_art": tandem_frame.frontend_art.active if trace_mode else {},
		"frontend_text": tandem_frame.frontend_art.typography.runs.map(func(r):return r.text) if trace_mode else [],
		"menu_text": tandem_frame.frontend_art.flow_typography.runs.map(func(r):return r.text) if trace_mode else [],
		"scope": ("scanout-paired original wireframe diagnostic" if wire_mode else "scanout-paired Godot surfaces and effects; optional proven-pixel cockpit materials with original instruments/HUD; exact raster edges and unsupported commands remain open") if trace_mode else "original camera and static face selection; dynamic rendering, solid occlusion and materials unresolved"}, "  ")
	if not _write_capture_receipt(output,receipt):
		bridge.failure="Could not write capture.json"
		_close()
		return
	print("PC_BRIDGE_VIEW_CAPTURED " + output)
	_close()

static func _write_capture_receipt(directory: String, receipt: String) -> bool:
	var file := FileAccess.open(directory.path_join("capture.json"), FileAccess.WRITE)
	if file==null: return false
	var saved := file.store_string(receipt)
	file.flush()
	var complete := saved and file.get_error()==OK and file.get_length()==receipt.to_utf8_buffer().size()
	file.close()
	return complete

func _drain_audio() -> void:
	if frontdoor and not await frontdoor.drain_for_shutdown(): bridge.failure="Cover menu audio did not drain"
	if pc_audio and not await pc_audio.drain_for_shutdown(): bridge.failure = "Original-event audio did not drain"
	audio_drained = true

func _close() -> void:
	if closing: return
	if not startup_ready:
		closing=true
		quit(0 if bridge.failure.is_empty() else 1)
		return
	if pc_audio or frontdoor:
		audio_drained = false
		_drain_audio.call_deferred()
	if not closing and not bridge.failure.is_empty(): printerr("PC_VIEW_FAILED: " + bridge.failure)
	# A failed (possibly hung) host gets a short grace; a healthy one time to flush.
	close_deadline = Time.get_ticks_msec() + (5000 if not bridge.failure.is_empty() else 30000)
	closing = true
	# A save the player chose (queued or already in flight) completes before
	# the host quits. A queued load is dropped.
	close_after_save = (pending_state_command.get("op")=="save_state" or (state_control_pending and state_control_op=="save_state")) and bridge.failure.is_empty()
	if close_after_save:
		close_deadline = Time.get_ticks_msec() + (300000 if OS.has_feature("web") else 120000)
	else:
		pending_state_command.clear()
		bridge.close()

func _close_expired() -> bool:
	return close_deadline>0 and Time.get_ticks_msec()>=close_deadline
