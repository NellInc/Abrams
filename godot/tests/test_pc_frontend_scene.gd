extends SceneTree
## Live-observer fixture replay across all original selector choices and all six graphics modes.
const Draw = preload("res://scripts/pc_draw_pass.gd")
const Tandem = preload("res://scripts/pc_tandem_frame.gd")
const PcCamera = preload("res://scripts/pc_camera.gd")
var errors: Array[String]=[]
var checks:=0
var native:=false
var display: SubViewport
var world: SubViewport
var frame: TextureRect
var draw: Node3D
var camera: Camera3D
var output: String
var menu_views:=0
var started:=Time.get_ticks_msec()
var finished:=false
func _process(_delta: float)->bool:
	# quit() takes effect at the end of the frame; a run that already reported
	# its receipt must not then fail the deadline on a loaded machine.
	if not finished and Time.get_ticks_msec()-started>120000: printerr("FAIL: scene test deadline");quit(2)
	return false
func check(ok: bool, why: String)->void:
	checks+=1
	if not ok and errors.size()<20: errors.append(why)
func _initialize()->void: run.call_deferred()
func snap()->Image:
	await process_frame
	RenderingServer.force_draw(false);RenderingServer.force_sync()
	return display.get_texture().get_image()
# Only a verified START sample can use the fuller menu silhouette. In the
# ordinary pass even an identical packet retains the source-constrained model.
func check_crossing(rendered:Dictionary,crossing:Dictionary) -> void:
	var bridge=draw.menu_bridge
	var steel:=preload("res://scripts/pc_menu_bridge.gd")
	if bridge==null or not bridge.visible:return
	var surface:Array=bridge.mesh.surface_get_arrays(0)
	var v:PackedVector3Array=surface[Mesh.ARRAY_VERTEX]
	var uv:PackedVector2Array=surface[Mesh.ARRAY_TEX_UV]
	var pavement:={}
	var lowest:=INF
	for i in v.size():
		lowest=minf(lowest,v[i].z)
		if uv[i].x==steel.DECK:pavement[v[i]]=true
	var expected:={}
	for polygon in crossing.polygons:
		if polygon.camera_vertices.size()==4:
			for p in draw.modern_assets.models[46].faces[int(polygon.primitive)].source:
				expected[Vector3(p[0],p[1],p[2])]=true
	check(expected.size()==4 and pavement==expected,"one flush deck on all four source road corners")
	check(lowest>=-0.001,"no below-grade geometry drawn over the original approach")
	var assembly:Mesh=bridge.mesh
	var finish:ShaderMaterial=assembly.surface_get_material(0)
	var before:=rendered.duplicate(true)
	var terrain:RefCounted=draw.terrain_style
	if native:
		check(finish.get_shader_parameter("road_detail")==terrain.textures.road and finish.get_shader_parameter("site")==Vector2(-2048,2048),"paving follows the exact approach map")
	draw.terrain_style=null
	draw.apply_pass(rendered,true)
	check(bridge.visible and draw.camera_basis_ready and not draw.terrain_active and draw._foliage_mapping.is_empty(),"no terrain art still permits the camera basis")
	if native:
		var base:ShaderMaterial=draw.mesh_node.mesh.surface_get_material(0)
		var eye:=Draw.ModernAssets.vec(rendered.camera.world_position_raw)
		check(base.get_shader_parameter("world_origin")==Vector3(eye.x,-eye.y,eye.z),"same sign without terrain art")
		check(not finish.get_shader_parameter("paved") and finish.get_shader_parameter("road_detail")==null,"no stale asphalt")
	draw.terrain_style=terrain
	draw.apply_pass(rendered)
	check(not bridge.visible,"ordinary replay cannot enlarge a truss")
	check(draw._foliage_mapping.origin==Draw.ModernAssets.vec(rendered.camera.world_position_raw),"ordinary replay keeps its own coordinate convention")
	draw.apply_pass(rendered,true)
	check(bridge.visible and bridge.mesh==assembly,"paired preview reuses its assembly")
	var failed:=rendered.duplicate(true)
	failed.unsupported=["incomplete"]
	draw.apply_pass(failed,true)
	check(not bridge.visible,"incomplete scene clears the crossing")
	var empty:=rendered.duplicate(true)
	empty.objects=[crossing]
	empty.erase("background")
	draw.apply_pass(empty,true)
	check(not bridge.visible and draw.mesh_node.mesh==null,"no floating assembly without its underlying scene")
	var bad:=crossing.duplicate(true)
	bad.polygons[0].camera_vertices[0][0]+=64
	check(not bridge.present(draw.modern_assets,bad,1,draw.ownership.get_texture()),"inconsistent joints rejected")
	bad=crossing.duplicate(true);bad.matrix[0]=16385
	check(not bridge.present(draw.modern_assets,bad,1,draw.ownership.get_texture()),"invalid pose rejected")
	bad=crossing.duplicate(true);bad.draw_order.pop_back()
	check(not bridge.present(draw.modern_assets,bad,1,draw.ownership.get_texture()),"partial bridge rejected")
	draw.apply_pass(rendered,true)
	check(bridge.visible,"complete preview restored")
	check(rendered.recursive_equal(before,64),"presentation leaves all original coordinates untouched")

func check_approach(crossing:Dictionary,cam:Dictionary) -> void:
	# The road is a far-depth underpaint. Even a buried end cap can show
	# through it. Compare the actual near lane with the crossing hidden.
	var deck:Array=crossing.polygons.filter(func(p):return p.camera_vertices.size()==4)[0].camera_vertices.duplicate()
	deck.sort_custom(func(a,b):return a[1]<b[1])
	var x:=0.0;var y:=-INF
	for i in 2:
		var point:Vector2=Draw.SurfaceGeometry.project(deck[i],cam)
		x+=point.x*0.5;y=maxf(y,point.y)
	var strip:=Rect2i(roundi((x-cam.clip[0])*5.0)-80,ceili((y-cam.clip[1])*5.0)+3,160,14)
	check(Rect2i(Vector2i.ZERO,world.size).encloses(strip),"approach lane in frame")
	if not Rect2i(Vector2i.ZERO,world.size).encloses(strip):return
	var lane:=world.get_texture().get_image().get_region(strip)
	draw.menu_bridge.hide()
	await snap()
	var open_road:=world.get_texture().get_image().get_region(strip)
	check(open_road.get_data()==lane.get_data(),"no vertical face or gap across the approach")
	draw.menu_bridge.show()
	await snap()

func run()->void:
	var directory:=ProjectSettings.globalize_path("res://").trim_suffix("/").get_base_dir()
	var args:=OS.get_cmdline_user_args()
	native="--native" in args
	if not "--fixture" in args:
		printerr("Supply --fixture from tools.capture_pc_menu_text --mode trace");quit(2);return
	if native and DisplayServer.get_name()=="headless":
		printerr("Native image checks require a renderer");quit(2);return
	var fixture:String=args[args.find("--fixture")+1]
	output=args[args.find("--output")+1] if "--output" in args else directory.path_join("artifacts/pc-frontend-scene-native")
	if native:check(DirAccess.make_dir_recursive_absolute(output)==OK,"output")
	var data: Dictionary=JSON.parse_string(FileAccess.get_file_as_string(fixture))
	display=SubViewport.new();display.size=Vector2i(1280,960);display.render_target_update_mode=SubViewport.UPDATE_ALWAYS;root.add_child(display)
	world=SubViewport.new();world.own_world_3d=true;world.render_target_update_mode=SubViewport.UPDATE_ALWAYS;display.add_child(world)
	camera=Camera3D.new();world.add_child(camera);camera.make_current()
	draw=Draw.new();world.add_child(draw);draw.solid_enabled=true
	check(draw.load_modern_assets(directory),"Modern assets")
	var terrain=preload("res://scripts/pc_terrain_style.gd").new()
	check(terrain.load_assets(directory.path_join("local-art/pc-terrain-remastered/detail-v1")),"terrain")
	check(terrain.load_hills(directory),"hills");draw.terrain_style=terrain
	frame=Tandem.new();frame.size=display.size;display.add_child(frame)
	frame.modern_available=true
	check(frame.load_genesis_art(directory),"frontend art")
	check(frame.load_graphics_sources(directory),"native graphics")
	var count:=0
	var missions:=0
	var crossing_checked:=false
	var approach_checked:=false
	var anim_checked:=false
	var records:Array=[]
	for entry: Dictionary in data.samples:
		if entry.label.ends_with("-press"):continue
		var source:=Image.load_from_file(fixture.get_base_dir().path_join(entry.image))
		var presentation:Dictionary=entry.presentation
		var program:Dictionary=entry.program if entry.program is Dictionary else {}
		var drawing=presentation.get("draw_pass")
		if not drawing is Dictionary:
			frame.set_frame(source,presentation,null,program);frame.present_frontend(program)
			check(not frame.world_enabled,"no stale scene: "+entry.label)
			check(not bool(frame.frontend_art.material.get_shader_parameter("scene_enabled")),"no stale cutout: "+entry.label)
			continue
		count+=1
		if drawing.get("frontend_view")=="menu":menu_views+=1
		if entry.label.begins_with("mission-") and entry.label!="mission-select":missions+=1
		check(program.get("name")=="START" and drawing.get("frontend_scene")=="START/ANIM","original START provenance")
		check(entry.state==null,"no counterfeit SIM state")
		var cam:Dictionary=drawing.camera.duplicate(true)
		cam.matrix_q14_columns=[16384,0,0,0,16384,0,0,0,16384];cam.world_position_raw=[0,0,0]
		world.size=PcCamera.apply(camera,cam,Vector3.ZERO)*5
		var rendered:Dictionary=drawing.duplicate(true);rendered.palette_rgb=presentation.palette_rgb
		var bridges:Array=rendered.objects.filter(func(o):return o.get("shape_index")==46)
		var upscaled: Image
		for mode in ["ega","ega_upscaled","genesis","upscaled","modern","tactical"]:
			# Same switch the production viewer makes (pc_bridge_viewer._choose_graphics).
			draw.modern_enabled=mode in ["modern","tactical"];draw.tactical_landscape=mode=="tactical";draw.apply_pass(rendered,true)
			var hq:bool=mode=="tactical" and draw.tactical_vehicle_assets.ready
			var shown:bool=draw.menu_bridge!=null and draw.menu_bridge.visible
			check(shown==(hq and not bridges.is_empty()),"START crossing only on its own daylight Tactical pass: "+entry.label+" "+mode)
			if shown and not crossing_checked:
				check_crossing(rendered,bridges[0]);crossing_checked=true
			if hq and entry.label=="skill-next":
				var tags:PackedVector2Array=draw.mesh_node.mesh.surface_get_arrays(0)[Mesh.ARRAY_TEX_UV]
				var kinds:={}
				for tag in tags:kinds[fmod(tag.y,32.0)]=true
				check(18.0 in kinds and 19.0 in kinds,"animated art keeps source faces and outlines")
				check(18.25 in kinds,"moving side material follows its own local coordinates")
				anim_checked=true
			check(frame.set_graphics_mode(mode),"mode "+mode)
			frame.set_frame(source,presentation,world.get_texture(),program);frame.present_frontend(program)
			check(frame.world_enabled==(mode in ["upscaled","modern","tactical"]),"scene follows mode "+mode)
			if mode=="ega_upscaled":
				check(frame.material==frame._ega_material and not bool(frame.frontend_art.material.get_shader_parameter("scene_enabled")),"EGA Upscaled keeps the original menu without scene or cutout")
			if mode in ["modern","tactical"]:
				check(draw._modern_active and draw.terrain_active,"Modern preview active: "+mode)
				check(draw.ownership.size==world.size,"ownership extent matches on first frame: "+mode)
				check(draw.hill_polygon_count>0,"source hills upgraded: "+mode)
				var eye:=Draw.ModernAssets.vec(rendered.camera.world_position_raw)
				var mapping:Dictionary=draw._foliage_mapping
				check(mapping.origin==Vector3(eye.x,-eye.y,eye.z),"START camera sign "+mode)
				var road_fixed:=false
				for o:Dictionary in rendered.objects:
					if o.shape_index!=54:continue
					var offset:=Draw.ModernAssets.vec(o.world_delta)
					if mapping.origin+Vector3(offset.x,-offset.y,offset.z)==Vector3(-2048,6144,0):
						road_fixed=true
				check(road_fixed,"static road stays anchored through the camera turn "+mode)
				if not bridges.is_empty():
					var delta:=Draw.ModernAssets.vec(bridges[0].world_delta)
					var site:Vector3=mapping.origin+Vector3(delta.x,-delta.y,delta.z)
					check(site==Vector3(-2048,2048,0),"bridge stays on one site throughout START "+mode)
				check(draw.modern_assets.max_anchor_error<=0.25,"source geometry anchors: "+mode)
			if not native:continue
			var result:=await snap()
			if shown and entry.label=="scenario":
				await check_approach(bridges[0],cam);approach_checked=true
			if count==1 or mode in ["modern","tactical"]:result.save_png(output.path_join(entry.label+"-"+mode+".png"))
			if mode=="ega":
				var expected:=source.duplicate();expected.resize(1280,960,Image.INTERPOLATE_NEAREST);expected.convert(result.get_format())
				check(expected.get_data()==result.get_data(),"EGA pixel exact")
			if mode=="upscaled":upscaled=result
			if mode in ["modern","tactical"] and upscaled!=null:
				# The selector panel, cursor and controls are identical between
				# both high-resolution modes; only the observed scenery changes.
				var panel_height:=106 if drawing.get("frontend_view")=="menu" else 374
				check(upscaled.get_region(Rect2i(0,0,1280,panel_height)).get_data()==result.get_region(Rect2i(0,0,1280,panel_height)).get_data(),"panel unchanged by "+mode)
				check(upscaled.get_data()!=result.get_data(),mode+" changes the preview")
		if count==1:
			frame.frontend_art.text_enabled=false
			frame.present_frontend(program)
			check(bool(frame.frontend_art.material.get_shader_parameter("scene_enabled")),"original text option retains upgraded preview")
			check(frame.frontend_art.flow_typography.runs.is_empty(),"original text option removes font overlay")
			frame.frontend_art.text_enabled=true
			frame.present_frontend(program)
		if native:records.append({"label":entry.label,"triangles":draw.modern_triangle_count,"trees":draw.modern_tree_count,"hills":draw.hill_polygon_count,"anchor_error_pixels":draw.modern_assets.max_anchor_error})
	check(count>=16,"selector states covered")
	check(missions==8,"all eight original mission choices")
	if data.get("route")=="menus" and draw.tactical_vehicle_assets.ready:
		check(crossing_checked and anim_checked and (not native or approach_checked),"crossing, moving art and native approach covered")
	if data.get("route")=="menus":check(menu_views>=3,"opening menu and returns replayed at high resolution")
	if native:
		var file:=FileAccess.open(output.path_join("report.json"),FileAccess.WRITE)
		file.store_string(JSON.stringify({"checks":checks,"errors":errors,"samples":records},"\t")+"\n")
	for error in errors:printerr("FAIL: "+error)
	print("PC_FRONTEND_SCENE: %d checks, %d errors, %d selectors, %d missions"%[checks,errors.size(),count,missions])
	finished=true
	quit(0 if errors.is_empty() else 1)
