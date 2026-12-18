extends "res://tests/test_pc_frontdoor_live.gd"
## Use the production viewer, isolated output and real button dispatch.
const FieldPanel = preload("res://scripts/pc_tactical_panel.gd")

func run_test() -> void:
	audio_menu.config_path=output.path_join("audio.cfg")
	audio_menu.quality_config_path=output.path_join("graphics.cfg")
	var practice = frontdoor.main
	practice.range_save=output.path_join("range-save.bin")
	check(practice.ui.buttons.map(func(entry):return entry.node.text)==["SCENARIO","CAMPAIGN","PRACTICE RANGE","M1-INFO","SETTINGS","EXTRAS","QUIT"],"seven main actions")
	check(not practice._range_world_ready,"cold cover defers the range")
	root.size=Vector2i(640,480)
	await shot("00-compact")
	check_fit()
	root.size=Vector2i(1280,800)
	await shot("01-main")
	check_fit()
	# Cancel an original route while its first step is outstanding.
	_frontdoor_select("scenario")
	if not await wait_until(func():return bridge.pending,"guest route in flight"):_close();return
	_frontdoor_cancel()
	practice.start_range()
	check(practice.screen=="menu","pending reply holds practice entry")
	if not await wait_until(_may_enter_range,"cancelled route settles"):_close();return
	var id:int=bridge.next_id
	var frames:int=samples
	key(KEY_UP,true)
	await click(button_named("PRACTICE RANGE"))
	if practice.screen!="range":
		check(false,"pointer enters practice");_close();return
	check(practice.sim.speed==0 and practice.sim.elapsed_ticks>0,"held key quarantined while range ticks")
	key(KEY_UP,false)
	await settle()
	check(practice.held_on_entry.is_empty(),"release restores range controls")
	check(_frontdoor_blocked() and not play_display.visible,"exclusive practice viewport")
	check(not audio_menu.request_state("save_state",1),"practice cannot checkpoint guest")
	_frontdoor_select("campaign")
	check(not frontdoor.busy,"practice rejects original routes")
	if practice.reference_range:
		check(practice.range_player==null and practice.range_art.roster==null,"reference keeps standalone art")
	else:
		var roster=draw_view.tactical_vehicle_assets
		check(roster.ready and roster==practice.range_art.roster,"shared validated roster")
		check(FieldPanel.textures.size()==3 and practice.range_art.terrain!=null,"verified housing and ground")
		check(practice.range_player!=null,"shared cupola model")
		for i in 4:
			var actor:Node3D=practice.target_nodes[i]
			var shape:int=practice.RangeArt.SHAPES[i]
			check(actor.get_meta("tactical_shape",-1)==shape,"range actor %d"%shape)
			if not actor.has_meta("tactical_shape"):continue
			var foot:=INF
			for part:MeshInstance3D in actor.get_children():
				if part.has_meta("contact"):continue
				check(roster.gpu_groups[shape].values().any(func(g):return g.mesh==part.mesh),"same persistent mesh")
				var bounds:AABB=part.transform*part.mesh.get_aabb()
				foot=minf(foot,bounds.position.y)
			check(absf(foot)<0.001,"grounded %d"%shape)
		if pc_audio:
			check(practice.sound.engine!=pc_audio.engine and practice.sound.voice!=pc_audio.voice,"independent players")
			check(not pc_audio.music_allowed,"cover music disabled")
			for cue in pc_audio.recorded_effect_streams:
				if cue in practice.sound.EFFECT_CUES:
					check(practice.sound.get_stream(cue)==pc_audio.get_stream(cue),"shared recording "+cue)
			if pc_audio.world_audio.streams.has("field"):
				check(practice.sound.field_air.stream==pc_audio.world_audio.streams.field,"field air")
	for station in 4:
		key(KEY_F1+station,true)
		await settle()
		key(KEY_F1+station,false)
		check(practice.sim.station==station,"station %d"%station)
		await shot("02-station-%d"%station)
	await click(button_named("MENU [ESC]"))
	check(practice.paused,"HUD opens pause")
	var saved:Dictionary=practice.sim.snapshot()
	await click(button_named("SAVE RANGE STATE"))
	practice.sim.tick({"station":0})
	await click(button_named("RESTORE RANGE STATE"))
	check(FileAccess.file_exists(practice.range_save) and practice.sim.snapshot()==saved,"range save restores separately")
	await shot("03-pause")
	await click(button_named("RESUME"))
	audio_menu.open_menus["reference"]=true
	await settle()
	check(practice.paused and practice.commands.is_empty(),"reader suspends practice")
	audio_menu.open_menus.erase("reference")
	await click(button_named("RESUME"))
	practice._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(practice.paused and not practice.sound.engine.playing,"blur pauses and silences practice")
	await click(button_named("RESUME"))
	# A close art inspection changes only the isolated viewport's camera.
	practice.set_process(false)
	practice.set_physics_process(false)
	practice.ui.hide()
	var eye:Camera3D=practice.camera
	eye.fov=45
	for i in 4:
		var centre:Vector3=practice.target_nodes[i].position+Vector3.UP*1.25
		eye.position=centre+Vector3(6,2,6)
		eye.look_at(centre)
		await shot("04-model-%d"%i)
	practice._burst(Vector2(eye.position.x-5,eye.position.z-5),true)
	if not practice.reference_range and draw_view.effect_art:
		check(practice.effects.back().has("plume"),"shared plume")
	await shot("05-effect")
	practice.ui.show()
	practice.set_process(true)
	practice.set_physics_process(true)
	practice.sim.status="won"
	practice.ui.rebuild_buttons()
	await settle()
	await click(button_named("RESTART RANGE"))
	check(practice.sim.status=="active" and practice.effects.is_empty(),"restart clears presentation")
	await click(button_named("MENU [ESC]"))
	await click(button_named("MAIN MENU"))
	check(practice.screen=="menu" and not practice.sound.engine.playing,"return to silent cover")
	check(bridge.next_id==id and samples==frames and pending_state_command.is_empty() and not bridge.pending,"guest completely frozen")
	var before:Dictionary=practice.sim.snapshot()
	for route in ["SCENARIO","CAMPAIGN"]:
		await click(button_named(route))
		if not await wait_until(func():return not _frontdoor_blocked(),route+" hands off"):_close();return
		check(source_has("MISSION:") if route=="SCENARIO" else source_has("BEGIN"),route+" original menu")
		await shot("06-"+route)
		check(practice.sim.snapshot()==before,"practice frozen during "+route)
		await pulse(KEY_ESCAPE)
		if not await wait_until(func():return _frontdoor_blocked(),route+" returns to cover"):_close();return
	test_done=true
	practice.request_quit()
