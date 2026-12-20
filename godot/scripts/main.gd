extends Node3D

signal game_selected(destination: String)
signal settings_selected
signal artwork_selected
signal mission_guide_selected
signal quit_selected
signal service_record_selected
var service_record_available := false
var large_commands := false
var large_captions := false
const Keyboard = preload("res://scripts/pc_keyboard.gd")
const RangeCoach = preload("res://scripts/range_coach.gd")
var coach := RangeCoach.new()
var embedded := false
signal range_active_changed(active: bool)
signal motion_requested(reduced: bool)
var may_enter_range: Callable
var reference_range := "--range-reference" in OS.get_cmdline_user_args()
const RangeArt = preload("res://scripts/range_art.gd")
var range_art := RangeArt.new()
var range_player: Node3D
var held_on_entry: Dictionary = {}

const Simulation = preload("res://scripts/simulation.gd")
const Vehicle = preload("res://scripts/vehicle.gd")
const Landscape = preload("res://scripts/landscape.gd")
const CoverScene = preload("res://scripts/cover_scene.gd")
const Interface = preload("res://scripts/interface.gd")
const Sound = preload("res://scripts/audio.gd")

var sim = Simulation.new()
var vehicle: Node3D
var camera: Camera3D
var sound: Node
var ui: Control
var environment: Environment
var world_environment: WorldEnvironment
var cover_scene: Node3D
var landscape: Node3D
var range_farm: RangeArt.PastureActor
var _range_world_ready := false
var menu_mood := -1
var light: DirectionalLight3D
var fill_light: DirectionalLight3D
var target_nodes: Array[Node3D] = []
const Toss = preload("res://scripts/wreck_toss.gd")
var cottage:Node3D
var air=preload("res://scripts/field_layer.gd").new()
var range_tosses:Dictionary={}
var target_wrecks: Array[Node3D] = []
var effects: Array[Dictionary] = []
var commands: Dictionary = {}
var screen := "menu"
var paused := false:
	set(value):
		paused = value
		commands.clear()
		if not value: _quarantine_controls()
var show_help := false
var show_damage := false
var subtitles := true
var reduced_motion := false
var subtitle := ""
var subtitle_time := 0.0
var notice := ""
var notice_time := 0.0
var scan_angle := 0.0
var map_overview := false
var elapsed := 0.0
var flash := 0.0
var hit_count := 0
var shots := 0
var capture_mode := false
var thermal_material: StandardMaterial3D
# Burst particles share one unit sphere and three materials; per-particle size is node scale.
var burst_mesh: SphereMesh
var burst_smoke: StandardMaterial3D
var burst_hit: StandardMaterial3D
var burst_dust: StandardMaterial3D
var shutting_down := false
var thermal_overlay_state := -1
var range_save := "user://range-save.bin"

func _ready() -> void:
	if not embedded:
		get_tree().auto_accept_quit = false
		air.bounce.quality=2
	_setup_world()
	sound = Sound.new()
	add_child(sound)
	var canvas := CanvasLayer.new()
	add_child(canvas)
	ui = Interface.new()
	ui.main = self
	canvas.add_child(ui)
	ui.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	ui.rebuild_buttons()
	_update_targets()
	var args := OS.get_cmdline_user_args()
	if "--capture" in args:
		capture_mode = true
		_capture_sequence.call_deferred()
	if "--smoke-test" in args:
		_smoke_test.call_deferred()

var _impact_ready:=false
var _impact_plume:Sprite3D

# Compile on the actual range target, including fog, MSAA and local light.
# A separate viewport misses these variants. These draws never swap the window.
func _warm_impact_materials() -> void:
	_impact_ready=true
	if reference_range or DisplayServer.get_name()=="headless":return
	const Field=preload("res://scripts/wreck_field.gd")
	for wreck in target_wrecks:
		if wreck:Field.score(Field.profile(wreck.get_meta("tactical_shape")))
	Field.score(Field.CRACKLE)
	var point:=camera.position-camera.basis.z*20.0
	point.y=0.0
	if _impact_plume:
		_impact_plume.position=point+Vector3.UP*1.65
		_impact_plume.show()
		_impact_plume.force_update_transform()
	var preview:=preload("res://scripts/field_layer.gd").new()
	add_child(preview)
	preview.show()
	preview.eye=camera.position
	preview.right=camera.basis.x
	preview.forward=-camera.basis.z
	preview.burst(point)
	preview.advance(0.05)
	preview.veil.hide()
	# Exercise both sides of the local light boundary. The flash lights
	# terrain at the first target, then the nearby fragment geometry.
	if not target_nodes.is_empty():
		preview.lamp.position=target_nodes[0].position+Vector3.UP*2.0
	if range_art.roster and range_art.roster.gpu_groups.has(115):
		var toss:=Toss.new()
		preview.add_child(toss)
		toss.transform=Transform3D(Toss.AXIS*(3.5/80.0),point+Vector3.UP)
		# Fragments remain hidden during the first 55 ms.
		if toss.build(range_art.roster,116,1,1.0,0):toss.advance(0.12)
	var sheet:=MeshInstance3D.new()
	sheet.mesh=QuadMesh.new()
	sheet.position=point+Vector3.UP
	var coat:=ShaderMaterial.new()
	coat.shader=preload("res://scripts/range_breakup.gdshader")
	sheet.material_override=coat
	preview.add_child(sheet)
	# The camera just left the cover and the temporary nodes were added
	# this tick. Flush their poses before the renderer performs culling.
	camera.force_update_transform()
	for part:Node3D in preview.find_children("*","Node3D",true,false):
		part.force_update_transform()
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	preview.lamp.position=point+Vector3.UP*2.0
	preview.lamp.force_update_transform()
	RenderingServer.force_draw(false)
	RenderingServer.force_sync()
	preview.free()
	if _impact_plume:
		_impact_plume.free()
		_impact_plume=null
	RenderingServer.force_draw(false)

func _notification(what: int) -> void:
	# Quitting on the cover leaves the field layer outside the deferred range tree.
	if what == NOTIFICATION_PREDELETE and is_instance_valid(air) and air.get_parent() == null:
		air.free()
	if not embedded and what == NOTIFICATION_WM_CLOSE_REQUEST:
		request_quit()
	# Leaving the window pauses a running exercise, as Escape does.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and screen == "range" and not paused and sim.status == "active" and not capture_mode:
		paused = true
		commands.clear()
		sound.stop_all()
		ui.rebuild_buttons()

func request_quit() -> void:
	if embedded:
		quit_selected.emit()
		return
	if shutting_down:
		return
	shutting_down = true
	paused = true
	set_process(false)
	set_physics_process(false)
	set_process_unhandled_key_input(false)
	var drained: bool = await sound.drain_for_shutdown()
	get_tree().quit.call_deferred(0 if drained else 1)

# Title screen uses the cover set; play views keep the range daylight.
func _apply_mood(menu: bool) -> void:
	if int(menu) == menu_mood:
		return
	menu_mood = int(menu)
	world_environment.environment = cover_scene.environment if menu else environment
	cover_scene.set_active(menu)
	if landscape:
		landscape.visible = not menu
	light.visible = not menu
	fill_light.visible = not menu
	vehicle.crew.visible = menu
	_update_targets()

func _setup_world() -> void:
	environment = Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky := Sky.new()
	var material := ProceduralSkyMaterial.new()
	# Late-afternoon light: a cool zenith over a warm, hazy horizon.
	material.sky_top_color = Color("35546e")
	material.sky_horizon_color = Color("cfc29a")
	material.ground_bottom_color = Color("464e34")
	material.ground_horizon_color = Color("bfb187")
	material.sky_curve = 0.09
	material.sun_angle_max = 4.5
	material.sun_curve = 0.12
	sky.sky_material = material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = Color("b7bfae")
	environment.ambient_light_energy = 0.62
	environment.tonemap_mode = Environment.TONE_MAPPER_ACES
	environment.tonemap_exposure = 1.0
	environment.glow_enabled = true
	environment.glow_intensity = 0.3
	environment.glow_bloom = 0.02
	environment.glow_hdr_threshold = 1.3
	environment.adjustment_enabled = true
	environment.adjustment_saturation = 1.1
	environment.adjustment_contrast = 1.06
	environment.fog_enabled = true
	environment.fog_light_color = Color("cdbd92")
	environment.fog_density = 0.00016
	environment.fog_sky_affect = 0.32
	environment.fog_sun_scatter = 0.3
	environment.fog_aerial_perspective = 0.35
	world_environment = WorldEnvironment.new()
	world_environment.environment = environment
	add_child(world_environment)
	light = DirectionalLight3D.new()
	# A lower, warmer sun rakes across the hull and throws long shadows through the grass.
	light.rotation_degrees = Vector3(-17,-95,0)
	light.light_color = Color("ffd9a3")
	light.light_energy = 1.2
	# A faint cool sky fill from the opposite side lifts shadowed armour out of pure black.
	fill_light = DirectionalLight3D.new()
	fill_light.rotation_degrees = Vector3(-32,95,0)
	fill_light.light_color = Color("a9bed0")
	fill_light.light_energy = 0.28
	fill_light.light_specular = 0.2
	add_child(fill_light)
	light.shadow_enabled = true
	light.directional_shadow_max_distance = 220
	add_child(light)
	cover_scene = CoverScene.new()
	add_child(cover_scene)
	vehicle = Vehicle.new()
	vehicle.cover_detail = true
	add_child(vehicle)
	camera = Camera3D.new()
	camera.far = 2800
	camera.near = 0.08
	add_child(camera)
	camera.make_current()
	thermal_material = StandardMaterial3D.new()
	thermal_material.albedo_color = Color("d7ffba")
	thermal_material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	burst_mesh = SphereMesh.new()
	burst_mesh.radius = 1.0
	burst_mesh.height = 2.0
	burst_mesh.radial_segments = 8
	burst_mesh.rings = 4
	burst_smoke = StandardMaterial3D.new()
	burst_smoke.albedo_color = Color("b8bcac")
	burst_smoke.roughness = 0.94
	burst_smoke.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	burst_hit = StandardMaterial3D.new()
	burst_hit.albedo_color = Color("e8a454")
	burst_hit.roughness = 0.85
	burst_hit.emission_enabled = true
	burst_hit.emission = Color("ff8c32")
	burst_hit.emission_energy_multiplier = 1.3
	burst_hit.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	burst_dust = StandardMaterial3D.new()
	burst_dust.albedo_color = Color("6e6b5c")
	burst_dust.roughness = 0.96
	burst_dust.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA

func _ensure_range_world() -> void:
	if _range_world_ready:
		return
	_range_world_ready = true
	if not embedded and not reference_range:
		range_art.load_standalone()
	# Sprite3D builds its billboard on the deferred queue. Prepare it before
	# the first range draw, separately from the destruction shader sheets.
	if not reference_range and DisplayServer.get_name()!="headless":
		_impact_plume=range_art.plume(false,false)
		if _impact_plume:
			_impact_plume.hide()
			add_child(_impact_plume)
	if not reference_range:
		# Match the shared surface rig's summer sky, haze and raking key.
		var sky := environment.sky.sky_material as ProceduralSkyMaterial
		sky.sky_top_color = Color("7499cc")
		sky.sky_horizon_color = Color("c2cbc9")
		environment.fog_light_color = sky.sky_horizon_color
		light.rotation = Basis.looking_at(Vector3(0.58,-0.74,-0.34).normalized()).get_euler()
		light.light_color = Color("fff4dd")
		light.directional_shadow_max_distance = 300
	landscape = Landscape.new()
	landscape.terrain_atlas = range_art.terrain
	landscape.visible = screen == "range"
	add_child(landscape)
	landscape.add_child(air)
	air.sound=sound
	air.foliage=landscape.grass_material
	air.trees=landscape.canopy
	air.bounce.index_forest(air.trees)
	# Beyond the rear boundary, with the pasture facing the range. The
	# landscape owns visibility and no simulation actor is registered.
	if not reference_range:
		range_farm = range_art.model(157) as RangeArt.PastureActor
		if range_farm:
			range_farm.position = Vector3(28.0,0.0,321.0)
			range_farm.rotation.y = -PI/2.0
			landscape.add_child(range_farm)
			cottage=range_art.model(147)
			if cottage:
				cottage.position=Vector3(41,0,332)
				cottage.scale=Vector3.ONE*1.55
				landscape.add_child(cottage)
				air.building(147,cottage.transform*cottage.get_child(0).transform,null)
	range_player = range_art.model(125)
	if range_player:
		range_player.hide()
		add_child(range_player)
	for target in sim.targets:
		var model: Node3D = range_art.model(RangeArt.SHAPES[target_nodes.size() % RangeArt.SHAPES.size()])
		if not model:
			model = Vehicle.new()
			model.scale = Vector3(0.88,0.88,0.88)
		add_child(model)
		model.position = Vector3(target.pos.x,0,target.pos.y)
		model.rotation.y = PI + 0.18
		target_nodes.append(model)
		var wreck: Node3D
		if model.has_meta("tactical_shape"):
			wreck = range_art.model(int(model.get_meta("tactical_shape")) + 1)
			if wreck:
				wreck.hide()
				add_child(wreck)
		target_wrecks.append(wreck)
	thermal_overlay_state = -1
	_update_targets()

func refresh_tactical_models() -> void:
	if reference_range or not range_art or not range_art.roster or not range_art.roster.ready: return
	if is_instance_valid(range_farm):
		range_farm.queue_free()
		range_farm = range_art.model(157) as RangeArt.PastureActor
		if range_farm:
			range_farm.position = Vector3(28.0, 0.0, 321.0)
			range_farm.rotation.y = -PI / 2.0
			landscape.add_child(range_farm)
	if is_instance_valid(cottage):
		cottage.queue_free()
		cottage = range_art.model(147)
		if cottage:
			cottage.position = Vector3(41, 0, 332)
			cottage.scale = Vector3.ONE * 1.55
			landscape.add_child(cottage)
	if is_instance_valid(range_player):
		var was_vis := range_player.visible
		var xf := range_player.transform
		range_player.queue_free()
		range_player = range_art.model(125)
		if range_player:
			range_player.transform = xf
			range_player.visible = was_vis
			add_child(range_player)
	for i in target_nodes.size():
		if i >= sim.targets.size(): break
		var old_n: Node3D = target_nodes[i]
		if not is_instance_valid(old_n) or not old_n.has_meta("tactical_shape"): continue
		var shape: int = int(old_n.get_meta("tactical_shape"))
		var xf := old_n.transform
		var vis := old_n.visible
		old_n.queue_free()
		var fresh: Node3D = range_art.model(shape)
		if fresh:
			fresh.transform = xf
			fresh.visible = vis
			add_child(fresh)
			target_nodes[i] = fresh
	thermal_overlay_state = -1
	_update_targets()

func _quarantine_controls() -> void:
	held_on_entry.clear()
	for key in [KEY_UP,KEY_DOWN,KEY_LEFT,KEY_RIGHT,KEY_KP_8,KEY_KP_2,KEY_KP_4,KEY_KP_6,KEY_M]:
		if Input.is_key_pressed(key): held_on_entry[key] = true

func _held(key: Key) -> bool:
	return not held_on_entry.has(key) and Input.is_key_pressed(key)

func _physics_process(_delta: float) -> void:
	if screen != "range" or paused or sim.status != "active":
		commands.clear()
		return
	for key in held_on_entry.keys():
		if not Input.is_key_pressed(key): held_on_entry.erase(key)
	var input := commands.duplicate()
	commands.clear()
	input.throttle = float(_held(KEY_UP) or _held(KEY_KP_8)) - float(_held(KEY_DOWN) or _held(KEY_KP_2))
	var steer := float(_held(KEY_LEFT) or _held(KEY_KP_4)) - float(_held(KEY_RIGHT) or _held(KEY_KP_6))
	input.steer = steer
	input.turret_axis = steer
	input.sight_axis = input.throttle
	# Space fire is edge-triggered in _unhandled_key_input; M is the one deliberately held action (COAX cadence gates it).
	if _held(KEY_M):
		input.machinegun = true
	if capture_mode:
		# Deterministic --capture runs drive the sim from _capture_sequence; ignore all live keyboard input.
		input = {}
	var was_locked: bool = sim.locked
	var events: Array = sim.tick(input)
	for event in events:
		_process_event(event)
	var feedback := coach.observe(sim,input,events,map_overview,scan_angle)
	if feedback != "": set_notice(feedback)
	if not was_locked and sim.locked:
		announce("GUNNER", "Target acquired. Check ON AIM before firing.", "target")
	_update_targets()
	if sim.status != "active":
		ui.rebuild_buttons()

func _process(delta: float) -> void:
	var range_paused := screen == "range" and paused
	var active_delta := 0.0 if range_paused else delta
	elapsed += active_delta
	if not range_paused:
		subtitle_time = maxf(0.0,subtitle_time-delta)
		flash = maxf(0.0,flash-delta*4.0)
	notice_time = maxf(0.0,notice_time-delta)
	vehicle.position = Vector3(sim.pos.x,0,sim.pos.y)
	vehicle.rotation = Vector3(0,sim.heading,0)
	vehicle.visible = screen != "range" or (sim.station == 2 and not range_player)
	if range_player:
		range_player.visible = screen == "range" and sim.station == 2
		range_player.transform = vehicle.transform
	vehicle.update_pose(sim.turret-sim.heading,active_delta,sim.elevation if screen == "range" else 0.0)
	_apply_mood(screen != "range")
	if screen != "range":
		# Presentation-only travel, independent of the frozen original guest.
		vehicle.visible = true
		cover_scene.advance(delta,not reduced_motion)
		cover_scene.pose(vehicle,camera,get_viewport().get_visible_rect().size)
	else:
		vehicle.update_cover_motion(0.0,0.0)
		camera.projection = Camera3D.PROJECTION_PERSPECTIVE
		camera.near = 0.08
		var bearing: float = view_bearing()
		var eye := 2.65
		if sim.station == 2:
			eye = 3.05
		elif sim.station == 3:
			eye = 1.48
		var base := Vector3(sim.pos.x,eye,sim.pos.y)
		if sim.station == 3:
			base += Vector3(-sin(sim.heading),0,-cos(sim.heading))*2.0
		camera.position = base
		camera.rotation = Vector3(sim.elevation if sim.station != 3 else 0.0,bearing,0)
		var zoom_factor: float = [1.0,3.0,10.0][sim.zoom_level] if sim.station == 0 else 1.0
		camera.fov = rad_to_deg(2.0*atan(tan(deg_to_rad(65.0)/2.0)/zoom_factor))
		if sim.station == 2:
			camera.fov = 75
	if not reduced_motion and screen == "range" and flash > 0:
		camera.rotation.x += sin(elapsed*70)*flash*0.008
	if not range_paused:
		_update_effects(delta)
		if screen == "range" and landscape and not reduced_motion:
			_field_step(delta)
			landscape.advance_grass(delta)
			if range_farm: range_farm.advance(delta)
		else:
			air.hide()
			if screen=="range":_range_bounce()
	if screen=="range" and not _impact_ready:_warm_impact_materials()
	sound.update_engine(sim.speed,screen == "range" and not paused and sim.status == "active")
	ui.queue_redraw()

# Camera and compass yaw. F7-F10 scan is a commander-only view offset; the gunner sight always follows the gun.
func view_bearing() -> float:
	return (sim.heading if sim.station == 3 else sim.turret) + (scan_angle if sim.station == 1 else 0.0)

func _unhandled_key_input(event: InputEvent) -> void:
	if embedded and not ui.visible: return
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if event.keycode == KEY_ESCAPE:
		var reader: Window = get_tree().root.get_node_or_null("PlayerReference") as Window if is_inside_tree() else null
		if reader != null and reader.visible:
			reader.close_reader()
			get_viewport().set_input_as_handled()
			return
		if screen in ["manual","record"]:
			set_screen("extras" if embedded else "menu")
			get_viewport().set_input_as_handled()
		elif screen == "extras":
			set_screen("menu")
			get_viewport().set_input_as_handled()
		elif screen == "range" and sim.status == "active":
			paused = not paused
			commands.clear()
			if paused:
				sound.stop_all()
			ui.rebuild_buttons()
			get_viewport().set_input_as_handled()
		return
	if screen != "range" or paused or sim.status != "active":
		return
	if event.meta_pressed or event.ctrl_pressed or event.alt_pressed:
		return
	if Keyboard.alternate_brake != 0 and event.keycode == Keyboard.alternate_brake:
		commands.stop = true
		get_viewport().set_input_as_handled()
		return
	match event.keycode:
		KEY_G: coach.guided = not coach.guided
		KEY_F1,KEY_F2,KEY_F3,KEY_F4:
			commands.station = int(event.keycode-KEY_F1)
			scan_angle = 0
			sound.play("switch")
		KEY_F5:
			sound.muted = not sound.muted
			sound.stop_all()
		KEY_F7,KEY_F8,KEY_F9,KEY_F10:
			if int(commands.get("station",sim.station)) == 1:
				scan_angle = [0.0,-PI/2,PI,PI/2][event.keycode-KEY_F7]
		KEY_1,KEY_2,KEY_3:
			commands.select_weapon = int(event.keycode-KEY_1)
		KEY_SPACE: commands.fire = true
		KEY_KP_5: commands.stop = true
		KEY_C: commands.toggle_control = true
		KEY_T: commands.toggle_thermal = true
		KEY_Z:
			if int(commands.get("station",sim.station)) == 1:
				map_overview = not map_overview
			else:
				commands.toggle_zoom = true
		KEY_A: commands.align_turret = true
		KEY_S: commands.smoke = true
		KEY_R: commands.radio = true
		KEY_D: show_damage = not show_damage
		# Keypad Enter is Enter, as the original-game bridge maps it.
		KEY_ENTER,KEY_KP_ENTER: commands.select_target = true
		KEY_L: commands.lock_target = true
		KEY_H: show_help = not show_help
		KEY_Q:
			# As Escape: the pause screen silences the range and drops queued actions.
			paused = true
			commands.clear()
			sound.stop_all()
			ui.rebuild_buttons()
		_:
			return
	get_viewport().set_input_as_handled()

func open_artwork() -> void:
	if embedded: artwork_selected.emit()
	else: get_tree().change_scene_to_file("res://scenes/art_review.tscn")

func open_mission_guide() -> void:
	if embedded: mission_guide_selected.emit()
	else: set_screen("record")

func start_range() -> void:
	if may_enter_range.is_valid() and not may_enter_range.call(): return
	range_active_changed.emit(true)
	_ensure_range_world()
	sim.reset()
	coach = RangeCoach.new()
	hit_count = 0
	shots = 0
	_reset_presentation()
	commands.clear()
	scan_angle = 0
	map_overview = false
	paused = false
	show_damage = false
	show_help = false
	screen = "range"
	clear_effects()
	_update_targets()
	ui.rebuild_buttons()
	announce("COMMANDER","Crew ready. Range is clear. Move out.","ready")

func set_screen(value: String) -> void:
	if screen == "range" and value != "range": range_active_changed.emit(false)
	screen = value
	paused = false
	commands.clear()
	_reset_presentation()
	clear_effects()
	ui.rebuild_buttons()

func _process_event(event: Dictionary) -> void:
	match event.type:
		"fire":
			shots += 1
			if event.weapon == 3:
				sound.play("machinegun")
			else:
				sound.play("cannon")
				announce("GUNNER","On the way!","on_the_way")
				vehicle.recoil = 0.32
				flash = 0.55
		"impact":
			var target_id := int(event.get("target",-1))
			# A destructive hit has a separate presentation at the wreck.
			if target_id < 0 or sim.targets[target_id].alive:
				_burst(event.position,target_id >= 0)
				if target_id<0 and not reduced_motion:
					air.contact(Vector3(event.position.x,0,event.position.y))
			sound.play("impact")
		"hit":
			if event.get("destroyed",false):
				_breakup(event.position,int(event.target))
			hit_count += 1
			set_notice(event.text)
		"reload":
			sound.play("reload")
			announce("LOADER","Up!","loaded")
		"smoke":
			sound.play("smoke")
			announce("GUNNER","Smoke out.","smoke")
			_burst(sim.pos + Vector2(-sin(sim.turret),-cos(sim.turret))*12,false,true)
		"voice":
			# The radio report carries the radio cue; there is no spoken take.
			sound.play(str(event.get("cue","radio")))
			announce("RADIO",event.text,"")
		"won":
			announce("COMMANDER","Cease fire. Range complete.","cease_fire")
		"lost":
			announce("COMMANDER",event.text,"")

func announce(role: String, text: String, cue: String) -> void:
	subtitle = "%s   /   %s" % [role,text]
	subtitle_time = 4.0
	if not cue.is_empty():
		sound.speak(cue)

## A new or restored exercise starts without the last one's notice, shot shake or sounds.
func _reset_presentation() -> void:
	notice = ""
	notice_time = 0.0
	subtitle = ""
	subtitle_time = 0.0
	flash = 0.0
	if vehicle: vehicle.recoil = 0.0
	if sound: sound.stop_all()

func set_notice(text: String) -> void:
	notice = text
	notice_time = 3.0

func _field_step(delta:float) -> void:
	air.visible=not reference_range and not (sim.thermal and sim.station<=1)
	air.eye=camera.position
	air.right=camera.basis.x
	air.forward=-camera.basis.z
	if range_farm:air.building(157,range_farm.transform*range_farm.get_child(0).transform,range_farm.coat)
	if range_player:_rolling(-1,range_player)
	for i in target_nodes.size():
		if target_nodes[i].visible:_rolling(i,target_nodes[i])
	air.advance(delta)
	_range_bounce()

func _range_bounce() -> void:
	if not air.bounce.quality:return
	air.bounce.clear()
	if reference_range or (sim.thermal and sim.station<=1):return
	air.eye=camera.position
	for actor in [range_player,range_farm,cottage]:_bounce_actor(actor)
	for i in target_nodes.size():
		_bounce_actor(target_nodes[i] if target_nodes[i].visible else target_wrecks[i])
	air.bounce.illuminate(air)

func _bounce_actor(actor:Node3D) -> void:
	if not actor or not actor.visible or not actor.has_meta("tactical_shape"):return
	var part:MeshInstance3D=actor.get_child(0)
	air.bounce.register(part,actor.transform*part.transform,air.eye)

func _rolling(key:int,actor:Node3D) -> void:
	if not actor.has_meta("tactical_shape"):return
	var part:MeshInstance3D=actor.get_child(0)
	air.drive(key,actor.get_meta("tactical_shape"),actor.position,-actor.basis.z,part.material_override,part.basis.x.length())

func _update_targets() -> void:
	for i in range(target_nodes.size()):
		var node := target_nodes[i]
		node.position = Vector3(sim.targets[i].pos.x,0,sim.targets[i].pos.y)
		node.visible = screen == "range" and sim.targets[i].alive
		var wreck := target_wrecks[i]
		if wreck:
			if sim.targets[i].alive and range_tosses.has(i):_clear_toss(i)
			wreck.transform = node.transform
			wreck.visible = screen == "range" and not sim.targets[i].alive
	# Overlays are only re-applied on change; re-setting ~800 instances every tick costs RenderingServer updates.
	var thermal_on: bool = sim.thermal and screen == "range" and sim.station <= 1
	if int(thermal_on) != thermal_overlay_state:
		thermal_overlay_state = int(thermal_on)
		for node in target_nodes:
			_apply_thermal(node,thermal_on)

func _apply_thermal(node: Node, enabled: bool) -> void:
	if node is GeometryInstance3D and not node.has_meta("contact"):
		node.material_overlay = thermal_material if enabled else null
	for child in node.get_children():
		_apply_thermal(child,enabled)

func show_hind_breakup(at: Vector3, heading: float) -> void:
	if not range_art.roster or range_art.roster.hind_shell.is_empty():return
	var fall:=preload("res://scripts/hind_breakup.gd").new()
	var unit:=RangeArt.AIRCRAFT_UNIT
	fall.transform=Transform3D(Basis(Vector3.RIGHT,Vector3.FORWARD,Vector3.UP)*unit,at)
	fall.sound=sound
	fall.atmosphere=air
	fall.assemble(range_art.roster,(at.y-Landscape.height_at(at.x,at.z))/unit,Basis(Vector3.BACK,heading))
	if reduced_motion:fall.advance(7.0)
	add_child(fall)
	effects.append({"node":fall,"age":0.0,"aircraft":true})

func _clear_toss(index:int) -> void:
	var toss:Node3D=range_tosses[index]
	toss.get_parent().material_override.set_shader_parameter("open_wreck",false)
	toss.queue_free()
	range_tosses.erase(index)

func _breakup(at: Vector2, index: int) -> void:
	var wreck:=target_wrecks[index] if index>=0 and index<target_wrecks.size() else null
	if wreck and not reduced_motion and not range_tosses.has(index):
		var shape:=int(wreck.get_meta("tactical_shape"))
		var variant:=Toss.choose(shape,index,sim.elapsed_ticks)
		var toss:=Toss.new()
		if toss.build(range_art.roster,shape,variant,1.0 if sim.elapsed_ticks%2 else -1.0,sim.elapsed_ticks):
			var part:MeshInstance3D=wreck.get_child(0)
			part.material_override.set_shader_parameter("open_wreck",variant!=0)
			part.add_child(toss)
			air.burst(wreck.position)
			toss.field.soil(air.surface(wreck.position))
			toss.field.start_audio(sound)
			range_tosses[index]=toss
		else:toss.free()
	var quad := QuadMesh.new()
	quad.size = Vector2(16,16)
	var coat := ShaderMaterial.new()
	coat.shader = preload("res://scripts/range_breakup.gdshader")
	# The ignition sheet covers transparent ground marks as well as the hull.
	coat.render_priority=3
	coat.set_shader_parameter("variation",fposmod((index+1)*0.618034,1.0))
	coat.set_shader_parameter("quiet",reduced_motion)
	var burst := MeshInstance3D.new()
	burst.mesh = quad
	burst.material_override = coat
	burst.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	burst.position = Vector3(wreck.position.x,1.0,wreck.position.z) if wreck else Vector3(at.x,1.0,at.y)
	burst.extra_cull_margin = 8.0
	add_child(burst)
	effects.append({"node":burst,"age":0.0,"duration":300.0,"breakup":coat})

func _burst(at: Vector2, hit: bool, smoke := false) -> void:
	var root := Node3D.new()
	add_child(root)
	root.position = Vector3(at.x,0.8,at.y)
	var plume: Sprite3D = range_art.plume(hit,smoke)
	if plume:
		root.add_child(plume)
		effects.append({"node":root,"age":0.0,"duration":8.0 if smoke else 2.2,"smoke":smoke,"plume":plume})
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = 88 + effects.size()
	var primary_mat: StandardMaterial3D = (burst_smoke if smoke else burst_dust).duplicate()
	var hot_mat: StandardMaterial3D = burst_hit.duplicate() if (hit and not smoke) else null
	var materials: Array[StandardMaterial3D] = [primary_mat]
	if hot_mat != null:
		materials.append(hot_mat)
	for i in range(10):
		var p := MeshInstance3D.new()
		p.mesh = burst_mesh
		p.scale = Vector3.ONE*(0.3+rng.randf()*0.5)
		p.material_override = hot_mat if (hot_mat != null and i < 4) else primary_mat
		p.position = Vector3(rng.randf_range(-1.2,1.2),rng.randf_range(0,1.5),rng.randf_range(-1.2,1.2))
		root.add_child(p)
	effects.append({"node":root,"age":0.0,"duration":8.0 if smoke else 2.2,"smoke":smoke,"materials":materials,"hot":hot_mat})

func _update_effects(delta: float) -> void:
	for toss in range_tosses.values():toss.advance(delta)
	for i in range(effects.size()-1,-1,-1):
		var fx: Dictionary = effects[i]
		fx.age += delta
		if fx.has("aircraft"):
			if not fx.node.advance(delta):
				fx.node.queue_free()
				effects.remove_at(i)
			continue
		if fx.has("breakup"):
			if fx.age >= fx.duration:
				fx.node.queue_free()
				effects.remove_at(i)
			else:
				fx.breakup.set_shader_parameter("age",fx.age)
			continue
		var duration: float = maxf(float(fx.duration), 0.001)
		var t: float = clampf(float(fx.age) / duration, 0.0, 1.0)
		var ease_out: float = 1.0 - pow(1.0 - t, 2.2)
		var max_expand: float = 10.5 if fx.smoke else 4.2
		fx.node.scale = Vector3.ONE * (1.0 + ease_out * max_expand)
		fx.node.position.y += delta * (0.95 * (1.0 - t * 0.65))
		var alpha: float = 1.0 - smoothstep(0.55, 1.0, t)
		if fx.has("plume"): fx.plume.modulate.a = alpha
		for mat: StandardMaterial3D in fx.get("materials", []):
			var col: Color = mat.albedo_color
			col.a = alpha
			mat.albedo_color = col
		var hot_mat: StandardMaterial3D = fx.get("hot")
		if hot_mat != null:
			hot_mat.emission_energy_multiplier = maxf(0.0, 1.0 - t * 2.8) * 1.3
		if fx.age >= fx.duration:
			fx.node.queue_free()
			effects.remove_at(i)

func clear_effects() -> void:
	air.reset()
	for index in range_tosses.keys():_clear_toss(index)
	for fx in effects:
		fx.node.queue_free()
	effects.clear()

func save_range() -> void:
	# Write a temporary file and replace the save only after a verified write, so a failure keeps the previous save.
	var temp := range_save + ".tmp"
	var file := FileAccess.open(temp,FileAccess.WRITE)
	if file == null:
		set_notice("Save failed: cannot open user data directory.")
		return
	var ok: bool = file.store_var({"simulation":sim.snapshot(),"shots":shots,"hits":hit_count,"coach":coach.save()},false)
	file.flush()
	ok = ok and file.get_error() == OK
	file.close()
	if not ok or DirAccess.rename_absolute(ProjectSettings.globalize_path(temp),ProjectSettings.globalize_path(range_save)) != OK:
		DirAccess.remove_absolute(ProjectSettings.globalize_path(temp))
		set_notice("Save failed: could not write range state. Previous save kept.")
		return
	set_notice("Range state saved locally.")

func load_range() -> void:
	if not FileAccess.file_exists(range_save):
		set_notice("No saved range state.")
		return
	var file := FileAccess.open(range_save,FileAccess.READ)
	if file == null or file.get_length() > 1048576:
		set_notice("Save rejected: unreadable or oversized.")
		return
	var data: Variant = file.get_var(false)
	if not data is Dictionary or not data.has_all(["simulation","shots","hits"]) or not data.shots is int or not data.hits is int or data.shots < 0 or data.hits < 0 or data.hits > data.shots or not data.simulation is Dictionary or not sim.restore(data.simulation):
		set_notice("Save rejected. Current state preserved.")
		return
	shots = data.shots
	hit_count = data.hits
	coach = RangeCoach.new()
	coach.restore(data)
	_reset_presentation()
	ui.resume_reload(sim.reload_ticks,int(sim.rules.reload_ticks[sim.weapon if sim.weapon < 3 else 0]))
	commands.clear()
	clear_effects()
	scan_angle = 0
	show_damage = false
	show_help = false
	map_overview = false
	_quarantine_controls()
	if sim.status != "active":
		paused = false
	_update_targets()
	ui.rebuild_buttons()
	set_notice("Range state restored.")

## Capture output directory, or "" when refused. Godot runs from godot/ under --path, so relative paths mean the
## repo root, as in the launchers. Outputs inside res:// (imported, exportable) or the original sources are refused,
## as are an empty value and the bare repo root (captures would land loose beside the sources).
static func capture_directory(path: String, repo_root: String = "") -> String:
	if path.strip_edges().is_empty():
		return ""
	var project := ProjectSettings.globalize_path("res://").trim_suffix("/")
	if repo_root.is_empty():
		repo_root = project.get_base_dir()
	var resolved := ProjectSettings.globalize_path(path)
	if resolved.is_relative_path():
		resolved = repo_root.path_join(resolved)
	resolved = resolved.simplify_path()
	# Like tools/source_guard.inside_source, compare symlink-resolved paths too, so a link outside the repo that
	# points at GAME/, GENESIS/ or godot/ is still refused.
	var real := _real_path(resolved)
	if real.is_empty():
		return ""
	# APFS and NTFS are case-insensitive, so a miscased game/ is still GAME/.
	var candidates := [resolved.to_lower(), real.to_lower()]
	for candidate in candidates:
		for root in [repo_root.simplify_path(), _real_path(repo_root.simplify_path())]:
			if candidate == root.to_lower():
				return ""
		for blocked in [project, repo_root.path_join("GAME"), repo_root.path_join("GENESIS")]:
			var plain: String = blocked.simplify_path()
			for root in [plain, _real_path(plain)]:
				var folded: String = root.to_lower()
				if not folded.is_empty() and (candidate == folded or candidate.begins_with(folded + "/")):
					return ""
	return resolved

## The absolute path with every symlink component replaced by its target, component by component, as realpath
## does; missing components are kept as they are. "" for a dangling link or a link loop, whose target cannot be
## checked.
static func _real_path(path: String) -> String:
	var parts := Array(path.simplify_path().split("/"))
	var real: String = parts.pop_front() + "/"
	var hops := 0
	while not parts.is_empty():
		var name: String = parts.pop_front()
		if name.is_empty():
			continue
		var dir := DirAccess.open(real)
		if dir == null or not dir.is_link(name):
			real = real.path_join(name)
			continue
		hops += 1
		var target := dir.read_link(name)
		if hops > 40 or target.is_empty():
			return ""
		if target.is_relative_path():
			target = real.path_join(target)
		target = target.simplify_path()
		if not DirAccess.dir_exists_absolute(target) and not FileAccess.file_exists(target):
			return ""
		# Resolve the target's own components again before continuing with the rest of the path.
		parts = Array(target.split("/")).slice(1) + parts
		real = target.split("/")[0] + "/"
	return real.simplify_path()

func _capture_sequence() -> void:
	var args := OS.get_cmdline_user_args()
	var index := args.find("--capture")
	# A missing value or a following flag means the default; "--capture --smoke-test" must not create "--smoke-test/".
	# An empty value (an unset "$OUT") also means the default rather than the repo root.
	var requested := args[index+1] if index+1 < args.size() and not args[index+1].begins_with("--") and not args[index+1].strip_edges().is_empty() else "user://captures"
	var out := capture_directory(requested)
	if out.is_empty():
		printerr("--capture refuses output inside godot/ or the original sources: " + requested)
		get_tree().quit(2)
		return
	DirAccess.make_dir_recursive_absolute(out)
	await get_tree().process_frame
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("01-menu.png"))
	start_range()
	paused = false
	sim.tick({"select_target":true,"lock_target":true})
	for i in range(3):
		await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("02-gunner.png"))
	sim.station = 2
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("03-cupola.png"))
	sim.station = 0
	sim.thermal = true
	sim.zoom_level = 1
	_update_targets()
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("04-thermal.png"))
	set_screen("manual")
	await get_tree().process_frame
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(out.path_join("05-manual.png"))
	print("CAPTURE_COMPLETE ",out)
	request_quit()

func _smoke_fail(message: String) -> void:
	push_error("RUNTIME_SMOKE_FAIL: " + message)
	get_tree().quit(1)

# The smoke save lives in a per-process cache folder, never beside the player's real profile saves.
func _smoke_save_dir() -> String:
	return OS.get_cache_dir().path_join("abrams-range-smoke-%d" % OS.get_process_id())

# Every exit after the smoke save is redirected runs this, pass or fail.
func _smoke_cleanup_save(real_save: String) -> void:
	for path in [range_save + ".tmp", range_save]:
		if FileAccess.file_exists(path) or DirAccess.dir_exists_absolute(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	if DirAccess.dir_exists_absolute(_smoke_save_dir()):
		DirAccess.remove_absolute(_smoke_save_dir())
	range_save = real_save

func _smoke_effects_playing() -> bool:
	for player in sound.effects:
		if player.playing: return true
	return false

func _smoke_test() -> void:
	start_range()
	sound.muted = true
	paused = true
	var initial: Dictionary = sim.snapshot()
	for i in range(300):
		var events: Array = sim.tick({"throttle":0.5,"steer":0.1})
		for event in events:
			_process_event(event)
	if sim.pos == Vector2(initial.pos[0],initial.pos[1]):
		_smoke_fail("no movement")
		return
	var restored: bool = sim.restore(initial)
	if not restored:
		_smoke_fail("restore rejected")
		return
	for station in range(4):
		sim.tick({"station":station})
		_update_targets()
		await get_tree().process_frame
		if sim.station != station:
			_smoke_fail("station %d" % station)
			return
	sim.turret = 0.4
	scan_angle = PI
	for station in range(4):
		sim.station = station
		var expected: float = sim.heading if station == 3 else sim.turret + (PI if station == 1 else 0.0)
		if not is_equal_approx(view_bearing(),expected):
			_smoke_fail("scan offset at station %d" % station)
			return
	scan_angle = 0
	# Thermal belongs to the gunner optics; the loop above left the driver view.
	sim.station = 0
	sim.thermal = true
	_update_targets()
	var meshes: Array = target_nodes[0].find_children("*","GeometryInstance3D",true,false) if not target_nodes.is_empty() else []
	if meshes.is_empty():
		_smoke_fail("no target geometry")
		return
	var sample: GeometryInstance3D = meshes[0]
	if sample.material_overlay != thermal_material:
		_smoke_fail("thermal overlay not applied")
		return
	sim.thermal = false
	_update_targets()
	if sample.material_overlay != null:
		_smoke_fail("thermal overlay not cleared")
		return
	sim.restore(initial)
	sim.tick({"station":0,"select_target":true,"lock_target":true})
	for event in sim.tick({"fire":true}):
		_process_event(event)
	if shots != 1 or effects.size() != 1:
		_smoke_fail("fire: %d shots, %d effects" % [shots,effects.size()])
		return
	sim.restore(initial)
	paused = false
	subtitle = ""
	commands = {"select_target":true,"lock_target":true}
	_physics_process(0)
	if not sim.locked or not "Target acquired." in subtitle:
		_smoke_fail("lock announcement")
		return
	subtitle = ""
	commands = {"lock_target":true}
	_physics_process(0)
	if sim.locked or not subtitle.is_empty():
		_smoke_fail("unlock announced as acquisition")
		return
	# Space is a one-shot press: it queues fire once, and a repeat or a paused press queues nothing.
	var space := InputEventKey.new()
	space.keycode = KEY_SPACE
	space.pressed = true
	commands.clear()
	_unhandled_key_input(space)
	var fired: bool = commands.get("fire",false)
	commands.clear()
	space.echo = true
	_unhandled_key_input(space)
	space.echo = false
	paused = true
	_unhandled_key_input(space)
	if not fired or not commands.is_empty():
		_smoke_fail("space fire is not edge-triggered")
		return
	paused = false
	for code in [KEY_ENTER,KEY_KP_ENTER]:
		var enter := InputEventKey.new()
		enter.keycode = code
		enter.pressed = true
		commands.clear()
		_unhandled_key_input(enter)
		if not commands.get("select_target",false):
			_smoke_fail("Enter key %d does not select a target" % code)
			return
	commands.clear()
	paused = true
	# The radio report plays its radio cue as well as the caption.
	sound.muted = false
	var radio_events: Array = sim.tick({"radio":true})
	for event in radio_events:
		_process_event(event)
	sound.muted = true
	if not sound.effects.any(func(player): return player.get_meta("effect_cue","") == "radio") or not "RADIO" in subtitle:
		_smoke_fail("radio report has no radio cue")
		return
	var real_save := range_save
	if DirAccess.make_dir_recursive_absolute(_smoke_save_dir()) != OK:
		_smoke_fail("smoke save directory")
		return
	range_save = _smoke_save_dir().path_join("smoke-range-save.bin")
	save_range()
	var saved_shots := shots
	shots = 99
	load_range()
	if notice != "Range state restored.":
		_smoke_cleanup_save(real_save)
		_smoke_fail("save restore")
		return
	save_range()
	if shots != saved_shots or notice != "Range state saved locally." or FileAccess.file_exists(range_save + ".tmp"):
		_smoke_cleanup_save(real_save)
		_smoke_fail("save round trip")
		return
	DirAccess.make_dir_absolute(ProjectSettings.globalize_path(range_save + ".tmp"))
	save_range()
	var kept := FileAccess.file_exists(range_save) and notice.begins_with("Save failed")
	_smoke_cleanup_save(real_save)
	if DirAccess.dir_exists_absolute(_smoke_save_dir()):
		_smoke_fail("smoke save not cleaned up")
		return
	if not kept:
		_smoke_fail("failed save did not keep previous save")
		return
	# Q pauses as Escape does: silent, with queued actions dropped.
	start_range()
	sound.muted = false
	sound.play("cannon")
	commands.fire = true
	var pause_key := InputEventKey.new()
	pause_key.keycode = KEY_Q
	pause_key.pressed = true
	_unhandled_key_input(pause_key)
	if not paused or not commands.is_empty() or _smoke_effects_playing():
		_smoke_fail("Q pause keeps range sound or queued actions")
		return
	# Restart drops the last exercise's notice, shot shake and effect sounds.
	set_notice("ALPHA: neutralised")
	flash = 0.55
	vehicle.recoil = 0.32
	sound.play("impact")
	start_range()
	if not notice.is_empty() or flash != 0.0 or vehicle.recoil != 0.0 or _smoke_effects_playing():
		_smoke_fail("restart keeps the previous exercise's notice, shake or sound")
		return
	# Losing application focus pauses a running exercise.
	start_range()
	notification(NOTIFICATION_APPLICATION_FOCUS_OUT)
	if not paused:
		_smoke_fail("focus loss does not pause the range")
		return
	paused = false
	# A voice line already playing follows the mix to silence.
	sound.speak("on_the_way")
	var spoke: bool = sound.voice.playing
	sound.voice_volume = 0.0
	sound.refresh_effect_gains()
	if spoke and sound.voice.playing:
		_smoke_fail("voice line keeps playing at 0% voice")
		return
	sound.voice_volume = 1.0
	sound.refresh_effect_gains()
	sound.muted = true
	set_screen("manual")
	await get_tree().process_frame
	set_screen("record")
	await get_tree().process_frame
	set_screen("menu")
	await get_tree().process_frame
	print("RUNTIME_SMOKE_PASS: movement, four stations, scan view, thermal overlay, selection, lock cue, fire, effects, atomic save, screen navigation")
	request_quit()
