extends SceneTree
const Route=preload("res://scripts/pc_frontdoor_route.gd")
const Menu=preload("res://scripts/pc_play_menu.gd")
var checks:=0
var errors:Array[String]=[]
func check(ok:bool,label:String)->void:
	checks+=1
	if not ok:errors.append(label)
func run(source:Image,text:String,rect:Array,foreground:=1)->Dictionary:
	var hash:=HashingContext.new();hash.start(HashingContext.HASH_SHA256)
	hash.update(source.get_region(Rect2i(rect[0],rect[1],rect[2],rect[3])).get_data())
	return {"text":text,"rect":rect.map(func(value):return float(value)),"foreground":foreground,"pixel_sha256":hash.finish().hex_encode()}
func check_settings_slider()->void:
	# A drag applies gains live but writes the mix and rebuilds the menus once.
	var path:="user://frontdoor-slider-check-%d.cfg"%OS.get_process_id()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	var menu:=Menu.new();menu.config_path=path;menu.quality_config_path=""
	root.add_child(menu)
	var mixes:=[0]
	menu.mix_changed.connect(func():mixes[0]+=1)
	var cover:=preload("res://scripts/pc_frontdoor.gd").new()
	cover.menu=menu
	var title:=Label.new()
	var slider:HSlider=cover.audio_slider("master",title)
	# Range emits value_changed only inside the tree, as on the Settings page.
	root.add_child(slider)
	slider.drag_started.emit()
	slider.value=40;slider.value=30
	check(menu.settings.master==30 and mixes[0]==2 and title.text.ends_with(": 30%"),"dragging applies each gain live")
	check(not FileAccess.file_exists(path) and menu.popup.get_item_text(0)=="Master volume (100%)","dragging neither writes the mix nor rebuilds menus")
	slider.drag_ended.emit(true)
	var saved:=ConfigFile.new()
	check(saved.load(path)==OK and saved.get_value("audio","master")==30 and menu.popup.get_item_text(0)=="Master volume (30%)","release saves the final gain once and refreshes menus")
	slider.value=55
	saved=ConfigFile.new()
	check(saved.load(path)==OK and saved.get_value("audio","master")==55,"a click or key change without a drag saves at once")
	# A change made elsewhere (browser toolbar, Play menu) reaches the open page.
	var page:=Control.new();cover.settings_page=page
	var holder:=VBoxContainer.new()
	cover._choice(holder,"HUD style",Menu.HUD_STYLES,["Restored","Tactical"],func():return menu.hud_style,menu.choose_hud_style)
	var choice:OptionButton=holder.get_child(1)
	menu.black_wilson_available=true
	cover._choice(holder,"Colonel Wilson",Menu.WILSON_STYLES,["Classic","EGA Palette"],func():return menu.wilson_style,menu.choose_wilson_style)
	var wilson_choice:OptionButton=holder.get_child(3)
	menu.choose("master",70)
	menu.hud_style="restored"
	menu.wilson_style="ega"
	cover.sync_settings()
	check(slider.value==70 and title.text.ends_with(": 70%"),"open slider follows an outside mix change")
	check(choice.selected==Menu.HUD_STYLES.find("restored"),"open choice follows an outside setting change")
	check(wilson_choice.selected==Menu.WILSON_STYLES.find("ega"),"open Colonel Wilson choice follows an outside setting change")
	cover.settings_page=null;page.free();holder.free()
	var cancelled:=[0]
	cover.route_cancel_requested.connect(func():cancelled[0]+=1)
	var route_box:=Control.new();var cancel_btn:=Button.new();cancel_btn.visible=true
	cover.route_panel=route_box;cover.route_cancel=cancel_btn
	var esc:=InputEventKey.new();esc.keycode=KEY_ESCAPE;esc.pressed=true
	cover._unhandled_key_input(esc)
	check(cancelled[0]==1,"Escape cancels an active route loading screen")
	cover.route_panel=null;cover.route_cancel=null;route_box.free();cancel_btn.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(path))
	root.remove_child(slider)
	cover.free();title.free();slider.free()
	root.remove_child(menu);menu.free()

func check_practice_and_mission_guide()->void:
	var menu:=Menu.new();menu.config_path="";menu.quality_config_path=""
	root.add_child(menu)
	var cover:=preload("res://scripts/pc_frontdoor.gd").new()
	cover.menu=menu
	root.add_child(cover)
	cover.set_active(true)
	# Exercise the real Play viewport. The isolated model test supplies its own
	# pose and materials, which would miss a disconnected menu or a static preview.
	var scene=cover.main.cover_scene
	var hero=cover.main.vehicle
	cover.main.reduced_motion=true
	await process_frame
	await process_frame
	check(cover.main.embedded and not cover.main._range_world_ready and hero.cover_detail,
		"Play loads the detailed cover without the practice world")
	check(cover.main.world_environment.environment==scene.environment and hero.crew.visible and hero.crew_rig!=null,
		"Play opens on the lit, rigged crew")
	check(scene.motion_time==0.0,"reduced motion holds the opening pose")
	var paint=scene._finish.get("surface")
	if FileAccess.file_exists(scene.FINISH):
		check(scene._dressed==hero and scene._sky_material.get_shader_parameter("smoke_plate") is ImageTexture,
			"Play binds the painted sky and dresses the live vehicle")
		check(paint is ImageTexture and not hero._coats.is_empty() and hero._coats.all(
			func(m):return m.get_shader_parameter("varnish")==paint and m.get_shader_parameter("has_finish")),
			"Play enables the weathering atlas on every coat")
	if FileAccess.file_exists(hero.COVER_BLENDER_ASSET) and FileAccess.file_exists(hero.PORTRAITS):
		var portrait=hero._gloves.get_shader_parameter("field_plate") if hero._gloves else null
		check(portrait is ImageTexture and not hero._eyes.is_empty() and hero._eyes[0].get_shader_parameter("field_plate")==portrait,
			"live hands and faces share the portrait texture")
		check(not hero._uniforms.is_empty() and hero._uniforms.all(
			func(m):return m.get_shader_parameter("field_plate")==portrait and m.get_shader_parameter("has_plate")),
			"live uniforms retain their fabric detail")
	cover.main.reduced_motion=false
	# Extras exposes only Compare Artwork, Mission Guide and Main Menu in embedded Play.
	cover.main.set_screen("extras")
	check(cover.main.ui.buttons.map(func(entry):return entry.node.text)==["COMPARE ARTWORK","MISSION GUIDE","MAIN MENU"],"Extras omits Practice Range and Practice Controls")
	var guide_btn:Button=null
	for entry in cover.main.ui.buttons:
		if entry.node.text=="MISSION GUIDE":guide_btn=entry.node
	check(guide_btn!=null,"Extras exposes Mission Guide")
	if guide_btn!=null:
		guide_btn.pressed.emit()
		var reader:Window=root.get_node_or_null("PlayerReference") as Window
		check(reader!=null and reader.visible and reader.section=="Scenarios","Mission Guide opens Player Reference Scenarios")
		check(reader!=null and reader.content.get("missions",[]).size()==8,"Mission Guide loads all eight manual mission briefings")
		if reader!=null:reader.close_reader()
	# Settings audio panel keeps Core Mix clean at top level while preserving all channel sliders.
	cover.open_settings()
	var settings_sliders=cover.settings_page.find_children("*","HSlider",true,false)
	check(settings_sliders.size()==menu.audio_channels().size(),"Settings retains all audio channel sliders")
	var visible_sliders:=settings_sliders.filter(func(s):return s.is_visible_in_tree())
	check(visible_sliders.size()==5,"Settings initially shows only the five core audio sliders")
	var paused_at:float=scene.motion_time
	await process_frame
	check(scene.motion_time==paused_at,"Settings pauses cover motion")
	cover.close_settings()
	# The range screen (reachable only from the standalone calibration range)
	# keeps a clickable MENU [ESC] and clean pause buttons; exercised here
	# through the embedded scene's own range screen.
	# Finish the cover's initial layout before starting playback. Otherwise
	# the entire exercise, including the shutdown timer, can run in frame 0.
	var layout_frame:=Engine.get_process_frames()
	await process_frame
	await process_frame
	check(Engine.get_process_frames()>layout_frame and cover.is_inside_tree(),"embedded menu completes a frame before practice")
	check(cover.main.screen=="menu" and scene.motion_time>paused_at,"closing Settings resumes the animated menu")
	if paint!=null:
		check(scene._dressed==hero and scene._finish.get("surface")==paint,"closing Settings keeps the same textured model")
	cover.main.start_range()
	var voice:AudioStreamPlayer=cover.main.sound.voice
	var ready_playback:WeakRef=weakref(voice.get_stream_playback()) if voice.has_stream_playback() else null
	check(ready_playback!=null,"range starts the ready voice before returning to the menu")
	var menu_btn:Button=null
	for entry in cover.main.ui.buttons:
		if entry.node.text=="MENU [ESC]":menu_btn=entry.node
	check(menu_btn!=null and menu_btn.focus_mode==Control.FOCUS_NONE,"Practice Range has clickable non-focusing MENU button")
	if menu_btn!=null:menu_btn.pressed.emit()
	check(cover.main.paused,"clicking MENU button opens Practice Range pause menu")
	cover.main.ui.set_anchors_preset(Control.PRESET_TOP_LEFT)
	for extent in [Vector2(1280,960),Vector2(640,480),Vector2(1152,648)]:
		cover.main.ui.size=extent
		cover.main.ui._layout_buttons()
		for entry in cover.main.ui.buttons:
			var b:Button=entry.node
			var w:float=b.get_theme_font("font").get_string_size(b.text,HORIZONTAL_ALIGNMENT_LEFT,-1,b.get_theme_font_size("font_size")).x
			var pad:float=b.get_theme_stylebox("normal").get_minimum_size().x
			check(w+pad<=b.size.x+0.5,"pause button fits at %s: %s"%[str(extent),b.text])
	var main_btn:Button=null
	for entry in cover.main.ui.buttons:
		if entry.node.text=="MAIN MENU":main_btn=entry.node
	check(main_btn!=null,"Practice Range pause menu offers MAIN MENU")
	if main_btn!=null:main_btn.pressed.emit()
	check(cover.main.screen=="menu" and not cover.main.paused,"MAIN MENU returns directly to cover")
	# After full screen the rows give back the room their larger lettering took.
	for extent in [Vector2(3456,2234),Vector2(1280,960)]:
		cover.main.ui.size=extent
		for entry in cover.main.ui.buttons:
			check(entry.node.size.is_equal_approx(entry.rect.size*extent/Vector2(1600,900)),"title row has its own room at %s: %s"%[str(extent),entry.node.text])
	var reader_node:=root.get_node_or_null("PlayerReference")
	if reader_node!=null:root.remove_child(reader_node);reader_node.free()
	# The mixer can still hold the stopped voice. Drain while the cover has a tree, as Play does.
	check(await cover.drain_for_shutdown(),"embedded cover audio drains before teardown")
	check(ready_playback!=null and ready_playback.get_ref()==null,"mixer released the ready voice")
	root.remove_child(cover);cover.free()
	root.remove_child(menu);menu.free()

func check_artwork_viewer()->void:
	# The Web edition ships remasters without the original Genesis captures.
	var empty:="user://frontdoor-art-check-%d"%OS.get_process_id()
	DirAccess.make_dir_recursive_absolute(empty)
	var scene:=load("res://scenes/art_review.tscn")
	var web=scene.instantiate();web.embedded=true;web.art_root=ProjectSettings.globalize_path(empty)
	root.add_child(web)
	check(not web.can_compare and not web.controls[2].node.visible,"no originals: Extras hides the compare toggle")
	web._toggle()
	check(not web.original,"no originals: Tab cannot show missing captures")
	check(web.errors.values().all(func(text):return text=="This artwork is not included in this edition."),"players never see a developer file path")
	root.remove_child(web);web.free()
	var review=scene.instantiate();review.art_root=ProjectSettings.globalize_path(empty)
	root.add_child(review)
	check(review.can_compare and str(review.errors.values()[0]).begins_with("Local artwork missing:"),"standalone review tool keeps its diagnostic")
	var pgdn:=InputEventKey.new();pgdn.keycode=KEY_PAGEDOWN;pgdn.pressed=true
	review._unhandled_key_input(pgdn)
	check(review.page==1,"PageDown advances the artwork viewer")
	var end_key:=InputEventKey.new();end_key.keycode=KEY_END;end_key.pressed=true
	review._unhandled_key_input(end_key)
	check(review.page==review.ART.size()-1,"End jumps to the last artwork page")
	var home_key:=InputEventKey.new();home_key.keycode=KEY_HOME;home_key.pressed=true
	review._unhandled_key_input(home_key)
	check(review.page==0,"Home returns to the first artwork page")
	root.remove_child(review);review.free()
	DirAccess.remove_absolute(ProjectSettings.globalize_path(empty))
	var directory:=ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	if FileAccess.file_exists(directory.path_join("local-art/genesis/source/title-original.png")):
		var local=scene.instantiate();local.embedded=true
		root.add_child(local)
		check(local.can_compare and local.controls[2].node.visible,"originals present: Extras keeps the compare toggle")
		root.remove_child(local);local.free()

func _initialize()->void:
	var source:=Image.create(320,200,false,Image.FORMAT_RGB8)
	source.fill(Color.BLUE)
	var program:={"name":"START","psp":477,"load_segment":493}
	var packet:={"frontend_program":program,"text_runs":[]}
	for i in 4:packet.text_runs.append(run(source,Route.ROOT_LABELS[i],Route.ROOT_RECTS[i],4 if i==0 else 1))
	var route:=Route.new()
	check(route.classify(source,program,packet).selected==0,"verified root highlight")
	var malformed:=packet.duplicate(true)
	malformed.text_runs[0].pixel_sha256="bad"
	check(route.classify(source,program,malformed).selected==-1,"pixel mismatch rejected")
	malformed=packet.duplicate(true);malformed.text_runs[0].rect=[21,12,64,8]
	check(route.classify(source,program,malformed).selected==-1,"wrong root position rejected")
	malformed=packet.duplicate(true);malformed.text_runs[1].foreground=4
	check(route.classify(source,program,malformed).selected==-1,"two highlights rejected")
	malformed=packet.duplicate(true);malformed.frontend_program={"name":"START","psp":999}
	check(route.classify(source,program,malformed).selected==-1,"unpaired program rejected")
	var campaign:=packet.duplicate(true)
	campaign.text_runs.append(run(source,"BEGIN",[116,24,40,8],4))
	check(route.classify(source,program,campaign)=={"selected":-1,"submenu":"campaign"},"Campaign dropdown never counts as root")
	campaign.text_runs[-1].pixel_sha256="bad"
	check(route.classify(source,program,campaign).selected==-1,"invalid extra modal run prevents root recognition")
	var name:=packet.duplicate(true);name.text_runs.append(run(source,"NAME:",[84,24,40,8]))
	check(route.classify(source,program,name).selected==-1,"campaign name input never counts as root")
	route.phase="playing"
	route.observe(source,program,packet,100)
	route.observe(source,program,packet,189)
	check(not route.return_ready,"transitional root remains original")
	route.observe(source,program,packet,190)
	check(route.return_ready,"settled source root may return to cover")
	# A load restoring an earlier sequence on the same root restarts the dwell.
	route.observe(source,program,packet,40)
	check(not route.return_ready,"restored earlier sequence never counts backwards")
	route.observe(source,program,packet,129)
	check(not route.return_ready,"restored root still waits its full dwell")
	route.observe(source,program,packet,130)
	check(route.return_ready,"restored root returns after its own dwell")
	route.reset_observation()
	route.observe(source,program,packet,5000)
	check(not route.return_ready,"a timeline reset restarts the dwell at a later sequence")
	route.rest()
	check(route.begin("campaign"),"campaign selection begins")
	check(route.next_step()==[3,["right"]],"moves toward observed selection")
	check(route.next_step()==[30,[]],"releases arrow before re-observation")
	packet.text_runs[0].foreground=1;packet.text_runs[1].foreground=4
	route.observe(source,program,packet,220)
	check(route.next_step()==[3,["return"]],"opens only verified selected Campaign")
	check(route.next_step()==[60,[]],"releases Enter without selecting Begin")
	campaign=packet.duplicate(true);campaign.text_runs.append(run(source,"BEGIN",[116,24,40,8],4))
	route.observe(source,program,campaign,283)
	check(route.next_step().is_empty() and route.phase=="playing","hands original Campaign dropdown to player")
	# M1-Info: the original information dropdown, observed live.
	var info:=packet.duplicate(true)
	for i in 4:info.text_runs[i].foreground=4 if i==2 else 1
	for label in Route.INFO_RECTS:info.text_runs.append(run(source,label,Route.INFO_RECTS[label],4 if label=="CREW" else 1))
	check(route.classify(source,program,info)=={"selected":-1,"submenu":"info"},"M1-Info dropdown never counts as root")
	var moved:=info.duplicate(true);moved.text_runs[-1].rect=[185,48,64,8]
	check(route.classify(source,program,moved).submenu=="","displaced information label is not the M1-Info dropdown")
	var info_route:=Route.new()
	check(not info_route.begin("exit") and not info_route.begin("") ,"only listed original destinations can be routed")
	info_route.observe(source,program,packet,10)
	check(info_route.begin("info") and info_route.phase=="select","M1-Info selection begins from the observed root")
	check(info_route.next_step()==[3,["right"]],"moves right from Campaign toward M1-Info")
	info_route.next_step()
	var root_info:=packet.duplicate(true)
	for i in 4:root_info.text_runs[i].foreground=4 if i==2 else 1
	info_route.observe(source,program,root_info,60)
	check(info_route.next_step()==[3,["return"]],"opens only verified selected M1-Info")
	info_route.next_step()
	info_route.observe(source,program,info,130)
	check(info_route.next_step().is_empty() and info_route.phase=="playing","hands original information menu to player")
	var boot:=Route.new();boot.begin("scenario")
	var canonical:Array=JSON.parse_string(FileAccess.get_file_as_string("res://tests/fixtures/pc_boot_steps.json"))
	check(Route.BOOT_STEPS.size()==10,"runtime bootstrap has exactly the observed prefix")
	for i in 10:check(Route.BOOT_STEPS[i][0]==int(canonical[i][0]) and Route.BOOT_STEPS[i][1]==canonical[i][1],"runtime bootstrap matches observed fixture")
	while not boot.steps.is_empty():check(boot.next_step()[0]<=60,"bounded original-frame batch")
	boot.next_step()
	check(boot.phase=="fallback" and boot.steps.is_empty(),"boot mismatch stops keys without retry")
	var menu:=Menu.new()
	menu.config_path="";menu.quality_config_path="";menu.frontdoor_active=true
	var tab:=InputEventKey.new();tab.keycode=KEY_TAB;tab.pressed=true
	check(not menu.handle_shortcut(tab),"Tab belongs to cover keyboard focus")
	check(not menu.request_state("save_state",1) and not menu.busy,"cover blocks save mutations")
	check(not menu.request_state("load_state",0),"cover blocks hidden loads")
	check(not menu.choose_speed(8),"cover blocks hidden fast-forward")
	menu.free()
	# Scene-tree checks need _ready, which runs only after initialization.
	finish.call_deferred()

func finish()->void:
	check_settings_slider()
	await check_practice_and_mission_guide()
	check_artwork_viewer()
	print("PC_FRONTDOOR: %d checks, %d errors"%[checks,errors.size()])
	for error in errors:printerr("FAIL: "+error)
	quit(0 if errors.is_empty() else 1)
